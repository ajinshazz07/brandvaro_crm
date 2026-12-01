import '../core/api.dart';
import '../models/lead.dart';

/// Every lead read and write. Reads come from `leads_v` (filtered + masked
/// on the server). Writes are `rpc_*` functions, which hold all the rules.
class LeadRepository {
  // ---------------- Reads ----------------

  /// Tile numbers. Same server definition as [list], so tile == list.
  Future<Map<String, int>> counts(List<String> metrics) async {
    final res = await api(() => db.rpc('rpc_metric_counts', params: {'p_metrics': metrics}));
    return (res as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));
  }

  Future<List<Lead>> list(String metric, {String? search, int offset = 0, int limit = 30}) async {
    final res = await api(() => db.rpc('rpc_metric_leads', params: {
          'p_metric': metric,
          'p_search': search,
          'p_limit': limit,
          'p_offset': offset,
        }));
    return (res as List).map((e) => Lead.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<LeadDetail> detail(String leadId) async {
    final res = await api(() => db.rpc('rpc_get_lead', params: {'p_lead': leadId})) as Map<String, dynamic>;
    return LeadDetail(
      Lead.fromJson(res['lead'] as Map<String, dynamic>),
      (res['timeline'] as List).map((e) => TimelineItem.fromJson(e as Map<String, dynamic>)).toList(),
      LeadPermissions.fromJson(res['can'] as Map<String, dynamic>),
    );
  }

  Future<List<NamedItem>> myBranches() async {
    final res = await api(() => db.rpc('rpc_my_branches'));
    return (res as List).map((e) => NamedItem(e['id'] as String, e['name'] as String)).toList();
  }

  Future<List<NamedItem>> branchTelecallers(String branchId) async {
    final res = await api(() => db.rpc('rpc_branch_telecallers', params: {'p_branch': branchId}));
    return (res as List).map((e) => NamedItem(e['user_id'] as String, e['full_name'] as String)).toList();
  }

  // ---------------- Actions ----------------

  Future<void> pick(String leadId) => api(() => db.rpc('rpc_pick_lead', params: {'p_lead': leadId}));

  /// Takes the 90-second call lock and returns the number to dial.
  Future<String> startCall(String leadId) async =>
      (await api(() => db.rpc('rpc_start_call', params: {'p_lead': leadId}))) as String;

  /// Saves the whole call outcome in ONE server transaction.
  /// Returns true when the app must open the Close Sale form next.
  Future<bool> logCall({
    required String leadId,
    required String outcome,
    required String remarks,
    DateTime? nextFollowup,
    int? durationSec,
    String? model,
    String? paymentType,
    String? temperature,
  }) async {
    final res = await api(() => db.rpc('rpc_log_call', params: {
          'p_lead': leadId,
          'p_outcome': outcome,
          'p_remarks': remarks,
          'p_next_followup': nextFollowup?.toUtc().toIso8601String(),
          'p_duration_sec': durationSec,
          'p_model': model,
          'p_payment_type': paymentType,
          'p_temperature': temperature,
        })) as Map<String, dynamic>;
    return res['needs_closure'] == true;
  }

  Future<void> updateStatus({
    required String leadId,
    required String status,
    required String remarks,
    DateTime? nextFollowup,
    String? lostReason,
    String? temperature,
  }) =>
      api(() => db.rpc('rpc_update_status', params: {
            'p_lead': leadId,
            'p_status': status,
            'p_remarks': remarks,
            'p_next_followup': nextFollowup?.toUtc().toIso8601String(),
            'p_lost_reason': lostReason,
            'p_temperature': temperature,
          }));

  Future<void> closeSale({
    required String leadId,
    required String reason,
    required String finalRemark,
    String? reasonOther,
  }) =>
      api(() => db.rpc('rpc_close_sale', params: {
            'p_lead': leadId,
            'p_reason': reason,
            'p_final_remark': finalRemark,
            'p_reason_other': reasonOther,
          }));

  Future<void> assign(String leadId, String userId) =>
      api(() => db.rpc('rpc_assign_lead', params: {'p_lead': leadId, 'p_user': userId}));

  Future<void> route(String leadId, String branchId) =>
      api(() => db.rpc('rpc_route_lead', params: {'p_lead': leadId, 'p_branch': branchId}));

  /// Returns the server result: status = created | re_enquiry | duplicate_found.
  Future<Map<String, dynamic>> addLead({
    required String branchId,
    required String name,
    required String phone,
    String? model,
    String? source,
    String? remarks,
    bool confirmDuplicate = false,
  }) async {
    final res = await api(() => db.rpc('rpc_add_lead', params: {
          'p_branch': branchId,
          'p_name': name,
          'p_phone': phone,
          'p_model': model,
          'p_source': source,
          'p_remarks': remarks,
          'p_confirm_duplicate': confirmDuplicate,
        }));
    return Map<String, dynamic>.from(res as Map);
  }
}
