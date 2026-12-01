import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets.dart';
import '../../models/app_user.dart';
import '../../models/calendar.dart';
import '../../models/lead.dart';
import '../../models/work_queue.dart';
import '../../repositories/lead_repository.dart';
import '../dashboard/widgets/kit.dart';
import '../lead_detail/call_flow.dart';
import '../lead_detail/lead_detail_page.dart';
import '../work_queue/work_card.dart';
import 'calendar_cubit.dart';

class CalendarPage extends StatelessWidget {
  final AppUser user;
  const CalendarPage({super.key, required this.user});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) => CalendarCubit(context.read<LeadRepository>().calendar)..load(),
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
  CalendarCubit get _cubit => context.read<CalendarCubit>();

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
  Widget build(BuildContext context) => BlocBuilder<CalendarCubit, CalendarState>(
        builder: (context, s) => CalendarView(
          state: s,
          today: _cubit.today,
          busy: callBusy,
          onMode: _cubit.setMode,
          onDay: _cubit.select,
          onMove: _cubit.moveBy,
          onToday: _cubit.goToday,
          onReload: _cubit.load,
          onOpen: _open,
          onCall: callLead,
          onComplete: openOutcome,
          onReschedule: openReschedule,
        ),
      );
}

/// Pure layout.
class CalendarView extends StatelessWidget {
  final CalendarState state;
  final DateTime today;
  final bool busy;
  final void Function(CalendarMode) onMode;
  final void Function(DateTime) onDay;
  final void Function(int) onMove;
  final VoidCallback onToday;
  final Future<void> Function() onReload;
  final void Function(Lead) onOpen, onCall, onComplete, onReschedule;

