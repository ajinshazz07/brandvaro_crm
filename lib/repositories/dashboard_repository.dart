import '../core/api.dart';
import '../models/app_user.dart';
import '../models/dashboard.dart';

/// Read-only. Uses the web dashboard's own database functions, so both apps
/// show the same numbers.
class DashboardRepository {
  static DashboardScope scopeFor(AppUser me, String? branchId) => DashboardScope(
        clientIds: me.scopeClientIds,
        // Telecallers and HTCs use the workboard, not this page.
        branchIds: branchId != null ? [branchId] : me.scopeBranchIds,
      );

  Future<List<Map<String, dynamic>>> _rows(String fn, Map<String, dynamic> params) async {
    final res = await api(() async => await db.rpc(fn, params: params));
    return [for (final r in (res is List ? res : [if (res != null) res])) Map<String, dynamic>.from(r as Map)];
  }

  Future<DashboardCounts> counts(DashboardScope s) async {
    final rows = await _rows('lead_aggregate_counts', {...s.params, 'p_from': null, 'p_to': null});
    if (rows.isEmpty) throw const AppException('The numbers are not available right now.');
    return DashboardCounts.fromJson(rows.first);
  }

  Future<TeamPerformance?> team(DashboardScope s) async {
    final rows = await _rows('dashboard_team_performance', s.params);
    return rows.isEmpty ? null : TeamPerformance.fromJson(rows.first);
  }

  /// Dealerships this person may choose between.
  Future<List<(String, String)>> clients(AppUser me) async {
    final allowed = me.withScope(null, null).scopeClientIds;
    var q = db.from('clients').select('id, name');
    if (allowed != null) q = q.inFilter('id', allowed);
    final rows = await api(() => q.order('name').limit(500));
    return [for (final r in rows) (r['id'] as String, (r['name'] as String?) ?? 'Dealership')];
  }

  Future<String> clientTitle(String clientId) async {
    final c = await api(() => db.from('clients').select('name, brand').eq('id', clientId).maybeSingle());
    if (c == null) return '';
    final brand = (c['brand'] as String?) ?? '';
    return [c['name'] as String, if (brand.isNotEmpty) brand].join(' · ');
  }

  Future<List<BranchInfo>> branches(DashboardScope s) async {
    var q = db.from('branches').select('id, name, city, status, manager_name');
    if (s.clientIds != null) q = q.inFilter('client_id', s.clientIds!);
    if (s.branchIds != null) q = q.inFilter('id', s.branchIds!);
    final rows = await api(() => q.order('name'));
    return [for (final r in rows) BranchInfo.fromJson(r)];
  }

  Future<DashboardPeople> people(DashboardScope s, List<BranchInfo> branches) async {
    final perBranch = await _rows('lead_per_branch_counts', s.params);
    final perStaff = await _rows('lead_per_staff_counts', s.params);
    var rq = db.from('user_roles').select('user_id, branch_id');
    if (s.clientIds != null) rq = rq.inFilter('client_id', s.clientIds!);
    final roles = await api(() => rq);
    final ids = {for (final r in roles) r['user_id'] as String}.toList();
    final profiles = ids.isEmpty
        ? <Map<String, dynamic>>[]
        : await api(() => db.from('profiles').select('id, name').inFilter('id', ids));

    int n(dynamic v) => v is num ? v.toInt() : int.tryParse('${v ?? ''}') ?? 0;
    final staffAt = <String, Set<String>>{};
    final branchOf = <String, String>{};
    for (final r in roles) {
      final b = r['branch_id'] as String?;
      if (b == null) continue;
      (staffAt[b] ??= {}).add(r['user_id'] as String);
      branchOf.putIfAbsent(r['user_id'] as String, () => b);
    }
    final stats = {for (final r in perBranch) r['branch_id']: r};
    final byStaff = {for (final r in perStaff) r['assigned_to']: r};
    final names = {for (final b in branches) b.id: b.name};
    return DashboardPeople(
      {
        for (final b in branches)
          b.id: BranchStats(
            total: n(stats[b.id]?['total']), hot: n(stats[b.id]?['hot']), pending: n(stats[b.id]?['pending']),
            uncontacted: n(stats[b.id]?['uncontacted']), closed: n(stats[b.id]?['closed']), staff: staffAt[b.id]?.length ?? 0,
          ),
      },
      Performer.rank([
        for (final p in profiles)
          if (s.branchIds == null || s.branchIds!.contains(branchOf[p['id']]))
            Performer((p['name'] as String?) ?? 'Staff', names[branchOf[p['id']]] ?? 'All branches',
                n(byStaff[p['id']]?['closed']), n(byStaff[p['id']]?['total'])),
      ]),
    );
  }

  /// From the latest 200 of each, as on the web.
  Future<Enquiries> enquiries(DashboardScope s) async {
    Future<int> open(String table, String doneColumn) async {
      var q = db.from(table).select(doneColumn);
      if (s.clientIds != null) q = q.inFilter('client_id', s.clientIds!);
      if (s.branchIds != null) q = q.inFilter('branch_id', s.branchIds!);
      final rows = await api(() => q.order('at', ascending: false).limit(200));
      return rows.where((r) => r[doneColumn] != true).length;
    }

    return Enquiries(await open('calls', 'answered'), await open('whatsapp_enquiries', 'replied'));
  }

  Future<RevenueAnalytics> revenue(DashboardScope s, List<BranchInfo> branches) async {
    final res = await api(() async => await db.rpc('dashboard_revenue_analytics', params: {...s.params, 'p_days': 30}));
    return RevenueAnalytics.fromJson(
        res is Map ? Map<String, dynamic>.from(res) : const {}, {for (final b in branches) b.id: b.name});
  }

  Future<TeamBoard> scoreboard(DashboardScope s) async {
    final rows = await _rows('team_performance_scoreboard', {...s.params, 'p_date': null});
    return TeamBoard(rows.map(StaffScore.fromJson));
  }
}
