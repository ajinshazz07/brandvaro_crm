import 'package:auto_lead_pro/core/storage/secure_session_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class FakeStore implements SecretStore {
  final data = <String, String>{};
  bool failRead = false, failWrite = false, failDelete = false;
  @override
  Future<String?> read(String key) async => failRead ? throw StateError('keystore') : data[key];
  @override
  Future<void> write(String key, String value) async {
    if (failWrite) throw StateError('keystore');
    data[key] = value;
  }
  @override
  Future<void> delete(String key) async {
    if (failDelete) throw StateError('keystore');
    data.remove(key);
  }
}

class OldStore extends LocalStorage {
  String? value;
  OldStore([this.value]);
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => value != null;
  @override
  Future<String?> accessToken() async => value;
  @override
  Future<void> removePersistedSession() async => value = null;
  @override
  Future<void> persistSession(String s) async => value = s;
}

void main() {
  (SecureSessionStorage, FakeStore, OldStore) make([String? old]) {
    final s = FakeStore(), o = OldStore(old);
    return (SecureSessionStorage(key: 'k', store: s, legacy: o), s, o);
  }

  test('saves, reads and removes only in the secure store', () async {
    final (st, s, o) = make();
    await st.initialize();
    expect(await st.hasAccessToken(), isFalse);
    await st.persistSession('session');
    expect(s.data['k'], 'session');
    expect(o.value, isNull);
    expect(await st.accessToken(), 'session');
    await st.removePersistedSession();
    expect(s.data, isEmpty);
  });

  test('an existing login is moved and the plain copy removed', () async {
    final (st, s, o) = make('old');
    await st.initialize();
    expect(await st.accessToken(), 'old');
    expect(s.data['k'], 'old');
    expect(o.value, isNull);
  });

  test('a newer secure login wins over a leftover plain copy', () async {
    final (st, s, o) = make('old');
    s.data['k'] = 'new';
    await st.initialize();
    expect(await st.accessToken(), 'new');
    expect(o.value, isNull);
  });

  test('a failed move keeps the user signed in and is retried next start', () async {
    final (st, s, o) = make('old');
    s.failWrite = true;
    await st.initialize();
    expect(await st.accessToken(), 'old');
    expect(o.value, 'old');
    s.failWrite = false;
    await SecureSessionStorage(key: 'k', store: s, legacy: o).initialize();
    expect(s.data['k'], 'old');
    expect(o.value, isNull);
  });

  test('an unreadable secure store means signed out, not a crash', () async {
    final (st, s, _) = make();
    s.data['k'] = 'x';
    s.failRead = true;
    await st.initialize();
    expect(await st.hasAccessToken(), isFalse);
    expect(await st.accessToken(), isNull);
  });

  test('a failed save never falls back to plain storage', () async {
    final (st, s, o) = make();
    await st.initialize();
    s.failWrite = true;
    await st.persistSession('session');
    expect(o.value, isNull);
    expect(await st.accessToken(), 'session'); // works until the app closes
  });

  test('a failed save does not leave an older login behind', () async {
    final (st, s, _) = make();
    await st.initialize();
    await st.persistSession('first');
    s.failWrite = true;
    await st.persistSession('second');
    expect(s.data['k'], isNull);
  });

  test('sign-out clears both copies and never throws', () async {
    final (st, s, o) = make();
    await st.initialize();
    await st.persistSession('session');
    o.value = 'leftover';
    s.failDelete = true;
    await st.removePersistedSession();
    expect(o.value, isNull);
    expect(await st.accessToken(), isNull);
  });

  test('recovery codes use the secure store', () async {
    final s = FakeStore();
    final p = SecurePkceStorage(s);
    await p.setItem(key: 'v', value: '1');
    expect(await p.getItem(key: 'v'), '1');
    await p.removeItem(key: 'v');
    expect(s.data, isEmpty);
  });
}
