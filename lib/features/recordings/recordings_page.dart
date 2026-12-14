import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../models/call_recording.dart';
import '../../repositories/recordings_repository.dart';
import 'recording_player.dart';
import 'recordings_cubit.dart';

/// Opens playback for one recording (the player sheet; tests pass their own).
typedef PlayRecording = void Function(BuildContext context, CallRecording recording);

/// Saved calls and their recordings, within the person's own scope (the
/// server decides the scope). Same functions and filters as the web page.
class RecordingsPage extends StatelessWidget {
  final RecordingsRepository repo;
  final RecordingFilters? filters;
  final DateTime Function()? now;
  final PlayRecording? onPlay;

  /// The audio player for the play sheet (tests pass a quiet one).
  final AudioEngine Function()? engine;
  const RecordingsPage({super.key, required this.repo, this.filters, this.now, this.onPlay, this.engine});

  @override
  Widget build(BuildContext context) => BlocProvider(
        create: (_) => RecordingsCubit(repo, filters: filters, now: now)..load(),
        child: Scaffold(
          appBar: AppBar(title: const Text('Call recordings')),
          body: _Body(
              onPlay: onPlay ?? (context, r) => showRecordingPlayer(context, repo: repo, recording: r, engine: engine)),
        ),
      );
}

final _day = DateFormat('d MMM');

