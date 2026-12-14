import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../models/call_recording.dart';
import '../../repositories/recordings_repository.dart';

/// One part of the screen: loading, its data, or why it failed.
class Part<T> {
  final T? data;
  final String? error;
  final bool loading;
  const Part({this.data, this.error, this.loading = false});
  const Part.loading() : this(loading: true);
}

class RecordingsState {
  final RecordingFilters filters;
  final int page;
  final Part<RecordingPage> list;
  final Part<RecordingSummary> summary;
  final RecordingFilterOptions options;
  const RecordingsState({
    required this.filters,
    this.page = 0,
    this.list = const Part.loading(),
    this.summary = const Part.loading(),
    this.options = const RecordingFilterOptions([], []),
  });

  RecordingsState copy({
    RecordingFilters? filters,
    int? page,
    Part<RecordingPage>? list,
    Part<RecordingSummary>? summary,
    RecordingFilterOptions? options,
  }) =>
      RecordingsState(
        filters: filters ?? this.filters,
        page: page ?? this.page,
        list: list ?? this.list,
        summary: summary ?? this.summary,
        options: options ?? this.options,
      );
}

class RecordingsCubit extends Cubit<RecordingsState> {
  final RecordingsRepository _repo;

  /// Answers for older filters or pages are dropped when they arrive late.
  int _filterGen = 0, _listGen = 0;

  RecordingsCubit(this._repo, {RecordingFilters? filters, DateTime Function()? now})
      : super(RecordingsState(filters: filters ?? RecordingFilters.last30Days((now ?? DateTime.now)())));

  Future<void> load() => _loadAll(state.filters, optionsToo: true);

  Future<void> retry() => load();

  Future<void> setFilters(RecordingFilters f) {
    final datesChanged = f.from != state.filters.from || f.to != state.filters.to;
    return _loadAll(f, optionsToo: datesChanged);
  }

  Future<void> next() async {
    if (state.list.data?.hasNext != true) return;
    await _loadList(state.page + 1);
  }

  Future<void> previous() async {
    if (state.page == 0) return;
    await _loadList(state.page - 1);
  }

  Future<void> _loadAll(RecordingFilters f, {required bool optionsToo}) async {
    final gen = ++_filterGen;
    emit(state.copy(filters: f, page: 0, summary: const Part.loading()));
    await Future.wait([
      _loadList(0),
      _guard(() => _repo.summary(f), (s) {
        if (gen == _filterGen) emit(state.copy(summary: s));
      }),
      if (optionsToo)
        _guard(() => _repo.filterOptions(f.from, f.to), (o) {
          if (gen == _filterGen && o.data != null) emit(state.copy(options: o.data));
        }),
    ]);
  }

  Future<void> _loadList(int page) async {
    final gen = ++_listGen;
    final f = state.filters;
    emit(state.copy(page: page, list: const Part.loading()));
    await _guard(() => _repo.list(f, page), (p) {
      if (gen == _listGen) emit(state.copy(list: p));
    });
  }

  Future<void> _guard<T>(Future<T> Function() call, void Function(Part<T>) done) async {
    Part<T> result;
    try {
      result = Part(data: await call());
    } on AppException catch (e) {
      result = Part(error: e.message);
    }
    if (!isClosed) done(result);
  }
}
