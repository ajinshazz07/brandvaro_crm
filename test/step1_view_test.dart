import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/features/leads/filter_sheet.dart';
import 'package:auto_lead_pro/features/leads/lead_list_page.dart';
import 'package:auto_lead_pro/features/work_queue/work_queue_cubit.dart';
import 'package:auto_lead_pro/features/work_queue/work_queue_page.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:auto_lead_pro/models/lead_filter.dart';
import 'package:auto_lead_pro/models/work_queue.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:auto_lead_pro/repositories/lead_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

Lead lead(String name, {bool phone = true}) => Lead.fromJson({
      'id': name, 'client_id': 'c', 'branch_id': 'b', 'branch_name': 'A very long branch name that goes on', 'name': name, 'phone': '123',
      'phone_visible': phone, 'status': 'Test Drive Scheduled', 'temperature': 'Hot', 'model': 'A long model name', 'assignee_name': 'Person With A Long Name',
      'created_at': '2026-11-01T00:00:00Z',
    });
const yes = LeadPermissions(work: true, pick: false, assign: false, route: false, reopen: false);
const no = LeadPermissions(work: false, pick: false, assign: false, route: false, reopen: false);
final old = DateTime.now().subtract(const Duration(days: 1));
WorkItem task(String n, {LeadPermissions can = yes}) => WorkItem(lead(n), can, FollowUpTask('t$n', n, old, 'manual'), old, 'Follow-up overdue');

class Repo extends LeadRepository {
  Repo() : super(AuthRepository());
  final filters = <LeadFilter>[];
  bool staffFails = false;
  @override
  Future<List<Lead>> list(String metric, {String? branchId, String? search, LeadFilter? filter, int offset = 0, int limit = 30}) async {
    filters.add(filter!);
    return filter.isEmpty ? [lead('One')] : [];
  }
  @override
  Future<List<NamedItem>> staffOptions() async => staffFails ? throw const AppException('no staff') : const [NamedItem('s', 'Sam')];
}

