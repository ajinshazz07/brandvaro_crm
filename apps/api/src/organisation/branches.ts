import {
  Body,
  ConflictException,
  Controller,
  Get,
  Injectable,
  NotFoundException,
  Param,
  ParseUUIDPipe,
  Patch,
  Post,
  Query,
} from '@nestjs/common';
import { type AuthUser, CurrentUser, Roles } from '../auth/decorators.js';
import { audit, isUniqueViolation } from '../common/audit.js';
import { plain } from '../common/transforms.js';
import { DatabaseService } from '../database/database.service.js';
import { CreateBranchDto, ListQuery, UpdateBranchDto } from './dto.js';
import { targetTenant, visibleTenant } from './scope.js';

const fields = {
  id: true,
  tenantId: true,
  name: true,
  isActive: true,
  createdAt: true,
  tenant: { select: { name: true } },
  _count: { select: { users: { where: { isActive: true } } } },
} as const;

const duplicate = () => new ConflictException('This client already has a branch with that name');

@Injectable()
export class BranchesService {
  constructor(private readonly db: DatabaseService) {}

  /** Managers see only their own branch. */
  list(user: AuthUser, query: ListQuery) {
    return this.db.branch.findMany({
      where: { ...visibleTenant(user, query.tenantId), ...(user.role === 'MANAGER' ? { id: user.branchId! } : {}) },
      select: fields,
      orderBy: [{ tenant: { name: 'asc' } }, { name: 'asc' }],
    });
  }

  async create(user: AuthUser, dto: CreateBranchDto) {
    const tenantId = targetTenant(user, dto.tenantId);
    if (!(await this.db.tenant.findUnique({ where: { id: tenantId }, select: { id: true } }))) {
      throw new NotFoundException('Client not found');
    }
    try {
      return await this.db.$transaction(async (tx) => {
        const branch = await tx.branch.create({ data: { tenantId, name: dto.name }, select: fields });
        await audit(tx, user, 'branch.create', { entity: 'branch', id: branch.id, tenantId }, { name: dto.name });
        return branch;
      });
    } catch (err) {
      throw isUniqueViolation(err) ? duplicate() : err;
    }
  }

  async update(user: AuthUser, id: string, dto: UpdateBranchDto) {
    const branch = await this.db.branch.findFirst({ where: { id, ...visibleTenant(user) }, select: fields });
    if (!branch) throw new NotFoundException('Branch not found');

    // Otherwise its staff would stay signed in to a branch that no longer exists.
    if (dto.isActive === false && branch._count.users > 0) {
      throw new ConflictException(`Move or deactivate this branch's ${branch._count.users} active users first`);
    }
    try {
      return await this.db.$transaction(async (tx) => {
        const updated = await tx.branch.update({ where: { id }, data: plain(dto), select: fields });
        await audit(tx, user, 'branch.update', { entity: 'branch', id, tenantId: branch.tenantId }, plain(dto));
        return updated;
      });
    } catch (err) {
      throw isUniqueViolation(err) ? duplicate() : err;
    }
  }
}

@Controller('branches')
export class BranchesController {
  constructor(private readonly branches: BranchesService) {}

  @Roles('SUPER_ADMIN', 'CLIENT_ADMIN', 'MANAGER')
  @Get()
  async list(@CurrentUser() user: AuthUser, @Query() query: ListQuery) {
    return { branches: await this.branches.list(user, query) };
  }

  @Roles('SUPER_ADMIN', 'CLIENT_ADMIN')
  @Post()
  async create(@CurrentUser() user: AuthUser, @Body() dto: CreateBranchDto) {
    return { branch: await this.branches.create(user, dto) };
  }

  @Roles('SUPER_ADMIN', 'CLIENT_ADMIN')
  @Patch(':id')
  async update(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateBranchDto) {
    return { branch: await this.branches.update(user, id, dto) };
  }
}
