import 'dart:async';
import 'dart:convert';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/features/calendar/calendar_cubit.dart';
import 'package:auto_lead_pro/features/calendar/calendar_page.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/calendar.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:auto_lead_pro/models/work_queue.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Lead lead(String id) => Lead.fromJson({
      'id': id, 'client_id': 'c', 'branch_id': 'b', 'branch_name': 'A very long branch name that goes on', 'name': 'Customer $id With A Long Name', 'phone': '1',
      'phone_visible': true, 'status': 'Test Drive Scheduled', 'temperature': 'Hot', 'model': 'A long model', 'assignee_name': 'Long Person Name', 'created_at': '2026-11-01T00:00:00Z'});
const yes = LeadPermissions(work: true, pick: false, assign: false, route: false, reopen: false);
FollowUpTask task(String id, String lead, DateTime due) => FollowUpTask(id, lead, due, 'manual');

final day = DateTime.utc(2026, 12, 1);
CalendarData data(List<FollowUpTask> t, {bool capped = false}) => CalendarData.build(
    from: monthGrid(day).first, tasks: t, now: DateTime.utc(2026, 12, 1, 6), capped: capped, leads: {for (final id in ['a', 'b']) id: (lead(id), yes)});

class Auth extends AuthRepository {
  AppUser u = const AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(AppRole.manager, 'c', 'b')]);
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

Widget app(Widget home, {double scale = 1, bool dark = true}) => MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
    home: home);

