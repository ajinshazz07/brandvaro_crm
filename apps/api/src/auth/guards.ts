import {
  type CanActivate,
  type ExecutionContext,
  ForbiddenException,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { Reflector } from '@nestjs/core';
import { ThrottlerGuard } from '@nestjs/throttler';
import type { Request } from 'express';
import type { Env } from '../config/env.js';
import { AuthService } from './auth.service.js';
import { type AuthUser, IS_PUBLIC, PERMISSION, SESSION_ONLY, TEMPORARY_PASSWORD_OK } from './decorators.js';
import type { PermissionKey } from './permissions.js';
import { ACCESS_COOKIE, readAccessToken } from './tokens.js';

type AuthRequest = Request & { user?: AuthUser };

// The three guards run in this order: identify, rate limit, authorise.

/** Notes who is calling. Never refuses; AccessGuard does that. */
@Injectable()
export class IdentifyGuard implements CanActivate {
  constructor(
    private readonly auth: AuthService,
    private readonly config: ConfigService<Env, true>,
  ) {}

  async canActivate(context: ExecutionContext) {
    const req = context.switchToHttp().getRequest<AuthRequest>();
    const token: unknown = req.cookies?.[ACCESS_COOKIE];
    if (typeof token === 'string') {
      const read = await readAccessToken(token, this.config.get('JWT_SECRET', { infer: true }));
      if (read) {
        const user = await this.auth.findActiveUser(read.userId);
        const outdated = user?.credentialsChangedAt && read.issuedAt < user.credentialsChangedAt.getTime();
        req.user = outdated ? undefined : (user ?? undefined);
      }
    }
    return true;
  }
}

/**
 * Counts signed-in requests per user and the rest per address. The console's
 * server calls the API for many users from one address.
 */
@Injectable()
export class UserThrottlerGuard extends ThrottlerGuard {
  protected async getTracker(req: Record<string, any>): Promise<string> {
    return (req as AuthRequest).user?.id ?? req.ip;
  }
}

/**
 * Requires a signed-in user unless the route is public, then the route's permission.
 * Refuses by default: a route that declares neither a permission nor @SessionOnly()
 * is closed, so a forgotten decorator cannot open it to everyone.
 */
@Injectable()
export class AccessGuard implements CanActivate {
  constructor(private readonly reflector: Reflector) {}

  canActivate(context: ExecutionContext) {
    const targets = [context.getHandler(), context.getClass()];
    if (this.reflector.getAllAndOverride<boolean>(IS_PUBLIC, targets)) return true;

    const { user } = context.switchToHttp().getRequest<AuthRequest>();
    if (!user) throw new UnauthorizedException('Please sign in');
    if (user.mustChangePassword && !this.reflector.getAllAndOverride<boolean>(TEMPORARY_PASSWORD_OK, targets)) {
      throw new ForbiddenException('Choose a new password first');
    }

    if (this.reflector.getAllAndOverride<boolean>(SESSION_ONLY, targets)) return true;
    const permission = this.reflector.getAllAndOverride<PermissionKey | undefined>(PERMISSION, targets);
    if (!permission || !user.permissions.has(permission)) throw new ForbiddenException('Your role does not allow this');
    return true;
  }
}
