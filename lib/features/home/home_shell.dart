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

/// Bottom navigation. Same five tabs for everyone; what they show
/// depends on the role (own leads for field staff, branch for managers).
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
    final field = u.isFieldStaff;

    final pages = [
      if (field) WorkboardPage(user: u) else DashboardPage(user: u, onOpenSettings: () => _open(4)),
      LeadListPage(
        key: const ValueKey('leads'),
        metric: field ? 'my_open' : 'open',
        title: field ? 'My Leads' : 'Leads',
        user: u,
        showAddButton: !u.isViewer,
      ),
      WorkQueuePage(user: u),
      CalendarPage(user: u),
      SettingsPage(user: u, theme: context.read<ThemeController>(), onSignOut: context.read<SessionCubit>().signOut),
    ];

    final shell = Scaffold(
      body: IndexedStack(index: _tab, children: [
        for (var i = 0; i < pages.length; i++)
          TickerMode(enabled: i == _tab, child: _opened.contains(i) ? pages[i] : const SizedBox.shrink()),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _open,
        destinations: [
          const NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Home'),
          const NavigationDestination(icon: Icon(Icons.people_alt_outlined), label: 'Leads'),
          const NavigationDestination(icon: Icon(Icons.today_outlined), label: 'Today'),
          const NavigationDestination(icon: Icon(Icons.calendar_month_outlined), label: 'Calendar'),
          const NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Settings'),
        ],
      ),
    );
    return BlocProvider(create: (_) => AvailabilityCubit(context.read<SettingsRepository>())..load(), child: shell);
  }
}
