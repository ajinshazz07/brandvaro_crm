import { validateEnv } from './env.js';

const url = 'postgresql://u:p@localhost:5432/db';
const secret = 's'.repeat(32);
const base = { NODE_ENV: 'development', DATABASE_URL: url, JWT_SECRET: secret };

describe('validateEnv', () => {
  it('applies defaults', () => {
    expect(validateEnv(base)).toEqual({ ...base, PORT: 4000, CORS_ORIGINS: [] });
  });

  it('rejects a missing database URL', () => {
    expect(() => validateEnv({ NODE_ENV: 'test' })).toThrow('DATABASE_URL');
  });

  it('does not guess the environment', () => {
    expect(() => validateEnv({ DATABASE_URL: url })).toThrow('NODE_ENV');
  });

  it('rejects a missing or short signing secret', () => {
    expect(() => validateEnv({ ...base, JWT_SECRET: undefined })).toThrow('JWT_SECRET');
    expect(() => validateEnv({ ...base, JWT_SECRET: 'short' })).toThrow('JWT_SECRET');
  });

  it('rejects a bad port and environment together', () => {
    expect(() => validateEnv({ DATABASE_URL: url, PORT: 'abc', NODE_ENV: 'prod' })).toThrow(/NODE_ENV[\s\S]*PORT/);
  });

  it('reads a list of allowed origins', () => {
    expect(validateEnv({ ...base, CORS_ORIGINS: 'https://a.example, http://localhost:3000' }).CORS_ORIGINS).toEqual([
      'https://a.example',
      'http://localhost:3000',
    ]);
  });

  it('rejects a wildcard or an address with a path as an origin', () => {
    for (const CORS_ORIGINS of ['*', 'https://a.example/app', 'a.example']) {
      expect(() => validateEnv({ ...base, CORS_ORIGINS })).toThrow('CORS_ORIGINS');
    }
  });
});
