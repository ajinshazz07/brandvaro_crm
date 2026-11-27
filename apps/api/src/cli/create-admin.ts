// Creates the first super admin: npm run create-admin -- <email> "<name>"
// The password is asked for, or read from ADMIN_PASSWORD. It is never an argument,
// because arguments are kept in shell history.
import { existsSync } from 'node:fs';
import { createInterface } from 'node:readline/promises';
import { PrismaPg } from '@prisma/adapter-pg';
import { hashPassword, MIN_PASSWORD_LENGTH } from '../auth/password.js';
import { PrismaClient } from '../generated/prisma/client.js';

if (existsSync('.env')) process.loadEnvFile('.env');

function fail(message: string): never {
  console.error(message);
  process.exit(1);
}

async function askHidden(question: string) {
  if (!process.stdin.isTTY) fail('Set ADMIN_PASSWORD, or run this in a terminal.');
  const prompt = createInterface({ input: process.stdin, output: process.stdout, terminal: true });
  const answer = prompt.question(question);
  // Hide what is typed.
  (prompt as unknown as { _writeToOutput: () => void })._writeToOutput = () => {};
  const value = await answer;
  prompt.close();
  process.stdout.write('\n');
  return value;
}

const [email = '', name = ''] = process.argv.slice(2);
if (!/^[^\s@]+@[^\s@]+$/.test(email) || !name.trim()) fail('Usage: npm run create-admin -- <email> "<name>"');
const password = process.env.ADMIN_PASSWORD ?? (await askHidden(`Password (${MIN_PASSWORD_LENGTH}+ characters): `));
if (password.length < MIN_PASSWORD_LENGTH) fail(`The password needs at least ${MIN_PASSWORD_LENGTH} characters.`);

const db = new PrismaClient({ adapter: new PrismaPg({ connectionString: process.env.DATABASE_URL }) });
try {
  const address = email.toLowerCase();
  if (await db.user.findUnique({ where: { email: address } })) fail(`${address} already exists. Nothing was changed.`);
  await db.user.create({
    data: { email: address, name: name.trim(), role: 'SUPER_ADMIN', passwordHash: await hashPassword(password) },
  });
  console.log(`Super admin created: ${address}`);
} finally {
  await db.$disconnect();
}
