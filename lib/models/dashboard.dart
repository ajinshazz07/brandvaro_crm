int _int(dynamic v) => v is num ? v.toInt() : (num.tryParse('${v ?? ''}')?.toInt() ?? 0);
double? _dbl(dynamic v) => v is num ? v.toDouble() : num.tryParse('${v ?? ''}')?.toDouble();

/// What the numbers are limited to. Equal scopes compare equal.
class DashboardScope {
  final List<String>? clientIds;
  final List<String>? branchIds;
  const DashboardScope({this.clientIds, this.branchIds});

  Map<String, dynamic> get params => {'p_client_ids': clientIds, 'p_branch_ids': branchIds};

  @override
  bool operator ==(Object other) =>
      other is DashboardScope &&
      clientIds?.join(',') == other.clientIds?.join(',') &&
      branchIds?.join(',') == other.branchIds?.join(',');
  @override
  int get hashCode => Object.hash(clientIds?.join(','), branchIds?.join(','));
}

class DashboardCounts {
  final int total, today, hot, hotPending, uncontacted, booking, closed, delayed, missed, pipeline, closedMtd;
  final double revenueMtd;

  const DashboardCounts({
    this.total = 0, this.today = 0, this.hot = 0, this.hotPending = 0, this.uncontacted = 0, this.booking = 0,
    this.closed = 0, this.delayed = 0, this.missed = 0, this.pipeline = 0, this.closedMtd = 0, this.revenueMtd = 0,
  });

  factory DashboardCounts.fromJson(Map<String, dynamic> j) => DashboardCounts(
        total: _int(j['total']), today: _int(j['today_leads']), hot: _int(j['hot']), hotPending: _int(j['hot_pending']),
        uncontacted: _int(j['uncontacted']), booking: _int(j['booking']), closed: _int(j['closed']),
        delayed: _int(j['delayed_followup']), missed: _int(j['missed_followup']), pipeline: _int(j['pipeline_active']),
        closedMtd: _int(j['closed_mtd']), revenueMtd: _dbl(j['revenue_mtd']) ?? 0,
      );

  int get overdue => delayed + missed;
  int get conversion => total == 0 ? 0 : (closed / total * 100).round();
}

class TeamPerformance {
  final int score, stalePicks;
  final String band;
  final double followupPct, coveragePct;
  final double? medianMins;
  const TeamPerformance(this.score, this.band, this.followupPct, this.medianMins, this.coveragePct, this.stalePicks);

  factory TeamPerformance.fromJson(Map<String, dynamic> j) => TeamPerformance(
        _int(j['score']), (j['band'] as String?) ?? '', _dbl(j['followup_completion_pct']) ?? 0,
        _dbl(j['median_response_mins']), _dbl(j['coverage_pct']) ?? 0, _int(j['stale_picks']),
      );
}

class BranchInfo {
  final String id, name, city, status;
  final String? managerName;
  const BranchInfo(this.id, this.name, this.city, this.status, this.managerName);

  factory BranchInfo.fromJson(Map<String, dynamic> j) => BranchInfo(j['id'] as String, (j['name'] as String?) ?? '',
      (j['city'] as String?) ?? '', (j['status'] as String?) ?? '', j['manager_name'] as String?);
}

class BranchStats {
  final int total, hot, pending, uncontacted, closed, staff;
  const BranchStats({this.total = 0, this.hot = 0, this.pending = 0, this.uncontacted = 0, this.closed = 0, this.staff = 0});
}

class Performer {
  final String name, branch;
  final int closed, total;
  const Performer(this.name, this.branch, this.closed, this.total);

  static List<Performer> rank(Iterable<Performer> all) => ([...all]
        ..sort((a, b) => b.closed != a.closed ? b.closed - a.closed : b.total - a.total))
      .take(6)
      .toList();
}

class DashboardPeople {
  final Map<String, BranchStats> branches;
  final List<Performer> top;
  const DashboardPeople(this.branches, this.top);
}

class Enquiries {
  final int missedCalls, unrepliedWhatsApp;
  const Enquiries(this.missedCalls, this.unrepliedWhatsApp);
}

class DayCount {
  final String day;
  final int closed;
  const DayCount(this.day, this.closed);
}

