import 'dart:convert';

import 'package:auto_lead_pro/core/utils/api_log_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  (ApiLogClient, List<String>) make(http.Response Function(http.Request) reply) {
    final lines = <String>[];
    final client = ApiLogClient(inner: MockClient((r) async => reply(r)), log: lines.add);
    return (client, lines);
  }

  test('logs request and response, and returns the body unchanged', () async {
    final (client, lines) = make((_) => http.Response('[{"name":"A"}]', 200,
        headers: {'content-type': 'application/json', 'content-range': '0-0/7'}));
    final res = await client.get(Uri.parse('https://x.supabase.co/rest/v1/leads?select=name'));
    expect(res.body, '[{"name":"A"}]');
    expect(res.headers['content-range'], '0-0/7');
    final out = lines.join('\n');
    expect(out, contains('GET /rest/v1/leads?select=name'));
    expect(out, contains('200'));
    expect(out, contains('"name": "A"'));
    expect(out, contains('0-0/7'));
  });

  test('never prints passwords, tokens or keys', () async {
    final (client, lines) = make((_) => http.Response(
        jsonEncode({'access_token': 'SECRET1', 'user': {'id': 'u1'}, 'nested': [{'refresh_token': 'SECRET2'}]}), 200,
        headers: {'content-type': 'application/json'}));
    final res = await client.post(Uri.parse('https://x.supabase.co/auth/v1/token?grant_type=password&token=SECRET3'),
        headers: {'apikey': 'SECRET4', 'authorization': 'Bearer SECRET5', 'content-type': 'application/json'},
        body: jsonEncode({'email': 'a@b.c', 'password': 'SECRET6'}));
    expect(jsonDecode(res.body)['access_token'], 'SECRET1'); // the app still gets it
    final out = lines.join('\n');
    expect(out, isNot(contains('SECRET')));
    expect(out, contains('grant_type=password'));
    expect(out, contains('u1'));
  });

  test('a token inside plain text is hidden too', () async {
    final (client, lines) = make((_) => http.Response('bad eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYSJ9.c2lnbmF0dXJl', 500,
        headers: {'content-type': 'text/plain'}));
    await client.get(Uri.parse('https://x.supabase.co/a'));
    expect(lines.join(), isNot(contains('eyJhbGci')));
  });

  test('error responses are logged', () async {
    final (client, lines) = make((_) => http.Response('{"msg":"Invalid login credentials"}', 400,
        headers: {'content-type': 'application/json'}));
    expect((await client.get(Uri.parse('https://x.supabase.co/a'))).statusCode, 400);
    expect(lines.join('\n'), allOf(contains('400'), contains('Invalid login credentials')));
  });

  test('network failures are logged and still thrown', () async {
    final lines = <String>[];
    final client = ApiLogClient(inner: MockClient((_) async => throw http.ClientException('offline')), log: lines.add);
    await expectLater(client.get(Uri.parse('https://x.supabase.co/a')), throwsA(isA<http.ClientException>()));
    expect(lines.join(), contains('offline'));
  });

  test('a broken logger cannot break the request', () async {
    final client = ApiLogClient(
        inner: MockClient((_) async => http.Response('{}', 200, headers: {'content-type': 'application/json'})),
        log: (_) => throw StateError('logger'));
    expect((await client.get(Uri.parse('https://x.supabase.co/a'))).body, '{}');
  });

  test('long responses are split, not cut', () async {
    final long = List.filled(3000, 'x').join();
    final (client, lines) = make((_) => http.Response(jsonEncode({'v': long}), 200, headers: {'content-type': 'application/json'}));
    await client.get(Uri.parse('https://x.supabase.co/a'));
    expect(lines.every((l) => l.length <= 900), isTrue);
    expect('x'.allMatches(lines.join()).length, greaterThanOrEqualTo(3000));
  });
}
