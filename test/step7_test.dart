import 'dart:convert';

import 'package:auto_lead_pro/core/load_state.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/features/notifications/notifications_cubit.dart';
import 'package:auto_lead_pro/features/notifications/notifications_page.dart';
import 'package:auto_lead_pro/models/app_notification.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/repositories/notification_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const me = AppUser(id: 'me', email: 'a@b.c', name: 'Sample', roles: [RoleRow(AppRole.manager, 'c1', 'b1')]);

class Mem extends GotrueAsyncStorage {
  const Mem();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> setItem({required String key, required String value}) async {}
  @override
  Future<void> removeItem({required String key}) async {}
}

final sent = <http.Request>[];
var rows = <Map<String, Object?>>[];
var failWrites = false;

Map<String, Object?> row(String id, String kind, {String? lead, bool read = false, String title = 'T', int minsAgo = 5}) => {
      'id': id, 'kind': kind, 'status': 'sent', 'title': title, 'body': 'Body $id', 'data': {'branch_name': 'North'},
      'lead_id': lead, 'branch_id': 'b1', 'client_id': 'c1',
      'created_at': DateTime.now().toUtc().subtract(Duration(minutes: minsAgo)).toIso8601String(),
      'opened_at': read ? DateTime.now().toUtc().toIso8601String() : null,
    };

AppNotification n(String id, String kind, {String? lead, bool read = false, String title = 'T'}) =>
    AppNotification.fromRow(row(id, kind, lead: lead, read: read, title: title));

class FakeRepo extends NotificationRepository {
  List<AppNotification> items;
  final opened = <String>[];
  List<String>? allRead;
  FakeRepo(this.items);
  @override
  Future<List<AppNotification>> inbox(AppUser me, {int days = 7, DateTime? now}) async => items;
  @override
  Future<void> markOpened(String id) async => opened.add(id);
  @override
  Future<void> markAllRead(AppUser me, List<String> ids) async {
    if (failWrites) throw Exception('Could not save');
    allRead = ids;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await Supabase.initialize(
        url: 'https://x.supabase.co', publishableKey: 'k',
        httpClient: MockClient((r) async {
          sent.add(r);
          final count = r.method == 'GET' && r.headers['Prefer']?.contains('count=exact') == true;
          return http.Response(r.url.path.contains('/rpc/') ? 'null' : jsonEncode(rows), 200,
              headers: {'content-type': 'application/json', if (count) 'content-range': '0-0/4'}, request: r);
        }),
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
  });
  setUp(() {
    sent.clear();
    rows = [];
    failWrites = false;
  });

  group('model', () {
    test('groups match the web', () {
      expect(NotificationGroup.of('missed_sla'), NotificationGroup.missed);
      expect(NotificationGroup.of('followup_due'), NotificationGroup.followupDue);
      expect(NotificationGroup.of('new_lead'), NotificationGroup.newLead);
      expect(NotificationGroup.of('branch_unassigned'), NotificationGroup.newLead);
      expect(NotificationGroup.of('branch_head_absent'), NotificationGroup.branch);
      expect(NotificationGroup.of('owner_summary'), NotificationGroup.system);
    });
    test('repeats collapse to the newest', () {
      final list = AppNotification.dedupe([n('1', 'new_lead', lead: 'L'), n('2', 'new_lead', lead: 'L'), n('3', 'new_lead', lead: 'M')]);
      expect(list.map((x) => x.id), ['1', '3']);
    });
    test('reads the branch name from data', () => expect(n('1', 'x').branchName, 'North'));
  });

  group('server requests', () {
    final repo = NotificationRepository();
    test('inbox: only my own, newest first, within the range', () async {
      rows = [row('1', 'new_lead')];
      final list = await repo.inbox(me, days: 7);
      expect(list.single.id, '1');
      final q = sent.single.url.queryParametersAll;
      expect(q['recipient_user_id'], ['eq.me']);
      expect(q['order']!.single, startsWith('created_at.desc'));
      expect(q['created_at']!.single, startsWith('gte.'));
      expect(q['limit'], ['300']);
    });
    test('unread count: my own unread only', () async {
      expect(await repo.unreadCount(me), 4);
      final q = sent.single.url.queryParametersAll;
      expect(q['recipient_user_id'], ['eq.me']);
      expect(q['opened_at'], ['is.null']);
    });
    test('open uses the same server function as the web', () async {
      await repo.markOpened('abc');
      expect(sent.single.url.path, endsWith('/rpc/mark_notification_opened'));
      expect(jsonDecode(sent.single.body), {'_log_id': 'abc'});
    });
    test('mark all read touches only my own unread rows', () async {
      await repo.markAllRead(me, ['a', 'b']);
      final r = sent.single;
      expect(r.method, 'PATCH');
      expect(r.url.queryParametersAll['recipient_user_id'], ['eq.me']);
      expect(r.url.queryParametersAll['opened_at'], ['is.null']);
      expect(r.url.queryParametersAll['id'], ['in.("a","b")']);
      expect((jsonDecode(r.body) as Map).keys, ['opened_at']);
      sent.clear();
      await repo.markAllRead(me, []);
      expect(sent, isEmpty);
    });
  });

