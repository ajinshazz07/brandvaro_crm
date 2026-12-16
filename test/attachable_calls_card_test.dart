import 'dart:io';

import 'package:auto_lead_pro/features/recordings/upload/attach_recording_sheet.dart';
import 'package:auto_lead_pro/features/recordings/upload/attachable_calls_card.dart';
import 'package:auto_lead_pro/features/recordings/upload/phone_audio.dart';
import 'package:auto_lead_pro/features/recordings/upload/upload_queue.dart';
import 'package:auto_lead_pro/models/saved_call.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

final tap = DateTime.utc(2026, 12, 15, 4, 30);
SavedCall call(String id, [String outcome = 'Interested']) => SavedCall(
    attemptId: id, leadId: 'L', phone: '9876543210', outcome: outcome, startedAt: tap, savedAt: tap.add(const Duration(minutes: 6)));

class _NoSend implements RecordingUploader {
  @override
  Future<UploadResult> send(UploadJob job, String accessToken) async => const UploadResult(200);
}

class HandledQueue extends RecordingUploadQueue {
  Set<String> done = {};
  HandledQueue() : super(_NoSend(), userId: () => 'u', token: () => 't', autoTimer: false);
  @override
  Future<Set<String>> handled() async => done;
}

class Answer409 implements RecordingUploader {
  @override
  Future<UploadResult> send(UploadJob job, String accessToken) async => const UploadResult(409);
}

class OneFile extends RecordingFinder {
  final Directory dir;
  OneFile(this.dir) : super(permission: () async => true);
  @override
  Future<String> dialer() async => '';
  @override
  Future<List<PhoneAudio>> near(SavedCall call) async => [
        PhoneAudio(
            uri: 'content://media/1', name: 'Call_1.m4a', relativePath: 'Recordings/Call/', sizeBytes: 64, durationMs: 60000,
            addedMs: call.startedAt.add(const Duration(minutes: 2)).millisecondsSinceEpoch)
      ];
  @override
  Future<String> copy(PhoneAudio a) async =>
      (File('${dir.path}/c.m4a')..writeAsBytesSync([0, 0, 0, 0x18, ...'ftypM4A '.codeUnits, ...List.filled(52, 1)])).path;
}

class NoFiles extends RecordingFinder {
  NoFiles() : super(permission: () async => true);
  @override
  Future<String> dialer() async => '';
  @override
  Future<List<PhoneAudio>> near(SavedCall call) async => const [];
}

void main() {
  late HandledQueue queue;
  late List<SavedCall> server;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    queue = HandledQueue();
    server = [call('a1'), call('a2', 'Call Back')];
  });

  Future<void> show(WidgetTester t, {TargetPlatform platform = TargetPlatform.android}) async {
    await t.pumpWidget(RepositoryProvider.value(
      value: PhoneUploads(queue: queue, finder: NoFiles(), available: () async => true),
      child: MaterialApp(
          home: Scaffold(body: AttachableCallsCard(load: () async => server, platform: platform))),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('lists calls without a recording, each with Add recording', (t) async {
    await show(t);
    expect(find.text('Calls without a recording'), findsOneWidget);
    expect(find.text('Add recording'), findsNWidgets(2));
    expect(find.textContaining('Call Back'), findsOneWidget);
  });

  testWidgets('leaves out calls already uploaded, waiting, or that already have one', (t) async {
    queue.done = {'a1'};
    await show(t);
    expect(find.text('Add recording'), findsOneWidget);
    expect(find.textContaining('Interested'), findsNothing);
  });

  testWidgets('an upload started elsewhere (the sheet after saving) removes the call at once', (t) async {
    await show(t);
    expect(find.text('Add recording'), findsNWidgets(2));
    queue.done = {'a1'};
    queue.states.value = {'a1': const UploadState(UploadPhase.queued)};
    await t.pumpAndSettle();
    expect(find.text('Add recording'), findsOneWidget);
  });

  testWidgets('with the real queue: the CRM says the call already has one, and its button goes away', (t) async {
    final real = RecordingUploadQueue(Answer409(), userId: () => 'u', token: () => 't', autoTimer: false);
    await t.pumpWidget(RepositoryProvider.value(
      value: PhoneUploads(queue: real, finder: OneFile(Directory.systemTemp.createTempSync('c')), available: () async => true),
      child: MaterialApp(home: Scaffold(body: AttachableCallsCard(load: () async => server, platform: TargetPlatform.android))),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('Add recording'), findsNWidgets(2));
    await t.tap(find.text('Add recording').first);
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.text('Upload'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await real.idle;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pumpAndSettle();
    expect((await t.runAsync(real.failed))!.single.lastError, alreadyHasRecording);
    expect(find.text('Add recording'), findsOneWidget);
  });

  testWidgets('nothing to attach: the card is hidden', (t) async {
    server = [];
    await show(t);
    expect(find.text('Calls without a recording'), findsNothing);
  });

  testWidgets('Add recording opens the attach sheet for that call', (t) async {
    await show(t);
    await t.tap(find.text('Add recording').first);
    await t.pumpAndSettle();
    expect(find.byType(AttachRecordingSheet), findsOneWidget);
  });

  testWidgets('hidden on iPhone', (t) async {
    await show(t, platform: TargetPlatform.iOS);
    expect(find.text('Calls without a recording'), findsNothing);
  });
}
