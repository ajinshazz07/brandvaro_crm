import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

describe('deleting and editing leads', () => {
  let app: INestApplication;
  let db: DatabaseService;
  const id: Record<string, string> = {};
  const cookie: Record<string, string> = {};
  let phoneCounter = 500;

  const as = (who: string) => {
    const http = request(app.getHttpServer());
    return {
      get: (path: string) => http.get(`/api${path}`).set('cookie', cookie[who]),
      post: (path: string, body: object = {}) => http.post(`/api${path}`).set('cookie', cookie[who]).send(body),
      patch: (path: string, body: object) => http.patch(`/api${path}`).set('cookie', cookie[who]).send(body),
      delete: (path: string) => http.delete(`/api${path}`).set('cookie', cookie[who]),
    };
  };
  const newLead = async (who: string, body: object = {}) => {
    const res = await as(who)
      .post('/leads', { name: 'Lead', phone: `90000${String(phoneCounter++).padStart(5, '0')}`, ...body })
      .expect(201);
    return res.body.lead as { id: string; phone: string };
  };
  const ids = (res: request.Response) => (res.body.leads as { id: string }[]).map((l) => l.id);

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
    const people: Record<string, object> = {
      adminA: { role: 'CLIENT_ADMIN', tenantId: id.a },
      managerA1: { role: 'MANAGER', tenantId: id.a, branchId: id.a1 },
      callerA1: { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 },
      callerA1b: { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 },
      adminB: { role: 'CLIENT_ADMIN', tenantId: id.b },
    };
    for (const [key, data] of Object.entries(people)) {
      const user = await db.user.create({
        data: { name: key, email: `${key.toLowerCase()}@delete.example.test`, passwordHash: 'x', ...data } as never,
      });
      id[key] = user.id;
      cookie[key] = `access_token=${await signAccessToken(user.id, process.env.JWT_SECRET!)}`;
    }
  });

  afterAll(() => app.close());

  it('hides a deleted lead from every view, count and link', async () => {
    const lead = await newLead('adminA', { name: 'Hidden Person', branchId: id.a1, assigneeId: id.callerA1 });
    await as('callerA1').post(`/leads/${lead.id}/outcome`, { type: 'FOLLOW_UP', dueAt: new Date(Date.now() + 3 * 60_000).toISOString() }).expect(200);
    const before = (await as('adminA').get('/leads/summary').expect(200)).body.counts.all as number;
    expect(ids(await as('adminA').get('/leads?view=due-today').expect(200))).toContain(lead.id);

    await as('adminA').delete(`/leads/${lead.id}`).expect(204);

    await as('adminA').get(`/leads/${lead.id}`).expect(404);
    await as('callerA1').get(`/leads/${lead.id}`).expect(404);
    expect(ids(await as('adminA').get('/leads').expect(200))).not.toContain(lead.id);
    expect(ids(await as('adminA').get('/leads?view=due-today').expect(200))).not.toContain(lead.id);
    expect(ids(await as('adminA').get('/leads?q=hidden').expect(200))).toEqual([]);
    expect((await as('adminA').get('/leads/summary').expect(200)).body.counts.all).toBe(before - 1);
    const again = await as('adminA').post('/leads', { name: 'Same phone', phone: lead.phone }).expect(201);
    expect(again.body.duplicates).toEqual([]);
  });

  it('records who deleted it', async () => {
    const lead = await newLead('adminA');
    await as('adminA').delete(`/leads/${lead.id}`).expect(204);
    expect(await db.lead.findUniqueOrThrow({ where: { id: lead.id } })).toMatchObject({ deletedById: id.adminA });
    expect(await db.leadActivity.count({ where: { leadId: lead.id, type: 'DELETED', actorId: id.adminA } })).toBe(1);
    expect(await db.auditLog.count({ where: { action: 'lead.delete', entityId: lead.id, actorId: id.adminA, tenantId: id.a } })).toBe(1);
  });

  it('refuses managers, telecallers and other clients', async () => {
    const lead = await newLead('adminA', { branchId: id.a1, assigneeId: id.callerA1 });
    await as('managerA1').delete(`/leads/${lead.id}`).expect(403);
    await as('callerA1').delete(`/leads/${lead.id}`).expect(403);
    await as('adminB').delete(`/leads/${lead.id}`).expect(404);
    await as('adminA').get(`/leads/${lead.id}`).expect(200);
  });

  it('deletes once when two admins race', async () => {
    const lead = await newLead('adminA');
    const results = await Promise.all([as('adminA').delete(`/leads/${lead.id}`), as('adminA').delete(`/leads/${lead.id}`)]);
    expect(results.map((r) => r.status).sort((x, y) => x - y)).toEqual([204, 404]);
    expect(await db.leadActivity.count({ where: { leadId: lead.id, type: 'DELETED' } })).toBe(1);
  });

  it('refuses work on a deleted lead', async () => {
    const lead = await newLead('managerA1');
    await as('adminA').delete(`/leads/${lead.id}`).expect(204);
    await as('callerA1b').post(`/leads/${lead.id}/claim`).expect(404);
    await as('adminA').post(`/leads/${lead.id}/assign`, { branchId: id.a1 }).expect(404);
    await as('adminA').patch(`/leads/${lead.id}`, { name: 'Back?' }).expect(404);
  });

  it('edits a lead: phone normalised, timeline entry, others refused', async () => {
    const lead = await newLead('callerA1');
    const res = await as('callerA1').patch(`/leads/${lead.id}`, { phone: '90000 11111' }).expect(200);
    expect(res.body.lead.phone).toBe('+919000011111');
    expect(await db.leadActivity.count({ where: { leadId: lead.id, type: 'EDITED' } })).toBe(1);
    await as('callerA1b').patch(`/leads/${lead.id}`, { name: 'Not mine' }).expect(404);
  });

  it('refuses a deleted mark without who deleted it', async () => {
    const lead = await newLead('adminA');
    await expect(db.$executeRaw`UPDATE leads SET deleted_at = now() WHERE id = ${lead.id}::uuid`).rejects.toThrow(
      'leads_deleted_together',
    );
  });
});
