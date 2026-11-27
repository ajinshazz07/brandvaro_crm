import { existsSync } from 'node:fs';
import { defineConfig } from 'prisma/config';

// Prisma does not read .env itself. Variables already set take priority.
if (existsSync('.env')) process.loadEnvFile('.env');

export default defineConfig({
  schema: 'prisma/schema.prisma',
  migrations: { path: 'prisma/migrations' },
  // Left empty for `prisma generate`, which needs no database.
  datasource: { url: process.env.DATABASE_URL ?? '' },
});
