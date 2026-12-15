import 'package:auto_lead_pro/features/recordings/upload/phone_audio.dart';
import 'package:auto_lead_pro/models/saved_call.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final tap = DateTime(2026, 12, 15, 10, 0);
final call = SavedCall(
    attemptId: 'a1', leadId: 'L', phone: '+91 98765 43210', outcome: 'Interested', startedAt: tap, savedAt: tap.add(const Duration(minutes: 6)));

PhoneAudio audio(String name,
        {String path = 'Recordings/Call/', Duration after = const Duration(minutes: 5), int seconds = 240, int size = 2000000}) =>
    PhoneAudio(
      uri: 'content://media/external/audio/media/${name.hashCode}',
      name: name,
      relativePath: path,
      sizeBytes: size,
      durationMs: seconds * 1000,
      addedMs: tap.add(after).millisecondsSinceEpoch,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('rankCandidates', () {
    test('a file named with the lead number beats a closer one without it', () {
      final withNumber = audio('Call recording Ravi_+919876543210_20261215.m4a', after: const Duration(minutes: 6));
      final closer = audio('Call recording 20261215_100400.m4a', after: const Duration(minutes: 4));
      expect(rankCandidates([closer, withNumber], call).first, withNumber);
    });

    test('otherwise the one closest to the call comes first', () {
      final far = audio('Call_a.m4a', after: const Duration(minutes: 9));
      final near = audio('Call_b.m4a', after: const Duration(minutes: 5));
      expect(rankCandidates([far, near], call), [near, far]);
    });

    test('drops voice notes, music and downloads', () {
      expect(rankCandidates([audio('PTT-20261215-WA0003.opus', path: 'Android/media/com.whatsapp/WhatsApp/Media/WhatsApp Voice Notes/')], call), isEmpty);
      expect(rankCandidates([audio('song.mp3', path: 'Music/')], call), isEmpty);
      expect(rankCandidates([audio('recording.m4a', path: 'Download/')], call), isEmpty);
    });

    test('a file over 25 MB is still offered (Upload then explains the limit)', () {
      expect(rankCandidates([audio('Call_big.m4a', size: 25 * 1024 * 1024 + 1)], call).single.name, 'Call_big.m4a');
    });

    test('drops clips under 3 seconds and recordings from before the Call tap', () {
      expect(rankCandidates([audio('Call_short.m4a', seconds: 2)], call), isEmpty);
      expect(rankCandidates([audio('Call_previous.m4a', after: const Duration(minutes: -10))], call), isEmpty);
    });

    test("back-to-back calls: the previous call's recording, finished just before the tap, is not offered", () {
      final previous = audio('Call_20261215_095900.m4a', after: const Duration(seconds: -60));
      final current = audio('Call_20261215_100500.m4a', after: const Duration(minutes: 5));
      expect(rankCandidates([previous, current], call), [current]);
    });

    test('with a Call tap, the earliest file after the tap comes first', () {
      final first = audio('Call_1.m4a', after: const Duration(minutes: 5));
      final later = audio('Call_2.m4a', after: const Duration(minutes: 9));
      expect(rankCandidates([later, first], call), [first, later]);
    });

    test('a call logged without a Call tap looks back 15 minutes before saving', () {
      final logged = SavedCall(attemptId: 'a', leadId: 'L', phone: '', outcome: 'Connected', startedAt: tap, savedAt: tap);
      final before = audio('Call_x.m4a', after: const Duration(minutes: -12));
      expect(rankCandidates([before], logged), [before]);
      expect(searchFrom(logged), tap.subtract(const Duration(minutes: 15)));
      expect(searchFrom(call), tap.subtract(const Duration(seconds: 10)));
    });

    test('call-recorder folders of common phones are recognised', () {
      for (final p in ['Recordings/Call/', 'MIUI/sound_recorder/call_rec/', 'Recordings/Call recordings/', 'Music/Recordings/Call Recordings/']) {
        expect(audio('x.m4a', path: p).looksLikeCallRecording, isTrue, reason: p);
      }
    });
  });

  group('RecordingFinder', () {
    const channel = MethodChannel('com.brandvaro.app/call_recordings');
    late List<MethodCall> calls;
    setUp(() {
      calls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        if (c.method == 'copyToCache') return '/cache/recordings/x.m4a';
        return [
          {
            'uri': 'content://1',
            'name': 'Call_+919876543210.m4a',
            'relativePath': 'Recordings/Call/',
            'sizeBytes': 1000,
            'durationMs': 60000,
            'addedMs': tap.add(const Duration(minutes: 5)).millisecondsSinceEpoch,
          }
        ];
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

    test('near asks the phone for the call window and ranks the answer', () async {
      final f = RecordingFinder(permission: () async => true);
      final found = await f.near(call);
      expect(calls.single.method, 'find');
      expect(calls.single.arguments, {
        'fromMs': tap.subtract(const Duration(seconds: 10)).millisecondsSinceEpoch,
        'toMs': call.savedAt.add(const Duration(minutes: 10)).millisecondsSinceEpoch,
      });
      expect(found.single.name, 'Call_+919876543210.m4a');
      expect(found.single.sizeBytes, 1000);
    });

    test('permission denied: nothing found, and it says so', () async {
      final f = RecordingFinder(permission: () async => false);
      expect(await f.near(call), isEmpty);
      expect(f.permissionDenied, isTrue);
      expect(calls, isEmpty);
    });

    test('by default it asks Android for audio-file access', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        return true;
      });
      expect(await RecordingFinder().ensurePermission(), isTrue);
      expect(calls.single.method, 'requestPermission');
      expect(calls.single.arguments, {'kind': 'audio_files'});
    });

    test('copy returns the cached file path', () async {
      final f = RecordingFinder(permission: () async => true);
      final a = (await f.near(call)).single;
      expect(await f.copy(a), '/cache/recordings/x.m4a');
      expect(calls.last.arguments, {'uri': 'content://1'});
    });

    test("around lists usable recordings from this call's Call tap to 2 hours after saving, newest first", () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
        calls.add(c);
        PhoneAudio a(String n, int min, {String path = 'Recordings/Call/'}) => audio(n, path: path, after: Duration(minutes: min));
        Map<String, Object> m(PhoneAudio x) =>
            {'uri': x.uri, 'name': x.name, 'relativePath': x.relativePath, 'sizeBytes': x.sizeBytes, 'durationMs': x.durationMs, 'addedMs': x.addedMs};
        return [m(a('Call_1.m4a', 5)), m(a('Call_2.m4a', 30)), m(a('voice.m4a', 20, path: 'WhatsApp/Media/'))];
      });
      final found = await RecordingFinder(permission: () async => true).around(call);
      expect(calls.single.arguments, {
        'fromMs': tap.subtract(const Duration(seconds: 10)).millisecondsSinceEpoch,
        'toMs': call.savedAt.add(const Duration(hours: 2)).millisecondsSinceEpoch,
      });
      expect(found.map((x) => x.name), ['Call_2.m4a', 'Call_1.m4a']);
    });

    test('recent lists call recordings of the last day, newest first', () async {
      final f = RecordingFinder(permission: () async => true, now: () => tap.add(const Duration(hours: 1)));
      final list = await f.recent(const Duration(hours: 24));
      expect(calls.single.arguments['fromMs'], tap.add(const Duration(hours: 1)).subtract(const Duration(hours: 24)).millisecondsSinceEpoch);
      expect(list, hasLength(1));
    });
  });

  group('audioContentType', () {
    List<int> head(List<int> start) => [...start, ...List.filled(16, 0)];
    test('labels the formats the CRM stores by their first bytes', () {
      expect(audioContentType(head([0, 0, 0, 0x18, ...'ftypM4A '.codeUnits]), 'a.m4a'), 'audio/mp4');
      expect(audioContentType(head('OggS'.codeUnits), 'a.ogg'), 'audio/ogg');
      expect(audioContentType(head('ID3'.codeUnits), 'a.mp3'), 'audio/mpeg');
      expect(audioContentType(head([0xff, 0xfb]), 'a.mp3'), 'audio/mpeg');
      expect(audioContentType(head([0xff, 0xf1]), 'a.aac'), 'audio/aac');
      expect(audioContentType(head([0xff, 0xf1]), 'cache-copy.audio'), 'audio/aac', reason: 'ADTS by its header, not its name');
      expect(audioContentType(head([0xff, 0xfb]), 'a.aac'), 'audio/mpeg', reason: 'MP3 frame by its header, whatever the name');
      expect(audioContentType(head([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WAVE'.codeUnits]), 'a.wav'), 'audio/wav');
      expect(audioContentType(head([0x1a, 0x45, 0xdf, 0xa3]), 'a.webm'), 'audio/webm');
    });
    test('AMR, 3GP, other files and short files have no type', () {
      expect(audioContentType(head('#!AMR\n'.codeUnits), 'a.amr'), isNull);
      expect(audioContentType(head([0, 0, 0, 0x18, ...'ftyp3gp4'.codeUnits]), 'a.3gp'), isNull);
      expect(audioContentType(head([7, 7, 7, 7]), 'a.m4a'), isNull);
      expect(audioContentType(head([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WEBP'.codeUnits]), 'a.wav'), isNull, reason: 'RIFF but not WAVE');
      expect(audioContentType([0xff, 0xfb], 'a.mp3'), isNull);
    });
  });
}
