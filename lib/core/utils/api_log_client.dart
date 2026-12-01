import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Prints every Supabase request and response to the console.
/// Used in debug builds only (see main.dart): responses hold customer data.
/// Headers are never printed; passwords and tokens are replaced by ***.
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
      _print(() => '$head (${watch.elapsedMilliseconds} ms)${_range(res)}'
          '${bytes.isEmpty ? '' : '\n${_pretty(utf8.decode(bytes, allowMalformed: true))}'}');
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
      _print(() => '[API #$id] ✗ $label (${watch.elapsedMilliseconds} ms) ${_hideTokens('$e')}');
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
    return _hideTokens('${url.path}?$query');
  }

  String _requestBody(http.BaseRequest r) =>
      r is http.Request && r.body.isNotEmpty ? '\n${_pretty(r.body)}' : '';

  String _pretty(String text) {
    try {
      return _hideTokens(const JsonEncoder.withIndent('  ').convert(_redact(jsonDecode(text))));
    } catch (_) {
      return _hideTokens(text);
    }
  }

  Object? _redact(Object? v) => switch (v) {
        Map() => {
            for (final e in v.entries)
              // "code" is also the error code of a failed call: numbers and short codes are useful there.
              '${e.key}': _isSecret('${e.key}', e.value, v) ? '***' : _redact(e.value),
          },
        List() => [for (final x in v) _redact(x)],
        _ => v,
      };

  bool _isSecret(String key, Object? value, Map<dynamic, dynamic> parent) {
    if (value == null || !_secretKeys.contains(key.toLowerCase())) return false;
    return !(key == 'code' && (parent.containsKey('message') || parent.containsKey('msg')));
  }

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
