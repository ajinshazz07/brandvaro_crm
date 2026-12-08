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
    final (client, lines) = make((_) => http.Response('[{"status":"Hot"}]', 200,
        headers: {'content-type': 'application/json', 'content-range': '0-0/7'}));
    final res = await client.get(Uri.parse('https://x.supabase.co/rest/v1/leads?select=status'));
    expect(res.body, '[{"status":"Hot"}]');
    expect(res.headers['content-range'], '0-0/7');
    final out = lines.join('\n');
    expect(out, contains('GET /rest/v1/leads?select=status'));
    expect(out, contains('200'));
    expect(out, contains('"status": "Hot"'));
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

  group('customer data is masked', () {
    Future<String> run(Object? body, {String url = 'https://x.supabase.co/rest/v1/leads', Object? send, String? type}) async {
      final (client, lines) = make((_) => http.Response(body is String ? body : jsonEncode(body), 200,
          headers: {'content-type': type ?? 'application/json'}));
      send == null ? await client.get(Uri.parse(url)) : await client.post(Uri.parse(url), body: jsonEncode(send));
      return lines.join('\n');
    }

    test('names, phones, email and free text, at any depth', () async {
      final out = await run({
        'lead': {'id': 'L1', 'name': 'ZZNAME', 'phone': '+917510788794', 'email': 'zz@mail.com', 'status': 'Hot', 'remarks': 'ZZREMARK', 'city': 'ZZCITY'},
        'rows': [{'text': 'ZZTEXT', 'description': 'ZZDESC', 'notes': 'ZZNOTE', 'final_remark': 'ZZFINAL', 'staff_name': 'ZZSTAFF', 'phone': 7510788794}],
        'raw_payload': {'anything': 'ZZRAW'}, 'lead_source_metadata': ['ZZMETA'],
      });
      for (final s in ['ZZ', '7510788794', 'zz@mail']) { expect(out, isNot(contains(s))); }
      expect(out, allOf(contains('"status": "Hot"'), contains('L1')));
    });

    test('request bodies too', () async {
      final out = await run({}, send: {'email': 'zz@mail.com', 'name': 'ZZ', 'phone': '7510788794', 'status': 'New'});
      for (final s in ['ZZ', 'zz@mail', '7510788794']) { expect(out, isNot(contains(s))); }
      expect(out, contains('New'));
    });

    test('search text and filters in the address', () async {
      final out = await run([], url: 'https://x.supabase.co/rest/v1/leads?or=(name.ilike.%25ZZNAME X%25,phone.ilike.%2575107%25,model.ilike.%25ZZ%25)&phone=ilike.%257510788794%25&email=eq.zz@mail.com&status=eq.Hot');
      for (final s in ['ZZ', '75107', 'zz@mail']) { expect(out, isNot(contains(s))); }
      expect(out, contains('status=eq.Hot'));
    });

    test('branch and client names stay readable', () async {
      expect(await run([{'name': 'North'}], url: 'https://x.supabase.co/rest/v1/branches?select=name'), contains('North'));
      expect(await run([{'name': 'ZZ'}], url: 'https://x.supabase.co/rest/v1/profiles?select=name'), isNot(contains('ZZ')));
    });

    test('loose phones, emails and database row dumps', () async {
      final out = await run({'code': '23502', 'message': 'null value', 'details': 'Failing row contains (a, ZZNAME, +91 75107 88794).', 'hint': 'Key (phone)=(7510788794) exists'});
      for (final s in ['ZZ', '88794', '7510788794']) { expect(out, isNot(contains(s))); }
      expect(out, contains('23502'));
      final text = await run('call +91-7510788794 or zz@mail.com', type: 'text/plain');
      expect(text, allOf(isNot(contains('88794')), isNot(contains('zz@mail'))));
    });

    test('ids, dates and counts are not damaged', () async {
      const id = '123e4567-e89b-12d3-a456-426614174000';
      final out = await run({'id': id, 'created_at': '2026-12-01T10:27:50.455369+00:00', 'total': 1234567890123});
      expect(out, allOf(contains(id), contains('2026-12-01T10:27:50.455369+00:00'), contains('1234567890123')));
    });

    test('network errors do not repeat the address', () async {
      final lines = <String>[];
      final client = ApiLogClient(
          inner: MockClient((r) async => throw http.ClientException('offline', r.url)), log: lines.add);
      await expectLater(client.get(Uri.parse('https://x.supabase.co/rest/v1/leads?phone=eq.7510788794')), throwsA(anything));
      expect(lines.join(), isNot(contains('7510788794')));
    });
  });
}
