import 'dart:async';
import 'dart:convert';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/features/leads/lead_list_cubit.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:auto_lead_pro/models/lead_filter.dart';
import 'package:auto_lead_pro/models/work_queue.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_metrics.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

AppUser user(AppRole r) => AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(r, 'c', 'b')], bdmClientIds: const ['x']);

class FakeAuth extends AuthRepository {
  AppUser u = user(AppRole.manager);
  @override
  AppUser get me => u;
}

Map<String, dynamic> row(String id, {String status = 'Hot', String? next}) => {
      'id': id, 'client_id': 'c', 'branch_id': 'b', 'name': 'N', 'phone': '1', 'status': status, 'source': 'Facebook', 'assigned_to': 'me',
      'next_followup': next, 'created_at': '2026-11-01T00:00:00Z', 'call_attempts': 0,
    };

final calls = <http.Request>[];
http.Response Function(http.Request) reply = (_) => http.Response('[]', 200);
http.Response j(Object? o, [int code = 200]) => http.Response(jsonEncode(o), code, headers: {'content-type': 'application/json'});

Future<Uri> urlFor(AppRole r, String metric, {LeadFilter? f}) async {
  late Uri url;
  final c = SupabaseClient('https://x.supabase.co', 'k', httpClient: MockClient((q) async { url = q.url; return http.Response('[]', 200, request: q); }));
  await LeadMetrics.apply(c.from('leads').select('id'), metric, user(r), DateTime.utc(2026, 12, 1, 6), filter: f);
  await c.dispose();
  return url;
}

Lead lead(String id, DateTime created) => Lead.fromJson({...row(id), 'created_at': created.toIso8601String()});
const can = LeadPermissions(work: true, pick: false, assign: false, route: false, reopen: false);

class _Mem extends GotrueAsyncStorage {
  const _Mem();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> setItem({required String key, required String value}) async {}
  @override
  Future<void> removeItem({required String key}) async {}
}

class SlowRepo extends LeadRepository {
  SlowRepo() : super(FakeAuth());
  final gates = <String, Completer<List<Lead>>>{};
  bool fail = false;
  @override
  Future<List<Lead>> list(String metric, {String? branchId, String? search, LeadFilter? filter, int offset = 0, int limit = 30}) async {
    if (fail) throw const AppException('down');
    return gates[search ?? '']?.future ?? Future.value([lead('1', DateTime.utc(2026))]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final auth = FakeAuth();
  late LeadRepository repo;

  setUpAll(() async {
    await Supabase.initialize(
      url: 'https://x.supabase.co', publishableKey: 'k',
      httpClient: MockClient((r) async { calls.add(r); final x = reply(r); return http.Response(x.body, x.statusCode, headers: x.headers, request: r); }),
      authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: _Mem(), detectSessionInUri: false),
    );
    repo = LeadRepository(auth);
  });
  setUp(() { calls.clear(); auth.u = user(AppRole.manager); });

  group('filters', () {
    test('narrow the query', () async {
      final q = (await urlFor(AppRole.manager, 'open', f: LeadFilter(statuses: {'Hot', 'Booking'}, sources: {'Walk-In'}, staffId: 's', from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 2)))).queryParametersAll;
      expect(q['status'], ['in.("Hot","Booking")']);
      expect(q['source'], ['in.("Walk-In")']);
      expect(q['or'], contains('(picked_by.eq.s,assigned_to.eq.s,assigned_user_id.eq.s,head_telecaller_id.eq.s)'));
      expect(q['created_at'], ['gte.2026-11-30T18:30:00.000Z', 'lt.2026-12-02T18:30:00.000Z']);
      expect(q['client_id'], ['in.("c")']);
    });
    test('a closed status is possible on the general list', () async {
      expect((await urlFor(AppRole.manager, 'open', f: const LeadFilter(statuses: {'Lost'}))).queryParametersAll['status'], ['in.("Lost")']);
      expect((await urlFor(AppRole.telecaller, 'my_open', f: const LeadFilter(statuses: {'Lost'}))).queryParametersAll['status'], ['in.("Lost")']);
    });
    test('on a tile list the tile rule stays', () async {
      expect((await urlFor(AppRole.manager, 'overdue', f: const LeadFilter(statuses: {'Lost'}))).queryParametersAll['status']!.length, 2);
    });
    test('none means unchanged', () async {
      expect((await urlFor(AppRole.manager, 'open', f: const LeadFilter())).query, (await urlFor(AppRole.manager, 'open')).query);
    });
    test('count and removal', () {
      final f = LeadFilter(statuses: {'Hot'}, sources: {'Walk-In'}, staffId: 's', from: DateTime(2026));
      expect(f.count, 4);
      expect(f.withoutStatus('Hot').withoutSource('Walk-In').withoutStaff().withoutDates().isEmpty, isTrue);
    });
  });

