import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../core/widgets.dart';
import 'attach_recording_sheet.dart';
import 'phone_check.dart';
import 'test_report.dart';
import 'upload_queue.dart';

PhoneUploads? _uploads(BuildContext context) {
  try {
    return context.read<PhoneUploads>();
  } on ProviderNotFoundException {
    return null;
  }
}

/// How many of this person's recordings have not reached the server yet.
Future<int> waitingUploads(BuildContext context) async {
  try {
    return (await _uploads(context)?.queue.pending())?.length ?? 0;
  } catch (_) {
    return 0;
  }
}

/// More tab row: "Recording uploads (n)" while any are waiting or failed.
class RecordingUploadsTile extends StatefulWidget {
  const RecordingUploadsTile({super.key});
  @override
  State<RecordingUploadsTile> createState() => _RecordingUploadsTileState();
}

class _RecordingUploadsTileState extends State<RecordingUploadsTile> {
  RecordingUploadQueue? _queue;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    _queue = _uploads(context)?.queue;
    _queue?.states.addListener(_recount);
    _recount();
  }

  Future<void> _recount() async {
    final q = _queue;
    if (q == null) return;
    final n = (await q.pending()).length + (await q.failed()).length;
    if (mounted && n != _count) setState(() => _count = n);
  }

  @override
  void dispose() {
    _queue?.states.removeListener(_recount);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _queue;
    if (q == null || _count == 0) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.cloud_upload_outlined),
          title: Text('Recording uploads ($_count)'),
          subtitle: const Text('Call recordings waiting to send or not accepted'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecordingUploadsPage(queue: q)));
            _recount();
          },
        ),
        const Divider(height: 1),
      ],
    );
  }
}

/// The signed-in person's waiting and failed recording uploads.
class RecordingUploadsPage extends StatefulWidget {
  final RecordingUploadQueue queue;
  const RecordingUploadsPage({super.key, required this.queue});
  @override
  State<RecordingUploadsPage> createState() => _RecordingUploadsPageState();
}

class _RecordingUploadsPageState extends State<RecordingUploadsPage> {
  List<UploadJob>? _pending, _failed;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    widget.queue.states.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.queue.states.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final pending = await widget.queue.pending();
    final failed = await widget.queue.failed();
    if (mounted) {
      setState(() {
        _pending = pending;
        _failed = failed;
      });
    }
  }

  Future<void> _sendNow() async {
    setState(() => _sending = true);
    await widget.queue.process(force: true);
    await _load();
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _copyReport() async {
    final finder = _uploads(context)?.finder;
    String version;
    try {
      final p = await PackageInfo.fromPlatform();
      version = '${p.version} (build ${p.buildNumber})';
    } catch (_) {
      version = 'unknown';
    }
    final report = await buildTestReport(
      queue: widget.queue,
      appVersion: version,
      check: finder == null ? null : () => checkPhone(finder),
    );
    await Clipboard.setData(ClipboardData(text: report));
    if (mounted) showSnack(context, 'Test report copied');
  }

  static String _what(UploadJob j) => j.kind == 'skip' ? 'No recording for this call' : 'Call recording';

  @override
  Widget build(BuildContext context) {
    final pending = _pending, failed = _failed;
    return Scaffold(
      appBar: AppBar(title: const Text('Recording uploads'), actions: [
        IconButton(icon: const Icon(Icons.copy_all), tooltip: 'Copy test report', onPressed: _copyReport),
      ]),
      body: pending == null || failed == null
          ? const Center(child: CircularProgressIndicator())
          : pending.isEmpty && failed.isEmpty
              ? const Center(child: Text('No recordings waiting.'))
              : ListView(
                  children: [
                    for (final j in pending)
                      ListTile(
                        leading: const Icon(Icons.schedule),
                        title: Text(_what(j)),
                        subtitle: Text(j.attempts == 0 ? 'Waiting to send' : 'Waiting to send · will try again'),
                      ),
                    if (pending.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: FilledButton(onPressed: _sending ? null : _sendNow, child: const Text('Send now')),
                      ),
                    for (final j in failed)
                      ListTile(
                        leading: Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
                        title: Text(_what(j)),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(j.lastError ?? 'Not accepted.'),
                          Text('call ${shortId(j.attemptId)}', style: Theme.of(context).textTheme.bodySmall),
                        ]),
                        trailing: TextButton(onPressed: () => widget.queue.dismiss(j.attemptId), child: const Text('Dismiss')),
                      ),
                  ],
                ),
    );
  }
}
