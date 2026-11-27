import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';
import { MISMATCHED_USERS } from './helpers.js';

type Row = { id: string; tenantId: string | null; branchId?: string | null; email?: string };

describe('clients, branches and users', () => {
  let app: INestApplication;
  let db: DatabaseService;
  const id: Record<string, string> = {};
  const cookie: Record<string, string> = {};

  const as = (who: string) => {
    const http = request(app.getHttpServer());
    return {
      get: (path: string) => http.get(`/api${path}`).set('cookie', cookie[who]),
      post: (path: string, body: object) => http.post(`/api${path}`).set('cookie', cookie[who]).send(body),
      patch: (path: string, body: object) => http.patch(`/api${path}`).set('cookie', cookie[who]).send(body),
    };
  };
  const newUser = (extra: object) => ({ name: 'New', password: 'long enough password', role: 'TELECALLER', ...extra });

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
    db = app.get(DatabaseService);
    await db.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;

    const tenant = async (name: string) => (await db.tenant.create({ data: { name } })).id;
    const branch = async (tenantId: string, name: string) => (await db.branch.create({ data: { tenantId, name } })).id;
    id.a = await tenant('Client A');
    id.b = await tenant('Client B');
    id.a1 = await branch(id.a, 'A1');
    id.a2 = await branch(id.a, 'A2');
    id.b1 = await branch(id.b, 'B1');

    const people: Record<string, object> = {
      super: { role: 'SUPER_ADMIN' },
      super2: { role: 'SUPER_ADMIN' },
      adminA: { role: 'CLIENT_ADMIN', tenantId: id.a },
      managerA1: { role: 'MANAGER', tenantId: id.a, branchId: id.a1 },
      callerA1: { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 },
      callerA2: { role: 'TELECALLER', tenantId: id.a, branchId: id.a2 },
      callerB1: { role: 'TELECALLER', tenantId: id.b, branchId: id.b1 },
    };
    for (const [key, data] of Object.entries(people)) {
      const user = await db.user.create({
        data: { name: key, email: `${key.toLowerCase()}@org.example.test`, passwordHash: 'x', ...data } as never,
      });
      id[key] = user.id;
      cookie[key] = `access_token=${await signAccessToken(user.id, process.env.JWT_SECRET!)}`;
    }
  });

  afterAll(() => app.close());

  it('refuses telecallers', async () => {
    for (const path of ['/tenants', '/branches', '/users']) await as('callerA1').get(path).expect(403);
  });

  it("shows a client admin only their own client, even when asking for another's", async () => {
    const tenants = (await as('adminA').get('/tenants').expect(200)).body.tenants as Row[];
    expect(tenants.map((t) => t.id)).toEqual([id.a]);
    const branches = (await as('adminA').get(`/branches?tenantId=${id.b}`).expect(200)).body.branches as Row[];
    expect(branches.map((b) => b.id).sort()).toEqual([id.a1, id.a2].sort());
    const users = (await as('adminA').get(`/users?tenantId=${id.b}`).expect(200)).body.users as Row[];
    expect(users.length).toBe(4);
    expect(users.every((u) => u.tenantId === id.a)).toBe(true);
  });

  it('shows a manager only their own branch, and nothing to change', async () => {
    const users = (await as('managerA1').get(`/users?branchId=${id.a2}`).expect(200)).body.users as Row[];
    expect(users.map((u) => u.id).sort()).toEqual([id.managerA1, id.callerA1].sort());
    const branches = (await as('managerA1').get('/branches').expect(200)).body.branches as Row[];
    expect(branches.map((b) => b.id)).toEqual([id.a1]);
    await as('managerA1').post('/branches', { name: 'New' }).expect(403);
    await as('managerA1').get('/tenants').expect(403);
  });

  it("cannot read or change another client's records", async () => {
    await as('adminA').patch(`/branches/${id.b1}`, { name: 'Taken' }).expect(404);
    await as('adminA').patch(`/users/${id.callerB1}`, { name: 'Taken' }).expect(404);
    await as('adminA').post('/branches', { tenantId: id.b, name: 'Sneaky' }).expect(404);
    await as('adminA').post('/users', newUser({ tenantId: id.b, branchId: id.b1, email: 'x@org.example.test' })).expect(404);
    await as('adminA').patch(`/users/${id.super}`, { name: 'Taken' }).expect(404);
    expect(await db.branch.count({ where: { name: { in: ['Taken', 'Sneaky'] } } })).toBe(0);
  });

  it('lets only a super admin create clients, and makes them name the client elsewhere', async () => {
    await as('adminA').post('/tenants', { name: 'Client C' }).expect(403);
    const created = await as('super').post('/tenants', { name: ' Client C ', timeZone: 'Asia/Dubai' }).expect(201);
    expect(created.body.tenant).toMatchObject({ name: 'Client C', timeZone: 'Asia/Dubai' });
    await as('super').post('/tenants', { name: 'Bad', timeZone: 'Mars/Base' }).expect(400);
    // The default, and not in Intl.supportedValuesOf.
    await as('super').post('/tenants', { name: 'Client D', timeZone: 'Asia/Kolkata' }).expect(201);
    await as('super').post('/branches', { name: 'C1' }).expect(400);
    await as('super').post('/branches', { tenantId: created.body.tenant.id, name: 'C1' }).expect(201);
  });

  it('rejects a duplicate branch name within a client', async () => {
    await as('adminA').post('/branches', { name: 'A1' }).expect(409);
    await as('adminA').post('/branches', { name: 'B1' }).expect(201);
  });

  it('creates users safely', async () => {
    const res = await as('adminA')
      .post('/users', newUser({ email: ' New.Person@Org.Example.Test ', branchId: id.a1 }))
      .expect(201);
    expect(res.body.user).toMatchObject({ email: 'new.person@org.example.test', tenantId: id.a, branchId: id.a1 });
    expect(res.text).not.toMatch(/password|argon/i);
    const stored = await db.user.findUniqueOrThrow({ where: { email: 'new.person@org.example.test' } });
    expect(stored.passwordHash.startsWith('$argon2id$')).toBe(true);

    await as('adminA').post('/users', newUser({ email: 'new.person@org.example.test', branchId: id.a1 })).expect(409);
    await as('adminA').post('/users', newUser({ email: 'boss@org.example.test', role: 'SUPER_ADMIN' })).expect(400);
    await as('adminA').post('/users', newUser({ email: 'nobranch@org.example.test' })).expect(400);
    await as('adminA').post('/users', newUser({ email: 'wrong@org.example.test', branchId: id.b1 })).expect(400);
    await as('adminA').post('/users', newUser({ email: 'short@org.example.test', branchId: id.a1, password: 'short' })).expect(400);
    await as('adminA').post('/users', newUser({ email: 'admin2@org.example.test', role: 'CLIENT_ADMIN' })).expect(201);
  });

  it('stops people locking themselves out or changing super admins', async () => {
    await as('adminA').patch(`/users/${id.adminA}`, { isActive: false }).expect(400);
    await as('adminA').patch(`/users/${id.adminA}`, { role: 'MANAGER' }).expect(400);
    await as('adminA').patch(`/users/${id.adminA}`, { name: 'Renamed' }).expect(200);
    await as('super').patch(`/users/${id.super2}`, { name: 'Renamed' }).expect(403);
  });

  it('applies a role change at once', async () => {
    await as('callerA1').get('/users').expect(403);
    await as('adminA').patch(`/users/${id.callerA1}`, { role: 'MANAGER' }).expect(200);
    await as('callerA1').get('/users').expect(200);
    await as('adminA').patch(`/users/${id.callerA1}`, { branchId: null }).expect(400);
  });

  it('ends every session of a deactivated user', async () => {
    await db.refreshToken.create({
      data: { userId: id.callerA2, tokenHash: 'h1', familyId: crypto.randomUUID(), expiresAt: new Date(Date.now() + 60_000) },
    });
    await as('callerA2').get('/auth/me').expect(200);
    await as('adminA').patch(`/users/${id.callerA2}`, { isActive: false }).expect(200);
    expect(await db.refreshToken.count({ where: { userId: id.callerA2, revokedAt: null } })).toBe(0);
    await as('callerA2').get('/auth/me').expect(401);
  });

  it('keeps a branch with active users from being deactivated', async () => {
    await as('adminA').patch(`/branches/${id.a1}`, { isActive: false }).expect(409);
    await as('adminA').patch(`/branches/${id.a2}`, { isActive: false }).expect(200);
    await as('adminA').post('/users', newUser({ email: 'closed@org.example.test', branchId: id.a2 })).expect(400);
  });

  it('records every change without passwords', async () => {
    const logs = await db.auditLog.findMany();
    const actions = new Set(logs.map((l) => l.action));
    for (const action of ['tenant.create', 'branch.create', 'user.create', 'user.update', 'branch.update']) {
      expect(actions).toContain(action);
    }
    expect(JSON.stringify(logs)).not.toMatch(/password/i);
    expect(logs.find((l) => l.action === 'user.create')).toMatchObject({ actorId: id.adminA, tenantId: id.a });
  });

  it('keeps user_roles and user_branches in step with users after API changes', async () => {
    expect(await db.$queryRawUnsafe(MISMATCHED_USERS)).toEqual([]);
  });
});
