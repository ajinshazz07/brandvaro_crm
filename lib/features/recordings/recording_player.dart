import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/api.dart';
import '../../core/theme/app_theme.dart';
import '../../models/call_recording.dart';
import '../../repositories/recordings_repository.dart';

/// The audio file could not be opened (network, expired link, server).
class AudioLoadFailed implements Exception {
  const AudioLoadFailed();
}

/// This phone cannot decode the recording's format.
class AudioUnsupported implements Exception {
  const AudioUnsupported();
}

/// The audio player behind a small interface, so tests need no real audio.
abstract class AudioEngine {
  /// Opens the file; returns its length when known.
  /// Throws [AudioUnsupported] or [AudioLoadFailed].
  Future<Duration?> load(Uri url);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Stream<Duration> get positions;

  /// The recording played to the end.
  Stream<void> get ended;

  /// Playback broke after loading (for example an expired link while seeking).
  Stream<Object> get errors;
  Future<void> dispose();
}

class JustAudioEngine implements AudioEngine {
  final _player = AudioPlayer();

  static final _formatWords = RegExp(r'format|codec|decod|unrecogni[sz]ed|unsupported', caseSensitive: false);

  @override
  Future<Duration?> load(Uri url) async {
    try {
      return await _player.setUrl(url.toString());
    } on PlayerException catch (e) {
      throw _formatWords.hasMatch(e.message ?? '') ? const AudioUnsupported() : const AudioLoadFailed();
    } on PlayerInterruptedException {
      throw const AudioLoadFailed();
    } catch (_) {
      throw const AudioLoadFailed();
    }
  }

  @override
  Future<void> play() async {
    unawaited(_player.play()); // completes only when playback stops
  }

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Stream<Duration> get positions => _player.positionStream;
  @override
  Stream<void> get ended => _player.processingStateStream.where((s) => s == ProcessingState.completed);
  @override
  Stream<Object> get errors => _player.playbackEventStream
      .transform(StreamTransformer<PlaybackEvent, Object>.fromHandlers(handleData: (_, sink) {}, handleError: (e, st, sink) => sink.add(e)));
  @override
  Future<void> dispose() => _player.dispose();
}

enum PlayerPhase { idle, fetching, loading, playing, paused, error }

/// Plays one recording through a private link that the server signs for
/// about 5 minutes. The link is asked for only on Play, renewed when it is
/// old, and never kept anywhere the screen or the logs can read.
class RecordingPlayerController extends ChangeNotifier {
  static const loadTimeout = Duration(seconds: 15);

  /// The server's link lasts 300 s; renew a little earlier.
  static const linkLife = Duration(seconds: 290);

  static const _couldNot = "Couldn't load the recording. Try again.";
  static const _format = "This phone can't play this recording format.";

  final RecordingsRepository repo;
  final AudioEngine engine;
  final String recordingId;
  final DateTime Function() now;
  final Duration timeout;

  PlayerPhase phase = PlayerPhase.idle;
  String? error;
  Duration position = Duration.zero;
  Duration? duration;

  DateTime? _linkAt;
  bool _busy = false, _closed = false;
  late final List<StreamSubscription<dynamic>> _subs;

  RecordingPlayerController({
    required this.repo,
    required this.engine,
    required this.recordingId,
    DateTime Function()? now,
    this.timeout = loadTimeout,
  }) : now = now ?? DateTime.now {
    _subs = [
      engine.positions.listen((p) {
        position = p;
        _notify();
      }),
      engine.errors.listen((_) {
        if (!_busy && !_closed && phase != PlayerPhase.error) _fail(_couldNot);
      }),
      engine.ended.listen((_) async {
        phase = PlayerPhase.paused;
        position = Duration.zero;
        await engine.pause();
        await engine.seek(Duration.zero);
        _notify();
      }),
    ];
  }

  bool get busy => phase == PlayerPhase.fetching || phase == PlayerPhase.loading;

  Future<void> play() async {
    if (_busy || _closed) return;
    _busy = true;
    try {
      final at = _linkAt;
      if (at == null || now().difference(at) >= linkLife || phase == PlayerPhase.error) {
        final resumeAt = position;
        if (!await _openFreshLink()) return;
        if (resumeAt > Duration.zero) await engine.seek(resumeAt);
      }
      await engine.play();
      _set(PlayerPhase.playing);
    } catch (_) {
      _fail(_couldNot);
    } finally {
      _busy = false;
    }
  }

  Future<void> pause() async {
    if (phase != PlayerPhase.playing) return;
    await engine.pause();
    _set(PlayerPhase.paused);
  }

