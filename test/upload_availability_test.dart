import 'package:auto_lead_pro/features/recordings/upload/upload_availability.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late List<http.Request> asked;
  late int status;
  late DateTime clock;
  bool fail = false;

  UploadAvailability make() => UploadAvailability(
        baseUrl: 'https://x.supabase.co',
        apiKey: 'k',
        now: () => clock,
        client: MockClient((r) async {
          asked.add(r);
          if (fail) throw http.ClientException('offline');
          return http.Response('', status, request: r);
        }),
      );

  setUp(() {
    asked = [];
    status = 204;
    clock = DateTime(2026, 12, 15, 10);
    fail = false;
  });

  test('deployed (204): offered, and asked once per hour', () async {
    final a = make();
    expect(await a.available(), isTrue);
    expect(asked.single.method, 'OPTIONS');
    expect(asked.single.url.path, '/functions/v1/upload-call-recording');
    expect(await a.available(), isTrue);
    expect(asked, hasLength(1));
    clock = clock.add(const Duration(minutes: 61));
    await a.available();
    expect(asked, hasLength(2));
  });

  test('not deployed yet (404): not offered', () async {
    status = 404;
    expect(await make().available(), isFalse);
  });

  test('deployed behind sign-in checks (401): offered', () async {
    status = 401;
    expect(await make().available(), isTrue);
  });

  test('no network: not offered, and asked again next time', () async {
    fail = true;
    final a = make();
    expect(await a.available(), isFalse);
    fail = false;
    expect(await a.available(), isTrue);
    expect(asked, hasLength(2));
  });

  test('server error: not offered, asked again next time', () async {
    status = 503;
    final a = make();
    expect(await a.available(), isFalse);
    status = 204;
    expect(await a.available(), isTrue);
  });
}
