import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// What this phone can do for the app. Null = could not be checked.
class DeviceHealth {
  final bool? calls, whatsApp;
  final String version;
  const DeviceHealth({required this.calls, required this.whatsApp, required this.version});
}

/// Checks the phone without opening anything. Tests replace [probe] and [info].
class DeviceHealthChecker {
  final Future<bool> Function(Uri) probe;
  final Future<PackageInfo> Function() info;
  DeviceHealthChecker({Future<bool> Function(Uri)? probe, Future<PackageInfo> Function()? info})
      : probe = probe ?? canLaunchUrl,
        info = info ?? PackageInfo.fromPlatform;

  Future<DeviceHealth> check() async {
    Future<bool?> can(Uri u) async {
      try {
        return await probe(u);
      } catch (_) {
        return null;
      }
    }

    final results = await Future.wait([
      can(Uri(scheme: 'tel', path: '0')),
      can(Uri.parse('whatsapp://send')),
    ]);
    var version = 'Unknown';
    try {
      final p = await info();
      version = p.buildNumber.isEmpty ? p.version : '${p.version} (build ${p.buildNumber})';
    } catch (_) {}
    return DeviceHealth(calls: results[0], whatsApp: results[1], version: version);
  }
}
