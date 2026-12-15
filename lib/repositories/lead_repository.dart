import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api.dart';
import '../core/utils/lead_rules.dart';
import '../models/app_user.dart';
import '../models/calendar.dart';
import '../models/lead.dart';
import '../models/settings.dart';
import '../models/lead_filter.dart';
import '../models/saved_call.dart';
import '../features/call/call_line.dart';
import '../models/work_queue.dart';
import 'auth_repository.dart';
import 'lead_metrics.dart';
import 'open_attempt_store.dart';

/// Every lead read and write, on the SAME tables and functions as the web app.
/// Row level security filters reads; database triggers finish the writes
/// (ownership, close stamps, follow-up cancelling). Write order matters here.
class LeadRepository {
  final AuthRepository _auth;
  final OpenAttemptStore _attemptStore;
  LeadRepository(this._auth, {OpenAttemptStore attemptStore = const OpenAttemptStore()}) : _attemptStore = attemptStore;

  static const _columns = 'id, client_id, branch_id, name, phone, email, model, model_name, payment_type, source, '
      'campaign, status, temperature, assigned_to, picked_by, head_telecaller_id, head_tc_assigned_at, '
      'head_tc_assigned_by, head_tc_called_at, assigned_user_id, call_attempts, first_response_mins, next_followup, last_action_at, converted_at, '
      'final_remark, remarks, lost_reason, duplicate_count, created_at';

  static const _queueLimit = 500;
  static const _calendarLimit = 900; // the server returns at most 1000 rows

  AppUser get _me => _auth.me;

  /// The call attempt opened by the Call button, per lead. The outcome is
  /// saved to this same attempt (as on the web), so another person's lock,
  /// taken after ours expired mid-call, cannot block saving a finished call.
  /// Also kept on the phone ([OpenAttemptStore]) so it survives a restart.
  final _openAttempts = <String, String>{};
  final _openedAt = <String, DateTime>{};

  Future<String?> _opened(String leadId) async => _openAttempts[leadId] ?? await _attemptStore.get(_me.id, leadId);

  Future<DateTime?> _openedTime(String leadId) async =>
      _openedAt[leadId] ?? (await _attemptStore.getWithTime(_me.id, leadId))?.$2;

  final _lastSaved = <String, SavedCall>{};

  /// The call this person last saved on this lead in this session (for
  /// attaching the phone's recording of it).
  SavedCall? lastSavedCall(String leadId) => _lastSaved[leadId];

  final _openViaApp = <String, bool>{};

  Future<void> _remember(String leadId, String attemptId, {bool viaApp = false}) async {
    _openAttempts[leadId] = attemptId;
    _openedAt[leadId] = DateTime.now();
    _openViaApp[leadId] = viaApp;
    await _attemptStore.put(_me.id, leadId, attemptId, viaApp: viaApp);
  }

  Future<bool> _openedViaApp(String leadId) async => _openViaApp[leadId] ?? await _attemptStore.isApp(_me.id, leadId);

  Future<void> _forget(String leadId) async {
    _openAttempts.remove(leadId);
    _openedAt.remove(leadId);
    _openViaApp.remove(leadId);
    await _attemptStore.remove(_me.id, leadId);
  }
  String _iso(DateTime d) => d.toUtc().toIso8601String();

  // ---------------- Reads ----------------

  Future<Map<String, int>> counts(List<String> metrics) async {
    final unique = metrics.toSet().toList();
    final me = _me;
    final now = DateTime.now();
    final values = await api(() => Future.wait([
          for (final m in unique) LeadMetrics.apply(db.from('leads').count(CountOption.exact), m, me, now).then((n) => n),
        ]));
    return {for (var i = 0; i < unique.length; i++) unique[i]: values[i]};
  }

  Future<int> count(String metric, {String? branchId}) =>
      api(() async => await LeadMetrics.apply(db.from('leads').count(CountOption.exact), metric, _me, DateTime.now(), branchId: branchId));

  Future<List<Lead>> list(String metric, {String? branchId, String? search, LeadFilter? filter, int offset = 0, int limit = 30}) async {
    final me = _me;
    var q = LeadMetrics.apply(db.from('leads').select(_columns), metric, me, DateTime.now(), branchId: branchId, filter: filter);
    final s = cleanSearch(search);
    if (s.isNotEmpty) q = q.or('name.ilike.%$s%,phone.ilike.%$s%,model.ilike.%$s%');
    final byFollowup = LeadMetrics.sortByFollowup(metric);
    final rows = await api(() => q
        .order(byFollowup ? 'next_followup' : 'created_at', ascending: byFollowup)
        .order('id') // stable paging
        .range(offset, offset + limit - 1));
    return _withNames(rows);
  }

  Future<LeadDetail> detail(String leadId) async {
    final row = await _row(leadId);
    final results = await Future.wait<dynamic>([
      _withNames([row]),
      api(() => db
          .from('lead_activity')
          .select('kind, text, description, created_at, by_user_id')
          .eq('lead_id', leadId)
          .order('created_at', ascending: false)
          .limit(100)),
      _headTcActive(row['branch_id'] as String),
      _otherCallerUntil(leadId),
    ]);
    final lead = (results[0] as List<Lead>).first;
    final activity = results[1] as List<Map<String, dynamic>>;
    final headTcActive = results[2] as bool;
    final names = await _profileNames([for (final a in activity) a['by_user_id'] as String?]);
    return LeadDetail(
      lead,
      [
        for (final a in activity) TimelineItem.fromJson({...a, 'user_name': names[a['by_user_id']]})
      ],
      permissionsFor(_me, row, headTcActive: headTcActive),
      otherCallerUntil: results[3] as DateTime?,
      headTc: headTcProgressFor(_me, row, headTcActive: headTcActive),
    );
  }

  /// When another person holds the call lock, until when. Like the web, a
  /// failed check counts as "not locked": acquire_call_lock still guards the call.
  Future<DateTime?> _otherCallerUntil(String leadId) async {
    try {
      final res = await api(() async => await db.rpc('get_lead_lock_state', params: {'p_lead_id': leadId}));
      return otherCallerUntil(res, _me.id, DateTime.now());
    } on AppException {
      return null;
    }
  }

