import 'package:auto_lead_pro/features/call/call_line.dart';
import 'package:auto_lead_pro/core/api.dart';
import 'package:auto_lead_pro/features/call/livekit_line.dart';
import 'package:auto_lead_pro/features/call/microphone.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> fullPass() => {
      'url': 'wss://calls.example.com',
      'room': 'crm-a1',
      'call_attempt_id': 'a1',
      'staff_token': 'st',
      'customer_token': 'ct',
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the microphone is asked for through the app channel', () async {
    const channel = MethodChannel('com.brandvaro.app/call_recordings');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      return false;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    expect(await askMicrophone(), isFalse);
    expect(calls.single.method, 'requestPermission');
    expect(calls.single.arguments, {'kind': 'microphone'});
  });

  test('LiveKit line: microphone refused → readable message, no room joined', () async {
    final line = LiveKitLine(askMicrophone: () async => false);
    final pass = CallPass.fromJson(fullPass());
    await expectLater(line.connect(pass),
        throwsA(isA<AppException>().having((e) => e.message, 'message', 'Allow microphone access in Settings to make app calls.')));
    await line.hangUp(); // nothing to close
  });

  group('CallPass', () {
    test('a full answer from livekit-call is read', () {
      final p = CallPass.fromJson(fullPass());
      expect([p.url, p.room, p.attemptId, p.staffToken, p.customerToken], ['wss://calls.example.com', 'crm-a1', 'a1', 'st', 'ct']);
    });

    for (final k in fullPass().keys) {
      test('missing $k: "incomplete answer"', () {
        final j = fullPass()..remove(k);
        expect(() => CallPass.fromJson(j),
            throwsA(isA<FormatException>().having((e) => e.message, 'message', 'The call server sent an incomplete answer.')));
      });
    }
  });

  group('flags', () {
    test('the pilot join-pass copy is never allowed in a release build', () {
      expect(pilotAllowed(pilot: true, release: true), isFalse);
      expect(pilotAllowed(pilot: true, release: false), isTrue);
      expect(pilotAllowed(pilot: false, release: false), isFalse);
    });

    test('both are off unless the build turns them on', () {
      expect(appCallsEnabled, isFalse);
      expect(callPilotAllowed, isFalse);
    });
  });
}
