import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/deep_links.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/api.dart';
import '../../core/theme/app_theme.dart';
import '../../models/app_user.dart';
import '../../repositories/auth_repository.dart';
import '../../repositories/notification_repository.dart';
import '../notifications/notifications_cubit.dart';
import '../notifications/notifications_page.dart';
import '../../repositories/settings_repository.dart';
import '../auth/session_cubit.dart';
import '../calendar/calendar_page.dart';
import '../dashboard/dashboard_page.dart';
import '../lead_detail/lead_detail_page.dart';
import '../leads/lead_list_page.dart';
import '../settings/availability_cubit.dart';
import '../settings/settings_page.dart';
import '../work_queue/work_queue_page.dart';
import '../workboard/workboard_page.dart';
import '../../core/i18n/app_language.dart';
import '../recordings/upload/phone_check_page.dart';
import '../recordings/upload/recording_uploads_page.dart';
import '../recordings/recordings_page.dart';
import '../../repositories/recordings_repository.dart';

enum TabKind { home, leads, today, notifications, more }

class AppTab {
  final TabKind kind;
  final String label;
  final IconData icon;
  const AppTab(this.kind, this.label, this.icon);
}

/// Bottom tabs, as the PDF's primary navigation: Dashboard, Leads,
/// Today & Missed, Notifications, More. Viewers have no follow-up pages
/// (the database shows them none); Calendar and Settings live under More.
List<AppTab> tabsFor(AppUser u) => [
      const AppTab(TabKind.home, 'Dashboard', Icons.dashboard_outlined),
      const AppTab(TabKind.leads, 'Leads', Icons.people_alt_outlined),
      if (u.hasFollowUpPages) const AppTab(TabKind.today, 'Today & Missed', Icons.today_outlined),
      const AppTab(TabKind.notifications, 'Notifications', Icons.notifications_none),
      const AppTab(TabKind.more, 'More', Icons.menu),
    ];

/// Bottom navigation; what each page shows depends on the role.
class HomeShell extends StatefulWidget {
  final AppUser user;

  /// Links that opened the app; they open here, after sign-in and scope.
  final DeepLinks? links;
  const HomeShell({super.key, required this.user, this.links});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  late (String?, String?) _scope = context.read<AuthRepository>().scope;
  String? _scopeLabel;

  @override
  void initState() {
    super.initState();
    AppLanguage.loadFor(widget.user.id); // this person's choice on this phone
    widget.links?.pending.addListener(_openLink);
    WidgetsBinding.instance.addPostFrameCallback((_) => _openLink()); // cold start
  }

  @override
  void dispose() {
    widget.links?.pending.removeListener(_openLink);
    super.dispose();
  }

  /// Opens the waiting link. The server still decides what the person may
  /// see: a lead outside their access shows "not available".
  void _openLink() {
    if (!mounted) return;
    final target = widget.links?.take();
    if (target == null) return;
    final u = widget.user.withScope(_scope.$1, _scope.$2);
    final nav = Navigator.of(context);
    switch (target) {
      case LeadLink(:final id):
        nav.push(MaterialPageRoute(builder: (_) => LeadDetailPage(leadId: id, user: u)));
      case PageLink(:final page):
        final kind = switch (page) {
          LinkPage.dashboard => TabKind.home,
          LinkPage.leads => TabKind.leads,
          LinkPage.notifications => TabKind.notifications,
          LinkPage.settings => TabKind.more,
          LinkPage.calendar => null,
        };
        if (page == LinkPage.calendar) {
          if (!u.hasFollowUpPages) return _notForYou();
          nav.popUntil((r) => r.isFirst);
          nav.push(MaterialPageRoute(builder: (_) => CalendarPage(user: u)));
          return;
        }
        final i = tabsFor(u).indexWhere((t) => t.kind == kind);
        if (i < 0) return _notForYou();
        nav.popUntil((r) => r.isFirst);
        _open(i);
    }
  }

  void _notForYou() => ScaffoldMessenger.maybeOf(context)
      ?.showSnackBar(const SnackBar(content: Text('That link opens a page your role does not have.')));

  /// Every page follows the chosen dealership and branch, like the web.
  Future<void> _setScope(String? clientId, String? branchId) async {
    if ((clientId, branchId) == _scope) return;
    await context.read<AuthRepository>().setScope(clientId, branchId);
    if (!mounted) return;
    setState(() {
      _scope = (clientId, branchId);
      _scopeLabel = null;
      _opened.removeWhere((i) => i != _tab); // other pages reload on next visit
    });
  }

  /// Tabs load when first opened, not all at sign-in.
  final _opened = {0};

  void _open(int i) => setState(() {
        _tab = i;
        _opened.add(i);
      });