  /// Open follow-ups this user may see. Always limited to a client, branch or
  /// person: an unlimited query times out on the server.
  PostgrestFilterBuilder<PostgrestList> _openTasks() {
    final me = _me;
    if (me.scopeClientIds == null) {
      throw const AppException('Choose a dealership on the Home tab first. This list is not available for all dealerships at once.');
    }
    var q = db.from('lead_follow_ups').select('id, lead_id, due_at, source').eq('status', 'pending');
    final clients = me.scopeClientIds, branches = me.scopeBranchIds;
    if (clients != null) q = q.inFilter('client_id', clients);
    if (branches != null) q = q.inFilter('branch_id', branches);
    return me.isTelecaller ? q.eq('assigned_staff', me.id) : q;
  }

  /// Open leads of the given follow-ups, with names and allowed actions.
  Future<Map<String, (Lead, LeadPermissions)>> _leadsOf(List<FollowUpTask> tasks, DateTime now) async {
    final ids = {for (final t in tasks) t.leadId}.toList();
    final rows = <Map<String, dynamic>>[];
    for (var i = 0; i < ids.length; i += 100) {
      final part = ids.sublist(i, i + 100 > ids.length ? ids.length : i + 100);
      rows.addAll(await api(() => LeadMetrics.apply(db.from('leads').select(_columns), 'open', _me, now).inFilter('id', part)));
    }
    return {for (final l in await _withActions(rows)) l.$1.id: l};
  }

  Future<List<(Lead, LeadPermissions)>> _withActions(List<Map<String, dynamic>> rows) async {
    final me = _me;
    // Only field staff buttons depend on the branch's Head Telecaller mode.
    final headTc = <String, bool>{};
    if (me.isFieldStaff) {
      for (final b in {for (final r in rows) r['branch_id'] as String}) {
        headTc[b] = await _headTcActive(b);
      }
    }
    final leads = await _withNames(rows);
    return [
      for (final (i, l) in leads.indexed) (l, permissionsFor(me, rows[i], headTcActive: headTc[rows[i]['branch_id']] ?? false)),
    ];
  }

  /// "Today & Missed". Loads at most [_queueLimit] of each kind.
  Future<WorkQueue> workQueue() async {
    final tq = _openTasks();
    final now = DateTime.now();
    final dayEnd = istDayStart(now).add(const Duration(days: 1));
    final results = await Future.wait([
      api(() => tq.lt('due_at', _iso(dayEnd)).order('due_at', ascending: true).limit(_queueLimit + 1)),
      api(() => LeadMetrics.apply(db.from('leads').select(_columns), 'work_uncontacted', _me, now)
          .order('created_at', ascending: false)
          .limit(_queueLimit + 1)),
    ]);
    final tasks = [for (final r in results[0].take(_queueLimit)) FollowUpTask.fromJson(r)];
    return WorkQueue.build(
      tasks: tasks,
      leads: await _leadsOf(tasks, now),
      uncontacted: await _withActions(results[1].take(_queueLimit).toList()),
      now: now,
      capped: results.any((r) => r.length > _queueLimit),
    );
  }

  /// Open follow-ups of the six weeks around [day]'s month.
  Future<CalendarData> calendar(DateTime day) async {
    final tq = _openTasks();
    final grid = monthGrid(day);
    final now = DateTime.now();
    final end = DateTime.utc(grid.last.year, grid.last.month, grid.last.day + 1);
    final rows = await api(() => tq
        .gte('due_at', _iso(istDateStart(grid.first)))
        .lt('due_at', _iso(istDateStart(end)))
        .order('due_at', ascending: true)
        .limit(_calendarLimit + 1));
    final tasks = [for (final r in rows.take(_calendarLimit)) FollowUpTask.fromJson(r)];
    return CalendarData.build(from: grid.first, tasks: tasks, leads: await _leadsOf(tasks, now), now: now, capped: rows.length > _calendarLimit);
  }

  /// Telecallers and head telecallers, for the staff filter of manager roles.
  Future<List<NamedItem>> staffOptions() async {
    final me = _me;
    var q = db.from('user_roles').select('user_id').inFilter('role', ['telecaller', 'head_telecaller']);
    final clients = me.scopeClientIds, branches = me.scopeBranchIds;
    if (clients != null) q = q.inFilter('client_id', clients);
    if (branches != null) q = q.inFilter('branch_id', branches);
    final roles = await api(() => q);
    final ids = {for (final r in roles) r['user_id'] as String}.toList();
    if (ids.isEmpty) return [];
    final people = await api(() => db.from('profiles').select('id, name').inFilter('id', ids).order('name', ascending: true));
    return [for (final p in people) NamedItem(p['id'] as String, (p['name'] as String?) ?? 'Staff')];
  }

  Future<List<NamedItem>> myBranches() async {
    final me = _me;
    var q = db.from('branches').select('id, name').eq('status', 'active');
    final clients = me.scopeClientIds, branches = me.scopeBranchIds;
    if (clients != null) q = q.inFilter('client_id', clients);
    if (branches != null) q = q.inFilter('id', branches);
    final rows = await api(() => q.order('name'));
    return [for (final r in rows) NamedItem(r['id'] as String, r['name'] as String)];
  }

  /// Other branches of the same client (a lead never moves between clients).
  Future<List<NamedItem>> routeBranches(String clientId) async {
    final rows = await api(
      () => db.from('branches').select('id, name').eq('client_id', clientId).eq('status', 'active').order('name'),
    );
    return [for (final r in rows) NamedItem(r['id'] as String, r['name'] as String)];
  }

  Future<List<NamedItem>> branchTelecallers(Lead lead) async {
    final res = await api(
      () async => await db.rpc('head_tc_list_branch_telecallers', params: {'_lead_id': lead.id}) as List,
    );
    if (res.isNotEmpty) {
      return [
        for (final e in res) NamedItem(e['user_id'] as String, (e['name'] ?? e['email'] ?? 'Telecaller') as String),
      ];
    }
    // Owners are not covered by that function: read the roles they may see.
    final roles = await api(
        () => db.from('user_roles').select('user_id').eq('client_id', lead.clientId).eq('branch_id', lead.branchId!).eq('role', 'telecaller'));
    final ids = {for (final r in roles) r['user_id'] as String}.toList();
    if (ids.isEmpty) return [];
    final people = await api(
      () => db.from('profiles').select('id, name').inFilter('id', ids).eq('status', 'active').order('name'),
    );
    return [for (final p in people) NamedItem(p['id'] as String, p['name'] as String)];
  }

