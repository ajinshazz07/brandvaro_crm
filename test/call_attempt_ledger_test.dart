// One intended call must become exactly one saved call attempt (the server
// turns each saved attempt into one row of the call-recording ledger), and the
// attempt id must survive an app restart so the recording can attach to it.
import 'dart:convert';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:auto_lead_pro/repositories/open_attempt_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FakeAuth extends AuthRepository {
  @override
  AppUser get me => const AppUser(id: 'me', email: '', name: 'Sample', roles: [RoleRow(AppRole.telecaller, 'c', 'b')]);
}

class Mem extends GotrueAsyncStorage {
  const Mem();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> setItem({required String key, required String value}) async {}
  @override
  Future<void> removeItem({required String key}) async {}
}

// ---- A tiny server: one lead and its call attempts. ----

/// Every attempt on lead L, by id.
late Map<String, Map<String, Object?>> attempts;

/// The last list query on call_attempts (no id filter).
String? listQuery;
var lockCalls = 0;
var seq = 0;

/// The next attempt save is applied on the server, but its answer is lost.
var loseNextSaveAnswer = false;

/// Bodies of updates that touched attempts by lead (not by id).
late List<Map<String, dynamic>> leadWideUpdates;
var leadStatus = 'New';

/// Bodies sent to the livekit-call function, and how it answers.
late List<Map<String, dynamic>> callServer;

/// Timeline rows written (lead_activity inserts), by kind.
late List<String> activity;
var callServerStatus = 200;
Map<String, dynamic>? callServerError;

/// The next lead-wide lock release fails on the network.
var failNextRelease = false;

