import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/api.dart';
import 'phone_audio.dart' show amrMessage, fileAudioType, maxRecordingBytes;

/// One recording waiting to reach the CRM, kept on the phone so it survives
/// an app restart or a lost network.
class UploadJob {
  final String userId, attemptId, kind; // always 'upload' (older versions also stored 'skip')
  final String? path, sha256;
  final int? sizeBytes, durationSeconds;
  final DateTime createdAt, nextAt;
  final int attempts;
  final String? lastError;

  /// A finished failure kept only so the person can see it (no file, never sent again).
  final bool failed;

  /// An earlier send got no answer, so it may have reached the CRM.
  final bool maybeSent;

  /// When the call's result was saved: the CRM accepts a recording for 48 h from then.
  final DateTime? callSavedAt;

  const UploadJob({
    required this.userId,
    required this.attemptId,
    required this.kind,
    this.path,
    this.sha256,
    this.sizeBytes,
    this.durationSeconds,
    required this.createdAt,
    this.attempts = 0,
    required this.nextAt,
    this.lastError,
    this.failed = false,
    this.maybeSent = false,
    this.callSavedAt,
  });

  UploadJob copy({int? attempts, DateTime? nextAt, String? lastError, bool? failed, bool? maybeSent, bool dropFile = false}) =>
      UploadJob(
        userId: userId,
        attemptId: attemptId,
        kind: kind,
        path: dropFile ? null : path,
        sha256: sha256,
        sizeBytes: sizeBytes,
        durationSeconds: durationSeconds,
        createdAt: createdAt,
        attempts: attempts ?? this.attempts,
        nextAt: nextAt ?? this.nextAt,
        lastError: lastError ?? this.lastError,
        failed: failed ?? this.failed,
        maybeSent: maybeSent ?? this.maybeSent,
        callSavedAt: callSavedAt,
      );

  Map<String, Object?> toJson() => {
        'userId': userId,
        'attemptId': attemptId,
        'kind': kind,
        'path': path,
        'sha256': sha256,
        'sizeBytes': sizeBytes,
        'durationSeconds': durationSeconds,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'attempts': attempts,
        'nextAt': nextAt.millisecondsSinceEpoch,
        'lastError': lastError,
        'failed': failed,
        'maybeSent': maybeSent,
        'callSavedAt': callSavedAt?.millisecondsSinceEpoch,
      };

  factory UploadJob.fromJson(Map<String, dynamic> j) => UploadJob(
        userId: j['userId'] as String,
        attemptId: j['attemptId'] as String,
        kind: j['kind'] as String,
        path: j['path'] as String?,
        sha256: j['sha256'] as String?,
        sizeBytes: j['sizeBytes'] as int?,
        durationSeconds: j['durationSeconds'] as int?,
        createdAt: DateTime.fromMillisecondsSinceEpoch(j['createdAt'] as int),
        attempts: j['attempts'] as int? ?? 0,
        nextAt: DateTime.fromMillisecondsSinceEpoch(j['nextAt'] as int),
        lastError: j['lastError'] as String?,
        failed: j['failed'] as bool? ?? false,
        maybeSent: j['maybeSent'] as bool? ?? false,
        callSavedAt: j['callSavedAt'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['callSavedAt'] as int),
      );
}

enum UploadPhase { queued, uploading, done, failed }

class UploadState {
  final UploadPhase phase;
  final String? message;
  const UploadState(this.phase, [this.message]);
}

/// The server's answer to one upload: the HTTP status (0 = no network), its
/// human text if it sent one, and whether it said the 48-hour window closed.
class UploadResult {
  final int status;
  final String? message;
  final bool expired;
  const UploadResult(this.status, {this.message, this.expired = false});
}

/// Sends one job to the server.
abstract class RecordingUploader {
  Future<UploadResult> send(UploadJob job, String accessToken);
}

/// POST multipart to the CRM's own upload-call-recording function. It reads
/// `call_attempt_id`, `duration_seconds` and `file`, and refuses a file part
/// that is not labelled with an audio type matching its first bytes.
/// A 409 with `retry: true` (the result is not saved yet) is reported as 503,
/// so the queue tries again.
class HttpRecordingUploader implements RecordingUploader {
  final String baseUrl, apiKey;
  final http.Client _client;
  HttpRecordingUploader({required this.baseUrl, required this.apiKey, http.Client? client}) : _client = client ?? http.Client();

