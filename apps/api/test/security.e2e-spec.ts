import { Body, Controller, Get, type INestApplication, Post } from '@nestjs/common';
import { Test } from '@nestjs/testing';
import { IsString } from 'class-validator';
import request from 'supertest';
import { AppModule } from '../src/app.module.js';
import { Public } from '../src/auth/decorators.js';
import { DatabaseService } from '../src/database/database.service.js';
import { configureApp } from '../src/setup.js';

class EchoDto {
  @IsString()
  name: string;
}

/** Exists only in this test, to exercise the shared request handling. */
@Public()
@Controller('probe')
class ProbeController {
  @Post()
  echo(@Body() body: EchoDto) {
    return body;
  }

  @Get('crash')
  crash() {
    throw new Error('secret detail: postgresql://user:password@host');
  }
}

describe('Request handling (e2e)', () => {
  let app: INestApplication;
  const http = () => request(app.getHttpServer());

  // A new app per test, so one test's requests do not count against another's limit.
  beforeEach(async () => {
    const moduleRef = await Test.createTestingModule({ imports: [AppModule], controllers: [ProbeController] })
      .overrideProvider(DatabaseService)
      .useValue({ isReachable: async () => true })
      .compile();
    app = moduleRef.createNestApplication({ logger: false });
    configureApp(app);
    await app.init();
  });

  afterEach(() => app.close());

  it('accepts a body that matches its DTO', async () => {
    await http().post('/api/probe').send({ name: 'Asha' }).expect(201, { name: 'Asha' });
  });

  it('rejects wrong types and unknown fields', async () => {
    await http().post('/api/probe').send({ name: 1 }).expect(400);
    const res = await http().post('/api/probe').send({ name: 'A', role: 'SUPER_ADMIN' }).expect(400);
    expect(res.body.message).toContain('property role should not exist');
  });

  it('rejects invalid JSON and oversized bodies', async () => {
    const bad = await http().post('/api/probe').set('content-type', 'application/json').send('{').expect(400);
    expect(bad.body.requestId).toBe(bad.headers['x-request-id']);
    await http().post('/api/probe').send({ name: 'x'.repeat(200_000) }).expect(413);
  });

  it('hides the detail of unexpected errors', async () => {
    const res = await http().get('/api/probe/crash').expect(500);
    expect(res.text).not.toContain('secret');
    expect(res.body).toEqual({
      statusCode: 500,
      message: 'Something went wrong. Quote the request ID when reporting it.',
      requestId: res.headers['x-request-id'],
    });
  });

  it('uses the same error shape for unknown addresses', async () => {
    const res = await http().get('/api/nope').expect(404);
    expect(res.body).toMatchObject({ statusCode: 404, requestId: expect.any(String) });
  });

  it('sends security headers and allows no other origin', async () => {
    const res = await http().get('/api/health').set('origin', 'https://other.example');
    expect(res.headers['x-content-type-options']).toBe('nosniff');
    expect(res.headers['strict-transport-security']).toBeDefined();
    expect(res.headers['access-control-allow-origin']).toBeUndefined();
  });

  it('limits repeated requests but never the health checks', async () => {
    for (let i = 0; i < 100; i++) await http().post('/api/probe').send({ name: 'a' }).expect(201);
    await http().post('/api/probe').send({ name: 'a' }).expect(429);
    for (let i = 0; i < 105; i++) await http().get('/api/health').expect(200);
  });
});
