import { Injectable, Logger, type OnApplicationShutdown } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { PrismaPg } from '@prisma/adapter-pg';
import type { Env } from '../config/env.js';
import { PrismaClient } from '../generated/prisma/client.js';

/**
 * The Prisma client for the whole API. Use `$transaction` when several writes
 * must succeed or fail together. Never build raw SQL from user input.
 */
@Injectable()
export class DatabaseService extends PrismaClient implements OnApplicationShutdown {
  private readonly logger = new Logger(DatabaseService.name);

  constructor(config: ConfigService<Env, true>) {
    super({
      adapter: new PrismaPg({
        connectionString: config.get('DATABASE_URL', { infer: true }),
        connectionTimeoutMillis: 3000,
        statement_timeout: 10_000,
        max: 10,
      }),
    });
  }

  async isReachable(): Promise<boolean> {
    try {
      await this.$queryRaw`SELECT 1`;
      return true;
    } catch (err) {
      this.logger.warn(`Database unreachable: ${(err as Error).message}`);
      return false;
    }
  }

  async onApplicationShutdown() {
    await this.$disconnect();
  }
}
