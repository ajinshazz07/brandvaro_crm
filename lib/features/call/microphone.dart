import 'package:flutter/services.dart';

/// Asks Android for the microphone (see CallRecordingsChannel.kt). Returns
/// false when refused or when the platform cannot answer.
Future<bool> askMicrophone() async {
  try {
    return await const MethodChannel('com.brandvaro.app/call_recordings')
            .invokeMethod<bool>('requestPermission', {'kind': 'microphone'}) ??
        false;
  } catch (_) {
    return false;
  }
}
