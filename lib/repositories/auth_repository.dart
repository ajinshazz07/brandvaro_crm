import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/api.dart';
import 'open_attempt_store.dart';
import '../features/recordings/upload/upload_queue.dart';
import '../core/config/supabase_config.dart';
import '../core/storage/scope_store.dart';
import '../models/app_user.dart';

/// Supabase Auth of the existing project: web accounts sign in here unchanged.
/// There is no registration: sign-up is disabled on the project and accounts
/// are created by an administrator in the web app.
class AuthRepository {
  final ScopeStore _store;
  final GoTrueClient Function() _resetClient;
  AuthRepository({ScopeStore store = const ScopeStore(), GoTrueClient Function()? resetClient})
      : _store = store,
        _resetClient = resetClient ?? (() => resetEmailClient(url: SupabaseConfig.url, key: SupabaseConfig.publishableKey));

  /// A one-off Auth client for asking for a password reset email in the same
  /// (implicit) style as the web app. The app's own client uses PKCE, and a
  /// PKCE reset link only works on the device that asked for it: opened on the
  /// web reset page it fails. This client holds no session and changes nothing
  /// on this phone; it only makes the request.
  static GoTrueClient resetEmailClient({required String url, required String key, http.Client? httpClient}) => GoTrueClient(
        url: '$url/auth/v1',
        headers: {'apikey': key, 'Authorization': 'Bearer $key'},
        autoRefreshToken: false,
        flowType: AuthFlowType.implicit,
        httpClient: httpClient,
      );

  AppUser? _me;
  (String?, String?) _scope = (null, null);

  /// The signed-in user with their chosen dealership and branch, after
  /// [loadMe]. Never trust this for security.
  AppUser get me {
    final m = _me;
    if (m == null || m.id != db.auth.currentUser?.id) throw const AppException('Please sign in again.');
    return m.withScope(_scope.$1, _scope.$2);
  }

  (String?, String?) get scope => _scope;

  /// Narrows every page to one dealership and/or branch, and remembers it.
  Future<void> setScope(String? clientId, String? branchId) async {
    _scope = (clientId, branchId);
    final m = _me;
    if (m != null) await _store.save(m.id, clientId, branchId);
  }

  bool get hasSession => db.auth.currentSession != null;

  Stream<AuthChangeEvent> get events => db.auth.onAuthStateChange.map((s) => s.event);

  Future<void> signIn(String email, String password) async {
    await api(() => db.auth.signInWithPassword(email: email.trim(), password: password));
  }

  /// Emails a link to the web page that sets a new password. Supabase answers
  /// the same way whether or not the email has an account.
  Future<void> sendPasswordReset(String email) async {
    final client = _resetClient();
    try {
      await api(() => client.resetPasswordForEmail(email.trim(), redirectTo: SupabaseConfig.passwordResetUrl));
    } finally {
      client.dispose();
    }
  }

  Future<void> signOut() async {
    _me = null;
    _scope = (null, null);
    await const OpenAttemptStore().clearAll();
    await RecordingUploadQueue.clearStored();
    try {
      // This device only: the same person may be working in the web app.
      await db.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // Signing out locally is enough if the network is down.
    }
  }

  /// Who am I, and which roles do I have?
  Future<AppUser> loadMe() async {
    final user = db.auth.currentUser;
    if (user == null) throw const AppException('Please sign in again');

    final profile = await api(
      () => db.from('profiles').select('name, email, status').eq('id', user.id).maybeSingle(),
    );
    if (profile == null) throw const AppException('This account is not linked to a workspace. Contact your manager.');
    if (profile['status'] != 'active') {
      throw const AppException('This account is not active. Contact your manager.');
    }

    final rows = await api(
      () => db.from('user_roles').select('role, client_id, branch_id').eq('user_id', user.id),
    );

    final roles = [
      for (final r in rows)
        // A role this app does not know gets the least access, as on the web.
        RoleRow(AppRole.fromDb(r['role'] as String) ?? AppRole.viewer, r['client_id'] as String?, r['branch_id'] as String?),
    ];

    final bdmClients = <String>{};
    if (roles.any((r) => r.role == AppRole.bdm)) {
      final own = await api(() => db.from('client_bdms').select('client_id').eq('bdm_user_id', user.id));
      final viaBranch = await api(() => db.from('branches').select('client_id').eq('assigned_bdm_id', user.id));
      for (final r in [...own, ...viaBranch]) {
        bdmClients.add(r['client_id'] as String);
      }
    }

    final areas = <(String, String?)>[];
    if (roles.any((r) => r.role == AppRole.areaManager)) {
      final rows = await api(() => db.from('area_manager_assignments').select('client_id, branch_id').eq('user_id', user.id));
      for (final r in rows) {
        areas.add((r['client_id'] as String, r['branch_id'] as String?));
      }
    }

    final email = (profile['email'] as String?) ?? user.email ?? '';
    final name = (profile['name'] as String?)?.trim() ?? '';
    final base = AppUser(
      id: user.id,
      email: email,
      name: name.isEmpty ? email.split('@').first : name,
      roles: roles,
      bdmClientIds: bdmClients.toList(),
      areas: areas,
    );
    _scope = await _store.load(user.id);
    if (!base.canPickClient) _scope = (null, _scope.$2);
    _me = base;
    return base;
  }
}
