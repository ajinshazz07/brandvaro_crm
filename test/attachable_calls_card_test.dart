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
  Future<int> send(UploadJob job, String accessToken) async => 200;
}

class HandledQueue extends RecordingUploadQueue {
  Set<String> done = {};
  HandledQueue() : super(_NoSend(), userId: () => 'u', token: () => 't', autoTimer: false);
  @override
  Future<Set<String>> handled() async => done;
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