  @override
  Future<UploadResult> send(UploadJob job, String accessToken) async {
    try {
      final req = http.MultipartRequest('POST', Uri.parse('$baseUrl/functions/v1/upload-call-recording'))
        ..headers.addAll({'Authorization': 'Bearer $accessToken', 'apikey': apiKey})
        ..fields['call_attempt_id'] = job.attemptId;
      if (job.durationSeconds != null) req.fields['duration_seconds'] = '${job.durationSeconds}';
      final type = await fileAudioType(job.path!);
      if (type == null) return const UploadResult(400); // AMR, 3GP or not audio: the CRM can't store it
      req.files.add(await http.MultipartFile.fromPath('file', job.path!, contentType: MediaType.parse(type)));
      final res = await _client.send(req).timeout(const Duration(minutes: 3));
      final body = await res.stream.bytesToString();
      if (res.statusCode != 409) return UploadResult(res.statusCode);
      final j = _json(body);
      if (j['retry'] == true) return const UploadResult(503);
      final text = [j['message'], j['error']].whereType<String>().firstOrNull;
      final code = '${j['code'] ?? ''} ${j['reason'] ?? ''}';
      final expired = code.contains('window_expired') ||
          (text != null && (text.toLowerCase().contains('expired') || text.contains('48 hours')));
      return UploadResult(409, message: text, expired: expired);
    } catch (_) {
      return const UploadResult(0);
    }
  }
}

Map<String, dynamic> _json(String body) {
  try {
    final j = jsonDecode(body);
    return j is Map<String, dynamic> ? j : const {};
  } catch (_) {
    return const {};
  }
}

/// The CRM's 409 for a call that already has its recording.
const alreadyHasRecording = 'This call already has a recording.';

/// The CRM's 409 for a call whose 48-hour upload window has closed.
const uploadWindowClosed = 'This call is too old: recordings can be added for 48 hours after the result is saved.';

/// The first block of an attempt id: enough for a manager to find the call.
String shortId(String uuid) => uuid.split('-').first;

/// A 404 means the CRM could not find this call for this person. Try a few
/// times (a just-saved result may take a moment), then stop and say so.
const maxNotFoundTries = 3;

/// Wait before the next try: 2, 4, 8 … minutes, at most 30.
Duration retryWait(int attempts) => Duration(minutes: min(30, pow(2, attempts).toInt()));

/// Same window as the server's 48 hours.
const uploadWindow = Duration(hours: 48);

/// Uploads recordings in the background while the app is open, with retries.
/// Only the signed-in person's jobs are sent; sign-out deletes everything.
class RecordingUploadQueue {
  static const _key = 'recording_uploads';

  /// Files this phone uploaded: {userId, sha256, attemptId, at}. The CRM keys
  /// recordings by call only, so the app stops one file going to two calls.
  static const _sentKey = 'recording_uploads_sent';
  static const _remember = Duration(days: 7);
  static RecordingUploadQueue? active;

  final RecordingUploader _uploader;
  final DateTime Function() _now;
  final String? Function() _userId, _token;
  final bool _autoTimer;

  /// Per call attempt: what the screen shows.
  final states = ValueNotifier<Map<String, UploadState>>({});

  Future<void>? _running;
  Timer? _timer;

  RecordingUploadQueue(this._uploader,
      {DateTime Function()? now, required String? Function() userId, required String? Function() token, bool autoTimer = true})
      : _now = now ?? DateTime.now,
        _userId = userId,
        _token = token,
        _autoTimer = autoTimer {
    active = this;
  }

