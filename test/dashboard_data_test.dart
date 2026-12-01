import 'dart:async';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/theme/app_theme.dart';
import 'package:auto_lead_pro/features/dashboard/dashboard_cubit.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/models/dashboard.dart';
import 'package:auto_lead_pro/repositories/dashboard_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AppUser u(AppRole r) => AppUser(id: 'me', email: '', name: 'A', roles: [RoleRow(r, 'c', 'b')], bdmClientIds: const ['x', 'y']);

class FakeRepo extends DashboardRepository {
  int countCalls = 0, slowCalls = 0;
  bool failCounts = false, failBoard = false;
  Map<String?, Completer<DashboardCounts>> gates = {};
  @override
  Future<DashboardCounts> counts(DashboardScope s) async {
    countCalls++;
    final g = gates[s.branchIds?.first];
    if (g != null) return g.future;
    if (failCounts) throw const AppException('slow');
    return const DashboardCounts(total: 1);
  }
  @override
  Future<TeamPerformance?> team(DashboardScope s) async => null;
  @override
  Future<String> clientTitle(String clientId) async => 'Sample';
  @override
  Future<List<BranchInfo>> branches(DashboardScope s) async { slowCalls++; return const [BranchInfo('b', 'B', '', 'active', null)]; }
  @override
  Future<DashboardPeople> people(DashboardScope s, List<BranchInfo> b) async => const DashboardPeople({}, []);
  @override
  Future<Enquiries> enquiries(DashboardScope s) async => const Enquiries(1, 2);
  @override
  Future<RevenueAnalytics> revenue(DashboardScope s, List<BranchInfo> b) async => const RevenueAnalytics([], [], []);
  @override
  Future<TeamBoard> scoreboard(DashboardScope s) async { if (failBoard) throw const AppException('denied'); return TeamBoard(const []); }
}

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
}

void main() {
  test('numbers may arrive as text or be missing', () {
    final c = DashboardCounts.fromJson({'total': '200', 'closed': 25, 'delayed_followup': '3', 'missed_followup': 4, 'revenue_mtd': '0'});
    expect(c.conversion, 13);
    expect(c.overdue, 7);
    expect(c.hot, 0);
    expect(const DashboardCounts().conversion, 0);
  });

  test('scope per role', () {
    expect(DashboardRepository.scopeFor(u(AppRole.manager), null), const DashboardScope(clientIds: ['c'], branchIds: ['b']));
    expect(DashboardRepository.scopeFor(u(AppRole.viewer), null).branchIds, ['b']);
    expect(DashboardRepository.scopeFor(u(AppRole.owner), null).branchIds, isNull);
    expect(DashboardRepository.scopeFor(u(AppRole.owner), 'z').branchIds, ['z']);
    expect(DashboardRepository.scopeFor(u(AppRole.bdm), null).clientIds, ['x', 'y']);
    expect(DashboardRepository.scopeFor(u(AppRole.superAdmin), null).clientIds, isNull);
  });

  test('analytics fills quiet days', () {
    final r = RevenueAnalytics.fromJson({'daily': [{'d': '2026-12-01', 'closed': 2}], 'branches': [{'branch_id': 'b', 'total': 4, 'booking': 1, 'closed': 1, 'conv': null}]}, {'b': 'North'});
    final f = r.filled(DateTime.utc(2026, 12, 1));
    expect(f.length, 30);
    expect(f.last.closed, 2);
    expect(f.first.day, '2026-11-02');
    expect(r.branches.single.name, 'North');
    expect(r.sales, 2);
  });

  test('team lists follow the web rules', () {
    final now = DateTime.utc(2026, 12, 1, 12);
    final b = TeamBoard([
      StaffScore(name: 'Low', score: 40, picked: 2, calls: 0, lastActivity: now.subtract(const Duration(hours: 5))),
      StaffScore(name: 'High', score: 90, picked: 1, calls: 3, done: 2, completionPct: 100, lastActivity: now),
      const StaffScore(name: 'Stale', score: 70, calls: 1, stale: 2),
    ]);
    expect(b.best!.name, 'High');
    expect(b.attention.map((x) => x.name), ['Low', 'Stale']);
    expect(b.stale.single.name, 'Stale');
    expect(b.quality.single.name, 'High');
    expect(b.inactive(now).single.$1.name, 'Low');
  });

  test('performers ranked by closed, then total', () {
    final t = Performer.rank(const [Performer('a', '', 1, 9), Performer('b', '', 2, 1), Performer('c', '', 1, 10)]);
    expect(t.map((p) => p.name), ['b', 'c', 'a']);
  });

  for (final (name, c) in [('dark', AppColors.dark), ('light', AppColors.light)]) {
    test('$name text is readable', () {
      for (final bg in [c.page, c.card]) {
        for (final t in [c.text, c.muted, c.goldText, c.successText, c.warningText, c.dangerText]) {
          expect(contrast(t, bg), greaterThanOrEqualTo(4.5), reason: '$t on $bg');
        }
      }
      expect(contrast(AppColors.onGold, c.gold), greaterThanOrEqualTo(4.5));
    });
  }

  testWidgets('one failing section leaves the others', (t) async {
    final r = FakeRepo()..failBoard = true;
    final c = DashboardCubit(r, u(AppRole.owner), (_) async => 3);
    await c.refresh();
    expect(c.state.board.error, 'denied');
    expect(c.state.counts.data!.total, 1);
    expect(c.state.stale.data, 3);
    expect(c.state.title, 'Sample');
    expect(c.state.refreshing, isFalse);
    await c.close();
  });

  testWidgets('a failed refresh keeps old numbers', (t) async {
    final r = FakeRepo();
    final c = DashboardCubit(r, u(AppRole.owner), (_) async => 0);
    await c.refresh();
    r.failCounts = true;
    await c.refresh();
    expect(c.state.counts.data!.total, 1);
    expect(c.state.counts.error, 'slow');
    await c.close();
  });

  testWidgets('a late reply for the old branch is ignored', (t) async {
    final r = FakeRepo();
    final slow = Completer<DashboardCounts>();
    r.gates['one'] = slow;
    final c = DashboardCubit(r, u(AppRole.owner), (_) async => 0);
    final first = c.selectBranch('one');
    await c.selectBranch('two');
    expect(c.state.counts.data!.total, 1);
    slow.complete(const DashboardCounts(total: 99));
    await first;
    expect(c.state.counts.data!.total, 1);
    expect(c.state.branchId, 'two');
    await c.close();
  });

  testWidgets('changing branch clears the numbers', (t) async {
    final r = FakeRepo();
    final c = DashboardCubit(r, u(AppRole.owner), (_) async => 0);
    await c.refresh();
    r.gates['one'] = Completer();
    unawaited(c.selectBranch('one'));
    expect(c.state.counts.waiting, isTrue);
    await c.close();
  });

  testWidgets('polls only key numbers, and stops after 3 failures', (t) async {
    final r = FakeRepo();
    final c = DashboardCubit(r, u(AppRole.owner), (_) async => 0);
    await c.refresh();
    c.setActive(true);
    await t.pump(const Duration(seconds: 61));
    expect((r.countCalls, r.slowCalls), (2, 1));
    r.failCounts = true;
    for (var i = 0; i < 8; i++) { await t.pump(const Duration(seconds: 60)); }
    expect(r.countCalls, 5);
    await c.close();
  });
}
