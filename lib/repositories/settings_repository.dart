import '../core/api.dart';
import '../models/settings.dart';
import 'auth_repository.dart';

/// The signed-in person's own settings, shared with the web app.
class SettingsRepository {
  final AuthRepository _auth;
  SettingsRepository(this._auth);

  Future<Availability> myAvailability() async {
    final me = _auth.me;
    final row = await api(() =>
        db.from('profiles').select('availability_status, availability_reason, availability_until').eq('id', me.id).maybeSingle());
    return row == null ? const Availability(status: 'online') : Availability.fromJson(row);
  }

  /// Uses the secured database action, which also keeps the history.
  Future<Availability> setAvailability({required bool online, String? reason, DateTime? until}) async {
    final me = _auth.me;
    if (!me.canSetAvailability) throw const AppException('Online status is not available for your role.');
    if (!online) {
      if (reason != null && !availabilityReasons.containsKey(reason)) throw const AppException('Choose a reason.');
      final p = backAtProblem(until, DateTime.now());
      if (p != null) throw AppException(p);
    }
    await api(() async => await db.rpc('set_availability', params: {
          'p_user_id': me.id,
          'p_status': online ? 'online' : 'offline',
          'p_reason': online ? null : reason,
          'p_until': online || until == null ? null : until.toUtc().toIso8601String(),
        }));
    return online ? const Availability(status: 'online') : Availability(status: 'offline', reason: reason, until: until);
  }

  Future<NotificationPrefs> loadPrefs() async {
    final row = await api(() => db.from('notification_preferences').select().eq('user_id', _auth.me.id).maybeSingle());
    return NotificationPrefs.fromJson(row);
  }

  Future<void> savePrefs(NotificationPrefs p) async {
    await api(() async => await db.from('notification_preferences').upsert({
          'user_id': _auth.me.id,
          ...p.toJson(),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        }, onConflict: 'user_id'));
  }
}
