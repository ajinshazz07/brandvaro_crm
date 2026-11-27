// Shared by the command-line tools: a database connection from apps/api/.env.
import { existsSync } from 'node:fs';
import { PrismaPg } from '@prisma/adapter-pg';
import { PrismaClient } from '../generated/prisma/client.js';

export function openDatabase() {
  if (existsSync('.env')) process.loadEnvFile('.env');
  return new PrismaClient({ adapter: new PrismaPg({ connectionString: process.env.DATABASE_URL }) });
}

export function fail(message: string): never {
  console.error(message);
  process.exit(1);
}