  static Future<List<UploadJob>> _load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return [];
    try {
      return [
        for (final j in jsonDecode(raw) as List)
          if ((j as Map)['kind'] != 'skip') UploadJob.fromJson(Map<String, dynamic>.from(j)) // the CRM has no skip
      ];
    } catch (_) {
      return [];
    }
  }

  /// Every change to the stored queue runs one at a time, so two changes
  /// made at the same moment (an Upload tap while a send finishes) never
  /// read the same list and undo each other.
  static Future<void> _lock = Future.value();
  static Future<T> _serial<T>(Future<T> Function() change) {
    final run = _lock.then((_) => change());
    _lock = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  /// Load, change and save the stored jobs, one change at a time.
  static Future<void> _mutate(List<UploadJob> Function(List<UploadJob> jobs) change) =>
      _serial(() async => _save(change(await _load())));

  static Future<void> _save(List<UploadJob> jobs) async =>
      (await SharedPreferences.getInstance()).setString(_key, jsonEncode([for (final j in jobs) j.toJson()]));

  static Future<void> _deleteFile(String? path) async {
    if (path == null) return;
    try {
      await File(path).delete();
    } catch (_) {}
  }

  /// Calls of the signed-in person that need no "Add recording": a recording
  /// is waiting to send, was sent from this phone, or the CRM said it has one.
  Future<Set<String>> handled() async {
    final user = _userId();
    if (user == null) return {};
    final since = _now().subtract(_remember).millisecondsSinceEpoch;
    return {
      for (final j in await _load())
        if (j.userId == user && (!j.failed || j.lastError == alreadyHasRecording || j.lastError == uploadWindowClosed)) j.attemptId,
      for (final e in await _loadSent())
        if (e['userId'] == user && (e['at'] as int) >= since) e['attemptId'] as String,
    };
  }

  /// Waiting jobs of the signed-in person.
  Future<List<UploadJob>> pending() async => [for (final j in await _load()) if (!j.failed && j.userId == _userId()) j];

  /// Failed jobs of the signed-in person, for the More tab.
  Future<List<UploadJob>> failed() async => [for (final j in await _load()) if (j.failed && j.userId == _userId()) j];

  void _state(String attemptId, UploadState s) => states.value = {...states.value, attemptId: s};

  /// Queues the phone's recording at [path] (a cached copy, deleted when done).
  Future<void> addUpload(String attemptId, String path, {int? durationSeconds, DateTime? callSavedAt}) async {
    final user = _userId();
    if (user == null) throw const AppException('Please sign in again.');
    final file = File(path);
    final size = await file.length();
    if (size > maxRecordingBytes) {
      await _deleteFile(path);
      throw const AppException('This recording is larger than 25 MB.');
    }
    if (await fileAudioType(path) == null) {
      await _deleteFile(path);
      throw const AppException(amrMessage);
    }
    final hash = (await sha256.bind(file.openRead()).first).toString();
    if (await _usedElsewhere(user, hash, attemptId)) {
      await _deleteFile(path);
      throw const AppException('This recording is already attached to another call.');
    }
    await _add(UploadJob(
      userId: user,
      attemptId: attemptId,
      kind: 'upload',
      path: path,
      sha256: hash,
      sizeBytes: size,
      durationSeconds: durationSeconds,
      callSavedAt: callSavedAt,
      createdAt: _now(),
      nextAt: _now(),
    ));
  }

  static Future<List<Map<String, dynamic>>> _loadSent() async {
    final raw = (await SharedPreferences.getInstance()).getString(_sentKey);
    if (raw == null) return [];
    try {
      return [for (final e in jsonDecode(raw) as List) Map<String, dynamic>.from(e as Map)];
    } catch (_) {
      return [];
    }
  }

  /// Whether [user] already uploaded (or is uploading) this file for another call.
  Future<bool> _usedElsewhere(String user, String hash, String attemptId) async {
    final since = _now().subtract(_remember).millisecondsSinceEpoch;
    for (final e in await _loadSent()) {
      if (e['userId'] == user && e['sha256'] == hash && e['attemptId'] != attemptId && (e['at'] as int) >= since) return true;
    }
    for (final j in await _load()) {
      if (!j.failed && j.userId == user && j.sha256 == hash && j.attemptId != attemptId) return true;
    }
    return false;
  }

  Future<void> _rememberSent(UploadJob job) async {
    if (job.sha256 == null) return;
    await _serial(() => _writeSent(job));
  }

  Future<void> _writeSent(UploadJob job) async {
    final since = _now().subtract(_remember).millisecondsSinceEpoch;
    final kept = [for (final e in await _loadSent()) if ((e['at'] as int) >= since) e];
    kept.add({'userId': job.userId, 'sha256': job.sha256, 'attemptId': job.attemptId, 'at': _now().millisecondsSinceEpoch});
    await (await SharedPreferences.getInstance()).setString(_sentKey, jsonEncode(kept));
  }

  Future<void> _add(UploadJob job) async {
    await _mutate((jobs) => [for (final j in jobs) if (j.attemptId != job.attemptId) j, job]);
    _state(job.attemptId, const UploadState(UploadPhase.queued));
    unawaited(process());
  }

  /// Completes when the current sending run (if any) has finished.
  Future<void> get idle async {
    while (_running != null) {
      await _running;
    }
  }

  /// Sends every due job once. Calls while a run is going join that run.
  Future<void> process({bool force = false}) => _running ??= _run(force).whenComplete(() => _running = null);

  /// Removes a failed job from the list.
  Future<void> dismiss(String attemptId) async {
    await _mutate((jobs) => [for (final j in jobs) if (!(j.failed && j.attemptId == attemptId)) j]);
    states.value = {...states.value}..remove(attemptId);
  }

  Future<void> _run(bool force) async {
    final user = _userId(), token = _token();
    for (final job in await _load()) {
      if (job.failed || job.userId != user) continue;
      final now = _now();
      if (now.difference(job.callSavedAt ?? job.createdAt) > uploadWindow) {
        await _finish(job, failedWith: 'Upload gave up after 48 hours.');
        continue;
      }
      if (token == null || (!force && job.nextAt.isAfter(now))) continue;
      _state(job.attemptId, const UploadState(UploadPhase.uploading));
      await _answer(job, await _uploader.send(job, token));
    }
    _schedule();
  }

  Future<void> _answer(UploadJob job, UploadResult r) async {
    final status = r.status;
    switch (status) {
      case 200 || 201:
        await _finish(job);
      case 409 when r.expired:
        await _finish(job, failedWith: uploadWindowClosed);
      case 409 when job.maybeSent:
        // An earlier send got no answer: it most likely worked.
        await _finish(job);
      case 409:
        await _finish(job, failedWith: alreadyHasRecording);
      case 404 when job.attempts + 1 >= maxNotFoundTries:
        await _finish(job,
            failedWith: "The CRM couldn't find this call for your account. Send this to your manager: call ${shortId(job.attemptId)}.");
      case 401:
        await _replace(job, job.copy(nextAt: _now().add(const Duration(minutes: 1))));
        _state(job.attemptId, const UploadState(UploadPhase.queued));
      case 400:
        await _finish(job, failedWith: 'The CRM cannot store this file. Use a recorder that saves M4A or MP3.');
      case 403:
        await _finish(job, failedWith: 'This call belongs to someone else.');
      case 410:
        await _finish(job, failedWith: 'This call is too old or was not answered, so no recording can be added.');
      case 413:
        await _finish(job, failedWith: 'This recording is larger than 25 MB.');
      default: // 0, 404 (call not saved yet), 429, 5xx
        final tries = job.attempts + 1;
        await _replace(job, job.copy(attempts: tries, nextAt: _now().add(retryWait(tries)), maybeSent: job.maybeSent || status == 0));
        _state(job.attemptId, const UploadState(UploadPhase.queued, 'Will try again shortly.'));
    }
  }

  Future<void> _replace(UploadJob old, UploadJob next) =>
      _mutate((jobs) => [for (final j in jobs) j.attemptId == old.attemptId && j.userId == old.userId ? next : j]);

  Future<void> _finish(UploadJob job, {String? failedWith}) async {
    await _deleteFile(job.path);
    if (failedWith == null) {
      await _rememberSent(job);
      await _mutate((jobs) => [for (final j in jobs) if (!(j.attemptId == job.attemptId && j.userId == job.userId)) j]);
      _state(job.attemptId, const UploadState(UploadPhase.done));
    } else {
      await _replace(job, job.copy(failed: true, lastError: failedWith, dropFile: true));
      _state(job.attemptId, UploadState(UploadPhase.failed, failedWith));
    }
  }

  /// While the app is open, wake up for the next due retry.
  void _schedule() {
    if (!_autoTimer) return;
    _timer?.cancel();
    unawaited(pending().then((jobs) {
      if (jobs.isEmpty) return;
      final next = jobs.map((j) => j.nextAt).reduce((a, b) => a.isBefore(b) ? a : b);
      final wait = next.difference(_now());
      _timer = Timer(wait.isNegative ? const Duration(seconds: 5) : wait + const Duration(seconds: 1), process);
    }));
  }

  /// Sign-out: a shared phone must not send one person's recordings later.
  static Future<void> clearStored() async {
    try {
      await _serial(() async {
        for (final j in await _load()) {
          await _deleteFile(j.path);
        }
        await (await SharedPreferences.getInstance()).remove(_key);
        await (await SharedPreferences.getInstance()).remove(_sentKey);
      });
      active?.states.value = {};
      active?._timer?.cancel();
    } catch (_) {}
  }
}

/// Sends waiting uploads when the signed-in app opens and each time it comes back.
class UploadPump extends StatefulWidget {
  final RecordingUploadQueue queue;
  final Widget child;
  const UploadPump({super.key, required this.queue, required this.child});
  @override
  State<UploadPump> createState() => _UploadPumpState();
}

class _UploadPumpState extends State<UploadPump> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.queue.process());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(widget.queue.process());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
