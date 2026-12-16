import 'dart:io';

import 'package:auto_lead_pro/features/recordings/upload/attach_recording_sheet.dart';
import 'package:auto_lead_pro/features/recordings/upload/phone_audio.dart';
import 'package:auto_lead_pro/features/recordings/upload/upload_queue.dart';
import 'package:auto_lead_pro/models/call_recording.dart';
import 'package:auto_lead_pro/models/saved_call.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final tap = DateTime.utc(2026, 12, 15, 4, 30); // 10:00 IST
SavedCall saved([String outcome = 'Interested']) => SavedCall(
    attemptId: 'att1', leadId: 'L', phone: '9876543210', outcome: outcome, startedAt: tap, savedAt: tap.add(const Duration(minutes: 6)));

PhoneAudio clip(String name, {int minutes = 5, int seconds = 252}) => PhoneAudio(
    uri: 'content://media/$name', name: name, relativePath: 'Recordings/Call/', sizeBytes: 1000, durationMs: seconds * 1000,
    addedMs: tap.add(Duration(minutes: minutes)).millisecondsSinceEpoch);

class FakeFinder extends RecordingFinder {
  List<PhoneAudio> nearList = [];
  List<PhoneAudio> recentList = [];
  bool allow = true;
  final copied = <String>[];
  Duration? askedBack;
  String phoneDialer = 'com.samsung.android.dialer';
  FakeFinder() : super(permission: () async => true);

  @override
  Future<String> dialer() async => phoneDialer;

  @override
  Future<bool> ensurePermission() async {
    permissionDenied = !allow;
    return allow;
  }

  @override
  Future<List<PhoneAudio>> near(SavedCall call) async => await ensurePermission() ? nearList : const [];

  SavedCall? aroundCall;
  @override
  Future<List<PhoneAudio>> around(SavedCall call) async {
    aroundCall = call;
    return await ensurePermission() ? recentList : const [];
  }

  @override
  Future<List<PhoneAudio>> recent(Duration back) async {
    askedBack = back;
    return await ensurePermission() ? recentList : const [];
  }

  @override
  Future<String> copy(PhoneAudio a) async {
    copied.add(a.uri);
    return '/cache/${a.name}';
  }
}

class AmrFinder extends FakeFinder {
  final Directory dir;
  AmrFinder(this.dir);
  @override
  Future<String> copy(PhoneAudio a) async {
    final f = File('${dir.path}/${a.name}')..writeAsBytesSync([...'#!AMR\n'.codeUnits, ...List.filled(64, 0)]);
    return f.path;
  }
}

class _NoSend implements RecordingUploader {
  @override
  Future<UploadResult> send(UploadJob job, String accessToken) async => const UploadResult(200);
}

class FakeQueue extends RecordingUploadQueue {
  final added = <String>[];
  FakeQueue() : super(_NoSend(), userId: () => 'u', token: () => 't', autoTimer: false);
  @override
  Future<void> addUpload(String attemptId, String path, {int? durationSeconds, DateTime? callSavedAt}) async =>
      added.add('upload $attemptId $path $durationSeconds');
}

