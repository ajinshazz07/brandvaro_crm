import 'phone_audio.dart';
import 'phone_check.dart';
import 'upload_queue.dart';

/// The pilot score sheet (Lovable Update 05, section 11), filled in from what
/// the app knows. It holds no tokens, emails, phone numbers, lead names or
/// file names: only the phone, the app, and each upload's short call id,
/// format, size and state. The three voice lines are filled in by ear.
Future<String> buildTestReport({
  required RecordingUploadQueue queue,
  required String appVersion,
  Future<Map<String, dynamic>> Function()? phoneInfo,
  Future<PhoneCheckResult> Function()? check,
}) async {
  final info = await _orNull(phoneInfo ?? _channelPhoneInfo) ?? const {};
  final verdict = check == null ? null : await _orNull(check);
  final pending = await _orNull(queue.pending) ?? const [];
  final failed = await _orNull(queue.failed) ?? const [];

  String field(String key) => '${info[key] ?? ''}'.trim();
  final maker = field('maker'), model = field('model'), android = field('android'), sdk = field('sdk');
  final dialer = field('dialer'), dialerVersion = field('dialerVersion');

  return [
    'Brandvaro recording test report',
    'App: $appVersion',
    'Phone: ${maker.isEmpty && model.isEmpty ? 'unknown' : '$maker $model'.trim()}'
        '${android.isEmpty ? '' : ', Android $android'}${sdk.isEmpty ? '' : ' (SDK $sdk)'}',
    'Dialer: ${dialer.isEmpty ? 'unknown' : '$dialer $dialerVersion'.trim()}',
    'Phone check: ${verdict?.message ?? 'unknown'}',
    'Uploads: ${pending.length} waiting, ${failed.length} failed',
    for (final j in pending) '- call ${shortId(j.attemptId)}: ${_file(j)}, waiting',
    for (final j in failed) '- call ${shortId(j.attemptId)}: ${_file(j)}, failed: ${j.lastError ?? 'not accepted'}',
    'Earpiece or speaker: ____   Staff voice clear: ____   Customer voice clear: ____',
  ].join('\n');
}

Future<T?> _orNull<T>(Future<T> Function() f) async {
  try {
    return await f();
  } catch (_) {
    return null;
  }
}

Future<Map<String, dynamic>> _channelPhoneInfo() async =>
    await RecordingFinder.channel.invokeMapMethod<String, dynamic>('phoneInfo') ?? const {};

/// "M4A 2.0 MB". The format comes from the cached copy's extension, which is
/// gone once a job has failed; the size is kept.
String _file(UploadJob j) {
  final path = j.path;
  final dot = path?.lastIndexOf('.') ?? -1;
  final ext = path != null && dot > path.lastIndexOf('/') && dot >= 0 ? path.substring(dot + 1).toUpperCase() : '';
  final size = j.sizeBytes == null ? 'size unknown' : '${(j.sizeBytes! / (1024 * 1024)).toStringAsFixed(1)} MB';
  return ext.isEmpty ? size : '$ext $size';
}
