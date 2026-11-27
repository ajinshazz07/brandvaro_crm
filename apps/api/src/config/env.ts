export type Env = {
  NODE_ENV: 'development' | 'test' | 'staging' | 'production';
  PORT: number;
  DATABASE_URL: string;
  CORS_ORIGINS: string[];
  JWT_SECRET: string;
  COOKIE_DOMAIN?: string;
};

const NODE_ENVS: Env['NODE_ENV'][] = ['development', 'test', 'staging', 'production'];

/** Fails fast at startup so a misconfigured server never accepts requests. */
export function validateEnv(raw: Record<string, unknown>): Env {
  const errors: string[] = [];

  // No default: a server that does not know where it is must not start.
  const nodeEnv = raw.NODE_ENV as Env['NODE_ENV'];
  if (!NODE_ENVS.includes(nodeEnv)) errors.push(`NODE_ENV must be one of ${NODE_ENVS.join(', ')}`);

  const port = Number(raw.PORT ?? 4000);
  if (!Number.isInteger(port) || port < 1 || port > 65535) errors.push('PORT must be a number from 1 to 65535');

  const databaseUrl = typeof raw.DATABASE_URL === 'string' ? raw.DATABASE_URL : '';
  if (!/^postgres(ql)?:\/\//.test(databaseUrl)) errors.push('DATABASE_URL must be a postgresql:// connection string');

  const origins = (typeof raw.CORS_ORIGINS === 'string' ? raw.CORS_ORIGINS : '')
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);
  if (origins.some((origin) => !/^https?:\/\/[^/*\s]+$/.test(origin))) {
    errors.push('CORS_ORIGINS must be a comma-separated list such as https://app.example.com');
  }

  const jwtSecret = typeof raw.JWT_SECRET === 'string' ? raw.JWT_SECRET : '';
  if (jwtSecret.length < 32) errors.push('JWT_SECRET must be a random value of at least 32 characters');

  const cookieDomain = typeof raw.COOKIE_DOMAIN === 'string' && raw.COOKIE_DOMAIN ? raw.COOKIE_DOMAIN : undefined;

  if (errors.length) throw new Error(`Invalid environment:\n- ${errors.join('\n- ')}`);
  return {
    NODE_ENV: nodeEnv, PORT: port, DATABASE_URL: databaseUrl, CORS_ORIGINS: origins,
    JWT_SECRET: jwtSecret,
    COOKIE_DOMAIN: cookieDomain,
  };
}
