import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/utils/lead_rules.dart';
import '../models/app_user.dart';
import '../models/lead_filter.dart';

/// Each tile and its list share one filter here, so the numbers always match.
/// The base scope equals the web's `lead_aggregate_counts`.
class LeadMetrics {
  static bool sortByFollowup(String metric) =>
      const {'my_today_followups', 'my_overdue', 'overdue'}.contains(metric);

  static PostgrestFilterBuilder<T> apply<T>(PostgrestFilterBuilder<T> query, String metric, AppUser me, DateTime now,
      {String? branchId, LeadFilter? filter}) {
    String iso(DateTime d) => d.toUtc().toIso8601String();
    final nowIso = iso(now);
    final day = istDayStart(now);
    final dayEnd = iso(day.add(const Duration(days: 1)));
    final month = iso(istMonthStart(now));

    var q = _scope(query, me);
    if (branchId != null) q = q.eq('branch_id', branchId);
    final f = filter ?? const LeadFilter();
    q = _filtered(q, f);
    // The general lists show open leads unless a status is chosen.
    final anyStatus = f.statuses.isNotEmpty && const {'open', 'my_open'}.contains(metric);
    PostgrestFilterBuilder<T> open(PostgrestFilterBuilder<T> x) =>
        anyStatus ? x : x.not('status', 'in', terminalStatuses.toList());
    PostgrestFilterBuilder<T> mine(PostgrestFilterBuilder<T> x) => x.or(me.isHeadTelecaller
        ? 'head_telecaller_id.eq.${me.id},picked_by.eq.${me.id},assigned_to.eq.${me.id}'
        : 'assigned_to.eq.${me.id},picked_by.eq.${me.id}');

    switch (metric) {
      case 'new_today':
        q = q.gte('created_at', iso(day)).lt('created_at', dayEnd);
        return me.isTelecaller ? open(q).isFilter('first_response_mins', null) : q;
      case 'my_pending':
        return open(mine(q))
            .isFilter('first_response_mins', null)
            .or('call_attempts.is.null,call_attempts.eq.0')
            .or('next_followup.is.null,next_followup.lte.$nowIso');
      case 'my_today_followups':
        return open(mine(q)).gte('next_followup', iso(day)).lt('next_followup', dayEnd);
      case 'my_overdue':
        return open(mine(q)).lt('next_followup', nowIso);
      case 'my_open':
        return open(mine(q));
      case 'htc_to_assign':
        // Picked by this Head Telecaller, not yet given to a telecaller.
        return open(q)
            .eq('head_telecaller_id', me.id)
            .isFilter('assigned_to', null)
            .isFilter('assigned_user_id', null)
            .isFilter('head_tc_assigned_at', null);
      case 'my_sales_month':
        return q.eq('status', 'Sale Closed').eq('closed_by', me.id).gte('converted_at', month);
      case 'pool':
        return open(_unowned(q)).gte('created_at', iso(now.subtract(const Duration(days: 30))));
      case 'queue':
        return open(_unowned(q)).or('queue_visible.is.null,queue_visible.eq.true').isFilter('head_tc_assigned_at', null);
      case 'hot_pending':
        q = open(q).eq('temperature', 'Hot');
        return me.isHeadTelecaller ? q.isFilter('head_tc_called_at', null) : q.isFilter('first_response_mins', null);
      case 'sales_month':
        q = q.eq('status', 'Sale Closed').gte('converted_at', month);
        return me.isHeadTelecaller ? q.eq('closed_head_telecaller_id', me.id) : q;
      case 'bookings_month':
        return q.eq('status', 'Booking').gte('booking_at', month);
      case 'bookings':
        return q.eq('status', 'Booking').not('booking_at', 'is', null);
      case 'stale_picks':
        return q
            .not('picked_by', 'is', null)
            .lt('picked_at', iso(now.subtract(const Duration(minutes: 30))))
            .isFilter('next_followup', null)
            .or('call_attempts.is.null,call_attempts.eq.0')
            .not('status', 'in', [...terminalStatuses, 'Booking']);
      case 'open':
        return open(q);
      case 'work_uncontacted':
        q = open(q)
            .isFilter('first_response_mins', null)
            .or('call_attempts.is.null,call_attempts.eq.0')
            .or('contact_verified.is.null,contact_verified.eq.false');
        return me.isTelecaller
            ? q.or('assigned_to.eq.${me.id},and(assigned_to.is.null,queue_visible.eq.true,status.eq.New)')
            : q;
      case 'uncontacted':
        return open(q).isFilter('first_response_mins', null);
      case 'hot':
        return open(q).eq('temperature', 'Hot');
      case 'overdue':
        return open(q).lt('next_followup', nowIso);
      case 'unassigned':
        return open(_unowned(q));
      case 'needs_routing':
        return open(q).eq('needs_branch_assignment', true);
    }
    throw ArgumentError('Unknown metric $metric');
  }

  static PostgrestFilterBuilder<T> _filtered<T>(PostgrestFilterBuilder<T> query, LeadFilter f) {
    var q = query;
    if (f.statuses.isNotEmpty) q = q.inFilter('status', f.statuses.toList());
    if (f.sources.isNotEmpty) q = q.inFilter('source', f.sources.toList());
    final s = f.staffId;
    if (s != null) q = q.or('picked_by.eq.$s,assigned_to.eq.$s,assigned_user_id.eq.$s,head_telecaller_id.eq.$s');
    if (f.from != null) q = q.gte('created_at', istDateStart(f.from!).toIso8601String());
    if (f.to != null) q = q.lt('created_at', istDateStart(DateTime.utc(f.to!.year, f.to!.month, f.to!.day + 1)).toIso8601String());
    return q;
  }

  static PostgrestFilterBuilder<T> _unowned<T>(PostgrestFilterBuilder<T> q) => q
      .isFilter('picked_by', null)
      .isFilter('assigned_to', null)
      .isFilter('assigned_user_id', null)
      .isFilter('head_telecaller_id', null);

  /// Row level security is the real boundary; these filters only narrow it.
  static PostgrestFilterBuilder<T> _scope<T>(PostgrestFilterBuilder<T> query, AppUser me) {
    var q = query
        .or('archived.is.null,archived.eq.false')
        .isFilter('deleted_at', null)
        .or('source_verified.is.null,source_verified.eq.true')
        .isFilter('review_reason', null)
        .or('is_test.is.null,is_test.eq.false');
    // Always narrow by client and branch. Without it the database checks
    // visibility on every lead of every client and times out.
    final clients = me.scopeClientIds, branches = me.scopeBranchIds;
    if (clients != null) q = q.inFilter('client_id', clients);
    if (branches != null) q = q.inFilter('branch_id', branches);
    return q;
  }
}