  Future<void> seek(Duration to) async {
    position = to;
    final at = _linkAt;
    if (at != null && now().difference(at) >= linkLife && !_busy && !_closed) {
      // The old link would fail on the new byte range: renew it first.
      final wasPlaying = phase == PlayerPhase.playing;
      _busy = true;
      try {
        if (!await _openFreshLink()) return;
        await engine.seek(to);
        if (wasPlaying) {
          await engine.play();
          _set(PlayerPhase.playing);
        } else {
          _set(PlayerPhase.paused);
        }
      } catch (_) {
        _fail(_couldNot);
      } finally {
        _busy = false;
      }
      return;
    }
    await engine.seek(to);
    _notify();
  }

  /// Asks for a new link and opens it; one more try with another new link
  /// when opening fails (an expired or broken link).
  Future<bool> _openFreshLink() async {
    for (var attempt = 0;; attempt++) {
      _set(PlayerPhase.fetching);
      final Uri url;
      try {
        url = await repo.playUrl(recordingId);
      } on AppException catch (e) {
        _fail(e.message);
        return false;
      }
      _set(PlayerPhase.loading);
      try {
        duration = await engine.load(url).timeout(timeout);
        _linkAt = now();
        return true;
      } on TimeoutException {
        _fail(_couldNot);
        return false;
      } on AudioUnsupported {
        _fail(_format);
        return false;
      } catch (_) {
        if (attempt >= 1) {
          _fail(_couldNot);
          return false;
        }
      }
    }
  }

  void _set(PlayerPhase p) {
    phase = p;
    if (p != PlayerPhase.error) error = null;
    _notify();
  }

  void _fail(String message) {
    _linkAt = null;
    phase = PlayerPhase.error;
    error = message;
    _notify();
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final done = [for (final s in _subs) s.cancel(), engine.dispose()];
    await Future.wait(done);
  }

  @override
  void dispose() {
    unawaited(close());
    super.dispose();
  }
}

/// The play sheet. There is no download button: playback only.
Future<void> showRecordingPlayer(
  BuildContext context, {
  required RecordingsRepository repo,
  required CallRecording recording,
  AudioEngine Function()? engine,
}) =>
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => RecordingPlayerSheet(repo: repo, recording: recording, engine: (engine ?? JustAudioEngine.new)()),
    );

class RecordingPlayerSheet extends StatefulWidget {
  final RecordingsRepository repo;
  final CallRecording recording;
  final AudioEngine engine;
  const RecordingPlayerSheet({super.key, required this.repo, required this.recording, required this.engine});
  @override
  State<RecordingPlayerSheet> createState() => _RecordingPlayerSheetState();
}

class _RecordingPlayerSheetState extends State<RecordingPlayerSheet> {
  late final c = RecordingPlayerController(repo: widget.repo, engine: widget.engine, recordingId: widget.recording.recordingId!);

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  String _t(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final r = widget.recording;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: ListenableBuilder(
          listenable: c,
          builder: (context, _) {
            final total = c.duration ?? Duration(seconds: r.durationSeconds ?? 0);
            final max = total.inMilliseconds <= 0 ? 1.0 : total.inMilliseconds.toDouble();
            final at = c.position.inMilliseconds.clamp(0, max.toInt()).toDouble();
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(r.leadName ?? 'Call recording', style: Theme.of(context).textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text([r.staffName, if (r.at != null) istTime(r.at!)].whereType<String>().join(' · '),
                  style: TextStyle(color: context.colors.muted)),
              const SizedBox(height: 12),
              Row(children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: c.busy
                      ? const Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(strokeWidth: 3))
                      : IconButton(
                          tooltip: c.phase == PlayerPhase.playing ? 'Pause' : 'Play',
                          iconSize: 36,
                          icon: Icon(c.phase == PlayerPhase.playing ? Icons.pause_circle : Icons.play_circle),
                          onPressed: c.phase == PlayerPhase.playing ? c.pause : c.play,
                        ),
                ),
                Expanded(
                  child: Slider(
                    value: at,
                    max: max,
                    onChanged: c.duration == null ? null : (v) => c.seek(Duration(milliseconds: v.round())),
                  ),
                ),
                Text('${_t(c.position)} / ${_t(total)}'),
              ]),
              if (c.error != null)
                Row(children: [
                  Icon(Icons.error_outline, color: context.colors.dangerText, size: 18),
                  const SizedBox(width: 8),
                  Expanded(child: Text(c.error!)),
                  TextButton(onPressed: c.play, child: const Text('Try again')),
                ]),
            ]);
          },
        ),
      ),
    );
  }
}
