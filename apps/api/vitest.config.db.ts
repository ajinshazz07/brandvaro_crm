import { defineConfig } from 'vitest/config';

// Tests against a real PostgreSQL. Everything in this database is deleted, so
// test/db-setup.ts refuses any database whose name does not end in "_test".
const url = process.env.TEST_DATABASE_URL ?? 'postgresql://crm:crm_local_only@127.0.0.1:5433/crm_test';

export default defineConfig({
  test: {
    globals: true,
    root: './',
    include: ['test/**/*.db-spec.ts'],
    globalSetup: ['test/db-setup.ts'],
    fileParallelism: false,
    env: {
      NODE_ENV: 'test',
      DATABASE_URL: url,
      JWT_SECRET: 'test-only-secret-that-is-long-enough',
      CORS_ORIGINS: 'http://console.test',
    },
  },
});
