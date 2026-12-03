import 'package:shared_preferences/shared_preferences.dart';

/// The dealership and branch a person last chose, kept on this phone per account.
class ScopeStore {
  const ScopeStore();
  String _k(String userId, String part) => 'scope_${part}_$userId';

  Future<(String?, String?)> load(String userId) async {
    try {
      final p = await SharedPreferences.getInstance();
      return (p.getString(_k(userId, 'client')), p.getString(_k(userId, 'branch')));
    } catch (_) {
      return (null, null);
    }
  }

  Future<void> save(String userId, String? clientId, String? branchId) async {
    try {
      final p = await SharedPreferences.getInstance();
      clientId == null ? await p.remove(_k(userId, 'client')) : await p.setString(_k(userId, 'client'), clientId);
      branchId == null ? await p.remove(_k(userId, 'branch')) : await p.setString(_k(userId, 'branch'), branchId);
    } catch (_) {
      // Still applies until the app closes.
    }
  }
}
