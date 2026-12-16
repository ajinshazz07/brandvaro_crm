import 'dart:io';

import 'package:auto_lead_pro/features/recordings/upload/attach_recording_sheet.dart';
import 'package:auto_lead_pro/features/recordings/upload/phone_audio.dart';
import 'package:auto_lead_pro/features/recordings/upload/upload_queue.dart';
import 'package:auto_lead_pro/features/recordings/upload/phone_check.dart';
import 'package:auto_lead_pro/features/recordings/upload/phone_check_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 12, 15, 6);

PhoneAudio rec(String name, {int hoursAgo = 2}) => PhoneAudio(
    uri: 'content://media/$name', name: name, relativePath: 'Recordings/Call/', sizeBytes: 1000, durationMs: 60000,
    addedMs: now.subtract(Duration(hours: hoursAgo)).millisecondsSinceEpoch);

class CheckFinder extends RecordingFinder {
  String phoneDialer = 'com.samsung.android.dialer';
  bool allow = true;
  bool broken = false;
  List<PhoneAudio> recentList = [];
  String? type = 'audio/mp4';
  Duration? askedBack;
  final typed = <String>[];
  CheckFinder() : super(permission: () async => true);

  @override
  Future<String> dialer() async => phoneDialer;
  @override
  Future<bool> ensurePermission() async {
    permissionDenied = !allow;
    return allow;
  }

  @override
  Future<List<PhoneAudio>> recent(Duration back) async {
    askedBack = back;
    return await ensurePermission() ? recentList : const [];
  }

  @override
  Future<String?> typeOf(PhoneAudio a) async {
    if (broken) throw const FileSystemException('copy failed');
    typed.add(a.name);
    return type;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CheckFinder f;
  setUp(() => f = CheckFinder());

  group('checkPhone', () {
    test('works: call recordings in the last 7 days in a format the CRM stores', () async {
      f.recentList = [rec('Call_b.m4a'), rec('Call_a.m4a', hoursAgo: 30)];
      final r = await checkPhone(f);
      expect((r.verdict, r.recentRecordings), (PhoneCheck.works, 2));
      expect(f.askedBack, const Duration(days: 7));
      expect(f.typed, ['Call_b.m4a'], reason: 'the newest recording decides the format');
    });

    test('wrong format: the newest recording is AMR or 3GP', () async {
      f.recentList = [rec('Call_b.amr')];
      f.type = null;
      expect((await checkPhone(f)).verdict, PhoneCheck.wrongFormat);
    });

    test('no recordings yet', () async {
      expect((await checkPhone(f)).verdict, PhoneCheck.noRecordingsYet);
    });

    test('no access to audio files', () async {
      f.allow = false;
      expect((await checkPhone(f)).verdict, PhoneCheck.noAccess);
    });

    test('the Google Phone app wins even when audio files exist', () async {
      f.phoneDialer = 'com.google.android.dialer';
      f.recentList = [rec('Call_b.m4a')];
      final r = await checkPhone(f);
      expect(r.verdict, PhoneCheck.googleDialer);
      expect(r.dialer, 'com.google.android.dialer');
    });
  });

  group('RecordingFinder.dialer', () {
    const channel = MethodChannel('com.brandvaro.app/call_recordings');
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    test('asks the app channel for the default Phone app', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        expect(c.method, 'phoneInfo');
        return {'dialer': 'com.google.android.dialer', 'maker': 'Google'};
      });
      expect(await RecordingFinder(permission: () async => true).dialer(), 'com.google.android.dialer');
    });

    test('an unknown answer is an empty name, never an error', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (c) async => throw PlatformException(code: 'x'));
      expect(await RecordingFinder(permission: () async => true).dialer(), '');
    });
  });

  group('PhoneCheckPage', () {
    Future<void> show(WidgetTester t) async {
      await t.pumpWidget(MaterialApp(home: PhoneCheckPage(finder: f)));
      await t.pumpAndSettle();
    }

    testWidgets('works', (t) async {
      f.recentList = [rec('Call_b.m4a'), rec('Call_a.m4a')];
      await show(t);
      expect(find.text('Call recordings on this phone can be attached. Found 2 in the last 7 days.'), findsOneWidget);
    });

    testWidgets('wrong format', (t) async {
      f.recentList = [rec('Call_b.amr')];
      f.type = null;
      await show(t);
      expect(
          find.text("This phone saves call recordings as AMR or 3GP, which the CRM can't store. "
              "If your Phone app's recording settings have M4A or MP3, choose it, make a test call, then check again."),
          findsOneWidget);
    });

    testWidgets('no recordings yet, and Check again runs the check again', (t) async {
      await show(t);
      expect(
          find.text('No call recordings found yet. Turn on automatic call recording in your Phone app '
              '(Settings → Record calls → all calls), make one test call, then check again.'),
          findsOneWidget);
      f.recentList = [rec('Call_b.m4a')];
      await t.tap(find.text('Check again'));
      await t.pumpAndSettle();
      expect(find.text('Call recordings on this phone can be attached. Found 1 in the last 7 days.'), findsOneWidget);
    });

    testWidgets('a failure while checking says so, instead of blaming the phone setup', (t) async {
      f.recentList = [rec('Call_b.m4a')];
      f.broken = true;
      await show(t);
      expect(find.text("Couldn't check this phone. Try again."), findsOneWidget);
      expect(find.text('Check again'), findsOneWidget);
    });

    testWidgets('Google Phone app', (t) async {
      f.phoneDialer = 'com.google.android.dialer';
      await show(t);
      expect(
          find.text("This phone uses the Google Phone app, which keeps call recordings private. "
              "They can't be attached from this phone. Ask your manager about a work phone."),
          findsOneWidget);
    });

    testWidgets('no access: Allow access asks, then checks again', (t) async {
      f.allow = false;
      await show(t);
      expect(find.text('The app needs access to audio files to find call recordings.'), findsOneWidget);
      f.allow = true;
      f.recentList = [rec('Call_b.m4a')];
      await t.tap(find.text('Allow access'));
      await t.pumpAndSettle();
      expect(find.text('Call recordings on this phone can be attached. Found 1 in the last 7 days.'), findsOneWidget);
    });
  });

  group('PhoneCheckTile', () {
    Future<void> host(WidgetTester t, TargetPlatform platform) async {
      final uploads = PhoneUploads(
          queue: RecordingUploadQueue(_NoSend(), userId: () => 'u', token: () => 't', autoTimer: false),
          finder: f,
          available: () async => true);
      await t.pumpWidget(RepositoryProvider.value(
          value: uploads, child: MaterialApp(home: Scaffold(body: PhoneCheckTile(platform: platform)))));
    }

    testWidgets('on Android it opens the check', (t) async {
      await host(t, TargetPlatform.android);
      await t.tap(find.text('Check call recording on this phone'));
      await t.pumpAndSettle();
      expect(find.byType(PhoneCheckPage), findsOneWidget);
    });

    testWidgets('hidden on iPhone (iPhones cannot read call recordings)', (t) async {
      await host(t, TargetPlatform.iOS);
      expect(find.text('Check call recording on this phone'), findsNothing);
    });
  });
}

class _NoSend implements RecordingUploader {
  @override
  Future<UploadResult> send(UploadJob job, String accessToken) async => const UploadResult(200);
}
