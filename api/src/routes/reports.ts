import { Hono } from 'hono';
import { z } from 'zod';
import { getSql } from '../db/client.js';
import { round2 } from '../lib/material-balance.js';
import {
  buildQccPdfReport,
  buildQccXlsxReport,
  type ReportDiscrepancyLog,
} from '../lib/report-export.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { parseQuery } from '../middleware/validate.js';
import type { AppVariables, BatchSummaryRow } from '../types/domain.js';

export const reportRoutes = new Hono<{ Variables: AppVariables }>();

reportRoutes.use('*', requireAuth, requireRole('leader'));

const ExportQuerySchema = z.object({
  format: z.enum(['xlsx', 'pdf']),
  from: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
  to: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
  status: z
    .enum([
      'REQUESTED',
      'DIKIRIM',
      'DITERIMA',
      'SELESAI_PROSES',
      'DIKIRIM_BALIK',
      'CLOSED',
    ])
    .optional(),
});

reportRoutes.get('/export', async (c) => {
  const query = parseQuery(c, ExportQuerySchema);
  const now = new Date();
  const toStr = query.to ?? now.toISOString().slice(0, 10);
  const fromStr =
    query.from ??
    new Date(now.getTime() - 30 * 86400 * 1000).toISOString().slice(0, 10);
  const fromTs = `${fromStr}T00:00:00+07:00`;
  const toTs = `${toStr}T23:59:59.999+07:00`;

  const sql = getSql();
  const batches = await sql<BatchSummaryRow[]>`
    SELECT *
    FROM public.v_qcc_batch_summary
    WHERE sent_at >= ${fromTs}::timestamptz
      AND sent_at <= ${toTs}::timestamptz
      AND (${query.status ?? null}::varchar IS NULL OR status = ${query.status ?? null})
    ORDER BY sent_at DESC
  `;

  let overdueCount = 0;
  let openDiscrepancyCount = 0;
  let everDiscrepancyCount = 0;
  const leadTimes: number[] = [];
  const validYields: number[] = [];

  for (const b of batches) {
    if (b.is_overdue) overdueCount += 1;
    if (b.discrepancy_status === 'OPEN') openDiscrepancyCount += 1;
    if (b.discrepancy_status !== 'NONE') everDiscrepancyCount += 1;
    if (b.lead_time_jam !== null) leadTimes.push(Number(b.lead_time_jam));
    if (b.discrepancy_status !== 'OPEN' && b.yield_pct !== null) {
      validYields.push(Number(b.yield_pct));
    }
  }

  const kpi = {
    from: fromStr,
    to: toStr,
    totalBatches: batches.length,
    overdueCount,
    openDiscrepancyCount,
    avgLeadTimeJam:
      leadTimes.length > 0
        ? round2(leadTimes.reduce((a, b) => a + b, 0) / leadTimes.length)
        : null,
    avgYieldPct:
      validYields.length > 0
        ? round2(validYields.reduce((a, b) => a + b, 0) / validYields.length)
        : null,
    discrepancyRatePct:
      batches.length > 0
        ? round2((everDiscrepancyCount / batches.length) * 100)
        : 0,
  };

  if (query.format === 'xlsx') {
    const logs = await sql<ReportDiscrepancyLog[]>`
      SELECT
        jb.batch_no,
        ml.tahap,
        ml.waktu_scan,
        u.name AS actor_name,
        ap.name AS approver_name,
        ml.catatan
      FROM public.movement_logs ml
      JOIN public.job_batches jb ON jb.id = ml.batch_id
      JOIN public.users u ON u.id = ml.user_id
      LEFT JOIN public.users ap ON ap.id = ml.approved_by
      WHERE jb.sent_at >= ${fromTs}::timestamptz
        AND jb.sent_at <= ${toTs}::timestamptz
        AND ml.tahap IN ('FLAG_SELISIH', 'APPROVAL_KOREKSI')
      ORDER BY ml.waktu_scan DESC
    `;

    const buffer = await buildQccXlsxReport(kpi, batches, logs);
    return new Response(new Uint8Array(buffer), {
      status: 200,
      headers: {
        'Content-Type':
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'Content-Disposition': `attachment; filename="laporan-qcc-${toStr}.xlsx"`,
      },
    });
  }

  const buffer = await buildQccPdfReport(kpi, batches);
  return new Response(new Uint8Array(buffer), {
    status: 200,
    headers: {
      'Content-Type': 'application/pdf',
      'Content-Disposition': `attachment; filename="laporan-qcc-${toStr}.pdf"`,
    },
  });
});
