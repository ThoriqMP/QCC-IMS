import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { secureHeaders } from 'hono/secure-headers';
import { getEnv } from './config/env.js';
import { AppError, mapPostgresError } from './lib/errors.js';
import { fail } from './lib/response.js';
import { requireFeatureFlag } from './middleware/feature-flag.js';
import { createRateLimiter } from './middleware/rate-limit.js';
import { authRoutes } from './routes/auth.js';
import { batchRoutes } from './routes/batches.js';
import { dashboardRoutes } from './routes/dashboard.js';
import { deliveryNoteRoutes } from './routes/delivery-notes.js';
import { deviceRoutes } from './routes/devices.js';
import { defectCategoryRoutes, fgPartRoutes } from './routes/fg-parts.js';
import { healthRoutes } from './routes/health.js';
import { itemRoutes } from './routes/items.js';
import { landingRoutes } from './routes/landing.js';
import { notificationRoutes } from './routes/notifications.js';
import { qaLabelRoutes } from './routes/qa-labels.js';
import { qcInspectionRoutes } from './routes/qc-inspections.js';
import { reportRoutes } from './routes/reports.js';
import { scanRoutes } from './routes/scan.js';
import { stockRoutes } from './routes/stock.js';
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

  // Guard modul dormant v1.0.0 (Raw-to-FG) di balik ENABLE_LEGACY_RAW_FG=false
  const legacyGuard = requireFeatureFlag('ENABLE_LEGACY_RAW_FG');
  app.use('/api/items/*', legacyGuard);
  app.use('/api/items', legacyGuard);
  app.use('/api/batches/*', legacyGuard);
  app.use('/api/batches', legacyGuard);
  app.use('/api/scan/*', legacyGuard);
  app.use('/api/scan', legacyGuard);

  // Mount routes v2.0 (Aktif: QC Finish Good, QA Labeling, Surat Jalan & Buku Stok Harian)
  app.route('/', landingRoutes);
  app.route('/api', healthRoutes);
  app.route('/api/auth', authRoutes);
  app.route('/api/users', userRoutes);
  app.route('/api/storage', storageRoutes);
  app.route('/api/devices', deviceRoutes);
  app.route('/api/notifications', notificationRoutes);
  app.route('/api/sync', syncRoutes);
  app.route('/api/fg-parts', fgPartRoutes);
  app.route('/api/defect-categories', defectCategoryRoutes);
  app.route('/api/stock', stockRoutes);
  app.route('/api/qc-inspections', qcInspectionRoutes);
  app.route('/api/qa-labels', qaLabelRoutes);
  app.route('/api/delivery-notes', deliveryNoteRoutes);

  // Mount routes dormant v1.0.0 (tetap utuh di balik ENABLE_LEGACY_RAW_FG=false)
  app.route('/api/items', itemRoutes);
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
