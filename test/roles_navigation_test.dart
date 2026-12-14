import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/core/theme/theme_controller.dart';
import 'package:auto_lead_pro/features/auth/session_cubit.dart';
import 'package:auto_lead_pro/features/dashboard/dashboard_page.dart';
import 'package:auto_lead_pro/features/home/home_shell.dart';
import 'package:auto_lead_pro/features/leads/lead_list_page.dart';
import 'package:auto_lead_pro/features/notifications/notifications_page.dart';
import 'package:auto_lead_pro/features/settings/settings_page.dart';
import 'package:auto_lead_pro/features/work_queue/work_queue_page.dart';
import 'package:auto_lead_pro/features/workboard/workboard_page.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/dashboard_repository.dart';
import 'package:auto_lead_pro/repositories/notification_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:auto_lead_pro/repositories/recordings_repository.dart';
import 'package:auto_lead_pro/repositories/settings_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

AppUser u(AppRole r, {List<(String, String?)> areas = const [], List<String> bdm = const ['x', 'y']}) =>
    AppUser(id: 'me', email: 'a@b.c', name: 'Sample Person', roles: [RoleRow(r, r == AppRole.areaManager ? null : 'c', 'b')], bdmClientIds: bdm, areas: areas);

class Auth extends AuthRepository {
  AppUser me_ = u(AppRole.owner);
  @override
  AppUser get me => me_;
}

class Mem extends GotrueAsyncStorage {
  const Mem();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> setItem({required String key, required String value}) async {}
  @override
  Future<void> removeItem({required String key}) async {}
}