  // ---------------- Ownership ----------------

  Future<void> pick(String leadId) async {
    final row = await _row(leadId);
    final viaHeadTc = _me.isHeadTelecaller && await _headTcActive(row['branch_id'] as String);
    await api(() async => await db.rpc(viaHeadTc ? 'head_tc_pick_lead' : 'pick_lead', params: {'_lead_id': leadId}));
  }

  /// Gives the lead to a telecaller, or back to the common queue (null).
  /// Managers must give a reason, as on the web; the Head Telecaller path has none.
  Future<void> assign(String leadId, String? userId, {String? reason}) async {
    final row = await _row(leadId);
    if (userId != null && _me.isHeadTelecaller && await _headTcActive(row['branch_id'] as String)) {
      final again = row['assigned_to'] != null || row['head_tc_assigned_at'] != null;
      await api(
          () async => await db.rpc(again ? 'head_tc_reassign_lead' : 'head_tc_assign_lead', params: {'_lead_id': leadId, '_telecaller_id': userId}));
      return;
    }
    final why = reason?.trim() ?? '';
    if (why.isEmpty) throw const AppException('Choose a reason first.');
    if (why.length > 340) throw const AppException('The note is too long.');
    if (userId != null && userId == row['assigned_to']) throw const AppException('Pick a different telecaller.');
    await api(() async => await db.rpc('reassign_lead', params: {'_lead_id': leadId, '_new_assignee': userId, '_reason': why}));
  }