  @override
  Widget build(BuildContext context) {
    final base = widget.user;
    final u = base.withScope(_scope.$1, _scope.$2);
    final tabs = tabsFor(u);
    final scopeKey = '${_scope.$1}|${_scope.$2}';
    final settings = tabs.indexWhere((t) => t.kind == TabKind.more);
    Widget page(TabKind k) => switch (k) {
          TabKind.home => u.isFieldStaff
              ? WorkboardPage(user: u)
              : DashboardPage(
                  key: ValueKey('home|${_scope.$1}'),
                  user: base.withScope(_scope.$1, null),
                  initialBranch: _scope.$2,
                  onOpenSettings: () => _open(settings),
                  onBranch: (b) => _setScope(_scope.$1, b),
                  onClient: (c) => _setScope(c, null),
                  onScopeLabel: (l) {
                    if (l != _scopeLabel) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() => _scopeLabel = l) : null);
                  },
                ),
          TabKind.leads => LeadListPage(
              key: ValueKey('leads|$scopeKey'),
              metric: u.isFieldStaff ? 'my_open' : 'open',
              title: u.leadsTitle,
              user: u,
              showAddButton: u.canAddLeads),
          TabKind.today => WorkQueuePage(key: ValueKey('today|$scopeKey'), user: u),
          TabKind.notifications => Builder(
              builder: (context) => NotificationsPage(user: base, onRead: context.read<UnreadCubit>().retry),
            ),
          TabKind.more => SettingsPage(
              user: u,
              title: tr('More'),
              theme: context.read<ThemeController>(),
              onSignOut: context.read<SessionCubit>().signOut,
              top: [
                const RecordingUploadsTile(),
                const PhoneCheckTile(),
                if (u.hasFollowUpPages) ...[
                  ListTile(
                    leading: const Icon(Icons.calendar_month_outlined),
                    title: Text(tr('Calendar')),
                    subtitle: const Text('Follow-ups by day, week or month'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CalendarPage(user: u))),
                  ),
                  const Divider(height: 1),
                ],
                if (u.canPlayRecordings) ...[
                  ListTile(
                    leading: const Icon(Icons.graphic_eq),
                    title: const Text('Call recordings'),
                    subtitle: const Text('Saved calls and their recordings'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => RecordingsPage(repo: context.read<RecordingsRepository>()))),
                  ),
                  const Divider(height: 1),
                ],
              ],
            ),
        };

    final shell = Scaffold(
      body: ValueListenableBuilder<bool>(
        valueListenable: connection,
        builder: (context, online, _) {
          final strip = const {TabKind.leads, TabKind.today}.contains(tabs[_tab].kind) && (_scope.$1 != null || _scope.$2 != null);
          final pages = IndexedStack(index: _tab, children: [
            for (var i = 0; i < tabs.length; i++)
              TickerMode(enabled: i == _tab, child: _opened.contains(i) ? page(tabs[i].kind) : const SizedBox.shrink()),
          ]);
          return Column(children: [
            if (!online) const OfflineBanner(),
            if (strip)
              ScopeStrip(
                  label: _scopeLabel ?? 'Chosen dealership or branch',
                  topInset: online,
                  onChange: () => _open(0),
                  onClear: () => _setScope(null, null)),
            // The banners already sit below the status bar.
            Expanded(child: online && !strip ? pages : MediaQuery.removePadding(context: context, removeTop: true, child: pages)),
          ]);
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _open,
        destinations: [
          for (final t in tabs)
            NavigationDestination(
              icon: t.kind == TabKind.notifications ? const _UnreadIcon() : Icon(t.icon),
              label: tr(t.label),
              tooltip: tr(t.label),
            ),
        ],
      ),
    );
    final notes = context.read<NotificationRepository>();
    return MultiBlocProvider(providers: [
      BlocProvider(create: (_) => AvailabilityCubit(context.read<SettingsRepository>())..load()),
      BlocProvider(create: (_) => UnreadCubit(() => notes.unreadCount(base))..refresh()),
    ], child: shell);
  }
}

/// Shown on every page while the server cannot be reached.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Material(
          color: context.colors.warning.withValues(alpha: 0.16),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(children: [
                Icon(Icons.cloud_off_outlined, size: 20, color: context.colors.warningText),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text('No connection. Nothing can be saved until you are back online.'),
                ),
              ]),
            ),
          ),
        ),
      );
}

/// Reminds that pages show one dealership or branch only.
class ScopeStrip extends StatelessWidget {
  final String label;
  final bool topInset; // false when another banner already sits above
  final VoidCallback onChange, onClear;
  const ScopeStrip({super.key, required this.label, this.topInset = true, required this.onChange, required this.onClear});
  @override
  Widget build(BuildContext context) => Material(
        color: context.colors.gold.withValues(alpha: 0.12),
        child: SafeArea(
          bottom: false,
          top: topInset,
          child: Padding(
            padding: const EdgeInsets.only(left: 16, right: 4),
            child: Row(children: [
              Icon(Icons.filter_alt_outlined, size: 18, color: context.colors.goldText),
              const SizedBox(width: 8),
              Expanded(child: Text('Showing: $label', maxLines: 2, overflow: TextOverflow.ellipsis)),
              TextButton(onPressed: onChange, child: const Text('Change')),
              IconButton(tooltip: 'Show all', onPressed: onClear, icon: const Icon(Icons.close, size: 20)),
            ]),
          ),
        ),
      );
}

/// The Notifications tab icon with the unread number (hidden when unknown).
class _UnreadIcon extends StatelessWidget {
  const _UnreadIcon();
  @override
  Widget build(BuildContext context) => BlocBuilder<UnreadCubit, int?>(
        builder: (context, n) => Badge(
          isLabelVisible: (n ?? 0) > 0,
          label: Text(n != null && n > 99 ? '99+' : '$n'),
          backgroundColor: context.colors.danger,
          child: Icon((n ?? 0) > 0 ? Icons.notifications_active_outlined : Icons.notifications_none),
        ),
      );
}