final asked = <Uri>[];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // What each role gets. Change this table only together with the web menu.
  const expected = {
    AppRole.superAdmin: (['Dashboard', 'Leads', 'Today & Missed', 'Notifications', 'More'], 'Network Overview', true, false),
    AppRole.bdm: (['Dashboard', 'Leads', 'Today & Missed', 'Notifications', 'More'], 'BDM Console', true, false),
    AppRole.owner: (['Dashboard', 'Leads', 'Today & Missed', 'Notifications', 'More'], 'Dealership Dashboard', true, false),
    AppRole.areaManager: (['Dashboard', 'Leads', 'Today & Missed', 'Notifications', 'More'], 'Area Dashboard', false, false),
    AppRole.manager: (['Dashboard', 'Leads', 'Today & Missed', 'Notifications', 'More'], 'Branch Dashboard', true, true),
    AppRole.headTelecaller: (['Dashboard', 'Leads', 'Today & Missed', 'Notifications', 'More'], 'Workboard', true, true),
    AppRole.telecaller: (['Dashboard', 'Leads', 'Today & Missed', 'Notifications', 'More'], 'Workboard', true, true),
    AppRole.viewer: (['Dashboard', 'Leads', 'Notifications', 'More'], 'Overview', false, false),
  };

  group('every role', () {
    for (final e in expected.entries) {
      test(e.key.name, () {
        final user = u(e.key);
        expect(tabsFor(user).map((t) => t.label), e.value.$1);
        expect(user.homeTitle, e.value.$2);
        expect(user.canAddLeads, e.value.$3, reason: 'add lead');
        expect(user.canSetAvailability, e.value.$4, reason: 'online switch');
      });
    }
    test('the table covers every role', () => expect(expected.keys.toSet(), AppRole.values.toSet()));
  });

  group('query limits', () {
    test('per role', () {
      expect([u(AppRole.superAdmin).scopeClientIds, u(AppRole.superAdmin).scopeBranchIds], [null, null]);
      expect([u(AppRole.bdm).scopeClientIds, u(AppRole.bdm).scopeBranchIds], [['x', 'y'], null]);
      expect([u(AppRole.owner).scopeClientIds, u(AppRole.owner).scopeBranchIds], [['c'], null]);
      for (final r in [AppRole.manager, AppRole.headTelecaller, AppRole.telecaller, AppRole.viewer]) {
        expect([u(r).scopeClientIds, u(r).scopeBranchIds], [['c'], ['b']], reason: r.name);
      }
    });
    test('area managers use their area assignments', () {
      expect(u(AppRole.areaManager, areas: [('c1', 'b1'), ('c2', 'b2')]).scopeBranchIds, ['b1', 'b2']);
      expect(u(AppRole.areaManager, areas: [('c1', 'b1'), ('c2', 'b2')]).scopeClientIds, ['c1', 'c2']);
      final whole = u(AppRole.areaManager, areas: [('c1', null), ('c2', 'b2')]);
      expect([whole.scopeClientIds, whole.scopeBranchIds], [['c1', 'c2'], null]);
      final none = u(AppRole.areaManager);
      expect([none.scopeClientIds, none.scopeBranchIds], [<String>[], null]); // sees nothing, never everything
    });
    test('a BDM without clients sees nothing, never everything', () {
      expect(u(AppRole.bdm, bdm: const []).scopeClientIds, isEmpty);
    });
  });

  group('home screen', () {
    final auth = Auth();
    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(
          url: 'https://x.supabase.co', publishableKey: 'k',
          httpClient: MockClient((r) async {
            asked.add(r.url);
            return http.Response(r.url.path.contains('rpc/branch_has_active_head_tc') ? 'false' : '[]', 200,
                headers: {'content-type': 'application/json'}, request: r);
          }),
          authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
    });

    for (final role in AppRole.values) {
      testWidgets('${role.name}: right pages, every tab opens', (t) async {
        t.view.physicalSize = const Size(412, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        auth.me_ = u(role, areas: const [('c', 'b')]);
        asked.clear();
        await t.pumpWidget(MultiRepositoryProvider(
          providers: [
            RepositoryProvider<AuthRepository>.value(value: auth),
            RepositoryProvider(create: (_) => LeadRepository(auth)),
            RepositoryProvider(create: (_) => DashboardRepository()),
            RepositoryProvider(create: (_) => NotificationRepository()),
            RepositoryProvider(create: (_) => SettingsRepository(auth)),
            RepositoryProvider(create: (_) => RecordingsRepository()),
            RepositoryProvider.value(value: ThemeController(ThemeMode.dark)),
          ],
          child: BlocProvider(
            create: (_) => SessionCubit(auth),
            child: MaterialApp(theme: AppTheme.dark(), home: HomeShell(user: auth.me_)),
          ),
        ));
        await t.pumpAndSettle();
        final user = auth.me_;
        expect(find.byType(user.isFieldStaff ? WorkboardPage : DashboardPage), findsOneWidget);
        if (!user.isFieldStaff) expect(find.text(user.homeTitle), findsOneWidget);
        if (!user.isFieldStaff) {
          await t.scrollUntilVisible(find.text('Revenue Analytics'), 400,
              scrollable: find.descendant(of: find.byType(DashboardPage), matching: find.byType(Scrollable)).first);
          expect(find.text('CALL RECORDINGS · LAST 30 DAYS'), user.canPlayRecordings ? findsOneWidget : findsNothing,
              reason: 'recording cards');
        }
        final pages = {'Leads': LeadListPage, 'Today & Missed': WorkQueuePage, 'Notifications': NotificationsPage, 'More': SettingsPage};
        for (final tab in tabsFor(user).skip(1)) {
          await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab.label)));
          await t.pumpAndSettle();
          expect(find.byType(pages[tab.label]!), findsOneWidget, reason: tab.label);
          if (tab.label == 'Leads') expect(find.text('Add lead'), user.canAddLeads ? findsOneWidget : findsNothing);
          if (tab.label == 'More') {
            expect(find.text('Call recordings'), user.canPlayRecordings ? findsOneWidget : findsNothing, reason: 'recordings link');
          }
        }
        expect(t.takeException(), isNull);
        // No lead or follow-up query left unlimited, except for the super admin.
        if (role != AppRole.superAdmin) {
          for (final q in asked.where((x) => x.path.endsWith('/leads') || x.path.endsWith('/lead_follow_ups'))) {
            expect(q.queryParameters.containsKey('client_id'), isTrue, reason: '$q');
          }
        }
      });
    }

    testWidgets('the profile button opens Settings for a viewer too', (t) async {
      t.view.physicalSize = const Size(412, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      auth.me_ = u(AppRole.viewer);
      await t.pumpWidget(MultiRepositoryProvider(
        providers: [
          RepositoryProvider<AuthRepository>.value(value: auth),
          RepositoryProvider(create: (_) => LeadRepository(auth)),
          RepositoryProvider(create: (_) => DashboardRepository()),
          RepositoryProvider(create: (_) => NotificationRepository()),
          RepositoryProvider(create: (_) => SettingsRepository(auth)),
          RepositoryProvider.value(value: ThemeController(ThemeMode.dark)),
        ],
        child: BlocProvider(create: (_) => SessionCubit(auth), child: MaterialApp(theme: AppTheme.dark(), home: HomeShell(user: auth.me_))),
      ));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Profile and settings'));
      await t.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
    });
  });

  for (final w in [280.0, 360.0, 412.0]) {
    for (final sc in [1.0, 1.5, 2.0]) {
      testWidgets('bottom menu fits ${w}x$sc', (t) async {
        t.view.physicalSize = Size(w, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final tabs = tabsFor(u(AppRole.manager));
        await t.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(sc)), child: child!),
          home: Scaffold(
            bottomNavigationBar: NavigationBar(
              selectedIndex: 2,
              destinations: [for (final x in tabs) NavigationDestination(icon: Icon(x.icon), label: x.label, tooltip: x.label)],
            ),
          ),
        ));
        expect(t.takeException(), isNull);
      });
    }
  }
}
