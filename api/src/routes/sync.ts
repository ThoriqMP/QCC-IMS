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
  v2_stock_version: string;
  v2_sj_version: string;
  v2_parts_version: string;
  server_time: string;
}

/**
 * GET /api/sync/version
 * Endpoint sangat ringan untuk mendeteksi perubahan data terbaru dari pengguna lain
 * (mendukung v2.0 stock_ledger / delivery_notes / fg_parts sekaligus legacy v1.0.0).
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
      CONCAT(
        COALESCE(TO_CHAR((SELECT MAX(created_at) FROM public.stock_ledger), 'YYYYMMDDHH24MISSUS'), '0'),
        ':',
        COALESCE((SELECT COUNT(*)::text FROM public.stock_ledger), '0'),
        ':',
        COALESCE((SELECT COUNT(*)::text FROM public.qc_inspections), '0'),
        ':',
        COALESCE((SELECT COUNT(*)::text FROM public.qa_labels), '0')
      ) AS v2_stock_version,
      CONCAT(
        COALESCE(TO_CHAR((SELECT MAX(updated_at) FROM public.delivery_notes), 'YYYYMMDDHH24MISSUS'), '0'),
        ':',
        COALESCE((SELECT COUNT(*)::text FROM public.delivery_notes), '0')
      ) AS v2_sj_version,
      CONCAT(
        COALESCE(TO_CHAR((SELECT MAX(updated_at) FROM public.fg_parts), 'YYYYMMDDHH24MISSUS'), '0'),
        ':',
        COALESCE((SELECT COUNT(*)::text FROM public.fg_parts), '0')
      ) AS v2_parts_version,
      NOW()::text AS server_time
  `;

  const row = rows[0]!;
  c.header('Cache-Control', 'no-store');
  return ok(c, row);
});
