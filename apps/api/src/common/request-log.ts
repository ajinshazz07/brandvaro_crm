import { Logger } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import type { NextFunction, Request, Response } from 'express';

const logger = new Logger('HTTP');

/**
 * Gives each request an ID and logs one line when it finishes. Query strings,
 * headers and bodies are left out: they can hold tokens and personal data.
 */
export function requestLog(req: Request, res: Response, next: NextFunction) {
  // Always generated here, so a caller cannot write into the logs through it.
  const id = randomUUID();
  const started = Date.now();
  const path = req.originalUrl.split('?')[0];
  res.setHeader('x-request-id', id);
  res.on('close', () => {
    logger.log(`${req.method} ${path} ${res.statusCode} ${Date.now() - started}ms ${id}`);
  });
  next();
}
