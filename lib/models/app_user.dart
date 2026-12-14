/// Order = priority, identical to the web app. The highest role decides which
/// home screen opens. (It is NOT permission: row level security decides that.)
enum AppRole {
  superAdmin('super_admin', 'Super admin'),
  owner('owner', 'Owner'),
  bdm('bdm', 'BDM'),
  areaManager('area_manager', 'Area manager'),
  manager('manager', 'Branch manager'),
  headTelecaller('head_telecaller', 'Head telecaller'),
  telecaller('telecaller', 'Telecaller'),
  viewer('viewer', 'Viewer');

  final String db;
  final String label;
  const AppRole(this.db, this.label);

  static AppRole? fromDb(String value) {
    for (final r in AppRole.values) {
      if (r.db == value) return r;
    }
    return null;
  }
}

class RoleRow {
  final AppRole role;
  final String? clientId;
  final String? branchId;
  const RoleRow(this.role, this.clientId, this.branchId);
}

class AppUser {
  final String id;
  final String email;
  final String name;
  final List<RoleRow> roles;

  /// Clients and branches a BDM reaches through client_bdms / assigned branches.
  final List<String> bdmClientIds;

  /// Area manager assignments: (client, branch or null for the whole client).
  final List<(String, String?)> areas;

  /// The person's own narrowing choice; only ever makes the scope smaller.
  final String? selectedClientId, selectedBranchId;

  const AppUser({
    required this.id,
    required this.email,
    required this.name,
    required this.roles,
    this.bdmClientIds = const [],
    this.areas = const [],
    this.selectedClientId,
    this.selectedBranchId,
  });

  /// Several dealerships: super admin, BDM, multi-client area manager.
  bool get canPickClient =>
      topRole == AppRole.superAdmin || ((topRole == AppRole.bdm || topRole == AppRole.areaManager) && (_baseClients?.length ?? 0) > 1);

  AppUser withScope(String? clientId, String? branchId) => AppUser(
        id: id, email: email, name: name, roles: roles, bdmClientIds: bdmClientIds, areas: areas,
        selectedClientId: clientId, selectedBranchId: branchId,
      );

  List<String>? get _baseClients => switch (topRole) {
        AppRole.superAdmin => null,
        AppRole.bdm => bdmClientIds,
        AppRole.areaManager => {for (final a in areas) a.$1}.toList(),
        _ => _roleClient == null ? null : [_roleClient!],
      };

  String? get _roleClient {
    for (final r in roles) {
      if (r.clientId != null) return r.clientId;
    }
    return null;
  }

  AppRole get topRole => roles.map((r) => r.role).reduce((a, b) => a.index < b.index ? a : b);

  /// The one dealership this person works in now, if any.
  String? get clientId => selectedClientId ?? (_baseClients?.length == 1 ? _baseClients!.first : _roleClient);

  List<String> get branchIds => {for (final r in roles) if (r.branchId != null) r.branchId!}.toList();

  /// Call Recordings page, dashboard recording cards and playback. Only hides
  /// entry points: the server checks every recording request itself.
  bool get canPlayRecordings => roles.any((r) => _recordingRoles.contains(r.role));
  static const _recordingRoles = {
    AppRole.superAdmin, AppRole.owner, AppRole.bdm, AppRole.areaManager, AppRole.manager, AppRole.headTelecaller,
  };

  bool get isTelecaller => topRole == AppRole.telecaller;
  bool get isHeadTelecaller => topRole == AppRole.headTelecaller;
  bool get isFieldStaff => isTelecaller || isHeadTelecaller;
  bool get isViewer => topRole == AppRole.viewer;

  /// Same roles as the web's Online/Offline switch.
  bool get canSetAvailability => const {AppRole.telecaller, AppRole.headTelecaller, AppRole.manager}.contains(topRole);

  /// Clients every query is limited to; null = all (super admin only).
  /// Row level security is the real boundary: this keeps queries fast.
  List<String>? get scopeClientIds {
    final base = _baseClients;
    final s = selectedClientId;
    if (s != null && (base == null || base.contains(s))) return [s];
    return base;
  }

  /// Branches every query is limited to; null = every branch of the clients.
  List<String>? get scopeBranchIds {
    final base = _baseBranches;
    final s = selectedBranchId;
    if (s != null && (base == null || base.contains(s))) return [s];
    return base;
  }

  List<String>? get _baseBranches {
    if (topRole == AppRole.areaManager) {
      return areas.isEmpty || areas.any((a) => a.$2 == null) ? null : [for (final a in areas) a.$2!];
    }
    const byBranch = {AppRole.manager, AppRole.headTelecaller, AppRole.telecaller, AppRole.viewer};
    return byBranch.contains(topRole) && branchIds.isNotEmpty ? branchIds : null;
  }

  /// Database insert rules: owner, BDM, super admin, branch manager, HTC, telecaller.
  bool get canAddLeads => !const {AppRole.viewer, AppRole.areaManager}.contains(topRole);

  /// Same pages as the web menu for this role.
  bool get hasFollowUpPages => !isViewer;

  String get homeTitle => switch (topRole) {
        AppRole.superAdmin => 'Network Overview',
        AppRole.bdm => 'BDM Console',
        AppRole.owner => 'Dealership Dashboard',
        AppRole.areaManager => 'Area Dashboard',
        AppRole.manager => 'Branch Dashboard',
        AppRole.viewer => 'Overview',
        AppRole.headTelecaller || AppRole.telecaller => 'Workboard',
      };

  String get leadsTitle => isTelecaller ? 'My Leads' : 'Leads';

  /// Roles the web lets work or reassign any lead they can see.
  bool get isLeadManager => const {AppRole.superAdmin, AppRole.owner, AppRole.manager}.contains(topRole);
}