  group('inbox', () {
    test('open marks read once; mark all read', () async {
      final repo = FakeRepo([n('1', 'new_lead', lead: 'L'), n('2', 'missed_x'), n('3', 'followup_due', read: true)]);
      final c = NotificationsCubit(repo, me);
      await c.load();
      expect(c.state.unreadIds, ['1', '2']);
      await c.open(c.state.all.first);
      await c.open(c.state.all.first);
      expect(repo.opened, ['1']);
      expect(await c.markAllRead(), isNull);
      expect(repo.allRead, ['2']);
      expect(c.state.unreadIds, isEmpty);
    });
    test('a failed "mark all" keeps them unread and says why', () async {
      failWrites = true;
      final c = NotificationsCubit(FakeRepo([n('1', 'new_lead')]), me);
      await c.load();
      expect(await c.markAllRead(), contains('Could not save'));
      expect(c.state.unreadIds, ['1']);
    });
    test('group filter and counts', () async {
      final c = NotificationsCubit(FakeRepo([n('1', 'new_lead'), n('2', 'missed_x'), n('3', 'missed_y')]), me);
      await c.load();
      c.setGroup(NotificationGroup.missed);
      expect(c.state.shown.map((x) => x.id), ['2', '3']);
      expect(c.state.countOf(null), 3);
      expect(c.state.countOf(NotificationGroup.newLead), 1);
    });
    test('the bell never shows a failed count as 0', () async {
      var fail = false;
      final u = UnreadCubit(() async => fail ? throw Exception('x') : 5, every: const Duration(hours: 1));
      await u.refresh();
      expect(u.state, 5);
      fail = true;
      await u.refresh();
      expect(u.state, isNull);
      await u.close();
    });
  });

  Widget wrap(Widget child, {double scale = 1, bool light = false}) => MaterialApp(
        theme: light ? AppTheme.light() : AppTheme.dark(),
        builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
        home: child,
      );

  testWidgets('the bell shows the unread number', (t) async {
    final u = UnreadCubit(() async => 3, every: const Duration(hours: 1));
    await t.pumpWidget(wrap(BlocProvider.value(value: u, child: const Scaffold(body: NotificationBell(user: me)))));
    expect(find.text('3'), findsNothing);
    await u.refresh();
    await t.pump();
    expect(find.text('3'), findsOneWidget);
    expect(find.byTooltip('Notifications, 3 unread'), findsOneWidget);
    await u.close();
  });

  for (final w in [280.0, 412.0, 900.0]) {
    for (final sc in [1.0, 2.0]) {
      for (final light in [false, true]) {
        testWidgets('inbox fits ${w}x$sc ${light ? 'light' : 'dark'}', (t) async {
          t.view.physicalSize = Size(w, 900);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          final repo = FakeRepo([
            n('1', 'new_lead', lead: 'L', title: 'New lead from a very long campaign name with many words in it'),
            n('2', 'missed_sla', read: true),
            n('3', 'branch_head_absent'),
            n('4', 'owner_summary'),
          ]);
          final c = NotificationsCubit(repo, me);
          await c.load();
          await t.pumpWidget(wrap(BlocProvider.value(value: c, child: const NotificationsView(user: me)), scale: sc, light: light));
          await t.pump();
          expect(t.takeException(), isNull);
          expect(find.byType(NotificationTile), findsWidgets);
          await c.close();
        });
      }
    }
  }

  testWidgets('empty and failed states', (t) async {
    final c = NotificationsCubit(FakeRepo([]), me);
    await c.load();
    await t.pumpWidget(wrap(BlocProvider.value(value: c, child: const NotificationsView(user: me))));
    expect(find.text('No notifications in the last 7 days.'), findsOneWidget);
    c.emit(c.state.copy(items: const Failed('Could not reach the server.')));
    await t.pump();
    expect(find.text('Retry'), findsOneWidget);
    await c.close();
  });
}
