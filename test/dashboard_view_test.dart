import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/features/dashboard/dashboard_cubit.dart';
import 'package:auto_lead_pro/features/dashboard/dashboard_page.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/dashboard.dart';
import 'package:auto_lead_pro/repositories/lead_metrics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

AppUser user(AppRole r) => AppUser(id: 'me', email: '', name: 'Sample Person', roles: [RoleRow(r, 'c', null)]);

const long = 'A very long branch name that keeps going and going';
final full = DashboardState(
  title: 'Sample Motors With A Long Name · Demo Brand',
  counts: const Part(loaded: true, data: DashboardCounts(total: 1234567, today: 99999, hot: 88888, hotPending: 77777, uncontacted: 66666, booking: 55555, closed: 123456, delayed: 4444, missed: 3333, pipeline: 222222, closedMtd: 11111, revenueMtd: 98765432)),
  team: const Part(loaded: true, data: TeamPerformance(78, 'Needs Attention', 82, 14, 91, 12345)),
  stale: const Part(loaded: true, data: 12345),
  branches: const Part(loaded: true, data: [BranchInfo('1', long, 'Long City Name', 'active', 'Manager With Long Name'), BranchInfo('2', 'B', '', 'archived', null), BranchInfo('3', 'C', '', 'active', null)]),
  people: const Part(loaded: true, data: DashboardPeople({'1': BranchStats(total: 99999, hot: 8888, pending: 777, uncontacted: 66666, closed: 5555, staff: 44)}, [Performer('Person With A Very Long Name Indeed', long, 12345, 1)])),
  enquiries: const Part(loaded: true, data: Enquiries(123, 456)),
  revenue: const Part(loaded: true, data: RevenueAnalytics([DayCount('2026-12-01', 4)], [PerfRow(long, 99999, 8888, 7777, 12.5)], [PerfRow('Facebook Lead Ads Campaign', 99999, null, 7777, 9)])),
  board: Part(loaded: true, data: TeamBoard(const [StaffScore(name: 'Person With A Very Long Name Indeed', branch: long, band: 'Average', picked: 999, calls: 888, done: 77, missed: 66, bookings: 55, closures: 44, stale: 33, score: 100, completionPct: 54)])),
);

Future<List<(String, String)>> show(WidgetTester t, DashboardState s, {double width = 412, double scale = 1, bool dark = true, AppRole role = AppRole.owner}) async {
  final opened = <(String, String)>[];
  t.view.physicalSize = Size(width, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: Builder(
      builder: (c) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: DashboardView(
          user: user(role), state: s, onRefresh: () async {}, onBranch: (id) => opened.add(('branch', '$id')),
          onOpenSettings: () => opened.add(('settings', '')), onAddLead: () => opened.add(('add', '')),
          onOpenList: (m, title) => opened.add((m, title)),
        ),
      ),
    ),
  ));
  await t.pump();
  return opened;
}

void main() {
  final states = {
    'full': full,
    'loading': const DashboardState(),
    'zero': DashboardState(
        counts: const Part(loaded: true, data: DashboardCounts()), team: const Part(loaded: true), stale: const Part(loaded: true, data: 0),
        branches: const Part(loaded: true, data: []), people: const Part(loaded: true, data: DashboardPeople({}, [])),
        enquiries: const Part(loaded: true, data: Enquiries(0, 0)), revenue: const Part(loaded: true, data: RevenueAnalytics([], [], [])),
        board: Part(loaded: true, data: TeamBoard(const []))),
    'error': const DashboardState(
        counts: Part(error: 'The server is taking too long. Check your network and tap Retry.'), team: Part(error: 'x'), stale: Part(error: 'x'),
        branches: Part(error: 'x'), people: Part(error: 'x'), enquiries: Part(error: 'x'), revenue: Part(error: 'x'),
        board: Part(error: "You don't have permission for this action.")),
  };
  for (final e in states.entries) {
    for (final w in [280.0, 320.0, 360.0, 412.0, 600.0, 840.0, 1280.0]) {
      for (final sc in [1.0, 1.4, 2.0]) {
        for (final dark in [true, false]) {
          testWidgets('${e.key} fits $w x$sc ${dark ? 'dark' : 'light'}', (t) async {
            await show(t, e.value, width: w, scale: sc, dark: dark);
            expect(t.takeException(), isNull);
          });
        }
      }
    }
  }

  testWidgets('every tile opens its own list', (t) async {
    final opened = await show(t, full, width: 412);
    for (final l in ['Revenue MTD', 'Sale closed MTD', 'Bookings', 'New today', 'Active pipeline', 'Not contacted']) {
      final f = find.text(l.toUpperCase());
      await t.ensureVisible(f.first);
      await t.pump();
      await t.tap(f.first, warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 300));
    }
    for (final l in ['HOT ACTION REQUIRED', 'OVERDUE FOLLOW-UPS', 'Stale picks (over 30 min)']) {
      await t.ensureVisible(find.text(l).first);
      await t.pump();
      await t.tap(find.text(l).first, warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 300));
    }
    expect(opened.map((o) => o.$1), ['sales_month', 'sales_month', 'bookings', 'new_today', 'open', 'uncontacted', 'hot', 'overdue', 'stale_picks'],
        reason: 'the Hot card shows every open hot lead, so it opens that list');
  });

  test('every metric a tile opens is known', () async {
    final c = SupabaseClient('https://x.supabase.co', 'k');
    for (final m in ['sales_month', 'bookings', 'new_today', 'open', 'uncontacted', 'hot', 'hot_pending', 'overdue', 'stale_picks']) {
      LeadMetrics.apply(c.from('leads').select('id'), m, user(AppRole.owner), DateTime.now(), branchId: 'b');
    }
    await c.dispose();
  });

  testWidgets('tapping info explains instead of opening a list', (t) async {
    final opened = await show(t, full);
    await t.ensureVisible(find.byIcon(Icons.info_outline).first);
    await t.pump();
    await t.tap(find.byIcon(Icons.info_outline).first);
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('successful sale'), findsOneWidget);
    expect(opened, isEmpty);
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets('unknown is a dash, never 0', (t) async {
    await show(t, states['error']!);
    expect(find.text('0'), findsNothing);
    expect(find.text('0%'), findsNothing);
    expect(find.textContaining('too long'), findsOneWidget);
  });

  testWidgets('viewer cannot add leads', (t) async {
    await show(t, full, role: AppRole.viewer);
    expect(find.text('Add lead'), findsNothing);
  });

  testWidgets('branch picker', (t) async {
    final opened = await show(t, full);
    await t.tap(find.text('All Branches'));
    await t.pumpAndSettle();
    await t.tap(find.text('B').last);
    await t.pumpAndSettle();
    expect(opened.single, ('branch', '2'));
  });

  testWidgets('tiles are announced with their value', (t) async {
    final h = t.ensureSemantics();
    await show(t, full);
    expect(find.bySemanticsLabel('New today: 99,999'), findsOneWidget);
    h.dispose();
  });
}
