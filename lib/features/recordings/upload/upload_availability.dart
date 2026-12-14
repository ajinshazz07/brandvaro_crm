import 'package:http/http.dart' as http;

/// Whether the server's upload-call-recording function is deployed yet. Until
/// it is (404), the app does not offer phone recording uploads.
class UploadAvailability {
  final String baseUrl, apiKey;
  final DateTime Function() _now;
  final http.Client _client;
  (bool, DateTime)? _known;

  UploadAvailability({required this.baseUrl, required this.apiKey, DateTime Function()? now, http.Client? client})
      : _now = now ?? DateTime.now,
        _client = client ?? http.Client();

  static const _keep = Duration(hours: 1);

  Future<bool> available() async {
    final known = _known;
    if (known != null && _now().difference(known.$2) < _keep) return known.$1;
    try {
      final res = await _client
          .send(http.Request('OPTIONS', Uri.parse('$baseUrl/functions/v1/upload-call-recording'))..headers['apikey'] = apiKey)
          .timeout(const Duration(seconds: 10));
      await res.stream.drain<void>();
      if (res.statusCode >= 500) return false; // try again next time
      final yes = res.statusCode != 404;
      _known = (yes, _now());
      return yes;
    } catch (_) {
      return false; // no network: try again next time
    }
  }
}
