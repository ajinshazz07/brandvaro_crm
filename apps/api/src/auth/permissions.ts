// The single definition of roles and what each may do. The migration seeds the
// same rows into roles, permissions and role_permissions; test/rbac.db-spec.ts
// fails if the two ever differ. Change both together, in a new migration.

export const ROLE_KEYS = ['SUPER_ADMIN', 'CLIENT_ADMIN', 'MANAGER', 'TELECALLER'] as const;
export type RoleKey = (typeof ROLE_KEYS)[number];

export const PERMISSION_KEYS = [
  'client.view',
  'client.manage',
  'branch.view',
  'branch.manage',
  'user.view',
  'user.create',
  'user.manage',
  'user.credentials',
  'lead.view',
  'lead.create',
  'lead.edit',
  'lead.assign',
  'lead.claim',
  'lead.reopen',
  'lead.delete',
  'reports.view',
] as const;
export type PermissionKey = (typeof PERMISSION_KEYS)[number];

/** Which records a role reaches. Applied in the isolation phase. */
export type RoleScope = 'GLOBAL' | 'TENANT' | 'BRANCH' | 'OWN';

export const ROLE_SCOPE: Record<RoleKey, RoleScope> = {
  SUPER_ADMIN: 'GLOBAL',
  CLIENT_ADMIN: 'TENANT',
  MANAGER: 'BRANCH',
  TELECALLER: 'OWN',
};

export const ROLE_NAMES: Record<RoleKey, string> = {
  SUPER_ADMIN: 'Super admin',
  CLIENT_ADMIN: 'Client admin',
  MANAGER: 'Manager',
  TELECALLER: 'Telecaller',
};

export const PERMISSION_DESCRIPTIONS: Record<PermissionKey, string> = {
  'client.view': 'See clients',
  'client.manage': 'Add, rename and deactivate clients',
  'branch.view': 'See branches',
  'branch.manage': 'Add, rename and deactivate branches',
  'user.view': 'See users',
  'user.create': 'Add users',
  'user.manage': "Change users' role, branch and status",
  'user.credentials': "Change users' username and password",
  'lead.view': 'See leads',
  'lead.create': 'Add leads',
  'lead.edit': 'Edit leads and record call outcomes',
  'lead.assign': 'Route and assign leads',
  'lead.claim': 'Take an unassigned lead',
  'lead.reopen': 'Reopen a sold or lost lead',
  'lead.delete': 'Delete leads',
  'reports.view': 'See dashboards and reports',
};

export const ROLE_PERMISSIONS: Record<RoleKey, readonly PermissionKey[]> = {
  SUPER_ADMIN: PERMISSION_KEYS.filter((p) => p !== 'lead.claim'),
  CLIENT_ADMIN: [
    'client.view',
    'branch.view',
    'branch.manage',
    'user.view',
    'user.create',
    'user.manage',
    'lead.view',
    'lead.create',
    'lead.edit',
    'lead.assign',
    'lead.reopen',
    'lead.delete',
    'reports.view',
  ],
  MANAGER: ['branch.view', 'user.view', 'lead.view', 'lead.create', 'lead.edit', 'lead.assign', 'lead.reopen', 'reports.view'],
  TELECALLER: ['lead.view', 'lead.create', 'lead.edit', 'lead.claim'],
};
