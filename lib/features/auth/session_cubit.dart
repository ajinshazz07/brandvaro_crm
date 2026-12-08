import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/api.dart';
import '../../models/app_user.dart';
import '../../repositories/auth_repository.dart';

sealed class SessionState {
  const SessionState();
}

class SessionChecking extends SessionState {
  const SessionChecking();
}

class SignedOut extends SessionState {
  final String? error;
  final bool busy;
  const SignedOut({this.error, this.busy = false});
}

class SignedIn extends SessionState {
  final AppUser user;
  const SignedIn(this.user);
}

/// Signed in but no role row — a setup problem, not a network problem.
class NoRole extends SessionState {
  const NoRole();
}

/// Signed in but the profile could not be loaded (usually network). Shows Retry.
class SessionError extends SessionState {
  final String message;
  const SessionError(this.message);
}

class SessionCubit extends Cubit<SessionState> {
  final AuthRepository _auth;
  StreamSubscription<AuthChangeEvent>? _sub;

  /// The longest the start-up screen may spin. Each server call has its own
  /// 15 s limit, but loading an account takes several calls in a row.
  final Duration startupLimit;

  /// Bumped by every load and sign-out, so a late answer is ignored.
  int _attempt = 0;

  SessionCubit(this._auth, {this.startupLimit = const Duration(seconds: 20)}) : super(const SessionChecking());

  Future<void> start() async {
    _sub = _auth.events.listen((event) {
      if (event == AuthChangeEvent.signedOut) emit(const SignedOut());
    });
    if (_auth.hasSession) {
      await _loadMe();
    } else {
      emit(const SignedOut());
    }
  }

  Future<void> signIn(String email, String password) async {
    if (email.trim().isEmpty || password.isEmpty) {
      emit(const SignedOut(error: 'Enter your email and password'));
      return;
    }
    emit(const SignedOut(busy: true));
    try {
      await _auth.signIn(email, password);
    } on AppException catch (e) {
      emit(SignedOut(error: e.message));
      return;
    }
    await _loadMe();
  }

  Future<void> retry() => _loadMe();

  Future<void> signOut() async {
    _attempt++;
    await _auth.signOut();
    emit(const SignedOut());
  }

  /// Never leaves the spinner without a way out: every failure, including an
  /// unexpected one or a network that never answers, ends at Retry / Sign out.
  Future<void> _loadMe() async {
    final attempt = ++_attempt;
    emit(const SessionChecking());
    SessionState next;
    try {
      final user = await _auth.loadMe().timeout(startupLimit);
      next = user.roles.isEmpty ? const NoRole() : SignedIn(user);
    } on TimeoutException {
      next = const SessionError('Loading your account is taking too long. Check your network and tap Retry.');
    } on AppException catch (e) {
      next = SessionError(e.message);
    } catch (e) {
      if (kDebugMode) debugPrint('[session] unexpected start-up error: ${e.runtimeType}');
      next = const SessionError('Your account could not be loaded. Tap Retry, or sign out and sign in again.');
    }
    if (attempt == _attempt && !isClosed) emit(next);
  }

  @override
  Future<void> close() {
    _sub?.cancel();
    return super.close();
  }
}
