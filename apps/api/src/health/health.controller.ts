import { Controller, Get, ServiceUnavailableException } from '@nestjs/common';
import { SkipThrottle } from '@nestjs/throttler';
import { DatabaseService } from '../database/database.service.js';

@SkipThrottle()
@Controller('health')
export class HealthController {
  constructor(private readonly database: DatabaseService) {}

  /** Is the process running? */
  @Get()
  live() {
    return { status: 'ok' };
  }

  /** Can it serve requests? Fails with 503 when the database is down. */
  @Get('ready')
  async ready() {
    if (!(await this.database.isReachable())) {
      throw new ServiceUnavailableException({ status: 'error', database: 'down' });
    }
    return { status: 'ok', database: 'up' };
  }
}
