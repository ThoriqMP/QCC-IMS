import { Hono } from 'hono';
import { z } from 'zod';
import { getEnv } from '../config/env.js';
import { getSql } from '../db/client.js';
import { AppError } from '../lib/errors.js';
import { ok } from '../lib/response.js';
import { resolveApkDownloadUrl } from '../lib/supabase.js';
import { parseQuery } from '../middleware/validate.js';

export const healthRoutes = new Hono();

healthRoutes.get('/health', async (c) => {
  const sql = getSql();
  await sql`SELECT 1 AS ok`;
  return ok(c, { status: 'ok', database: 'connected' });
});

const AppVersionQuerySchema = z.object({
  platform: z.enum(['android']).default('android'),
});

interface AppVersionRow {
  platform: string;
  version_name: string;
  version_code: number;
  min_version_code: number;
  download_url: string;
  release_notes: string | null;
}

healthRoutes.get('/app/version', async (c) => {
  const query = parseQuery(c, AppVersionQuerySchema);
  const sql = getSql();
  const rows = await sql<AppVersionRow[]>`
    SELECT platform, version_name, version_code, min_version_code, download_url, release_notes
    FROM public.app_versions
    WHERE platform = ${query.platform}
      AND is_active = true
    LIMIT 1
  `;

  const row = rows[0];
  if (!row) {
    throw new AppError(
      'NOT_FOUND',
      'Informasi versi aplikasi aktif belum tersedia.',
      404,
    );
  }

  const resolvedDownloadUrl = await resolveApkDownloadUrl(row.download_url);

  return ok(c, {
    platform: row.platform,
    version_name: row.version_name,
    version_code: row.version_code,
    min_version_code: row.min_version_code,
    download_url: resolvedDownloadUrl,
    release_notes: row.release_notes,
    features: {
      legacy_raw_fg: getEnv().ENABLE_LEGACY_RAW_FG,
    },
  });
});

healthRoutes.get('/app/config', (c) => {
  return ok(c, {
    features: {
      legacy_raw_fg: getEnv().ENABLE_LEGACY_RAW_FG,
    },
  });
});
