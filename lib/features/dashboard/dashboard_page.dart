import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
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
import '../../core/i18n/app_language.dart';
import '../recordings/recordings_page.dart';
import '../../repositories/recordings_repository.dart';
import 'widgets/recording_cards.dart';

class DashboardPage extends StatelessWidget {
  final AppUser user; // narrowed to the chosen dealership, not the branch
  final VoidCallback onOpenSettings;
  final String? initialBranch;
  final void Function(String? branchId)? onBranch;
  final void Function(String? clientId)? onClient;
  final void Function(String label)? onScopeLabel;
  const DashboardPage({
    super.key, required this.user, required this.onOpenSettings, this.initialBranch, this.onBranch, this.onClient, this.onScopeLabel,
  });

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) {
          final leads = context.read<LeadRepository>();
          return DashboardCubit(context.read<DashboardRepository>(), user, (b) => leads.count('stale_picks', branchId: b), branchId: initialBranch)
            ..refresh();
        },
        child: _Poller(child: _Connected(page: this)),
      );
}

final _distributing = <String>{};

class _Connected extends StatelessWidget {
  final DashboardPage page;
  const _Connected({required this.page});

  /// A remembered choice that is no longer allowed is dropped.
  void _check(BuildContext context, DashboardState s) {
    final cubit = context.read<DashboardCubit>();
    final branches = s.branches.data;
    if (branches != null && s.branchId != null && !branches.any((b) => b.id == s.branchId)) {
      cubit.selectBranch(null);
      page.onBranch?.call(null);
      return;
    }
    final clients = s.clients.data;
    final chosen = page.user.selectedClientId;
    if (clients != null && chosen != null && !clients.any((c) => c.$1 == chosen)) {
      page.onClient?.call(null);
      return;
    }
    final names = [
      if (chosen != null) clients?.where((c) => c.$1 == chosen).map((c) => c.$2).firstOrNull,
      if (s.branchId != null) branches?.where((b) => b.id == s.branchId).map((b) => b.name).firstOrNull,
    ].nonNulls;
    if (names.isNotEmpty) page.onScopeLabel?.call(names.join(' · '));
  }

