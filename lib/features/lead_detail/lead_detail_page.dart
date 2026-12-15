import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/load_state.dart';
import '../../core/utils/lead_rules.dart';
import '../../core/widgets.dart';
import '../../models/app_user.dart';
import '../../models/lead.dart';
import '../../repositories/lead_repository.dart';
import '../leads/lead_list_page.dart';
import '../call/call_line.dart';
import '../recordings/upload/attachable_calls_card.dart';
import 'call_flow.dart';
import 'lead_share.dart';
import 'sheets.dart';

class LeadDetailCubit extends Cubit<LoadState<LeadDetail>> {
  final LeadRepository _repo;
  final String leadId;
  LeadDetailCubit(this._repo, this.leadId) : super(const Loading());

  Future<void> load({bool silent = false}) async {
    if (!silent) emit(const Loading());
    try {
      emit(Loaded(await _repo.detail(leadId)));
    } on NotAvailableException catch (e) {
      emit(Failed(e.message, canRetry: false));
    } on AppException catch (e) {
      emit(Failed(e.message));
    }
  }
}

class LeadDetailPage extends StatelessWidget {
  final String leadId;
  final AppUser user;
  const LeadDetailPage({super.key, required this.leadId, required this.user});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) => LeadDetailCubit(context.read<LeadRepository>(), leadId)..load(),
        child: const _LeadDetailView(),
      );
}

class _LeadDetailView extends StatefulWidget {
  const _LeadDetailView();

  @override
  State<_LeadDetailView> createState() => _LeadDetailViewState();
}

/// Call flow (blueprint section 4):
/// tap Call → server takes the 90 s lock and returns the number → dialer opens
/// → when the user comes back to the app, the outcome sheet opens by itself.
class _LeadDetailViewState extends State<_LeadDetailView> with WidgetsBindingObserver, CallFlow<_LeadDetailView> {
  bool _busy = false;

  LeadRepository get _repo => context.read<LeadRepository>();
  LeadDetailCubit get _cubit => context.read<LeadDetailCubit>();

  @override
  void initState() {
    super.initState();
    startCallFlow();
  }

