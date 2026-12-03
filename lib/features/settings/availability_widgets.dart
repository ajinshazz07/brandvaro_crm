import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets.dart';
import '../../models/settings.dart';
import 'availability_cubit.dart';

String availabilityText(Availability a, DateTime now) {
  if (a.isOnline(now)) return 'Online';
  return [
    'Offline',
    if (a.reason != null) availabilityReasons[a.reason] ?? a.reason!,
    if (a.until != null) 'back ${fmtDateTime(a.until)}',
  ].join(' · ');
}

/// Online/Offline switch. Going Offline asks for a reason and an optional time.
Future<void> toggleAvailability(BuildContext context, bool goOnline) async {
  final cubit = context.read<AvailabilityCubit>();
  String? problem;
  if (goOnline) {
    problem = await cubit.set(online: true);
  } else {
    final choice = await showModalBottomSheet<(String, DateTime?)>(
      context: context, isScrollControlled: true, showDragHandle: true, useSafeArea: true, builder: (_) => const OfflineSheet());
    if (choice == null) return;
    problem = await cubit.set(online: false, reason: choice.$1, until: choice.$2);
  }
  if (problem != null && context.mounted) showSnack(context, problem);
}

class OfflineSheet extends StatefulWidget {
  const OfflineSheet({super.key});
  @override
  State<OfflineSheet> createState() => _OfflineSheetState();
}

class _OfflineSheetState extends State<OfflineSheet> {
  String _reason = 'leave';
  DateTime? _until;
  String? _error;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text('Go Offline', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('No new leads will be assigned while you are Offline. Leads you already have stay with you. '
                'Follow-up reminders continue.'),
            const SizedBox(height: 16),
            Text('Reason', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final e in availabilityReasons.entries)
                ChoiceChip(label: Text(e.value), selected: _reason == e.key, onSelected: (_) => setState(() => _reason = e.key)),
            ]),
            const SizedBox(height: 16),
            FollowupField(value: _until, onChanged: (v) => setState(() => _until = v), label: 'Back at (optional, within 14 days)'),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 16),
            OverflowBar(alignment: MainAxisAlignment.end, spacing: 8, overflowAlignment: OverflowBarAlignment.end, children: [
              TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  final p = backAtProblem(_until, DateTime.now());
                  if (p != null) return setState(() => _error = p);
                  Navigator.of(context).pop((_reason, _until));
                },
                child: const Text('Go Offline'),
              ),
            ]),
          ]),
        ),
      );
}

/// Small status pill for page headers; tap to change.
class AvailabilityChip extends StatelessWidget {
  const AvailabilityChip({super.key});
  @override
  Widget build(BuildContext context) => BlocBuilder<AvailabilityCubit, AvailabilityState>(builder: (context, s) {
        final a = s.data;
        if (a == null) return const SizedBox.shrink();
        final on = a.isOnline(DateTime.now());
        final k = context.colors;
        return Semantics(
          button: true, excludeSemantics: true, label: 'You are ${on ? 'Online' : 'Offline'}. Change',
          child: ActionChip(
            avatar: Icon(Icons.circle, size: 10, color: on ? k.success : k.muted),
            label: Text(on ? 'Online' : 'Offline'),
            onPressed: s.busy ? null : () => toggleAvailability(context, !on),
          ),
        );
      });
}
