import '../core/api.dart';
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

  /// Send back to the common queue (owner, branch manager, super admin).
  final bool release;

  /// Assigning needs a reason (not on the Head Telecaller path, as on the web).
  final bool reasonNeeded;
  const LeadPermissions({
    required this.work,
    required this.pick,
    required this.assign,
    required this.route,
    required this.reopen,
    this.release = false,
    this.reasonNeeded = true,
  });
}

/// A telecaller a lead can be given to.
class StaffChoice {
  final String id, name;
  final bool offline;
  const StaffChoice(this.id, this.name, {this.offline = false});
}

/// Same reasons as the web's Reassign dialog.
const reassignReasons = [
  'Not contacted',
  'Follow-up missed',
  'Staff unavailable',
  'Wrong branch',
  'Customer requested another branch',
  'Manager decision',
  'Other',
];

/// "Reason: note", as the web stores it.
String reassignReason(String reason, String note) => note.trim().isEmpty ? reason : '$reason: ${note.trim()}';

class DistributeResult {
  final int assigned, skipped, telecallers;
  final String? reason;
  const DistributeResult({required this.assigned, required this.skipped, required this.telecallers, this.reason});

  factory DistributeResult.fromJson(Map<String, dynamic> j) => DistributeResult(
        assigned: (j['assigned'] as num?)?.toInt() ?? 0,
        skipped: (j['skipped'] as num?)?.toInt() ?? 0,
        telecallers: (j['telecallers'] as num?)?.toInt() ?? 0,
        reason: j['reason'] as String?,
      );

  String get message {
    if (reason == 'no_active_telecallers') return 'No active telecallers in this branch, so nothing was assigned.';
    if (assigned == 0) return 'The queue is empty. Nothing to assign.';
    final per = telecallers > 0 ? ' between $telecallers telecaller${telecallers == 1 ? '' : 's'}' : '';
    final skip = skipped > 0 ? ' $skipped were taken by someone else first.' : '';
    return '$assigned lead${assigned == 1 ? '' : 's'} shared$per.$skip';
  }
}

class LeadDetail {
  final Lead lead;
  final List<TimelineItem> timeline;
  final LeadPermissions can;

  /// Someone else's live call lock on this lead, from `get_lead_lock_state`.
  final DateTime? otherCallerUntil;

  /// The Head Telecaller qualification steps; null when they do not apply.
  final HeadTcProgress? headTc;
  const LeadDetail(this.lead, this.timeline, this.can, {this.otherCallerUntil, this.headTc});
}

/// The web's Head Telecaller panel, for the HTC of a Head Telecaller branch:
/// pick → first contact → first remark → assign to a telecaller.
class HeadTcProgress {
  final bool pickedByMe, pickedByOther, called, hasRemark, assigned;
  const HeadTcProgress({
    required this.pickedByMe,
    required this.pickedByOther,
    required this.called,
    required this.hasRemark,
    required this.assigned,
  });

  /// The server refuses an assignment before first contact and a remark.
  bool get canAssign => assigned || (pickedByMe && called && hasRemark);

  /// "Mark first contact made" is offered until the contact is logged.
  bool get canMarkCalled => pickedByMe && !called && !assigned;

  /// Why the Assign button is off, or null when it is on.
  String? get assignBlocker {
    if (canAssign) return null;
    if (!called) return 'Call or WhatsApp the customer before assigning staff.';
    return 'Add the first remark before assigning staff (Log call or Update status).';
  }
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
    'Contacted',
    'Follow-up',
    'Hot',
    'Warm',
    'Cold',
    'Test Drive Scheduled',
    'Test Drive Completed',
    'Booking',
    'Lost',
    'Not Interested',
    'No Response',
    'Invalid',
    'Duplicate',
  ];

  static const callOutcomes = [
    'Connected',
    'Interested',
    'Not Interested',
    'Call Back Later',
    'Not Answered',
    'Busy',
    'Switched Off',
    'Wrong Number',
    'Duplicate Lead',
    'Booking',
    'Sale Closed',
  ];

  /// Outcomes that need a follow-up date from the user.
  static const outcomesNeedingFollowup = {'Connected', 'Interested'};

  /// Outcomes that default to tomorrow 10:00 when left empty.
  static const outcomesWithDefaultRetry = {'Call Back Later', 'Not Answered', 'Busy', 'Switched Off'};

  static const closureReasons = [
    'Vehicle Delivered',
    'Booking Confirmed',
    'Invoice Generated',
    'Finance Approved & Delivered',
    'Exchange Delivered',
    'Direct Purchase Completed',
    'Other',
  ];

  static const lostReasons = [
    'Purchased Elsewhere',
    'Price Too High',
    'Finance Rejected',
    'Changed Mind',
    'Other',
  ];

  static const temperatures = ['Hot', 'Warm', 'Cold'];
  static const paymentTypes = ['Loan', 'Ready Cash', 'Exchange', 'Finance + Exchange', 'Not Decided'];
  static const sources = [
    'Walk-In',
    'Phone Call',
    'Referral',
    'WhatsApp',
    'Facebook',
    'Instagram',
    'Website',
    'Other',
  ];
}

/// A call save in progress. Step 1 (the call itself) is always saved first;
/// the flags say which later steps are on the server.
class CallSave {
  final Lead lead;
  final String outcome, text;
  final DateTime? next;
  final DateTime at;
  final int? durationSec;
  final String? model, paymentType, temperature;
  bool timelineDone = false, leadDone = false, followupsDone = false;
  String? finalStatus;

  CallSave({
    required this.lead,
    required this.outcome,
    required this.text,
    required this.next,
    required this.at,
    this.durationSec,
    this.model,
    this.paymentType,
    this.temperature,
  });

  bool get complete => timelineDone && leadDone && followupsDone;

  /// What is still missing, in plain words.
  List<String> get missing => [
        if (!timelineDone) 'the timeline entry',
        if (!leadDone) 'the lead status and remarks',
        if (!followupsDone) next == null ? 'closing old follow-ups' : 'the next follow-up',
      ];
}

/// The call was saved but a later step was not. [save] can be finished.
class PartialCallSave extends AppException {
  final CallSave save;
  const PartialCallSave(this.save, String reason) : super(reason);
}
