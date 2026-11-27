import {
  BadRequestException,
  Body,
  ConflictException,
  Controller,
  ForbiddenException,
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
import { hashPassword } from '../auth/password.js';
import { audit, isUniqueViolation } from '../common/audit.js';
import { plain } from '../common/transforms.js';
import { DatabaseService } from '../database/database.service.js';
import type { Role } from '../generated/prisma/enums.js';
import { CreateUserDto, ListQuery, UpdateUserDto } from './dto.js';
import { targetTenant, visibleTenant } from './scope.js';

// Never includes the password hash.
const fields = {
  id: true,
  name: true,
  email: true,
  role: true,
  tenantId: true,
  branchId: true,
  isActive: true,
  createdAt: true,
  tenant: { select: { name: true } },
  branch: { select: { name: true } },
} as const;

const needsBranch = (role: Role) => role === 'MANAGER' || role === 'TELECALLER';

@Injectable()
export class UsersService {
  constructor(private readonly db: DatabaseService) {}

  /** Managers see only their own branch. */
  list(user: AuthUser, query: ListQuery) {
    const branchId = user.role === 'MANAGER' ? user.branchId! : query.branchId;
    return this.db.user.findMany({
      where: { ...visibleTenant(user, query.tenantId), ...(branchId ? { branchId } : {}) },
      select: fields,
      orderBy: { name: 'asc' },
    });
  }

  async create(user: AuthUser, dto: CreateUserDto) {
    const tenantId = targetTenant(user, dto.tenantId);
    if (!(await this.db.tenant.findUnique({ where: { id: tenantId }, select: { id: true } }))) {
      throw new NotFoundException('Client not found');
    }
    await this.checkBranch(dto.role, dto.branchId ?? null, tenantId);

    const passwordHash = await hashPassword(dto.password);
    const { password: _, ...details } = dto;
    try {
      return await this.db.$transaction(async (tx) => {
        const created = await tx.user.create({ data: { ...details, tenantId, passwordHash }, select: fields });
        await audit(tx, user, 'user.create', { entity: 'user', id: created.id, tenantId }, { ...details, tenantId });
        return created;
      });
    } catch (err) {
      // Emails are unique across all clients, so this can reveal that an address is in use elsewhere.
      throw isUniqueViolation(err) ? new ConflictException('A user with this email already exists') : err;
    }
  }

  async update(user: AuthUser, id: string, dto: UpdateUserDto) {
    const target = await this.db.user.findFirst({ where: { id, ...visibleTenant(user) }, select: fields });
    if (!target) throw new NotFoundException('User not found');
    if (target.role === 'SUPER_ADMIN') throw new ForbiddenException('Super admins cannot be changed here');
    // Prevents locking yourself out, or leaving a client with no admin by accident.
    if (target.id === user.id && (dto.role !== undefined || dto.isActive === false)) {
      throw new BadRequestException('You cannot change your own role or deactivate yourself');
    }

    const role = dto.role ?? target.role;
    const branchId = dto.branchId === undefined ? target.branchId : dto.branchId;
    if (dto.role !== undefined || dto.branchId !== undefined) await this.checkBranch(role, branchId, target.tenantId!);

    return this.db.$transaction(async (tx) => {
      const updated = await tx.user.update({ where: { id }, data: plain(dto), select: fields });
      // Ends every sign-in at once, not only at the next request.
      if (dto.isActive === false) {
        await tx.refreshToken.updateMany({ where: { userId: id, revokedAt: null }, data: { revokedAt: new Date() } });
      }
      await audit(tx, user, 'user.update', { entity: 'user', id, tenantId: target.tenantId }, plain(dto));
      return updated;
    });
  }

  private async checkBranch(role: Role, branchId: string | null, tenantId: string) {
    if (!branchId) {
      if (needsBranch(role)) throw new BadRequestException('Managers and telecallers need a branch');
      return;
    }
    const branch = await this.db.branch.findFirst({ where: { id: branchId, tenantId, isActive: true } });
    if (!branch) throw new BadRequestException('Branch not found in this client');
  }
}

@Controller('users')
export class UsersController {
  constructor(private readonly users: UsersService) {}

  @Roles('SUPER_ADMIN', 'CLIENT_ADMIN', 'MANAGER')
  @Get()
  async list(@CurrentUser() user: AuthUser, @Query() query: ListQuery) {
    return { users: await this.users.list(user, query) };
  }

  @Roles('SUPER_ADMIN', 'CLIENT_ADMIN')
  @Post()
  async create(@CurrentUser() user: AuthUser, @Body() dto: CreateUserDto) {
    return { user: await this.users.create(user, dto) };
  }

  @Roles('SUPER_ADMIN', 'CLIENT_ADMIN')
  @Patch(':id')
  async update(@CurrentUser() user: AuthUser, @Param('id', ParseUUIDPipe) id: string, @Body() dto: UpdateUserDto) {
    return { user: await this.users.update(user, id, dto) };
  }
}