void size(WidgetTester t, double w, [double h = 800]) {
  t.view.physicalSize = Size(w, h);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Widget app(Widget home, {double scale = 1, bool dark = true}) => MaterialApp(
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: home,
    );

Widget view(WorkQueueState s, List<String> log) => WorkQueueView(
      state: s, onReload: () async => log.add('reload'), onOpen: (l) => log.add('open ${l.id}'), onCall: (l) => log.add('call ${l.id}'),
      onComplete: (l) => log.add('complete ${l.id}'), onReschedule: (l) => log.add('reschedule ${l.id}'));

void main() {
  final states = {
    'full': WorkQueueState(data: WorkQueue([task('Customer With A Very Long Name Indeed')], [task('B'), WorkItem(lead('C'), yes, null, old, 'Not contacted in time')], capped: true), error: 'x'),
    'empty': const WorkQueueState(data: WorkQueue([], [])),
    'error': const WorkQueueState(error: 'The server is taking too long. Check your network and tap Retry.'),
    'loading': const WorkQueueState(loading: true),
  };
  for (final w in [280.0, 360.0, 412.0, 840.0]) {
    for (final sc in [1.0, 1.4, 2.0]) {
      for (final dark in [true, false]) {
        for (final e in states.entries) {
          testWidgets('queue ${e.key} fits $w x$sc $dark', (t) async {
            size(t, w);
            await t.pumpWidget(app(view(e.value, []), scale: sc, dark: dark));
            await t.pump();
            expect(t.takeException(), isNull);
          });
        }
        testWidgets('filter fits $w x$sc $dark', (t) async {
          size(t, w, 700);
          await t.pumpWidget(app(Scaffold(body: FilterSheet(initial: LeadFilter(statuses: {'Hot'}, from: DateTime(2026, 1, 1), to: DateTime(2026, 1, 9)), loadStaff: () async => const [NamedItem('s', 'Sam')])), scale: sc, dark: dark));
          await t.pump();
          await t.drag(find.byType(ListView), const Offset(0, -3000));
          await t.pump();
          expect(t.takeException(), isNull);
        });
        testWidgets('list with filters fits $w x$sc $dark', (t) async {
          size(t, w);
          await t.pumpWidget(RepositoryProvider<LeadRepository>.value(
              value: Repo(), child: app(const LeadListPage(metric: 'open', title: 'Leads', user: AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(AppRole.owner, 'c', null)])), scale: sc, dark: dark)));
          await t.pump();
          expect(t.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('buttons act on their own lead', (t) async {
    size(t, 412, 1200);
    final log = <String>[];
    await t.pumpWidget(app(view(WorkQueueState(data: WorkQueue([task('A')], const [])), log)));
    for (final b in ['Call', 'Reschedule', 'Complete']) { await t.tap(find.text(b)); }
    await t.tap(find.text('A'));
    expect(log, ['call A', 'reschedule A', 'complete A', 'open A']);
  });

  testWidgets('an uncontacted lead cannot be rescheduled away', (t) async {
    await t.pumpWidget(app(view(WorkQueueState(data: WorkQueue([WorkItem(lead('A'), yes, null, old, '')], const [])), [])));
    expect(find.text('Reschedule'), findsNothing);
    expect(find.text('Call'), findsOneWidget);
  });

  testWidgets('read-only users only open', (t) async {
    await t.pumpWidget(app(view(WorkQueueState(data: WorkQueue([task('A', can: no)], const [])), [])));
    for (final b in ['Call', 'Reschedule', 'Complete']) { expect(find.text(b), findsNothing); }
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('counts are shown, + when more exist, none while unknown', (t) async {
    await t.pumpWidget(app(view(states['full']!, [])));
    expect(find.text('Today (1+)'), findsOneWidget);
    expect(find.text('Missed (2+)'), findsOneWidget);
    expect(find.textContaining('earlier list'), findsOneWidget);
    await t.pumpWidget(app(view(states['error']!, [])));
    expect(find.text('Today'), findsOneWidget);
    expect(find.textContaining('(0)'), findsNothing);
  });

  testWidgets('a failed refresh keeps the queue', (t) async {
    var fail = false;
    final c = WorkQueueCubit(() async => fail ? throw const AppException('down') : const WorkQueue([], []));
    await c.load();
    fail = true;
    await c.load();
    expect(c.state.data, isNotNull);
    expect(c.state.error, 'down');
    await c.close();
  });

  testWidgets('choose, see, and remove a filter', (t) async {
    size(t, 412, 900);
    final r = Repo();
    await t.pumpWidget(RepositoryProvider<LeadRepository>.value(
        value: r, child: app(const LeadListPage(metric: 'open', title: 'Leads', user: AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(AppRole.owner, 'c', null)])))));
    await t.pumpAndSettle();
    expect(find.text('One'), findsOneWidget);
    await t.tap(find.byTooltip('Filter'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilterChip, 'Hot'));
    await t.tap(find.text('Show leads'));
    await t.pumpAndSettle();
    expect(r.filters.last.statuses, {'Hot'});
    expect(find.text('No leads match these filters.'), findsOneWidget);
    await t.tap(find.byTooltip('Remove Hot'));
    await t.pumpAndSettle();
    expect(r.filters.last.isEmpty, isTrue);
    expect(find.text('One'), findsOneWidget);
  });

  testWidgets('closing the sheet changes nothing', (t) async {
    size(t, 412, 900);
    final r = Repo();
    await t.pumpWidget(RepositoryProvider<LeadRepository>.value(
        value: r, child: app(const LeadListPage(metric: 'open', title: 'Leads', user: AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(AppRole.telecaller, 'c', 'b')])))));
    await t.pumpAndSettle();
    final n = r.filters.length;
    await t.tap(find.byTooltip('Filter'));
    await t.pumpAndSettle();
    expect(find.text('Staff'), findsNothing); // field staff
    await t.tapAt(const Offset(200, 10));
    await t.pumpAndSettle();
    expect(r.filters.length, n);
  });
}
