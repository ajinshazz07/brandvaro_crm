import 'package:shared_preferences/shared_preferences.dart';

/// The call attempt the Call button opened, per signed-in person and lead,
/// kept on this phone so a call saved after an app restart still goes to the
/// same attempt (the server ties the call recording to that attempt id).
class OpenAttemptStore {
  const OpenAttemptStore();
  static const _prefix = 'open_attempt:';
  String _k(String userId, String leadId) => '$_prefix$userId:$leadId';

  /// The server only accepts a call for an attempt up to 2 hours old.
  static const maxAge = Duration(hours: 2);

  Future<String?> get(String userId, String leadId) async => (await getWithTime(userId, leadId))?.$1;

  /// The attempt id and when it was opened (the Call tap).
  Future<(String, DateTime)?> getWithTime(String userId, String leadId) async {
    try {
      final v = (await SharedPreferences.getInstance()).getString(_k(userId, leadId));
      final parts = v?.split('|');
      if (parts == null || parts.length < 2) return null;
      final at = DateTime.fromMillisecondsSinceEpoch(int.tryParse(parts[1]) ?? 0);
      return DateTime.now().difference(at) > maxAge ? null : (parts[0], at);
    } catch (_) {
      return null;
    }
  }

  /// Whether the open attempt was started with App call (server-recorded).
  Future<bool> isApp(String userId, String leadId) async {
    try {
      final v = (await SharedPreferences.getInstance()).getString(_k(userId, leadId));
      return v != null && v.endsWith('|app') && await get(userId, leadId) != null;
    } catch (_) {
      return false;
    }
  }

  Future<void> put(String userId, String leadId, String attemptId, {bool viaApp = false}) async {
    try {
      await (await SharedPreferences.getInstance())
          .setString(_k(userId, leadId), '$attemptId|${DateTime.now().millisecondsSinceEpoch}${viaApp ? '|app' : ''}');
    } catch (_) {
      // The repository still remembers it until the app closes.
    }
  }

  Future<void> remove(String userId, String leadId) async {
    try {
      await (await SharedPreferences.getInstance()).remove(_k(userId, leadId));
    } catch (_) {}
  }

  /// On sign-out: a shared phone must not carry one person's calls to the next.
  Future<void> clearAll() async {
    try {
      final p = await SharedPreferences.getInstance();
      for (final k in p.getKeys().where((k) => k.startsWith(_prefix)).toList()) {
        await p.remove(k);
      }
    } catch (_) {}
  }
}
