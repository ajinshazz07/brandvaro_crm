import 'dart:convert';
import 'dart:io';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/storage/scope_store.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/core/theme/theme_controller.dart';
import 'package:auto_lead_pro/features/auth/session_cubit.dart';
import 'package:auto_lead_pro/features/home/home_shell.dart';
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

AppUser u(AppRole r, {List<String> bdm = const ['c1', 'c2']}) =>
    AppUser(id: 'me', email: 'a@b.c', name: 'Sample Person', roles: [RoleRow(r, r == AppRole.superAdmin || r == AppRole.bdm ? null : 'c1', null)], bdmClientIds: bdm);

class Auth extends AuthRepository {
  AppUser base = u(AppRole.owner);
  @override
  AppUser get me => base.withScope(scope.$1, scope.$2);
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
var down = false;

http.Response answer(http.Request r) {
  final p = r.url.path;
  Object body = [];
  if (p.endsWith('/branches')) body = [{'id': 'b1', 'name': 'North', 'city': '', 'status': 'active'}, {'id': 'b2', 'name': 'South', 'city': '', 'status': 'active'}];
  if (p.endsWith('/clients')) body = r.url.queryParameters.containsKey('select') && r.url.query.contains('brand') ? {'name': 'Alpha', 'brand': 'Demo'} : [{'id': 'c1', 'name': 'Alpha'}, {'id': 'c2', 'name': 'Beta'}];
  if (p.contains('branch_has_active_head_tc')) body = false;
  return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'}, request: r);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final auth = Auth();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
        url: 'https://x.supabase.co', publishableKey: 'k',
        httpClient: MockClient((r) async {
          if (down) throw const SocketException('no network');
          asked.add(r.url);
          return answer(r);
        }),
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
  });
  setUp(() async {
    asked.clear();
    down = false;
    connection.value = true;
    await auth.setScope(null, null);
  });

  group('narrowing', () {
    test('only ever narrows', () {
      final owner = u(AppRole.owner);
      expect(owner.withScope(null, 'b2').scopeBranchIds, ['b2']);
      expect(owner.withScope('other', null).scopeClientIds, ['c1']); // not theirs: ignored
      final bdm = u(AppRole.bdm);
      expect(bdm.withScope('c2', null).scopeClientIds, ['c2']);
      expect(bdm.withScope('zz', null).scopeClientIds, ['c1', 'c2']);
      expect(u(AppRole.superAdmin).withScope('c9', null).scopeClientIds, ['c9']);
      final manager = AppUser(id: 'm', email: '', name: '', roles: const [RoleRow(AppRole.manager, 'c1', 'b1')]);
      expect(manager.withScope(null, 'b9').scopeBranchIds, ['b1']); // other branch: ignored
    });
    test('who picks a dealership', () {
      expect(u(AppRole.superAdmin).canPickClient, isTrue);
      expect(u(AppRole.bdm).canPickClient, isTrue);
      expect(u(AppRole.bdm, bdm: const ['c1']).canPickClient, isFalse);
      expect(u(AppRole.owner).canPickClient, isFalse);
    });
    test('the choice is remembered per account', () async {
      SharedPreferences.setMockInitialValues({});
      const s = ScopeStore();
      await s.save('a', 'c1', 'b1');
      await s.save('b', null, 'b2');
      expect(await s.load('a'), ('c1', 'b1'));
      expect(await s.load('b'), (null, 'b2'));
      await s.save('a', null, null);
      expect(await s.load('a'), (null, null));
    });
  });

  group('connection', () {
    test('a network failure marks offline; the next answer marks online', () async {
      down = true;
      await expectLater(api(() => db.from('leads').select()), throwsA(isA<AppException>()));
      expect(connection.value, isFalse);
      down = false;
      await api(() => db.from('leads').select());
      expect(connection.value, isTrue);
    });
    test('a server error is not "offline"', () async {
      connection.value = false;
      await expectLater(api(() async => throw const PostgrestException(message: 'no')), throwsA(isA<AppException>()));
      expect(connection.value, isTrue);
    });
  });

  Future<void> shell(WidgetTester t) async {
    t.view.physicalSize = const Size(412, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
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
      child: BlocProvider(create: (_) => SessionCubit(auth), child: MaterialApp(theme: AppTheme.dark(), home: HomeShell(user: auth.base))),
    ));
    await t.pumpAndSettle();
  }

  Future<void> choose(WidgetTester t, String picker, String option) async {
    await t.tap(find.bySemanticsLabel(RegExp('^$picker: ')));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ListTile, option));
    await t.pumpAndSettle();
  }

  testWidgets('a branch chosen on Home limits the other pages, and is remembered', (t) async {
    final h = t.ensureSemantics();
    auth.base = u(AppRole.owner);
    await shell(t);
    await choose(t, 'Branch', 'South');
    expect(auth.scope, (null, 'b2'));
    asked.clear();
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Leads')));
    await t.pumpAndSettle();
    final q = asked.firstWhere((x) => x.path.endsWith('/leads') && (x.queryParameters['select'] ?? '').contains('name'));
    expect(q.queryParametersAll['branch_id'], ['in.("b2")']);
    expect(find.text('Showing: South'), findsOneWidget);
    // a new start keeps it
    await t.pumpWidget(const SizedBox());
    await shell(t);
    expect(find.bySemanticsLabel('Branch: South. Change'), findsOneWidget);
    // clear from the strip
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Leads')));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Show all'));
    await t.pumpAndSettle();
    expect(auth.scope, (null, null));
    expect(find.textContaining('Showing:'), findsNothing);
    h.dispose();
  });

  testWidgets('a remembered branch that is no longer allowed is dropped', (t) async {
    auth.base = u(AppRole.owner);
    await auth.setScope(null, 'gone');
    await shell(t);
    expect(auth.scope, (null, null));
  });

  testWidgets('a super admin picks a dealership; Today then works', (t) async {
    final h = t.ensureSemantics();
    auth.base = u(AppRole.superAdmin);
    await shell(t);
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Today & Missed')));
    await t.pumpAndSettle();
    expect(find.textContaining('Choose a dealership on the Home tab'), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Dashboard')));
    await t.pumpAndSettle();
    await choose(t, 'Dealership', 'Beta');
    expect(auth.scope, ('c2', null));
    asked.clear();
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Today & Missed')));
    await t.pumpAndSettle();
    expect(find.textContaining('Choose a dealership'), findsNothing);
    expect(asked.firstWhere((x) => x.path.endsWith('/lead_follow_ups')).queryParametersAll['client_id'], ['in.("c2")']);
    expect(find.text('Showing: Beta'), findsOneWidget);
    h.dispose();
  });

  testWidgets('roles without several dealerships see no dealership picker', (t) async {
    final h = t.ensureSemantics();
    auth.base = u(AppRole.owner);
    await shell(t);
    expect(find.bySemanticsLabel(RegExp('^Dealership: ')), findsNothing);
    h.dispose();
  });

  testWidgets('no connection: a notice on every page', (t) async {
    auth.base = u(AppRole.owner);
    await shell(t);
    expect(find.byType(OfflineBanner), findsNothing);
    down = true; // every request now fails, as on a phone without network
    connection.value = false;
    await t.pump();
    expect(find.textContaining('No connection'), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('More')));
    await t.pumpAndSettle();
    expect(find.textContaining('No connection'), findsOneWidget);
    down = false;
    connection.value = true;
    await t.pump();
    expect(find.textContaining('No connection'), findsNothing);
    await t.pump(const Duration(seconds: 20)); // let failed requests' timers end
  });

  for (final w in [280.0, 412.0]) {
    for (final sc in [1.0, 2.0]) {
      testWidgets('banners fit $w x$sc', (t) async {
        t.view.physicalSize = Size(w, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(
          theme: AppTheme.light(),
          builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(sc)), child: child!),
          home: Scaffold(body: Column(children: [const OfflineBanner(), ScopeStrip(label: 'A very long dealership name · A very long branch name', onChange: () {}, onClear: () {})])),
        ));
        expect(t.takeException(), isNull);
      });
    }
  }
}