void main() {
  late FakeFinder finder;
  late FakeQueue queue;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    finder = FakeFinder();
    queue = FakeQueue();
  });

  Future<void> open(WidgetTester t, [SavedCall? call]) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAttachRecording(context, call: call ?? saved(), finder: finder, queue: queue),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  testWidgets('shows the consent text and the best recording with its time and length', (t) async {
    finder.nearList = [clip('Call_9876543210.m4a')];
    await open(t);
    expect(find.text('The phone\'s recording of this call will be uploaded to the CRM. Only managers in your dealership can play it.'),
        findsOneWidget);
    expect(find.textContaining(istTime(tap.add(const Duration(minutes: 5)))), findsOneWidget);
    expect(find.textContaining('4 min 12 s'), findsOneWidget);
    expect(find.text('Upload'), findsOneWidget);
    expect(find.text('Choose another'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets('Upload copies the file, queues it for this call and closes', (t) async {
    finder.nearList = [clip('Call_a.m4a')];
    await open(t);
    await t.tap(find.text('Upload'));
    await t.pumpAndSettle();
    expect(finder.copied, ['content://media/Call_a.m4a']);
    expect(queue.added, ['upload att1 /cache/Call_a.m4a 252']);
    expect(find.text('Upload'), findsNothing);
    expect(find.text('Uploading the recording…'), findsOneWidget);
  });

  testWidgets("Choose another lists this call's recordings (not the last 24 hours) and uploads the one picked", (t) async {
    finder.nearList = [clip('Call_a.m4a')];
    finder.recentList = [clip('Call_b.m4a', minutes: -60), clip('Call_c.m4a', minutes: -120)];
    await open(t);
    await t.tap(find.text('Choose another'));
    await t.pumpAndSettle();
    expect(finder.aroundCall?.attemptId, 'att1');
    expect(finder.askedBack, isNull);
    await t.tap(find.text('Call_c.m4a'));
    await t.pumpAndSettle();
    expect(queue.added, ['upload att1 /cache/Call_c.m4a 252']);
  });

  testWidgets('Skip sends nothing and closes (the call shows Missing by itself)', (t) async {
    finder.nearList = [clip('Call_a.m4a')];
    await open(t);
    await t.tap(find.text('Skip'));
    await t.pumpAndSettle();
    expect(queue.added, isEmpty);
    expect(await queue.pending(), isEmpty);
    expect(find.text('Skip'), findsNothing);
  });

  testWidgets('a recording over 25 MB: Upload explains the limit, nothing is copied or queued', (t) async {
    finder.nearList = [
      PhoneAudio(
          uri: 'content://media/big', name: 'Call_big.m4a', relativePath: 'Recordings/Call/', sizeBytes: 26 * 1024 * 1024,
          durationMs: 3600000, addedMs: tap.add(const Duration(minutes: 5)).millisecondsSinceEpoch)
    ];
    await open(t);
    await t.tap(find.text('Upload'));
    await t.pumpAndSettle();
    expect(find.text('This recording is larger than 25 MB.'), findsOneWidget);
    expect(finder.copied, isEmpty);
    expect(queue.added, isEmpty);
  });

  testWidgets('an AMR recording with the real queue: the format message, the sheet stays open, nothing queued', (t) async {
    final dir = Directory.systemTemp.createTempSync('amr');
    final real = RecordingUploadQueue(_NoSend(), userId: () => 'u', token: () => 't', autoTimer: false);
    final amr = AmrFinder(dir)..nearList = [clip('Call_a.amr')];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showAttachRecording(context, call: saved(), finder: amr, queue: real),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.text('Upload'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect(find.text(amrMessage), findsOneWidget);
    expect(find.text('Upload'), findsOneWidget, reason: 'still open: staff can choose another');
    expect(await t.runAsync(real.pending), isEmpty);
  });

  testWidgets('nothing found: Look again finds a recording that appeared later', (t) async {
    await open(t);
    expect(find.text('Upload'), findsNothing);
    finder.nearList = [clip('Call_late.m4a')];
    await t.tap(find.text('Look again'));
    await t.pumpAndSettle();
    expect(find.text('Call_late.m4a'), findsOneWidget);
    expect(find.text('Upload'), findsOneWidget);
    expect(find.text('Look again'), findsNothing);
  });

  testWidgets('nothing found on a Google Phone app phone: says it cannot be attached from this phone', (t) async {
    finder.phoneDialer = 'com.google.android.dialer';
    await open(t);
    expect(
        find.text("This phone uses the Google Phone app, which keeps call recordings private. "
            "They can't be attached from this phone. Ask your manager about a work phone."),
        findsOneWidget);
    expect(find.text('No call recording found on this phone. Is call recording turned on in your Phone app?'), findsNothing);
  });

  testWidgets('nothing found: explains, and offers Choose another and Skip', (t) async {
    await open(t);
    expect(find.text('No call recording found on this phone. Is call recording turned on in your Phone app?'), findsOneWidget);
    expect(find.text('Upload'), findsNothing);
    expect(find.text('Choose another'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets('permission denied: explains, Allow access asks again, Skip still works', (t) async {
    finder.allow = false;
    finder.nearList = [clip('Call_a.m4a')];
    await open(t);
    expect(find.textContaining('needs access to audio files'), findsOneWidget);
    finder.allow = true;
    await t.tap(find.text('Allow access'));
    await t.pumpAndSettle();
    expect(find.text('Upload'), findsOneWidget);
    finder.allow = false;
    await t.tap(find.text('Skip'));
    await t.pumpAndSettle();
    expect(queue.added, isEmpty);
    expect(find.text('Skip'), findsNothing);
  });

  group('shouldOfferAttach', () {
    Future<bool> yes() async => true;
    Future<bool> no() async => false;
    test('answered call on Android with the server ready: offered', () async {
      expect(await shouldOfferAttach(saved(), platform: TargetPlatform.android, available: yes), isTrue);
    });
    test('unanswered outcome: not offered', () async {
      expect(await shouldOfferAttach(saved('Busy'), platform: TargetPlatform.android, available: yes), isFalse);
    });
    test('iOS: not offered', () async {
      expect(await shouldOfferAttach(saved(), platform: TargetPlatform.iOS, available: yes), isFalse);
    });
    test('server function not deployed: not offered', () async {
      expect(await shouldOfferAttach(saved(), platform: TargetPlatform.android, available: no), isFalse);
    });
    test('no call: not offered', () async {
      expect(await shouldOfferAttach(null, platform: TargetPlatform.android, available: yes), isFalse);
    });
  });

  group('offerRecordingAfterSave', () {
    Future<void> run(WidgetTester t, {SavedCall? before, SavedCall? after, bool provide = true, bool ready = true}) async {
      final button = Builder(
        builder: (context) => TextButton(
          onPressed: () => offerRecordingAfterSave(context, before: before, after: after, platform: TargetPlatform.android),
          child: const Text('saved'),
        ),
      );
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: provide
              ? RepositoryProvider.value(
                  value: PhoneUploads(queue: queue, finder: finder, available: () async => ready),
                  child: button,
                )
              : button,
        ),
      ));
      await t.tap(find.text('saved'));
      await t.pumpAndSettle();
    }

    testWidgets('a newly saved answered call opens the sheet', (t) async {
      await run(t, after: saved());
      expect(find.text(recordingConsentText), findsOneWidget);
    });

    testWidgets('no new save (sheet cancelled or failed): nothing opens', (t) async {
      final s = saved();
      await run(t, before: s, after: s);
      expect(find.text(recordingConsentText), findsNothing);
    });

    testWidgets('an app call (recorded by the call server): nothing opens', (t) async {
      final s = saved();
      await run(t,
          after: SavedCall(
              attemptId: s.attemptId, leadId: s.leadId, phone: s.phone, outcome: s.outcome, startedAt: s.startedAt, savedAt: s.savedAt, viaApp: true));
      expect(find.text(recordingConsentText), findsNothing);
    });

    testWidgets('server not ready: nothing opens', (t) async {
      await run(t, after: saved(), ready: false);
      expect(find.text(recordingConsentText), findsNothing);
    });

    testWidgets('screens without phone uploads (tests, other hosts): nothing opens, no error', (t) async {
      await run(t, after: saved(), provide: false);
      expect(find.text(recordingConsentText), findsNothing);
      expect(t.takeException(), isNull);
    });
  });
}
