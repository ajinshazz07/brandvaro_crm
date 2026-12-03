import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/lead_rules.dart';
import '../../models/app_user.dart';
import '../../models/dashboard.dart';
import '../../repositories/dashboard_repository.dart';
import '../../repositories/lead_repository.dart';
import '../add_lead/add_lead_page.dart';
import '../lead_detail/lead_detail_page.dart';
import '../leads/lead_list_page.dart';
import '../settings/availability_widgets.dart';
import 'dashboard_cubit.dart';
import 'widgets/kit.dart';
import 'widgets/sections.dart';

class DashboardPage extends StatelessWidget {
  final AppUser user;
  final VoidCallback onOpenSettings;
  const DashboardPage({super.key, required this.user, required this.onOpenSettings});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) {
          final leads = context.read<LeadRepository>();
          return DashboardCubit(context.read<DashboardRepository>(), user, (b) => leads.count('stale_picks', branchId: b))..refresh();
        },
        child: _Poller(child: _Connected(user: user, onOpenSettings: onOpenSettings)),
      );
}

class _Connected extends StatelessWidget {
  final AppUser user;
  final VoidCallback onOpenSettings;
  const _Connected({required this.user, required this.onOpenSettings});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DashboardCubit>();
    return BlocBuilder<DashboardCubit, DashboardState>(
      builder: (context, s) => DashboardView(
        user: user,
        state: s,
        onRefresh: cubit.refresh,
        onBranch: cubit.selectBranch,
        onOpenSettings: onOpenSettings,
        onAddLead: () async {
          final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const AddLeadPage()));
          if (!context.mounted) return;
          if (id != null) {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => LeadDetailPage(leadId: id, user: user)));
          }
          cubit.refresh(full: false);
        },
        onOpenList: (metric, title) async {
          await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => LeadListPage(metric: metric, title: title, user: user, branchId: s.branchId, standalone: true),
          ));
          cubit.refresh(full: false);
        },
      ),
    );
  }
}

/// Pure layout: easy to test at any size.
class DashboardView extends StatelessWidget {
  final AppUser user;
  final DashboardState state;
  final Future<void> Function() onRefresh;
  final void Function(String? id) onBranch;
  final VoidCallback onOpenSettings, onAddLead;
  final void Function(String metric, String title) onOpenList;

