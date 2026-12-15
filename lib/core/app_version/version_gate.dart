import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_version.dart';

export 'app_version.dart';

/// Wraps the whole app. Older than the CRM's minimum version: a full screen
/// blocks it until updated. Older than the latest: a banner that can be put
/// off ("Later", remembered per version). Checks on start and whenever the
/// app comes back to the front.
class VersionGate extends StatefulWidget {
  final Future<VersionStatus> Function() check;
  final Future<void> Function(Uri url) open;
  final Widget child;
  const VersionGate({super.key, required this.check, required this.open, required this.child});

  @override
  State<VersionGate> createState() => _VersionGateState();
}

class _VersionGateState extends State<VersionGate> with WidgetsBindingObserver {
  static const _laterKey = 'app_update_later';
  VersionStatus? _status;
  String? _putOff;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _run();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _run();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _run() async {
    VersionStatus s;
    try {
      s = await widget.check();
    } catch (_) {
      return;
    }
    final later = (await SharedPreferences.getInstance()).getString(_laterKey);
    if (mounted) {
      setState(() {
        _status = s;
        _putOff = later;
      });
    }
  }

  Future<void> _later() async {
    final latest = _status?.policy?.latest?.toString();
    if (latest != null) await (await SharedPreferences.getInstance()).setString(_laterKey, latest);
    if (mounted) setState(() => _putOff = latest);
  }

  void _update() {
    final url = Uri.tryParse(_status?.policy?.updateUrl ?? '');
    if (url != null) widget.open(url);
  }

  @override
  Widget build(BuildContext context) {
    final s = _status;
    if (s?.need == UpdateNeed.required) return _required(context, s!);
    final latest = s?.policy?.latest?.toString();
    final banner = s?.need == UpdateNeed.optional && latest != null && latest != _putOff;
    if (!banner) return widget.child;
    return Column(children: [
      Material(
        child: SafeArea(
          bottom: false,
          child: MaterialBanner(
            content: Text('A new version of Brandvaro ($latest) is available.'),
            actions: [
              TextButton(onPressed: _later, child: const Text('Later')),
              if (s!.policy?.updateUrl != null) TextButton(onPressed: _update, child: const Text('Update')),
            ],
          ),
        ),
      ),
      Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: widget.child)),
    ]);
  }

  Widget _required(BuildContext context, VersionStatus s) {
    final theme = Theme.of(context);
    final min = s.policy?.min;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.system_update, size: 56, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text('Update required', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 12),
              Text(s.policy?.message ?? 'This version of Brandvaro is no longer supported. Please update to continue.',
                  textAlign: TextAlign.center),
              const SizedBox(height: 8),
              if (min != null)
                Text('Your version: ${s.current} · Needed: $min or newer',
                    textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
              const SizedBox(height: 24),
              if (s.policy?.updateUrl != null)
                FilledButton(onPressed: _update, child: const Text('Update'))
              else
                const Text('Ask your manager for the new version.', textAlign: TextAlign.center),
              TextButton(onPressed: _run, child: const Text('Check again')),
            ]),
          ),
        ),
      ),
    );
  }
}
