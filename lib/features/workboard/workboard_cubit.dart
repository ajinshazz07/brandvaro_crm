import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../core/load_state.dart';

/// Loads the tile numbers. While its tab is on screen it refreshes them once a
/// minute; it stops after repeated failures so it never floods the server.
class WorkboardCubit extends Cubit<LoadState<Map<String, int>>> {
  static const interval = Duration(seconds: 60);
  static const maxFailures = 3;

  final Future<Map<String, int>> Function() _load;
  Timer? _timer;
  Future<void>? _running;
  bool _active = false;
  int _failures = 0;

  WorkboardCubit(this._load) : super(const Loading());

  /// True while the tab is visible and the app is in the foreground.
  void setActive(bool active) {
    if (_active == active || isClosed) return;
    _active = active;
    _timer?.cancel();
    _timer = active
        ? Timer.periodic(interval, (_) {
            if (_failures < maxFailures) refresh(silent: true);
          })
        : null;
  }

  Future<void> refresh({bool silent = false}) => _running ??= _refresh(silent).whenComplete(() => _running = null);

  Future<void> _refresh(bool silent) async {
    if (!silent) emit(const Loading());
    try {
      final data = await _load();
      _failures = 0;
      if (!isClosed) emit(Loaded(data));
    } on AppException catch (e) {
      _failures++;
      // A failed background refresh keeps the old numbers on screen.
      if (!isClosed && (!silent || state is! Loaded)) emit(Failed(e.message));
    }
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
