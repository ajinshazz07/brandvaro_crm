import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../models/calendar.dart';

class CalendarState {
  final CalendarMode mode;
  final DateTime day;
  final CalendarData? data;
  final bool loading;
  final String? error;
  const CalendarState({this.mode = CalendarMode.month, required this.day, this.data, this.loading = false, this.error});

  /// The data, only when it belongs to the month on screen.
  CalendarData? get shown => data?.from == monthGrid(day).first ? data : null;
}

class CalendarCubit extends Cubit<CalendarState> {
  final Future<CalendarData> Function(DateTime day) _load;
  final DateTime Function() _today;
  DateTime? _loadedAt;
  int _version = 0;

  CalendarCubit(this._load, {DateTime Function()? today})
      : _today = today ?? (() => istToday(DateTime.now())),
        super(CalendarState(day: today?.call() ?? istToday(DateTime.now()), loading: true));

  DateTime get today => _today();

  Future<void> load() async {
    final v = ++_version;
    final day = state.day;
    emit(CalendarState(mode: state.mode, day: day, data: state.shown, loading: true));
    try {
      final d = await _load(day);
      if (isClosed || v != _version) return;
      _loadedAt = DateTime.now();
      emit(CalendarState(mode: state.mode, day: state.day, data: d));
    } on AppException catch (e) {
      if (isClosed || v != _version) return;
      emit(CalendarState(mode: state.mode, day: state.day, data: state.shown, error: e.message));
    }
  }

  void setMode(CalendarMode m) =>
      emit(CalendarState(mode: m, day: state.day, data: state.data, loading: state.loading, error: state.error));

  Future<void> select(DateTime d) async {
    if (!inWindow(d, today)) return;
    final sameMonth = monthGrid(d).first == monthGrid(state.day).first;
    emit(CalendarState(mode: state.mode, day: d, data: state.data, loading: state.loading, error: sameMonth ? state.error : null));
    if (!sameMonth) await load();
  }

  Future<void> moveBy(int steps) => select(_clamp(move(state.day, state.mode, steps)));
  Future<void> goToday() => select(today);

  DateTime _clamp(DateTime d) {
    final first = DateTime.utc(today.year, today.month, today.day - 90), last = DateTime.utc(today.year, today.month, today.day + 180);
    return d.isBefore(first) ? first : (d.isAfter(last) ? last : d);
  }

  Future<void> refreshIfOld() async {
    final at = _loadedAt;
    if (state.loading || at == null || DateTime.now().difference(at) < const Duration(seconds: 60)) return;
    await load();
  }
}
