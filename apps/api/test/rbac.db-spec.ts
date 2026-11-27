import { readFileSync } from 'node:fs';
import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { PERMISSION_KEYS, ROLE_KEYS, ROLE_PERMISSIONS, ROLE_SCOPE } from '../src/auth/permissions.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';
import { MISMATCHED_USERS } from './helpers.js';


describe('roles, permissions and user access', () => {
  let app: INestApplication;
  let db: DatabaseService;
  const id: Record<string, string> = {};
  const cookie: Record<string, string> = {};
  const as = (who: string) => ({
    get: (path: string) => request(app.getHttpServer()).get(`/api${path}`).set('cookie', cookie[who]),
  });

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
    db = app.get(DatabaseService);
    await db.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;

    id.a = (await db.tenant.create({ data: { name: 'A' } })).id;
    id.b = (await db.tenant.create({ data: { name: 'B' } })).id;
    id.a1 = (await db.branch.create({ data: { tenantId: id.a, name: 'A1' } })).id;
    id.a2 = (await db.branch.create({ data: { tenantId: id.a, name: 'A2' } })).id;
    id.b1 = (await db.branch.create({ data: { tenantId: id.b, name: 'B1' } })).id;
    const people: Record<string, object> = {
      super: { role: 'SUPER_ADMIN' },
      adminA: { role: 'CLIENT_ADMIN', tenantId: id.a },
      managerA1: { role: 'MANAGER', tenantId: id.a, branchId: id.a1 },
      callerA1: { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 },
      callerA2: { role: 'TELECALLER', tenantId: id.a, branchId: id.a2 },
      callerB1: { role: 'TELECALLER', tenantId: id.b, branchId: id.b1 },
    };
    for (const [key, data] of Object.entries(people)) {
      const user = await db.user.create({
        data: { name: key, email: `${key.toLowerCase()}@rbac.example.test`, passwordHash: 'x', ...data } as never,
      });
      id[key] = user.id;
      cookie[key] = `access_token=${await signAccessToken(user.id, process.env.JWT_SECRET!)}`;
    }
  });

  afterAll(() => app.close());

  it('seeds exactly the code matrix', async () => {
    const rows = await db.rolePermission.findMany();
    const fromDb = Object.fromEntries(
      ROLE_KEYS.map((r) => [r, rows.filter((x) => x.roleKey === r).map((x) => x.permissionKey).sort()]),
    );
    expect(fromDb).toEqual(Object.fromEntries(ROLE_KEYS.map((r) => [r, [...ROLE_PERMISSIONS[r]].sort()])));
    expect((await db.permission.findMany()).map((p) => p.key).sort()).toEqual([...PERMISSION_KEYS].sort());
    expect(Object.fromEntries((await db.accessRole.findMany()).map((r) => [r.key, r.scope]))).toEqual(ROLE_SCOPE);
  });

  it('copies every new user into user_roles and user_branches', async () => {
    expect(await db.userRole.findUnique({ where: { userId: id.callerA1 } })).toMatchObject({ roleKey: 'TELECALLER', tenantId: id.a });
    expect(await db.userRole.findUnique({ where: { userId: id.super } })).toMatchObject({ roleKey: 'SUPER_ADMIN', tenantId: null });
    expect(await db.userBranch.findMany({ where: { userId: id.callerA1 } })).toEqual([
      expect.objectContaining({ branchId: id.a1, tenantId: id.a }),
    ]);
    expect(await db.userBranch.count({ where: { userId: id.adminA } })).toBe(0);
  });

  it('follows role and branch changes, including by plain SQL, keeping one branch', async () => {
    await db.$executeRaw`UPDATE users SET branch_id = ${id.a2}::uuid WHERE id = ${id.callerA1}::uuid`;
    expect((await db.userBranch.findMany({ where: { userId: id.callerA1 } })).map((b) => b.branchId)).toEqual([id.a2]);
    await db.$executeRaw`UPDATE users SET role = 'MANAGER' WHERE id = ${id.callerA1}::uuid`;
    expect((await db.userRole.findUniqueOrThrow({ where: { userId: id.callerA1 } })).roleKey).toBe('MANAGER');
  });

  it("refuses another client's branch and a role in the wrong place", async () => {
    await expect(
      db.userBranch.create({ data: { userId: id.callerA1, branchId: id.b1, tenantId: id.a } }),
    ).rejects.toMatchObject({ code: 'P2003' });
    await expect(
      db.$executeRaw`UPDATE user_roles SET tenant_id = ${id.a}::uuid WHERE user_id = ${id.super}::uuid`,
    ).rejects.toThrow('user_roles_tenant_matches_role');
    await expect(
      db.$executeRaw`UPDATE user_roles SET tenant_id = NULL WHERE user_id = ${id.adminA}::uuid`,
    ).rejects.toThrow('user_roles_tenant_matches_role');
  });

  it('keeps old and new data in agreement for every user', async () => {
    expect(await db.$queryRawUnsafe(MISMATCHED_USERS)).toEqual([]);
  });

  // Signed-in context. These run last: they change users.

  it('builds the context for each role', async () => {
    const me = async (who: string) => (await as(who).get('/auth/me').expect(200)).body.user;
    expect(await me('super')).toMatchObject({ role: 'SUPER_ADMIN', tenantId: null, branchIds: [], branchId: null });
    expect((await me('super')).permissions).toEqual([...ROLE_PERMISSIONS.SUPER_ADMIN].sort());
    expect(await me('managerA1')).toMatchObject({ role: 'MANAGER', tenantId: id.a, branchIds: [id.a1], branchId: id.a1 });
    expect((await me('callerA2')).permissions).toEqual(['lead.claim', 'lead.create', 'lead.edit', 'lead.view']);
    // The hash must not leak. (mustChangePassword is an allowed field.)
    expect(JSON.stringify(await me('adminA'))).not.toMatch(/passwordHash|password_hash|argon/i);
  });

  it('reads role and branches fresh on every request', async () => {
    await db.user.update({ where: { id: id.callerA2 }, data: { role: 'MANAGER' } });
    expect((await as('callerA2').get('/auth/me').expect(200)).body.user.permissions).toContain('lead.assign');
  });

  it('treats a user with no role assignment as signed out', async () => {
    await db.userRole.delete({ where: { userId: id.callerB1 } });
    await as('callerB1').get('/auth/me').expect(401);
  });

  // Found in the final review.

  const newUser = async (key: string, data: object) => {
    const user = await db.user.create({
      data: { name: key, email: `${key.toLowerCase()}@rbac.example.test`, passwordHash: 'x', ...data } as never,
    });
    id[key] = user.id;
    cookie[key] = `access_token=${await signAccessToken(user.id, process.env.JWT_SECRET!)}`;
    return user.id;
  };

  it('promotes to and demotes from super admin by plain SQL', async () => {
    const admin = await newUser('promoteAdmin', { role: 'CLIENT_ADMIN', tenantId: id.a });
    await db.$executeRaw`UPDATE users SET role = 'SUPER_ADMIN', tenant_id = NULL WHERE id = ${admin}::uuid`;
    expect(await db.userRole.findUnique({ where: { userId: admin } })).toMatchObject({ roleKey: 'SUPER_ADMIN', tenantId: null });
    await db.$executeRaw`UPDATE users SET role = 'CLIENT_ADMIN', tenant_id = ${id.a}::uuid WHERE id = ${admin}::uuid`;
    expect(await db.userRole.findUnique({ where: { userId: admin } })).toMatchObject({ roleKey: 'CLIENT_ADMIN', tenantId: id.a });

    const caller = await newUser('promoteCaller', { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 });
    await db.$executeRaw`UPDATE users SET role = 'SUPER_ADMIN', tenant_id = NULL, branch_id = NULL WHERE id = ${caller}::uuid`;
    expect(await db.userBranch.count({ where: { userId: caller } })).toBe(0);
    // Only these two: an earlier test removes callerB1's role row on purpose.
    const mismatched = await db.$queryRawUnsafe<{ id: string }[]>(MISMATCHED_USERS);
    expect(mismatched.filter((row) => [admin, caller].includes(row.id))).toEqual([]);
  });

  it('treats a manager or telecaller with no branch as signed out', async () => {
    const caller = await newUser('noBranchCaller', { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 });
    await as('noBranchCaller').get('/auth/me').expect(200);
    await db.userBranch.deleteMany({ where: { userId: caller } });
    await as('noBranchCaller').get('/auth/me').expect(401);
  });

  it('takes role and client together from user_roles, and refuses a disagreement', async () => {
    const admin = await newUser('splitAdmin', { role: 'CLIENT_ADMIN', tenantId: id.a });
    await as('splitAdmin').get('/auth/me').expect(200);
    // Only user_roles changes: the context must not become a super admin still holding client A.
    await db.$executeRaw`UPDATE user_roles SET role_key = 'SUPER_ADMIN', tenant_id = NULL WHERE user_id = ${admin}::uuid`;
    await as('splitAdmin').get('/auth/me').expect(401);
  });

  it('backfills user_roles and user_branches from users, using the migration\'s own SQL', async () => {
    const sql = readFileSync(new URL('../prisma/migrations/20261127080959_rbac_tables/migration.sql', import.meta.url), 'utf8');
    const backfill = sql.split('-- Backfill from the existing columns.')[1].split('-- TEMPORARY')[0];
    await newUser('backfillManager', { role: 'MANAGER', tenantId: id.b, branchId: id.b1 });
    await db.$executeRawUnsafe('ALTER TABLE users DISABLE TRIGGER USER');
    try {
      await db.$executeRawUnsafe('TRUNCATE user_roles, user_branches');
      for (const statement of backfill.split(';').map((s) => s.trim()).filter(Boolean)) {
        await db.$executeRawUnsafe(statement);
      }
    } finally {
      await db.$executeRawUnsafe('ALTER TABLE users ENABLE TRIGGER USER');
    }
    expect(await db.userRole.count()).toBe(await db.user.count());
    expect(await db.$queryRawUnsafe(MISMATCHED_USERS)).toEqual([]);
  });
});