class PerfRow {
  final String name;
  final int total, closed;
  final int? booking;
  final double conv;
  const PerfRow(this.name, this.total, this.booking, this.closed, this.conv);
}

class RevenueAnalytics {
  final List<DayCount> daily;
  final List<PerfRow> branches, sources;
  const RevenueAnalytics(this.daily, this.branches, this.sources);

  int get sales => daily.fold(0, (a, d) => a + d.closed);

  factory RevenueAnalytics.fromJson(Map<String, dynamic> j, Map<String, String> branchNames) {
    List<Map<String, dynamic>> rows(String k) => [for (final r in (j[k] as List? ?? [])) Map<String, dynamic>.from(r as Map)];
    return RevenueAnalytics(
      [for (final r in rows('daily')) DayCount('${r['d']}', _int(r['closed']))],
      [
        for (final r in rows('branches').take(8))
          PerfRow(branchNames[r['branch_id']] ?? 'Other branch', _int(r['total']), _int(r['booking']), _int(r['closed']), _dbl(r['conv']) ?? 0),
      ],
      [for (final r in rows('sources')) PerfRow('${r['source']}', _int(r['total']), null, _int(r['closed']), _dbl(r['conv']) ?? 0)],
    );
  }

  /// Every day of the window, with quiet days as 0 (the server sends only days with sales).
  List<DayCount> filled(DateTime todayIst, {int days = 30}) {
    final byDay = {for (final d in daily) d.day: d.closed};
    return [
      for (var i = days - 1; i >= 0; i--)
        () {
          final d = DateTime.utc(todayIst.year, todayIst.month, todayIst.day - i).toIso8601String().substring(0, 10);
          return DayCount(d, byDay[d] ?? 0);
        }(),
    ];
  }
}

class StaffScore {
  final String name, branch, band;
  final int picked, calls, done, missed, bookings, closures, stale, score;
  final double completionPct;
  final DateTime? lastActivity;

  const StaffScore({
    required this.name, this.branch = '', this.band = '', this.picked = 0, this.calls = 0, this.done = 0, this.missed = 0,
    this.bookings = 0, this.closures = 0, this.stale = 0, this.score = 0, this.completionPct = 0, this.lastActivity,
  });

  factory StaffScore.fromJson(Map<String, dynamic> j) => StaffScore(
        name: (j['staff_name'] as String?) ?? 'Staff', branch: (j['branch_name'] as String?) ?? '', band: (j['band'] as String?) ?? '',
        picked: _int(j['leads_picked']), calls: _int(j['calls_today']), done: _int(j['followups_completed']),
        missed: _int(j['followups_missed']), bookings: _int(j['bookings_mtd']), closures: _int(j['closures_mtd']),
        stale: _int(j['stale_picks']), score: _int(j['score']), completionPct: _dbl(j['completion_pct']) ?? 0,
        lastActivity: DateTime.tryParse('${j['last_activity_at'] ?? ''}'),
      );

  List<String> get reasons => [
        if (stale > 0) '$stale stale picks',
        if (missed > 0) '$missed overdue follow-ups',
        if (calls == 0 && picked > 0) 'no calls today',
        if (score < 60) 'score $score',
      ];
}

/// The web's derived lists.
class TeamBoard {
  final List<StaffScore> all;
  TeamBoard(Iterable<StaffScore> rows) : all = [...rows]..sort((a, b) => b.score - a.score);

  StaffScore? get best => all.isEmpty ? null : all.first;
  List<StaffScore> get attention =>
      (all.where((r) => r.reasons.isNotEmpty).toList()..sort((a, b) => a.score - b.score)).take(6).toList();
  List<StaffScore> get stale => (all.where((r) => r.stale > 0).toList()..sort((a, b) => b.stale - a.stale)).take(8).toList();
  List<StaffScore> get quality =>
      (all.where((r) => r.done + r.missed > 0).toList()..sort((a, b) => b.completionPct.compareTo(a.completionPct))).take(8).toList();

  List<(StaffScore, int?)> inactive(DateTime now) => ([
        for (final r in all)
          if (r.picked > 0) (r, r.lastActivity == null ? null : now.difference(r.lastActivity!).inHours),
      ].where((x) => x.$2 == null || x.$2! >= 4).toList()
        ..sort((a, b) => (b.$2 ?? 9999) - (a.$2 ?? 9999)))
      .take(6)
      .toList();
}
