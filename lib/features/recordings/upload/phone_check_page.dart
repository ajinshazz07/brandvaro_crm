import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'attach_recording_sheet.dart';
import 'phone_audio.dart';
import 'phone_check.dart';

/// "Check call recording on this phone": tells a staff member, before they
/// rely on it, whether their phone's call recordings can be attached.
class PhoneCheckPage extends StatefulWidget {
  final RecordingFinder finder;
  const PhoneCheckPage({super.key, required this.finder});
  @override
  State<PhoneCheckPage> createState() => _PhoneCheckPageState();
}

class _PhoneCheckPageState extends State<PhoneCheckPage> {
  PhoneCheckResult? _result;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _result = null);
    PhoneCheckResult r;
    try {
      r = await checkPhone(widget.finder);
    } catch (_) {
      r = const PhoneCheckResult(PhoneCheck.noRecordingsYet);
    }
    if (mounted) setState(() => _result = r);
  }

  Future<void> _allow() async {
    await widget.finder.ensurePermission();
    await _run();
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    final ok = r?.verdict == PhoneCheck.works;
    return Scaffold(
      appBar: AppBar(title: const Text('Call recording on this phone')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: r == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(ok ? Icons.check_circle_outline : Icons.info_outline,
                      size: 48, color: ok ? Colors.green : Theme.of(context).colorScheme.error),
                  const SizedBox(height: 16),
                  Text(r.message, style: Theme.of(context).textTheme.bodyLarge),
                  const SizedBox(height: 24),
                  if (r.verdict == PhoneCheck.noAccess)
                    FilledButton(onPressed: _allow, child: const Text('Allow access'))
                  else
                    OutlinedButton(onPressed: _run, child: const Text('Check again')),
                ],
              ),
      ),
    );
  }
}

/// More tab row (Android, when phone uploads are set up).
class PhoneCheckTile extends StatelessWidget {
  final TargetPlatform? platform;
  const PhoneCheckTile({super.key, this.platform});

  @override
  Widget build(BuildContext context) {
    if ((platform ?? defaultTargetPlatform) != TargetPlatform.android) return const SizedBox.shrink();
    PhoneUploads uploads;
    try {
      uploads = context.read<PhoneUploads>();
    } on ProviderNotFoundException {
      return const SizedBox.shrink();
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(
        leading: const Icon(Icons.phone_android),
        title: const Text('Check call recording on this phone'),
        subtitle: const Text('Whether your call recordings can be attached'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PhoneCheckPage(finder: uploads.finder))),
      ),
      const Divider(height: 1),
    ]);
  }
}
