import 'dart:async';

import 'package:livekit_client/livekit_client.dart';

import '../../core/api.dart';
import 'call_line.dart';
import 'microphone.dart';

/// [CallLine] over LiveKit. The call server records the room, not the phone.
class LiveKitLine implements CallLine {
  final Future<bool> Function() _askMicrophone;
  LiveKitLine({Future<bool> Function()? askMicrophone}) : _askMicrophone = askMicrophone ?? _defaultAsk;
  static Future<bool> _defaultAsk() => askMicrophone();

  final _events = StreamController<LineEvent>.broadcast();
  Room? _room;
  EventsListener<RoomEvent>? _listener;

  /// Set by hangUp: a connect still in flight must not go live afterwards.
  var _closed = false;

  @override
  Stream<LineEvent> get events => _events.stream;

  // The recorder joins hidden; only the customer counts as "the other side".
  bool _isCustomer(Participant p) => p.identity.startsWith('customer-');

  @override
  Future<void> connect(CallPass pass) async {
    if (!await _askMicrophone()) {
      throw const AppException('Allow microphone access in Settings to make app calls.');
    }
    _closed = false;
    try {
      // The phone may still prefer the loudspeaker from an earlier call.
      await AudioManager.instance.setSpeakerOutputPreferred(false, force: false);
    } catch (_) {}
    final room = Room(roomOptions: const RoomOptions(adaptiveStream: false, dynacast: false));
    _room = room;
    _listener = room.createListener()
      ..on<ParticipantConnectedEvent>((e) {
        if (_isCustomer(e.participant)) _events.add(LineEvent.otherJoined);
      })
      ..on<ParticipantDisconnectedEvent>((e) {
        if (_isCustomer(e.participant)) _events.add(LineEvent.otherLeft);
      })
      ..on<RoomDisconnectedEvent>((_) => _events.add(LineEvent.dropped));
    try {
      await room.connect(pass.url, pass.staffToken).timeout(const Duration(seconds: 20));
      if (_closed) throw const _Cancelled();
      await room.localParticipant?.setMicrophoneEnabled(true);
      if (_closed) throw const _Cancelled();
    } on _Cancelled {
      // Hung up while connecting: make sure this room is gone.
      await room.disconnect();
      await room.dispose();
      throw const AppException('The call was ended.');
    } on TimeoutException {
      await hangUp();
      throw const AppException('The call server did not respond. Retry.');
    } catch (_) {
      await hangUp();
      throw const AppException('Could not connect the call. Check your network and try again.');
    }
    if (room.remoteParticipants.values.any(_isCustomer)) _events.add(LineEvent.otherJoined);
  }

  @override
  Future<void> setMuted(bool muted) async => _room?.localParticipant?.setMicrophoneEnabled(!muted);

  @override
  Future<void> setSpeaker(bool on) async => AudioManager.instance.setSpeakerOutputPreferred(on, force: true);

  @override
  Future<void> hangUp() async {
    _closed = true;
    final room = _room, listener = _listener;
    _room = null;
    _listener = null;
    await listener?.dispose(); // first, so our own hang-up is not reported as a drop
    await room?.disconnect();
    await room?.dispose();
  }
}

class _Cancelled implements Exception {
  const _Cancelled();
}