  group('list', () {
    test('a late reply for an old search is ignored', () async {
      final r = SlowRepo();
      r.gates['a'] = Completer();
      final c = LeadListCubit(r, 'open');
      final first = c.load(search: 'a');
      await c.load(search: 'b');
      r.gates['a']!.complete([]);
      await first;
      expect(c.state.items.single.id, '1');
      await c.close();
    });
    test('a failed background reload keeps the list', () async {
      final r = SlowRepo();
      final c = LeadListCubit(r, 'open');
      await c.load();
      r.fail = true;
      await c.load(silent: true);
      expect(c.state.items, isNotEmpty);
      await c.close();
    });
    test('filters are sent and kept for search', () async {
      final c = LeadListCubit(SlowRepo(), 'open');
      await c.load(filter: const LeadFilter(statuses: {'Hot'}));
      await c.load(search: 'x');
      expect(c.filter.statuses, {'Hot'});
      await c.close();
    });
  });

  group('queue rules', () {
    final now = DateTime.utc(2026, 12, 1, 6); // 11:30 India
    WorkQueue build(List<FollowUpTask> t, {List<Lead> un = const []}) => WorkQueue.build(
        tasks: t, now: now, leads: {for (final id in ['a', 'b']) id: (lead(id, DateTime.utc(2026, 11)), can)}, uncontacted: [for (final l in un) (l, can)]);

    test('past due is missed, later today is today, tomorrow is neither', () {
      final q = build([
        FollowUpTask('1', 'a', now.subtract(const Duration(minutes: 1)), 'manual'),
        FollowUpTask('2', 'b', now.add(const Duration(hours: 1)), 'manual'),
        FollowUpTask('3', 'b', DateTime.utc(2026, 12, 1, 18, 30), 'manual'),
        FollowUpTask('4', 'gone', now, 'manual'),
      ]);
      expect(q.missed.map((i) => i.task!.id), ['1']);
      expect(q.today.map((i) => i.task!.id), ['2']);
    });
    test('uncontacted: 5 minutes, and not twice', () {
      final q = build([FollowUpTask('1', 'a', now.subtract(const Duration(hours: 1)), 'manual')], un: [
        lead('a', DateTime.utc(2026, 11)), lead('n', now.subtract(const Duration(minutes: 2))), lead('o', now.subtract(const Duration(minutes: 6))),
      ]);
      expect(q.today.single.lead.id, 'n');
      expect(q.today.single.needsFirstContact, isTrue);
      expect(q.missed.map((i) => i.lead.id).toSet(), {'a', 'o'});
      expect(q.missed.length, 2);
    });
    test('oldest first', () {
      final q = build([FollowUpTask('1', 'a', now.subtract(const Duration(minutes: 1)), ''), FollowUpTask('2', 'b', now.subtract(const Duration(days: 1)), '')]);
      expect(q.missed.map((i) => i.task!.id), ['2', '1']);
    });
  });

