DateTime? _date(dynamic v) => v == null ? null : DateTime.tryParse(v as String);

/// One row of the server view `leads_v`.
/// The phone is already masked by the server when you may not see it.
class Lead {
  final String id;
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
  final String? closureReason;
  final String? finalRemark;
  final String? lostReason;
  final int duplicateCount;
  final DateTime createdAt;

  const Lead({
    required this.id,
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
    required this.closureReason,
    required this.finalRemark,
    required this.lostReason,
    required this.duplicateCount,
    required this.createdAt,
  });

  factory Lead.fromJson(Map<String, dynamic> j) => Lead(
        id: j['id'] as String,
        branchId: j['branch_id'] as String?,
        branchName: j['branch_name'] as String?,
        name: j['name'] as String,
        phone: j['phone'] as String?,
        phoneVisible: (j['phone_visible'] as bool?) ?? false,
        email: j['email'] as String?,
        model: j['model'] as String?,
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
        closureReason: j['closure_reason'] as String?,
        finalRemark: j['final_remark'] as String?,
        lostReason: j['lost_reason'] as String?,
        duplicateCount: (j['duplicate_count'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.parse(j['created_at'] as String),
      );

  bool get isOpen => !LeadOptions.endStatuses.contains(status);
  bool get isOverdue => isOpen && nextFollowup != null && nextFollowup!.isBefore(DateTime.now());
}

class TimelineItem {
  final String kind;
  final String description;
  final DateTime createdAt;
  final String? userName;

  const TimelineItem(this.kind, this.description, this.createdAt, this.userName);

  factory TimelineItem.fromJson(Map<String, dynamic> j) => TimelineItem(
        j['kind'] as String,
        (j['description'] as String?) ?? '',
        DateTime.parse(j['created_at'] as String),
        j['user_name'] as String?,
      );
}

/// What the server says this user may do with this lead (for showing buttons).
class LeadPermissions {
  final bool work, pick, assign, route, reopen;
  const LeadPermissions({
    required this.work,
    required this.pick,
    required this.assign,
    required this.route,
    required this.reopen,
  });

  factory LeadPermissions.fromJson(Map<String, dynamic> j) => LeadPermissions(
        work: j['work'] == true,
        pick: j['pick'] == true,
        assign: j['assign'] == true,
        route: j['route'] == true,
        reopen: j['reopen'] == true,
      );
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

/// Fixed lists that must match the server functions.
class LeadOptions {
  static const endStatuses = {
    'Sale Closed', 'Lost', 'Not Interested', 'No Response', 'Invalid', 'Duplicate',
  };

  /// Statuses a user can pick by hand (Sale Closed goes through Close Sale).
  static const manualStatuses = [
    'Contacted', 'Follow-up', 'Hot', 'Warm', 'Cold',
    'Test Drive Scheduled', 'Test Drive Completed', 'Booking',
    'Lost', 'Not Interested', 'No Response', 'Invalid', 'Duplicate',
  ];

  static const callOutcomes = [
    'Connected', 'Interested', 'Call Back Later', 'Not Answered', 'Busy', 'Switched Off',
    'Booking', 'Sale Closed', 'Not Interested', 'Purchased Elsewhere',
    'Wrong Number', 'Duplicate Lead', 'Do Not Call', 'Unreachable',
  ];

  /// Outcomes that need a follow-up date from the user.
  static const outcomesNeedingFollowup = {'Connected', 'Interested'};

  /// Outcomes where the server sets tomorrow 10:00 if you leave it empty.
  static const outcomesWithDefaultRetry = {'Call Back Later', 'Not Answered', 'Busy', 'Switched Off'};

  static const closureReasons = [
    'Vehicle Delivered', 'Booking Confirmed', 'Invoice Generated',
    'Finance Approved and Delivered', 'Exchange Delivered', 'Direct Purchase Completed', 'Other',
  ];

  static const lostReasons = [
    'Purchased Elsewhere', 'Price Too High', 'Finance Rejected', 'Changed Mind', 'Other',
  ];

  static const temperatures = ['Hot', 'Warm', 'Cold'];
  static const paymentTypes = ['Cash', 'Finance', 'Exchange'];
  static const sources = ['Walk-in', 'Phone Call', 'Referral', 'Facebook', 'Instagram', 'Website', 'Other'];
}
