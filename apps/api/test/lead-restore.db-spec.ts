import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { listDeletedLeads, restoreLead } from '../src/leads/deleted-leads.js';
import { configureApp } from '../src/setup.js';

describe('restoring deleted leads on request', () => {
  let app: INestApplication;
  let db: DatabaseService;
  const id: Record<string, string> = {};
  const cookie: Record<string, string> = {};
  const as = (who: string) => {
    const http = request(app.getHttpServer());
    return {
      get: (path: string) => http.get(`/api${path}`).set('cookie', cookie[who]),
      post: (path: string, body: object = {}) => http.post(`/api${path}`).set('cookie', cookie[who]).send(body),
      delete: (path: string) => http.delete(`/api${path}`).set('cookie', cookie[who]),
    };
  };
  const addAndDelete = async (who: string, body: object) => {
    const lead = (await as(who).post('/leads', body).expect(201)).body.lead as { id: string };
    return lead.id;
  };

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
    db = app.get(DatabaseService);
    await db.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;
    id.a = (await db.tenant.create({ data: { name: 'Alpha Motors', timeZone: 'Asia/Kolkata' } })).id;
    id.b = (await db.tenant.create({ data: { name: 'Beta Realty' } })).id;
    id.a1 = (await db.branch.create({ data: { tenantId: id.a, name: 'A1' } })).id;
    const people: Record<string, object> = {
      adminA: { role: 'CLIENT_ADMIN', tenantId: id.a },
      callerA1: { role: 'TELECALLER', tenantId: id.a, branchId: id.a1 },
      adminB: { role: 'CLIENT_ADMIN', tenantId: id.b },
    };
    for (const [key, data] of Object.entries(people)) {
      const user = await db.user.create({
        data: { name: key, email: `${key.toLowerCase()}@restore.example.test`, passwordHash: 'x', ...data } as never,
      });
      id[key] = user.id;
      cookie[key] = `access_token=${await signAccessToken(user.id, process.env.JWT_SECRET!)}`;
    }
    id.withFollowUp = await addAndDelete('adminA', { name: 'Follow Me', phone: '9000000901', branchId: id.a1, assigneeId: id.callerA1 });
    await as('callerA1')
      .post(`/leads/${id.withFollowUp}/outcome`, { type: 'FOLLOW_UP', dueAt: new Date(Date.now() + 3 * 60_000).toISOString() })
      .expect(200);
    await as('adminA').delete(`/leads/${id.withFollowUp}`).expect(204);
    id.plainA = await addAndDelete('adminA', { name: 'Plain A', phone: '9000000902' });
    await as('adminA').delete(`/leads/${id.plainA}`).expect(204);
    id.plainB = await addAndDelete('adminB', { name: 'Plain B', phone: '9000000903' });
    await as('adminB').delete(`/leads/${id.plainB}`).expect(204);
    id.live = await addAndDelete('adminA', { name: 'Still here', phone: '9000000904' });
  });

  afterAll(() => app.close());

  it('lists deleted leads with client, who and when, newest first', async () => {
    const all = await listDeletedLeads(db);
    expect(all.map((l) => l.id)).toEqual([id.plainB, id.plainA, id.withFollowUp]);
    expect(all[0]).toMatchObject({ name: 'Plain B', phone: '+919000000903', client: 'Beta Realty', deletedBy: 'adminb@restore.example.test' });
    expect(all[0].deletedAt).toBeInstanceOf(Date);
    expect((await listDeletedLeads(db, { client: 'alpha' })).map((l) => l.id)).toEqual([id.plainA, id.withFollowUp]);
    expect(await listDeletedLeads(db, { limit: 1 })).toHaveLength(1);
  });

  it('restores a lead with its open follow-up', async () => {
    expect(await restoreLead(db, id.withFollowUp)).toEqual({ id: id.withFollowUp, name: 'Follow Me' });
    const lead = (await as('adminA').get(`/leads/${id.withFollowUp}`).expect(200)).body.lead;
    expect(lead.followUps).toHaveLength(1);
    const due = (await as('callerA1').get('/leads?view=due-today').expect(200)).body.leads as { id: string }[];
    expect(due.map((l) => l.id)).toContain(id.withFollowUp);
    expect(
      await db.leadActivity.count({ where: { leadId: id.withFollowUp, type: 'RESTORED', actorId: null, note: 'Restored on request' } }),
    ).toBe(1);
    expect(await db.auditLog.count({ where: { action: 'lead.restore', entityId: id.withFollowUp, actorId: null, tenantId: id.a } })).toBe(1);
    expect((await listDeletedLeads(db)).map((l) => l.id)).not.toContain(id.withFollowUp);
  });

  it('refuses to restore a lead that is not deleted', async () => {
    await expect(restoreLead(db, id.live)).rejects.toThrow('Lead not found or not deleted');
    await expect(restoreLead(db, '00000000-0000-0000-0000-000000000000')).rejects.toThrow('Lead not found or not deleted');
  });
});
