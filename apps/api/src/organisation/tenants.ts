import { Body, Controller, Get, Injectable, NotFoundException, Param, ParseUUIDPipe, Patch, Post } from '@nestjs/common';
import { type AuthUser, CurrentUser, RequirePermission } from '../auth/decorators.js';
import { audit } from '../common/audit.js';
import { plain } from '../common/transforms.js';
import { DatabaseService } from '../database/database.service.js';
import { CreateTenantDto, UpdateTenantDto } from './dto.js';

const fields = {
  id: true,
  name: true,
  timeZone: true,
  isActive: true,
  createdAt: true,
  _count: { select: { branches: true, users: { where: { isActive: true } } } },
} as const;

@Injectable()
export class TenantsService {
  constructor(private readonly db: DatabaseService) {}

  list(user: AuthUser) {
    return this.db.tenant.findMany({
      where: user.role === 'SUPER_ADMIN' ? {} : { id: user.tenantId! },
      select: fields,
      orderBy: { name: 'asc' },
    });
  }

  create(user: AuthUser, dto: CreateTenantDto) {
    return this.db.$transaction(async (tx) => {
      const tenant = await tx.tenant.create({ data: plain(dto), select: fields });
      await audit(tx, user, 'tenant.create', { entity: 'tenant', id: tenant.id, tenantId: tenant.id }, plain(dto));
      return tenant;
    });
  }

  /** Deactivating a client signs out all its users on their next request. */
  async update(user: AuthUser, id: string, dto: UpdateTenantDto) {
    if (!(await this.db.tenant.findUnique({ where: { id }, select: { id: true } }))) {
      throw new NotFoundException('Client not found');
    }
    return this.db.$transaction(async (tx) => {
      const tenant = await tx.tenant.update({ where: { id }, data: plain(dto), select: fields });
      await audit(tx, user, 'tenant.update', { entity: 'tenant', id, tenantId: id }, plain(dto));
      return tenant;
    });
  }
}

@Controller('tenants')
export class TenantsController {
  constructor(private readonly tenants: TenantsService) {}

  @RequirePermission('client.view')
  @Get()
  async list(@CurrentUser() user: AuthUser) {
    return { tenants: await this.tenants.list(user) };
  }

  @RequirePermission('client.manage')
  @Post()
  async create(@CurrentUser() user: AuthUser, @Body() dto: CreateTenantDto) {
    return { tenant: await this.tenants.create(user, dto) };
  }

  @RequirePermission('client.manage')
  @Patch(':id')
  async update(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateTenantDto) {
    return { tenant: await this.tenants.update(user, id, dto) };
  }
}
