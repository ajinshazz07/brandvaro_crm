import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { hashPassword } from '../src/auth/password.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

const PASSWORD = 'original password 1';
const NEW = 'brand new password 2';
const TEMP = 'temporary password 3';

describe('changing usernames and passwords', () => {
  let app: INestApplication;
  let db: DatabaseService;
  const id: Record<string, string> = {};
  const email = (who: string) => `${who.toLowerCase()}@creds.example.test`;
  const http = () => request(app.getHttpServer());

  const signIn = async (address: string, password: string) => {
    const res = await http().post('/api/auth/login').send({ email: address, password }).expect(200);
    const cookies = res.get('Set-Cookie') ?? [];
    const pick = (name: string) => cookies.find((c) => c.startsWith(`${name}=`))!.split(';')[0];
    return { access: pick('access_token'), refresh: pick('refresh_token') };
  };
  const me = (cookie: string) => http().get('/api/auth/me').set('cookie', cookie);
  const change = (cookie: string, body: object) => http().post('/api/auth/change-password').set('cookie', cookie).send(body);
  const setCredentials = (cookie: string, userId: string, body: object) =>
    http().patch(`/api/users/${userId}/credentials`).set('cookie', cookie).send(body);

  // A fresh app and data per test: sign-in limits and passwords must not carry over.
  beforeEach(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
    db = app.get(DatabaseService);
    await db.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;
    const tenantId = (await db.tenant.create({ data: { name: 'A' } })).id;
    const branchId = (await db.branch.create({ data: { tenantId, name: 'A1' } })).id;
    const passwordHash = await hashPassword(PASSWORD);
    const people = {
      super: { role: 'SUPER_ADMIN' },
      super2: { role: 'SUPER_ADMIN' },
      admin: { role: 'CLIENT_ADMIN', tenantId },
      manager: { role: 'MANAGER', tenantId, branchId },
      caller: { role: 'TELECALLER', tenantId, branchId },
    } as const;
    for (const [who, data] of Object.entries(people)) {
      id[who] = (await db.user.create({ data: { name: who, email: email(who), passwordHash, ...data } })).id;
    }
  });

  afterEach(() => app.close());

  it('lets a user change their own password and ends every other session', async () => {
    const here = await signIn(email('caller'), PASSWORD);
    const other = await signIn(email('caller'), PASSWORD);

    const res = await change(here.access, { currentPassword: PASSWORD, newPassword: NEW }).expect(204);
    const fresh = (res.get('Set-Cookie') ?? []).find((c) => c.startsWith('access_token='))!.split(';')[0];

    await me(fresh).expect(200);
    await me(other.access).expect(401);
    await me(here.access).expect(401);
    await http().post('/api/auth/refresh').set('cookie', other.refresh).expect(401);
    await http().post('/api/auth/login').send({ email: email('caller'), password: PASSWORD }).expect(401);
    await signIn(email('caller'), NEW);
    expect(await db.auditLog.count({ where: { action: 'auth.password_changed', actorId: id.caller } })).toBe(1);
  });

  it('refuses a wrong current password, a short one and the same one', async () => {
    const { access } = await signIn(email('caller'), PASSWORD);
    const wrong = await change(access, { currentPassword: 'not it at all', newPassword: NEW }).expect(400);
    expect(wrong.body.message).toBe('Your current password is wrong');
    await change(access, { currentPassword: PASSWORD, newPassword: 'short' }).expect(400);
    await change(access, { currentPassword: PASSWORD, newPassword: PASSWORD }).expect(400);
    await me(access).expect(200);
  });

  it('lets a super admin set a temporary password that must be changed before anything else', async () => {
    const boss = await signIn(email('super'), PASSWORD);
    const victim = await signIn(email('manager'), PASSWORD);

    await setCredentials(boss.access, id.manager, { yourPassword: PASSWORD, temporaryPassword: TEMP }).expect(200);

    await me(victim.access).expect(401);
    await http().post('/api/auth/refresh').set('cookie', victim.refresh).expect(401);
    const temp = await signIn(email('manager'), TEMP);
    expect((await me(temp.access).expect(200)).body.user.mustChangePassword).toBe(true);
    const blocked = await http().get('/api/leads').set('cookie', temp.access).expect(403);
    expect(blocked.body.message).toBe('Choose a new password first');

    const res = await change(temp.access, { currentPassword: TEMP, newPassword: NEW }).expect(204);
    const after = (res.get('Set-Cookie') ?? []).find((c) => c.startsWith('access_token='))!.split(';')[0];
    expect((await me(after).expect(200)).body.user.mustChangePassword).toBe(false);
    await http().get('/api/leads').set('cookie', after).expect(200);
  });

  it('lets a super admin change a username (email)', async () => {
    const boss = await signIn(email('super'), PASSWORD);
    const old = await signIn(email('admin'), PASSWORD);
    const res = await setCredentials(boss.access, id.admin, { yourPassword: PASSWORD, email: ' New.Admin@Creds.Example.Test ' }).expect(200);
    expect(res.body.user).toMatchObject({ email: 'new.admin@creds.example.test' });
    expect(res.text).not.toMatch(/argon|passwordHash/i);
    await me(old.access).expect(401);
    const renamed = await signIn('new.admin@creds.example.test', PASSWORD);
    expect((await me(renamed.access).expect(200)).body.user.mustChangePassword).toBe(false);
  });

  it('records who changed whose sign-in details, never a password', async () => {
    const boss = await signIn(email('super'), PASSWORD);
    await setCredentials(boss.access, id.caller, { yourPassword: PASSWORD, email: 'moved@creds.example.test', temporaryPassword: TEMP }).expect(200);
    const log = await db.auditLog.findFirstOrThrow({ where: { action: 'user.credentials' } });
    expect(log).toMatchObject({ actorId: id.super, entityId: id.caller });
    expect(log.data).toEqual({ previousEmail: email('caller'), email: 'moved@creds.example.test', passwordReset: true });
    expect(JSON.stringify(await db.auditLog.findMany())).not.toContain(TEMP);
  });

  it('refuses every role but super admin', async () => {
    for (const who of ['admin', 'manager', 'caller']) {
      const session = await signIn(email(who), PASSWORD);
      await setCredentials(session.access, id.caller, { yourPassword: PASSWORD, temporaryPassword: TEMP }).expect(403);
    }
    await signIn(email('caller'), PASSWORD);
  });

  it('refuses a wrong own password, another super admin, a taken email and an empty change', async () => {
    const boss = await signIn(email('super'), PASSWORD);
    const wrong = await setCredentials(boss.access, id.caller, { yourPassword: 'nope nope nope', temporaryPassword: TEMP }).expect(400);
    expect(wrong.body.message).toBe('Your password is wrong');
    await setCredentials(boss.access, id.super2, { yourPassword: PASSWORD, temporaryPassword: TEMP }).expect(403);
    await setCredentials(boss.access, id.super, { yourPassword: PASSWORD, temporaryPassword: TEMP }).expect(403);
    await setCredentials(boss.access, id.caller, { yourPassword: PASSWORD, email: email('manager') }).expect(409);
    await setCredentials(boss.access, id.caller, { yourPassword: PASSWORD }).expect(400);
    await setCredentials(boss.access, id.caller, { yourPassword: PASSWORD, email: email('caller') }).expect(400);
    await setCredentials(boss.access, id.caller, { yourPassword: PASSWORD, temporaryPassword: 'short' }).expect(400);
    await signIn(email('caller'), PASSWORD);
  });

  it('limits attempts to guess the current password', async () => {
    const { access } = await signIn(email('caller'), PASSWORD);
    for (let i = 0; i < 10; i++) await change(access, { currentPassword: 'wrong wrong wrong', newPassword: NEW }).expect(400);
    await change(access, { currentPassword: PASSWORD, newPassword: NEW }).expect(429);
  });
});
