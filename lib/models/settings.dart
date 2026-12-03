/// Online / Offline, same meaning as the database's is_user_available():
/// an Offline that has passed its back-at time counts as Online.
class Availability {
  final String status;
  final String? reason;
  final DateTime? until;
  const Availability({required this.status, this.reason, this.until});

  factory Availability.fromJson(Map<String, dynamic> j) => Availability(
        status: (j['availability_status'] as String?) ?? 'online',
        reason: j['availability_reason'] as String?,
        until: DateTime.tryParse('${j['availability_until'] ?? ''}'),
      );

  bool isOnline(DateTime now) => status != 'offline' || (until != null && until!.isBefore(now));
}

const availabilityReasons = {'leave': 'Leave', 'late': 'Running late', 'other': 'Other'};

/// Null when the optional back-at time is acceptable (future, at most 14 days).
String? backAtProblem(DateTime? until, DateTime now) {
  if (until == null) return null;
  if (!until.isAfter(now) || until.isAfter(now.add(const Duration(days: 14)))) {
    return 'Back-at time must be in the future and within 14 days.';
  }
  return null;
}

/// Alert switches the server reads before sending to this person.
class NotificationPrefs {
  final bool newLead, followup, missed, reassign, ownerSummary;
  final String channel; // push | whatsapp | both
  const NotificationPrefs({
    this.newLead = true, this.followup = true, this.missed = true, this.reassign = true, this.ownerSummary = false, this.channel = 'push',
  });

  factory NotificationPrefs.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const NotificationPrefs();
    bool b(String k, bool d) => j[k] is bool ? j[k] as bool : d;
    final c = j['channel'];
    return NotificationPrefs(
      newLead: b('new_lead_alerts', true), followup: b('followup_alerts', true), missed: b('missed_followup_alerts', true),
      reassign: b('reassignment_alerts', true), ownerSummary: b('owner_summary_alerts', false),
      channel: const {'push', 'whatsapp', 'both'}.contains(c) ? c as String : 'push',
    );
  }

  Map<String, dynamic> toJson() => {
        'new_lead_alerts': newLead, 'followup_alerts': followup, 'missed_followup_alerts': missed,
        'reassignment_alerts': reassign, 'owner_summary_alerts': ownerSummary, 'channel': channel,
      };

  NotificationPrefs copy({bool? newLead, bool? followup, bool? missed, bool? reassign, bool? ownerSummary, String? channel}) =>
      NotificationPrefs(
        newLead: newLead ?? this.newLead, followup: followup ?? this.followup, missed: missed ?? this.missed,
        reassign: reassign ?? this.reassign, ownerSummary: ownerSummary ?? this.ownerSummary, channel: channel ?? this.channel,
      );
}
