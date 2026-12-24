import { createMiddleware } from 'hono/factory';
import { AppError } from '../lib/errors.js';

interface Bucket {
  count: number;
  resetAt: number;
}

const stores = new Map<string, Map<string, Bucket>>();

export function createRateLimiter(options: {
  name: string;
  windowMs: number;
  maxRequests: number;
}) {
  let store = stores.get(options.name);
  if (!store) {
    store = new Map<string, Bucket>();
    stores.set(options.name, store);
  }

  return createMiddleware(async (c, next) => {
    const ip =
      c.req.header('x-forwarded-for')?.split(',')[0]?.trim() ||
      c.req.header('x-real-ip') ||
      'unknown';
    const now = Date.now();
    const existing = store.get(ip);

    if (!existing || existing.resetAt <= now) {
      store.set(ip, { count: 1, resetAt: now + options.windowMs });
    } else {
      existing.count += 1;
      if (existing.count > options.maxRequests) {
        const retryAfterSec = Math.max(
          1,
          Math.ceil((existing.resetAt - now) / 1000),
        );
        c.header('Retry-After', String(retryAfterSec));
        throw new AppError(
          'RATE_LIMITED',
          'Terlalu banyak permintaan. Tunggu sebentar lalu coba lagi.',
          429,
        );
      }
    }

    await next();
  });
}

export function resetRateLimiters(): void {
  for (const store of stores.values()) {
    store.clear();
  }
}
