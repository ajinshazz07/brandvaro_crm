import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { PERMISSION_DESCRIPTIONS, PERMISSION_KEYS, ROLE_KEYS, ROLE_PERMISSIONS } from '../src/auth/permissions.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

describe('viewing roles and permissions', () => {
  let app: INestApplication;
  const cookie: Record<string, string> = {};
  const get = (who: string) => request(app.getHttpServer()).get('/api/roles').set('cookie', cookie[who]);

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
    const db = app.get(DatabaseService);
    await db.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;
    const tenantId = (await db.tenant.create({ data: { name: 'A' } })).id;
    for (const [role, place] of [['SUPER_ADMIN', {}], ['CLIENT_ADMIN', { tenantId }]] as const) {
      const user = await db.user.create({
        data: { name: role, email: `${role.toLowerCase()}@roles.example.test`, passwordHash: 'x', role, ...place },
      });
      cookie[role] = `access_token=${await signAccessToken(user.id, process.env.JWT_SECRET!)}`;
    }
  });

  afterAll(() => app.close());

  it('gives a super admin every role and permission, in a fixed order, as the database holds them', async () => {
    const { body } = await get('SUPER_ADMIN').expect(200);
    expect(body.permissions).toEqual(PERMISSION_KEYS.map((key) => ({ key, description: PERMISSION_DESCRIPTIONS[key] })));
    expect(body.roles.map((r: { key: string }) => r.key)).toEqual([...ROLE_KEYS]);
    for (const role of body.roles as { key: keyof typeof ROLE_PERMISSIONS; permissions: string[] }[]) {
      expect([...role.permissions].sort()).toEqual([...ROLE_PERMISSIONS[role.key]].sort());
    }
    expect(body.roles[2]).toMatchObject({ name: 'Manager', scope: 'BRANCH' });
  });

  it('is refused to a client admin', async () => {
    await get('CLIENT_ADMIN').expect(403);
  });
});
