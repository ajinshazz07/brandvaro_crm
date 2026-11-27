import type { INestApplication } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

describe('Health (e2e)', () => {
  let app: INestApplication;
  let databaseUp = true;

  beforeAll(async () => {
    process.env.DATABASE_URL ??= 'postgresql://test:test@localhost:5432/test';
    // The database is stubbed so these tests run without a PostgreSQL server.
    const moduleRef = await Test.createTestingModule({ imports: [AppModule] })
      .overrideProvider(DatabaseService)
      .useValue({ isReachable: async () => databaseUp })
      .compile();
    app = moduleRef.createNestApplication();
    configureApp(app);
    await app.init();
  });

  afterAll(async () => {
    await app.close();
  });

  it('reports the process is running', () =>
    request(app.getHttpServer()).get('/api/health').expect(200, { status: 'ok' }));

  it('does not advertise the server software', async () => {
    const res = await request(app.getHttpServer()).get('/api/health');
    expect(res.headers['x-powered-by']).toBeUndefined();
  });

  it('is ready when the database is up', () => {
    databaseUp = true;
    return request(app.getHttpServer()).get('/api/health/ready').expect(200, { status: 'ok', database: 'up' });
  });

  it('returns 503 when the database is down', () => {
    databaseUp = false;
    return request(app.getHttpServer()).get('/api/health/ready').expect(503, { status: 'error', database: 'down' });
  });
});
