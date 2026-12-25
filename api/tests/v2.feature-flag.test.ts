import { beforeEach, describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import { resetEnvCache } from '../src/config/env.js';
import { resetRateLimiters } from '../src/middleware/rate-limit.js';
import { normalizePartNo } from '../src/routes/fg-parts.js';

describe('QCC-IMS v2.0 — Feature Flag & Part Normalization', () => {
  const app = createApp();

  beforeEach(() => {
    process.env.NODE_ENV = 'test';
    process.env.DATABASE_URL = 'postgresql://user:pass@localhost:6543/postgres';
    process.env.SUPABASE_URL = 'https://example.supabase.co';
    process.env.SUPABASE_SERVICE_ROLE_KEY = 'test-service-role-key';
    process.env.SUPABASE_STORAGE_BUCKET = 'bukti-selisih';
    process.env.JWT_ACCESS_SECRET = 'test-access-secret-minimum-32-chars!!';
    process.env.JWT_REFRESH_SECRET = 'test-refresh-secret-minimum-32-chars!';
    process.env.ENABLE_LEGACY_RAW_FG = 'false';
    resetEnvCache();
    resetRateLimiters();
  });

  it('memblokir endpoint legacy v1.0.0 dengan 404 FEATURE_DISABLED saat ENABLE_LEGACY_RAW_FG=false', async () => {
    const resBatches = await app.request('/api/batches');
    expect(resBatches.status).toBe(404);
    const bodyBatches = (await resBatches.json()) as { error: { code: string } };
    expect(bodyBatches.error.code).toBe('FEATURE_DISABLED');

    const resItems = await app.request('/api/items');
    expect(resItems.status).toBe(404);
    const bodyItems = (await resItems.json()) as { error: { code: string } };
    expect(bodyItems.error.code).toBe('FEATURE_DISABLED');
  });

  it('mengekspos status feature flag legacy_raw_fg=false di /api/app/config', async () => {
    const res = await app.request('/api/app/config');
    expect(res.status).toBe(200);
    const body = (await res.json()) as {
      data: { features: { legacy_raw_fg: boolean } };
    };
    expect(body.data.features.legacy_raw_fg).toBe(false);
  });

  it('menormalisasi part_no dengan menghapus titik trailing dan spasi berlebih', () => {
    expect(normalizePartNo(' ae259924-0690. ')).toBe('AE259924-0690');
    expect(normalizePartNo('AE159111-0080...')).toBe('AE159111-0080');
  });
});
