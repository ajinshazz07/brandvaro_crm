import 'dart:async';

import 'package:flutter/foundation.dart';

/// Build with --dart-define=APP_CALLS=true to show the "App call" button.
/// Off by default: customers need a way to join before staff can use it.
const appCallsEnabled = bool.fromEnvironment('APP_CALLS');

/// Testing only (--dart-define=CALL_PILOT=true): lets the caller copy the
/// customer's join pass so a second device can answer.
const _callPilot = bool.fromEnvironment('CALL_PILOT');

/// The pilot copy button never works in a release build, whatever the flag.
bool pilotAllowed({required bool pilot, required bool release}) => pilot && !release;

final callPilotAllowed = pilotAllowed(pilot: _callPilot, release: kReleaseMode);

/// What the CRM's `livekit-call` function returns for one call attempt.
/// Both passes work for this call's room only and expire after 30 minutes.
class CallPass {
  final String url, room, attemptId, staffToken, customerToken;
  const CallPass({required this.url, required this.room, required this.attemptId, required this.staffToken, required this.customerToken});

  factory CallPass.fromJson(Map<String, dynamic> j) {
    String need(String k) {
      final v = j[k];
      if (v is String && v.isNotEmpty) return v;
      throw const FormatException('The call server sent an incomplete answer.');
    }

    return CallPass(
      url: need('url'),
      room: need('room'),
      attemptId: need('call_attempt_id'),
      staffToken: need('staff_token'),
      customerToken: need('customer_token'),
    );
  }
}

enum LineEvent { otherJoined, otherLeft, dropped }

/// The live audio connection. The call screen only knows this, so tests fake it.
abstract class CallLine {
  Stream<LineEvent> get events;

  /// Joins the room with the microphone on. Throws AppException with a
  /// message that is safe to show.
  Future<void> connect(CallPass pass);
  Future<void> setMuted(bool muted);
  Future<void> setSpeaker(bool on);
  Future<void> hangUp();
}
