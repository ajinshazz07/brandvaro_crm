import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/api.dart';
import '../../core/utils/lead_rules.dart';
import '../../models/lead.dart';
import '../../models/lead_filter.dart';

/// Every source the web knows, so old leads can be found too.
const filterSources = [
  'Facebook', 'Instagram', 'Google Ads', 'WhatsApp', 'Website', 'Google Business', 'Direct Call', 'Missed Call', 'Manual',
  'Walk-In', 'Sheet Import', 'Phone Call', 'Referral', 'Offline Campaign', 'Other',
];

const filterStatuses = ['New', ...LeadOptions.manualStatuses, 'Sale Closed'];

String dateLabel(LeadFilter f) {
  String d(DateTime x) => DateFormat('d MMM').format(x);
  if (f.from == null) return f.to == null ? '' : 'Until ${d(f.to!)}';
  if (f.to == null) return 'From ${d(f.from!)}';
  return f.from == f.to ? d(f.from!) : '${d(f.from!)} – ${d(f.to!)}';
}

/// Pops the chosen [LeadFilter], or null when closed.
class FilterSheet extends StatefulWidget {
  final LeadFilter initial;
  final Future<List<NamedItem>> Function()? loadStaff; // null = hidden
  const FilterSheet({super.key, required this.initial, this.loadStaff});

  @override
  State<FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<FilterSheet> {
  late final _statuses = {...widget.initial.statuses};
  late final _sources = {...widget.initial.sources};
  late String? _staffId = widget.initial.staffId;
  late String? _staffName = widget.initial.staffName;
  late DateTime? _from = widget.initial.from;
  late DateTime? _to = widget.initial.to;
  late Future<List<NamedItem>>? _staff = widget.loadStaff?.call();

  DateTime get _today {
    final t = toIst(DateTime.now());
    return DateTime(t.year, t.month, t.day);
  }

  void _range(DateTime from, DateTime to) => setState(() {
        final same = _from == from && _to == to;
        _from = same ? null : from;
        _to = same ? null : to;
      });

  Future<void> _custom() async {
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2020), lastDate: _today);
    if (r != null && mounted) setState(() { _from = DateUtils.dateOnly(r.start); _to = DateUtils.dateOnly(r.end); });
  }

  @override
  Widget build(BuildContext context) {
    final t = _today;
    final presets = {
      'Today': (t, t),
      'Last 7 days': (DateTime(t.year, t.month, t.day - 6), t),
      'This month': (DateTime(t.year, t.month), t),
    };
    final isPreset = presets.values.any((p) => p.$1 == _from && p.$2 == _to);
    Widget title(String s) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: Semantics(header: true, child: Text(s, style: Theme.of(context).textTheme.titleSmall)));
    Widget chips(List<String> all, Set<String> chosen) => Wrap(spacing: 8, runSpacing: 4, children: [
          for (final s in all)
            FilterChip(
                label: Text(s), selected: chosen.contains(s),
                onSelected: (on) => setState(() => on ? chosen.add(s) : chosen.remove(s))),
        ]);

    return SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Flexible(
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), children: [
            Text('Filter leads', style: Theme.of(context).textTheme.titleLarge),
            title('Created'),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final p in presets.entries)
                ChoiceChip(
                    label: Text(p.key), selected: _from == p.value.$1 && _to == p.value.$2,
                    onSelected: (_) => _range(p.value.$1, p.value.$2)),
              ChoiceChip(
                  label: Text(_from != null && !isPreset ? dateLabel(LeadFilter(from: _from, to: _to)) : 'Choose dates'),
                  selected: _from != null && !isPreset, onSelected: (_) => _custom()),
            ]),
            title('Status'),
            chips(filterStatuses, _statuses),
            title('Source'),
            chips(filterSources, _sources),
            if (_staff != null) ...[
              title('Staff'),
              FutureBuilder<List<NamedItem>>(
                future: _staff,
                builder: (context, snap) {
                  if (snap.hasError) {
                    final e = snap.error;
                    return Row(children: [
                      Expanded(child: Text(e is AppException ? e.message : 'Staff could not be loaded.')),
                      TextButton(onPressed: () => setState(() => _staff = widget.loadStaff!()), child: const Text('Retry')),
                    ]);
                  }
                  if (!snap.hasData) return const LinearProgressIndicator();
                  final items = snap.data!;
                  // Keep a chosen person even if they are no longer in the list.
                  final missing = _staffId != null && !items.any((i) => i.id == _staffId);
                  return DropdownButtonFormField<String?>(
                    initialValue: _staffId,
                    isExpanded: true,
                    decoration: const InputDecoration(border: OutlineInputBorder()),
                    items: [
                      const DropdownMenuItem(value: null, child: Text('Everyone')),
                      if (missing) DropdownMenuItem(value: _staffId, child: Text(_staffName ?? 'Staff')),
                      for (final i in items) DropdownMenuItem(value: i.id, child: Text(i.name, overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => setState(() {
                      _staffName = v == null ? null : items.where((i) => i.id == v).firstOrNull?.name ?? _staffName;
                      _staffId = v;
                    }),
                  );
                },
              ),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: OverflowBar(alignment: MainAxisAlignment.end, spacing: 8, overflowSpacing: 4, overflowAlignment: OverflowBarAlignment.end, children: [
            TextButton(onPressed: () => Navigator.of(context).pop(const LeadFilter()), child: const Text('Clear all')),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(LeadFilter(
                  statuses: _statuses, sources: _sources, staffId: _staffId, staffName: _staffName, from: _from, to: _to)),
              child: const Text('Show leads'),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Active filters; tap × to remove one.
class FilterChipsBar extends StatelessWidget {
  final LeadFilter filter;
  final ValueChanged<LeadFilter> onChanged;
  const FilterChipsBar({super.key, required this.filter, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final f = filter;
    if (f.isEmpty) return const SizedBox.shrink();
    Widget chip(String s, LeadFilter next) =>
        InputChip(label: Text(s), onDeleted: () => onChanged(next), deleteButtonTooltipMessage: 'Remove $s');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.22),
        child: SingleChildScrollView(
          child: Wrap(spacing: 8, children: [
            if (dateLabel(f).isNotEmpty) chip(dateLabel(f), f.withoutDates()),
            for (final s in f.statuses) chip(s, f.withoutStatus(s)),
            for (final s in f.sources) chip(s, f.withoutSource(s)),
            if (f.staffId != null) chip(f.staffName ?? 'Staff', f.withoutStaff()),
            ActionChip(label: const Text('Clear all'), onPressed: () => onChanged(const LeadFilter())),
          ]),
        ),
      ),
    );
  }
}
