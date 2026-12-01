import 'dart:async';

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

  SessionCubit(this._auth) : super(const SessionChecking());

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
    await _auth.signOut();
    emit(const SignedOut());
  }

  Future<void> _loadMe() async {
    emit(const SessionChecking());
    try {
      final user = await _auth.loadMe();
      emit(user.roles.isEmpty ? const NoRole() : SignedIn(user));
    } on AppException catch (e) {
      emit(SessionError(e.message));
    }
  }

  @override
  Future<void> close() {
    _sub?.cancel();
    return super.close();
  }
}
