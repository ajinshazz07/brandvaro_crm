import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/load_state.dart';
import '../../models/app_notification.dart';
import '../../models/app_user.dart';
import '../../repositories/notification_repository.dart';

class NotificationsState {
  final LoadState<List<AppNotification>> items;
  final int days;
  final NotificationGroup? group;
  final bool busy;
  const NotificationsState({this.items = const Loading(), this.days = 7, this.group, this.busy = false});

  List<AppNotification> get all => switch (items) { Loaded(:final data) => data, _ => const [] };
  List<AppNotification> get shown => AppNotification.dedupe(all.where((n) => group == null || n.group == group));
  int countOf(NotificationGroup? g) => g == null ? all.length : all.where((n) => n.group == g).length;
  List<String> get unreadIds => [
        for (final n in all)
          if (n.unread) n.id
      ];

  NotificationsState copy({LoadState<List<AppNotification>>? items, int? days, NotificationGroup? Function()? group, bool? busy}) =>
      NotificationsState(items: items ?? this.items, days: days ?? this.days, group: group != null ? group() : this.group, busy: busy ?? this.busy);
}

class NotificationsCubit extends Cubit<NotificationsState> {
  final NotificationRepository _repo;
  final AppUser _me;
  int _version = 0;
  /// Told after something was marked read (the bell or tab badge refreshes).
  final VoidCallback? onRead;
  NotificationsCubit(this._repo, this._me, {this.onRead}) : super(const NotificationsState());

  Future<void> load({bool silent = false}) async {
    final v = ++_version;
    if (!silent || state.items is! Loaded) emit(state.copy(items: const Loading()));
    try {
      final rows = await _repo.inbox(_me, days: state.days);
      if (v == _version && !isClosed) emit(state.copy(items: Loaded(rows)));
    } catch (e) {
      if (v == _version && !isClosed) emit(state.copy(items: Failed('$e')));
    }
  }

  void setDays(int d) {
    if (d == state.days) return;
    emit(state.copy(days: d));
    load();
  }

  void setGroup(NotificationGroup? g) => emit(state.copy(group: () => g));

  /// Marks it read on screen at once; a failed save is retried next time.
  Future<void> open(AppNotification n) async {
    if (!n.unread) return;
    _mark({n.id});
    try {
      await _repo.markOpened(n.id);
    } catch (_) {
      // Stays read on screen; the server keeps it unread and shows it again on reload.
    }
  }

  /// Returns an error message, or null when saved.
  Future<String?> markAllRead() async {
    final ids = state.unreadIds;
    if (ids.isEmpty || state.busy) return null;
    emit(state.copy(busy: true));
    try {
      await _repo.markAllRead(_me, ids);
      _mark(ids.toSet());
      return null;
    } catch (e) {
      return '$e';
    } finally {
      if (!isClosed) emit(state.copy(busy: false));
    }
  }

  void _mark(Set<String> ids) {
    final now = DateTime.now().toUtc();
    if (isClosed) return;
    emit(state.copy(items: Loaded([for (final n in state.all) ids.contains(n.id) ? n.opened(now) : n])));
    onRead?.call();
  }
}

/// The bell's number. Null means "not known" (never shown as 0).
class UnreadCubit extends Cubit<int?> with WidgetsBindingObserver {
  final Future<int> Function() _count;
  Timer? _timer;
  UnreadCubit(this._count, {Duration every = const Duration(minutes: 2)}) : super(null) {
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(every, (_) => refresh());
  }

  bool _foreground = true;
  int _fails = 0;

  Future<void> refresh() async {
    if (!_foreground || _fails >= 3) return;
    try {
      final c = await _count();
      _fails = 0;
      if (!isClosed) emit(c);
    } catch (_) {
      _fails++;
      if (!isClosed) emit(null);
    }
  }

  /// A manual refresh always tries, even after failures.
  Future<void> retry() {
    _fails = 0;
    return refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) retry();
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    return super.close();
  }
}