  group('loading the queue', () {
    test('telecallers load only their own follow-ups', () async {
      auth.u = user(AppRole.telecaller);
      reply = (r) => j(r.url.path.contains('rpc') ? false : []);
      await repo.workQueue();
      final t = calls.firstWhere((r) => r.url.path.endsWith('lead_follow_ups')).url.queryParametersAll;
      expect(t['assigned_staff'], ['eq.me']);
      expect(t['status'], ['eq.pending']);
    });
    test('managers load their branch', () async {
      reply = (r) => j([]);
      await repo.workQueue();
      expect(calls.firstWhere((r) => r.url.path.endsWith('lead_follow_ups')).url.queryParametersAll['branch_id'], ['in.("b")']);
    });
    test('an unlimited account is not queried', () async {
      auth.u = user(AppRole.superAdmin);
      await expectLater(repo.workQueue(), throwsA(isA<AppException>()));
      expect(calls, isEmpty);
    });
  });

  group('reschedule', () {
    final due = DateTime.now().toUtc().add(const Duration(days: 2));
    http.Response normal(http.Request r) {
      final p = r.url.path;
      if (p.endsWith('/leads')) return j(r.method == 'GET' ? row('L', next: due.toIso8601String()) : [{'id': 'L'}]);
      if (p.endsWith('lead_follow_ups') && r.method == 'GET') return j([{'id': 'old1'}, {'id': 'old2'}]);
      return http.Response('', 201);
    }

    test('saves the new follow-up before closing the old ones', () async {
      reply = normal;
      await repo.reschedule('L', due, 'call later please');
      final w = calls.where((r) => r.url.path.endsWith('lead_follow_ups') && r.method != 'GET').toList();
      expect(w.map((r) => r.method), ['POST', 'PATCH']);
      expect(jsonDecode(w.last.body), {'status': 'superseded'});
      expect(w.last.url.queryParametersAll['id'], ['in.("old1","old2")']);
      expect(jsonDecode(w.first.body)['source'], 'manual');
      final writes = calls.where((r) => r.url.path.endsWith('/leads') && r.method == 'PATCH').map((r) => jsonDecode(r.body) as Map);
      expect(writes.every((b) => !b.containsKey('status')), isTrue);
    });
    test('if saving fails, the old follow-up stays', () async {
      reply = (r) => r.url.path.endsWith('lead_follow_ups') && r.method == 'POST' ? j({'code': 'XX', 'message': 'no'}, 400) : normal(r);
      await expectLater(repo.reschedule('L', due, 'call later'), throwsA(isA<AppException>()));
      expect(calls.where((r) => r.url.path.endsWith('lead_follow_ups') && r.method == 'PATCH'), isEmpty);
    });
    test('a blocked lead changes nothing', () async {
      reply = (r) => r.url.path.endsWith('/leads') && r.method == 'PATCH' ? j([]) : normal(r);
      await expectLater(repo.reschedule('L', due, 'call later'), throwsA(isA<AppException>()));
      expect(calls.where((r) => r.url.path.endsWith('lead_follow_ups') && r.method != 'GET'), isEmpty);
    });
    test('past times, closed leads and short notes are refused before any write', () async {
      reply = normal;
      await expectLater(repo.reschedule('L', DateTime.now().subtract(const Duration(hours: 1)), 'abc'), throwsA(isA<AppException>()));
      await expectLater(repo.reschedule('L', due, 'a'), throwsA(isA<AppException>()));
      reply = (r) => j(row('L', status: 'Lost'));
      await expectLater(repo.reschedule('L', due, 'abc'), throwsA(isA<AppException>()));
      expect(calls.where((r) => r.method != 'GET'), isEmpty);
    });
    test('says so when the remark made the server close the lead', () async {
      var reads = 0;
      reply = (r) => r.url.path.endsWith('/leads') && r.method == 'GET' ? j(row('L', status: reads++ == 0 ? 'Hot' : 'Not Interested')) : normal(r);
      await expectLater(repo.reschedule('L', due, 'not interested'), throwsA(predicate((e) => '$e'.contains('closed'))));
    });
  });
}
