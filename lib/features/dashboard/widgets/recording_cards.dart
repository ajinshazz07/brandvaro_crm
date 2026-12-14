import 'package:flutter/material.dart';

import '../../../core/api.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/call_recording.dart';
import '../../../repositories/recordings_repository.dart';
import 'kit.dart';

/// Call recording totals for the last 30 days over the person's whole scope
/// (the server decides it). On purpose NOT tied to the dashboard's branch
/// choice, and labelled so; it keeps its own state, so a branch change
/// neither reloads nor rescopes it.
class RecordingCards extends StatefulWidget {
  final RecordingsRepository repo;
  final DateTime Function()? now;

  /// Opens the Call Recordings list with these filters.
  final void Function(RecordingFilters filters) onOpen;
  const RecordingCards({super.key, required this.repo, required this.onOpen, this.now});

  @override
  State<RecordingCards> createState() => _RecordingCardsState();
}

class _RecordingCardsState extends State<RecordingCards> {
  late final RecordingFilters _range = RecordingFilters.last30Days((widget.now ?? DateTime.now)());
  RecordingSummary? _data;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = await widget.repo.summary(_range);
      if (mounted) {
        setState(() {
          _data = s;
          _loading = false;
        });
      }
    } on AppException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = context.colors;
    final s = _data;
    Widget tile(String label, String? value, IconData icon, Color color, RecordingFilters f) => KpiTile(
          label: label,
          value: value,
          icon: icon,
          color: color,
          loading: _loading && s == null,
          onTap: () => widget.onOpen(f),
        );
    final columns = MediaQuery.sizeOf(context).width >= 700 ? 3 : 2;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionLabel('Call recordings · last 30 days'),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text('All calls you may see, not the branch chosen above.', style: Ds.caption(context)),
      ),
      if (_error != null && s == null)
        Panel(
          child: Row(children: [
            Icon(Icons.error_outline, color: k.dangerText),
            const SizedBox(width: 12),
            Expanded(child: Text("Couldn't load the call totals. $_error", style: Ds.body(context))),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ]),
        )
      else
        Tiles(columns: columns, children: [
          tile('Total calls', s == null ? null : fmt(s.total), Icons.call_outlined, k.text, _range),
          tile('Answered', s == null ? null : fmt(s.answered), Icons.call_received, k.text,
              _range.copyWith(callStatus: () => 'answered')),
          tile('Recordings available', s == null ? null : fmt(s.available), Icons.graphic_eq, k.successText,
              _range.copyWith(recordingStatus: () => 'available')),
          tile('Waiting for audio', s == null ? null : fmt(s.processing), Icons.hourglass_bottom, k.warningText,
              _range.copyWith(recordingStatus: () => 'processing')),
          tile('Missing', s == null ? null : fmt(s.failedOrMissing), Icons.error_outline, k.dangerText,
              _range.copyWith(recordingStatus: () => 'failed')),
          tile('Talk time', s?.durationLabel, Icons.timer_outlined, k.text, _range),
        ]),
    ]);
  }
}
