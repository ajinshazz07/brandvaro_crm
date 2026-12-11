import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/api.dart';
import '../../repositories/auth_repository.dart';

enum ResetStep { editing, sending, sent }

class ForgotPasswordState {
  final ResetStep step;

  /// What went wrong with the last try, in plain words. Null when nothing did.
  final String? error;

  /// The email the link was sent to, once sent.
  final String? sentTo;

  /// Seconds until another link may be asked for. 0 means now.
  final int resendIn;

  const ForgotPasswordState({this.step = ResetStep.editing, this.error, this.sentTo, this.resendIn = 0});

  bool get busy => step == ResetStep.sending;
}

/// "Forgot password?": emails a link to the web reset page, the same one the
/// web app uses. Says the same thing whether or not the email has an account,
/// so the page can't be used to find out who works here.
class ForgotPasswordCubit extends Cubit<ForgotPasswordState> {
  final AuthRepository _auth;

  /// Supabase lets each account ask for one email a minute.
  final Duration cooldown;
  Timer? _timer;

  ForgotPasswordCubit(this._auth, {this.cooldown = const Duration(seconds: 60)}) : super(const ForgotPasswordState());

  static final _emailShape = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  Future<void> send(String email) async {
    if (state.busy || state.resendIn > 0) return;
    final clean = email.trim();
    if (!_emailShape.hasMatch(clean)) {
      emit(ForgotPasswordState(step: state.sentTo == null ? ResetStep.editing : ResetStep.sent,
          sentTo: state.sentTo, error: 'Enter a valid email address.'));
      return;
    }
    final before = state;
    emit(ForgotPasswordState(step: ResetStep.sending, sentTo: before.sentTo));
    try {
      await _auth.sendPasswordReset(clean);
    } on AppException catch (e) {
      emit(ForgotPasswordState(
          step: before.sentTo == null ? ResetStep.editing : ResetStep.sent, sentTo: before.sentTo, error: e.message));
      return;
    }
    if (isClosed) return;
    emit(ForgotPasswordState(step: ResetStep.sent, sentTo: clean, resendIn: cooldown.inSeconds));
    _startCountdown();
  }

  /// Back to the form, to send to a different email.
  void changeEmail() {
    if (state.busy) return;
    emit(ForgotPasswordState(resendIn: state.resendIn));
  }

  void _startCountdown() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      final left = state.resendIn - 1;
      if (left <= 0) t.cancel();
      emit(ForgotPasswordState(step: state.step, sentTo: state.sentTo, error: state.error, resendIn: left < 0 ? 0 : left));
    });
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
