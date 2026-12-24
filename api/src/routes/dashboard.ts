import { Hono } from 'hono';
import { z } from 'zod';
import { getSql } from '../db/client.js';
import { round2 } from '../lib/material-balance.js';
import { ok } from '../lib/response.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { parseQuery } from '../middleware/validate.js';
import type { AppVariables, BatchStatus } from '../types/domain.js';

export const dashboardRoutes = new Hono<{ Variables: AppVariables }>();

dashboardRoutes.use('*', requireAuth);

const DashboardQuerySchema = z.object({
  from: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
  to: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
});

function defaultDateRange(from?: string, to?: string) {
  const now = new Date();
  const toStr = to ?? now.toISOString().slice(0, 10);
  const fromDate = new Date(now.getTime() - 30 * 86400 * 1000);
  const fromStr = from ?? fromDate.toISOString().slice(0, 10);
  return {
    from: fromStr,
    to: toStr,
    fromTs: `${fromStr}T00:00:00+07:00`,
    toTs: `${toStr}T23:59:59.999+07:00`,
  };
}

interface DashboardRow {
  id: string;
  batch_no: string;
  status: BatchStatus;
  discrepancy_status: 'NONE' | 'OPEN' | 'RESOLVED';
  yield_pct: string | number | null;
  lead_time_jam: string | number | null;
  elapsed_jam: string | number;
  is_overdue: boolean;
  due_at: string | Date;
}

dashboardRoutes.get('/summary', async (c) => {
  const user = c.get('user');
  const query = parseQuery(c, DashboardQuerySchema);
  const range = defaultDateRange(query.from, query.to);
  const sql = getSql();

  const ownerFilter = user.role === 'pengirim' ? user.id : null;

  const rows = await sql<DashboardRow[]>`
    SELECT id, batch_no, status, discrepancy_status, yield_pct, lead_time_jam, elapsed_jam, is_overdue, due_at
    FROM public.v_qcc_batch_summary
    WHERE sent_at >= ${range.fromTs}::timestamptz
      AND sent_at <= ${range.toTs}::timestamptz
      AND (${ownerFilter}::uuid IS NULL OR created_by = ${ownerFilter})
    ORDER BY sent_at DESC
  `;

  const countsByStatus: Record<BatchStatus, number> = {
    REQUESTED: 0,
    DIKIRIM: 0,
    DITERIMA: 0,
    SELESAI_PROSES: 0,
    DIKIRIM_BALIK: 0,
    CLOSED: 0,
  };

  let overdueCount = 0;
  let openDiscrepancyCount = 0;
  let everDiscrepancyCount = 0;
  const leadTimes: number[] = [];
  const validYields: number[] = [];
  const overdueBatches: Array<{
    id: string;
    batch_no: string;
    status: BatchStatus;
    due_at: string | Date;
    elapsed_jam: number;
  }> = [];

  for (const r of rows) {
    countsByStatus[r.status] += 1;
    if (r.is_overdue) {
      overdueCount += 1;
      overdueBatches.push({
        id: r.id,
        batch_no: r.batch_no,
        status: r.status,
        due_at: r.due_at,
        elapsed_jam: Number(r.elapsed_jam),
      });
    }
    if (r.discrepancy_status === 'OPEN') {
      openDiscrepancyCount += 1;
    }
    if (r.discrepancy_status !== 'NONE') {
      everDiscrepancyCount += 1;
    }
    if (r.lead_time_jam !== null) {
      leadTimes.push(Number(r.lead_time_jam));
    }
    // WAJIB: kecualikan angka kandidat yang masih discrepancy_status = 'OPEN' dari KPI yield_pct
    if (r.discrepancy_status !== 'OPEN' && r.yield_pct !== null) {
      validYields.push(Number(r.yield_pct));
    }
  }

  const totalBatches = rows.length;
  const avgLeadTimeJam =
    leadTimes.length > 0
      ? round2(leadTimes.reduce((a, b) => a + b, 0) / leadTimes.length)
      : null;
  const avgYieldPct =
    validYields.length > 0
      ? round2(validYields.reduce((a, b) => a + b, 0) / validYields.length)
      : null;
  const discrepancyRatePct =
    totalBatches > 0 ? round2((everDiscrepancyCount / totalBatches) * 100) : 0;

  return ok(c, {
    periode: { from: range.from, to: range.to },
    counts_by_status: countsByStatus,
    total_batches: totalBatches,
    overdue_count: overdueCount,
    open_discrepancy_count: openDiscrepancyCount,
    avg_lead_time_jam: avgLeadTimeJam,
    avg_yield_pct: avgYieldPct,
    discrepancy_rate_pct: discrepancyRatePct,
    overdue_batches: overdueBatches,
  });
});

dashboardRoutes.get('/alerts', requireRole('leader'), async (c) => {
  const sql = getSql();
  const rows = await sql<
    { open_discrepancy_count: string; overdue_count: string }[]
  >`
    SELECT
      COUNT(*) FILTER (WHERE discrepancy_status = 'OPEN')::text AS open_discrepancy_count,
      COUNT(*) FILTER (WHERE is_overdue = true)::text AS overdue_count
    FROM public.v_qcc_batch_summary
  `;
  const row = rows[0];
  const openCount = Number(row?.open_discrepancy_count ?? '0');
  const overdueCount = Number(row?.overdue_count ?? '0');

  return ok(c, {
    open_discrepancy_count: openCount,
    overdue_count: overdueCount,
    total_badge: openCount + overdueCount,
  });
});
