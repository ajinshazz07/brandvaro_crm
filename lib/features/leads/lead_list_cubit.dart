import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../models/lead.dart';
import '../../models/lead_filter.dart';
import '../../repositories/lead_repository.dart';

class LeadListState {
  final List<Lead> items;
  final bool loading;      // first page
  final bool loadingMore;  // next pages
  final bool hasMore;
  final String? error;

  const LeadListState({
    this.items = const [],
    this.loading = true,
    this.loadingMore = false,
    this.hasMore = true,
    this.error,
  });

  LeadListState copyWith({List<Lead>? items, bool? loading, bool? loadingMore, bool? hasMore, String? error}) =>
      LeadListState(
        items: items ?? this.items,
        loading: loading ?? this.loading,
        loadingMore: loadingMore ?? this.loadingMore,
        hasMore: hasMore ?? this.hasMore,
        error: error,
      );
}

/// A paginated list for ONE metric (the same metric as the tile).
class LeadListCubit extends Cubit<LeadListState> {
  static const _pageSize = 30;
  final LeadRepository _repo;
  final String metric;
  final String? branchId;
  String _search = '';
  LeadFilter _filter = const LeadFilter();
  int _version = 0; // replies for an older search or filter are ignored

  LeadFilter get filter => _filter;
  bool get searching => _search.trim().isNotEmpty;

  LeadListCubit(this._repo, this.metric, {this.branchId}) : super(const LeadListState());

  Future<void> load({String? search, LeadFilter? filter, bool silent = false}) async {
    if (search != null) _search = search;
    if (filter != null) _filter = filter;
    final v = ++_version;
    if (!silent) emit(const LeadListState(loading: true));
    try {
      final items = await _repo.list(metric, branchId: branchId, search: _search, filter: _filter, limit: _pageSize);
      if (isClosed || v != _version) return;
      emit(LeadListState(items: items, loading: false, hasMore: items.length == _pageSize));
    } on AppException catch (e) {
      if (isClosed || v != _version) return;
      if (silent && state.items.isNotEmpty) return; // keep what is on screen
      emit(LeadListState(loading: false, error: e.message, hasMore: false));
    }
  }

  Future<void> loadMore() async {
    if (state.loading || state.loadingMore || !state.hasMore) return;
    final v = _version;
    emit(state.copyWith(loadingMore: true));
    try {
      final more = await _repo.list(metric,
          branchId: branchId, search: _search, filter: _filter, offset: state.items.length, limit: _pageSize);
      if (isClosed || v != _version) return;
      emit(state.copyWith(items: [...state.items, ...more], loadingMore: false, hasMore: more.length == _pageSize));
    } on AppException {
      if (!isClosed && v == _version) emit(state.copyWith(loadingMore: false, hasMore: false));
    }
  }
}
