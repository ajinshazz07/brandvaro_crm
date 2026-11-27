import { createParamDecorator, type ExecutionContext, SetMetadata } from '@nestjs/common';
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
  /** Holding a temporary password: only changing it is allowed. */
  mustChangePassword: boolean;
  /** Raised on every change of email or password. Tokens must carry the same number. */
  credentialsVersion: number;
};

/** The older name, kept so existing code compiles. */
export type AuthUser = AuthContext;

export const IS_PUBLIC = 'isPublic';
export const PERMISSION = 'permission';
export const SESSION_ONLY = 'sessionOnly';
export const TEMPORARY_PASSWORD_OK = 'temporaryPasswordOk';

/** Opens a route to visitors. Every other route requires a signed-in user. */
export const Public = () => SetMetadata(IS_PUBLIC, true);

/** The permission a route needs. A signed-in route without one is refused. */
export const RequirePermission = (permission: PermissionKey) => SetMetadata(PERMISSION, permission);

/** Any signed-in user, no permission: only for routes about the caller's own session. */
export const SessionOnly = () => SetMetadata(SESSION_ONLY, true);

/** Still allowed while holding a temporary password. */
export const AllowTemporaryPassword = () => SetMetadata(TEMPORARY_PASSWORD_OK, true);

export const CurrentUser = createParamDecorator(
  (_: unknown, context: ExecutionContext) => context.switchToHttp().getRequest<{ user: AuthUser }>().user,
);
