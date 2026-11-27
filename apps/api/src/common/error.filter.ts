import { type ArgumentsHost, Catch, type ExceptionFilter, HttpException, Logger } from '@nestjs/common';
import type { Response } from 'express';
import { STATUS_CODES } from 'node:http';

/**
 * Every error leaves the API as `{ statusCode, message, requestId }`. Anything
 * unexpected becomes a plain 500; the detail goes only to the server log.
 */
@Catch()
export class ErrorFilter implements ExceptionFilter {
  private readonly logger = new Logger('Error');

  catch(error: unknown, host: ArgumentsHost) {
    const res = host.switchToHttp().getResponse<Response>();
    // Set by requestLog.
    const requestId = res.getHeader('x-request-id') as string | undefined;
    const statusCode = statusOf(error);

    let body: object = { message: STATUS_CODES[statusCode] };
    if (error instanceof HttpException) {
      const response = error.getResponse();
      body = typeof response === 'string' ? { message: response } : response;
    }

    if (statusCode >= 500 && !(error instanceof HttpException)) {
      this.logger.error(`${requestId} ${describe(error)}`);
      body = { message: 'Something went wrong. Quote the request ID when reporting it.' };
    }

    res.status(statusCode).json({ ...body, statusCode, requestId });
  }
}

function statusOf(error: unknown): number {
  if (error instanceof HttpException) return error.getStatus();
  // Errors from the body parser, such as invalid JSON or a body that is too large.
  const { status, expose } = (error ?? {}) as { status?: unknown; expose?: unknown };
  return expose === true && typeof status === 'number' && status >= 400 && status < 500 ? status : 500;
}

function describe(error: unknown): string {
  if (!(error instanceof Error)) return 'A value that is not an Error was thrown';
  // Prisma messages can quote the query's values, so only the code and location are logged.
  if (error.name.startsWith('PrismaClient')) {
    const code = (error as Error & { code?: string }).code ?? '';
    const frames = (error.stack ?? '').split('\n').filter((line) => /^\s+at /.test(line));
    return [`${error.name} ${code}`, ...frames].join('\n');
  }
  return error.stack ?? error.message;
}
