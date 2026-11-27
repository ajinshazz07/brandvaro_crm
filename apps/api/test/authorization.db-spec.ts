import { randomUUID } from 'node:crypto';
import { Controller, Get, type INestApplication } from '@nestjs/common';
import { PATH_METADATA } from '@nestjs/common/constants';
import { DiscoveryModule, DiscoveryService } from '@nestjs/core';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { IS_PUBLIC, PERMISSION, SESSION_ONLY } from '../src/auth/decorators.js';
import { type PermissionKey, ROLE_KEYS, ROLE_PERMISSIONS } from '../src/auth/permissions.js';
import { signAccessToken } from '../src/auth/tokens.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

const X = randomUUID();

/** Every protected route and the permission it needs, from the phase 3 design. */
const ROUTES: [method: 'get' | 'post' | 'patch' | 'delete', path: string, permission: PermissionKey][] = [
  ['get', '/tenants', 'client.view'],
  ['get', '/roles', 'client.manage'],
  ['post', '/tenants', 'client.manage'],
  ['patch', `/tenants/${X}`, 'client.manage'],
  ['get', '/branches', 'branch.view'],
  ['post', '/branches', 'branch.manage'],
  ['patch', `/branches/${X}`, 'branch.manage'],
  ['get', '/users', 'user.view'],
  ['post', '/users', 'user.create'],
  ['patch', `/users/${X}`, 'user.manage'],
  ['patch', `/users/${X}/credentials`, 'user.credentials'],
  ['get', '/leads', 'lead.view'],
  ['get', '/leads/summary', 'lead.view'],
  ['get', `/leads/${X}`, 'lead.view'],
  ['post', '/leads', 'lead.create'],
  ['patch', `/leads/${X}`, 'lead.edit'],
  ['post', `/leads/${X}/outcome`, 'lead.edit'],
  ['post', `/leads/${X}/assign`, 'lead.assign'],
  ['post', `/leads/${X}/claim`, 'lead.claim'],
  ['post', `/leads/${X}/reopen`, 'lead.reopen'],
  ['delete', `/leads/${X}`, 'lead.delete'],
];

/** A base class whose route is inherited, to check the coverage test walks the class chain. */
class BaseProbe {
  @Get()
  list() {
    return [];
  }
}

@Controller('inherited-probe')
class InheritedProbeController extends BaseProbe {}

/**
 * Every route handler, including inherited ones, that declares neither @Public()
 * nor @RequirePermission, as "Class.method". Fails on a controller it cannot read.
 */
function routesWithoutPermission(app: INestApplication): string[] {
  const missing = new Set<string>();
  for (const wrapper of app.get(DiscoveryService).getControllers()) {
    const metatype = wrapper.metatype as (new (...args: never[]) => unknown) | null;
    if (!metatype) throw new Error(`Cannot read controller ${String(wrapper.name)}`);
    const seen = new Set<string>();
    for (let proto = metatype.prototype as object; proto && proto !== Object.prototype; proto = Object.getPrototypeOf(proto)) {
      for (const name of Object.getOwnPropertyNames(proto)) {
        const handler = (proto as Record<string, unknown>)[name];
        if (name === 'constructor' || seen.has(name) || typeof handler !== 'function') continue;
        seen.add(name);
        if (Reflect.getMetadata(PATH_METADATA, handler) === undefined) continue;
        const declared = (key: string) => Reflect.getMetadata(key, handler) ?? Reflect.getMetadata(key, metatype);
        if (!declared(IS_PUBLIC) && !declared(PERMISSION) && !declared(SESSION_ONLY)) {
          missing.add(`${metatype.name}.${name}`);
        }
      }
    }
  }
  return [...missing].sort();
}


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

  it('requires a permission, @Public() or @SessionOnly() on every route', () => {
    expect(routesWithoutPermission(app)).toEqual([]);
  });

  it('also finds routes a controller inherits', async () => {
    const moduleRef = await Test.createTestingModule({
      imports: [DiscoveryModule],
      controllers: [InheritedProbeController],
    }).compile();
    const probe = moduleRef.createNestApplication({ logger: false });
    await probe.init();
    expect(routesWithoutPermission(probe)).toEqual(['InheritedProbeController.list']);
    await probe.close();
  });
});
