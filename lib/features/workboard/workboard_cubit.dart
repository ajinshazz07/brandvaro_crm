import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../core/load_state.dart';
import '../../repositories/lead_repository.dart';

/// Loads the tile numbers and refreshes them every 20 seconds while open
/// (blueprint: other people's changes show within ~20 s).
class WorkboardCubit extends Cubit<LoadState<Map<String, int>>> {
  final LeadRepository _repo;
  final List<String> metrics;
  Timer? _timer;

  WorkboardCubit(this._repo, this.metrics) : super(const Loading()) {
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => refresh(silent: true));
  }

  Future<void> refresh({bool silent = false}) async {
    if (!silent) emit(const Loading());
    try {
      emit(Loaded(await _repo.counts(metrics)));
    } on AppException catch (e) {
      // A failed background refresh keeps the old numbers on screen.
      if (!silent || state is! Loaded) emit(Failed(e.message));
    }
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
