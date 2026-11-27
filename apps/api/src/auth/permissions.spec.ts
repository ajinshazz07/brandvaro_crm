import { PERMISSION_KEYS, ROLE_KEYS, ROLE_PERMISSIONS, ROLE_SCOPE } from './permissions.js';

describe('permission matrix', () => {
  it('contains the nine required permissions', () => {
    for (const key of ['lead.create', 'lead.view', 'lead.edit', 'lead.delete', 'user.create', 'user.manage', 'branch.manage', 'reports.view', 'client.manage']) {
      expect(PERMISSION_KEYS).toContain(key);
    }
    expect(PERMISSION_KEYS).toHaveLength(15);
  });

  it('matches the agreed matrix', () => {
    expect(ROLE_PERMISSIONS.SUPER_ADMIN).toEqual(PERMISSION_KEYS.filter((p) => p !== 'lead.claim'));
    expect([...ROLE_PERMISSIONS.TELECALLER].sort()).toEqual(['lead.claim', 'lead.create', 'lead.edit', 'lead.view']);
    expect([...ROLE_PERMISSIONS.MANAGER].sort()).toEqual([
      'branch.view',
      'lead.assign',
      'lead.create',
      'lead.edit',
      'lead.reopen',
      'lead.view',
      'reports.view',
      'user.view',
    ]);
    expect(ROLE_PERMISSIONS.CLIENT_ADMIN).not.toContain('client.manage');
    expect(ROLE_PERMISSIONS.CLIENT_ADMIN).toContain('client.view');
  });

  it('lists no permission twice and only known ones', () => {
    for (const role of ROLE_KEYS) {
      expect(new Set(ROLE_PERMISSIONS[role]).size).toBe(ROLE_PERMISSIONS[role].length);
      for (const p of ROLE_PERMISSIONS[role]) expect(PERMISSION_KEYS).toContain(p);
    }
  });

  it('gives each role a scope', () => {
    expect(ROLE_SCOPE).toEqual({ SUPER_ADMIN: 'GLOBAL', CLIENT_ADMIN: 'TENANT', MANAGER: 'BRANCH', TELECALLER: 'OWN' });
  });
});
