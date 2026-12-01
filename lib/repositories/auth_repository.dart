import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api.dart';
import '../models/app_user.dart';

class AuthRepository {
  bool get hasSession => db.auth.currentSession != null;

  Stream<AuthChangeEvent> get events => db.auth.onAuthStateChange.map((s) => s.event);

  Future<void> signIn(String email, String password) async {
    await api(() => db.auth.signInWithPassword(email: email.trim(), password: password));
  }

  Future<void> sendPasswordReset(String email) async {
    await api(() => db.auth.resetPasswordForEmail(email.trim()));
  }

  Future<void> signOut() async {
    try {
      await db.auth.signOut();
    } catch (_) {
      // Signing out locally is enough if the network is down.
    }
  }

  /// Who am I, and which roles do I have? (RLS returns only my own rows.)
  Future<AppUser> loadMe() async {
    final user = db.auth.currentUser;
    if (user == null) throw const AppException('Please sign in again');

    final profile = await api(
      () => db.from('profiles').select('full_name, status').eq('id', user.id).maybeSingle(),
    );
    if (profile == null || profile['status'] != 'active') {
      throw const AppException('This account is not active. Contact your manager.');
    }

    final rows = await api(
      () => db.from('user_roles').select('role, client_id, branch_id').eq('user_id', user.id),
    );

    final roles = <RoleRow>[];
    for (final r in rows) {
      final role = AppRole.fromDb(r['role'] as String);
      if (role != null) roles.add(RoleRow(role, r['client_id'] as String?, r['branch_id'] as String?));
    }

    return AppUser(
      id: user.id,
      email: user.email ?? '',
      name: (profile['full_name'] as String?) ?? '',
      roles: roles,
    );
  }
}
