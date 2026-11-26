import { validateEnv } from './env.js';

const url = 'postgresql://u:p@localhost:5432/db';

describe('validateEnv', () => {
  it('applies defaults', () => {
    expect(validateEnv({ DATABASE_URL: url })).toEqual({ NODE_ENV: 'development', PORT: 4000, DATABASE_URL: url });
  });

  it('rejects a missing database URL', () => {
    expect(() => validateEnv({})).toThrow('DATABASE_URL');
  });

  it('rejects a bad port and environment together', () => {
    expect(() => validateEnv({ DATABASE_URL: url, PORT: 'abc', NODE_ENV: 'prod' })).toThrow(/NODE_ENV[\s\S]*PORT/);
  });
});
