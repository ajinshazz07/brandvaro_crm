import { BadRequestException, ConflictException, Injectable, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { randomUUID } from 'node:crypto';
import type { Env } from '../config/env.js';
import { DatabaseService } from '../database/database.service.js';
import type { Prisma } from '../generated/prisma/client.js';
import type { AuthContext } from './decorators.js';
import { type PermissionKey, ROLE_SCOPE, type RoleKey } from './permissions.js';
import { hashPassword, verifyPassword } from './password.js';
import { hashRefreshToken, newRefreshToken, REFRESH_SECONDS, signAccessToken } from './tokens.js';

export type Session = { accessToken: string; refreshToken: string; refreshExpiresAt: Date };

const userFields = {
  id: true,
  name: true,
  email: true,
  role: true,
  tenantId: true,
  branchId: true,
} as const;

/** Role, permissions and branches come from user_roles, role_permissions and user_branches. */
const contextFields = {
  id: true,
  name: true,
  email: true,
  tenantId: true,
  mustChangePassword: true,
  credentialsVersion: true,
  roleAssignment: {
    select: { roleKey: true, tenantId: true, role: { select: { permissions: { select: { permissionKey: true } } } } },
  },
  branchAssignments: { select: { branchId: true }, orderBy: [{ createdAt: 'asc' }, { branchId: 'asc' }] },
} satisfies Prisma.UserSelect;

/** A user may sign in only while both their account and their client are active. */
const isActive = { isActive: true, OR: [{ tenantId: null }, { tenant: { isActive: true } }] };

const MAX_WRONG_PASSWORDS = 5;
const WRONG_PASSWORD_WINDOW_MS = 15 * 60_000;

const signInAgain = () => new UnauthorizedException('Please sign in again');

@Injectable()
export class AuthService {
  constructor(
    private readonly db: DatabaseService,
    private readonly config: ConfigService<Env, true>,
  ) {}

  /**
   * Null, so the request is treated as signed out, when the user or their client
   * is inactive, or when their access data is incomplete or contradictory. Missing
   * data must never widen what someone can see.
   */
  async findActiveUser(id: string): Promise<AuthContext | null> {
    const found = await this.db.user.findFirst({ where: { id, ...isActive }, select: contextFields });
    const assignment = found?.roleAssignment;
    if (!found || !assignment) return null;
    // Role and client are read together from user_roles. users.tenant_id must agree while it exists.
    if (assignment.tenantId !== found.tenantId) return null;
    const role = assignment.roleKey as RoleKey;
    const branchIds = found.branchAssignments.map((b) => b.branchId);
    // Branch-bound roles with no branch would otherwise fall through to wider filters.
    if ((ROLE_SCOPE[role] === 'BRANCH' || ROLE_SCOPE[role] === 'OWN') && branchIds.length === 0) return null;
    return {
      id: found.id,
      name: found.name,
      email: found.email,
      role,
      tenantId: assignment.tenantId,
      mustChangePassword: found.mustChangePassword,
      credentialsVersion: found.credentialsVersion,
      branchIds,
      branchId: branchIds[0] ?? null,
      permissions: new Set(assignment.role.permissions.map((p) => p.permissionKey as PermissionKey)),
    };
  }

  async login(email: string, password: string, ip?: string) {
    const address = email.trim().toLowerCase();
    const found = await this.db.user.findFirst({
      where: { email: address, ...isActive },
      // The version is read with the hash: a change made after this makes the new session useless.
      select: { ...userFields, passwordHash: true, credentialsVersion: true },
    });

    if (!(await verifyPassword(found?.passwordHash, password)) || !found) {
      await this.audit('auth.login_failed', { entity: 'user', data: { email: address }, ip });
      throw new UnauthorizedException('Email or password is wrong');
    }

    const { passwordHash: _, credentialsVersion, ...user } = found;
    const session = await this.issue(user.id, randomUUID(), new Date(Date.now() + REFRESH_SECONDS * 1000), credentialsVersion);
    await this.audit('auth.login', { user, ip });
    return { user, session };
  }

  /**
   * Checks the signed-in user's own password before a sensitive change, and
   * returns the stored hash it matched. Wrong guesses are recorded; after
   * MAX_WRONG_PASSWORDS within the window every session is ended.
   */
  async confirmPassword(user: AuthContext, password: string, wrongMessage: string, ip?: string): Promise<string> {
    const found = await this.db.user.findUnique({ where: { id: user.id }, select: { passwordHash: true } });
    if ((await verifyPassword(found?.passwordHash, password)) && found) return found.passwordHash;

    await this.audit('auth.password_check_failed', { user, ip });
    // Counted since the last forced sign-out, so signing in again starts afresh.
    const lastEnded = await this.db.auditLog.findFirst({
      where: { actorId: user.id, action: 'auth.sessions_ended' },
      orderBy: { createdAt: 'desc' },
      select: { createdAt: true },
    });
    const windowStart = new Date(Date.now() - WRONG_PASSWORD_WINDOW_MS);
    const since = lastEnded && lastEnded.createdAt > windowStart ? lastEnded.createdAt : windowStart;
    const failures = await this.db.auditLog.count({
      where: { actorId: user.id, action: 'auth.password_check_failed', createdAt: { gt: since } },
    });
    if (failures < MAX_WRONG_PASSWORDS) throw new BadRequestException(wrongMessage);

    await this.db.$transaction([
      this.db.user.update({ where: { id: user.id }, data: { credentialsVersion: { increment: 1 } } }),
      this.db.refreshToken.updateMany({ where: { userId: user.id, revokedAt: null }, data: { revokedAt: new Date() } }),
    ]);
    await this.audit('auth.sessions_ended', { user, ip });
    throw new UnauthorizedException('Too many wrong passwords. Sign in again.');
  }

  /** Replaces one's own password, ends every session and starts a new one here. */
  async changePassword(user: AuthContext, current: string, next: string, ip?: string): Promise<Session> {
    const checkedHash = await this.confirmPassword(user, current, 'Your current password is wrong', ip);
    if (current === next) throw new BadRequestException('Choose a password you are not already using');
    const passwordHash = await hashPassword(next);

    await this.db.$transaction(async (tx) => {
      // Only if nothing changed since the check: an admin's reset made meanwhile must win.
      const { count } = await tx.user.updateMany({
        where: { id: user.id, passwordHash: checkedHash, credentialsVersion: user.credentialsVersion },
        data: { passwordHash, mustChangePassword: false, credentialsVersion: { increment: 1 } },
      });
      if (count === 0) throw new ConflictException('Your sign-in details changed meanwhile. Sign in again.');
      await tx.refreshToken.updateMany({ where: { userId: user.id, revokedAt: null }, data: { revokedAt: new Date() } });
      await tx.auditLog.create({
        data: { action: 'auth.password_changed', entity: 'user', entityId: user.id, actorId: user.id, tenantId: user.tenantId, ip },
      });
    });
    return this.issue(user.id, randomUUID(), new Date(Date.now() + REFRESH_SECONDS * 1000), user.credentialsVersion + 1);
  }

  /**
   * Swaps a refresh token for a new one. A token that was already swapped means
   * someone has a copy, so every token from that sign-in is revoked.
   */
  async refresh(token: string | undefined, ip?: string): Promise<Session> {
    if (!token) throw signInAgain();
    const stored = await this.db.refreshToken.findUnique({ where: { tokenHash: hashRefreshToken(token) } });
    if (!stored || stored.expiresAt <= new Date()) throw signInAgain();

    const user = await this.findActiveUser(stored.userId);
    if (!user || user.credentialsVersion !== stored.credentialsVersion) throw signInAgain();

    // Succeeds for one caller only, even if two arrive at the same moment.
    const { count } = await this.db.refreshToken.updateMany({
      where: { id: stored.id, revokedAt: null },
      data: { revokedAt: new Date() },
    });
    if (count === 0) {
      // Nothing left to revoke means the sign-in had already ended, which is not news.
      const revoked = await this.revokeFamily(stored.familyId);
      if (revoked.count > 0) await this.audit('auth.refresh_reused', { user, ip });
      throw signInAgain();
    }

    // The expiry is not extended: a sign-in lasts seven days at most.
    return this.issue(user.id, stored.familyId, stored.expiresAt, stored.credentialsVersion);
  }

  async logout(token: string | undefined, ip?: string) {
    if (!token) return;
    const stored = await this.db.refreshToken.findUnique({ where: { tokenHash: hashRefreshToken(token) } });
    if (!stored) return;
    await this.revokeFamily(stored.familyId);
    const user = await this.db.user.findUnique({ where: { id: stored.userId }, select: userFields });
    if (user) await this.audit('auth.logout', { user, ip });
  }

  private async issue(userId: string, familyId: string, expiresAt: Date, credentialsVersion: number): Promise<Session> {
    const refreshToken = newRefreshToken();
    await this.db.refreshToken.create({
      data: { userId, familyId, expiresAt, credentialsVersion, tokenHash: hashRefreshToken(refreshToken) },
    });
    const accessToken = await signAccessToken(userId, this.config.get('JWT_SECRET', { infer: true }), credentialsVersion);
    return { accessToken, refreshToken, refreshExpiresAt: expiresAt };
  }

  private revokeFamily(familyId: string) {
    return this.db.refreshToken.updateMany({ where: { familyId, revokedAt: null }, data: { revokedAt: new Date() } });
  }

  private audit(
    action: string,
    {
      user,
      entity = 'user',
      data,
      ip,
    }: { user?: { id: string; tenantId: string | null }; entity?: string; data?: { email: string }; ip?: string },
  ) {
    return this.db.auditLog.create({
      data: { action, entity, entityId: user?.id, actorId: user?.id, tenantId: user?.tenantId, data, ip },
    });
  }
}
