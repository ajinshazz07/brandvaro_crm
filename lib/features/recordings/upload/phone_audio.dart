import 'package:flutter/services.dart';

import '../../../models/saved_call.dart';

/// An audio file on this phone (from Android's media store).
class PhoneAudio {
  final String uri, name, relativePath;
  final int sizeBytes, durationMs, addedMs;
  const PhoneAudio({
    required this.uri,
    required this.name,
    required this.relativePath,
    required this.sizeBytes,
    required this.durationMs,
    required this.addedMs,
  });

  factory PhoneAudio.fromMap(Map<dynamic, dynamic> m) => PhoneAudio(
        uri: '${m['uri']}',
        name: '${m['name'] ?? ''}',
        relativePath: '${m['relativePath'] ?? ''}',
        sizeBytes: (m['sizeBytes'] as num?)?.toInt() ?? 0,
        durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
        addedMs: (m['addedMs'] as num?)?.toInt() ?? 0,
      );

  DateTime get added => DateTime.fromMillisecondsSinceEpoch(addedMs);

  static final _callFolder = RegExp(r'call.*record|record.*call|call_rec', caseSensitive: false);
  static final _notCalls = RegExp(r'whatsapp|telegram|signal|music|download|ringtone|notification|alarm', caseSensitive: false);
  static final _recorder = RegExp(r'call|record', caseSensitive: false);

  /// Saved by a phone's call recorder, not a voice note, song or download.
  bool get looksLikeCallRecording {
    final where = '$relativePath/$name';
    if (_callFolder.hasMatch(where)) return true;
    if (_notCalls.hasMatch(where)) return false;
    return _recorder.hasMatch(where);
  }

  @override
  bool operator ==(Object other) => other is PhoneAudio && other.uri == uri;
  @override
  int get hashCode => uri.hashCode;
}

/// The server's limit for one recording.
const maxRecordingBytes = 50 * 1024 * 1024;

/// Where to start looking: the Call tap (10 s for clock slack), or 15 minutes
/// before saving when the call was logged without a tap. A file finished
/// before the tap belongs to an earlier call.
DateTime searchFrom(SavedCall c) =>
    c.startedAt == c.savedAt ? c.savedAt.subtract(const Duration(minutes: 15)) : c.startedAt.subtract(const Duration(seconds: 10));

DateTime searchTo(SavedCall c) => c.savedAt.add(const Duration(minutes: 10));

bool _usable(PhoneAudio a) => a.looksLikeCallRecording && a.durationMs >= 3000 && a.sizeBytes > 0 && a.sizeBytes <= maxRecordingBytes;

String _digits(String s) => s.replaceAll(RegExp(r'\D'), '');

/// The phone's recordings that may be this call, most likely first: a file
/// named with the lead's number, then the one made closest to the call.
List<PhoneAudio> rankCandidates(List<PhoneAudio> all, SavedCall call) {
  final from = searchFrom(call).millisecondsSinceEpoch;
  final start = call.startedAt.millisecondsSinceEpoch;
  final number = _digits(call.phone);
  final last6 = number.length >= 6 ? number.substring(number.length - 6) : null;
  bool named(PhoneAudio a) => last6 != null && _digits(a.name).contains(last6);
  final list = [for (final a in all) if (_usable(a) && a.addedMs >= from) a];
  list.sort((a, b) {
    final byName = (named(b) ? 1 : 0) - (named(a) ? 1 : 0);
    if (byName != 0) return byName;
    // With a tap, every file is after it: the earliest is this call.
    return (a.addedMs - start).abs().compareTo((b.addedMs - start).abs());
  });
  return list;
}

/// Finds the phone's call recordings through the app's Android channel.
class RecordingFinder {
  static const channel = MethodChannel('com.brandvaro.app/call_recordings');

  final Future<bool> Function() _permission;
  final DateTime Function() _now;
  bool permissionDenied = false;

  RecordingFinder({Future<bool> Function()? permission, DateTime Function()? now})
      : _permission = permission ?? _askAndroid,
        _now = now ?? DateTime.now;

  /// Android 13+ asks for audio files; older versions for storage (see CallRecordingsChannel.kt).
  static Future<bool> _askAndroid() async => await channel.invokeMethod<bool>('requestPermission', {'kind': 'audio_files'}) ?? false;

  Future<bool> ensurePermission() async {
    bool ok;
    try {
      ok = await _permission();
    } catch (_) {
      ok = false;
    }
    permissionDenied = !ok;
    return ok;
  }

  Future<List<PhoneAudio>> _find(DateTime from, DateTime to) async {
    if (!await ensurePermission()) return const [];
    final rows = await channel.invokeListMethod<Map<dynamic, dynamic>>(
        'find', {'fromMs': from.millisecondsSinceEpoch, 'toMs': to.millisecondsSinceEpoch});
    return [for (final r in rows ?? const <Map<dynamic, dynamic>>[]) PhoneAudio.fromMap(r)];
  }

  /// Recordings that may be this call, most likely first.
  Future<List<PhoneAudio>> near(SavedCall call) async => rankCandidates(await _find(searchFrom(call), searchTo(call)), call);

  /// The manual "Choose another" list: call recordings of the last [back], newest first.
  Future<List<PhoneAudio>> recent(Duration back) async {
    final now = _now();
    final list = [for (final a in await _find(now.subtract(back), now.add(const Duration(minutes: 1)))) if (_usable(a)) a];
    list.sort((a, b) => b.addedMs.compareTo(a.addedMs));
    return list;
  }

  /// Copies the file into the app's cache (the upload reads it from there).
  Future<String> copy(PhoneAudio a) async {
    final path = await channel.invokeMethod<String>('copyToCache', {'uri': a.uri});
    if (path == null) throw PlatformException(code: 'io', message: 'The recording could not be read.');
    return path;
  }
}
