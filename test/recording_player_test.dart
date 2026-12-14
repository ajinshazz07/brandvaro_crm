import 'dart:async';

import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/features/recordings/recording_player.dart';
import 'package:auto_lead_pro/repositories/recordings_repository.dart';
import 'package:flutter_test/flutter_test.dart';

class Repo extends RecordingsRepository {
  int asks = 0;
  AppException? fail;
  @override
  Future<Uri> playUrl(String recordingId) async {
    asks++;
    if (fail != null) throw fail!;
    return Uri.parse('https://x.supabase.co/storage/v1/object/sign/a.ogg?token=SECRET$asks');
  }
}

class Engine implements AudioEngine {
  final loaded = <Uri>[];
  final seeks = <Duration>[];
  int plays = 0, pauses = 0;
  bool disposed = false;

  /// Failures for the next loads, in order.
  final failures = <Object>[];
  Completer<void>? hang;
  final _ended = StreamController<void>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final errors_ = StreamController<Object>.broadcast();
  @override
  Stream<Object> get errors => errors_.stream;

  @override
  Future<Duration?> load(Uri url) async {
    loaded.add(url);
    if (hang != null) await hang!.future;
    if (failures.isNotEmpty) throw failures.removeAt(0);
    return const Duration(seconds: 75);
  }

  @override
  Future<void> play() async => plays++;
  @override
  Future<void> pause() async => pauses++;
  @override
  Future<void> seek(Duration d) async => seeks.add(d);
  @override
  Stream<Duration> get positions => _position.stream;
  @override
  Stream<void> get ended => _ended.stream;
  @override
  Future<void> dispose() async => disposed = true;
}

void main() {
  late Repo repo;
  late Engine engine;
  late DateTime clock;
  RecordingPlayerController make() =>
      RecordingPlayerController(repo: repo, engine: engine, recordingId: 'rec-1', now: () => clock);

  setUp(() {
    repo = Repo();
    engine = Engine();
    clock = DateTime(2026, 12, 14, 10);
  });

  test('Play fetches one link, loads it and plays', () async {
    final c = make();
    await c.play();
    expect(repo.asks, 1);
    expect(engine.loaded, hasLength(1));
    expect(engine.plays, 1);
    expect(c.phase, PlayerPhase.playing);
    expect(c.duration, const Duration(seconds: 75));
  });

  test('pause and play within the link time asks for no new link', () async {
    final c = make();
    await c.play();
    await c.pause();
    expect(c.phase, PlayerPhase.paused);
    clock = clock.add(const Duration(minutes: 4));
    await c.play();
    expect(repo.asks, 1);
    expect(engine.plays, 2);
  });

  test('play after the link expired fetches a fresh one and continues where it stopped', () async {
    final c = make();
    await c.play();
    c.position = const Duration(seconds: 30);
    await c.pause();
    clock = clock.add(const Duration(seconds: 291));
    await c.play();
    expect(repo.asks, 2);
    expect(engine.loaded, hasLength(2));
    expect(engine.seeks.last, const Duration(seconds: 30));
    expect(c.phase, PlayerPhase.playing);
    expect(c.error, isNull);
  });

  test('moving the slider after the link expired renews it, seeks there and keeps playing', () async {
    final c = make();
    await c.play();
    clock = clock.add(const Duration(seconds: 291));
    await c.seek(const Duration(seconds: 50));
    expect(repo.asks, 2);
    expect(engine.loaded, hasLength(2));
    expect(engine.seeks.last, const Duration(seconds: 50));
    expect(c.phase, PlayerPhase.playing);
    expect(engine.plays, 2);
  });

  test('moving the slider while paused, after expiry, renews and stays paused', () async {
    final c = make();
    await c.play();
    await c.pause();
    clock = clock.add(const Duration(seconds: 291));
    await c.seek(const Duration(seconds: 20));
    expect(repo.asks, 2);
    expect(engine.seeks.last, const Duration(seconds: 20));
    expect(c.phase, PlayerPhase.paused);
  });

  test('an error while playing is shown, and Play then fetches a fresh link', () async {
    final c = make();
    await c.play();
    engine.errors_.add(Exception('403 from storage'));
    await Future<void>.delayed(Duration.zero);
    expect(c.phase, PlayerPhase.error);
    expect(c.error, isNotNull);
    await c.play();
    expect(repo.asks, 2);
    expect(c.phase, PlayerPhase.playing);
  });

  test('a load error retries once with a fresh link before showing an error', () async {
    engine.failures.add(const AudioLoadFailed());
    final c = make();
    await c.play();
    expect(repo.asks, 2);
    expect(c.phase, PlayerPhase.playing);

    final c2 = RecordingPlayerController(repo: repo, engine: Engine()..failures.addAll([const AudioLoadFailed(), const AudioLoadFailed()]), recordingId: 'r', now: () => clock);
    await c2.play();
    expect(c2.phase, PlayerPhase.error);
    expect(c2.error, "Couldn't load the recording. Try again.");
  });

  test('a format this phone cannot play says so', () async {
    engine.failures.add(const AudioUnsupported());
    final c = make();
    await c.play();
    expect(c.error, "This phone can't play this recording format.");
    expect(repo.asks, 1, reason: 'a new link would not help');
  });

  test('loading longer than the time limit gives up (15 seconds in the app)', () async {
    expect(RecordingPlayerController.loadTimeout, const Duration(seconds: 15));
    engine.hang = Completer();
    final c = RecordingPlayerController(
        repo: repo, engine: engine, recordingId: 'rec-1', now: () => clock, timeout: const Duration(milliseconds: 20));
    await c.play();
    expect(c.phase, PlayerPhase.error);
    expect(c.error, "Couldn't load the recording. Try again.");
  });

  test('still being processed', () async {
    repo.fail = const AppException('The recording is still being processed.');
    final c = make();
    await c.play();
    expect(c.phase, PlayerPhase.error);
    expect(c.error, 'The recording is still being processed.');
  });

  test('closing disposes the player', () async {
    final c = make();
    await c.play();
    await c.close();
    expect(engine.disposed, isTrue);
  });

  test('the link never appears in what the screen can read', () async {
    final c = make();
    await c.play();
    expect('${c.phase} ${c.error} ${c.position} ${c.duration}', isNot(contains('SECRET')));
  });
}