  Future<void> _distribute(BuildContext context, String branchId, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Auto-distribute queue?'),
        content: Text('The oldest waiting leads of $name (up to 50) will be given to its active telecallers, '
            'one each in turn. They will own them right away. This cannot be undone in one step.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Distribute')),
        ],
      ),
    );
    if (ok != true || !context.mounted || !_distributing.add(branchId)) return; // no double runs
    final messenger = ScaffoldMessenger.of(context);
    final cubit = context.read<DashboardCubit>();
    try {
      final r = await context.read<LeadRepository>().autoDistribute(branchId);
      messenger.showSnackBar(SnackBar(content: Text(r.message)));
    } on AppException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      _distributing.remove(branchId);
    }
    cubit.refresh(full: false);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<DashboardCubit>();
    final user = page.user;
    return BlocConsumer<DashboardCubit, DashboardState>(
      listenWhen: (a, b) => a.branches != b.branches || a.clients != b.clients || a.branchId != b.branchId,
      listener: _check,
      builder: (context, s) => DashboardView(
        user: user,
        state: s,
        onRefresh: cubit.refresh,
        onBranch: (id) {
          cubit.selectBranch(id);
          page.onBranch?.call(id);
        },
        onClient: page.onClient,
        onDistribute: (branchId, name) => _distribute(context, branchId, name),
        onOpenSettings: page.onOpenSettings,
        onAddLead: () async {
          final id = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const AddLeadPage()));
          if (!context.mounted) return;
          if (id != null) {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => LeadDetailPage(leadId: id, user: user)));
          }
          cubit.refresh(full: false);
        },
        recordings: user.canPlayRecordings
            ? RecordingCards(
                repo: context.read<RecordingsRepository>(),
                onOpen: (f) => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => RecordingsPage(repo: context.read<RecordingsRepository>(), filters: f))),
              )
            : null,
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
  final void Function(String? id)? onClient;
  /// Owners, branch managers, super admins: share a branch's queue.
  final Future<void> Function(String branchId, String branchName)? onDistribute;
  final VoidCallback onOpenSettings, onAddLead;
  final void Function(String metric, String title) onOpenList;

  /// Call recording cards, for roles that may play recordings.
  final Widget? recordings;

  const DashboardView({
    super.key, required this.user, required this.state, required this.onRefresh, required this.onBranch, this.onClient, this.onDistribute,
    required this.onOpenSettings, required this.onAddLead, required this.onOpenList, this.recordings,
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
      Semantics(header: true, child: Text(tr(user.homeTitle), style: Ds.title(context))),
      const SizedBox(height: 16),
      if (user.canPickClient && onClient != null) ...[
        _choice(context, 'Dealership', user.selectedClientId, s.clients.data ?? const [],
            all: user.topRole == AppRole.superAdmin ? 'All dealerships (network)' : 'All my dealerships', onPick: onClient!),
        const SizedBox(height: 12),
      ],
      _choice(context, 'Branch', s.branchId, [for (final b in branches) (b.id, b.name)], all: 'All Branches', onPick: onBranch),
      const SizedBox(height: 12),
      Tiles(columns: user.canAddLeads ? half : 1, children: [
        _button(context, Icons.refresh, s.refreshing ? 'Refreshing…' : 'Refresh data', s.refreshing ? null : () => onRefresh()),
        if (user.canAddLeads) _button(context, Icons.add, 'Add lead', onAddLead),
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
        // The big number is every open hot lead, so it opens that list. (The web
        // links it to the hot-pending list, which shows a different number.)
        HotCard(c, loading: loading, onTap: () => onOpenList('hot', 'Hot leads')),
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
      if (onDistribute != null && user.isLeadManager) ...[gap, _teamTools(context, branches)],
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
      if (recordings != null) ...[recordings!, gap],
      RevenueSection(s.revenue, wide: wide, onRetry: onRefresh),
      gap,
      TeamSection(s.board, wide: wide, onRetry: onRefresh),
    ];
  }

  Widget _teamTools(BuildContext context, List<BranchInfo> branches) {
    final k = context.colors;
    final one = state.branchId ?? (branches.length == 1 ? branches.first.id : null);
    final name = branches.where((b) => b.id == one).map((b) => b.name).firstOrNull;
    return Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.groups_2_outlined, size: 20, color: k.goldText),
          const SizedBox(width: 8),
          Expanded(child: Semantics(header: true, child: Text('Team tools', style: Ds.cardTitle(context)))),
        ]),
        const SizedBox(height: 8),
        Text(
          one == null
              ? 'Choose one branch above to share its waiting leads between its telecallers.'
              : 'Share the oldest waiting leads of $name (up to 50) between its active telecallers, in turn.',
          style: Ds.caption(context),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: one == null ? null : () => onDistribute!(one, name ?? 'this branch'),
            icon: const Icon(Icons.shuffle, size: 20),
            label: const Text('Auto-distribute queue'),
          ),
          OutlinedButton.icon(
            onPressed: () => onOpenList('queue', 'Waiting in queue'),
            icon: const Icon(Icons.inbox_outlined, size: 20),
            label: const Text('See waiting leads'),
          ),
        ]),
      ]),
    );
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

  Widget _choice(BuildContext context, String label, String? selected, List<(String, String)> options,
      {required String all, required void Function(String?) onPick}) {
    final k = context.colors;
    final name = options.where((o) => o.$1 == selected).map((o) => o.$2).firstOrNull ?? all;
    return Semantics(
      button: true, label: '$label: $name. Change', excludeSemantics: true,
      child: Material(
        color: k.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: k.borderStrong)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: options.isEmpty ? null : () => _pick(context, options, selected, all, onPick),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(children: [
              Text(label.toUpperCase(), style: Ds.label(context)),
              const SizedBox(width: 12),
              Expanded(child: Text(name, style: Ds.body(context))),
              Icon(Icons.expand_more, color: k.muted),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _pick(BuildContext context, List<(String, String)> options, String? selected, String all,
      void Function(String?) onPick) async {
    // A record, so "all" (null) differs from closing the sheet.
    final chosen = await showModalBottomSheet<(String?,)>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: BoxConstraints(maxWidth: 640, maxHeight: MediaQuery.sizeOf(context).height * 0.7),
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final (id, name) in [(null, all), for (final o in options) (o.$1, o.$2)])
            ListTile(
              title: Text(name),
              selected: id == selected,
              trailing: id == selected ? const Icon(Icons.check) : null,
              onTap: () => Navigator.of(context).pop((id,)),
            ),
        ]),
      ),
    );
    if (chosen != null && chosen.$1 != selected) onPick(chosen.$1);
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
