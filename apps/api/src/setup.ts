import type { INestApplication } from '@nestjs/common';

/** Shared by main.ts and the end-to-end tests so both run the same app. */
export function configureApp(app: INestApplication) {
  // Don't advertise the server software.
  (app.getHttpAdapter().getInstance() as { disable(name: string): void }).disable('x-powered-by');
  app.setGlobalPrefix('api');
  app.enableShutdownHooks();
}
