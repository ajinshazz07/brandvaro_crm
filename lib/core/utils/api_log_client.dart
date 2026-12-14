import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Prints every Supabase request and response to the console.
/// Used in debug builds only (see main.dart). Headers are never printed.
/// Passwords and tokens, and customer data (names, phones, emails, free text),
/// are replaced by ***.
class ApiLogClient extends http.BaseClient {
  final http.Client _inner;
  final void Function(String line) _log;
  int _next = 1;

  ApiLogClient({http.Client? inner, void Function(String line)? log})
      : _inner = inner ?? http.Client(),
        _log = log ?? debugPrint;

  static const _maxLine = 900; // Android cuts longer log lines

  static const _secretKeys = {
    'password', 'current_password', 'access_token', 'refresh_token', 'provider_token', 'provider_refresh_token',
    'token', 'token_hash', 'hashed_token', 'id_token', 'apikey', 'api_key', 'authorization', 'secret', 'code',
    'auth_code', 'code_verifier', 'code_challenge', 'nonce', 'captcha_token',
  };
  /// Customer or staff details.
  static const _personalKeys = {
    'name', 'full_name', 'first_name', 'last_name', 'customer_name', 'staff_name', 'manager_name', 'display_name',
    'phone', 'phone_number', 'mobile', 'email', 'address', 'city', 'remarks', 'final_remark', 'text', 'description', 'title', 'body',
    'notes', 'note', 'p_search', 'raw_payload', 'lead_source_metadata', 'user_metadata', 'identities', 'identity_data', 'payload',
  };

  /// Answers that carry private links or call passes: never printed.
  static final _hiddenAnswer = RegExp(r'/functions/v1/(get-recording-url|livekit-call)$');

  /// Here `name` is a dealership or branch, not a person.
  static final _businessPath = RegExp(r'/rest/v1/(branches|clients)$');

  static final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.-]+');
  static final _phone = RegExp(r'(?<![\w.:-])\+?\d(?:[ -]?\d){9,13}(?![\w.:-])');
  static final _rowDump = RegExp(r'(Failing row contains|Key) \(.*', dotAll: true);
  static final _like = RegExp(r'(i?like)\.[^,)&]*');
  static final _personalFilter =
      RegExp(r'\b(name|phone|email|remarks|city)(=|\.)(not\.)?(eq|neq|in|is|match|imatch)\.[^,)&]*');

  static final _jwt = RegExp(r'eyJ[\w-]{8,}\.[\w-]+\.[\w-]*');
  static final _key = RegExp(r'sb_(secret|publishable)_[\w-]+');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final id = _next++;
    final label = '${request.method} ${_path(request.url)}';
    _print(() => '[API #$id] → $label${_requestBody(request)}');
    final watch = Stopwatch()..start();
    try {
      final res = await _inner.send(request);
      final type = res.headers['content-type'] ?? '';
      final isText = type.contains('json') || (type.startsWith('text/') && !type.contains('event-stream'));
      final head = '[API #$id] ← ${res.statusCode} $label';
      if (!isText) {
        _print(() => '$head (${watch.elapsedMilliseconds} ms)${_range(res)}');
        return res;
      }
      // The body can be read once, so read it here and hand on a copy.
      final bytes = await res.stream.toBytes();
      final hidden = _hiddenAnswer.hasMatch(request.url.path);
      _print(() => '$head (${watch.elapsedMilliseconds} ms)${_range(res)}'
          '${bytes.isEmpty ? '' : hidden ? ' (answer hidden: private link or call pass)' : '\n${_pretty(utf8.decode(bytes, allowMalformed: true), request.url)}'}');
      return http.StreamedResponse(
        http.ByteStream.fromBytes(bytes),
        res.statusCode,
        contentLength: res.contentLength,
        request: res.request,
        headers: res.headers,
        isRedirect: res.isRedirect,
        persistentConnection: res.persistentConnection,
        reasonPhrase: res.reasonPhrase,
      );
    } catch (e) {
      _print(() => '[API #$id] ✗ $label (${watch.elapsedMilliseconds} ms) ${_hideLoose(e is http.ClientException ? e.message : '${e.runtimeType}')}');
      rethrow;
    }
  }

  @override
  void close() => _inner.close();

  String _range(http.BaseResponse res) {
    final r = res.headers['content-range'];
    return r == null ? '' : ' rows $r';
  }

  String _path(Uri url) {
    if (url.query.isEmpty) return url.path;
    final parts = url.query.split('&').map((p) {
      final name = p.split('=').first;
      return _secretKeys.contains(name.toLowerCase()) ? '$name=***' : p;
    });
    var query = parts.join('&');
    try {
      query = Uri.decodeQueryComponent(query);
    } catch (_) {
      // Show it encoded.
    }
    query = query
        .replaceAllMapped(_like, (m) => '${m[1]}.***')
        .replaceAllMapped(_personalFilter, (m) => '${m[1]}${m[2]}${m[3] ?? ''}${m[4]}.***');
    return _hideLoose('${url.path}?$query');
  }

  String _requestBody(http.BaseRequest r) =>
      r is http.Request && r.body.isNotEmpty ? '\n${_pretty(r.body, r.url)}' : '';

  String _pretty(String text, Uri url) {
    try {
      return _hideTokens(const JsonEncoder.withIndent('  ')
          .convert(_redact(jsonDecode(text), _businessPath.hasMatch(url.path))));
    } catch (_) {
      return _hideLoose(text);
    }
  }

  Object? _redact(Object? v, bool business) => switch (v) {
        Map() => {
            for (final e in v.entries)
              // "code" is also the error code of a failed call: numbers and short codes are useful there.
              '${e.key}': _isSecret('${e.key}', e.value, v) || _isPersonal('${e.key}', e.value, business)
                  ? '***'
                  : _redact(e.value, business),
          },
        List() => [for (final x in v) _redact(x, business)],
        String() => _hideLoose(v),
        _ => v,
      };

  bool _isSecret(String key, Object? value, Map<dynamic, dynamic> parent) {
    if (value == null || !_secretKeys.contains(key.toLowerCase())) return false;
    return !(key == 'code' && (parent.containsKey('message') || parent.containsKey('msg')));
  }

  bool _isPersonal(String key, Object? value, bool business) {
    if (value == null || !_personalKeys.contains(key.toLowerCase())) return false;
    return !(business && key == 'name');
  }

  /// Text that may carry personal data outside a known field.
  String _hideLoose(String s) => _hideTokens(s)
      .replaceAllMapped(_rowDump, (m) => '${m[1]} ***')
      .replaceAll(_email, '***')
      .replaceAll(_phone, '***');

  String _hideTokens(String s) => s.replaceAll(_jwt, '***').replaceAll(_key, '***');

  /// Logging must never break a request.
  void _print(String Function() build) {
    try {
      for (final line in build().split('\n')) {
        for (var i = 0; i == 0 || i < line.length; i += _maxLine) {
          _log(line.substring(i, i + _maxLine > line.length ? line.length : i + _maxLine));
        }
      }
    } catch (_) {}
  }
}
