import 'dart:io';

import 'package:auto_lead_pro/features/recordings/upload/attach_recording_sheet.dart';
import 'package:auto_lead_pro/features/recordings/upload/phone_audio.dart';
import 'package:auto_lead_pro/features/recordings/upload/recording_uploads_page.dart';
import 'package:auto_lead_pro/features/recordings/upload/upload_queue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Up implements RecordingUploader {
  final answers = <int>[];
  int sent = 0;
  @override
  Future<UploadResult> send(UploadJob job, String accessToken) async {
    sent++;
    return UploadResult(answers.isEmpty ? 200 : answers.removeAt(0));
  }
}

void main() {
  late Up up;
  late RecordingUploadQueue queue;
  late Directory dir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    up = Up();
    queue = RecordingUploadQueue(up, userId: () => 'u', token: () => 't', autoTimer: false);
    dir = await Directory.systemTemp.createTemp('rup');
  });
  tearDown(() => dir.delete(recursive: true));

  var files = 0;
  Future<String> file() async {
    final f = File('${dir.path}/a${files++}.m4a');
    await f.writeAsBytes([0, 0, 0, 0x18, ...'ftypM4A '.codeUnits, ...List.filled(32, files)]); // different calls, different files
    return f.path;
  }

  Widget host(Widget child) => RepositoryProvider.value(
        value: PhoneUploads(queue: queue, finder: RecordingFinder(permission: () async => true), available: () async => true),
        child: MaterialApp(home: Scaffold(body: ListView(children: [child]))),
      );

  testWidgets('failed upload shows its attempt id', (t) async {
    await t.runAsync(() async {
      up.answers.add(403);
      await queue.addUpload('1a2b3c4d-0000-4000-8000-000000000009', await file());
      await queue.idle;
    });
    await t.runAsync(() async => t.pumpWidget(RepositoryProvider.value(
          value: PhoneUploads(queue: queue, finder: RecordingFinder(permission: () async => true), available: () async => true),
          child: MaterialApp(home: RecordingUploadsPage(queue: queue)),
        )));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.textContaining('call 1a2b3c4d'), findsOneWidget);
    expect(find.byTooltip('Copy test report'), findsOneWidget);
  });

  testWidgets('the More row is hidden when nothing is waiting or failed', (t) async {
    await t.runAsync(() async => t.pumpWidget(host(const RecordingUploadsTile())));
    await t.pumpAndSettle();
    expect(find.textContaining('Recording uploads'), findsNothing);
  });

  testWidgets('the More row counts waiting and failed uploads and opens the list', (t) async {
    await t.runAsync(() async {
      up.answers.addAll([0, 403]);
      await queue.addUpload('att1', await file());
      await queue.idle;
      await queue.addUpload('att2', await file());
      await queue.idle;
    });
    await t.runAsync(() async => t.pumpWidget(host(const RecordingUploadsTile())));
    await t.pumpAndSettle();
    expect(find.text('Recording uploads (2)'), findsOneWidget);

    await t.tap(find.text('Recording uploads (2)'));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
    expect(find.text('Waiting to send · will try again'), findsOneWidget);
    expect(find.text('This call belongs to someone else.'), findsOneWidget);

    await t.runAsync(() async {
      await t.tap(find.text('Send now'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await queue.idle;
    });
    await t.pumpAndSettle();
    expect(up.sent, 3, reason: 'sent again now, without waiting for the retry time');
    expect(find.text('Waiting to send · will try again'), findsNothing);

    await t.runAsync(() async {
      await t.tap(find.text('Dismiss'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    expect(find.text('This call belongs to someone else.'), findsNothing);
    expect(find.text('No recordings waiting.'), findsOneWidget);
  });
}
