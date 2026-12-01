import 'dart:async';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/load_state.dart';
import 'package:auto_lead_pro/features/workboard/workboard_cubit.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/repositories/lead_metrics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Future<Map<String, List<String>>> queryFor(AppRole role, {String? client = 'c1', String? branch = 'b1'}) async {
  late Uri url;
  final c = SupabaseClient('https://x.supabase.co', 'k',
      httpClient: MockClient((r) async {
        url = r.url;
        return http.Response('[]', 200, headers: {'content-type': 'application/json'}, request: r);
      }));
  final u = AppUser(id: 'me', email: '', name: '', roles: [RoleRow(role, client, branch)], bdmClientIds: const ['c9']);
  await LeadMetrics.apply(c.from('leads').select('id'), 'uncontacted', u, DateTime.now());
  await c.dispose();
  return url.queryParametersAll;
}

void main() {
  group('every scoped role limits the query', () {
    for (final r in [AppRole.viewer, AppRole.areaManager, AppRole.owner, AppRole.manager, AppRole.headTelecaller, AppRole.telecaller]) {
      test(r.name, () async => expect((await queryFor(r))['client_id'], ['eq.c1']));
    }
    for (final r in [AppRole.viewer, AppRole.manager, AppRole.headTelecaller, AppRole.telecaller]) {
      test('${r.name} branch', () async => expect((await queryFor(r))['branch_id'], ['in.("b1")']));
    }
    test('viewer without a branch', () async => expect((await queryFor(AppRole.viewer, branch: null))['branch_id'], isNull));
    test('super admin is not limited', () async => expect((await queryFor(AppRole.superAdmin))['client_id'], isNull));
  });

  test('a blank server error is still readable', () {
    expect(friendlyDbError('500', ''), isNotEmpty);
    expect(friendlyDbError(null, '   ').trim(), isNotEmpty);
  });

  testWidgets('refreshes never overlap', (tester) async {
    var calls = 0;
    final gate = Completer<Map<String, int>>();
    final cubit = WorkboardCubit(() { calls++; return gate.future; });
    final a = cubit.refresh();
    final b = cubit.refresh(silent: true);
    expect(calls, 1);
    gate.complete({'x': 1});
    await Future.wait([a, b]);
    expect((cubit.state as Loaded<Map<String, int>>).data, {'x': 1});
    await cubit.close();
  });

  testWidgets('polls only while active', (tester) async {
    var calls = 0;
    final cubit = WorkboardCubit(() async { calls++; return {}; });
    await cubit.refresh();
    await tester.pump(const Duration(minutes: 3));
    expect(calls, 1);
    cubit.setActive(true);
    await tester.pump(const Duration(seconds: 59));
    expect(calls, 1);
    await tester.pump(const Duration(seconds: 2));
    expect(calls, 2);
    cubit.setActive(false);
    await tester.pump(const Duration(minutes: 5));
    expect(calls, 2);
    await cubit.close();
  });

  testWidgets('three failures pause polling until Retry', (tester) async {
    var calls = 0;
    var fail = true;
    final cubit = WorkboardCubit(() async { calls++; if (fail) throw const AppException('no'); return {'x': 2}; });
    cubit.setActive(true);
    await cubit.refresh();
    await tester.pump(const Duration(seconds: 61));
    await tester.pump(const Duration(seconds: 61));
    expect(calls, 3);
    await tester.pump(const Duration(minutes: 10));
    expect(calls, 3);
    fail = false;
    await cubit.refresh();
    expect(calls, 4);
    await tester.pump(const Duration(seconds: 61));
    expect(calls, 5);
    await cubit.close();
  });

  testWidgets('a failed background refresh keeps the old numbers', (tester) async {
    var fail = false;
    final cubit = WorkboardCubit(() async { if (fail) throw const AppException('no'); return {'x': 1}; });
    await cubit.refresh();
    fail = true;
    await cubit.refresh(silent: true);
    expect((cubit.state as Loaded<Map<String, int>>).data, {'x': 1});
    await cubit.close();
  });
}
