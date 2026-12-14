// One-off check of the call-recording server contract.
//
//   BV_EMAIL=... BV_PASSWORD=... dart run tool/probe_recordings.dart
//
// Signs in, calls each recording RPC once over the last 30 days, and prints
// only field NAMES and JSON TYPES, never values, phone numbers or URLs.
// Then signs out. Writes nothing to the database.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

Future<void> main() async {
  final email = Platform.environment['BV_EMAIL'] ?? '';
  final password = Platform.environment['BV_PASSWORD'] ?? '';
  if (email.isEmpty || password.isEmpty) {
    stderr.writeln('Set BV_EMAIL and BV_PASSWORD.');
    exit(64);
  }
  final cfg = jsonDecode(File('env/supabase.json').readAsStringSync()) as Map<String, dynamic>;
  final base = (cfg['SUPABASE_URL'] as String).replaceAll(RegExp(r'/$'), '');
  final key = cfg['SUPABASE_PUBLISHABLE_KEY'] as String;

  final login = await http.post(
    Uri.parse('$base/auth/v1/token?grant_type=password'),
    headers: {'apikey': key, 'Content-Type': 'application/json'},
    body: jsonEncode({'email': email, 'password': password}),
  );
  if (login.statusCode != 200) {
    stderr.writeln('Sign-in failed (${login.statusCode}).');
    exit(1);
  }
  final token = (jsonDecode(login.body) as Map)['access_token'] as String;
  final headers = {'apikey': key, 'Authorization': 'Bearer $token', 'Content-Type': 'application/json'};

  String day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  final ist = DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
  final from = day(ist.subtract(const Duration(days: 30)));
  final to = day(ist.add(const Duration(days: 1)));

  try {
    final calls = <String, Map<String, dynamic>>{
      'list_call_recordings': {'_from': from, '_to': to, '_limit': 1, '_offset': 0},
      'call_recording_summary': {'_from': from, '_to': to},
      'call_recording_filter_options': {'_from': from, '_to': to},
    };
    for (final e in calls.entries) {
      final res = await http.post(Uri.parse('$base/rest/v1/rpc/${e.key}'), headers: headers, body: jsonEncode(e.value));
      stdout.writeln('== ${e.key}  (sent: ${e.value.keys.join(', ')})  -> HTTP ${res.statusCode}');
      final body = jsonDecode(res.body.isEmpty ? 'null' : res.body);
      if (res.statusCode >= 300 && body is Map) {
        // PostgREST errors name parameters and signatures, not data.
        for (final k in ['code', 'message', 'hint', 'details']) {
          if (body[k] != null) stdout.writeln('  $k: ${body[k]}');
        }
      } else {
        stdout.writeln(_shape(body, '  '));
      }
    }

    final fake = _uuid();
    final res = await http.post(Uri.parse('$base/functions/v1/get-recording-url'),
        headers: headers, body: jsonEncode({'recording_id': fake}));
    final shape = _shape(jsonDecode(res.body.isEmpty ? 'null' : res.body), '  ');
    stdout.writeln('== get-recording-url (random id) -> HTTP ${res.statusCode}\n$shape');
  } finally {
    await http.post(Uri.parse('$base/auth/v1/logout'), headers: headers);
    stdout.writeln('Signed out.');
  }
}

String _shape(Object? v, String indent) {
  if (v is Map) {
    if (v.isEmpty) return '$indent{}';
    return v.entries.map((e) {
      final inner = e.value;
      if (inner is Map || (inner is List && inner.isNotEmpty && (inner.first is Map || inner.first is List))) {
        return '$indent${e.key}: ${_type(inner)}\n${_shape(inner, '$indent  ')}';
      }
      return '$indent${e.key}: ${_type(inner)}';
    }).join('\n');
  }
  if (v is List) {
    if (v.isEmpty) return '$indent[] (empty: no rows in range, shape unknown)';
    return '$indent[${v.length} item(s)], first item:\n${_shape(v.first, '$indent  ')}';
  }
  return '$indent${_type(v)}';
}

String _type(Object? v) => switch (v) {
      null => 'null',
      bool _ => 'bool',
      int _ => 'int',
      double _ => 'double',
      String s => RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(s) ? 'string (timestamp)' : 'string',
      List l => 'list(${l.length})',
      Map _ => 'object',
      _ => v.runtimeType.toString(),
    };

String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
