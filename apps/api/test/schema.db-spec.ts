import type { ConfigService } from '@nestjs/config';
import type { Env } from '../src/config/env.js';
import { DatabaseService } from '../src/database/database.service.js';

const config = { get: () => process.env.DATABASE_URL } as unknown as ConfigService<Env, true>;

describe('database rules', () => {
  const db = new DatabaseService(config);
  let a: { tenantId: string; branchId: string; userId: string };
  let b: { tenantId: string; branchId: string; userId: string };

  const user = (data: Record<string, unknown>) =>
    db.user.create({ data: { name: 'U', passwordHash: 'x', role: 'TELECALLER', ...data } as never });

  const lead = (data: Record<string, unknown> = {}) =>
    db.lead.create({
      data: { tenantId: a.tenantId, name: 'L', phone: '+919000000001', source: 'MANUAL', ...data } as never,
    });

  async function client(name: string) {
    const tenant = await db.tenant.create({ data: { name } });
    const branch = await db.branch.create({ data: { tenantId: tenant.id, name: 'Main' } });
    const staff = await user({ tenantId: tenant.id, branchId: branch.id, email: `${name}@example.test` });
    return { tenantId: tenant.id, branchId: branch.id, userId: staff.id };
  }

  beforeAll(async () => {
    await db.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;
    a = await client('a');
    b = await client('b');
  });

  afterAll(() => db.$disconnect());

  it('is reachable', async () => {
    expect(await db.isReachable()).toBe(true);
  });

  it("rejects another client's branch on a lead", async () => {
    await expect(lead({ branchId: b.branchId })).rejects.toMatchObject({ code: 'P2003' });
  });

  it("rejects another client's user as assignee", async () => {
    await expect(lead({ branchId: a.branchId, assigneeId: b.userId })).rejects.toMatchObject({ code: 'P2003' });
  });

  it("rejects another client's branch on a user", async () => {
    await expect(
      user({ tenantId: a.tenantId, branchId: b.branchId, email: 'cross@example.test' }),
    ).rejects.toMatchObject({ code: 'P2003' });
  });

  it("rejects activity and follow-ups filed under the wrong client", async () => {
    const { id } = await lead();
    await expect(
      db.leadActivity.create({ data: { tenantId: b.tenantId, leadId: id, type: 'NOTE' } }),
    ).rejects.toMatchObject({ code: 'P2003' });
    await expect(
      db.followUp.create({ data: { tenantId: b.tenantId, leadId: id, assigneeId: b.userId, dueAt: new Date() } }),
    ).rejects.toMatchObject({ code: 'P2003' });
  });

  it('rejects an assignee on a lead that needs routing', async () => {
    await expect(lead({ assigneeId: a.userId })).rejects.toThrow('leads_assignee_needs_branch');
  });

  it('enforces the user rules', async () => {
    const { tenantId, branchId } = a;
    await expect(user({ tenantId, branchId, email: 'Upper@example.test' })).rejects.toThrow('users_email_lowercase');
    await expect(user({ tenantId, email: 'nobranch@example.test' })).rejects.toThrow('users_branch_required');
    await expect(user({ role: 'CLIENT_ADMIN', email: 'notenant@example.test' })).rejects.toThrow(
      'users_tenant_matches_role',
    );
    await expect(user({ role: 'SUPER_ADMIN', tenantId, email: 'super@example.test' })).rejects.toThrow(
      'users_tenant_matches_role',
    );
    await expect(user({ role: 'SUPER_ADMIN', branchId, email: 'super2@example.test' })).rejects.toThrow(
      'users_branch_needs_tenant',
    );
    await expect(user({ role: 'SUPER_ADMIN', email: 'root@example.test' })).resolves.toBeDefined();
  });

  it('keeps a repeated phone number but not a repeated external ID', async () => {
    await lead({ phone: '+919000000002' });
    await expect(lead({ phone: '+919000000002' })).resolves.toBeDefined();
    await lead({ source: 'META', externalId: 'meta-1' });
    await expect(lead({ source: 'META', externalId: 'meta-1' })).rejects.toMatchObject({ code: 'P2002' });
  });

  it('allows only one open follow-up per lead', async () => {
    const { id } = await lead();
    const data = { tenantId: a.tenantId, leadId: id, assigneeId: a.userId, dueAt: new Date() };
    const first = await db.followUp.create({ data });
    await expect(db.followUp.create({ data })).rejects.toMatchObject({ code: 'P2002' });
    await db.followUp.update({ where: { id: first.id }, data: { completedAt: new Date() } });
    await expect(db.followUp.create({ data })).resolves.toBeDefined();
  });

  it('does not delete a client that still has records', async () => {
    await expect(db.tenant.delete({ where: { id: a.tenantId } })).rejects.toThrow();
    expect(await db.tenant.count()).toBe(2);
  });
});
