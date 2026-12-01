import '../core/utils/lead_rules.dart';

DateTime? _date(dynamic v) => v == null ? null : DateTime.tryParse(v as String);

/// One row of the shared `leads` table, with names looked up.
/// The phone is already masked when this user should not see it (web rule).
class Lead {
  final String id;
  final String clientId;
  final String? branchId;
  final String? branchName;
  final String name;
  final String? phone;
  final bool phoneVisible;
  final String? email;
  final String? model;
  final String? paymentType;
  final String source;
  final String? campaign;
  final String status;
  final String? temperature;
  final String? assignedTo;
  final String? assigneeName;
  final int callAttempts;
  final int? firstResponseMins;
  final DateTime? nextFollowup;
  final DateTime? lastActionAt;
  final DateTime? convertedAt;
  final String? finalRemark;
  final String? lostReason;
  final int duplicateCount;
  final DateTime createdAt;

  const Lead({
    required this.id,
    required this.clientId,
    required this.branchId,
    required this.branchName,
    required this.name,
    required this.phone,
    required this.phoneVisible,
    required this.email,
    required this.model,
    required this.paymentType,
    required this.source,
    required this.campaign,
    required this.status,
    required this.temperature,
    required this.assignedTo,
    required this.assigneeName,
    required this.callAttempts,
    required this.firstResponseMins,
    required this.nextFollowup,
    required this.lastActionAt,
    required this.convertedAt,
    required this.finalRemark,
    required this.lostReason,
    required this.duplicateCount,
    required this.createdAt,
  });

  factory Lead.fromJson(Map<String, dynamic> j) => Lead(
        id: j['id'] as String,
        clientId: j['client_id'] as String,
        branchId: j['branch_id'] as String?,
        branchName: j['branch_name'] as String?,
        name: j['name'] as String,
        phone: j['phone'] as String?,
        phoneVisible: (j['phone_visible'] as bool?) ?? false,
        email: j['email'] as String?,
        model: (j['model_name'] ?? j['model']) as String?,
        paymentType: j['payment_type'] as String?,
        source: (j['source'] as String?) ?? '',
        campaign: j['campaign'] as String?,
        status: j['status'] as String,
        temperature: j['temperature'] as String?,
        assignedTo: j['assigned_to'] as String?,
        assigneeName: j['assignee_name'] as String?,
        callAttempts: (j['call_attempts'] as num?)?.toInt() ?? 0,
        firstResponseMins: (j['first_response_mins'] as num?)?.toInt(),
        nextFollowup: _date(j['next_followup']),
        lastActionAt: _date(j['last_action_at']),
        convertedAt: _date(j['converted_at']),
        finalRemark: (j['final_remark'] ?? j['remarks']) as String?,
        lostReason: j['lost_reason'] as String?,
        duplicateCount: (j['duplicate_count'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.parse(j['created_at'] as String),
      );

  bool get isOpen => !terminalStatuses.contains(status);
  bool get isOverdue => isOpen && nextFollowup != null && nextFollowup!.isBefore(DateTime.now());
}

class TimelineItem {
  final String kind;
  final String description;
  final DateTime createdAt;
  final String? userName;

  const TimelineItem(this.kind, this.description, this.createdAt, this.userName);

  factory TimelineItem.fromJson(Map<String, dynamic> j) => TimelineItem(
        (j['kind'] as String?) ?? 'activity',
        ((j['text'] ?? j['description']) as String?) ?? '',
        DateTime.parse(j['created_at'] as String),
        j['user_name'] as String?,
      );
}

/// Which buttons to show. Row level security still decides every action.
class LeadPermissions {
  final bool work, pick, assign, route, reopen;
  const LeadPermissions({
    required this.work,
    required this.pick,
    required this.assign,
    required this.route,
    required this.reopen,
  });
}

class LeadDetail {
  final Lead lead;
  final List<TimelineItem> timeline;
  final LeadPermissions can;
  const LeadDetail(this.lead, this.timeline, this.can);
}

class NamedItem {
  final String id;
  final String name;
  const NamedItem(this.id, this.name);
}

/// Fixed lists that match the web app and the database enums.
class LeadOptions {
  static const endStatuses = terminalStatuses;

  /// Statuses a user can pick by hand (Sale Closed goes through Close Sale).
  static const manualStatuses = [
    'Contacted', 'Follow-up', 'Hot', 'Warm', 'Cold',
    'Test Drive Scheduled', 'Test Drive Completed', 'Booking',
    'Lost', 'Not Interested', 'No Response', 'Invalid', 'Duplicate',
  ];

  static const callOutcomes = [
    'Connected', 'Interested', 'Not Interested', 'Call Back Later', 'Not Answered', 'Busy',
    'Switched Off', 'Wrong Number', 'Duplicate Lead', 'Booking', 'Sale Closed',
  ];

  /// Outcomes that need a follow-up date from the user.
  static const outcomesNeedingFollowup = {'Connected', 'Interested'};

  /// Outcomes that default to tomorrow 10:00 when left empty.
  static const outcomesWithDefaultRetry = {'Call Back Later', 'Not Answered', 'Busy', 'Switched Off'};

  static const closureReasons = [
    'Vehicle Delivered', 'Booking Confirmed', 'Invoice Generated',
    'Finance Approved & Delivered', 'Exchange Delivered', 'Direct Purchase Completed', 'Other',
  ];

  static const lostReasons = [
    'Purchased Elsewhere', 'Price Too High', 'Finance Rejected', 'Changed Mind', 'Other',
  ];

  static const temperatures = ['Hot', 'Warm', 'Cold'];
  static const paymentTypes = ['Loan', 'Ready Cash', 'Exchange', 'Finance + Exchange', 'Not Decided'];
  static const sources = [
    'Walk-In', 'Phone Call', 'Referral', 'WhatsApp', 'Facebook', 'Instagram', 'Website', 'Other',
  ];
}
