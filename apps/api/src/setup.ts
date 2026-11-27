import { type INestApplication, ValidationPipe } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import cookieParser from 'cookie-parser';
import helmet from 'helmet';
import { originCheck } from './common/origin-check.js';
import { ErrorFilter } from './common/error.filter.js';
import { requestLog } from './common/request-log.js';
import type { Env } from './config/env.js';

/** Shared by main.ts and the end-to-end tests so both run the same app. */
export function configureApp(app: INestApplication) {
  // First, so that rejected requests are logged and numbered too.
  app.use(requestLog);
  // Security headers. Also removes X-Powered-By.
  app.use(helmet());

  // Browsers on other origins are refused unless listed in CORS_ORIGINS.
  const origins = app.get<ConfigService<Env, true>>(ConfigService).get('CORS_ORIGINS', { infer: true });
  if (origins.length) app.enableCors({ origin: origins, credentials: true });

  app.use(originCheck(origins));
  app.use(cookieParser());

  // Request bodies and queries must match their DTO class exactly.
  app.useGlobalPipes(new ValidationPipe({ whitelist: true, forbidNonWhitelisted: true, transform: true }));
  app.useGlobalFilters(new ErrorFilter());
  app.setGlobalPrefix('api');
  app.enableShutdownHooks();
}
