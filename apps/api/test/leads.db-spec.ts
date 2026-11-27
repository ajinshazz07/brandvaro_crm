import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

describe('leads', () => {
  let app: INestApplication;
  let db: DatabaseService;
  const id: Record<string, string> = {};
  const cookie: Record<string, string> = {};

  const as = (who: string) => {
    const http = request(app.getHttpServer());
    return {
      get: (path: string) => http.get(`/api${path}`).set('cookie', cookie[who]),
      post: (path: string, body: object = {}) => http.post(`/api${path}`).set('cookie', cookie[who]).send(body),
      patch: (path: string, body: object) => http.patch(`/api${path}`).set('cookie', cookie[who]).send(body),
    };
  };
  const inHours = (h: number) => new Date(Date.now() + h * 3_600_000).toISOString();
  const openFollowUps = (leadId: string) => db.followUp.count({ where: { leadId, completedAt: null } });
  const ids = (res: request.Response) => (res.body.leads as { id: string }[]).map((l) => l.id);
  let phoneCounter = 100;
  const lead = async (who: string, body: object = {}) => {
    const res = await as(who).post('/leads', { name: 'Lead', phone: `90000${String(phoneCounter++).padStart(5, '0')}`, ...body }).expect(201);
    return res.body.lead.id as string;
  };

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
    db = app.get(DatabaseService);
    await db.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;

    id.a = (await db.tenant.create({ data: { name: 'A', timeZone: 'Asia/Kolkata' } })).id;
    id.b = (await db.tenant.create({ data: { name: 'B' } })).id;
    id.a1 = (await db.branch.create({ data: { tenantId: id.a, name: 'A1' } })).id;
    id.a2 = (await db.branch.create({ data: { tenantId: id.a, name: 'A2' } })).id;
    id.b1 = (await db.branch.create({ data: { tenantId: id.b, name: 'B1' } })).id;
    const people: Record<string, object> = {
      adminA: { role: 'CLIENT_ADMIN', tenantId: id.a },
      managerA1: { role: 'MANAGER', tenantId: id.a, branchId: id.a1 },
      callerA1: { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 },
      callerA1b: { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 },
      callerA2: { role: 'TELECALLER', tenantId: id.a, branchId: id.a2 },
      adminB: { role: 'CLIENT_ADMIN', tenantId: id.b },
    };
    for (const [key, data] of Object.entries(people)) {
      const user = await db.user.create({
        data: { name: key, email: `${key.toLowerCase()}@leads.example.test`, passwordHash: 'x', ...data } as never,
      });
      id[key] = user.id;
      cookie[key] = `access_token=${await signAccessToken(user.id, process.env.JWT_SECRET!)}`;
    }
  });

  afterAll(() => app.close());

  it('lets a telecaller add a lead for themselves, and flags a repeated phone number', async () => {
    const first = await as('callerA1').post('/leads', { name: 'Arun', phone: '90000 00001', note: 'Walk-in' }).expect(201);
    expect(first.body.lead).toMatchObject({ phone: '+919000000001', status: 'ASSIGNED', assigneeId: id.callerA1, branchId: id.a1, source: 'MANUAL' });
    expect(first.body.duplicates).toEqual([]);

    const second = await as('callerA1').post('/leads', { name: 'Arun K', phone: '+91 90000-00001' }).expect(201);
    expect(second.body.duplicates).toEqual([expect.objectContaining({ id: first.body.lead.id })]);
    expect((second.body.lead.activities as { type: string }[]).map((a) => a.type)).toContain('DUPLICATE');

    await as('callerA1').post('/leads', { name: 'X', phone: '12' }).expect(400);
    await as('callerA1').post('/leads', { name: 'X', phone: '9000000002', branchId: id.a2 }).expect(400);
    await as('callerA1').post('/leads', { name: 'X', phone: '9000000002', assigneeId: id.callerA1b }).expect(400);
  });

  it('keeps each person to the leads they are allowed to see', async () => {
    const mine = await lead('callerA1');
    const open = await lead('managerA1');
    const routing = await lead('adminA');
    const other = await lead('callerA2');

    const visible = async (who: string) => ids(await as(who).get('/leads').expect(200));
    expect(await visible('callerA1b')).toContain(open);
    expect(await visible('callerA1b')).not.toContain(mine);
    expect(await visible('managerA1')).toEqual(expect.arrayContaining([mine, open]));
    expect(await visible('managerA1')).not.toContain(routing);
    expect(await visible('managerA1')).not.toContain(other);
    expect(await visible('adminA')).toEqual(expect.arrayContaining([mine, open, routing, other]));
    expect(await visible('adminB')).toEqual([]);

    await as('callerA1b').get(`/leads/${mine}`).expect(404);
    await as('callerA2').get(`/leads/${open}`).expect(404);
    await as('adminB').get(`/leads/${mine}`).expect(404);
    await as('adminB').post(`/leads/${mine}/outcome`, { type: 'NOTE', note: 'x' }).expect(404);
    await as('managerA1').get(`/leads/${routing}`).expect(404);
    expect(ids(await as('adminA').get('/leads?view=needs-routing').expect(200))).toEqual([routing]);
  });

  it('gives an unassigned lead to whoever claims it first', async () => {
    const open = await lead('managerA1');
    const results = await Promise.all([as('callerA1').post(`/leads/${open}/claim`), as('callerA1b').post(`/leads/${open}/claim`)]);
    expect(results.map((r) => r.status).sort((x, y) => x - y)).toEqual([200, 409]);
    await as('callerA2').post(`/leads/${open}/claim`).expect(404);
    await as('managerA1').post(`/leads/${open}/claim`).expect(403);
    expect(await db.leadActivity.count({ where: { leadId: open, type: 'CLAIMED' } })).toBe(1);
  });

  it('routes and assigns within the rules', async () => {
    const routing = await lead('adminA');
    await as('callerA1').post(`/leads/${routing}/assign`, { branchId: id.a1 }).expect(403);
    await as('adminA').post(`/leads/${routing}/assign`, { assigneeId: id.callerA1 }).expect(400);
    await as('adminA').post(`/leads/${routing}/assign`, { branchId: id.a1, assigneeId: id.callerA2 }).expect(400);
    await as('adminA').post(`/leads/${routing}/assign`, { branchId: id.b1 }).expect(400);
    const res = await as('adminA').post(`/leads/${routing}/assign`, { branchId: id.a1, assigneeId: id.callerA1 }).expect(200);
    expect(res.body.lead).toMatchObject({ status: 'ASSIGNED', branch: { name: 'A1' }, assignee: { name: 'callerA1' } });

    await as('managerA1').post(`/leads/${routing}/assign`, { branchId: id.a2 }).expect(400);
    await as('managerA1').post(`/leads/${routing}/assign`, { assigneeId: id.callerA1b }).expect(200);
  });

  it('follows a lead through follow-ups to a sale, and only a manager reopens it', async () => {
    const id1 = await lead('callerA1');
    const outcome = (who: string, body: object) => as(who).post(`/leads/${id1}/outcome`, body);

    await outcome('callerA1b', { type: 'NOTE', note: 'x' }).expect(404);
    await outcome('callerA1', { type: 'FOLLOW_UP' }).expect(400);
    await outcome('callerA1', { type: 'FOLLOW_UP', dueAt: inHours(-2) }).expect(400);
    await outcome('callerA1', { type: 'FOLLOW_UP', dueAt: inHours(3), note: 'Call back' }).expect(200);
    await outcome('callerA1', { type: 'FOLLOW_UP', dueAt: inHours(24) }).expect(200);
    expect(await openFollowUps(id1)).toBe(1);
    expect((await db.lead.findUniqueOrThrow({ where: { id: id1 } })).status).toBe('FOLLOW_UP');

    await outcome('callerA1', { type: 'SOLD' }).expect(200);
    expect(await openFollowUps(id1)).toBe(0);
    await outcome('callerA1', { type: 'FOLLOW_UP', dueAt: inHours(3) }).expect(409);
    await outcome('callerA1', { type: 'NOTE', note: 'Delivered' }).expect(200);

    await as('callerA1').post(`/leads/${id1}/reopen`).expect(403);
    const reopened = await as('managerA1').post(`/leads/${id1}/reopen`, { note: 'Finance fell through' }).expect(200);
    expect(reopened.body.lead.status).toBe('ASSIGNED');
    await outcome('callerA1', { type: 'LOST' }).expect(400);
    await outcome('callerA1', { type: 'LOST', note: 'Bought elsewhere' }).expect(200);

    const types = (reopened.body.lead.activities as { type: string; actor: { name: string } | null }[]).map((a) => a.type);
    expect(types.slice(0, 4)).toEqual(['REOPENED', 'NOTE', 'SOLD', 'FOLLOW_UP']);
  });

  it("refuses work on an unclaimed lead, and closes the follow-up when a lead is unassigned", async () => {
    const open = await lead('managerA1');
    await as('callerA1').post(`/leads/${open}/outcome`, { type: 'NOTE', note: 'x' }).expect(403);
    await as('callerA1').post(`/leads/${open}/claim`).expect(200);
    await as('callerA1').post(`/leads/${open}/outcome`, { type: 'FOLLOW_UP', dueAt: inHours(2) }).expect(200);
    const res = await as('managerA1').post(`/leads/${open}/assign`, {}).expect(200);
    expect(res.body.lead).toMatchObject({ status: 'NEW', assigneeId: null });
    expect(await openFollowUps(open)).toBe(0);
  });

  it("counts due and missed follow-ups by the client's own day", async () => {
    const due = await lead('callerA2');
    const missed = await lead('callerA2');
    await as('callerA2').post(`/leads/${due}/outcome`, { type: 'FOLLOW_UP', dueAt: inHours(0.05) }).expect(200);
    // The API refuses a past date, so the missed one is written directly.
    await db.lead.update({ where: { id: missed }, data: { status: 'FOLLOW_UP' } });
    await db.followUp.create({ data: { tenantId: id.a, leadId: missed, assigneeId: id.callerA2, dueAt: new Date(Date.now() - 3 * 86_400_000) } });

    const { counts } = (await as('callerA2').get('/leads/summary').expect(200)).body;
    expect(counts['missed']).toBe(1);
    expect(ids(await as('callerA2').get('/leads?view=missed').expect(200))).toEqual([missed]);
    // Due within minutes is today unless the test runs in the last minutes of the day in India.
    expect(ids(await as('callerA2').get('/leads?view=due-today').expect(200))).toEqual([due]);
    const all = (await as('callerA2').get('/leads').expect(200)).body;
    expect(counts['all']).toBe(all.total);
  });

  it('searches, pages and checks its inputs', async () => {
    await lead('adminA', { name: 'Zainab Searchable' });
    expect((await as('adminA').get('/leads?q=searchable').expect(200)).body.total).toBe(1);
    const page = (await as('adminA').get('/leads?page=1').expect(200)).body;
    expect(page).toMatchObject({ page: 1, pageSize: 50 });
    await as('adminA').get('/leads?view=everything').expect(400);
    await as('adminA').get('/leads?page=0').expect(400);
    await as('adminA').get('/leads/not-a-uuid').expect(400);
  });
});