http.Response json(Object? body, http.Request r, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'}, request: r);

http.Response handle(http.Request r) {
  final p = r.url.path, m = r.method, q = Uri.decodeQueryComponent(r.url.query);
  if (p.endsWith('/acquire_call_lock')) {
    lockCalls++;
    final id = 'A${++seq}';
    attempts[id] = {'staff': 'me', 'submitted': false, 'locked': true};
    return json({'ok': true, 'attempt_id': id}, r);
  }
  if (p.endsWith('/branch_has_active_head_tc')) return json(false, r);
  if (p.endsWith('/lead_activity') && m == 'POST') {
    final b = jsonDecode(r.body);
    for (final row in b is List ? b : [b]) {
      activity.add('${(row as Map)['kind']}');
    }
    return json([], r, 201);
  }
  if (p.endsWith('/functions/v1/livekit-call')) {
    final body = Map<String, dynamic>.from(jsonDecode(r.body) as Map);
    callServer.add(body);
    if (callServerStatus != 200) return json(callServerError ?? {'message': 'down'}, r, callServerStatus);
    if (body['action'] == 'end') return json({'ok': true}, r);
    return json({
      'url': 'wss://calls.example.com',
      'room': 'crm-${body['call_attempt_id']}',
      'call_attempt_id': body['call_attempt_id'],
      'staff_token': 'st',
      'customer_token': 'ct',
    }, r);
  }
  if (p.endsWith('/call_attempts')) {
    final byId = RegExp(r'(?:^|&)id=eq\.([^&]+)').firstMatch(q)?.group(1);
    if (m == 'GET' && byId == null) {
      listQuery = q;
      return json([
        for (final e in attempts.entries)
          if (e.value['submitted'] == true)
            {
              'id': e.key,
              'created_at': e.value['createdAt'] ?? '2026-12-15T04:30:00Z',
              'submitted_at': e.value['submittedAt'] ?? '2026-12-15T04:36:00Z',
              'outcome': e.value['outcome'],
            }
      ], r);
    }
    if (m == 'GET') {
      final a = attempts[byId];
      if (a == null) return json([], r);
      return json([
        {'id': byId, 'submitted_at': a['submitted'] == true ? '2026-12-14T10:00:00Z' : null, 'outcome': a['outcome'], 'remarks': a['remarks']}
      ], r);
    }
    if (m != 'PATCH') return json([], r);
    final body = jsonDecode(r.body) as Map<String, dynamic>;
    if (byId == null) {
      if (failNextRelease) {
        failNextRelease = false;
        return json({'message': 'upstream timeout'}, r, 504);
      }
      leadWideUpdates.add(body);
      return json([], r);
    }
    final a = attempts[byId];
    if (a == null || a['submitted'] == true || !q.contains('submitted_at=is.null')) return json([], r);
    a
      ..['submitted'] = body.containsKey('submitted_at')
      ..['outcome'] = body['outcome']
      ..['remarks'] = body['remarks'];
    if (loseNextSaveAnswer) {
      loseNextSaveAnswer = false;
      return json({'message': 'upstream timeout'}, r, 504);
    }
    return json([
      {'id': byId}
    ], r);
  }
  if (p.endsWith('/leads')) {
    if (m == 'PATCH') {
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      if (body['status'] is String) leadStatus = body['status'] as String;
      return json([
        {'id': 'L'}
      ], r);
    }
    return json({
      'id': 'L',
      'client_id': 'c',
      'branch_id': 'b',
      'name': 'N',
      'phone': '9876543210',
      'status': leadStatus,
      'source': 'Facebook',
      'assigned_to': 'me',
      'created_at': '2026-11-01T00:00:00Z',
      'call_attempts': 0,
    }, r);
  }
  if (m == 'POST') return http.Response('', 201, request: r);
  return json([], r);
}

Lead sampleLead() => Lead.fromJson({
      'id': 'L',
      'client_id': 'c',
      'branch_id': 'b',
      'name': 'N',
      'phone': '9876543210',
      'phone_visible': true,
      'status': 'New',
      'source': 'Facebook',
      'assigned_to': 'me',
      'created_at': '2026-11-01T00:00:00Z',
    });

int get savedCount => attempts.values.where((a) => a['submitted'] == true).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await Supabase.initialize(
        url: 'https://x.supabase.co',
        publishableKey: 'k',
        httpClient: MockClient((r) async => handle(r)),
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    attempts = {};
    lockCalls = 0;
    leadWideUpdates = [];
    failNextRelease = false;
    loseNextSaveAnswer = false;
    callServer = [];
    activity = [];
    callServerStatus = 200;
    callServerError = null;
    leadStatus = 'New';
  });

  test('restart keeps the attempt: the save goes to the attempt the Call button opened', () async {
    await LeadRepository(FakeAuth()).startCall('L');
    final opened = attempts.keys.single;

    // The app is closed mid-call and opened again: a new repository.
    await LeadRepository(FakeAuth()).logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer');

    expect(attempts[opened]!['submitted'], isTrue);
    expect(lockCalls, 1, reason: 'no second attempt may be opened');
    expect(savedCount, 1);
  });

  test('retry does not create a second attempt when the first save landed but its answer was lost', () async {
    final repo = LeadRepository(FakeAuth());
    await repo.startCall('L');
    loseNextSaveAnswer = true;

    await expectLater(
        repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer'), throwsA(isA<AppException>()));
    await repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer');

    expect(lockCalls, 1);
    expect(savedCount, 1, reason: 'one intended call is one ledger row');
  });

  test('a different outcome after an earlier saved call still opens a new attempt', () async {
    final repo = LeadRepository(FakeAuth());
    await repo.startCall('L');
    loseNextSaveAnswer = true;
    await expectLater(
        repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer'), throwsA(isA<AppException>()));

    await repo.logCall(lead: sampleLead(), outcome: 'Busy', remarks: 'line busy now');

    expect(lockCalls, 2);
    expect(savedCount, 2);
  });

  test('a failed lock release after the save does not fail the save (no second counted call)', () async {
    final repo = LeadRepository(FakeAuth());
    await repo.startCall('L');
    failNextRelease = true;

    await repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer');

    expect(savedCount, 1);
    expect(lockCalls, 1, reason: 'no retry, so no second attempt');
  });

  test('saving does not stamp the other open attempts on the lead as saved calls', () async {
    attempts['OLD'] = {'staff': 'me', 'submitted': false, 'locked': true};
    final repo = LeadRepository(FakeAuth());
    await repo.startCall('L');

    await repo.logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer');

    expect(savedCount, 1);
    expect(attempts['OLD']!['submitted'], isFalse);
    expect(leadWideUpdates, isNotEmpty, reason: 'leftover locks are still released');
    for (final u in leadWideUpdates) {
      expect(u.keys.toSet(), {'locked_until'});
      expect(u['locked_until'], isNull);
    }
  });

  test('openAttemptId returns the attempt the Call button opened, without a new lock', () async {
    final repo = LeadRepository(FakeAuth());
    await repo.startCall('L');
    expect(await repo.openAttemptId('L'), attempts.keys.single);
    expect(lockCalls, 1);
  });

  test('sign-out clears the stored attempts', () async {
    await LeadRepository(FakeAuth()).startCall('L');
    expect(await const OpenAttemptStore().get('me', 'L'), isNotNull);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('recording_uploads', '[]');

    await AuthRepository().signOut();

    expect(await const OpenAttemptStore().get('me', 'L'), isNull);
    expect(prefs.getString('recording_uploads'), isNull, reason: 'waiting uploads are not sent for the next person');
  });

  test('closing a sale saves the attempt the Call button opened as Sale Closed, and only releases the others', () async {
    attempts['OLD'] = {'staff': 'me', 'submitted': false, 'locked': true};
    final repo = LeadRepository(FakeAuth());
    await repo.startCall('L');
    final opened = attempts.keys.firstWhere((k) => k != 'OLD');

    await repo.closeSale(leadId: 'L', reason: 'Vehicle Delivered', finalRemark: 'Customer took delivery today');

    expect(attempts[opened]!['submitted'], isTrue);
    expect(attempts[opened]!['outcome'], 'Sale Closed');
    expect(attempts['OLD']!['submitted'], isFalse);
    expect(savedCount, 1);
  });

  test('an attempt stored more than 2 hours ago is not reused', () async {
    attempts['STALE'] = {'staff': 'me', 'submitted': false, 'locked': false};
    final threeHoursAgo = DateTime.now().subtract(const Duration(hours: 3)).millisecondsSinceEpoch;
    SharedPreferences.setMockInitialValues({'open_attempt:me:L': 'STALE|$threeHoursAgo'});

    await LeadRepository(FakeAuth()).logCall(lead: sampleLead(), outcome: 'Not Answered', remarks: 'rang, no answer');

    expect(attempts['STALE']!['submitted'], isFalse);
    expect(lockCalls, 1);
    expect(savedCount, 1);
  });

  group('lastSavedCall', () {
    test('an answered call remembers its attempt and when Call was tapped', () async {
      final repo = LeadRepository(FakeAuth());
      final tapped = DateTime.now();
      await repo.startCall('L');
      final opened = attempts.keys.single;
      await repo.logCall(lead: sampleLead(), outcome: 'Interested', remarks: 'wants a test drive', nextFollowup: DateTime.now().add(const Duration(days: 1)));

      final c = repo.lastSavedCall('L')!;
      expect(c.attemptId, opened);
      expect(c.leadId, 'L');
      expect(c.phone, '9876543210');
      expect(c.outcome, 'Interested');
      expect(c.answered, isTrue);
      expect(c.startedAt.difference(tapped).inSeconds.abs(), lessThanOrEqualTo(1));
      expect(c.savedAt.isBefore(c.startedAt), isFalse);
    });

    test('a busy line is not an answered call', () async {
      final repo = LeadRepository(FakeAuth());
      await repo.startCall('L');
      await repo.logCall(lead: sampleLead(), outcome: 'Busy', remarks: 'line busy now');
      expect(repo.lastSavedCall('L')!.answered, isFalse);
    });

    test('without a Call tap the call starts when it was saved', () async {
      final repo = LeadRepository(FakeAuth());
      await repo.logCall(lead: sampleLead(), outcome: 'Connected', remarks: 'spoke briefly', nextFollowup: DateTime.now().add(const Duration(days: 1)));
      final c = repo.lastSavedCall('L')!;
      expect(c.startedAt, c.savedAt);
    });

    test('nothing saved, nothing remembered', () {
      expect(LeadRepository(FakeAuth()).lastSavedCall('L'), isNull);
    });
  });

  group('app calls (livekit-call)', () {
    test('start asks the call server for the attempt the lock opened, and keeps it across a restart', () async {
      final pass = await LeadRepository(FakeAuth()).startAppCall('L');
      final opened = attempts.keys.single;
      expect(callServer.single, {'action': 'start', 'call_attempt_id': opened});
      expect(pass.attemptId, opened);
      expect(pass.staffToken, 'st');

      // App closed and opened again before saving.
      await LeadRepository(FakeAuth()).logCall(lead: sampleLead(), outcome: 'Connected', remarks: 'talked in the app', nextFollowup: DateTime.now().add(const Duration(days: 1)));
      expect(attempts[opened]!['submitted'], isTrue);
      expect(lockCalls, 1);
    });

    test("the server's own message is shown as sent", () async {
      callServerStatus = 409;
      callServerError = {'error': 'This call already has a result.'};
      await expectLater(LeadRepository(FakeAuth()).startAppCall('L'),
          throwsA(isA<AppException>().having((e) => e.message, 'message', 'This call already has a result.')));
    });

    test('server down: "The call server did not respond. Retry."', () async {
      callServerStatus = 503;
      await expectLater(LeadRepository(FakeAuth()).startAppCall('L'),
          throwsA(isA<AppException>().having((e) => e.message, 'message', 'The call server did not respond. Retry.')));
    });

    test('a start the call server refused leaves no "call" on the timeline', () async {
      callServerStatus = 503;
      await expectLater(LeadRepository(FakeAuth()).startAppCall('L'), throwsA(isA<AppException>()));
      expect(activity, isNot(contains('call_clicked')));
    });

    test('a started app call writes the call to the timeline', () async {
      await LeadRepository(FakeAuth()).startAppCall('L');
      expect(activity, contains('call_clicked'));
    });

    test('abandoning an app call that never connected releases its attempt', () async {
      final repo = LeadRepository(FakeAuth());
      await repo.startAppCall('L');
      final abandoned = attempts.keys.single;
      await repo.abandonAppCall('L');
      expect(leadWideUpdates.last, {'locked_until': null});

      // A later Log call (even after a restart) must not reuse it as an app call.
      final again = LeadRepository(FakeAuth());
      await again.logCall(lead: sampleLead(), outcome: 'Connected', remarks: 'called from my phone', nextFollowup: DateTime.now().add(const Duration(days: 1)));
      expect(attempts[abandoned]!['submitted'], isFalse);
      expect(again.lastSavedCall('L')!.viaApp, isFalse);
    });

    test('end tells the call server which attempt ended', () async {
      await LeadRepository(FakeAuth()).endAppCall('A1');
      expect(callServer.single, {'action': 'end', 'call_attempt_id': 'A1'});
    });

    test('a result saved after an app call is marked as an app call, also after a restart', () async {
      await LeadRepository(FakeAuth()).startAppCall('L');
      final repo = LeadRepository(FakeAuth());
      await repo.logCall(lead: sampleLead(), outcome: 'Connected', remarks: 'talked in the app', nextFollowup: DateTime.now().add(const Duration(days: 1)));
      expect(repo.lastSavedCall('L')!.viaApp, isTrue);
    });

    test('a result saved after a SIM call is not an app call', () async {
      final repo = LeadRepository(FakeAuth());
      await repo.startCall('L');
      await repo.logCall(lead: sampleLead(), outcome: 'Connected', remarks: 'talked on the phone', nextFollowup: DateTime.now().add(const Duration(days: 1)));
      expect(repo.lastSavedCall('L')!.viaApp, isFalse);
    });
  });

  group('attachable calls (add a recording later)', () {
    final now = DateTime.utc(2026, 12, 15, 6);
    test("this person's answered calls on the lead from the last 48 h, newest first", () async {
      attempts = {
        'a1': {'submitted': true, 'outcome': 'Interested', 'createdAt': '2026-12-15T04:30:00Z', 'submittedAt': '2026-12-15T04:36:00Z'},
        'a2': {'submitted': true, 'outcome': 'Busy'},
        'a3': {'submitted': true, 'outcome': 'Connected', 'submittedAt': '2026-12-13T01:00:00Z'},
        'a4': {'submitted': false, 'outcome': null},
        'a5': {'submitted': true, 'outcome': 'Call Back', 'createdAt': '2026-12-15T05:00:00Z', 'submittedAt': '2026-12-15T05:10:00Z'},
      };
      final calls = await LeadRepository(FakeAuth()).attachableCalls(sampleLead(), now: now);
      expect(calls.map((c) => c.attemptId), ['a5', 'a1']);
      expect(listQuery, allOf(contains('lead_id=eq.L'), contains('staff_id=eq.me'), contains('submitted_at=gte.')));
      final a1 = calls.last;
      expect((a1.leadId, a1.phone, a1.outcome), ('L', '9876543210', 'Interested'));
      expect(a1.startedAt, DateTime.utc(2026, 12, 15, 4, 30));
      expect(a1.savedAt, DateTime.utc(2026, 12, 15, 4, 36));
    });
      test('a call saved without a Call tap looks back from the save, like the live sheet does', () async {
      attempts = {
        'a1': {'submitted': true, 'outcome': 'Interested', 'createdAt': '2026-12-15T04:35:59.400Z', 'submittedAt': '2026-12-15T04:36:00Z'},
      };
      final c = (await LeadRepository(FakeAuth()).attachableCalls(sampleLead(), now: now)).single;
      expect(c.startedAt, c.savedAt, reason: 'created at save time: no tap, so search the 15 minutes before saving');
    });

    test('a very old open attempt never stretches the search back to earlier calls', () async {
      attempts = {
        'a1': {'submitted': true, 'outcome': 'Interested', 'createdAt': '2026-12-14T20:00:00Z', 'submittedAt': '2026-12-15T04:36:00Z'},
      };
      final c = (await LeadRepository(FakeAuth()).attachableCalls(sampleLead(), now: now)).single;
      expect(c.startedAt, c.savedAt.subtract(const Duration(hours: 2)));
    });
});
}