class _Body extends StatelessWidget {
  final PlayRecording? onPlay;
  const _Body({this.onPlay});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<RecordingsCubit>();
    return BlocBuilder<RecordingsCubit, RecordingsState>(
      builder: (context, s) {
        final list = s.list;
        return RefreshIndicator(
          onRefresh: cubit.load,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              _Filters(state: s),
              _Totals(part: s.summary, onRetry: cubit.retry),
              const Divider(height: 1),
              if (list.loading)
                const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
              else if (list.error != null)
                _Problem(message: list.error!, onRetry: cubit.retry)
              else if (list.data!.items.isEmpty)
                const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No calls match these filters.')))
              else ...[
                for (final r in list.data!.items) _Row(recording: r, onPlay: onPlay),
                _Pager(page: s.page, hasNext: list.data!.hasNext, onPrevious: cubit.previous, onNext: cubit.next),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Filters extends StatefulWidget {
  final RecordingsState state;
  const _Filters({required this.state});
  @override
  State<_Filters> createState() => _FiltersState();
}

class _FiltersState extends State<_Filters> {
  late final _search = TextEditingController(text: widget.state.filters.search);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  RecordingsCubit get _cubit => context.read<RecordingsCubit>();

  Future<void> _pickDates() async {
    final f = widget.state.filters;
    final r = await showDateRangePicker(
      context: context,
      // Must include the chosen range, or the picker refuses to open.
      firstDate: f.from.isBefore(DateTime(2024)) ? f.from : DateTime(2024),
      lastDate: [DateTime.now().add(const Duration(days: 1)), f.to].reduce((a, b) => a.isAfter(b) ? a : b),
      initialDateRange: DateTimeRange(start: f.from, end: f.to),
    );
    if (r != null) await _cubit.setFilters(f.copyWith(from: r.start, to: r.end));
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.state.filters;
    final more = [f.clientId, f.staffId, f.callStatus, f.recordingStatus].where((x) => x != null).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search lead or number', isDense: true),
          onSubmitted: (v) => _cubit.setFilters(f.copyWith(search: v)),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          ActionChip(
            avatar: const Icon(Icons.date_range, size: 18),
            label: Text('${_day.format(f.from)} – ${_day.format(f.to)}'),
            onPressed: _pickDates,
          ),
          ActionChip(
            avatar: const Icon(Icons.tune, size: 18),
            label: Text(more == 0 ? 'Filters' : 'Filters ($more)'),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => _FilterSheet(state: widget.state, onApply: _cubit.setFilters),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  final RecordingsState state;
  final Future<void> Function(RecordingFilters) onApply;
  const _FilterSheet({required this.state, required this.onApply});
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late var f = widget.state.filters;

  static const _callStatuses = {'answered': 'Answered', 'no_answer': 'No answer', 'busy': 'Busy', 'failed': 'Failed'};
  static const _recordingStatuses = {
    'available': 'Available',
    'processing': 'Waiting for audio',
    'failed': 'Failed',
    'none': 'None',
  };

  Widget _choose(String label, String? value, Map<String, String> choices, void Function(String?) set) =>
      DropdownButtonFormField<String?>(
        initialValue: choices.containsKey(value) ? value : null,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          const DropdownMenuItem(value: null, child: Text('Any')),
          for (final e in choices.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: (v) => setState(() => set(v)),
      );

  @override
  Widget build(BuildContext context) {
    final o = widget.state.options;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Filters', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (o.clients.length > 1)
            _choose('Dealership', f.clientId, {for (final c in o.clients) c.id: c.name}, (v) => f = f.copyWith(clientId: () => v)),
          if (o.staff.isNotEmpty)
            _choose('Staff', f.staffId, {for (final c in o.staff) c.id: c.name}, (v) => f = f.copyWith(staffId: () => v)),
          _choose('Call status', f.callStatus, _callStatuses, (v) => f = f.copyWith(callStatus: () => v)),
          _choose('Recording', f.recordingStatus, _recordingStatuses, (v) => f = f.copyWith(recordingStatus: () => v)),
          const SizedBox(height: 12),
          Row(children: [
            TextButton(
              onPressed: () => setState(() => f = f.copyWith(
                  clientId: () => null, staffId: () => null, callStatus: () => null, recordingStatus: () => null)),
              child: const Text('Clear'),
            ),
            const Spacer(),
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
                widget.onApply(f);
              },
              child: const Text('Apply'),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _Totals extends StatelessWidget {
  final Part<RecordingSummary> part;
  final VoidCallback onRetry;
  const _Totals({required this.part, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    if (part.loading) {
      return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
    }
    if (part.error != null) {
      return ListTile(
        leading: Icon(Icons.error_outline, color: context.colors.dangerText),
        title: Text("Couldn't load the totals. ${part.error}"),
        trailing: TextButton(onPressed: onRetry, child: const Text('Retry')),
      );
    }
    final s = part.data!;
    final tiles = [
      ('Total calls', '${s.total}'),
      ('Answered', '${s.answered}'),
      ('Recordings available', '${s.available}'),
      ('Waiting for audio', '${s.processing}'),
      ('Missing', '${s.failedOrMissing}'),
      ('Talk time', s.durationLabel),
    ];
    return LayoutBuilder(builder: (context, box) {
      final w = (box.maxWidth - 32 - 8) / 2;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final (label, value) in tiles)
            SizedBox(
              width: w,
              child: Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Semantics(
                    label: '$label: $value',
                    excludeSemantics: true,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(value, style: Theme.of(context).textTheme.titleLarge),
                      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.colors.muted)),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      );
    });
  }
}

class _Row extends StatelessWidget {
  final CallRecording recording;
  final PlayRecording? onPlay;
  const _Row({required this.recording, this.onPlay});

  @override
  Widget build(BuildContext context) {
    final r = recording;
    final k = context.colors;
    final color = switch (r.recordingStatus) {
      'available' => k.successText,
      'processing' => k.warningText,
      _ => r.answered ? k.dangerText : k.muted,
    };
    final duration = r.durationSeconds == null ? null : formatTalkTime(r.durationSeconds!);
    final details = [
      [r.staffName, r.clientName].whereType<String>().join(' · '),
      [if (r.at != null) istTime(r.at!), r.callLabel, if (duration != null) duration].join(' · '),
    ].where((x) => x.isNotEmpty).join('\n');
    return ListTile(
      title: Text(r.leadName ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text.rich(TextSpan(children: [
        TextSpan(text: '$details\n'),
        TextSpan(text: r.recordingLabel, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      ])),
      isThreeLine: true,
      trailing: r.canPlay
          ? IconButton(
              tooltip: 'Play recording',
              icon: const Icon(Icons.play_circle_outline),
              onPressed: onPlay == null ? null : () => onPlay!(context, r),
            )
          : null,
    );
  }
}

class _Pager extends StatelessWidget {
  final int page;
  final bool hasNext;
  final VoidCallback onPrevious, onNext;
  const _Pager({required this.page, required this.hasNext, required this.onPrevious, required this.onNext});

  @override
  Widget build(BuildContext context) {
    if (page == 0 && !hasNext) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(children: [
        if (page > 0) TextButton(onPressed: onPrevious, child: const Text('Previous')),
        const Spacer(),
        Text('Page ${page + 1}'),
        const Spacer(),
        if (hasNext) TextButton(onPressed: onNext, child: const Text('Next')),
      ]),
    );
  }
}

class _Problem extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _Problem({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: const Text('Retry')),
        ]),
      );
}
