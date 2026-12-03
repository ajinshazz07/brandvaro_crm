import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../models/settings.dart';
import '../../repositories/settings_repository.dart';

class AvailabilityState {
  final Availability? data;
  final bool busy;
  final String? error;
  const AvailabilityState({this.data, this.busy = false, this.error});
}

class AvailabilityCubit extends Cubit<AvailabilityState> {
  final SettingsRepository _repo;
  AvailabilityCubit(this._repo) : super(const AvailabilityState(busy: true));

  Future<void> load() async {
    emit(AvailabilityState(data: state.data, busy: true));
    try {
      final a = await _repo.myAvailability();
      if (!isClosed) emit(AvailabilityState(data: a));
    } on AppException catch (e) {
      if (!isClosed) emit(AvailabilityState(data: state.data, error: e.message));
    }
  }

  /// Returns the problem, or null when saved.
  Future<String?> set({required bool online, String? reason, DateTime? until}) async {
    if (state.busy) return null;
    final before = state.data;
    emit(AvailabilityState(data: before, busy: true));
    try {
      final a = await _repo.setAvailability(online: online, reason: reason, until: until);
      if (!isClosed) emit(AvailabilityState(data: a));
      return null;
    } on AppException catch (e) {
      if (!isClosed) emit(AvailabilityState(data: before));
      return e.message;
    }
  }
}
