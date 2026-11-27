export type Env = {
  NODE_ENV: 'development' | 'test' | 'staging' | 'production';
  PORT: number;
  DATABASE_URL: string;
  CORS_ORIGINS: string[];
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

  const origins = String(raw.CORS_ORIGINS ?? '')
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean);
  if (origins.some((origin) => !/^https?:\/\/[^/*\s]+$/.test(origin))) {
    errors.push('CORS_ORIGINS must be a comma-separated list such as https://app.example.com');
  }

  if (errors.length) throw new Error(`Invalid environment:\n- ${errors.join('\n- ')}`);
  return { NODE_ENV: nodeEnv, PORT: port, DATABASE_URL: databaseUrl, CORS_ORIGINS: origins };
}
