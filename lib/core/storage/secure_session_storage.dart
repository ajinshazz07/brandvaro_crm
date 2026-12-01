import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Small interface so the rules below can be tested without a device.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

/// Android Keystore / iOS Keychain.
class DeviceSecretStore implements SecretStore {
  static const _s = FlutterSecureStorage(
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );
  const DeviceSecretStore();
  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _s.delete(key: key);
}

void _warn(String what, Object e) {
  if (kDebugMode) debugPrint('[Session] $what failed: ${e.runtimeType}'); // never the value
}

/// Keeps the login session encrypted. A login saved by an older version of the
/// app in plain storage is moved here once. Never writes to plain storage.
class SecureSessionStorage extends LocalStorage {
  final String key;
  final SecretStore _store;
  final LocalStorage _legacy;
  String? _session;

  SecureSessionStorage({required this.key, required SecretStore store, required LocalStorage legacy})
      : _store = store,
        _legacy = legacy;

  /// Same key the SDK uses, so the old login can be found.
  factory SecureSessionStorage.forProject(String url) {
    final key = 'sb-${Uri.parse(url).host.split('.').first}-auth-token';
    return SecureSessionStorage(
        key: key, store: const DeviceSecretStore(), legacy: SharedPreferencesLocalStorage(persistSessionKey: key));
  }

  @override
  Future<void> initialize() async {
    try {
      _session = await _store.read(key);
    } catch (e) {
      _warn('reading', e); // e.g. the device keys changed: sign in again
      await _delete();
    }
    try {
      await _legacy.initialize();
      final old = await _legacy.accessToken();
      if (old == null) return;
      if (_session == null) {
        _session = old;
        await _store.write(key, old);
        if (await _store.read(key) != old) return; // not safely moved: retry next start
      }
      await _legacy.removePersistedSession();
    } catch (e) {
      _warn('moving the old login', e);
    }
  }

  @override
  Future<bool> hasAccessToken() async => _session != null;

  @override
  Future<String?> accessToken() async => _session;

  @override
  Future<void> persistSession(String persistSessionString) async {
    _session = persistSessionString;
    try {
      await _store.write(key, persistSessionString);
    } catch (e) {
      _warn('saving', e); // works until the app closes
      await _delete(); // an outdated login must not come back
    }
  }

  @override
  Future<void> removePersistedSession() async {
    _session = null;
    await _delete();
    try {
      await _legacy.removePersistedSession();
    } catch (e) {
      _warn('removing the old login', e);
    }
  }

  Future<void> _delete() async {
    try {
      await _store.delete(key);
    } catch (e) {
      _warn('deleting', e);
    }
  }
}

/// One-time codes of the password-recovery flow.
class SecurePkceStorage extends GotrueAsyncStorage {
  final SecretStore _store;
  const SecurePkceStorage([this._store = const DeviceSecretStore()]);
  @override
  Future<String?> getItem({required String key}) => _store.read(key);
  @override
  Future<void> setItem({required String key, required String value}) => _store.write(key, value);
  @override
  Future<void> removeItem({required String key}) => _store.delete(key);
}
