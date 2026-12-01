import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/lead_rules.dart';
import '../../../models/dashboard.dart';
import '../dashboard_cubit.dart';
import 'kit.dart';

/// Loading / error / data for one card. Old data stays visible on an error.
class PartView<T> extends StatelessWidget {
  final Part<T> part;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;
  const PartView({super.key, required this.part, required this.onRetry, required this.builder});

  @override
  Widget build(BuildContext context) {
    if (part.loaded) return builder(part.data as T);
    if (part.error == null) {
      return const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Skeleton(width: 180, height: 16), SizedBox(height: 10), Skeleton(width: 120, height: 16),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(part.error!, style: Ds.caption(context)),
      TextButton(onPressed: onRetry, style: TextButton.styleFrom(padding: EdgeInsets.zero), child: const Text('Retry')),
    ]);
  }
}

class HotCard extends StatelessWidget {
  final DashboardCounts? c;
  final bool loading;
  final VoidCallback onTap;
  const HotCard(this.c, {super.key, required this.loading, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    return Panel(
      tone: k.danger, edgeOnly: true, onTap: onTap,
      semantics: 'Hot action required: ${c?.hot ?? 'not available'} leads, ${c?.hotPending ?? 0} need immediate attention',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text('HOT ACTION REQUIRED', style: Ds.label(context))),
          Icon(Icons.local_fire_department_outlined, size: 20, color: k.dangerText),
        ]),
        const SizedBox(height: 8),
        if (loading) const Skeleton() else Text(c == null ? '—' : fmt(c!.hot), style: Ds.value(context)),
        const SizedBox(height: 4),
        if (c != null) Text('${fmt(c!.hotPending)} need immediate attention', style: Ds.caption(context, k.dangerText)),
      ]),
    );
  }
}

class OverdueCard extends StatelessWidget {
  final DashboardCounts? c;
  final bool loading;
  final VoidCallback onTap;
  const OverdueCard(this.c, {super.key, required this.loading, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    return Panel(
      tone: k.warning, edgeOnly: true, onTap: onTap,
      semantics: 'Overdue follow-ups: ${c?.overdue ?? 'not available'}, ${c?.delayed ?? 0} delayed, ${c?.missed ?? 0} missed',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('OVERDUE FOLLOW-UPS', style: Ds.label(context))),
          Icon(Icons.schedule, size: 20, color: k.warningText),
        ]),
        const SizedBox(height: 8),
        if (loading) const Skeleton() else Text(c == null ? '—' : fmt(c!.overdue), style: Ds.value(context)),
        const SizedBox(height: 8),
        if (c != null)
          Wrap(spacing: 8, runSpacing: 6, children: [
            Pill('${fmt(c!.delayed)} delayed', tone: k.warning, color: k.warningText),
            Pill('${fmt(c!.missed)} missed', tone: k.danger, color: k.dangerText),
          ]),
      ]),
    );
  }
}

(Color, Color) bandTone(BuildContext context, String band) {
  final k = context.colors;
  return switch (band) {
    'Excellent' || 'Good' => (k.success, k.successText),
    'Average' => (k.warning, k.warningText),
    _ => (k.danger, k.dangerText),
  };
}

class TeamCard extends StatelessWidget {
  final Part<TeamPerformance?> part;
  const TeamCard(this.part, {super.key});
  @override
  Widget build(BuildContext context) {
    final t = part.data;
    final tone = bandTone(context, t?.band ?? '');
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('TEAM PERFORMANCE', style: Ds.label(context))),
          Icon(Icons.workspace_premium_outlined, size: 20, color: context.colors.goldText),
        ]),
        const SizedBox(height: 8),
        if (part.waiting)
          const Skeleton()
        else
          Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(t == null ? '—' : '${t.score}', style: Ds.value(context)),
            if (t != null && t.band.isNotEmpty) Pill(t.band, tone: tone.$1, color: tone.$2),
          ]),
        if (t != null) ...[
          const SizedBox(height: 8),
          Text(
              'Follow-ups done ${t.followupPct.round()}%  ·  Median response ${t.medianMins == null ? '—' : '${t.medianMins!.round()}m'}\n'
              'Coverage ${t.coveragePct.round()}%  ·  Stale picks ${fmt(t.stalePicks)}',
              style: Ds.caption(context)),
        ],
      ]),
    );
  }
}

class ActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final int? value;
  final Color color;
  final VoidCallback onTap;
  const ActionRow(this.icon, this.label, this.value, this.color, {super.key, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    final quiet = (value ?? 0) == 0;
    return Semantics(
      button: true, label: '$label: ${value ?? 'not available'}', excludeSemantics: true, onTap: onTap,
      child: Material(
        color: quiet ? k.secondary.withValues(alpha: 0.5) : Color.alphaBlend(color.withValues(alpha: 0.07), k.card),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10), side: BorderSide(color: quiet ? k.border : color.withValues(alpha: 0.4))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(children: [
                Icon(icon, size: 20, color: quiet ? k.muted : color),
                const SizedBox(width: 12),
                Expanded(child: Text(label, style: Ds.body(context))),
                const SizedBox(width: 8),
                Trail(Text(value == null ? '—' : fmt(value!), style: Ds.cardTitle(context, quiet ? k.muted : color)), max: 72),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class MonthSales extends StatelessWidget {
  final DashboardCounts? c;
  final bool loading;
  final String month;
  final VoidCallback onTap;
  const MonthSales(this.c, {super.key, required this.loading, required this.month, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    final n = c?.closedMtd;
    return Panel(
      tone: k.success, onTap: onTap, semantics: 'This month sales closed, $month: ${n ?? 'not available'}. View',
      child: Row(children: [
        Container(
          width: 40, height: 40,
          decoration: BoxDecoration(
              color: k.success.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10), border: Border.all(color: k.success.withValues(alpha: 0.3))),
          child: Icon(Icons.emoji_events_outlined, size: 22, color: k.successText),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('SALES CLOSED · ${month.toUpperCase()}', style: Ds.label(context)),
            const SizedBox(height: 4),
            if (loading) const Skeleton(width: 80, height: 22) else Text(n == null ? '—' : '${fmt(n)} ${n == 1 ? 'sale' : 'sales'}', style: Ds.cardTitle(context, k.successText)),
          ]),
        ),
        Icon(Icons.chevron_right, color: k.successText),
      ]),
    );
  }
}

class BranchCard extends StatelessWidget {
  final BranchInfo b;
  final BranchStats? s;
  const BranchCard(this.b, this.s, {super.key});
  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    Widget cell(int? v, String l, Color c) => Expanded(
          child: Column(children: [
            FittedBox(child: Text(v == null ? '—' : fmt(v), style: Ds.cardTitle(context, c))),
            Text(l, textAlign: TextAlign.center, style: Ds.caption(context)),
          ]),
        );
    final on = b.status == 'active';
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(b.name, style: Ds.body(context)),
              Text([if (b.city.isNotEmpty) b.city, if ((b.managerName ?? '').isNotEmpty) 'Manager: ${b.managerName}'].join(' · '), style: Ds.caption(context)),
            ]),
          ),
          const SizedBox(width: 8),
          Trail(Pill(b.status, tone: on ? k.success : k.muted, color: on ? k.successText : k.muted), max: 90),
        ]),
        const SizedBox(height: 14),
        Row(children: [cell(s?.staff, 'Staff', k.text), cell(s?.total, 'Leads', k.text), cell(s?.hot, 'Hot', k.dangerText)]),
        const SizedBox(height: 10),
        Row(children: [
          cell(s?.pending, 'Pending', k.warningText), cell(s?.uncontacted, 'No contact', k.warningText), cell(s?.closed, 'Closed', k.successText),
        ]),
      ]),
    );
  }
}

class TopPerformers extends StatelessWidget {
  final Part<DashboardPeople> part;
  final VoidCallback onRetry;
  const TopPerformers(this.part, {super.key, required this.onRetry});
  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Top Performers', style: Ds.cardTitle(context))),
          Icon(Icons.trending_up, size: 20, color: k.successText),
        ]),
        Text('Staff ranked by closed sales', style: Ds.caption(context)),
        const SizedBox(height: 12),
        PartView(
          part: part, onRetry: onRetry,
          builder: (d) => d.top.isEmpty
              ? const EmptyNote('No staff data yet.')
              : Column(children: [
                  for (final (i, p) in d.top.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(children: [
                        CircleAvatar(
                            radius: 14,
                            backgroundColor: i == 0 ? k.gold.withValues(alpha: 0.18) : k.secondary,
                            child: Text('${i + 1}', style: Ds.caption(context, i == 0 ? k.goldText : k.muted))),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(p.name, style: Ds.body(context)),
                            Text(p.branch, style: Ds.caption(context)),
                          ]),
                        ),
                        const SizedBox(width: 8),
                        Trail(Text('${fmt(p.closed)} closed', style: Ds.body(context, k.successText)), max: 90),
                      ]),
                    ),
                ]),
        ),
      ]),
    );
  }
}

