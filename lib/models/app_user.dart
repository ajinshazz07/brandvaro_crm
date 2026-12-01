/// Order = priority. The highest role decides which home screen opens.
/// (It is NOT permission — the server decides permission.)
enum AppRole {
  superAdmin('super_admin', 'Super admin'),
  bdm('bdm', 'BDM'),
  owner('owner', 'Owner'),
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

  const AppUser({required this.id, required this.email, required this.name, required this.roles});

  AppRole get topRole => roles.map((r) => r.role).reduce((a, b) => a.index < b.index ? a : b);

  bool get isTelecaller => topRole == AppRole.telecaller;
  bool get isHeadTelecaller => topRole == AppRole.headTelecaller;
  bool get isFieldStaff => isTelecaller || isHeadTelecaller;
  bool get isViewer => topRole == AppRole.viewer;
}
