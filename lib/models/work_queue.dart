import '../core/utils/lead_rules.dart';
import 'lead.dart';

class FollowUpTask {
  final String id, leadId, source;
  final DateTime dueAt;
  const FollowUpTask(this.id, this.leadId, this.dueAt, this.source);

  factory FollowUpTask.fromJson(Map<String, dynamic> j) => FollowUpTask(
      j['id'] as String, j['lead_id'] as String, DateTime.parse(j['due_at'] as String), (j['source'] as String?) ?? 'manual');
}

class WorkItem {
  final Lead lead;
  final LeadPermissions can;
  final FollowUpTask? task; // null = nobody has contacted this lead yet
  final DateTime when;
  final String reason;
  const WorkItem(this.lead, this.can, this.task, this.when, this.reason);
  bool get needsFirstContact => task == null;
}

/// Same rules as the web's "Today & Missed": missed = the due time has passed;
/// an uncontacted lead is missed 5 minutes after it arrives.
class WorkQueue {
  static const contactSla = Duration(minutes: 5);
  final List<WorkItem> today, missed;
  final bool capped; // more exist than were loaded
  const WorkQueue(this.today, this.missed, {this.capped = false});

  factory WorkQueue.build({
    required List<FollowUpTask> tasks,
    required Map<String, (Lead, LeadPermissions)> leads,
    required List<(Lead, LeadPermissions)> uncontacted,
    required DateTime now,
    bool capped = false,
  }) {
    final today = <WorkItem>[], missed = <WorkItem>[];
    final inToday = <String>{}, inMissed = <String>{};
    final todayKey = istDate(now);
    for (final t in tasks) {
      final l = leads[t.leadId];
      if (l == null) continue; // closed, deleted or not visible
      if (t.dueAt.isBefore(now)) {
        missed.add(WorkItem(l.$1, l.$2, t, t.dueAt, 'Follow-up overdue'));
        inMissed.add(t.leadId);
      } else if (istDate(t.dueAt) == todayKey) {
        today.add(WorkItem(l.$1, l.$2, t, t.dueAt, 'Follow-up due'));
        inToday.add(t.leadId);
      }
    }
    for (final (lead, can) in uncontacted) {
      final late = istDate(lead.createdAt) != todayKey || now.difference(lead.createdAt) > contactSla;
      if (late ? !inMissed.add(lead.id) : !inToday.add(lead.id)) continue;
      (late ? missed : today).add(WorkItem(lead, can, null, lead.createdAt, late ? 'Not contacted in time' : 'New, not contacted'));
    }
    int byTime(WorkItem a, WorkItem b) => a.when.compareTo(b.when);
    return WorkQueue(today..sort(byTime), missed..sort(byTime), capped: capped);
  }
}
