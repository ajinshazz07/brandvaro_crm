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

  const AppUser({
    required this.id,
    required this.email,
    required this.name,
    required this.roles,
    this.bdmClientIds = const [],
  });

  AppRole get topRole => roles.map((r) => r.role).reduce((a, b) => a.index < b.index ? a : b);

  String? get clientId {
    for (final r in roles) {
      if (r.clientId != null) return r.clientId;
    }
    return null;
  }

  List<String> get branchIds => {for (final r in roles) if (r.branchId != null) r.branchId!}.toList();

  bool get isTelecaller => topRole == AppRole.telecaller;
  bool get isHeadTelecaller => topRole == AppRole.headTelecaller;
  bool get isFieldStaff => isTelecaller || isHeadTelecaller;
  bool get isViewer => topRole == AppRole.viewer;

  /// Same roles as the web's Online/Offline switch.
  bool get canSetAvailability => const {AppRole.telecaller, AppRole.headTelecaller, AppRole.manager}.contains(topRole);

  /// Roles the web lets work or reassign any lead they can see.
  bool get isLeadManager => const {AppRole.superAdmin, AppRole.owner, AppRole.manager}.contains(topRole);
}
