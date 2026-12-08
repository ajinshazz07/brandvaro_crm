import 'dart:async';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/features/auth/session_cubit.dart';
import 'package:auto_lead_pro/models/app_user.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const person = AppUser(id: 'me', email: 'a@b.c', name: 'Sample', roles: [RoleRow(AppRole.telecaller, 'c', 'b')]);

/// A saved session whose account load does whatever the test says.
class Auth extends AuthRepository {
  Future<AppUser> Function() load;
  Auth(this.load);
  @override
  bool get hasSession => true;
  @override
  Stream<AuthChangeEvent> get events => const Stream.empty();
  @override
  Future<AppUser> loadMe() => load();
  @override
  Future<void> signOut() async {}
}

void main() {
  const limit = Duration(milliseconds: 50);

  test('a network that never answers ends at Retry, not an endless spinner', () async {
    final c = SessionCubit(Auth(() => Completer<AppUser>().future), startupLimit: limit);
    await c.start();
    expect(c.state, isA<SessionError>().having((s) => s.message, 'message', contains('taking too long')));
  });

  test('an unexpected error also ends at Retry', () async {
    final c = SessionCubit(Auth(() async => throw TypeError()), startupLimit: limit);
    await c.start();
    expect(c.state, isA<SessionError>().having((s) => s.message, 'message', contains('could not be loaded')));
  });

  test('known problems keep their own message', () async {
    final c = SessionCubit(Auth(() async => throw const AppException('This account is not active. Contact your manager.')),
        startupLimit: limit);
    await c.start();
    expect((c.state as SessionError).message, 'This account is not active. Contact your manager.');
  });

  test('Retry after a timeout can still sign in', () async {
    var calls = 0;
    final c = SessionCubit(Auth(() => ++calls == 1 ? Completer<AppUser>().future : Future.value(person)), startupLimit: limit);
    await c.start();
    expect(c.state, isA<SessionError>());
    await c.retry();
    expect(c.state, isA<SignedIn>());
  });

  test('a late answer after Sign out does not sign the person back in', () async {
    final slow = Completer<AppUser>();
    final c = SessionCubit(Auth(() => slow.future), startupLimit: const Duration(seconds: 5));
    final started = c.start();
    await Future<void>.delayed(Duration.zero);
    await c.signOut();
    slow.complete(person);
    await started;
    expect(c.state, isA<SignedOut>());
  });

  test('a late answer after a timeout is ignored once Retry started again', () async {
    final first = Completer<AppUser>();
    var calls = 0;
    final second = Completer<AppUser>();
    final c = SessionCubit(Auth(() => ++calls == 1 ? first.future : second.future), startupLimit: limit);
    await c.start();
    final retrying = c.retry();
    first.complete(person); // the old, timed-out load finishes now
    await Future<void>.delayed(Duration.zero);
    expect(c.state, isA<SessionChecking>());
    second.complete(person);
    await retrying;
    expect(c.state, isA<SignedIn>());
  });
}
