import { createParamDecorator, type ExecutionContext, SetMetadata } from '@nestjs/common';
import type { Role } from '../generated/prisma/enums.js';

/** Who is signed in, read from the database on every request. */
export type AuthUser = {
  id: string;
  name: string;
  email: string;
  role: Role;
  tenantId: string | null;
  branchId: string | null;
};

export const IS_PUBLIC = 'isPublic';
export const ROLES = 'roles';

/** Opens a route to visitors. Every other route requires a signed-in user. */
export const Public = () => SetMetadata(IS_PUBLIC, true);

/** Limits a route to these roles. */
export const Roles = (...roles: Role[]) => SetMetadata(ROLES, roles);

export const CurrentUser = createParamDecorator(
  (_: unknown, context: ExecutionContext) => context.switchToHttp().getRequest<{ user: AuthUser }>().user,
);
