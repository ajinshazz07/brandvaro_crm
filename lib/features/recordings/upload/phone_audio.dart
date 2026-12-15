import 'dart:io';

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

/// The CRM's limit for one phone recording (upload-call-recording).
const maxRecordingBytes = 25 * 1024 * 1024;

/// Shown when the phone's recorder saves a format the CRM can't store.
const amrMessage =
    "This recording is in a format the CRM can't store (AMR or 3GP). Set your phone's call recorder to M4A or MP3 if it has that option.";

/// The audio type the CRM accepts for a file that starts with [head] (its
/// first 12 bytes or more), or null when the CRM can't store it (AMR, 3GP,
/// not audio). The CRM checks the same first bytes, so the label must match.
String? audioContentType(List<int> head, String name) {
  bool at(int o, String t) {
    if (head.length < o + t.length) return false;
    for (var i = 0; i < t.length; i++) {
      if (head[o + i] != t.codeUnitAt(i)) return false;
    }
    return true;
  }

  if (head.length < 12) return null;
  if (at(0, 'OggS')) return 'audio/ogg';
  if (at(0, 'RIFF')) return at(8, 'WAVE') ? 'audio/wav' : null;
  if (at(4, 'ftyp')) return at(8, '3g') ? null : 'audio/mp4';
  if (head[0] == 0x1a && head[1] == 0x45 && head[2] == 0xdf && head[3] == 0xa3) return 'audio/webm';
  if (at(0, 'ID3')) return 'audio/mpeg';
  // A frame sync: the layer bits are 00 in an ADTS (AAC) header, never in MP3.
  if (head[0] == 0xff && (head[1] & 0xe0) == 0xe0) return (head[1] & 0x06) == 0 ? 'audio/aac' : 'audio/mpeg';
  return null;
}

/// The audio type of the file at [path], from its first bytes (null: can't be stored).
Future<String?> fileAudioType(String path) async {
  final head = await File(path).openRead(0, 16).fold<List<int>>([], (a, b) => a..addAll(b));
  return audioContentType(head, path);
}

/// Where to start looking: the Call tap (10 s for clock slack), or 15 minutes
/// before saving when the call was logged without a tap. A file finished
/// before the tap belongs to an earlier call.
DateTime searchFrom(SavedCall c) =>
    c.startedAt == c.savedAt ? c.savedAt.subtract(const Duration(minutes: 15)) : c.startedAt.subtract(const Duration(seconds: 10));

DateTime searchTo(SavedCall c) => c.savedAt.add(const Duration(minutes: 10));

/// Over 25 MB is still listed: Upload then explains the limit, instead of
/// the recording silently missing from the list.
bool _usable(PhoneAudio a) => a.looksLikeCallRecording && a.durationMs >= 3000 && a.sizeBytes > 0;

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

  /// The manual "Choose another" list for [call]: usable call recordings
  /// from its Call tap to 2 hours after saving, newest first. Never files
  /// from before the call (they belong to earlier calls).
  Future<List<PhoneAudio>> around(SavedCall call) async {
    final list = [for (final a in await _find(searchFrom(call), call.savedAt.add(const Duration(hours: 2)))) if (_usable(a)) a];
    list.sort((a, b) => b.addedMs.compareTo(a.addedMs));
    return list;
  }

  /// Call recordings of the last [back], newest first (Check this phone).
  Future<List<PhoneAudio>> recent(Duration back) async {
    final now = _now();
    final list = [for (final a in await _find(now.subtract(back), now.add(const Duration(minutes: 1)))) if (_usable(a)) a];
    list.sort((a, b) => b.addedMs.compareTo(a.addedMs));
    return list;
  }

  /// The phone's default Phone app (package name), or '' when unknown.
  Future<String> dialer() async {
    try {
      final info = await channel.invokeMapMethod<String, dynamic>('phoneInfo');
      return '${info?['dialer'] ?? ''}';
    } catch (_) {
      return '';
    }
  }

  /// The CRM audio type of [a] from its first bytes (null: can't be stored).
  /// Reads a cached copy and deletes it again.
  Future<String?> typeOf(PhoneAudio a) async {
    final path = await copy(a);
    try {
      return await fileAudioType(path);
    } finally {
      try {
        await File(path).delete();
      } catch (_) {}
    }
  }

  /// Copies the file into the app's cache (the upload reads it from there).
  Future<String> copy(PhoneAudio a) async {
    final path = await channel.invokeMethod<String>('copyToCache', {'uri': a.uri});
    if (path == null) throw PlatformException(code: 'io', message: 'The recording could not be read.');
    return path;
  }
}
