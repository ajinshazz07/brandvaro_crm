import { Body, Controller, Get, HttpCode, Ip, Post, Req, Res } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { SkipThrottle, Throttle } from '@nestjs/throttler';
import { IsEmail, IsString, MaxLength, MinLength } from 'class-validator';
import type { CookieOptions, Request, Response } from 'express';
import type { Env } from '../config/env.js';
import { AuthService, type Session } from './auth.service.js';
import { AllowTemporaryPassword, type AuthUser, CurrentUser, Public, SessionOnly } from './decorators.js';
import { MIN_PASSWORD_LENGTH } from './password.js';
import { ACCESS_COOKIE, ACCESS_SECONDS, REFRESH_COOKIE } from './tokens.js';

export class LoginDto {
  @IsEmail()
  @MaxLength(254)
  email: string;

  @IsString()
  @MinLength(1)
  @MaxLength(200)
  password: string;
}

export class ChangePasswordDto {
  @IsString()
  @MinLength(1)
  @MaxLength(200)
  currentPassword: string;

  @IsString()
  @MinLength(MIN_PASSWORD_LENGTH)
  @MaxLength(200)
  newPassword: string;
}

/** Sign-in and refresh get a far lower limit than the rest of the API. */
const STRICT = { default: { limit: 10, ttl: 60_000 } };

@Controller('auth')
export class AuthController {
  constructor(
    private readonly auth: AuthService,
    private readonly config: ConfigService<Env, true>,
  ) {}

  @Public()
  @Throttle(STRICT)
  @Post('login')
  @HttpCode(200)
  async login(@Body() { email, password }: LoginDto, @Ip() ip: string, @Res({ passthrough: true }) res: Response) {
    const { user, session } = await this.auth.login(email, password, ip);
    this.setCookies(res, session);
    return { user };
  }

  @Public()
  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @Post('refresh')
  @HttpCode(204)
  async refresh(@Req() req: Request, @Ip() ip: string, @Res({ passthrough: true }) res: Response) {
    this.setCookies(res, await this.auth.refresh(req.cookies?.[REFRESH_COOKIE], ip));
  }

  @Public()
  @Post('logout')
  @HttpCode(204)
  async logout(@Req() req: Request, @Ip() ip: string, @Res({ passthrough: true }) res: Response) {
    await this.auth.logout(req.cookies?.[REFRESH_COOKIE], ip);
    res.clearCookie(ACCESS_COOKIE, this.cookie('/'));
    res.clearCookie(REFRESH_COOKIE, this.cookie('/api/auth'));
  }

  // The console checks this on every page, including pages it loads ahead of time.
  @SkipThrottle()
  @SessionOnly()
  @AllowTemporaryPassword()
  @Get('me')
  me(@CurrentUser() user: AuthUser) {
    const { credentialsChangedAt: _, permissions, ...rest } = user;
    // A Set would serialise as {}.
    return { user: { ...rest, permissions: [...permissions].sort() } };
  }

  /** Also how a temporary password is replaced. */
  @SessionOnly()
  @AllowTemporaryPassword()
  @Throttle(STRICT)
  @Post('change-password')
  @HttpCode(204)
  async changePassword(
    @CurrentUser() user: AuthUser,
    @Body() { currentPassword, newPassword }: ChangePasswordDto,
    @Ip() ip: string,
    @Res({ passthrough: true }) res: Response,
  ) {
    this.setCookies(res, await this.auth.changePassword(user, currentPassword, newPassword, ip));
  }

  private setCookies(res: Response, { accessToken, refreshToken, refreshExpiresAt }: Session) {
    res.cookie(ACCESS_COOKIE, accessToken, { ...this.cookie('/'), maxAge: ACCESS_SECONDS * 1000 });
    // Sent to the sign-in routes only.
    res.cookie(REFRESH_COOKIE, refreshToken, { ...this.cookie('/api/auth'), expires: refreshExpiresAt });
  }

  /** Not readable by scripts, not sent by other sites, HTTPS only once deployed. */
  private cookie(path: string): CookieOptions {
    const env = this.config.get('NODE_ENV', { infer: true });
    return {
      path,
      httpOnly: true,
      sameSite: 'lax',
      secure: env === 'staging' || env === 'production',
      domain: this.config.get('COOKIE_DOMAIN', { infer: true }),
    };
  }
}