  @override
  void dispose() {
    stopCallFlow();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => onResumed(state);

  @override
  LeadRepository get leadRepo => _repo;

  @override
  Future<void> onLeadSaved() => _cubit.load(silent: true);

  /// Runs an action, shows the server's message on failure, and reloads
  /// either way: a refusal (say, someone else picked the lead first) means
  /// what is on screen is out of date.
  Future<void> _run(Future<void> Function() action, {String? success}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (success != null && mounted) showSnack(context, success);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) await _cubit.load(silent: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _whatsApp(Lead lead) async {
    try {
      await _repo.whatsAppClicked(lead.id);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message);
      return;
    }
    // Show the new "WhatsApp button tapped" entry without reopening the lead.
    unawaited(_cubit.load(silent: true));
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse('https://wa.me/${whatsAppNumber(lead.phone)}'),
          mode: LaunchMode.externalApplication);
    } catch (_) {
      // No app on this phone can open the link.
    }
    if (!opened && mounted) showSnack(context, 'Could not open WhatsApp on this phone.');
  }

  Future<void> _share(Lead lead) async {
    try {
      await shareLeadText(leadShareText(lead), 'Lead: ${lead.name}');
    } catch (_) {
      if (mounted) showSnack(context, 'Could not open sharing on this phone.');
    }
  }

  Future<void> _openUpdate(Lead lead, {bool reopen = false}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => UpdateStatusSheet(lead: lead, repo: _repo, reopen: reopen),
    );
    if (saved == true) await _cubit.load(silent: true);
  }

  Future<void> _openAssign(Lead lead, LeadPermissions can) async {
    final done = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AssignSheet(lead: lead, repo: _repo, allowQueue: can.release, reasonNeeded: can.reasonNeeded),
    );
    if (done == null || !mounted) return;
    showSnack(context, done);
    await _cubit.load(silent: true);
  }

  Future<void> _openRoute(Lead lead) async {
    final branchId = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => PickerSheet(title: 'Move to branch', loader: () => _repo.routeBranches(lead.clientId), emptyText: 'No branches'),
    );
    if (branchId != null) await _run(() => _repo.route(lead.id, branchId), success: 'Lead routed');
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LeadDetailCubit, LoadState<LeadDetail>>(
      builder: (context, state) => Scaffold(
        appBar: AppBar(
          title: Text(state is Loaded<LeadDetail> ? state.data.lead.name : 'Lead'),
          actions: [
            if (state is Loaded<LeadDetail>)
              IconButton(
                tooltip: 'Share lead',
                icon: const Icon(Icons.share_outlined),
                onPressed: () => _share(state.data.lead),
              ),
          ],
        ),
        body: AsyncBody(
          state: state,
          onRetry: _cubit.load,
          builder: (d) => Stack(children: [
            RefreshIndicator(
              onRefresh: () => _cubit.load(silent: true),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _header(d.lead),
                  if (d.otherCallerUntil != null) _otherCaller(d.otherCallerUntil!),
                  if (d.headTc != null) _headTcCard(d.lead, d.headTc!),
                  const SizedBox(height: 12),
                  _actions(d),
                  // A new saved call raises the lead's call count: reload the card with it.
                  AttachableCallsCard(
                      key: ValueKey('${d.lead.callAttempts}|${d.timeline.length}'), load: () => _repo.attachableCalls(d.lead)),
                  const SizedBox(height: 16),
                  Text('Timeline', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  if (d.timeline.isEmpty) const Text('Nothing yet'),
                  for (final t in d.timeline) _timelineRow(t),
                ],
              ),
            ),
            if (_busy || callBusy) const LinearProgressIndicator(),
          ]),
        ),
      ),
    );
  }

  Widget _header(Lead l) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(l.name, style: Theme.of(context).textTheme.titleLarge)),
              StatusChip(status: l.status, temperature: l.temperature),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              const Icon(Icons.phone, size: 18),
              const SizedBox(width: 6),
              Text(l.phone ?? 'No phone'),
              if (!l.phoneVisible && l.phone != null)
                const Text('  (pick the lead to see the number)', style: TextStyle(fontSize: 12, color: Colors.grey)),
            ]),
            const Divider(),
            _info('Model', l.model),
            _info('Branch', l.branchName ?? 'Needs routing'),
            _info('Assigned to', l.assigneeName ?? 'Nobody'),
            _info('Source', [l.source, if (l.campaign != null) l.campaign].join(' · ')),
            _info('Created', fmtDateTime(l.createdAt)),
            _info('Next follow-up', l.nextFollowup == null ? null : fmtDateTime(l.nextFollowup)),
            _info('Call attempts', '${l.callAttempts}'),
            if (l.firstResponseMins != null) _info('First response', '${l.firstResponseMins} min'),
            if (l.duplicateCount > 0) _info('Enquiries', '${l.duplicateCount + 1} times'),
            if (l.status == 'Sale Closed') _info('Final remark', l.finalRemark),
            if (l.lostReason != null) _info('Lost reason', l.lostReason),
          ]),
        ),
      );

  Widget _otherCaller(DateTime until) => Card(
        margin: const EdgeInsets.only(top: 12),
        color: Theme.of(context).colorScheme.errorContainer,
        child: ListTile(
          leading: const Icon(Icons.phone_locked),
          title: const Text('Someone else is calling this lead'),
          subtitle: Text('Call is available again after ${fmtTime(until)}. Pull down to refresh.'),
        ),
      );

  /// Same steps as the web's Head Telecaller panel.
  Widget _headTcCard(Lead l, HeadTcProgress p) {
    Widget step(bool done, String doneText, String todoText) => ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, color: done ? Colors.green : Colors.orange),
          title: Text(done ? doneText : todoText),
        );
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.headset_mic, size: 20),
            const SizedBox(width: 8),
            Expanded(child: Text('Head Telecaller', style: Theme.of(context).textTheme.titleMedium)),
            if (p.assigned) const Text('Assigned', style: TextStyle(color: Colors.green)),
          ]),
          if (p.pickedByOther)
            const ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.lock),
              title: Text('Another Head Telecaller already picked this lead.'),
            )
          else if (!p.pickedByMe && !p.assigned)
            const ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.info_outline),
              title: Text('Pick this lead first. Only one Head Telecaller can qualify and assign it.'),
            )
          else ...[
            step(true, 'Picked for qualification', ''),
            step(p.called, 'First contact logged', 'Call or WhatsApp the customer'),
            step(p.hasRemark, 'First remark saved', 'Save the first remark (Log call or Update status)'),
            step(p.assigned, 'Assigned to a telecaller', 'Assign to a telecaller'),
            if (p.canMarkCalled)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy ? null : () => _run(() => _repo.markFirstContact(l.id), success: 'First contact logged'),
                  icon: const Icon(Icons.phone_callback),
                  label: const Text('Mark first contact made'),
                ),
              ),
          ],
        ]),
      ),
    );
  }

  Widget _info(String label, String? value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 120, child: Text(label, style: const TextStyle(color: Colors.grey))),
          Expanded(child: Text(value ?? '—')),
        ]),
      );

  Widget _actions(LeadDetail d) {
    final l = d.lead;
    final can = d.can;
    final buttons = <Widget>[
      if (can.pick)
        FilledButton.icon(
          onPressed: _busy ? null : () => _run(() => _repo.pick(l.id), success: 'Lead picked — it is yours now'),
          icon: const Icon(Icons.touch_app),
          label: const Text('Pick this lead'),
        ),
      if (can.work && l.phoneVisible && l.phone != null) ...[
        FilledButton.icon(
          onPressed: _busy || callBusy || d.otherCallerUntil != null ? null : () => callLead(l),
          icon: const Icon(Icons.call),
          label: const Text('Call'),
        ),
        if (appCallsEnabled)
          OutlinedButton.icon(
            onPressed: _busy || callBusy || d.otherCallerUntil != null ? null : () => appCallLead(l),
            icon: const Icon(Icons.headset_mic),
            label: const Text('App call'),
          ),
        OutlinedButton.icon(
          onPressed: () => _whatsApp(l),
          icon: const Icon(Icons.chat),
          label: const Text('WhatsApp'),
        ),
      ],
      if (can.work) ...[
        OutlinedButton.icon(
          onPressed: _busy ? null : () => openOutcome(l),
          icon: const Icon(Icons.edit_note),
          label: const Text('Log call'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _openUpdate(l),
          icon: const Icon(Icons.swap_horiz),
          label: const Text('Update status'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => openCloseSale(l),
          icon: const Icon(Icons.verified),
          label: const Text('Close sale'),
        ),
      ],
      if (can.assign)
        OutlinedButton.icon(
          onPressed: _busy || d.headTc?.canAssign == false ? null : () => _openAssign(l, can),
          icon: const Icon(Icons.person_add),
          label: Text(l.assignedTo == null ? 'Assign' : 'Reassign'),
        ),
      if (can.route)
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _openRoute(l),
          icon: const Icon(Icons.alt_route),
          label: const Text('Route to branch'),
        ),
      if (can.reopen)
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _openUpdate(l, reopen: true),
          icon: const Icon(Icons.replay),
          label: const Text('Reopen'),
        ),
    ];
    if (buttons.isEmpty) return const Text('Read only', style: TextStyle(color: Colors.grey));
    return Wrap(spacing: 8, runSpacing: 8, children: buttons);
  }

  Widget _timelineRow(TimelineItem t) {
    final icon = switch (t.kind) {
      'call' || 'call_logged' || 'call_clicked' || 'head_tc_called' => Icons.call,
      'whatsapp_clicked' || 'whatsapp_logged' => Icons.chat,
      'status' || 'status_change' || 'terminal_transition' => Icons.swap_horiz,
      'remark' || 'remark_added' || 'ai_summary_created' => Icons.notes,
      'follow_up_created' || 'follow_up_completed' => Icons.event,
      'lead_assigned' || 'lead_auto_assigned' || 'head_tc_picked' || 'head_tc_assigned' => Icons.person,
      'closed' => Icons.verified,
      're_enquiry' => Icons.replay,
      _ => Icons.circle_outlined,
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(icon, size: 20),
      title: Text(t.description),
      subtitle: Text('${fmtDateTime(t.createdAt)}${t.userName != null ? ' · ${t.userName}' : ''}'),
    );
  }
}
