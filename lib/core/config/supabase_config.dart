import 'dart:convert';

/// Connection settings for the EXISTING Supabase project (shared with the web app).
/// Values come from the build, never from source:
///
///   flutter run --dart-define-from-file=env/supabase.json
///
/// Only the PUBLIC publishable/anon key belongs in the app.
class SupabaseConfig {
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Web page that finishes a password reset. Same page the web app uses.
  static const passwordResetUrl = String.fromEnvironment(
    'PASSWORD_RESET_URL',
    defaultValue: 'https://app.brandvaro.com/reset-password',
  );

  static const appVersion = '1.0.0';

  /// Null when the settings are usable, otherwise what is wrong.
  static String? problem({String url = SupabaseConfig.url, String key = SupabaseConfig.publishableKey}) {
    if (url.isEmpty || key.isEmpty) {
      return 'Supabase settings are missing.\n'
          'Run with --dart-define-from-file=env/supabase.json';
    }
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return 'SUPABASE_URL is not a valid https address.';
    if (isSecretKey(key)) return 'A secret key was supplied. Use the publishable (anon) key only.';
    return null;
  }

  /// Guards against shipping a key that bypasses row level security.
  static bool isSecretKey(String key) {
    if (key.startsWith('sb_secret_')) return true;
    final parts = key.split('.');
    if (parts.length != 3) return false;
    try {
      final claims = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      return claims is Map && claims['role'] != 'anon';
    } catch (_) {
      return false;
    }
  }
}
