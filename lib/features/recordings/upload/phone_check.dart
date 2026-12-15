import 'phone_audio.dart';

/// Whether call recordings from this phone can be attached to calls.
enum PhoneCheck { works, wrongFormat, noRecordingsYet, googleDialer, noAccess, couldNotCheck }

class PhoneCheckResult {
  final PhoneCheck verdict;
  final int recentRecordings;
  final String dialer;
  const PhoneCheckResult(this.verdict, {this.recentRecordings = 0, this.dialer = ''});

  String get message => switch (verdict) {
        PhoneCheck.works => 'Call recordings on this phone can be attached. Found $recentRecordings in the last 7 days.',
        PhoneCheck.wrongFormat => "This phone saves call recordings as AMR or 3GP, which the CRM can't store. "
            "If your Phone app's recording settings have M4A or MP3, choose it, make a test call, then check again.",
        PhoneCheck.noRecordingsYet => 'No call recordings found yet. Turn on automatic call recording in your Phone app '
            '(Settings → Record calls → all calls), make one test call, then check again.',
        PhoneCheck.googleDialer => googleDialerMessage,
        PhoneCheck.noAccess => 'The app needs access to audio files to find call recordings.',
        PhoneCheck.couldNotCheck => "Couldn't check this phone. Try again.",
      };
}

/// The Google Phone app keeps its call recordings inside its own app.
const googleDialerPackage = 'com.google.android.dialer';
const googleDialerMessage = "This phone uses the Google Phone app, which keeps call recordings private. "
    "They can't be attached from this phone. Ask your manager about a work phone.";

/// Checks, in this order: the Phone app, access to audio files, call
/// recordings of the last 7 days, and the format of the newest one.
Future<PhoneCheckResult> checkPhone(RecordingFinder finder) async {
  final dialer = await finder.dialer();
  if (dialer == googleDialerPackage) return PhoneCheckResult(PhoneCheck.googleDialer, dialer: dialer);
  if (!await finder.ensurePermission()) return PhoneCheckResult(PhoneCheck.noAccess, dialer: dialer);
  final found = await finder.recent(const Duration(days: 7));
  if (found.isEmpty) return PhoneCheckResult(PhoneCheck.noRecordingsYet, dialer: dialer);
  final type = await finder.typeOf(found.first);
  return PhoneCheckResult(type == null ? PhoneCheck.wrongFormat : PhoneCheck.works,
      recentRecordings: found.length, dialer: dialer);
}
