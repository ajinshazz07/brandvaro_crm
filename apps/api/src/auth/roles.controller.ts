import { Controller, Get } from '@nestjs/common';
import { DatabaseService } from '../database/database.service.js';
import { RequirePermission } from './decorators.js';
import { PERMISSION_KEYS, ROLE_KEYS } from './permissions.js';

/** The order of the definition in permissions.ts, not alphabetical. */
const inOrder = <T extends { key: string }>(rows: T[], order: readonly string[]) =>
  rows.sort((a, b) => order.indexOf(a.key) - order.indexOf(b.key));

/** Read only: roles and permissions are changed by migrations, never through the API. */
@Controller('roles')
export class RolesController {
  constructor(private readonly db: DatabaseService) {}

  // client.manage is held by super admins only; a permission of its own would need a migration.
  @RequirePermission('client.manage')
  @Get()
  async list() {
    const [roles, permissions] = await Promise.all([
      this.db.accessRole.findMany({
        select: { key: true, name: true, scope: true, permissions: { select: { permissionKey: true } } },
      }),
      this.db.permission.findMany({ select: { key: true, description: true } }),
    ]);
    return {
      roles: inOrder(roles, ROLE_KEYS).map((r) => ({ ...r, permissions: r.permissions.map((p) => p.permissionKey) })),
      permissions: inOrder(permissions, PERMISSION_KEYS),
    };
  }
}
