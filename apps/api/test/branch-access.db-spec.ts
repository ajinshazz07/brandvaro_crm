import { randomUUID } from 'node:crypto';
import type { HttpException, INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { AuthService } from '../src/auth/auth.service.js';
import { assertBranchAccess, BRANCH_REFUSED } from '../src/auth/branch-access.js';
import type { AuthContext } from '../src/auth/decorators.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

describe('branch access', () => {
  let app: INestApplication;
  let db: DatabaseService;
  const id: Record<string, string> = {};
  const ctx: Record<string, AuthContext> = {};
  const cookie: Record<string, string> = {};

  const refusal = async (user: string, tenantId: string, branchId: string) => {
    const error = (await assertBranchAccess(db, ctx[user], tenantId, branchId).then(
      () => null,
      (e: unknown) => e,
    )) as HttpException | null;
    return error && [error.getStatus(), error.message];
  };

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
    db = app.get(DatabaseService);
    await db.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;

    id.a = (await db.tenant.create({ data: { name: 'A' } })).id;
    id.b = (await db.tenant.create({ data: { name: 'B' } })).id;
    for (const [key, tenant] of [['a1', 'a'], ['a2', 'a'], ['a3', 'a'], ['a4', 'a'], ['b1', 'b']]) {
      id[key] = (await db.branch.create({ data: { tenantId: id[tenant], name: key.toUpperCase() } })).id;
    }
    const people: Record<string, object> = {
      super: { role: 'SUPER_ADMIN' },
      adminA: { role: 'CLIENT_ADMIN', tenantId: id.a },
      managerA: { role: 'MANAGER', tenantId: id.a, branchId: id.a1 },
      callerA1: { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 },
    };
    for (const [key, data] of Object.entries(people)) {
      const user = await db.user.create({
        data: { name: key, email: `${key.toLowerCase()}@branch.example.test`, passwordHash: 'x', ...data } as never,
      });
      id[key] = user.id;
      cookie[key] = `access_token=${await signAccessToken(user.id, process.env.JWT_SECRET!)}`;
    }
    // The manager also covers A2 and A3. Written directly: the API still sets one branch.
    await db.userBranch.createMany({
      data: [
        { userId: id.managerA, branchId: id.a2, tenantId: id.a },
        { userId: id.managerA, branchId: id.a3, tenantId: id.a },
      ],
    });
    await db.branch.update({ where: { id: id.a3 }, data: { isActive: false } });
    const auth = app.get(AuthService);
    for (const key of Object.keys(people)) ctx[key] = (await auth.findActiveUser(id[key]))!;
  });

  afterAll(() => app.close());

  it('lets a super admin and a client admin use any active branch of the client', async () => {
    expect(await assertBranchAccess(db, ctx.super, id.b, id.b1)).toEqual({ id: id.b1, name: 'B1' });
    expect(await assertBranchAccess(db, ctx.adminA, id.a, id.a4)).toEqual({ id: id.a4, name: 'A4' });
  });

  it('lets a manager use each of their branches and no other', async () => {
    expect(ctx.managerA.branchIds.sort()).toEqual([id.a1, id.a2, id.a3].sort());
    expect(await refusal('managerA', id.a, id.a1)).toBeNull();
    expect(await refusal('managerA', id.a, id.a2)).toBeNull();
    expect(await refusal('managerA', id.a, id.a4)).toEqual([400, BRANCH_REFUSED]);
    expect(await refusal('callerA1', id.a, id.a2)).toEqual([400, BRANCH_REFUSED]);
  });

  it("refuses an inactive branch even when it is the user's own", async () => {
    expect(await refusal('managerA', id.a, id.a3)).toEqual([400, BRANCH_REFUSED]);
    expect(await refusal('adminA', id.a, id.a3)).toEqual([400, BRANCH_REFUSED]);
  });

  it("gives the same answer for another client's branch and an unknown one", async () => {
    expect(await refusal('adminA', id.a, id.b1)).toEqual([400, BRANCH_REFUSED]);
    expect(await refusal('adminA', id.a, randomUUID())).toEqual([400, BRANCH_REFUSED]);
  });

  it('refuses a client admin naming another client', async () => {
    expect(await refusal('adminA', id.b, id.b1)).toEqual([400, BRANCH_REFUSED]);
  });

  it('through the API: a manager with two branches can add a lead to the second', async () => {
    const res = await request(app.getHttpServer())
      .post('/api/leads')
      .set('cookie', cookie.managerA)
      .send({ name: 'Second branch', phone: '9000000777', branchId: id.a2 })
      .expect(201);
    expect(res.body.lead.branchId).toBe(id.a2);
    await request(app.getHttpServer())
      .post('/api/leads')
      .set('cookie', cookie.managerA)
      .send({ name: 'Not mine', phone: '9000000778', branchId: id.a4 })
      .expect(400)
      .expect(({ body }) => expect(body.message).toBe(BRANCH_REFUSED));
  });
});