Widget view(CalendarState s, List<String> log) => CalendarView(
    state: s, today: day, onMode: (m) => log.add('mode ${m.name}'), onDay: (d) => log.add('day ${dayKey(d)}'), onMove: (n) => log.add('move $n'),
    onToday: () => log.add('today'), onReload: () async => log.add('reload'), onOpen: (l) => log.add('open ${l.id}'), onCall: (l) => log.add('call ${l.id}'),
    onComplete: (l) => log.add('complete ${l.id}'), onReschedule: (l) => log.add('reschedule ${l.id}'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('dates', () {
    test('the month grid is 6 weeks from Monday and holds the month', () {
      final g = monthGrid(day);
      expect(g.length, 42);
      expect(dayKey(g.first), '2026-11-30');
      expect(g.first.weekday, DateTime.monday);
      for (var m = 1; m <= 24; m++) {
        final d = DateTime.utc(2026, m, 15);
        expect(monthGrid(d), containsAll([DateTime.utc(2026, m, 1), DateTime.utc(2026, m + 1, 0)]));
        expect(monthGrid(d), containsAll(weekOf(DateTime.utc(2026, m, 1))));
      }
    });
    test('week across a year end', () {
      expect(weekOf(DateTime.utc(2027, 1, 1)).map(dayKey), containsAll(['2026-12-28', '2027-01-03']));
    });
    test('moving by month keeps a valid day', () {
      expect(dayKey(move(DateTime.utc(2026, 1, 31), CalendarMode.month, 1)), '2026-02-28');
      expect(dayKey(move(DateTime.utc(2026, 3, 31), CalendarMode.month, -1)), '2026-02-28');
      expect(dayKey(move(day, CalendarMode.week, -1)), '2026-11-24');
      expect(dayKey(move(day, CalendarMode.day, 1)), '2026-12-02');
    });
    test('the planning window is 90 days back, 180 ahead', () {
      expect(inWindow(day.subtract(const Duration(days: 90)), day), isTrue);
      expect(inWindow(day.subtract(const Duration(days: 91)), day), isFalse);
      expect(inWindow(day.add(const Duration(days: 180)), day), isTrue);
      expect(inWindow(day.add(const Duration(days: 181)), day), isFalse);
    });
  });

  test('follow-ups go to their India day, in time order', () {
    final d = data([
      task('late', 'a', DateTime.utc(2026, 12, 1, 18, 29)), // 23:59 India, 1 Dec
      task('next', 'b', DateTime.utc(2026, 12, 1, 18, 30)), // 00:00 India, 2 Dec
      task('early', 'b', DateTime.utc(2026, 12, 1, 4)),
      task('closed', 'gone', DateTime.utc(2026, 12, 1, 5)),
    ]);
    expect(d.on(day).map((i) => i.task!.id), ['early', 'late']);
    expect(d.on(DateTime.utc(2026, 12, 2)).single.task!.id, 'next');
    expect(d.overdueOn(day), 1);
    expect(d.on(DateTime.utc(2026, 12, 9)), isEmpty);
  });

  group('loading', () {
    final calls = <http.Request>[];
    final auth = Auth();
    late LeadRepository repo;
    setUpAll(() async {
      await Supabase.initialize(
          url: 'https://x.supabase.co', publishableKey: 'k',
          httpClient: MockClient((r) async { calls.add(r); return http.Response(jsonEncode([]), 200, headers: {'content-type': 'application/json'}, request: r); }),
          authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
      repo = LeadRepository(auth);
    });
    setUp(calls.clear);

    test('asks only for open follow-ups of the shown weeks, in scope', () async {
      await repo.calendar(day);
      final q = calls.single.url.queryParametersAll;
      expect(q['due_at'], ['gte.2026-11-29T18:30:00.000Z', 'lt.2027-01-10T18:30:00.000Z']);
      expect(q['status'], ['eq.pending']);
      expect(q['branch_id'], ['in.("b")']);
      expect(calls.single.method, 'GET');
    });
    test('telecallers: their own', () async {
      auth.u = const AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(AppRole.telecaller, 'c', 'b')]);
      await repo.calendar(day);
      expect(calls.single.url.queryParametersAll['assigned_staff'], ['eq.me']);
    });
    test('an unlimited account is not queried', () async {
      auth.u = const AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(AppRole.superAdmin, null, null)]);
      await expectLater(repo.calendar(day), throwsA(isA<AppException>()));
      expect(calls, isEmpty);
    });
  });

  group('state', () {
    test('same month is not loaded again; another month is', () async {
      final asked = <String>[];
      final c = CalendarCubit((d) async { asked.add(dayKey(d)); return data([]); }, today: () => day);
      await c.load();
      await c.select(DateTime.utc(2026, 12, 20));
      c.setMode(CalendarMode.week);
      expect(asked.length, 1);
      await c.select(DateTime.utc(2027, 1, 20));
      expect(asked.length, 2);
      await c.close();
    });
    test('a late reply for the old month is ignored and its data not shown', () async {
      final slow = Completer<CalendarData>();
      final c = CalendarCubit((d) => d.month == 12 ? slow.future : Future.value(CalendarData.build(from: monthGrid(d).first, tasks: const [], leads: const {}, now: day)), today: () => day);
      final first = c.load();
      await c.select(DateTime.utc(2027, 1, 20));
      slow.complete(data([task('x', 'a', day)]));
      await first;
      expect(dayKey(c.state.data!.from), '2026-12-28');
      await c.close();
    });
    test('a failed refresh keeps the month; a failed new month shows the error', () async {
      var fail = false;
      final c = CalendarCubit((d) async => fail ? throw const AppException('down') : data([]), today: () => day);
      await c.load();
      fail = true;
      await c.load();
      expect(c.state.shown, isNotNull);
      expect(c.state.error, 'down');
      await c.select(DateTime.utc(2027, 1, 20));
      expect(c.state.shown, isNull);
      expect(c.state.error, 'down');
      await c.close();
    });
    test('cannot leave the planning window', () async {
      final c = CalendarCubit((d) async => data([]), today: () => day);
      await c.select(DateTime.utc(2030));
      expect(c.state.day, day);
      await c.close();
    });
  });

  final full = data([for (var i = 0; i < 30; i++) task('t$i', i.isEven ? 'a' : 'b', DateTime.utc(2026, 12, 1, 4, i))], capped: true);
  final states = {
    'full': (CalendarMode m) => CalendarState(mode: m, day: day, data: full),
    'empty': (CalendarMode m) => CalendarState(mode: m, day: day, data: data([])),
    'stale': (CalendarMode m) => CalendarState(mode: m, day: day, data: full, error: 'x'),
    'error': (CalendarMode m) => CalendarState(mode: m, day: day, error: 'The server is taking too long. Check your network and tap Retry.'),
    'loading': (CalendarMode m) => CalendarState(mode: m, day: day, loading: true),
  };
  for (final w in [280.0, 360.0, 412.0, 840.0, 1280.0]) {
    for (final sc in [1.0, 1.4, 2.0]) {
      for (final m in CalendarMode.values) {
        for (final e in states.entries) {
          for (final dark in [true, false]) {
            testWidgets('${e.key} ${m.name} fits $w x$sc $dark', (t) async {
              t.view.physicalSize = Size(w, 760);
              t.view.devicePixelRatio = 1;
              addTearDown(t.view.reset);
              await t.pumpWidget(app(view(e.value(m), []), scale: sc, dark: dark));
              await t.pump();
              expect(t.takeException(), isNull);
            });
          }
        }
      }
    }
  }
  testWidgets('landscape phone', (t) async {
    t.view.physicalSize = const Size(800, 360);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(view(states['full']!(CalendarMode.month), [])));
    expect(t.takeException(), isNull);
  });

  testWidgets('choosing a view, a day, next and today', (t) async {
    t.view.physicalSize = const Size(412, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final h = t.ensureSemantics();
    final log = <String>[];
    await t.pumpWidget(app(view(states['full']!(CalendarMode.month), log)));
    await t.tap(find.text('Week'));
    await t.tap(find.bySemanticsLabel(RegExp('^9 December, no follow-ups')));
    await t.tap(find.byTooltip('Next month'));
    await t.tap(find.byTooltip('Go to today'));
    expect(log, ['mode week', 'day 2026-12-09', 'move 1', 'today']);
    expect(find.bySemanticsLabel(RegExp('^1 December, 30 follow-ups')), findsOneWidget);
    h.dispose();
  });

  testWidgets('cards act on their lead', (t) async {
    t.view.physicalSize = const Size(412, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final log = <String>[];
    await t.pumpWidget(app(view(CalendarState(mode: CalendarMode.day, day: day, data: data([task('1', 'a', DateTime.utc(2026, 12, 1, 9))])), log)));
    for (final b in ['Call', 'Reschedule', 'Complete']) { await t.tap(find.text(b)); }
    expect(log, ['call a', 'reschedule a', 'complete a']);
  });

  testWidgets('unknown is never shown as none', (t) async {
    await t.pumpWidget(app(view(states['error']!(CalendarMode.day), [])));
    expect(find.textContaining('No follow-ups'), findsNothing);
    expect(find.textContaining('too long'), findsOneWidget);
  });
}