  /// Telecallers this lead can go to, Offline people last (as on the web).
  Future<List<StaffChoice>> assignChoices(Lead lead) async {
    final people = await branchTelecallers(lead);
    final ids = [
      for (final p in people)
        if (p.id != lead.assignedTo) p.id
    ];
    if (ids.isEmpty) return [];
    final now = DateTime.now();
    final offline = <String>{};
    try {
      final rows = await api(() => db.from('profiles').select('id, availability_status, availability_until').inFilter('id', ids));
      for (final r in rows) {
        if (!Availability.fromJson(r).isOnline(now)) offline.add(r['id'] as String);
      }
    } on AppException {
      // Status unknown: still list everyone.
    }
    final list = [
      for (final p in people)
        if (p.id != lead.assignedTo) StaffChoice(p.id, p.name, offline: offline.contains(p.id)),
    ]..sort((a, b) => a.offline != b.offline ? (a.offline ? 1 : -1) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// Shares a branch's waiting leads between its active telecallers (oldest
  /// first, up to [limit]). Not for Head Telecaller branches: there the Head
  /// Telecaller qualifies every lead first.
  Future<DistributeResult> autoDistribute(String branchId, {int limit = 50}) async {
    if (await _headTcActive(branchId)) {
      throw const AppException('This branch has a Head Telecaller, who assigns its leads. Auto-distribute is off here.');
    }
    final res = await api(() async => await db.rpc('manager_auto_distribute_queue', params: {'_branch_id': branchId, '_limit': limit}));
    return DistributeResult.fromJson(res is Map<String, dynamic> ? res : const {});
  }

  /// Off until the owner confirms the rule: see [branchMoveEnabled].
  Future<void> route(String leadId, String branchId) async {
    if (!branchMoveEnabled) throw const AppException('Moving a lead to another branch is not available.');
    await _updateLead(leadId, {'branch_id': branchId});
    await _log(await _row(leadId), 'status', 'Lead moved to another branch');
  }

  // ---------------- Calls ----------------

  /// The attempt the Call button opened for this lead (taking the call lock
  /// if none is open): the id app-to-app calling and recordings attach to.
  Future<String> openAttemptId(String leadId) async {
    final opened = await _opened(leadId);
    if (opened != null) return opened;
    final id = await _acquireLock(leadId);
    await _remember(leadId, id);
    return id;
  }

  /// Takes the 90-second call lock and returns the number to dial.
  Future<String> startCall(String leadId) async {
    final row = await _row(leadId);
    final phone = row['phone'] as String? ?? '';
    if (phone.isEmpty) throw const AppException('This lead has no phone number.');
    await _remember(leadId, await _acquireLock(leadId));
    await _log(row, 'call_clicked', 'Call button tapped → $phone');
    await _markHeadTcContact(row);
    return phone;
  }

  /// App call: opens the call attempt (kept across restarts, like Call) and
  /// gets this call's join passes from the CRM. The result is later saved to
  /// the same attempt, which is how the server's recording finds its call.
  Future<CallPass> startAppCall(String leadId) async {
    final row = await _row(leadId);
    final attempt = await _acquireLock(leadId);
    await _remember(leadId, attempt, viaApp: true);
    final CallPass pass;
    try {
      pass = CallPass.fromJson(await _callServer('start', attempt));
    } on FormatException catch (e) {
      await abandonAppCall(leadId);
      throw AppException(e.message);
    } on AppException {
      await abandonAppCall(leadId);
      rethrow;
    }
    // Only a call that really started goes on the timeline.
    await _log(row, 'call_clicked', 'App call button tapped');
    await _markHeadTcContact(row);
    return pass;
  }

  /// An app call that never connected: forget its attempt (so a later Log
  /// call is not tied to it) and release the lock. Never throws.
  Future<void> abandonAppCall(String leadId) async {
    await _forget(leadId);
    try {
      await _releaseOtherAttempts(leadId);
    } on AppException {
      // The 90-second lock expires by itself.
    }
  }

  /// Closes the room so the server finishes the recording.
  Future<void> endAppCall(String attemptId) async => _callServer('end', attemptId);

  Future<Map<String, dynamic>> _callServer(String action, String attemptId) => api(() async {
        try {
          final res = await db.functions.invoke('livekit-call', body: {'action': action, 'call_attempt_id': attemptId});
          final data = res.data;
          if (data is Map) return Map<String, dynamic>.from(data);
          throw const FormatException('The call server sent an incomplete answer.');
        } on FunctionException catch (e) {
          final d = e.details;
          if (d is Map && d['error'] is String && (d['error'] as String).isNotEmpty) throw AppException(d['error'] as String);
          if (e.status == 401) throw const AppException('Please sign in again.');
          throw const AppException('The call server did not respond. Retry.');
        }
      });

  Future<void> whatsAppClicked(String leadId) async {
    final row = await _row(leadId);
    await _log(row, 'whatsapp_clicked', 'WhatsApp button tapped → ${row['phone']}');
    await _markHeadTcContact(row);
  }

  Future<String> _acquireLock(String leadId) async {
    final res = await api(
      () async => await db.rpc('acquire_call_lock', params: {'p_lead_id': leadId, 'p_ttl_seconds': 90}),
    );
    final lock = Map<String, dynamic>.from(res as Map);
    if (lock['ok'] == true) return lock['attempt_id'] as String;
    throw AppException(switch (lock['reason']) {
      'locked_by_other' => 'Someone else is calling this lead right now.',
      'unauthenticated' => 'Please sign in again.',
      _ => "You can't call this lead. Pick it first or ask a manager to assign it to you.",
    });
  }

  /// The web's "Mark first contact made", for contact made outside the app.
  /// The server writes the timeline entry itself.
  Future<void> markFirstContact(String leadId) =>
      api(() async => await db.rpc('head_tc_mark_called', params: {'_lead_id': leadId}));

  Future<void> _markHeadTcContact(Map<String, dynamic> row) async {
    if (!_me.isHeadTelecaller || !await _headTcActive(row['branch_id'] as String)) return;
    await api(() async => await db.rpc('head_tc_mark_called', params: {'_lead_id': row['id']}));
  }

  /// This person's answered calls on [lead] saved in the last 48 hours (the
  /// CRM's upload window), newest first: the calls a phone recording can
  /// still be attached to. The caller leaves out those already handled.
  Future<List<SavedCall>> attachableCalls(Lead lead, {DateTime? now}) async {
    final since = (now ?? DateTime.now()).subtract(const Duration(hours: 48));
    final rows = await api(() => db
        .from('call_attempts')
        .select('id, created_at, submitted_at, outcome')
        .eq('lead_id', lead.id)
        .eq('staff_id', _me.id)
        .gte('submitted_at', _iso(since))
        .order('submitted_at', ascending: false)
        .limit(20));
    final out = <SavedCall>[];
    for (final r in rows) {
      final saved = DateTime.tryParse('${r['submitted_at']}');
      final outcome = r['outcome'] as String?;
      if (saved == null || outcome == null || saved.isBefore(since)) continue;
      final call = SavedCall(
        attemptId: r['id'] as String,
        leadId: lead.id,
        phone: lead.phone ?? '',
        outcome: outcome,
        startedAt: _tapTime(DateTime.tryParse('${r['created_at']}'), saved),
        savedAt: saved,
      );
      if (call.answered) out.add(call);
    }
    out.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return out;
  }

  /// The Call tap of a saved attempt, from its server times. An attempt
  /// created at save time had no tap: same as the save (the search then looks
  /// back 15 minutes, as the live sheet does). An old open attempt never
  /// reaches back more than 2 hours (the app keeps an open attempt 2 h).
  static DateTime _tapTime(DateTime? created, DateTime saved) {
    if (created == null || saved.difference(created) < const Duration(minutes: 1)) return saved;
    final earliest = saved.subtract(const Duration(hours: 2));
    return created.isBefore(earliest) ? earliest : created;
  }

  /// Saves a call outcome in the same order as the web app.
  /// Returns true when the app must open the Close Sale form next.
  Future<bool> logCall({
    required Lead lead,
    required String outcome,
    required String remarks,
    DateTime? nextFollowup,
    int? durationSec,
    String? model,
    String? paymentType,
    String? temperature,
  }) async {
    final text = remarks.trim();
    if (text.length < 3) throw const AppException('Remarks must be at least 3 characters.');

    if (outcome == 'Sale Closed') {
      if (text.length < 10) throw const AppException('Final remark must be at least 10 characters.');
      if (isBlockedClosureRemark(text)) throw const AppException('This remark is not valid for a closed sale.');
      return true; // nothing is written until the closure form is confirmed
    }

    final now = DateTime.now();
    final closedAs = closingOutcomes[outcome];
    DateTime? next;
    if (closedAs == null) {
      if (nextFollowup != null) {
        next = _checkedFollowup(nextFollowup, now);
      } else if (LeadOptions.outcomesWithDefaultRetry.contains(outcome)) {
        next = tomorrowTenIst(now);
      } else if (LeadOptions.outcomesNeedingFollowup.contains(outcome)) {
        throw const AppException('This outcome requires a next follow-up date and time.');
      }
    }

    // 1. The attempt itself: the one the Call button opened, if it is still
    // open; otherwise (no Call tap, or it was closed meanwhile) a new one.
    final modelName = _orNull(model);
    final attempt = {
      'outcome': outcome,
      'remarks': text,
      'next_followup_at': next == null ? null : _iso(next),
      'duration_sec': durationSec,
      'model_name': modelName,
      'payment_type': paymentType,
      'interest_level': temperature,
      'submitted_at': _iso(now),
      'locked_until': null,
    };
    Future<bool> submit(String id) async => (await api(() => db
            .from('call_attempts')
            .update(attempt)
            .eq('id', id)
            .eq('staff_id', _me.id)
            .isFilter('submitted_at', null)
            .select('id')))
        .isNotEmpty;
    final opened = await _opened(lead.id);
    final openedAt = await _openedTime(lead.id);
    final openedViaApp = await _openedViaApp(lead.id);
    String? savedId;
    // A retry after a lost answer: the attempt may already hold this result.
    if (opened != null && (await submit(opened) || await _alreadySaved(opened, outcome, text))) savedId = opened;
    if (savedId == null) {
      final fresh = await _acquireLock(lead.id);
      if (await submit(fresh)) savedId = fresh;
    }
    if (savedId == null) throw const AppException('The call could not be saved. Please try again.');
    _lastSaved[lead.id] = SavedCall(
      attemptId: savedId,
      leadId: lead.id,
      phone: lead.phone ?? '',
      outcome: outcome,
      startedAt: savedId == opened ? (openedAt ?? now) : now,
      savedAt: now,
      viaApp: savedId == opened && openedViaApp,
    );
    await _forget(lead.id);
    // The call is saved: a failed release must not fail the save (a retry would
    // count the call twice). Leftover locks expire on their own in 90 s.
    try {
      await _releaseOtherAttempts(lead.id);
    } on AppException {
      // ignore
    }

    // Steps 2-4 can fail half way: the caller can finish them with [finishCall].
    final save = CallSave(
      lead: lead,
      outcome: outcome,
      text: text,
      next: next,
      at: now,
      durationSec: durationSec,
      model: modelName,
      paymentType: paymentType,
      temperature: temperature,
    );
    await _finish(save, resume: false);
    return false;
  }

  /// Finishes a call save that stopped half way. Every step first checks
  /// what the server already has, so nothing is saved twice.
  Future<void> finishCall(CallSave save) => _finish(save, resume: true);

  Future<void> _finish(CallSave save, {required bool resume}) async {
    final lead = save.lead, text = save.text, now = save.at, outcome = save.outcome;
    try {
      // 2. Timeline. A trigger may close the lead when the remark is negative.
      if (!save.timelineDone) {
        final before = await _row(lead.id);
        if (!resume || !await _callLogged(save)) {
          await _log(before, 'call_logged', 'Call logged · $outcome · ${save.durationSec ?? 0}s · $text', required: true);
        }
        save.timelineDone = true;
      }

      // 3. The lead.
      final fresh = await _row(lead.id);
      final closedAs = closingOutcomes[outcome];
      final contacted = contactedOutcomes.contains(outcome);
      if (!save.leadDone) {
        if (resume && _leadAlreadySaved(fresh, save)) {
          save.finalStatus = fresh['status'] as String;
        } else {
          final status = fresh['status'] as String;
          final closedByTrigger = terminalStatuses.contains(status);
          var finalStatus = status;
          if (closedAs != null) {
            finalStatus = closedAs;
          } else if (!closedByTrigger) {
            if (outcome == 'Booking') finalStatus = 'Booking';
            if (contacted && finalStatus == 'New') finalStatus = 'Contacted';
          }
          final terminal = terminalStatuses.contains(finalStatus);
          final temp = terminal ? 'Cold' : classifyTemperature(text, outcome, finalStatus);
          await _updateLead(lead.id, {
            // The engagement trigger already counted this call (and its click).
            // Like the web, one finished call counts once.
            'call_attempts': lead.callAttempts + 1,
            'last_action_at': _iso(now),
            'remarks': text,
            if (save.model != null) 'model_name': save.model,
            if (save.paymentType != null) 'payment_type': save.paymentType,
            if (save.temperature != null) 'interest_level': guardInterest(save.temperature!, text, outcome, finalStatus),
            if (temp != null) 'temperature': temp,
            if (finalStatus != status) 'status': finalStatus,
            if (contacted && fresh['first_response_mins'] == null) 'first_response_mins': minutesSince(lead.createdAt, now),
          });
          save.finalStatus = finalStatus;
        }
        save.leadDone = true;
      }

      // 4. Follow-ups. Terminal leads: the database cancels them by itself.
      if (!save.followupsDone) {
        if (!terminalStatuses.contains(save.finalStatus ?? fresh['status'])) {
          final pending = await _pendingRows(lead.id);
          // On a retry, a follow-up this save already made is kept, not repeated.
          final mine = [
            for (final p in pending)
              if (resume && _madeBy(p, save)) p['id'] as String
          ];
          final old = [
            for (final p in pending)
              if (!mine.contains(p['id'])) p['id'] as String
          ];
          // New one first: if the connection drops, the lead stays in the queue.
          if (save.next != null) {
            if (mine.isEmpty) {
              await _insertFollowup(fresh, save.next!, source: 'call_outcome', notes: 'From call outcome: $outcome');
            } else {
              await _updateLead(lead.id, {
                'next_followup': _iso(save.next!),
                'next_follow_up_date': istDate(save.next!),
                'next_follow_up_time': istTime(save.next!),
              });
            }
          }
          await _closeFollowups(old, completed: contacted);
        }
        save.followupsDone = true;
      }
    } on AppException catch (e) {
      throw PartialCallSave(save, e.message);
    } catch (e) {
      throw PartialCallSave(save, 'The connection dropped.');
    }
  }

  Future<bool> _callLogged(CallSave save) async {
    final rows = await api(() => db
        .from('lead_activity')
        .select('text')
        .eq('lead_id', save.lead.id)
        .eq('kind', 'call_logged')
        .eq('by_user_id', _me.id)
        .gte('created_at', _iso(save.at.subtract(const Duration(minutes: 5))))
        .limit(20));
    return rows.any((r) => '${r['text']}'.endsWith(' · ${save.text}'));
  }

  static bool _leadAlreadySaved(Map<String, dynamic> row, CallSave save) {
    final at = DateTime.tryParse('${row['last_action_at'] ?? ''}');
    return row['remarks'] == save.text && at != null && at.difference(save.at).abs() < const Duration(seconds: 2);
  }

  bool _madeBy(Map<String, dynamic> p, CallSave save) {
    final due = DateTime.tryParse('${p['due_at'] ?? ''}');
    final made = DateTime.tryParse('${p['created_at'] ?? ''}');
    return save.next != null &&
        p['source'] == 'call_outcome' &&
        p['created_by_user_id'] == _me.id &&
        due != null &&
        due.difference(save.next!).abs() < const Duration(seconds: 2) &&
        made != null &&
        made.isAfter(save.at.subtract(const Duration(minutes: 5)));
  }

  /// Newest first, with what is needed to recognise our own.
  Future<List<Map<String, dynamic>>> _pendingRows(String leadId) => api(() => db
      .from('lead_follow_ups')
      .select('id, due_at, created_at, source, created_by_user_id')
      .eq('lead_id', leadId)
      .eq('status', 'pending')
      .order('created_at', ascending: false));

  Future<void> _submitAs(String attemptId, String outcome, String remarks) => api(() => db
      .from('call_attempts')
      .update({'outcome': outcome, 'remarks': remarks, 'submitted_at': _iso(DateTime.now()), 'locked_until': null})
      .eq('id', attemptId)
      .eq('staff_id', _me.id)
      .isFilter('submitted_at', null)
      .select('id'));

  /// Whether this attempt was already saved with exactly this result (the
  /// earlier save reached the server but its answer did not reach the phone).
  Future<bool> _alreadySaved(String attemptId, String outcome, String remarks) async {
    final rows = await api(() => db
        .from('call_attempts')
        .select('id, submitted_at, outcome, remarks')
        .eq('id', attemptId)
        .eq('staff_id', _me.id)
        .limit(1));
    if (rows.isEmpty) return false;
    final r = rows.first;
    return r['submitted_at'] != null && r['outcome'] == outcome && r['remarks'] == remarks;
  }

  /// Releases this person's leftover call locks on the lead. They are NOT
  /// marked as saved: every saved attempt becomes one row of the call
  /// ledger, and one intended call must count once.
  Future<void> _releaseOtherAttempts(String leadId) async {
    await api(() => db
        .from('call_attempts')
        .update({'locked_until': null})
        .eq('lead_id', leadId)
        .eq('staff_id', _me.id)
        .isFilter('submitted_at', null));
  }

  // ---------------- Status ----------------

  Future<void> updateStatus({
    required String leadId,
    required String status,
    required String remarks,
    DateTime? nextFollowup,
    String? lostReason,
    String? temperature,
  }) async {
    final text = remarks.trim();
    if (text.length < 3) throw const AppException('Remarks must be at least 3 characters.');
    if (status == 'Sale Closed') throw const AppException('Use Close sale to close a lead.');
    if (status == 'Lost' && lostReason == null) throw const AppException('Choose a lost reason.');
    final now = DateTime.now();
    final terminal = terminalStatuses.contains(status);
    if (status == 'Follow-up' && nextFollowup == null) throw const AppException('Choose the follow-up date.');
    final next = terminal || nextFollowup == null ? null : _checkedFollowup(nextFollowup, now);

    final row = await _row(leadId);
    final old = row['status'] as String;
    if (verifiedCallStatuses.contains(status) && status != old && !await _hasConnectedCall(leadId)) {
      throw const AppException('Log a connected call first to verify this outcome.');
    }

    await _updateLead(leadId, {
      'status': status,
      'remarks': text,
      'last_action_at': _iso(now),
      if (temperature != null) 'interest_level': guardInterest(temperature, text, null, status),
      if (temperature != null) 'temperature': guardInterest(temperature, text, null, status),
      if (terminal) 'lost_reason': lostReason ?? text,
      if (terminal) ...{'next_followup': null, 'next_follow_up_date': null, 'next_follow_up_time': null},
    });
    await _log(row, 'remark_added', 'Original Remark:\n$text');
    if (old != status) {
      await _log(row, 'status', 'Status: $old → $status${lostReason == null ? '' : ' · reason: $lostReason'}');
    }
    if (next != null) {
      final pending = await _pendingFollowups(leadId);
      await _insertFollowup(row, next, source: 'manual', notes: text);
      await _closeFollowups(pending, completed: false);
    }
  }

  /// Moves the next follow-up without changing the status.
  Future<void> reschedule(String leadId, DateTime when, String note) async {
    final text = note.trim();
    if (text.length < 3) throw const AppException('Remarks must be at least 3 characters.');
    final next = _checkedFollowup(when, DateTime.now());
    final row = await _row(leadId);
    if (terminalStatuses.contains(row['status'])) throw const AppException('This lead is already closed.');
    final pending = await _pendingFollowups(leadId);
    await _updateLead(leadId, {'remarks': text, 'last_action_at': _iso(DateTime.now())});
    await _insertFollowup(row, next, source: 'manual', notes: text);
    await _closeFollowups(pending, completed: false);
    await _log(row, 'remark_added', 'Original Remark:\n$text');
    // A negative remark makes the database close the lead.
    final after = await _row(leadId);
    if (terminalStatuses.contains(after['status'])) {
      throw AppException('The remark closed this lead as ${after['status']}, so no follow-up was kept.');
    }
  }

  /// The only way to reach "Sale Closed".
  Future<void> closeSale({
    required String leadId,
    required String reason,
    required String finalRemark,
    String? reasonOther,
  }) async {
    final String remark;
    try {
      remark = closureRemark(reason, reason == 'Other' ? [reasonOther ?? '', finalRemark].join(' ').trim() : finalRemark);
    } on FormatException catch (e) {
      throw AppException(e.message);
    }
    final row = await _row(leadId);
    final now = _iso(DateTime.now());
    final headTc = row['head_telecaller_id'] ?? row['head_tc_assigned_by'];
    await _updateLead(leadId, {
      'status': 'Sale Closed',
      'converted_at': now,
      'closed_by': _me.id,
      'closed_client_id': row['client_id'],
      'closed_branch_id': row['branch_id'],
      if (headTc != null) 'closed_head_telecaller_id': headTc,
      'remarks': remark,
      'next_followup': null,
      'next_follow_up_date': null,
      'next_follow_up_time': null,
      'last_action_at': now,
    });
    final check = await _row(leadId);
    if (check['status'] != 'Sale Closed') throw const AppException('The sale was not saved. Please try again.');
    await _log(row, 'status', 'Status: ${row['status']} → Sale Closed · closure: $reason');
    await _log(row, 'closed', 'Sale closed by ${_me.name} · $reason');
    try {
      // The call that closed the sale is saved once (one ledger row); other
      // leftover attempts only lose their lock.
      final opened = await _opened(leadId);
      if (opened != null) await _submitAs(opened, 'Sale Closed', remark);
      await _forget(leadId);
      await _releaseOtherAttempts(leadId);
    } on AppException {
      // The sale is saved; an open attempt only holds a 90-second lock.
    }
  }

  // ---------------- Add lead ----------------

  /// Returns status = created | re_enquiry | duplicate_found.
  Future<Map<String, dynamic>> addLead({
    required String branchId,
    required String name,
    required String phone,
    String? model,
    String? source,
    String? remarks,
    bool confirmDuplicate = false,
  }) async {
    final me = _me;
    if (name.trim().isEmpty) throw const AppException('Enter the customer name.');
    final cleanPhone = phone.replaceAll(RegExp(r'\s+'), '');
    if (!RegExp(r'^[+\d][\d-]{6,}$').hasMatch(cleanPhone)) throw const AppException('Phone number looks invalid.');

    final branch = await api(
      () => db.from('branches').select('client_id, city, assigned_bdm_id, lead_handling_mode').eq('id', branchId).maybeSingle(),
    );
    if (branch == null) throw const AppException('You cannot add leads to this branch.');
    final clientId = branch['client_id'] as String;

    final digits = cleanPhone.replaceAll(RegExp(r'\D'), '');
    final tail = digits.length > 10 ? digits.substring(digits.length - 10) : digits;
    final dup = await api(() => db
        .from('leads')
        .select('id, client_id, branch_id, remarks')
        .eq('client_id', clientId)
        .isFilter('deleted_at', null)
        .ilike('phone', '%$tail%')
        .limit(1)
        .maybeSingle());
    if (dup != null) {
      if (!confirmDuplicate) return {'status': 'duplicate_found', 'lead_id': dup['id'], 'visible': true};
      final note = _orNull(remarks) ?? 'New ${source ?? 'offline'} enquiry from ${name.trim()}';
      final stamp = '${istDate(DateTime.now())} ${istTime(DateTime.now()).substring(0, 5)}';
      await _updateLead(dup['id'] as String, {
        'remarks': '${(dup['remarks'] as String?) ?? ''}\n[$stamp · ${me.name}] $note'.trim(),
        'last_action_at': _iso(DateTime.now()),
      });
      await _log(dup, 'remark', note);
      return {'status': 're_enquiry', 'lead_id': dup['id'], 'visible': true};
    }

    final headTcQueue = branch['lead_handling_mode'] == 'head_telecaller' && await _headTcActive(branchId);
    final assignee = me.isTelecaller && !headTcQueue ? me.id : null;
    String? bdm;
    if (assignee == null && !headTcQueue) {
      try {
        bdm = await api(() async => await db.rpc('pick_lead_assignee', params: {'_branch_id': branchId, '_client_id': clientId}) as String?);
      } on AppException {
        // Routing metadata only; the lead can still be saved.
      }
    }
    final values = {
      'client_id': clientId,
      'branch_id': branchId,
      'assigned_to': assignee,
      'routed_bdm_id': bdm,
      'auto_assigned': bdm != null,
      'owner_locked': false,
      'name': name.trim(),
      'phone': cleanPhone,
      'city': branch['city'],
      'model': _orNull(model),
      'source': source ?? 'Walk-In',
      'source_provider': 'Manual / Offline',
      'status': 'New',
      'temperature': 'Cold',
      'priority': 'Medium',
      'last_action_at': _iso(DateTime.now()),
      'remarks': _orNull(remarks),
      'score': 30,
    };
    if (me.isTelecaller && headTcQueue) {
      // The lead goes to the Head Telecaller queue, which this user cannot
      // read, so the saved row cannot be returned.
      await api(() async => await db.from('leads').insert(values));
      return {'status': 'created', 'lead_id': null};
    }
    final row = await api(() => db.from('leads').insert(values).select('id, client_id, branch_id').single());
    await _log(row, 'created', 'Lead created by ${me.name} (Manual / Offline · ${values['source']})');
    return {'status': 'created', 'lead_id': row['id']};
  }

  // ---------------- Helpers ----------------

  String? _orNull(String? s) => s == null || s.trim().isEmpty ? null : s.trim();

  DateTime _checkedFollowup(DateTime d, DateTime now) {
    final problem = followupProblem(d, now);
    if (problem != null) throw AppException(problem);
    return toBusinessHours(d);
  }

  Future<Map<String, dynamic>> _row(String leadId) async {
    final row = await api(
      () => db.from('leads').select(_columns).eq('id', leadId).isFilter('deleted_at', null).maybeSingle(),
    );
    if (row == null) throw const NotAvailableException('This lead is not available to you any more.');
    return row;
  }

  /// RLS hides a forbidden update as "0 rows": treat that as a failure.
  Future<void> _updateLead(String leadId, Map<String, dynamic> patch) async {
    final rows = await api(() => db.from('leads').update(patch).eq('id', leadId).select('id'));
    if (rows.isEmpty) {
      throw const AppException(
        'You are not allowed to update this lead. Pick it first, or ask a manager to assign it to you.',
      );
    }
  }

  /// Timeline entry. Optional entries must not undo a saved change.
  Future<void> _log(Map<String, dynamic> row, String kind, String text, {bool required = false}) async {
    try {
      await api(() async => await db.from('lead_activity').insert({
            'lead_id': row['id'],
            'client_id': row['client_id'],
            'branch_id': row['branch_id'],
            'by_user_id': _me.id,
            'kind': kind,
            'text': text,
            'activity_type': kind,
            'description': text,
          }));
    } on AppException {
      if (required) rethrow;
    }
  }

  Future<bool> _hasConnectedCall(String leadId) async {
    final rows =
        await api(() => db.from('call_attempts').select('id').eq('lead_id', leadId).inFilter('outcome', contactedOutcomes.toList()).limit(1));
    return rows.isNotEmpty;
  }

  /// Newest first.
  Future<List<String>> _pendingFollowups(String leadId) async {
    final pending =
        await api(() => db.from('lead_follow_ups').select('id').eq('lead_id', leadId).eq('status', 'pending').order('created_at', ascending: false));
    return [for (final p in pending) p['id'] as String];
  }

  Future<void> _closeFollowups(List<String> pending, {required bool completed}) async {
    final ids = [...pending];
    if (ids.isEmpty) return;
    if (completed) {
      final newest = ids.removeAt(0);
      await api(() async => await db.from('lead_follow_ups').update({
            'status': 'completed',
            'completed_at': _iso(DateTime.now()),
            'completed_by_user_id': _me.id,
            'completed_method': 'call_logged',
          }).eq('id', newest));
    }
    if (ids.isNotEmpty) {
      await api(() async => await db.from('lead_follow_ups').update({'status': 'superseded'}).inFilter('id', ids));
    }
  }

  Future<void> _insertFollowup(Map<String, dynamic> row, DateTime due, {required String source, String? notes}) async {
    await api(() async => await db.from('lead_follow_ups').insert({
          'lead_id': row['id'],
          'client_id': row['client_id'],
          'branch_id': row['branch_id'],
          'assigned_staff': row['assigned_to'],
          'followup_date': istDate(due),
          'followup_time': istTime(due),
          'due_at': _iso(due),
          'source': source,
          'status': 'pending',
          'notes': notes,
          'created_by_user_id': _me.id,
        }));
    await _updateLead(row['id'] as String, {
      'next_followup': _iso(due),
      'next_follow_up_date': istDate(due),
      'next_follow_up_time': istTime(due),
    });
    await _log(row, 'follow_up_created', 'Follow-up created (${source == 'manual' ? 'Manual' : 'Call outcome'})');
  }

  Future<bool> _headTcActive(String branchId) async =>
      await api(() async => await db.rpc('branch_has_active_head_tc', params: {'_branch_id': branchId})) == true;

  Future<List<Lead>> _withNames(List<Map<String, dynamic>> rows) async {
    final branches = await _branchNames([for (final r in rows) r['branch_id'] as String?]);
    final people = await _profileNames([for (final r in rows) r['assigned_to'] as String?]);
    final me = _me;
    return [
      for (final r in rows)
        Lead.fromJson({
          ...r,
          'branch_name': branches[r['branch_id']],
          'assignee_name': r['assigned_to'] == null ? null : (people[r['assigned_to']] ?? 'Assigned'),
          'phone_visible': canSeePhone(me, r),
          'phone': canSeePhone(me, r) ? r['phone'] : maskPhone(r['phone'] as String?),
        }),
    ];
  }

  Future<Map<String, String>> _branchNames(List<String?> ids) async {
    final wanted = ids.nonNulls.toSet().toList();
    if (wanted.isEmpty) return {};
    final rows = await api(() => db.from('branches').select('id, name').inFilter('id', wanted));
    return {for (final r in rows) r['id'] as String: r['name'] as String};
  }

  /// Telecallers may read only their own profile, so some names stay unknown.
  Future<Map<String, String>> _profileNames(List<String?> ids) async {
    final wanted = ids.nonNulls.toSet().toList();
    if (wanted.isEmpty) return {};
    final rows = await api(() => db.from('profiles').select('id, name').inFilter('id', wanted));
    return {for (final r in rows) r['id'] as String: (r['name'] as String?) ?? ''};
  }
}

/// Web rule: telecallers (and viewers) see a number only on their own leads.
bool canSeePhone(AppUser me, Map<String, dynamic> row) {
  if (!me.isTelecaller && !me.isViewer) return true;
  return row['assigned_to'] == me.id || row['picked_by'] == me.id;
}

/// The web moves leads between branches only from its review page, by writing
/// the lead directly. Keep this off until a secured action is confirmed.
const branchMoveEnabled = false;

/// Which buttons to show, mirroring the web's lead page.
LeadPermissions permissionsFor(AppUser me, Map<String, dynamic> row, {required bool headTcActive}) {
  final status = row['status'] as String;
  final open = !terminalStatuses.contains(status);
  final owner = row['assigned_to'] == me.id;
  final unowned = row['assigned_to'] == null && row['picked_by'] == null && row['head_telecaller_id'] == null;
  final headTcMode = me.isHeadTelecaller && headTcActive;
  final headTcMine = me.isHeadTelecaller && row['head_telecaller_id'] == me.id;

  final bool pick;
  if (me.isHeadTelecaller) {
    pick = unowned && row['head_tc_assigned_at'] == null;
  } else {
    pick = me.isTelecaller && unowned && !headTcActive;
  }
  final work = me.isLeadManager || (headTcMode ? headTcMine : owner && me.isFieldStaff);

  return LeadPermissions(
    pick: open && pick,
    work: open && work,
    assign: open && (me.isLeadManager || headTcMine) && row['branch_id'] != null,
    route: branchMoveEnabled && open && const {AppRole.superAdmin, AppRole.owner}.contains(me.topRole),
    // reassign_lead also allows this for these roles; a telecaller may not.
    release: open && me.isLeadManager && row['assigned_to'] != null && row['branch_id'] != null,
    reasonNeeded: !headTcMode,
    reopen: !open && status != 'Sale Closed' && me.isLeadManager,
  );
}

/// Reads `get_lead_lock_state`: the end of another person's live call lock,
/// or null when nobody else is calling (our own lock is not a warning).
DateTime? otherCallerUntil(Object? state, String myId, DateTime now) {
  if (state is! Map || state['locked'] != true) return null;
  if (state['locked_by'] == myId) return null;
  final until = DateTime.tryParse('${state['locked_until']}');
  return until != null && until.isAfter(now) ? until : null;
}

/// The web's Head Telecaller panel steps, for a Head Telecaller in a branch
/// with an active Head Telecaller. Null for everyone else.
HeadTcProgress? headTcProgressFor(AppUser me, Map<String, dynamic> row, {required bool headTcActive}) {
  if (!me.isHeadTelecaller || !headTcActive) return null;
  if (terminalStatuses.contains(row['status'])) return null;
  final owner = row['head_telecaller_id'] as String?;
  return HeadTcProgress(
    pickedByMe: owner == me.id,
    pickedByOther: owner != null && owner != me.id,
    called: row['head_tc_called_at'] != null,
    hasRemark: ((row['remarks'] as String?) ?? '').trim().isNotEmpty,
    assigned: row['assigned_to'] != null || row['assigned_user_id'] != null || row['head_tc_assigned_at'] != null,
  );
}
