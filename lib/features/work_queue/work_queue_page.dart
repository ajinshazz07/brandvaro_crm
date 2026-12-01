import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets.dart';
import '../../models/app_user.dart';
import '../../models/lead.dart';
import '../../models/work_queue.dart';
import '../../repositories/lead_repository.dart';
import '../dashboard/widgets/kit.dart';
import '../lead_detail/call_flow.dart';
import '../lead_detail/lead_detail_page.dart';
import '../leads/lead_list_page.dart' show StatusChip;
import 'work_queue_cubit.dart';

class WorkQueuePage extends StatelessWidget {
  final AppUser user;
  const WorkQueuePage({super.key, required this.user});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) => WorkQueueCubit(context.read<LeadRepository>().workQueue)..load(),
        child: _Body(user: user),
      );
}

class _Body extends StatefulWidget {
  final AppUser user;
  const _Body({required this.user});
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> with WidgetsBindingObserver, CallFlow<_Body> {
  WorkQueueCubit get _cubit => context.read<WorkQueueCubit>();

  @override
  LeadRepository get leadRepo => context.read<LeadRepository>();
  @override
  Future<void> onLeadSaved() => _cubit.load();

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
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) _cubit.refreshIfOld();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    onResumed(state);
    if (state == AppLifecycleState.resumed && TickerMode.valuesOf(context).enabled) _cubit.refreshIfOld();
  }

  Future<void> _open(Lead lead) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => LeadDetailPage(leadId: lead.id, user: widget.user)));
    if (mounted) _cubit.load();
  }

  @override
  Widget build(BuildContext context) => BlocBuilder<WorkQueueCubit, WorkQueueState>(
        builder: (context, s) => WorkQueueView(
          state: s,
          busy: callBusy,
          onReload: _cubit.load,
          onOpen: _open,
          onCall: callLead,
          onComplete: openOutcome,
          onReschedule: openReschedule,
        ),
      );
}

/// Pure layout.
class WorkQueueView extends StatelessWidget {
  final WorkQueueState state;
  final bool busy;
  final Future<void> Function() onReload;
  final void Function(Lead) onOpen, onCall, onComplete, onReschedule;
  const WorkQueueView({
    super.key, required this.state, this.busy = false, required this.onReload, required this.onOpen, required this.onCall,
    required this.onComplete, required this.onReschedule,
  });

  @override
  Widget build(BuildContext context) {
    final q = state.data;
    String tab(String name, List<WorkItem>? items) => items == null ? name : '$name (${items.length}${q!.capped ? '+' : ''})';
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Today & Missed'),
          bottom: TabBar(tabs: [
            Tab(child: FittedBox(child: Text(tab('Today', q?.today)))),
            Tab(child: FittedBox(child: Text(tab('Missed', q?.missed)))),
          ]),
        ),
        body: Column(children: [
          if (q != null && (state.loading || busy)) const LinearProgressIndicator(minHeight: 2),
          if (q != null && state.error != null)
            Material(
              color: context.colors.danger.withValues(alpha: 0.12),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(child: Text('Could not refresh. Showing the earlier list.', style: Ds.caption(context, context.colors.text))),
                  TextButton(onPressed: onReload, child: const Text('Retry')),
                ]),
              ),
            ),
          Expanded(
            child: q == null
                ? (state.error == null
                    ? const Center(child: CircularProgressIndicator())
                    : SingleChildScrollView(child: ErrorView(message: state.error!, onRetry: onReload)))
                : TabBarView(children: [
                    _list(context, q.today, 'Nothing due today. Great work.'),
                    _list(context, q.missed, 'No missed work. Keep it up.'),
                  ]),
          ),
        ]),
      ),
    );
  }

  Widget _list(BuildContext context, List<WorkItem> items, String empty) => RefreshIndicator(
        onRefresh: onReload,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          itemCount: items.isEmpty ? 1 : items.length,
          itemBuilder: (context, i) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: items.isEmpty
                  ? Padding(padding: const EdgeInsets.only(top: 80), child: EmptyNote(empty))
                  : Padding(padding: const EdgeInsets.only(bottom: 12), child: _card(context, items[i])),
            ),
          ),
        ),
      );

  Widget _card(BuildContext context, WorkItem w) {
    final k = context.colors;
    final l = w.lead;
    final late = w.when.isBefore(DateTime.now()) && state.data!.missed.contains(w);
    final info = [if (l.model != null) l.model!, if (l.branchName != null) l.branchName!, if (l.assigneeName != null) l.assigneeName!].join(' · ');
    final style = OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10));
    return Panel(
      tone: late ? k.warning : null,
      edgeOnly: true,
      onTap: () => onOpen(l),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, runSpacing: 4, children: [
          Text(l.name, style: Ds.cardTitle(context)),
          StatusChip(status: l.status, temperature: l.temperature),
        ]),
        const SizedBox(height: 4),
        Text('${w.reason} · ${fmtDateTime(w.when)}', style: Ds.caption(context, late ? k.warningText : k.goldText)),
        if (info.isNotEmpty) Text(info, style: Ds.caption(context)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (w.can.work && l.phoneVisible && (l.phone ?? '').isNotEmpty)
            FilledButton.icon(onPressed: busy ? null : () => onCall(l), icon: const Icon(Icons.call, size: 18), label: const Text('Call')),
          // A remark or a new date does not count as first contact.
          if (w.can.work && !w.needsFirstContact)
            OutlinedButton.icon(
                style: style, onPressed: busy ? null : () => onReschedule(l), icon: const Icon(Icons.event, size: 18), label: const Text('Reschedule')),
          if (w.can.work)
            OutlinedButton.icon(
                style: style, onPressed: busy ? null : () => onComplete(l), icon: const Icon(Icons.check, size: 18), label: const Text('Complete')),
          if (!w.can.work) OutlinedButton(style: style, onPressed: () => onOpen(l), child: Text(w.can.pick ? 'Open to pick' : 'Open')),
        ]),
      ]),
    );
  }
}
