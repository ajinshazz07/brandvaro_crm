import 'dart:convert';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/features/dashboard/dashboard_cubit.dart';
import 'package:auto_lead_pro/features/dashboard/dashboard_page.dart';
import 'package:auto_lead_pro/features/lead_detail/sheets.dart';
import 'package:auto_lead_pro/features/settings/availability_cubit.dart';
import 'package:auto_lead_pro/repositories/settings_repository.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/dashboard.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

AppUser user(AppRole r) => AppUser(id: 'me', email: '', name: 'Sample', roles: [RoleRow(r, 'c', r == AppRole.owner ? null : 'b')]);

class FakeAuth extends AuthRepository {
  AppUser u = user(AppRole.manager);
  @override
  AppUser get me => u;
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

Map<String, dynamic> leadRow({String? assigned = 't1', String status = 'Hot'}) => {
      'id': 'L',
      'client_id': 'c',
      'branch_id': 'b',
      'name': 'N',
      'phone': '1',
      'status': status,
      'source': 'Facebook',
      'assigned_to': assigned,
      'created_at': '2026-11-01T00:00:00Z',
      'call_attempts': 0,
    };

final calls = <http.Request>[];
var headTc = false;
var assignedNow = 't1';
Object? distributeReply = {'ok': true, 'assigned': 3, 'skipped': 1, 'telecallers': 2};

http.Response j(Object? o, http.Request r) => http.Response(jsonEncode(o), 200, headers: {'content-type': 'application/json'}, request: r);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final auth = FakeAuth();
  late LeadRepository repo;

