import 'dart:io';

import 'package:auto_lead_pro/features/recordings/upload/phone_check.dart';
import 'package:auto_lead_pro/features/recordings/upload/test_report.dart';
import 'package:auto_lead_pro/features/recordings/upload/upload_queue.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Up implements RecordingUploader {
  final answers = <int>[];
  @override
  Future<UploadResult> send(UploadJob job, String accessToken) async => UploadResult(answers.isEmpty ? 200 : answers.removeAt(0));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Up up;
  late RecordingUploadQueue queue;
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    up = _Up();
    queue = RecordingUploadQueue(up, userId: () => 'u', token: () => 'eyJsecret.token', autoTimer: false);
    dir = await Directory.systemTemp.createTemp('report');
  });
  tearDown(() => dir.delete(recursive: true));

  Future<String> m4a(String name, int bytes) async {
    final f = File('${dir.path}/$name');
    const head = [0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 0x4d, 0x34, 0x41, 0x20];
    await f.writeAsBytes([...head, ...List.filled(bytes - head.length, 7)]);
    return f.path;
  }

  Future<Map<String, dynamic>> phone() async => {
        'maker': 'samsung',
        'model': 'SM-A155F',
        'android': '15',
        'sdk': 35,
        'dialer': 'com.samsung.android.dialer',
        'dialerVersion': '15.1.02',
      };

  test('report lists phone, dialer, app version and each upload with format and size', () async {
    up.answers.addAll([0, 400]);
    await queue.addUpload('aaaa1111-0000-4000-8000-000000000001', await m4a('one.m4a', 2 * 1024 * 1024));
    await queue.idle;
    await queue.addUpload('bbbb2222-0000-4000-8000-000000000002', await m4a('two.m4a', 1024 * 1024 + 1));
    await queue.idle;
    final r = await buildTestReport(
      queue: queue,
      appVersion: '1.0.0 (build 7)',
      phoneInfo: phone,
      check: () async => const PhoneCheckResult(PhoneCheck.works, recentRecordings: 3),
    );
    expect(r, contains('App: 1.0.0 (build 7)'));
    expect(r, contains('Phone: samsung SM-A155F, Android 15 (SDK 35)'));
    expect(r, contains('Dialer: com.samsung.android.dialer 15.1.02'));
    expect(r, contains('Phone check: Call recordings on this phone can be attached. Found 3 in the last 7 days.'));
    expect(r, contains('Uploads: 1 waiting, 1 failed'));
    expect(r, contains('- call aaaa1111: M4A 2.0 MB, waiting'));
    expect(r, contains('- call bbbb2222: 1.0 MB, failed: The CRM cannot store this file.'));
    expect(r, contains('Staff voice clear: ____'));
  });

  test('report never contains tokens, emails, phone numbers or lead names', () async {
    up.answers.add(0);
    await queue.addUpload('cccc3333-0000-4000-8000-000000000003', await m4a('Test Lead 9876543210 x@y.com.m4a', 2000));
    await queue.idle;
    final r = await buildTestReport(queue: queue, appVersion: '1.0.0', phoneInfo: phone);
    for (final secret in ['eyJ', '@', '9876543210', 'Test Lead']) {
      expect(r, isNot(contains(secret)), reason: secret);
    }
  });

  test('report fields are unknown when the channel fails', () async {
    final r = await buildTestReport(
      queue: queue,
      appVersion: '1.0.0',
      phoneInfo: () async => throw MissingPluginException(),
      check: () async => throw MissingPluginException(),
    );
    expect(r, contains('Phone: unknown'));
    expect(r, contains('Dialer: unknown'));
    expect(r, contains('Phone check: unknown'));
    expect(r, contains('Uploads: 0 waiting, 0 failed'));
  });
}
