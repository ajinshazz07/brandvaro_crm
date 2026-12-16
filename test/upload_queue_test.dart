import 'dart:async';
import 'dart:io';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/features/recordings/upload/phone_audio.dart';
import 'package:auto_lead_pro/features/recordings/upload/upload_queue.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeUploader implements RecordingUploader {
  final sent = <UploadJob>[];
  /// HTTP statuses (int) or full answers (UploadResult), in order.
  final answers = <Object>[];
  Completer<void>? gate;
  @override
  Future<UploadResult> send(UploadJob job, String accessToken) async {
    sent.add(job);
    await gate?.future;
    if (answers.isEmpty) return const UploadResult(200);
    final a = answers.removeAt(0);
    return a is UploadResult ? a : UploadResult(a as int);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeUploader up;
  late DateTime clock;
  late Directory dir;
  String? user = 'u1';

  RecordingUploadQueue make() => RecordingUploadQueue(up, now: () => clock, userId: () => user, token: () => user == null ? null : 'tok', autoTimer: false);

  Future<String> file(String name, [int bytes = 1000]) async {
    final f = File('${dir.path}/$name');
    // A real M4A header, so the format check accepts it.
    const head = [0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 0x4d, 0x34, 0x41, 0x20];
    await f.writeAsBytes([...head, ...List.filled(bytes - head.length, 7)]);
    return f.path;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    up = FakeUploader();
    clock = DateTime(2026, 12, 15, 10);
    user = 'u1';
    dir = await Directory.systemTemp.createTemp('uploads');
  });
  tearDown(() async => dir.delete(recursive: true));

  test('adding returns once queued, without waiting for the network', () async {
    up.gate = Completer();
    final q = make();
    await q.addUpload('att9', await file('a.m4a'));
    expect((await q.pending()).single.attemptId, 'att9');
    up.gate!.complete();
    await q.idle;
    expect(await q.pending(), isEmpty);
  });

  test('an upload is hashed, sent with the attempt id, then its cached file is deleted', () async {
    final q = make();
    final path = await file('a.m4a');
    await q.addUpload('att1', path, durationSeconds: 61); await RecordingUploadQueue.active!.idle;
    expect(up.sent.single.attemptId, 'att1');
    expect(up.sent.single.kind, 'upload');
    expect(up.sent.single.sha256, hasLength(64));
    expect(up.sent.single.durationSeconds, 61);
    expect(File(path).existsSync(), isFalse);
    expect(q.states.value['att1']!.phase, UploadPhase.done);
    expect(await make().pending(), isEmpty);
  });

  group('one recording for one call', () {
    const msg = 'This recording is already attached to another call.';
    Future<String> same(String name) async {
      final f = File('${dir.path}/$name');
      await f.writeAsBytes([0, 0, 0, 0x18, ...'ftypM4A '.codeUnits, ...List.filled(100, 5)]);
      return f.path;
    }

    test('the same file for a second call is refused, even after an app restart', () async {
      await make().addUpload('att1', await same('a.m4a'));
      await RecordingUploadQueue.active!.idle;
      final restarted = make();
      final second = await same('b.m4a');
      await expectLater(restarted.addUpload('att2', second), throwsA(isA<AppException>().having((e) => e.message, 'm', msg)));
      expect(File(second).existsSync(), isFalse, reason: 'the cache copy is deleted');
      expect(up.sent.map((j) => j.attemptId), ['att1']);
    });

    test('the same file still waiting in the queue for another call is refused', () async {
      up.answers.add(0); // offline: att1 stays queued
      final q = make();
      await q.addUpload('att1', await same('a.m4a'));
      await q.idle;
      await expectLater(q.addUpload('att2', await same('b.m4a')), throwsA(isA<AppException>().having((e) => e.message, 'm', msg)));
    });

    test('the same file for the same call again is allowed', () async {
      final q = make();
      await q.addUpload('att1', await same('a.m4a'));
      await q.idle;
      await q.addUpload('att1', await same('b.m4a'));
      await q.idle;
      expect(up.sent.map((j) => j.attemptId), ['att1', 'att1']);
    });

    test("another person's uploads don't count", () async {
      await make().addUpload('att1', await same('a.m4a'));
      await RecordingUploadQueue.active!.idle;
      user = 'u2';
      await make().addUpload('att2', await same('b.m4a'));
      await RecordingUploadQueue.active!.idle;
      expect(up.sent.map((j) => j.attemptId), ['att1', 'att2']);
    });

    test('a file uploaded more than 7 days ago is forgotten', () async {
      await make().addUpload('att1', await same('a.m4a'));
      await RecordingUploadQueue.active!.idle;
      clock = clock.add(const Duration(days: 8));
      await make().addUpload('att2', await same('b.m4a'));
      await RecordingUploadQueue.active!.idle;
      expect(up.sent.map((j) => j.attemptId), ['att1', 'att2']);
    });

    test('sign-out forgets the uploaded files too', () async {
      await make().addUpload('att1', await same('a.m4a'));
      await RecordingUploadQueue.active!.idle;
      await RecordingUploadQueue.clearStored();
      await make().addUpload('att2', await same('b.m4a'));
      await RecordingUploadQueue.active!.idle;
      expect(up.sent.map((j) => j.attemptId), ['att1', 'att2']);
    });
  });

  test('handled calls: waiting, uploaded, or the CRM says it already has one; not other refusals or other people', () async {
    final q = make();
    up.answers.addAll([0, 201, 409, 400]);
    await q.addUpload('waiting', await file('w.m4a', 1001));
    await q.idle;
    await q.addUpload('uploaded', await file('u.m4a', 1002));
    await q.idle;
    await q.addUpload('has-one', await file('h.m4a', 1003));
    await q.idle;
    await q.addUpload('refused', await file('r.m4a', 1004));
    await q.idle;
    expect(await q.handled(), {'waiting', 'uploaded', 'has-one'});
    user = 'u2';
    expect(await make().handled(), isEmpty);
  });

  test('409: the message says the call already has a recording', () async {
    up.answers.add(409);
    final q = make();
    await q.addUpload('att1', await file('a.m4a'));
    await q.idle;
    expect((await q.failed()).single.lastError, 'This call already has a recording.');
  });

  test('queue changes made at the same moment never undo each other', () async {
    up.answers.addAll([403, 403]);
    final q = make();
    await q.addUpload('att1', await file('a.m4a', 1001));
    await q.idle;
    await q.addUpload('att2', await file('b.m4a', 1002));
    await q.idle;
    expect(await q.failed(), hasLength(2));
    await Future.wait([q.dismiss('att1'), q.dismiss('att2')]);
    expect(await q.failed(), isEmpty);
  });

  test('skip jobs stored by an earlier version are dropped (the CRM has no skip)', () async {
    SharedPreferences.setMockInitialValues({
      'recording_uploads':
          '[{"userId":"u1","attemptId":"old","kind":"skip","createdAt":${clock.millisecondsSinceEpoch},"nextAt":${clock.millisecondsSinceEpoch}}]'
    });
    final q = make();
    await q.process();
    await q.idle;
    expect(up.sent, isEmpty);
    expect(await q.pending(), isEmpty);
  });

  test('an AMR recording is refused when added: message, nothing queued, cache copy deleted', () async {
    final q = make();
    final f = File('${dir.path}/call.amr')..writeAsBytesSync([...'#!AMR\n'.codeUnits, ...List.filled(64, 0)]);
    await expectLater(q.addUpload('att1', f.path),
        throwsA(isA<AppException>().having((e) => e.message, 'message', amrMessage)));
    expect(await q.pending(), isEmpty);
    expect(up.sent, isEmpty);
    expect(f.existsSync(), isFalse);
  });

  group('HttpRecordingUploader', () {
    late List<http.BaseRequest> requests;
    late List<String> bodies;
    var answer = http.Response('{}', 201);
    HttpRecordingUploader uploader() => HttpRecordingUploader(
        baseUrl: 'https://crm.test',
        apiKey: 'k',
        client: MockClient((r) async {
          requests.add(r);
          bodies.add(String.fromCharCodes(r.bodyBytes));
          return answer;
        }));
    UploadJob job(String path) =>
        UploadJob(userId: 'u1', attemptId: 'att1', kind: 'upload', path: path, sha256: 'x', durationSeconds: 61, createdAt: clock, nextAt: clock);
    setUp(() {
      requests = [];
      bodies = [];
      answer = http.Response('{}', 201);
    });

    test('labels the file part with its audio type (the CRM refuses unlabelled files)', () async {
      expect((await uploader().send(job(await file('call.m4a')), 'tok')).status, 201);
      expect(bodies.single, contains('content-type: audio/mp4'));
    });

    test('sends only the fields the CRM reads: call_attempt_id, duration_seconds and file', () async {
      await uploader().send(job(await file('call.m4a')), 'tok');
      final names = RegExp(r'\bname="([^"]+)"').allMatches(bodies.single).map((m) => m.group(1)).toList();
      expect(names, ['call_attempt_id', 'duration_seconds', 'file']);
    });

    test('a format the CRM cannot store is refused on the phone, nothing is sent', () async {
      final f = File('${dir.path}/call.amr')..writeAsBytesSync([...'#!AMR\n'.codeUnits, ...List.filled(64, 0)]);
      expect((await uploader().send(job(f.path), 'tok')).status, 400);
      expect(requests, isEmpty);
    });

    test('409 with retry:true (result not saved yet) is tried again; a plain 409 is final', () async {
      answer = http.Response('{"error":"not saved yet","retry":true}', 409);
      expect((await uploader().send(job(await file('a.m4a')), 'tok')).status, 503);
      answer = http.Response('{"error":"already has a recording"}', 409);
      final r = await uploader().send(job(await file('b.m4a')), 'tok');
      expect(r.status, 409);
      expect(r.expired, isFalse);
    });

    test('HttpRecordingUploader reads message and expiry from a 409 body', () async {
      answer = http.Response('{"retry":false,"message":"Recording window expired"}', 409);
      final r = await uploader().send(job(await file('a.m4a')), 'tok');
      expect(r.status, 409);
      expect(r.message, 'Recording window expired');
      expect(r.expired, isTrue);
    });

    test('a 409 body with code window_expired is expired; plain text is not', () async {
      answer = http.Response('{"code":"window_expired","error":"Too late"}', 409);
      expect((await uploader().send(job(await file('a.m4a')), 'tok')).expired, isTrue);
      answer = http.Response('not json', 409);
      final r = await uploader().send(job(await file('b.m4a')), 'tok');
      expect(r.expired, isFalse);
      expect(r.message, isNull);
    });
  });

  test('409: finished, with the reason shown, file deleted', () async {
    up.answers.add(409);
    final q = make();
    final path = await file('a.m4a');
    await q.addUpload('att1', path); await RecordingUploadQueue.active!.idle;
    expect(q.states.value['att1']!.phase, UploadPhase.failed);
    expect(q.states.value['att1']!.message, 'This call already has a recording.');
    expect(File(path).existsSync(), isFalse);
    expect(await make().pending(), isEmpty, reason: 'never sent again');
  });

  for (final status in [0, 429, 500, 503]) {
    test('$status: retried later with growing waits', () async {
      up.answers.addAll([status, status]);
      final q = make();
      await q.addUpload('att1', await file('a.m4a')); await RecordingUploadQueue.active!.idle;
      var job = (await q.pending()).single;
      expect(job.attempts, 1);
      expect(job.nextAt, clock.add(const Duration(minutes: 2)));
      await q.process(); // not due yet
      expect(up.sent, hasLength(1));
      clock = clock.add(const Duration(minutes: 3));
      await q.process();
      job = (await q.pending()).single;
      expect(job.attempts, 2);
      expect(job.nextAt, clock.add(const Duration(minutes: 4)));
      clock = clock.add(const Duration(minutes: 5));
      await q.process(); // third answer: 200
      expect(await q.pending(), isEmpty);
      expect(up.sent, hasLength(3));
    });
  }

  test('409 on a retry (the first send worked but its answer was lost): done, not an error', () async {
    up.answers.addAll([0, 409]);
    final q = make();
    await q.addUpload('att1', await file('a.m4a')); await RecordingUploadQueue.active!.idle;
    clock = clock.add(const Duration(minutes: 3));
    await q.process();
    expect(q.states.value['att1']!.phase, UploadPhase.done);
    expect(await q.failed(), isEmpty);
  });

  test('404 is tried 3 times, then fails with the attempt id', () async {
    up.answers.addAll([404, 404, 404, 200]);
    final q = make();
    const id = '1a2b3c4d-0000-4000-8000-000000000001';
    await q.addUpload(id, await file('a.m4a'));
    await q.idle;
    for (var i = 0; i < 4; i++) {
      clock = clock.add(const Duration(minutes: 40));
      await q.process();
    }
    expect(up.sent, hasLength(3));
    expect(up.sent.map((j) => j.attemptId).toSet(), {id}, reason: 'the attempt never changes');
    expect((await q.failed()).single.lastError,
        "The CRM couldn't find this call for your account. Send this to your manager: call 1a2b3c4d.");
  });

  test('shortId is the first block of the attempt id', () => expect(shortId('1a2b3c4d-0000-4000'), '1a2b3c4d'));

  group('final 409 reasons', () {
    test('final 409 for a closed window says the call is too old', () async {
      up.answers.add(const UploadResult(409, message: 'Recording window closed (48 hours).', expired: true));
      final q = make();
      await q.addUpload('att1', await file('a.m4a'));
      await q.idle;
      expect((await q.failed()).single.lastError, uploadWindowClosed);
      expect(await q.handled(), {'att1'}, reason: 'no point offering Add recording again');
    });

    test('409 with an unreadable body keeps the old message', () async {
      up.answers.add(const UploadResult(409));
      final q = make();
      await q.addUpload('att1', await file('a.m4a'));
      await q.idle;
      expect((await q.failed()).single.lastError, alreadyHasRecording);
    });

    test('409 expired after a lost answer is a failure, not done', () async {
      up.answers.addAll([0, const UploadResult(409, expired: true)]);
      final q = make();
      await q.addUpload('att1', await file('a.m4a'));
      await q.idle;
      await q.process(force: true);
      expect(await q.pending(), isEmpty);
      expect(q.states.value['att1']!.phase, UploadPhase.failed);
      expect((await q.failed()).single.lastError, uploadWindowClosed);
    });
  });

  test('waits are capped at 30 minutes', () => expect(retryWait(10), const Duration(minutes: 30)));

  test('401: waits for sign-in without counting a try', () async {
    up.answers.add(401);
    final q = make();
    await q.addUpload('att1', await file('a.m4a')); await RecordingUploadQueue.active!.idle;
    final job = (await q.pending()).single;
    expect(job.attempts, 0);
    expect(q.states.value['att1']!.phase, UploadPhase.queued);
  });

  for (final (status, message) in [
    (400, 'The CRM cannot store this file. Use a recorder that saves M4A or MP3.'),
    (403, 'This call belongs to someone else.'),
    (410, 'This call is too old or was not answered, so no recording can be added.'),
    (413, 'This recording is larger than 25 MB.'),
  ]) {
    test('$status: failed with a readable reason, file deleted', () async {
      up.answers.add(status);
      final q = make();
      final path = await file('a.m4a');
      await q.addUpload('att1', path); await RecordingUploadQueue.active!.idle;
      expect(q.states.value['att1']!.message, message);
      expect(File(path).existsSync(), isFalse);
      expect(await q.pending(), isEmpty);
      expect((await q.failed()).single.lastError, message);
    });
  }

  test('409 after a send that got no answer: the earlier send most likely worked', () async {
    up.answers.addAll([0, 409]);
    final q = make();
    await q.addUpload('att1', await file('a.m4a'));
    await q.idle;
    await q.process(force: true);
    expect(q.states.value['att1']!.phase, UploadPhase.done);
  });

  test('409 after a refusal-to-retry (503) is final: never counted as uploaded', () async {
    up.answers.addAll([503, 409]);
    final q = make();
    await q.addUpload('att1', await file('a.m4a'));
    await q.idle;
    await q.process(force: true);
    expect(q.states.value['att1']!.phase, UploadPhase.failed);
    expect(await q.handled(), {'att1'}, reason: 'the CRM said the call already has one (or is too old)');
  });

  test("the 48 hours count from the call's save, not from queueing", () async {
    up.answers.add(503);
    final q = make();
    await q.addUpload('att1', await file('a.m4a'), callSavedAt: clock.subtract(const Duration(hours: 47)));
    await q.idle;
    clock = clock.add(const Duration(hours: 2));
    await q.process(force: true);
    expect(q.states.value['att1']!.message, 'Upload gave up after 48 hours.');
    expect(up.sent, hasLength(1));
  });

  test('gives up after 48 hours', () async {
    up.answers.addAll([503, 503]);
    final q = make();
    final path = await file('a.m4a');
    await q.addUpload('att1', path); await RecordingUploadQueue.active!.idle;
    clock = clock.add(const Duration(hours: 49));
    await q.process();
    expect(q.states.value['att1']!.message, 'Upload gave up after 48 hours.');
    expect(File(path).existsSync(), isFalse);
    expect(up.sent, hasLength(1), reason: 'not sent again after the window');
  });

  test('jobs survive an app restart', () async {
    up.answers.add(0);
    await make().addUpload('att1', await file('a.m4a')); await RecordingUploadQueue.active!.idle;
    clock = clock.add(const Duration(minutes: 5));
    final again = make();
    await again.process();
    expect(up.sent, hasLength(2));
    expect(await again.pending(), isEmpty);
  });

  test("another person's jobs are not sent", () async {
    up.answers.add(0);
    await make().addUpload('att1', await file('a.m4a')); await RecordingUploadQueue.active!.idle;
    user = 'u2';
    clock = clock.add(const Duration(minutes: 5));
    await make().process();
    expect(up.sent, hasLength(1));
  });

  test('clearing (sign-out) deletes the jobs and their cached files', () async {
    up.answers.add(0);
    final q = make();
    final path = await file('a.m4a');
    await q.addUpload('att1', path); await RecordingUploadQueue.active!.idle;
    await RecordingUploadQueue.clearStored();
    expect(File(path).existsSync(), isFalse);
    expect(await make().pending(), isEmpty);
  });

  test('a file over 25 MB is refused before anything is sent', () async {
    final q = make();
    final path = await file('big.m4a', 25 * 1024 * 1024 + 1);
    await expectLater(q.addUpload('att1', path),
        throwsA(isA<AppException>().having((e) => e.message, 'message', 'This recording is larger than 25 MB.')));
    expect(up.sent, isEmpty);
    expect(File(path).existsSync(), isFalse);
  });

  test('two runs at the same time send each job once', () async {
    up.answers.add(0);
    final q = make();
    await q.addUpload('att1', await file('a.m4a')); await RecordingUploadQueue.active!.idle;
    clock = clock.add(const Duration(minutes: 5));
    up.gate = Completer();
    final a = q.process(), b = q.process();
    up.gate!.complete();
    await Future.wait([a, b]);
    expect(up.sent, hasLength(2), reason: 'first try + one retry, not two');
  });

  test('a job read back from storage keeps every field', () {
    final j = UploadJob(
        userId: 'u', attemptId: 'a', kind: 'upload', path: '/p', sha256: 'h', sizeBytes: 5, durationSeconds: 9,
        createdAt: clock, attempts: 2, nextAt: clock, lastError: 'x');
    final back = UploadJob.fromJson(j.toJson());
    expect(back.toJson(), j.toJson());
  });
}