  setUpAll(() async {
    await Supabase.initialize(
        url: 'https://x.supabase.co',
        publishableKey: 'k',
        httpClient: MockClient((r) async {
          calls.add(r);
          final p = r.url.path;
          if (p.endsWith('/branch_has_active_head_tc')) return j(headTc, r);
          if (p.endsWith('/head_tc_list_branch_telecallers')) {
            return j([
              {'user_id': 't1', 'name': 'Asha'},
              {'user_id': 't2', 'name': 'Zoya'},
              {'user_id': 't3', 'name': 'Bala'}
            ], r);
          }
          if (p.endsWith('/manager_auto_distribute_queue')) return j(distributeReply, r);
          if (p.contains('/rpc/')) return j({'ok': true}, r);
          if (p.endsWith('/profiles')) {
            return j([
              {'id': 't2', 'availability_status': 'online', 'availability_until': null},
              {'id': 't3', 'availability_status': 'offline', 'availability_until': null},
            ], r);
          }
          if (p.endsWith('/leads')) return j(leadRow(assigned: assignedNow), r);
          return j([], r);
        }),
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
    repo = LeadRepository(auth);
  });
  setUp(() {
    calls.clear();
    headTc = false;
    assignedNow = 't1';
    auth.u = user(AppRole.manager);
  });

  Map<String, dynamic> rpcBody(String name) => jsonDecode(calls.lastWhere((c) => c.url.path.endsWith('/$name')).body) as Map<String, dynamic>;
  bool called(String name) => calls.any((c) => c.url.path.endsWith('/$name'));

  group('who may do what', () {
    test('send to queue: lead managers only, and only an assigned open lead', () {
      for (final r in [AppRole.owner, AppRole.manager, AppRole.superAdmin]) {
        expect(permissionsFor(user(r), leadRow(), headTcActive: false).release, isTrue, reason: '$r');
      }
      for (final r in [AppRole.telecaller, AppRole.headTelecaller, AppRole.viewer, AppRole.areaManager]) {
        expect(permissionsFor(user(r), leadRow(), headTcActive: false).release, isFalse, reason: '$r');
      }
      expect(permissionsFor(user(AppRole.manager), leadRow(assigned: null), headTcActive: false).release, isFalse);
      expect(permissionsFor(user(AppRole.manager), leadRow(status: 'Sale Closed'), headTcActive: false).release, isFalse);
    });
    test('the Head Telecaller path needs no reason, as on the web', () {
      expect(permissionsFor(user(AppRole.headTelecaller), leadRow(), headTcActive: true).reasonNeeded, isFalse);
      expect(permissionsFor(user(AppRole.manager), leadRow(), headTcActive: true).reasonNeeded, isTrue);
    });
    test('reason text is stored like the web', () {
      expect(reassignReason('Manager decision', '  '), 'Manager decision');
      expect(reassignReason('Other', ' on leave '), 'Other: on leave');
    });
    test('distribute messages', () {
      expect(DistributeResult.fromJson({'assigned': 3, 'skipped': 1, 'telecallers': 2}).message,
          '3 leads shared between 2 telecallers. 1 were taken by someone else first.');
      expect(DistributeResult.fromJson({'assigned': 0, 'reason': 'no_active_telecallers'}).message, contains('No active telecallers'));
      expect(DistributeResult.fromJson({'assigned': 0, 'telecallers': 2}).message, contains('queue is empty'));
    });
  });

  group('server requests', () {
    test('reassign sends the reason to reassign_lead', () async {
      await repo.assign('L', 't2', reason: 'Manager decision: busy');
      expect(rpcBody('reassign_lead'), {'_lead_id': 'L', '_new_assignee': 't2', '_reason': 'Manager decision: busy'});
    });
    test('send to queue = no assignee', () async {
      await repo.assign('L', null, reason: 'Staff unavailable');
      expect(rpcBody('reassign_lead')['_new_assignee'], isNull);
    });
    test('no reason, or the same person: refused before any change', () async {
      await expectLater(repo.assign('L', 't2'), throwsA(isA<AppException>()));
      await expectLater(repo.assign('L', 't1', reason: 'Other'), throwsA(isA<AppException>()));
      expect(called('reassign_lead'), isFalse);
    });
    test('Head Telecaller in a Head Telecaller branch uses the head_tc functions', () async {
      auth.u = user(AppRole.headTelecaller);
      headTc = true;
      await repo.assign('L', 't2');
      expect(rpcBody('head_tc_reassign_lead'), {'_lead_id': 'L', '_telecaller_id': 't2'});
      expect(called('reassign_lead'), isFalse);
    });
    test('choices: not the current owner, Offline last', () async {
      final list = await repo.assignChoices(Lead.fromJson(leadRow()));
      expect(list.map((s) => (s.id, s.offline)), [('t2', false), ('t3', true)]);
    });
    test('auto-distribute: the branch and limit go to the server', () async {
      final r = await repo.autoDistribute('b');
      expect(rpcBody('manager_auto_distribute_queue'), {'_branch_id': 'b', '_limit': 50});
      expect(r.assigned, 3);
    });
    test('auto-distribute is refused in a Head Telecaller branch', () async {
      headTc = true;
      await expectLater(repo.autoDistribute('b'), throwsA(isA<AppException>()));
      expect(called('manager_auto_distribute_queue'), isFalse);
    });
  });

  Future<void> sheet(WidgetTester t, {bool allowQueue = true, bool reasonNeeded = true, double width = 412, double scale = 1}) async {
    t.view.physicalSize = Size(width, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.dark(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
      home: Scaffold(
        body:
            AssignSheet(lead: Lead.fromJson({...leadRow(), 'assignee_name': 'Asha'}), repo: repo, allowQueue: allowQueue, reasonNeeded: reasonNeeded),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('reassign sheet: needs a person and a reason, then saves', (t) async {
    await sheet(t);
    expect(find.text('Reassign lead'), findsOneWidget);
    expect(find.text('Common queue'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Reassign'));
    await t.pump();
    expect(find.text('Choose who gets this lead.'), findsOneWidget);
    await t.tap(find.text('Zoya'));
    await t.tap(find.widgetWithText(FilledButton, 'Reassign'));
    await t.pump();
    expect(find.text('Choose a reason.'), findsOneWidget);
    expect(called('reassign_lead'), isFalse);
    await t.tap(find.text('Manager decision'));
    await t.enterText(find.byType(TextField), 'covering');
    await t.tap(find.widgetWithText(FilledButton, 'Reassign'));
    await t.pumpAndSettle();
    expect(rpcBody('reassign_lead')['_reason'], 'Manager decision: covering');
  });

  testWidgets('an Offline person asks first', (t) async {
    await sheet(t);
    await t.tap(find.text('Bala'));
    await t.tap(find.text('Other'));
    await t.tap(find.widgetWithText(FilledButton, 'Reassign'));
    await t.pumpAndSettle();
    expect(find.text('This person is Offline'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(called('reassign_lead'), isFalse);
  });

  testWidgets('no queue option without permission; no reason on the HTC path', (t) async {
    await sheet(t, allowQueue: false, reasonNeeded: false);
    expect(find.text('Common queue'), findsNothing);
    expect(find.text('Reason'), findsNothing);
  });

  for (final w in [280.0, 412.0]) {
    for (final sc in [1.0, 2.0]) {
      testWidgets('sheet fits ${w}x$sc', (t) async {
        await sheet(t, width: w, scale: sc);
        expect(t.takeException(), isNull);
      });
    }
  }

  Future<List<String>> dash(WidgetTester t, AppRole role, {String? branch, double width = 412, double scale = 1}) async {
    final asked = <String>[];
    t.view.physicalSize = Size(width, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = DashboardState(
      branchId: branch,
      branches: const Part(loaded: true, data: [BranchInfo('b', 'North', '', 'active', null), BranchInfo('b2', 'South', '', 'active', null)]),
    );
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
      home: BlocProvider(
          create: (_) => AvailabilityCubit(SettingsRepository(auth)),
          child: DashboardView(
            user: user(role),
            state: s,
            onRefresh: () async {},
            onBranch: (_) {},
            onOpenSettings: () {},
            onAddLead: () {},
            onOpenList: (m, _) => asked.add('list:$m'),
            onDistribute: (b, name) async => asked.add('distribute:$b:$name'),
          )),
    ));
    await t.pump();
    return asked;
  }

  testWidgets('team tools: owner with one branch chosen', (t) async {
    final asked = await dash(t, AppRole.owner, branch: 'b');
    await t.tap(find.text('Auto-distribute queue'));
    await t.tap(find.text('See waiting leads'));
    expect(asked, ['distribute:b:North', 'list:queue']);
  });

  testWidgets('team tools: all branches = choose one first', (t) async {
    final asked = await dash(t, AppRole.owner);
    expect(find.textContaining('Choose one branch above'), findsOneWidget);
    await t.tap(find.text('Auto-distribute queue'));
    expect(asked, isEmpty);
  });

  testWidgets('team tools: not for telecallers, HTC or viewers', (t) async {
    for (final r in [AppRole.headTelecaller, AppRole.viewer, AppRole.areaManager]) {
      await dash(t, r, branch: 'b');
      expect(find.text('Team tools'), findsNothing, reason: '$r');
    }
  });

  for (final w in [280.0, 412.0]) {
    testWidgets('team tools fit ${w}x2', (t) async {
      await dash(t, AppRole.manager, branch: 'b', width: w, scale: 2);
      expect(t.takeException(), isNull);
    });
  }
}
