import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/theme_controller.dart';
import '../../models/app_user.dart';
import '../../repositories/settings_repository.dart';
import '../auth/session_cubit.dart';
import '../calendar/calendar_page.dart';
import '../dashboard/dashboard_page.dart';
import '../leads/lead_list_page.dart';
import '../settings/availability_cubit.dart';
import '../settings/settings_page.dart';
import '../work_queue/work_queue_page.dart';
import '../workboard/workboard_page.dart';

enum TabKind { home, leads, today, calendar, settings }

class AppTab {
  final TabKind kind;
  final String label;
  final IconData icon;
  const AppTab(this.kind, this.label, this.icon);
}

/// Bottom tabs per role, following the web menu: viewers have no follow-up
/// pages (the database shows them none).
List<AppTab> tabsFor(AppUser u) => [
      const AppTab(TabKind.home, 'Home', Icons.dashboard_outlined),
      const AppTab(TabKind.leads, 'Leads', Icons.people_alt_outlined),
      if (u.hasFollowUpPages) ...const [
        AppTab(TabKind.today, 'Today', Icons.today_outlined),
        AppTab(TabKind.calendar, 'Calendar', Icons.calendar_month_outlined),
      ],
      const AppTab(TabKind.settings, 'Settings', Icons.settings_outlined),
    ];

/// Bottom navigation; what each page shows depends on the role.
class HomeShell extends StatefulWidget {
  final AppUser user;
  const HomeShell({super.key, required this.user});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  /// Tabs load when first opened, not all at sign-in.
  final _opened = {0};

  void _open(int i) => setState(() {
        _tab = i;
        _opened.add(i);
      });

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    final tabs = tabsFor(u);
    final settings = tabs.indexWhere((t) => t.kind == TabKind.settings);
    Widget page(TabKind k) => switch (k) {
          TabKind.home => u.isFieldStaff ? WorkboardPage(user: u) : DashboardPage(user: u, onOpenSettings: () => _open(settings)),
          TabKind.leads => LeadListPage(
              key: const ValueKey('leads'), metric: u.isFieldStaff ? 'my_open' : 'open', title: u.leadsTitle, user: u, showAddButton: u.canAddLeads),
          TabKind.today => WorkQueuePage(user: u),
          TabKind.calendar => CalendarPage(user: u),
          TabKind.settings => SettingsPage(user: u, theme: context.read<ThemeController>(), onSignOut: context.read<SessionCubit>().signOut),
        };

    final shell = Scaffold(
      body: IndexedStack(index: _tab, children: [
        for (var i = 0; i < tabs.length; i++)
          TickerMode(enabled: i == _tab, child: _opened.contains(i) ? page(tabs[i].kind) : const SizedBox.shrink()),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _open,
        destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.icon), label: t.label)],
      ),
    );
    return BlocProvider(create: (_) => AvailabilityCubit(context.read<SettingsRepository>())..load(), child: shell);
  }
}
