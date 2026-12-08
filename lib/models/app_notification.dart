/// One row of `notification_logs`, as the web Notification Center shows it.
class AppNotification {
  final String id, kind, title, body;
  final String? leadId, branchId, branchName;
  final DateTime createdAt;
  final DateTime? openedAt;

  const AppNotification({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    this.leadId,
    this.branchId,
    this.branchName,
    required this.createdAt,
    this.openedAt,
  });

  bool get unread => openedAt == null;
  NotificationGroup get group => NotificationGroup.of(kind);

  AppNotification opened(DateTime at) => AppNotification(
      id: id,
      kind: kind,
      title: title,
      body: body,
      leadId: leadId,
      branchId: branchId,
      branchName: branchName,
      createdAt: createdAt,
      openedAt: openedAt ?? at);

  factory AppNotification.fromRow(Map<String, dynamic> r) {
    final data = r['data'] is Map ? r['data'] as Map : const {};
    return AppNotification(
      id: r['id'] as String,
      kind: (r['kind'] as String?) ?? '',
      title: (r['title'] as String?) ?? '',
      body: (r['body'] as String?) ?? '',
      leadId: r['lead_id'] as String?,
      branchId: r['branch_id'] as String?,
      branchName: data['branch_name'] as String?,
      createdAt: DateTime.parse(r['created_at'] as String),
      openedAt: r['opened_at'] == null ? null : DateTime.parse(r['opened_at'] as String),
    );
  }

  /// Like the web: repeats for the same lead, kind, branch and title collapse
  /// into the newest one (rows arrive newest first).
  static List<AppNotification> dedupe(Iterable<AppNotification> rows) {
    final seen = <String>{};
    return [
      for (final n in rows)
        if (seen.add('${n.kind}|${n.leadId ?? ''}|${n.branchId ?? ''}|${n.title}')) n,
    ];
  }
}

enum NotificationGroup {
  newLead('New leads'),
  followupDue('Follow-up due'),
  missed('SLA / Missed'),
  branch('Branch alerts'),
  system('System');

  final String label;
  const NotificationGroup(this.label);

  /// Same grouping as the web's groupOf().
  static NotificationGroup of(String kind) {
    if (kind.startsWith('missed')) return missed;
    if (kind == 'followup_due') return followupDue;
    if (kind.startsWith('new_') || kind == 'branch_unassigned') return newLead;
    if (kind.startsWith('branch')) return branch;
    return system;
  }
}
