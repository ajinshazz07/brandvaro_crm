import { Controller, Get, type INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { type AuthUser, CurrentUser, RequirePermission, SessionOnly } from '../src/auth/decorators.js';
import { hashPassword } from '../src/auth/password.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

/** Exists only in this test, to exercise the guards. */
@Controller('probe')
class ProbeController {
  @SessionOnly()
  @Get('any')
  any(@CurrentUser() user: AuthUser) {
    return { tenantId: user.tenantId };
  }

  // Declares nothing: must be refused, not open to every signed-in user.
  @Get('undeclared')
  undeclared() {
    return { open: true };
  }

  // Held only by super admins and client admins.
  @RequirePermission('user.manage')
  @Get('admins')
  admins() {
    return { ok: true };
  }
}

const password = 'correct horse battery';
const email = 'caller@auth.example.test';

describe('authentication', () => {
  let app: INestApplication;
  let db: DatabaseService;
  let ids: { user: string; tenant: string };
  const http = () => request(app.getHttpServer());
  const cookiesOf = (res: request.Response) => res.get('Set-Cookie') ?? [];
  const pick = (res: request.Response, name: string) =>
    cookiesOf(res).find((c) => c.startsWith(`${name}=`))!.split(';')[0];
  const login = (body: object = { email, password }) => http().post('/api/auth/login').send(body);
  const refresh = (cookie: string) => http().post('/api/auth/refresh').set('cookie', cookie);
  const me = (cookie: string) => http().get('/api/auth/me').set('cookie', cookie);

  beforeAll(async () => {
    const hash = await hashPassword(password);
    const setup = await Test.createTestingModule({ imports: [AppModule] }).compile();
    const seed = setup.get(DatabaseService);
    await seed.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;
    const tenant = await seed.tenant.create({ data: { name: 'Auth client' } });
    const branch = await seed.branch.create({ data: { tenantId: tenant.id, name: 'Main' } });
    const user = await seed.user.create({
      data: { email, name: 'Caller', role: 'TELECALLER', tenantId: tenant.id, branchId: branch.id, passwordHash: hash },
    });
    ids = { user: user.id, tenant: tenant.id };
    await setup.close();
  });

  // A new app per test, so sign-in limits do not carry over.
  beforeEach(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule], controllers: [ProbeController] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
    db = app.get(DatabaseService);
    await db.user.update({ where: { id: ids.user }, data: { isActive: true } });
    await db.tenant.update({ where: { id: ids.tenant }, data: { isActive: true } });
  });

  afterEach(() => app.close());

  it('signs in with protected cookies and never returns the hash', async () => {
    const res = await login({ email: email.toUpperCase(), password }).expect(200);
    expect(res.body.user).toMatchObject({ email, role: 'TELECALLER', tenantId: ids.tenant });
    expect(res.text).not.toMatch(/password|argon/i);
    for (const cookie of cookiesOf(res)) expect(cookie).toMatch(/HttpOnly.*SameSite=Lax/);
    expect(cookiesOf(res).find((c) => c.startsWith('refresh_token='))).toContain('Path=/api/auth');
    await me(pick(res, 'access_token')).expect(200);
  });

  it('gives the same answer for a wrong password and an unknown email', async () => {
    const wrong = await login({ email, password: 'wrong password!' }).expect(401);
    const unknown = await login({ email: 'nobody@auth.example.test', password }).expect(401);
    expect(wrong.body.message).toBe(unknown.body.message);
    expect(cookiesOf(wrong)).toEqual([]);
  });

  it('stores only a hash of the refresh token', async () => {
    const token = pick(await login(), 'refresh_token').split('=')[1];
    const rows = await db.refreshToken.findMany();
    expect(rows.map((r) => r.tokenHash)).not.toContain(token);
  });

  it('rotates the refresh token and revokes the whole sign-in if an old one returns', async () => {
    const first = pick(await login(), 'refresh_token');
    const second = pick(await refresh(first).expect(204), 'refresh_token');
    expect(second).not.toBe(first);
    await refresh(first).expect(401);
    await refresh(second).expect(401);
    expect(await db.auditLog.count({ where: { action: 'auth.refresh_reused' } })).toBe(1);
  });

  it('ends the sign-in on logout', async () => {
    const token = pick(await login(), 'refresh_token');
    await http().post('/api/auth/logout').set('cookie', token).expect(204);
    await refresh(token).expect(401);
  });

  it('refuses a missing, forged or expired access token', async () => {
    await me('').expect(401);
    await me(`access_token=${await signAccessToken(ids.user, 'x'.repeat(32))}`).expect(401);
    const expired = pick(await login(), 'access_token');
    vi.useFakeTimers({ toFake: ['Date'], now: Date.now() + 16 * 60_000 });
    await me(expired).expect(401);
    vi.useRealTimers();
  });

  it('cuts off a deactivated user or client at once', async () => {
    for (const deactivate of [
      () => db.user.update({ where: { id: ids.user }, data: { isActive: false } }),
      () => db.tenant.update({ where: { id: ids.tenant }, data: { isActive: false } }),
    ]) {
      await db.user.update({ where: { id: ids.user }, data: { isActive: true } });
      const res = await login().expect(200);
      await deactivate();
      await me(pick(res, 'access_token')).expect(401);
      await refresh(pick(res, 'refresh_token')).expect(401);
      await login().expect(401);
    }
  });

  it('applies roles and protects routes by default', async () => {
    await http().get('/api/probe/any').expect(401);
    const cookie = pick(await login(), 'access_token');
    await http().get('/api/probe/any').set('cookie', cookie).expect(200, { tenantId: ids.tenant });
    await http().get('/api/probe/admins').set('cookie', cookie).expect(403);
    await http().get('/api/probe/undeclared').set('cookie', cookie).expect(403);
  });

  it('refuses changes requested from an unlisted origin', async () => {
    await login().set('origin', 'https://evil.example').expect(403);
    await login().set('origin', 'http://console.test').expect(200);
  });

  it('limits sign-in attempts', async () => {
    for (let i = 0; i < 10; i++) await login({ email, password: 'wrong password!' }).expect(401);
    await login().expect(429);
  });
});
