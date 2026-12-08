import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets.dart';
import '../../models/lead.dart';
import '../../models/work_queue.dart';
import '../dashboard/widgets/kit.dart';
import '../leads/lead_list_page.dart' show StatusChip;

/// One piece of work with the actions this user may take.
class WorkCard extends StatelessWidget {
  final WorkItem item;
  final bool late, busy;
  final void Function(Lead) onOpen, onCall, onComplete, onReschedule;
  const WorkCard({
    super.key, required this.item, required this.late, this.busy = false, required this.onOpen, required this.onCall,
    required this.onComplete, required this.onReschedule,
  });

  @override
  Widget build(BuildContext context) {
    final w = item;
    final k = context.colors;
    final l = w.lead;
    final info = [if (l.model != null) l.model!, if (l.branchName != null) l.branchName!, if (l.assigneeName != null) l.assigneeName!].join(' · ');
    final style = OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10));
    return Panel(
      tone: late ? k.warning : null,
      edgeOnly: true,
      onTap: () => onOpen(l),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, runSpacing: 4, children: [
          Text(l.name, style: Ds.cardTitle(context)),
          StatusChip(status: l.status, temperature: l.temperature),
        ]),
        const SizedBox(height: 4),
        Text('${w.reason} · ${fmtDateTime(w.when)}', style: Ds.caption(context, late ? k.warningText : k.goldText)),
        if (info.isNotEmpty) Text(info, style: Ds.caption(context)),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (w.can.work && l.phoneVisible && (l.phone ?? '').isNotEmpty)
            FilledButton.icon(onPressed: busy ? null : () => onCall(l), icon: const Icon(Icons.call, size: 18), label: const Text('Call')),
          // A remark or a new date does not count as first contact.
          if (w.can.work && !w.needsFirstContact)
            OutlinedButton.icon(
                style: style, onPressed: busy ? null : () => onReschedule(l), icon: const Icon(Icons.event, size: 18), label: const Text('Reschedule')),
          if (w.can.work)
            OutlinedButton.icon(
                style: style, onPressed: busy ? null : () => onComplete(l), icon: const Icon(Icons.check, size: 18), label: const Text('Complete')),
          if (!w.can.work) OutlinedButton(style: style, onPressed: () => onOpen(l), child: Text(w.can.pick ? 'Open to pick' : 'Open')),
        ]),
      ]),
    );
  }
}
