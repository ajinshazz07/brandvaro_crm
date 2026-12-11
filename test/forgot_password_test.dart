import 'dart:async';
import 'dart:convert';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/features/auth/forgot_password_cubit.dart';
import 'package:auto_lead_pro/repositories/auth_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Records reset requests; does whatever the test says.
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

void main() {
  group('ForgotPasswordCubit', () {
    test('a badly formed email sends nothing and says why', () async {
      final auth = ResetAuth();
      final c = ForgotPasswordCubit(auth);
      for (final bad in ['', '   ', 'ajin', 'ajin@', 'a b@c.d', '@x.com']) {
        await c.send(bad);
        expect(c.state.error, 'Enter a valid email address.', reason: bad);
        expect(c.state.step, ResetStep.editing);
      }
      expect(auth.sent, isEmpty);
      await c.close();
    });

    test('a valid email is sent once, trimmed, and the page says check your email', () async {
      final auth = ResetAuth();
      final c = ForgotPasswordCubit(auth);
      await c.send('  owner@test.com ');
      expect(auth.sent, ['owner@test.com']);
      expect(c.state.step, ResetStep.sent);
      expect(c.state.sentTo, 'owner@test.com');
      expect(c.state.error, isNull);
      expect(c.state.resendIn, 60);
      await c.close();
    });

    test('a double tap sends only one request', () async {
      final gate = Completer<void>();
      final auth = ResetAuth((_) => gate.future);
      final c = ForgotPasswordCubit(auth);
      final first = c.send('owner@test.com');
      expect(c.state.busy, isTrue);
      await c.send('owner@test.com');
      gate.complete();
      await first;
      expect(auth.sent, hasLength(1));
      await c.close();
    });

    test('a failure keeps the form, shows the message and allows a retry', () async {
      var fail = true;
      final auth = ResetAuth((_) async {
        if (fail) throw const AppException('Could not reach the server. Check your network and tap Retry.');
      });
      final c = ForgotPasswordCubit(auth);
      await c.send('owner@test.com');
      expect(c.state.step, ResetStep.editing);
      expect(c.state.error, contains('Could not reach the server'));
      fail = false;
      await c.send('owner@test.com');
      expect(c.state.step, ResetStep.sent);
      await c.close();
    });

    test('resend is blocked during the countdown, then works', () async {
      final auth = ResetAuth();
      final c = ForgotPasswordCubit(auth, cooldown: const Duration(seconds: 2));
      await c.send('owner@test.com');
      await c.send('owner@test.com');
      expect(auth.sent, hasLength(1), reason: 'still counting down');
      await Future<void>.delayed(const Duration(milliseconds: 2300));
      expect(c.state.resendIn, 0);
      await c.send('owner@test.com');
      expect(auth.sent, hasLength(2));
      expect(c.state.step, ResetStep.sent);
      await c.close();
    });

    test('a failed resend keeps the sent screen and shows the error', () async {
      var calls = 0;
      final auth = ResetAuth((_) async {
        if (++calls == 2) throw const AppException('Too many requests. Wait a minute and try again.');
      });
      final c = ForgotPasswordCubit(auth, cooldown: Duration.zero);
      await c.send('owner@test.com');
      await c.send('owner@test.com');
      expect(c.state.step, ResetStep.sent);
      expect(c.state.sentTo, 'owner@test.com');
      expect(c.state.error, startsWith('Too many requests'));
      await c.close();
    });

    test('Use a different email goes back to the form', () async {
      final c = ForgotPasswordCubit(ResetAuth(), cooldown: Duration.zero);
      await c.send('owner@test.com');
      c.changeEmail();
      expect(c.state.step, ResetStep.editing);
      expect(c.state.sentTo, isNull);
      await c.close();
    });
  });

  group('the reset request', () {
    late List<http.Request> requests;
    late int status;
    late Map<String, dynamic> reply;

    AuthRepository repo() => AuthRepository(
          resetClient: () => AuthRepository.resetEmailClient(
            url: 'https://project.test',
            key: 'publishable-key',
            httpClient: MockClient((r) async {
              requests.add(r);
              return http.Response(jsonEncode(reply), status, headers: {'content-type': 'application/json'});
            }),
          ),
        );

    setUp(() {
      requests = [];
      status = 200;
      reply = {};
    });

    test('is made in the web style (no PKCE), so the link works on the web reset page', () async {
      await repo().sendPasswordReset(' owner@test.com ');
      expect(requests, hasLength(1));
      final r = requests.single;
      expect(r.url.path, '/auth/v1/recover');
      expect(r.url.queryParameters['redirect_to'], 'https://app.brandvaro.com/reset-password');
      expect(r.headers['apikey'], 'publishable-key');
      final body = jsonDecode(r.body) as Map<String, dynamic>;
      expect(body['email'], 'owner@test.com');
      expect(body['code_challenge'], isNull, reason: 'a PKCE link fails on the web page');
      expect(body['code_challenge_method'], isNull);
    });

    test('the email rate limit becomes a plain message', () async {
      status = 429;
      reply = {'code': 429, 'error_code': 'over_email_send_rate_limit', 'msg': 'email rate limit exceeded'};
      await expectLater(repo().sendPasswordReset('owner@test.com'),
          throwsA(isA<AppException>().having((e) => e.message, 'message', startsWith('Too many requests'))));
    });

    test('a server that cannot be reached gives the network message', () async {
      final r = AuthRepository(
        resetClient: () => AuthRepository.resetEmailClient(
          url: 'https://project.test',
          key: 'k',
          httpClient: MockClient((_) async => throw http.ClientException('offline')),
        ),
      );
      await expectLater(r.sendPasswordReset('owner@test.com'),
          throwsA(isA<AppException>().having((e) => e.message, 'message', contains('Could not reach the server'))));
    });

  });
}