  const CalendarView({
    super.key, required this.state, required this.today, this.busy = false, required this.onMode, required this.onDay, required this.onMove,
    required this.onToday, required this.onReload, required this.onOpen, required this.onCall, required this.onComplete, required this.onReschedule,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Calendar'),
          actions: [IconButton(tooltip: 'Go to today', onPressed: onToday, icon: const Icon(Icons.today))],
        ),
        body: Column(children: [
          if (state.shown != null && (state.loading || busy)) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: LayoutBuilder(builder: (context, box) {
              final head = _head(context);
              final items = _items(context);
              if (box.maxWidth >= 700 && state.mode != CalendarMode.day) {
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(
                      width: box.maxWidth * 0.45, child: SingleChildScrollView(padding: const EdgeInsets.all(16), child: Column(children: head))),
                  const VerticalDivider(width: 1),
                  Expanded(child: _scroll(items)),
                ]);
              }
              return _scroll([Column(children: head), ...items]);
            }),
          ),
        ]),
      );

  Widget _scroll(List<Widget> children) => RefreshIndicator(
        onRefresh: onReload,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          itemCount: children.length,
          itemBuilder: (_, i) => Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: children[i])),
        ),
      );

  List<Widget> _head(BuildContext context) {
    final d = state.day;
    final unit = state.mode.name;
    final week = weekOf(d);
    final title = switch (state.mode) {
      CalendarMode.day => DateFormat('EEE, d MMM yyyy').format(d),
      CalendarMode.week => '${DateFormat('d MMM').format(week.first)} – ${DateFormat('d MMM yyyy').format(week.last)}',
      CalendarMode.month => DateFormat('MMMM yyyy').format(d),
    };
    bool can(int step) => inWindow(
        step < 0 && state.mode == CalendarMode.month
            ? DateTime.utc(d.year, d.month, 0)
            : step > 0 && state.mode == CalendarMode.month
                ? DateTime.utc(d.year, d.month + 1)
                : DateTime.utc(d.year, d.month, d.day + step),
        today);
    return [
      Wrap(spacing: 8, runSpacing: 4, alignment: WrapAlignment.center, children: [
        for (final m in CalendarMode.values)
          ChoiceChip(
              label: Text(const {CalendarMode.day: 'Day', CalendarMode.week: 'Week', CalendarMode.month: 'Month'}[m]!),
              selected: state.mode == m, onSelected: (_) => onMode(m)),
      ]),
      const SizedBox(height: 4),
      Row(children: [
        IconButton(tooltip: 'Previous $unit', onPressed: can(-1) ? () => onMove(-1) : null, icon: const Icon(Icons.chevron_left)),
        Expanded(child: Semantics(header: true, liveRegion: true, child: Text(title, textAlign: TextAlign.center, style: Ds.cardTitle(context)))),
        IconButton(tooltip: 'Next $unit', onPressed: can(1) ? () => onMove(1) : null, icon: const Icon(Icons.chevron_right)),
      ]),
      if (state.mode != CalendarMode.day) ...[
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: Row(children: [
            for (final n in ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(child: Center(child: FittedBox(child: Text(n, style: Ds.caption(context))))),
          ]),
        ),
        const SizedBox(height: 4),
        for (final row in state.mode == CalendarMode.week ? [week] : [for (var i = 0; i < 42; i += 7) monthGrid(d).sublist(i, i + 7)])
          Row(children: [for (final x in row) Expanded(child: _cell(context, x))]),
      ],
      const SizedBox(height: 12),
    ];
  }

  Widget _cell(BuildContext context, DateTime d) {
    final k = context.colors;
    final data = state.shown;
    final n = data?.on(d).length;
    final late = data?.overdueOn(d) ?? 0;
    final selected = d == state.day;
    final other = state.mode == CalendarMode.month && d.month != state.day.month;
    final enabled = inWindow(d, today);
    final count = n == null ? 'not loaded' : (n == 0 ? 'no follow-ups' : '$n follow-up${n == 1 ? '' : 's'}');
    final color = late > 0 ? k.warningText : k.goldText;
    return Semantics(
      button: true, selected: selected, enabled: enabled, excludeSemantics: true,
      onTap: enabled ? () => onDay(d) : null,
      label: '${DateFormat('d MMMM').format(d)}, $count${late > 0 ? ', $late overdue' : ''}${d == today ? ', today' : ''}',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: enabled ? () => onDay(d) : null,
        child: Container(
          height: 52,
          margin: const EdgeInsets.all(1),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          decoration: BoxDecoration(
            color: selected ? k.gold.withValues(alpha: 0.18) : null,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? k.gold : (d == today ? k.borderStrong : Colors.transparent)),
          ),
          child: Column(children: [
            Expanded(child: FittedBox(child: Text('${d.day}', style: Ds.body(context, !enabled || other ? k.muted.withValues(alpha: enabled ? 1 : 0.5) : k.text)))),
            SizedBox(
              height: 16,
              child: n == null || n == 0
                  ? null
                  : FittedBox(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(9)),
                        child: Text('$n', style: Ds.caption(context, color)),
                      ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }

  List<Widget> _items(BuildContext context) {
    final data = state.shown;
    if (data == null) {
      return [
        if (state.error != null)
          ErrorView(message: state.error!, onRetry: onReload)
        else
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
      ];
    }
    final days = state.mode == CalendarMode.week ? weekOf(state.day) : [state.day];
    final out = <Widget>[
      if (state.error != null)
        Row(children: [
          Expanded(child: Text('Could not refresh. Showing the earlier calendar.', style: Ds.caption(context, context.colors.dangerText))),
          TextButton(onPressed: onReload, child: const Text('Retry')),
        ]),
      if (data.capped)
        Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Too many follow-ups this month. Only the earliest are shown.', style: Ds.caption(context, context.colors.warningText))),
    ];
    var any = false;
    for (final d in days) {
      final items = data.on(d);
      if (items.isEmpty && days.length > 1) continue;
      any = true;
      out.add(SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Semantics(
              header: true,
              child: Text('${d == today ? 'Today, ' : ''}${DateFormat('EEE d MMM').format(d)} · ${items.length}', style: Ds.body(context, context.colors.muted))),
        ),
      ));
      if (items.isEmpty) out.add(const EmptyNote('No follow-ups on this day.'));
      for (final WorkItem w in items) {
        out.add(Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: WorkCard(
              item: w, late: w.reason == 'Follow-up overdue', busy: busy, onOpen: onOpen, onCall: onCall, onComplete: onComplete, onReschedule: onReschedule),
        ));
      }
    }
    if (!any) out.add(const EmptyNote('No follow-ups this week.'));
    return out;
  }
}
