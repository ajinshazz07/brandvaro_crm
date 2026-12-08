import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../models/work_queue.dart';

class WorkQueueState {
  final WorkQueue? data;
  final String? error;
  final bool loading;
  const WorkQueueState({this.data, this.error, this.loading = false});
}

class WorkQueueCubit extends Cubit<WorkQueueState> {
  final Future<WorkQueue> Function() _load;
  DateTime? _loadedAt;
  int _version = 0;

  WorkQueueCubit(this._load) : super(const WorkQueueState(loading: true));

  Future<void> load() async {
    final v = ++_version;
    emit(WorkQueueState(data: state.data, loading: true));
    try {
      final q = await _load();
      if (isClosed || v != _version) return;
      _loadedAt = DateTime.now();
      emit(WorkQueueState(data: q));
    } on AppException catch (e) {
      if (isClosed || v != _version) return;
      emit(WorkQueueState(data: state.data, error: e.message)); // old list stays
    }
  }

  /// When the tab or the app comes back: due times move on by themselves.
  Future<void> refreshIfOld() async {
    final at = _loadedAt;
    if (state.loading || at == null || DateTime.now().difference(at) < const Duration(seconds: 60)) return;
    await load();
  }
}
