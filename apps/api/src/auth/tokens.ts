import { createHash, randomBytes } from 'node:crypto';
import { jwtVerify, SignJWT } from 'jose';

export const ACCESS_SECONDS = 15 * 60;
export const REFRESH_SECONDS = 7 * 24 * 60 * 60;
export const ACCESS_COOKIE = 'access_token';
export const REFRESH_COOKIE = 'refresh_token';

const claims = { issuer: 'autolead-api', audience: 'autolead' };
const key = (secret: string) => new TextEncoder().encode(secret);

/** Holds only the user ID. Role and tenant are read fresh from the database. */
export function signAccessToken(userId: string, secret: string) {
  // `at` is in milliseconds, so a token from just before a password change is refused.
  return new SignJWT({ at: Date.now() })
    .setProtectedHeader({ alg: 'HS256' })
    .setSubject(userId)
    .setIssuer(claims.issuer)
    .setAudience(claims.audience)
    .setIssuedAt()
    .setExpirationTime(`${ACCESS_SECONDS}s`)
    .sign(key(secret));
}

export async function readAccessToken(token: string, secret: string): Promise<{ userId: string; issuedAt: number } | null> {
  try {
    const { payload } = await jwtVerify(token, key(secret), { ...claims, algorithms: ['HS256'] });
    return payload.sub ? { userId: payload.sub, issuedAt: typeof payload.at === 'number' ? payload.at : 0 } : null;
  } catch {
    return null;
  }
}

export const newRefreshToken = () => randomBytes(32).toString('base64url');

/** Only the hash is stored, so a leaked table cannot be used to sign in. */
export const hashRefreshToken = (token: string) => createHash('sha256').update(token).digest('hex');
