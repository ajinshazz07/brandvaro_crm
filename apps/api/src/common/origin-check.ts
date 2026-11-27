import type { NextFunction, Request, Response } from 'express';

/**
 * Sign-in is by cookie, so a change requested by a page on an unlisted origin is
 * refused. Browsers always send Origin on such requests; servers and tools do not.
 */
export function originCheck(allowed: string[]) {
  return (req: Request, res: Response, next: NextFunction) => {
    const { origin } = req.headers;
    if (!origin || ['GET', 'HEAD', 'OPTIONS'].includes(req.method) || allowed.includes(origin)) return next();
    res.status(403).json({ statusCode: 403, message: 'Origin not allowed', requestId: res.getHeader('x-request-id') });
  };
}