class Briefing extends StatelessWidget {
  final DashboardCounts? c;
  final Enquiries? e;
  const Briefing(this.c, this.e, {super.key});
  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    String n(int? v) => v == null ? '—' : fmt(v);
    final tips = [
      '${n(c?.uncontacted)} leads not yet contacted. Assign immediately.',
      '${n(c?.hot)} hot leads pending follow-up. Push to top performers.',
      '${n(e?.missedCalls)} missed calls. Call back within 30 min.',
      '${n(e?.unrepliedWhatsApp)} WhatsApp enquiries with no reply.',
      'Conversion: ${n(c?.conversion)}${c == null ? '' : '%'}. Focus on hot leads.',
    ];
    return Panel(
      tone: k.gold,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.auto_awesome_outlined, size: 18, color: k.goldText),
          const SizedBox(width: 8),
          Expanded(child: Text('BRIEFING', style: Ds.section(context, k.goldText))),
        ]),
        const SizedBox(height: 8),
        Text("Today's Recommendations", style: Ds.cardTitle(context)),
        const SizedBox(height: 8),
        for (final t in tips)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('•  ', style: Ds.body(context, k.goldText)),
              Expanded(child: Text(t, style: Ds.body(context))),
            ]),
          ),
      ]),
    );
  }
}

class RevenueSection extends StatelessWidget {
  final Part<RevenueAnalytics> part;
  final bool wide;
  final VoidCallback onRetry;
  const RevenueSection(this.part, {super.key, required this.wide, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    final d = part.data;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Revenue Analytics', style: Ds.cardTitle(context)),
              Text('Sales, branches and sources, last 30 days', style: Ds.caption(context)),
            ]),
          ),
          const SizedBox(width: 12),
          Trail(Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('SALES · 30D', style: Ds.label(context)),
            Text(d == null ? '—' : fmt(d.sales), style: Ds.value(context)),
          ])),
        ]),
        const SizedBox(height: 16),
        PartView(
          part: part, onRetry: onRetry,
          builder: (a) {
            final days = a.filled(toIst(DateTime.now()));
            Widget chart(String title, Color color, bool bars) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title.toUpperCase(), style: Ds.label(context)),
                  const SizedBox(height: 8),
                  Semantics(
                    label: '$title: ${a.sales} sales in 30 days',
                    child: SizedBox(
                      height: 120, width: double.infinity,
                      child: Stack(children: [
                        Positioned.fill(
                            child: CustomPaint(painter: TrendPainter(a.sales == 0 ? const [] : [for (final x in days) x.closed], color, k.border, bars: bars))),
                        if (a.sales == 0) Center(child: Text('No sales in this period', style: Ds.caption(context))),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 4),
                  ExcludeSemantics(
                    child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                      Trail(Text(_day(days.first.day), style: Ds.caption(context)), max: 80),
                      Trail(Text(_day(days.last.day), style: Ds.caption(context)), max: 80),
                    ]),
                  ),
                ]);
            return Column(children: [
              Tiles(columns: wide ? 2 : 1, children: [chart('Sales trend (closes/day)', k.success, false), chart('Daily volume', k.gold, true)]),
              const SizedBox(height: 20),
              Tiles(columns: wide ? 2 : 1, children: [
                _PerfTable('Branch performance', a.branches, 'No branch data', booking: true),
                _PerfTable('Source performance', a.sources, 'No source data'),
              ]),
            ]);
          },
        ),
      ]),
    );
  }

  static String _day(String iso) => '${iso.substring(8)}/${iso.substring(5, 7)}';
}

class _PerfTable extends StatelessWidget {
  final String title, empty;
  final List<PerfRow> rows;
  final bool booking;
  const _PerfTable(this.title, this.rows, this.empty, {this.booking = false});
  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title.toUpperCase(), style: Ds.label(context)),
      if (rows.isEmpty) EmptyNote(empty),
      for (final r in rows)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: k.border))),
          // Wraps instead of scrolling sideways on small phones.
          child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(r.name, style: Ds.body(context)),
            Wrap(spacing: 12, children: [
              Text('${fmt(r.total)} leads', style: Ds.caption(context)),
              if (booking) Text('${fmt(r.booking ?? 0)} booked', style: Ds.caption(context)),
              Text('${fmt(r.closed)} closed', style: Ds.caption(context, k.successText)),
              Text('${r.conv.toStringAsFixed(r.conv % 1 == 0 ? 0 : 1)}%', style: Ds.caption(context, k.text)),
            ]),
          ]),
        ),
    ]);
  }
}