  const DashboardView({
    super.key, required this.user, required this.state, required this.onRefresh, required this.onBranch,
    required this.onOpenSettings, required this.onAddLead, required this.onOpenList,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: LayoutBuilder(builder: (context, box) {
            final wide = box.maxWidth >= 700;
            final scale = MediaQuery.textScalerOf(context).scale(1);
            final cols = wide && scale <= 1.3 ? 4 : (box.maxWidth < 320 || scale > 1.5 ? 1 : 2);
            return RefreshIndicator(
              onRefresh: onRefresh,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1100),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _sections(context, wide, cols)),
                  ),
                ),
              ),
            );
          }),
        ),
      );

  List<Widget> _sections(BuildContext context, bool wide, int cols) {
    final k = context.colors;
    final s = state;
    final c = s.counts.data;
    final loading = s.counts.waiting;
    final half = cols == 1 ? 1 : 2;
    String? n(int? v) => v == null ? null : fmt(v);
    KpiTile tile(String label, String? value, IconData icon, Color color, {bool gold = false, String? help, String? metric, String? title}) => KpiTile(
          label: label, value: value, icon: icon, color: color, iconColor: gold ? k.goldText : null, loading: loading, help: help,
          onTap: metric == null ? null : () => onOpenList(metric, title ?? label),
        );
    const gap = SizedBox(height: 24);
    final branches = s.branches.data ?? const <BranchInfo>[];
    final month = DateFormat('MMMM yyyy').format(toIst(DateTime.now()));
    final failed = s.counts.error ?? (s.stale.error != null && s.stale.loaded ? s.stale.error : null);

    return [
      _bar(context),
      const SizedBox(height: 16),
      if (s.title.isNotEmpty) Text(s.title.toUpperCase(), style: Ds.section(context, k.goldText)),
      Semantics(header: true, child: Text(user.topRole == AppRole.owner ? 'Dealership Dashboard' : 'Branch Dashboard', style: Ds.title(context))),
      const SizedBox(height: 16),
      _picker(context, branches),
      const SizedBox(height: 12),
      Tiles(columns: user.isViewer ? 1 : half, children: [
        _button(context, Icons.refresh, s.refreshing ? 'Refreshing…' : 'Refresh data', s.refreshing ? null : () => onRefresh()),
        if (!user.isViewer) _button(context, Icons.add, 'Add lead', onAddLead),
      ]),
      if (failed != null) ...[const SizedBox(height: 12), _banner(context, c == null ? failed : 'Could not refresh. Showing earlier numbers.')],
      gap,
      const SectionLabel('Business performance'),
      Tiles(columns: cols, children: [
        tile('Revenue MTD', c == null || c.revenueMtd <= 0 ? null : fmt(c.revenueMtd.round()), Icons.trending_up, k.goldText, gold: true, metric: 'sales_month', title: 'Sales this month'),
        tile('Sale closed MTD', n(c?.closedMtd), Icons.check_circle_outline, k.successText,
            metric: 'sales_month', title: 'Sales this month', help: 'Leads that resulted in a successful sale (delivery completed).'),
        tile('Bookings', n(c?.booking), Icons.event_available_outlined, k.goldText,
            gold: true, metric: 'bookings', help: 'Leads that have moved to the Booking stage. The customer has booked the vehicle.'),
        tile('Conversion %', c == null ? null : '${c.conversion}%', Icons.track_changes, k.successText),
      ]),
      gap,
      const SectionLabel('Operational health'),
      Tiles(columns: cols, children: [
        tile('New today', n(c?.today), Icons.group_outlined, k.goldText,
            gold: true, metric: 'new_today', help: 'Leads received today across the selected scope.'),
        tile('Active pipeline', n(c?.pipeline), Icons.trending_up, k.text, metric: 'open'),
        tile('Not contacted', n(c?.uncontacted), Icons.phone_disabled_outlined, k.warningText,
            metric: 'uncontacted', help: "Leads that haven't been contacted yet by any staff. Contact these on priority."),
        HotCard(c, loading: loading, onTap: () => onOpenList('hot_pending', 'Hot pending')),
      ]),
      gap,
      const SectionLabel('Risk indicators'),
      Tiles(columns: wide ? 2 : 1, children: [
        OverdueCard(c, loading: loading, onTap: () => onOpenList('overdue', 'Overdue follow-ups')),
        TeamCard(s.team),
      ]),
      gap,
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.warning_amber_rounded, size: 20, color: k.dangerText),
              const SizedBox(width: 8),
              Flexible(child: Text('Action Required', style: Ds.cardTitle(context))),
            ]),
            Text('WHAT NEEDS YOU NOW', style: Ds.label(context)),
          ]),
          const SizedBox(height: 12),
          Tiles(columns: wide ? 2 : 1, children: [
            ActionRow(Icons.local_fire_department_outlined, 'Hot needs attention', c?.hotPending, k.dangerText, onTap: () => onOpenList('hot_pending', 'Hot pending')),
            ActionRow(Icons.schedule, 'Overdue follow-ups', c?.overdue, k.warningText, onTap: () => onOpenList('overdue', 'Overdue follow-ups')),
            ActionRow(Icons.phone_disabled_outlined, 'Not contacted', c?.uncontacted, k.warningText, onTap: () => onOpenList('uncontacted', 'Not contacted')),
            ActionRow(Icons.warning_amber_rounded, 'Stale picks (over 30 min)', s.stale.data, k.warningText, onTap: () => onOpenList('stale_picks', 'Stale picks')),
          ]),
        ]),
      ),
      gap,
      MonthSales(c, loading: loading, month: month, onTap: () => onOpenList('sales_month', 'Sales this month')),
      gap,
      Semantics(header: true, child: Text('Branches Overview', style: Ds.cardTitle(context))),
      const SizedBox(height: 12),
      if (!s.branches.loaded)
        Panel(child: SizedBox(width: double.infinity, child: PartView(part: s.branches, onRetry: onRefresh, builder: (_) => const SizedBox.shrink())))
      else if (branches.isEmpty)
        Panel(
          child: Column(children: [
            Icon(Icons.business_outlined, size: 32, color: k.muted),
            const SizedBox(width: double.infinity, height: 8),
            Text('No branches to show for your account.', textAlign: TextAlign.center, style: Ds.body(context, k.muted)),
          ]),
        )
      else
        Tiles(columns: wide ? 2 : 1, children: [
          for (final b in branches)
            if (s.branchId == null || s.branchId == b.id) BranchCard(b, s.people.data?.branches[b.id]),
        ]),
      gap,
      Tiles(columns: wide ? 2 : 1, children: [
        TopPerformers(s.people, onRetry: onRefresh),
        Briefing(c, s.enquiries.data),
      ]),
      gap,
      RevenueSection(s.revenue, wide: wide, onRetry: onRefresh),
      gap,
      TeamSection(s.board, wide: wide, onRetry: onRefresh),
    ];
  }

  Widget _bar(BuildContext context) {
    final initials = user.name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w.characters.first.toUpperCase()).join();
    return Row(children: [
      ClipRRect(borderRadius: BorderRadius.circular(9), child: Image.asset('assets/images/logo.png', width: 38, height: 38, excludeFromSemantics: true)),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Brandvaro', style: Ds.cardTitle(context)),
          Text('COMMAND CENTER', style: Ds.section(context), maxLines: 1, overflow: TextOverflow.ellipsis),
        ]),
      ),
      if (user.canSetAvailability) const AvailabilityChip(),
      IconButton(
        tooltip: 'Profile and settings',
        onPressed: onOpenSettings,
        icon: CircleAvatar(
            radius: 20,
            backgroundColor: context.colors.gold,
            child: Text(initials, textScaler: TextScaler.noScaling, style: Ds.body(context, AppColors.onGold))),
      ),
    ]);
  }

  Widget _button(BuildContext context, IconData icon, String label, VoidCallback? onTap) => OutlinedButton.icon(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(backgroundColor: context.colors.card, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12)),
        icon: Icon(icon, size: 20),
        label: Text(label, textAlign: TextAlign.center),
      );

  Widget _banner(BuildContext context, String message) {
    final k = context.colors;
    return Semantics(
      liveRegion: true,
      child: Panel(
        tone: k.danger,
        child: Row(children: [
          Icon(Icons.cloud_off_outlined, size: 20, color: k.dangerText),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: Ds.caption(context, k.text))),
          TextButton(onPressed: () => onRefresh(), child: const Text('Retry')),
        ]),
      ),
    );
  }

  Widget _picker(BuildContext context, List<BranchInfo> branches) {
    final k = context.colors;
    final name = branches.where((b) => b.id == state.branchId).map((b) => b.name).firstOrNull ?? 'All Branches';
    return Semantics(
      button: true, label: 'Branch: $name. Change', excludeSemantics: true,
      child: Material(
        color: k.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: k.borderStrong)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: branches.isEmpty ? null : () => _pick(context, branches),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Text('BRANCH', style: Ds.label(context)),
              const SizedBox(width: 12),
              Expanded(child: Text(name, style: Ds.body(context))),
              Icon(Icons.expand_more, color: k.muted),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context, List<BranchInfo> branches) async {
    // A record, so "All Branches" (null) differs from closing the sheet.
    final chosen = await showModalBottomSheet<(String?,)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(maxWidth: 640, maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final (id, name) in [(null, 'All Branches'), for (final b in branches) (b.id, b.name)])
            ListTile(
              title: Text(name),
              selected: id == state.branchId,
              trailing: id == state.branchId ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop((id,)),
            ),
        ]),
      ),
    );
    if (chosen != null) onBranch(chosen.$1);
  }
}

/// Refreshes the key numbers only while this tab is visible in the foreground.
class _Poller extends StatefulWidget {
  final Widget child;
  const _Poller({required this.child});
  @override
  State<_Poller> createState() => _PollerState();
}

class _PollerState extends State<_Poller> with WidgetsBindingObserver {
  bool _foreground = true;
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
    _foreground = state == AppLifecycleState.resumed;
    _update();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  void _update() => context.read<DashboardCubit>().setActive(_foreground && TickerMode.valuesOf(context).enabled);

  @override
  Widget build(BuildContext context) => widget.child;
}
