import { defineConfig } from 'vitest/config';

export default defineConfig({
  resolve: { tsconfigPaths: true },
  test: {
    globals: true,
    root: './',
    include: ['**/*.e2e-spec.ts'],
    // Needed before AppModule is imported, which is when the environment is validated.
    // A clean checkout has no .env file. The database itself is stubbed.
    env: { NODE_ENV: 'test', JWT_SECRET: 'test-only-secret-that-is-long-enough', DATABASE_URL: 'postgresql://test:test@localhost:5432/test' },
  },
});
