import { createParamDecorator, type ExecutionContext, SetMetadata } from '@nestjs/common';
import type { Role } from '../generated/prisma/enums.js';
import type { PermissionKey, RoleKey } from './permissions.js';

/**
 * Who is signed in, which client they act for, their branches and what they may
 * do. Built by IdentifyGuard from the database on every request, never from the
 * request itself.
 */
export type AuthContext = {
  id: string;
  name: string;
  email: string;
  role: RoleKey;
  /** Empty only for a super admin. */
  tenantId: string | null;
  branchIds: string[];
  /** The first of branchIds. Kept while code still expects one branch per user. */
  branchId: string | null;
  permissions: ReadonlySet<PermissionKey>;
};

/** The older name, kept so existing code compiles. */
export type AuthUser = AuthContext;

export const IS_PUBLIC = 'isPublic';
export const ROLES = 'roles';

/** Opens a route to visitors. Every other route requires a signed-in user. */
export const Public = () => SetMetadata(IS_PUBLIC, true);

/** Limits a route to these roles. */
export const Roles = (...roles: Role[]) => SetMetadata(ROLES, roles);

export const CurrentUser = createParamDecorator(
  (_: unknown, context: ExecutionContext) => context.switchToHttp().getRequest<{ user: AuthUser }>().user,
);
