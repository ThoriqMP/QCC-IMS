import { Hono } from 'hono';
import { getSql } from '../db/client.js';
import { ok } from '../lib/response.js';
import { requireAuth } from '../middleware/auth.js';
import type { AppVariables } from '../types/domain.js';

export const syncRoutes = new Hono<{ Variables: AppVariables }>();

syncRoutes.use('*', requireAuth);

interface SyncVersionRow {
  batches_version: string;
  items_version: string;
  users_version: string;
  server_time: string;
}

/**
 * GET /api/sync/version
 * Endpoint sangat ringan untuk mengecek apakah ada perubahan data terbaru
 * (batch/log/item/user) yang di-post oleh pengguna lain, tanpa menarik payload besar.
 */
syncRoutes.get('/version', async (c) => {
  const sql = getSql();
  const rows = await sql<SyncVersionRow[]>`
    SELECT
      CONCAT(
        COALESCE(TO_CHAR((SELECT MAX(updated_at) FROM public.job_batches), 'YYYYMMDDHH24MISSUS'), '0'),
        ':',
        COALESCE((SELECT COUNT(*)::text FROM public.job_batches), '0'),
        ':',
        COALESCE((SELECT COUNT(*)::text FROM public.movement_logs), '0')
      ) AS batches_version,
      CONCAT(
        COALESCE(TO_CHAR((SELECT MAX(updated_at) FROM public.items), 'YYYYMMDDHH24MISSUS'), '0'),
        ':',
        COALESCE((SELECT COUNT(*)::text FROM public.items), '0')
      ) AS items_version,
      CONCAT(
        COALESCE(TO_CHAR((SELECT MAX(updated_at) FROM public.users), 'YYYYMMDDHH24MISSUS'), '0'),
        ':',
        COALESCE((SELECT COUNT(*)::text FROM public.users), '0')
      ) AS users_version,
      NOW()::text AS server_time
  `;

  const row = rows[0]!;
  c.header('Cache-Control', 'no-store');
  return ok(c, row);
});
