import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'load_state.dart';

/// Shows loading / error+Retry / data for any [LoadState].
class AsyncBody<T> extends StatelessWidget {
  final LoadState<T> state;
  final VoidCallback onRetry;
  final Widget Function(T data) builder;

  const AsyncBody({super.key, required this.state, required this.onRetry, required this.builder});

  @override
  Widget build(BuildContext context) => switch (state) {
        Loading() => const Center(child: CircularProgressIndicator()),
        Failed(:final message, canRetry: true) => ErrorView(message: message, onRetry: onRetry),
        Failed(:final message) => NotAvailableView(message: message),
        Loaded(:final data) => builder(data),
      };
}

class ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorView({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_off, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
          ]),
        ),
      );
}

/// For a record the user cannot open: an access answer, not a network one,
/// so no Retry.
class NotAvailableView extends StatelessWidget {
  final String message;
  const NotAvailableView({super.key, required this.message});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 4),
            const Text('It may have been deleted, or moved out of your branch or your leads.',
                textAlign: TextAlign.center, style: TextStyle(color: Colors.grey)),
            if (Navigator.canPop(context)) ...[
              const SizedBox(height: 12),
              FilledButton(onPressed: () => Navigator.maybePop(context), child: const Text('Go back')),
            ],
          ]),
        ),
      );
}

class EmptyView extends StatelessWidget {
  final String message;
  const EmptyView(this.message, {super.key});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
        ),
      );
}

void showSnack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

/// Dates are stored in UTC and shown in the phone's local time.
/// Staff phones are set to IST, which is what the server rules use.
String fmtDateTime(DateTime? d) => d == null ? '—' : DateFormat('d MMM, h:mm a').format(d.toLocal());
String fmtDate(DateTime? d) => d == null ? '—' : DateFormat('d MMM yyyy').format(d.toLocal());
String fmtTime(DateTime? d) => d == null ? '—' : DateFormat('h:mm a').format(d.toLocal());

/// Pick a date and time. Returns null if cancelled.
Future<DateTime?> pickDateTime(BuildContext context, {DateTime? initial}) async {
  final now = DateTime.now();
  final start = initial ?? DateTime(now.year, now.month, now.day + 1, 10);
  final date = await showDatePicker(
    context: context,
    initialDate: start,
    firstDate: DateTime(now.year, now.month, now.day),
    lastDate: now.add(const Duration(days: 365)),
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

/// A tappable field showing the chosen follow-up.
class FollowupField extends StatelessWidget {
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final String label;
  const FollowupField({super.key, required this.value, required this.onChanged, this.label = 'Next follow-up'});

  @override
  Widget build(BuildContext context) => InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          suffixIcon: value == null
              ? null
              : IconButton(icon: const Icon(Icons.clear), onPressed: () => onChanged(null)),
        ),
        child: InkWell(
          onTap: () async {
            final picked = await pickDateTime(context, initial: value);
            if (picked != null) onChanged(picked);
          },
          child: Text(value == null ? 'Tap to choose (09:00–19:00)' : fmtDateTime(value)),
        ),
      );
}
