import 'dart:async';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/features/auth/forgot_password_page.dart';
import 'package:auto_lead_pro/features/auth/login_page.dart';
import 'package:auto_lead_pro/features/auth/session_cubit.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class ResetAuth extends AuthRepository {
  final List<String> sent = [];
  Future<void> Function(String email)? answer;
  ResetAuth([this.answer]);
  @override
  Future<void> sendPasswordReset(String email) async {
    sent.add(email);
    await answer?.call(email);
  }
}

Widget _app(ResetAuth auth, Widget home) => RepositoryProvider<AuthRepository>.value(
      value: auth,
      child: BlocProvider(create: (_) => SessionCubit(auth), child: MaterialApp(home: home)),
    );

void main() {
  testWidgets('Forgot password? opens its own page with the typed email filled in', (t) async {
    final auth = ResetAuth();
    await t.pumpWidget(_app(auth, const LoginPage()));
    await t.enterText(find.widgetWithText(TextField, 'Email'), 'owner@test.com');
    await t.tap(find.text('Forgot password?'));
    await t.pumpAndSettle();

    expect(find.byType(ForgotPasswordPage), findsOneWidget);
    expect(find.text('Reset your password'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'owner@test.com'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Send link'), findsOneWidget);
    expect(auth.sent, isEmpty, reason: 'opening the page sends nothing');
  });

  testWidgets('it opens even when no email was typed', (t) async {
    await t.pumpWidget(_app(ResetAuth(), const LoginPage()));
    await t.tap(find.text('Forgot password?'));
    await t.pumpAndSettle();
    expect(find.text('Reset your password'), findsOneWidget);
  });

  testWidgets('a wrong email shows the error under the field', (t) async {
    final auth = ResetAuth();
    await t.pumpWidget(_app(auth, const ForgotPasswordPage()));
    await t.enterText(find.byType(TextField), 'not-an-email');
    await t.tap(find.text('Send link'));
    await t.pump();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(auth.sent, isEmpty);
  });

  testWidgets('send, check your email, resend after the countdown, back to sign in', (t) async {
    final auth = ResetAuth();
    await t.pumpWidget(_app(auth, const LoginPage()));
    await t.tap(find.text('Forgot password?'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'owner@test.com');
    await t.tap(find.text('Send link'));
    await t.pump();

    expect(auth.sent, ['owner@test.com']);
    expect(find.text('Check your email'), findsOneWidget);
    expect(find.textContaining("has a Brandvaro account, we've sent a link", findRichText: true), findsOneWidget);
    expect(find.text('Resend link in 60s'), findsOneWidget);

    await t.tap(find.text('Resend link in 60s'));
    await t.pump();
    expect(auth.sent, hasLength(1), reason: 'disabled during the countdown');

    await t.pump(const Duration(seconds: 61));
    await t.tap(find.text('Resend link'));
    await t.pump();
    expect(auth.sent, hasLength(2));

    await t.tap(find.widgetWithText(FilledButton, 'Back to sign in'));
    await t.pumpAndSettle();
    expect(find.byType(LoginPage), findsOneWidget);
    expect(find.byType(ForgotPasswordPage), findsNothing);
  });

  testWidgets('while sending, the button shows a spinner and cannot be tapped again', (t) async {
    final gate = Completer<void>();
    final auth = ResetAuth((_) => gate.future);
    await t.pumpWidget(_app(auth, const ForgotPasswordPage(initialEmail: 'owner@test.com')));
    await t.tap(find.text('Send link'));
    await t.pump();
    expect(find.bySemanticsLabel('Sending link'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    gate.complete();
    await t.pump();
    expect(find.text('Check your email'), findsOneWidget);
    await t.pump(const Duration(seconds: 61));
  });

  testWidgets('a network failure shows the message and keeps the form', (t) async {
    final auth = ResetAuth((_) async => throw const AppException('Could not reach the server. Check your network and tap Retry.'));
    await t.pumpWidget(_app(auth, const ForgotPasswordPage(initialEmail: 'owner@test.com')));
    await t.tap(find.text('Send link'));
    await t.pump();
    expect(find.textContaining('Could not reach the server'), findsOneWidget);
    expect(find.text('Reset your password'), findsOneWidget);
  });

  testWidgets('Use a different email returns to the form', (t) async {
    await t.pumpWidget(_app(ResetAuth(), const ForgotPasswordPage(initialEmail: 'owner@test.com')));
    await t.tap(find.text('Send link'));
    await t.pump();
    await t.tap(find.text('Use a different email'));
    await t.pump();
    expect(find.text('Reset your password'), findsOneWidget);
    await t.pump(const Duration(seconds: 61));
  });
}