class TeamSection extends StatelessWidget {
  final Part<TeamBoard> part;
  final bool wide;
  final VoidCallback onRetry;
  const TeamSection(this.part, {super.key, required this.wide, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Semantics(header: true, child: Text('Team Performance', style: Ds.cardTitle(context))),
      Text('Accountability · productivity · follow-up quality', style: Ds.caption(context)),
      const SizedBox(height: 12),
      if (!part.loaded)
        Panel(child: SizedBox(width: double.infinity, child: PartView(part: part, onRetry: onRetry, builder: (_) => const SizedBox.shrink())))
      else
        ..._content(context, k, part.data!),
    ]);
  }

  List<Widget> _content(BuildContext context, AppColors k, TeamBoard b) {
    final best = b.best;
    final attention = b.attention;
    final inactive = b.inactive(DateTime.now());
    Widget line(String name, String value, Color color, [String? sub]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: Ds.body(context)),
                if (sub != null) Text(sub, style: Ds.caption(context)),
              ]),
            ),
            const SizedBox(width: 8),
            Trail(Text(value, style: Ds.body(context, color)), max: 80),
          ]),
        );
    Widget list(CardHead head, String empty, List<Widget> rows) => Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            head, const SizedBox(height: 6), if (rows.isEmpty) EmptyNote(empty) else ...rows,
          ]),
        );
    return [
      Tiles(columns: wide ? 2 : 1, children: [
        Panel(
          tone: k.gold,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CardHead('Best performer today', Icons.emoji_events_outlined, k.goldText),
            const SizedBox(height: 8),
            if (best == null)
              Text('No staff data yet.', style: Ds.body(context, k.muted))
            else ...[
              Text(best.name, style: Ds.cardTitle(context)),
              if (best.branch.isNotEmpty) Text(best.branch, style: Ds.caption(context)),
              const SizedBox(height: 4),
              Text('Score ${best.score}  ·  ${best.calls} calls  ·  ${best.done} follow-ups  ·  ${best.bookings} bookings', style: Ds.caption(context)),
            ],
          ]),
        ),
        list(CardHead('Team attention required', Icons.warning_amber_rounded, k.dangerText, trailing: '${attention.length}'),
            'All clear. No staff need review.', [
          for (final r in attention)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(r.name, style: Ds.body(context)),
                Text(r.reasons.join(' · '), style: Ds.caption(context, k.dangerText)),
              ]),
            ),
        ]),
      ]),
      const SizedBox(height: 12),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.group_outlined, size: 20, color: k.goldText),
            const SizedBox(width: 8),
            Expanded(child: Text('Team Scoreboard', style: Ds.cardTitle(context))),
            Trail(Text('${b.all.length} staff', style: Ds.caption(context)), max: 70),
          ]),
          const SizedBox(height: 8),
          if (b.all.isEmpty) const EmptyNote('No staff data yet.'),
          for (final r in b.all)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r.name, style: Ds.body(context)),
                    Text(
                        '${r.picked} picked · ${r.calls} calls · ${r.done} follow-ups · ${r.bookings} bookings · ${r.closures} closures'
                        '${r.stale > 0 ? ' · ${r.stale} stale' : ''}',
                        style: Ds.caption(context)),
                  ]),
                ),
                const SizedBox(width: 12),
                Trail(Pill('${r.score}', tone: bandTone(context, r.band).$1, color: bandTone(context, r.band).$2), max: 70),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      Tiles(columns: wide ? 3 : 1, children: [
        list(CardHead('Stale picks by staff', Icons.phone_disabled_outlined, k.dangerText), 'No stale picks.',
            [for (final r in b.stale) line(r.name, '${r.stale}', k.dangerText)]),
        list(CardHead('Follow-up quality', Icons.monitor_heart_outlined, k.goldText), 'No follow-up data.',
            [for (final r in b.quality) line(r.name, '${r.completionPct.round()}%', k.text, '${r.done} done · ${r.missed} missed')]),
        list(CardHead('Inactive staff', Icons.schedule, k.warningText), 'All staff active.',
            [for (final (r, h) in inactive) line(r.name, h == null ? '—' : '${h}h', k.warningText, '${r.picked} held · ${r.calls} calls today')]),
      ]),
    ];
  }
}
