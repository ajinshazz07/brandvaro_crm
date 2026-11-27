import { randomUUID } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import { PATH_METADATA } from '@nestjs/common/constants';
import { DiscoveryModule, DiscoveryService } from '@nestjs/core';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { IS_PUBLIC, PERMISSION } from '../src/auth/decorators.js';
import { type PermissionKey, ROLE_KEYS, ROLE_PERMISSIONS } from '../src/auth/permissions.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

const X = randomUUID();

/** Every protected route and the permission it needs, from the phase 3 design. */
const ROUTES: [method: 'get' | 'post' | 'patch', path: string, permission: PermissionKey][] = [
  ['get', '/tenants', 'client.view'],
  ['post', '/tenants', 'client.manage'],
  ['patch', `/tenants/${X}`, 'client.manage'],
  ['get', '/branches', 'branch.view'],
  ['post', '/branches', 'branch.manage'],
  ['patch', `/branches/${X}`, 'branch.manage'],
  ['get', '/users', 'user.view'],
  ['post', '/users', 'user.create'],
  ['patch', `/users/${X}`, 'user.manage'],
  ['get', '/leads', 'lead.view'],
  ['get', '/leads/summary', 'lead.view'],
  ['get', `/leads/${X}`, 'lead.view'],
  ['post', '/leads', 'lead.create'],
  ['patch', `/leads/${X}`, 'lead.edit'],
  ['post', `/leads/${X}/outcome`, 'lead.edit'],
  ['post', `/leads/${X}/assign`, 'lead.assign'],
  ['post', `/leads/${X}/claim`, 'lead.claim'],
  ['post', `/leads/${X}/reopen`, 'lead.reopen'],
];

/** Routes about one's own session: signed in, no permission. */
const SESSION_ROUTES = ['AuthController.me'];

describe('permission checks on routes', () => {
  let app: INestApplication;
  const cookie: Record<string, string> = {};

  beforeAll(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule, DiscoveryModule] }).compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
    const db = app.get(DatabaseService);
    await db.$executeRaw`TRUNCATE tenants, branches, users, user_roles, user_branches, refresh_tokens, leads, lead_activities, follow_ups, audit_logs CASCADE`;
    const tenantId = (await db.tenant.create({ data: { name: 'A' } })).id;
    const branchId = (await db.branch.create({ data: { tenantId, name: 'A1' } })).id;
    const place: Record<string, object> = {
      SUPER_ADMIN: {},
      CLIENT_ADMIN: { tenantId },
      MANAGER: { tenantId, branchId },
      TELECALLER: { tenantId, branchId },
    };
    for (const role of ROLE_KEYS) {
      const user = await db.user.create({
        data: { name: role, email: `${role.toLowerCase()}@authz.example.test`, passwordHash: 'x', role, ...place[role] } as never,
      });
      cookie[role] = `access_token=${await signAccessToken(user.id, process.env.JWT_SECRET!)}`;
    }
  });

  afterAll(() => app.close());

  it.each(ROLE_KEYS)('allows and refuses %s exactly as the matrix says, before validating input', async (role) => {
    for (const [method, path, permission] of ROUTES) {
      const res = await request(app.getHttpServer())[method](`/api${path}`).set('cookie', cookie[role]).send({});
      expect([method, path, res.status === 403]).toEqual([method, path, !ROLE_PERMISSIONS[role].includes(permission)]);
    }
  });

  it('refuses every route when signed out', async () => {
    for (const [method, path] of ROUTES) {
      const res = await request(app.getHttpServer())[method](`/api${path}`).send({});
      expect([method, path, res.status]).toEqual([method, path, 401]);
    }
  });

  it('requires a permission on every route that is not public', () => {
    const missing: string[] = [];
    for (const { instance, metatype } of app.get(DiscoveryService).getControllers()) {
      if (!instance || !metatype) continue;
      const proto = Object.getPrototypeOf(instance) as Record<string, unknown>;
      for (const name of Object.getOwnPropertyNames(proto)) {
        const handler = proto[name];
        if (name === 'constructor' || typeof handler !== 'function') continue;
        if (Reflect.getMetadata(PATH_METADATA, handler) === undefined) continue;
        const declared = (key: string) => Reflect.getMetadata(key, handler) ?? Reflect.getMetadata(key, metatype);
        if (!declared(IS_PUBLIC) && !declared(PERMISSION)) missing.push(`${metatype.name}.${name}`);
      }
    }
    expect(missing.sort()).toEqual(SESSION_ROUTES);
  });
});
