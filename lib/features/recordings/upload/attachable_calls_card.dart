import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/api.dart';
import '../../../models/call_recording.dart' show istTime;
import '../../../models/saved_call.dart';
import 'attach_recording_sheet.dart';

/// On the lead screen (Android): this person's answered calls of the last
/// 48 hours that have no recording yet, each with "Add recording". A second
/// chance when the recording wasn't found, or Skip was tapped by mistake.
class AttachableCallsCard extends StatefulWidget {
  /// The calls the CRM would still accept a recording for (lead repository).
  final Future<List<SavedCall>> Function() load;
  final TargetPlatform? platform;
  const AttachableCallsCard({super.key, required this.load, this.platform});

  @override
  State<AttachableCallsCard> createState() => _AttachableCallsCardState();
}

class _AttachableCallsCardState extends State<AttachableCallsCard> {
  PhoneUploads? _uploads;
  List<SavedCall> _calls = const [];

  @override
  void initState() {
    super.initState();
    if ((widget.platform ?? defaultTargetPlatform) != TargetPlatform.android) return;
    try {
      _uploads = context.read<PhoneUploads>();
    } on ProviderNotFoundException {
      return;
    }
    // An upload queued anywhere (e.g. the sheet after saving) updates the list.
    _uploads!.queue.states.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    _uploads?.queue.states.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    final u = _uploads;
    if (u == null) return;
    List<SavedCall> calls;
    try {
      if (!await u.available()) return;
      final handled = await u.queue.handled();
      calls = [for (final c in await widget.load()) if (!handled.contains(c.attemptId)) c];
    } on AppException {
      return; // offline: try again next time the lead opens
    }
    if (mounted) setState(() => _calls = calls);
  }

  Future<void> _attach(SavedCall c) async {
    final u = _uploads!;
    await showAttachRecording(context, call: c, finder: u.finder, queue: u.queue);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (_calls.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Calls without a recording', style: Theme.of(context).textTheme.titleSmall),
            for (final c in _calls)
              Row(children: [
                Expanded(child: Text('${istTime(c.savedAt)} · ${c.outcome}')),
                TextButton(onPressed: () => _attach(c), child: const Text('Add recording')),
              ]),
          ],
        ),
      ),
    );
  }
}
