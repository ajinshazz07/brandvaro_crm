import { Injectable, Logger, type OnApplicationShutdown } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import pg from 'pg';
import type { Env } from '../config/env.js';

/**
 * PostgreSQL connection pool. An ORM / migration tool is deliberately not chosen
 * yet: it depends on the review of the existing database schema (Week 1).
 */
@Injectable()
export class DatabaseService implements OnApplicationShutdown {
  private readonly logger = new Logger(DatabaseService.name);
  private readonly pool: pg.Pool;

  constructor(config: ConfigService<Env, true>) {
    this.pool = new pg.Pool({
      connectionString: config.get('DATABASE_URL', { infer: true }),
      connectionTimeoutMillis: 3000,
      max: 10,
    });
    // An idle connection dropping must not crash the process.
    this.pool.on('error', (err) => this.logger.error(`Database connection error: ${err.message}`));
  }

  /** Always pass user input through `params`, never by building the SQL string. */
  query<T extends pg.QueryResultRow>(sql: string, params?: unknown[]) {
    return this.pool.query<T>(sql, params);
  }

  async isReachable(): Promise<boolean> {
    try {
      await this.pool.query('SELECT 1');
      return true;
    } catch (err) {
      this.logger.warn(`Database unreachable: ${(err as Error).message || (err as { code?: string }).code}`);
      return false;
    }
  }

  async onApplicationShutdown() {
    await this.pool.end();
  }
}
