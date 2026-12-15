import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A version like 1.2.3 (a build number after '+' is ignored).
@immutable
class AppVersion implements Comparable<AppVersion> {
  final int major, minor, patch;
  const AppVersion(this.major, this.minor, this.patch);

  static AppVersion? parse(String text) {
    final core = text.split('+').first.trim();
    if (core.isEmpty) return null;
    final parts = core.split('.');
    if (parts.length > 3) return null;
    final nums = <int>[];
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null || n < 0) return null;
      nums.add(n);
    }
    while (nums.length < 3) {
      nums.add(0);
    }
    return AppVersion(nums[0], nums[1], nums[2]);
  }

  @override
  int compareTo(AppVersion o) => major != o.major
      ? major.compareTo(o.major)
      : minor != o.minor
          ? minor.compareTo(o.minor)
          : patch.compareTo(o.patch);

  @override
  bool operator ==(Object other) => other is AppVersion && compareTo(other) == 0;
  @override
  int get hashCode => Object.hash(major, minor, patch);
  @override
  String toString() => '$major.$minor.$patch';
}

/// What the CRM says about this platform's app (functions/v1/app-config).
class VersionPolicy {
  final AppVersion? min, latest;
  final String? updateUrl, message;
  const VersionPolicy({this.min, this.latest, this.updateUrl, this.message});

  static VersionPolicy? fromJson(Object? j) {
    if (j is! Map) return null;
    String? s(String k) => j[k] is String && (j[k] as String).trim().isNotEmpty ? (j[k] as String).trim() : null;
    return VersionPolicy(
      min: AppVersion.parse(s('min_version') ?? ''),
      latest: AppVersion.parse(s('latest_version') ?? ''),
      updateUrl: s('update_url'),
      message: s('message'),
    );
  }
}

enum UpdateNeed { none, optional, required }

UpdateNeed decide(AppVersion current, VersionPolicy p) {
  if (p.min != null && current.compareTo(p.min!) < 0) return UpdateNeed.required;
  if (p.latest != null && current.compareTo(p.latest!) < 0) return UpdateNeed.optional;
  return UpdateNeed.none;
}

class VersionStatus {
  final UpdateNeed need;
  final AppVersion current;
  final VersionPolicy? policy;
  const VersionStatus(this.need, this.current, [this.policy]);
}

/// Asks the CRM which app versions are still allowed. Never blocks on a
/// failure: no function yet (404), a broken answer or no network means
/// "nothing to do", except that the last good answer is kept, so an app
/// that must update stays blocked while offline.
class VersionCheck {
  static const _cacheKey = 'app_config_cache';
  final String baseUrl, apiKey;
  final http.Client _client;
  final Future<String> Function() _currentVersion;
  final TargetPlatform? _platform;

  VersionCheck(
      {required this.baseUrl, required this.apiKey, http.Client? client, Future<String> Function()? currentVersion, TargetPlatform? platform})
      : _client = client ?? http.Client(),
        _currentVersion = currentVersion ?? (() async => (await PackageInfo.fromPlatform()).version),
        _platform = platform;

  String get _platformKey => switch (_platform ?? defaultTargetPlatform) {
        TargetPlatform.android => 'android',
        TargetPlatform.iOS => 'ios',
        _ => 'other',
      };

  Future<VersionStatus> check() async {
    final current = AppVersion.parse(await _currentVersion()) ?? const AppVersion(0, 0, 0);
    final prefs = await SharedPreferences.getInstance();
    Map? config;
    try {
      final res = await _client.get(Uri.parse('$baseUrl/functions/v1/app-config'),
          headers: {'apikey': apiKey, 'Authorization': 'Bearer $apiKey'}).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body);
        if (j is Map) {
          config = j;
          await prefs.setString(_cacheKey, res.body);
        }
      } else if (res.statusCode == 404) {
        await prefs.remove(_cacheKey); // the function was taken away: nothing applies
      }
    } catch (_) {
      // offline or a broken answer: fall back to the last good answer
    }
    if (config == null) {
      try {
        final cached = prefs.getString(_cacheKey);
        if (cached != null) config = jsonDecode(cached) as Map;
      } catch (_) {}
    }
    final policy = VersionPolicy.fromJson(config?[_platformKey]);
    if (policy == null) return VersionStatus(UpdateNeed.none, current);
    return VersionStatus(decide(current, policy), current, policy);
  }
}
