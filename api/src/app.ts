import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { secureHeaders } from 'hono/secure-headers';
import { getEnv } from './config/env.js';
import { AppError, mapPostgresError } from './lib/errors.js';
import { fail } from './lib/response.js';
import { createRateLimiter } from './middleware/rate-limit.js';
import { authRoutes } from './routes/auth.js';
import { batchRoutes } from './routes/batches.js';
import { dashboardRoutes } from './routes/dashboard.js';
import { healthRoutes } from './routes/health.js';
import { itemRoutes } from './routes/items.js';
import { landingRoutes } from './routes/landing.js';
import { reportRoutes } from './routes/reports.js';
import { scanRoutes } from './routes/scan.js';
import { storageRoutes } from './routes/storage.js';
import { syncRoutes } from './routes/sync.js';
import { userRoutes } from './routes/users.js';

export function createApp() {
  const app = new Hono();

  app.use('*', secureHeaders());

  app.use('*', async (c, next) => {
    const allowedRaw = getEnv().CORS_ALLOWED_ORIGINS;
    const origins = allowedRaw
      .split(',')
      .map((s) => s.trim())
      .filter(Boolean);

    const corsMiddleware = cors({
      origin: (origin) => {
        if (!origin) return '';
        if (origins.includes('*') || origins.includes(origin)) {
          return origin;
        }
        return '';
      },
      allowMethods: ['GET', 'POST', 'PATCH', 'OPTIONS'],
      allowHeaders: ['Content-Type', 'Authorization', 'Idempotency-Key'],
      exposeHeaders: ['Idempotency-Replayed', 'Content-Disposition'],
      maxAge: 600,
    });
    return corsMiddleware(c, next);
  });

  app.use('/api/*', async (c, next) => {
    const env = getEnv();
    const limiter = createRateLimiter({
      name: 'global-api',
      windowMs: env.RATE_LIMIT_WINDOW_MS,
      maxRequests: env.RATE_LIMIT_MAX_REQUESTS,
    });
    return limiter(c, next);
  });

  // Mount routes
  app.route('/', landingRoutes);
  app.route('/api', healthRoutes);
  app.route('/api/auth', authRoutes);
  app.route('/api/users', userRoutes);
  app.route('/api/items', itemRoutes);
  app.route('/api/storage', storageRoutes);
  app.route('/api/sync', syncRoutes);
  app.route('/api/scan', scanRoutes);
  app.route('/api/batches', batchRoutes);
  app.route('/api/dashboard', dashboardRoutes);
  app.route('/api/reports', reportRoutes);

  app.notFound((c) =>
    fail(c, 'NOT_FOUND', 'Endpoint tidak ditemukan.', 404),
  );

  app.onError((err, c) => {
    if (err instanceof AppError) {
      return fail(c, err.code, err.message, err.status, err.details);
    }

    const mapped = mapPostgresError(err);
    if (mapped) {
      return fail(c, mapped.code, mapped.message, mapped.status, mapped.details);
    }

    if (process.env.NODE_ENV !== 'test') {
      console.error('[API Unhandled Error]', err);
    }
    return fail(
      c,
      'INTERNAL_ERROR',
      'Terjadi kesalahan internal pada server.',
      500,
    );
  });

  return app;
}

export const app = createApp();
