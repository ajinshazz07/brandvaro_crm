import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('com.brandvaro.app/call_recordings');

/// Asks Android for the microphone (see CallRecordingsChannel.kt). Returns
/// false when refused or when the platform cannot answer.
/// On other platforms the call library asks when it opens the microphone.
Future<bool> askMicrophone() async {
  if (defaultTargetPlatform != TargetPlatform.android) return true;
  try {
    return await _channel.invokeMethod<bool>('requestPermission', {'kind': 'microphone'}) ?? false;
  } catch (_) {
    return false;
  }
}

/// Keeps the screen from turning off (Android) while a call screen is open,
/// so the microphone is not cut when the phone would otherwise sleep.
Future<void> keepScreenOn(bool on) async {
  if (defaultTargetPlatform != TargetPlatform.android) return;
  try {
    await _channel.invokeMethod<void>('keepScreenOn', {'on': on});
  } catch (_) {}
}
