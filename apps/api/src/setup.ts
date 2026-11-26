import type { INestApplication } from '@nestjs/common';

/** Shared by main.ts and the end-to-end tests so both run the same app. */
export function configureApp(app: INestApplication) {
  app.setGlobalPrefix('api');
  app.enableShutdownHooks();
}
