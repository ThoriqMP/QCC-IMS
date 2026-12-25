import { createMiddleware } from 'hono/factory';
import { getEnv } from '../config/env.js';
import { AppError } from '../lib/errors.js';

export type FeatureFlagName = 'ENABLE_LEGACY_RAW_FG';

/**
 * Middleware penjaga Hidden / Dormant Feature (PRD v2.0 Bagian 4.2).
 * Saat flag bernilai `false`, mengembalikan HTTP 404 FEATURE_DISABLED
 * sehingga route legacy v1.0.0 tetap tersimpan utuh namun tidak dapat dieksekusi.
 */
export function requireFeatureFlag(flag: FeatureFlagName) {
  return createMiddleware(async (_c, next) => {
    const enabled = getEnv()[flag];
    if (!enabled) {
      throw new AppError(
        'FEATURE_DISABLED',
        'Fitur ini sedang tidak aktif pada konfigurasi sistem saat ini.',
        404,
      );
    }
    await next();
  });
}
