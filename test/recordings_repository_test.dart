import 'dart:convert';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/core/utils/api_log_client.dart';
import 'package:auto_lead_pro/models/call_recording.dart';
import 'package:auto_lead_pro/repositories/recordings_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class Mem extends GotrueAsyncStorage {
  const Mem();
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> setItem({required String key, required String value}) async {}
  @override
  Future<void> removeItem({required String key}) async {}
}

late List<http.Request> seen;
late http.Response Function(http.Request) reply;

http.Response json(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

final filters = RecordingFilters(from: DateTime(2026, 12, 1), to: DateTime(2026, 12, 14));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repo = RecordingsRepository();

  setUpAll(() async {
    await Supabase.initialize(
        url: 'https://x.supabase.co',
        publishableKey: 'k',
        httpClient: MockClient((r) async {
          seen.add(r);
          final res = reply(r);
          return http.Response(res.body, res.statusCode, headers: res.headers, request: r);
        }),
        authOptions: const FlutterAuthClientOptions(localStorage: EmptyLocalStorage(), pkceAsyncStorage: Mem(), detectSessionInUri: false));
  });

  setUp(() {
    seen = [];
    reply = (_) => json([]);
  });

  test('list calls list_call_recordings with the page parameters', () async {
    reply = (_) => json([
          for (var i = 0; i < 26; i++) {'id': 'l$i', 'call_status': 'answered', 'recording_status': 'available', 'recording_id': 'r$i'}
        ]);
    final page = await repo.list(filters, 1);
    expect(seen.single.url.path, '/rest/v1/rpc/list_call_recordings');
    final body = jsonDecode(seen.single.body) as Map;
    expect(body['_limit'], 26);
    expect(body['_offset'], 25);
    expect(body['_from'], '2026-12-01T00:00:00+05:30');
    expect(page.items, hasLength(25));
    expect(page.hasNext, isTrue);
  });

  test('summary calls call_recording_summary without paging', () async {
    reply = (_) => json({'total_calls': 3, 'total_duration_seconds': 90});
    final s = await repo.summary(filters);
    expect(seen.single.url.path, '/rest/v1/rpc/call_recording_summary');
    expect((jsonDecode(seen.single.body) as Map).containsKey('_limit'), isFalse);
    expect(s.total, 3);
  });

  test('summary without totals is an error, not zeros', () async {
    reply = (_) => json({'something': 'else'});
    await expectLater(repo.summary(filters), throwsA(isA<AppException>()));
  });

  test('filter choices come from call_recording_filter_options for the dates', () async {
    reply = (_) => json({
          'clients': [
            {'id': 'c1', 'name': 'D'}
          ],
          'telecallers': []
        });
    final o = await repo.filterOptions(filters.from, filters.to);
    expect(seen.single.url.path, '/rest/v1/rpc/call_recording_filter_options');
    expect((jsonDecode(seen.single.body) as Map).keys.toSet(), {'_from', '_to'});
    expect(o.clients.single.id, 'c1');
  });

  group('playUrl', () {
    test('asks get-recording-url with the recording id and returns the signed link', () async {
      reply = (_) => json({'url': 'https://x.supabase.co/storage/v1/object/sign/rec/a.ogg?token=t'});
      final url = await repo.playUrl('rec-1');
      expect(seen.single.url.path, '/functions/v1/get-recording-url');
      expect(jsonDecode(seen.single.body), {'recording_id': 'rec-1'});
      expect(url.scheme, 'https');
    });

    for (final (status, message) in [
      (401, 'Please sign in again.'),
      (404, "This recording isn't available."),
      (409, 'The recording is still being processed.'),
      (503, "Couldn't load the recording. Try again."),
    ]) {
      test('$status shows "$message"', () async {
        reply = (_) => json({'error': 'x'}, status);
        await expectLater(repo.playUrl('rec-1'), throwsA(isA<AppException>().having((e) => e.message, 'message', message)));
      });
    }

    test('a link that is not https is refused', () async {
      reply = (_) => json({'url': 'http://example.com/a.ogg'});
      await expectLater(repo.playUrl('rec-1'), throwsA(isA<AppException>()));
    });
  });

  test('debug logs never print a playback link or call passes', () async {
    final lines = <String>[];
    final client = ApiLogClient(
        inner: MockClient((_) async => json({'url': 'https://x.supabase.co/storage/v1/object/sign/rec/a.ogg?sig=PLAINSECRET'})),
        log: lines.add);
    await client.post(Uri.parse('https://x.supabase.co/functions/v1/get-recording-url'), body: '{"recording_id":"r"}');
    final client2 = ApiLogClient(
        inner: MockClient((_) async => json({'staff_token': 'PLAINSECRET2', 'customer_token': 'PLAINSECRET3', 'url': 'wss://calls'})),
        log: lines.add);
    await client2.post(Uri.parse('https://x.supabase.co/functions/v1/livekit-call'), body: '{"action":"start"}');
    final out = lines.join('\n');
    expect(out, isNot(contains('PLAINSECRET')));
    expect(out, contains('get-recording-url'));
  });
}
