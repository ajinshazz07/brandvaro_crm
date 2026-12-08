import '../core/utils/lead_rules.dart';
import 'lead.dart';
import 'work_queue.dart';

enum CalendarMode { day, week, month }

/// Calendar days are date-only UTC values that stand for a day in India.
String dayKey(DateTime d) => d.toIso8601String().substring(0, 10);

DateTime istToday(DateTime now) {
  final i = toIst(now);
  return DateTime.utc(i.year, i.month, i.day);
}

List<DateTime> _days(DateTime from, int n) => [for (var i = 0; i < n; i++) DateTime.utc(from.year, from.month, from.day + i)];

List<DateTime> weekOf(DateTime d) => _days(DateTime.utc(d.year, d.month, d.day - (d.weekday - 1)), 7);

/// Six weeks from Monday: always holds the whole month and all its weeks.
List<DateTime> monthGrid(DateTime d) => _days(weekOf(DateTime.utc(d.year, d.month)).first, 42);

DateTime move(DateTime d, CalendarMode mode, int steps) => switch (mode) {
      CalendarMode.day => DateTime.utc(d.year, d.month, d.day + steps),
      CalendarMode.week => DateTime.utc(d.year, d.month, d.day + 7 * steps),
      CalendarMode.month => () {
          final last = DateTime.utc(d.year, d.month + steps + 1, 0).day;
          return DateTime.utc(d.year, d.month + steps, d.day > last ? last : d.day);
        }(),
    };

/// Same planning window as the web calendar.
bool inWindow(DateTime d, DateTime today) {
  final n = d.difference(today).inDays;
  return n >= -90 && n <= 180;
}

/// Open follow-ups of one [monthGrid].
class CalendarData {
  final DateTime from;
  final bool capped;
  final Map<String, List<WorkItem>> _byDay;
  const CalendarData._(this.from, this._byDay, this.capped);

  factory CalendarData.build({
    required DateTime from,
    required List<FollowUpTask> tasks,
    required Map<String, (Lead, LeadPermissions)> leads,
    required DateTime now,
    bool capped = false,
  }) {
    final map = <String, List<WorkItem>>{};
    for (final t in [...tasks]..sort((a, b) => a.dueAt.compareTo(b.dueAt))) {
      final l = leads[t.leadId];
      if (l == null) continue; // closed, deleted or not visible
      (map[istDate(t.dueAt)] ??= []).add(WorkItem(l.$1, l.$2, t, t.dueAt, t.dueAt.isBefore(now) ? 'Follow-up overdue' : 'Follow-up due'));
    }
    return CalendarData._(from, map, capped);
  }

  List<WorkItem> on(DateTime d) => _byDay[dayKey(d)] ?? const [];
  int overdueOn(DateTime d) => on(d).where((i) => i.reason == 'Follow-up overdue').length;
}
