import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/load_state.dart';
import '../../core/widgets.dart';
import '../../models/app_user.dart';
import '../../models/lead.dart';
import '../../repositories/lead_repository.dart';
import '../leads/lead_list_page.dart';
import 'sheets.dart';

class LeadDetailCubit extends Cubit<LoadState<LeadDetail>> {
  final LeadRepository _repo;
  final String leadId;
  LeadDetailCubit(this._repo, this.leadId) : super(const Loading());

  Future<void> load({bool silent = false}) async {
    if (!silent) emit(const Loading());
    try {
      emit(Loaded(await _repo.detail(leadId)));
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
class _LeadDetailViewState extends State<_LeadDetailView> with WidgetsBindingObserver {
  bool _waitingForCallReturn = false;
  bool _busy = false;

  LeadRepository get _repo => context.read<LeadRepository>();
  LeadDetailCubit get _cubit => context.read<LeadDetailCubit>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingForCallReturn) {
      _waitingForCallReturn = false;
      final s = _cubit.state;
      if (s is Loaded<LeadDetail>) _openOutcome(s.data.lead);
    }
  }

  /// Runs an action, shows the server's message on failure, reloads on success.
  Future<void> _run(Future<void> Function() action, {String? success}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (success != null && mounted) showSnack(context, success);
      await _cubit.load(silent: true);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _call(Lead lead) async {
    setState(() => _busy = true);
    try {
      final phone = await _repo.startCall(lead.id);
      _waitingForCallReturn = true;
      final ok = await launchUrl(Uri(scheme: 'tel', path: phone));
      if (!ok) {
        _waitingForCallReturn = false;
        if (mounted) _openOutcome(lead); // no dialer (tablet/emulator): log directly
      }
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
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
    final digits = (lead.phone ?? '').replaceAll(RegExp(r'\D'), '');
    await launchUrl(Uri.parse('https://wa.me/$digits'), mode: LaunchMode.externalApplication);
  }

  Future<void> _openOutcome(Lead lead) async {
    final needsClosure = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      builder: (_) => CallOutcomeSheet(lead: lead, repo: _repo),
    );
    if (!mounted) return;
    await _cubit.load(silent: true);
    if (needsClosure == true && mounted) await _openClose(lead);
  }

  Future<void> _openUpdate(Lead lead, {bool reopen = false}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => UpdateStatusSheet(lead: lead, repo: _repo, reopen: reopen),
    );
    if (saved == true) await _cubit.load(silent: true);
  }

  Future<void> _openClose(Lead lead) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CloseSaleSheet(lead: lead, repo: _repo),
    );
    if (saved == true) await _cubit.load(silent: true);
  }

  Future<void> _openAssign(Lead lead) async {
    final userId = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => PickerSheet(
        title: 'Assign to',
        loader: () => _repo.branchTelecallers(lead),
        emptyText: 'No active telecallers in this branch',
      ),
    );
    if (userId != null) await _run(() => _repo.assign(lead.id, userId), success: 'Lead assigned');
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
        appBar: AppBar(title: Text(state is Loaded<LeadDetail> ? state.data.lead.name : 'Lead')),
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
                  const SizedBox(height: 12),
                  _actions(d),
                  const SizedBox(height: 16),
                  Text('Timeline', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  if (d.timeline.isEmpty) const Text('Nothing yet'),
                  for (final t in d.timeline) _timelineRow(t),
                ],
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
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
          onPressed: _busy ? null : () => _call(l),
          icon: const Icon(Icons.call),
          label: const Text('Call'),
        ),
        OutlinedButton.icon(
          onPressed: () => _whatsApp(l),
          icon: const Icon(Icons.chat),
          label: const Text('WhatsApp'),
        ),
      ],
      if (can.work) ...[
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _openOutcome(l),
          icon: const Icon(Icons.edit_note),
          label: const Text('Log call'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _openUpdate(l),
          icon: const Icon(Icons.swap_horiz),
          label: const Text('Update status'),
        ),
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _openClose(l),
          icon: const Icon(Icons.verified),
          label: const Text('Close sale'),
        ),
      ],
      if (can.assign)
        OutlinedButton.icon(
          onPressed: _busy ? null : () => _openAssign(l),
          icon: const Icon(Icons.person_add),
          label: const Text('Assign'),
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
