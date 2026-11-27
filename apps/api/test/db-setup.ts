import { execFileSync } from 'node:child_process';
import type { TestProject } from 'vitest/node';

/** Creates the test database if needed and applies every migration to it. */
export default function setup(project: TestProject) {
  const url = project.config.env.DATABASE_URL as string;
  if (!new URL(url).pathname.endsWith('_test')) {
    throw new Error('Refusing to run: the test database name must end in "_test"');
  }
  execFileSync('npx', ['prisma', 'migrate', 'deploy'], {
    env: { ...process.env, DATABASE_URL: url, CHECKPOINT_DISABLE: '1' },
    stdio: 'inherit',
  });
}
