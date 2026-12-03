import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../models/app_user.dart';
import '../../models/dashboard.dart';
import '../../repositories/dashboard_repository.dart';

/// One section: its data, and the error of the latest try. A failed refresh
/// keeps the data of the SAME scope; unknown is never shown as 0.
class Part<T> {
  final T? data;
  final String? error;
  final bool loaded;
  const Part({this.data, this.error, this.loaded = false});
  bool get waiting => !loaded && error == null;
}

class DashboardState {
  final String? branchId;
  final bool refreshing;
  final String title;
  final Part<DashboardCounts> counts;
  final Part<TeamPerformance?> team;
  final Part<int> stale;
  final Part<List<BranchInfo>> branches;
  final Part<DashboardPeople> people;
  final Part<Enquiries> enquiries;
  final Part<RevenueAnalytics> revenue;
  final Part<TeamBoard> board;
  final Part<List<(String, String)>> clients;

  const DashboardState({
    this.branchId, this.refreshing = false, this.title = '',
    this.counts = const Part(), this.team = const Part(), this.stale = const Part(), this.branches = const Part(),
    this.people = const Part(), this.enquiries = const Part(), this.revenue = const Part(), this.board = const Part(),
    this.clients = const Part(),
  });

  DashboardState copy({
    bool? refreshing, String? title, Part<DashboardCounts>? counts, Part<TeamPerformance?>? team, Part<int>? stale,
    Part<List<BranchInfo>>? branches, Part<DashboardPeople>? people, Part<Enquiries>? enquiries,
    Part<RevenueAnalytics>? revenue, Part<TeamBoard>? board, Part<List<(String, String)>>? clients,
  }) =>
      DashboardState(
        branchId: branchId, refreshing: refreshing ?? this.refreshing, title: title ?? this.title,
        counts: counts ?? this.counts, team: team ?? this.team, stale: stale ?? this.stale, branches: branches ?? this.branches,
        people: people ?? this.people, enquiries: enquiries ?? this.enquiries, revenue: revenue ?? this.revenue, board: board ?? this.board,
        clients: clients ?? this.clients,
      );
}

class DashboardCubit extends Cubit<DashboardState> {
  static const interval = Duration(seconds: 60);
  static const maxFailures = 3;

  final DashboardRepository _repo;
  final AppUser _me;
  final Future<int> Function(String? branchId) _stalePicks;
  Timer? _timer;
  bool _active = false;
  int _failures = 0;
  int _version = 0; // replies for an older branch are ignored
  Future<void>? _running;

  DashboardCubit(this._repo, this._me, this._stalePicks, {String? branchId}) : super(DashboardState(branchId: branchId));

  /// The key numbers refresh once a minute while visible; the rest on demand.
  void setActive(bool active) {
    if (_active == active || isClosed) return;
    _active = active;
    _timer?.cancel();
    _timer = active
        ? Timer.periodic(interval, (_) {
            if (_failures < maxFailures) refresh(full: false);
          })
        : null;
  }

  Future<void> selectBranch(String? id) {
    if (id == state.branchId) return Future.value();
    _version++;
    _running = null;
    emit(DashboardState(branchId: id, title: state.title, branches: state.branches, clients: state.clients));
    return refresh();
  }

  Future<void> refresh({bool full = true}) {
    final running = _running;
    if (running != null) return running;
    late final Future<void> f;
    f = _refresh(_version, full).whenComplete(() {
      if (identical(_running, f)) _running = null;
    });
    return _running = f;
  }

  Future<void> _refresh(int v, bool full) async {
    final branch = state.branchId;
    final scope = DashboardRepository.scopeFor(_me, branch);
    _set(v, (s) => s.copy(refreshing: full));

    final ok = await Future.wait([
      _part(v, () => _repo.counts(scope), (s) => s.counts, (s, p) => s.copy(counts: p)),
      _part(v, () => _repo.team(scope), (s) => s.team, (s, p) => s.copy(team: p)),
      _part(v, () => _stalePicks(branch), (s) => s.stale, (s, p) => s.copy(stale: p)),
    ]);
    if (v == _version) _failures = ok.first ? 0 : _failures + 1;

    if (full) {
      await Future.wait([
        _loadTitle(v),
        _part(v, () => _repo.branches(DashboardRepository.scopeFor(_me, null)), (s) => s.branches, (s, p) => s.copy(branches: p)),
        if (_me.canPickClient && !state.clients.loaded)
          _part(v, () => _repo.clients(_me), (s) => s.clients, (s, p) => s.copy(clients: p)),
      ]);
      if (isClosed || v != _version) return;
      final branches = state.branches.data ?? const <BranchInfo>[];
      await Future.wait([
        _part(v, () => _repo.people(scope, branches), (s) => s.people, (s, p) => s.copy(people: p)),
        _part(v, () => _repo.enquiries(scope), (s) => s.enquiries, (s, p) => s.copy(enquiries: p)),
        _part(v, () => _repo.revenue(scope, branches), (s) => s.revenue, (s, p) => s.copy(revenue: p)),
        _part(v, () => _repo.scoreboard(scope), (s) => s.board, (s, p) => s.copy(board: p)),
      ]);
    }
    _set(v, (s) => s.copy(refreshing: false));
  }

  Future<void> _loadTitle(int v) async {
    final id = _me.clientId;
    if (id == null || state.title.isNotEmpty) return;
    try {
      final title = await _repo.clientTitle(id);
      _set(v, (s) => s.copy(title: title));
    } on AppException {
      // The header simply stays without a client name.
    }
  }

  Future<bool> _part<T>(int v, Future<T> Function() load, Part<T> Function(DashboardState) get,
      DashboardState Function(DashboardState, Part<T>) put) async {
    try {
      final data = await load();
      _set(v, (s) => put(s, Part(data: data, loaded: true)));
      return true;
    } on AppException catch (e) {
      _set(v, (s) => put(s, Part(data: get(s).data, loaded: get(s).loaded, error: e.message)));
      return false;
    }
  }

  void _set(int v, DashboardState Function(DashboardState) change) {
    if (!isClosed && v == _version) emit(change(state));
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
