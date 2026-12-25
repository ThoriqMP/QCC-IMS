import ExcelJS from 'exceljs';
import { Hono } from 'hono';
import { z } from 'zod';
import { getSql } from '../db/client.js';
import { AppError } from '../lib/errors.js';
import { ok } from '../lib/response.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { parseQuery, parseUuidParam } from '../middleware/validate.js';
import type { AppVariables, DailyPartStockRow } from '../types/domain.js';

export const stockRoutes = new Hono<{ Variables: AppVariables }>();

stockRoutes.use('*', requireAuth);

const DailyStockQuerySchema = z.object({
  search: z.string().trim().optional(),
  only_with_stock: z
    .enum(['true', 'false'])
    .transform((v) => v === 'true')
    .optional(),
  has_pending: z
    .enum(['true', 'false'])
    .transform((v) => v === 'true')
    .optional(),
  low_ready: z
    .enum(['true', 'false'])
    .transform((v) => v === 'true')
    .optional(),
});

stockRoutes.get('/daily', async (c) => {
  const query = parseQuery(c, DailyStockQuerySchema);
  const sql = getSql();
  const searchPattern = query.search ? `%${query.search}%` : null;

  const rows = await sql<DailyPartStockRow[]>`
    SELECT *
    FROM public.v_daily_part_stock
    WHERE is_active = true
      AND (
        ${searchPattern}::text IS NULL
        OR part_no ILIKE ${searchPattern}
        OR part_name ILIKE ${searchPattern}
        OR COALESCE(internal_code, '') ILIKE ${searchPattern}
        OR COALESCE(display_alias, '') ILIKE ${searchPattern}
      )
      AND (${query.only_with_stock ?? false}::boolean = false OR sub_total_all_pcs > 0)
      AND (${query.has_pending ?? false}::boolean = false OR pending_pcs > 0)
      AND (${query.low_ready ?? false}::boolean = false OR balance_ready_3d_pcs < 0)
    ORDER BY sort_order ASC, part_name ASC
  `;

  const summary = rows.reduce(
    (acc, r) => {
      acc.before_pcs += Number(r.before_pcs);
      acc.after_cek_pcs += Number(r.after_cek_pcs);
      acc.total_pcs += Number(r.total_pcs);
      acc.total_box += Number(r.qty_box_otomatis);
      acc.pending_pcs += Number(r.pending_pcs);
      acc.ng_pcs += Number(r.ng_pcs);
      acc.hatsu_pcs += Number(r.hatsu_pcs);
      acc.grand_total_pcs += Number(r.sub_total_all_pcs);
      if (Number(r.balance_ready_3d_pcs) < 0) acc.deficit_ready_parts += 1;
      return acc;
    },
    {
      total_parts: rows.length,
      before_pcs: 0,
      after_cek_pcs: 0,
      total_pcs: 0,
      total_box: 0,
      pending_pcs: 0,
      ng_pcs: 0,
      hatsu_pcs: 0,
      grand_total_pcs: 0,
      deficit_ready_parts: 0,
    },
  );
  summary.total_box = Number(summary.total_box.toFixed(2));

  return ok(c, { summary, rows });
});

/**
 * GET /api/stock/parts/:id
 * Detail komprehensif 1 Part FG untuk halaman visualisasi Buku Stok Harian:
 * - Saldo 5 bucket + tanggal masuk/QC/keluar terakhir
 * - Riwayat pergerakan stok (`stock_ledger`) + foto bukti
 * - Riwayat Surat Jalan Masuk/Keluar part ini
 */
stockRoutes.get('/parts/:id', async (c) => {
  const partId = parseUuidParam(c, 'id');
  const sql = getSql();

  const [partRows, ledgerRows, sjRows] = await Promise.all([
    sql<DailyPartStockRow[]>`
      SELECT *
      FROM public.v_daily_part_stock
      WHERE part_id = ${partId}
      LIMIT 1
    `,
    sql`
      SELECT
        sl.id,
        sl.bucket,
        sl.qty_pcs_delta,
        sl.ref_type,
        sl.catatan,
        sl.foto_bukti,
        sl.foto_bukti_list,
        sl.created_at,
        u.name AS actor_name,
        ua.name AS approver_name
      FROM public.stock_ledger sl
      JOIN public.users u ON u.id = sl.user_id
      LEFT JOIN public.users ua ON ua.id = sl.approved_by
      WHERE sl.part_id = ${partId}
      ORDER BY sl.created_at DESC
      LIMIT 40
    `,
    sql`
      SELECT
        dn.id,
        dn.sj_no,
        dn.direction,
        dn.sj_date::text AS sj_date,
        dn.counterparty_name,
        dn.transporter_company,
        dn.vehicle_no,
        dn.driver_name,
        dni.qty_pcs,
        dni.qty_box::text AS qty_box
      FROM public.delivery_note_items dni
      JOIN public.delivery_notes dn ON dn.id = dni.delivery_note_id
      WHERE dni.part_id = ${partId}
      ORDER BY dn.sj_date DESC, dn.created_at DESC
      LIMIT 20
    `,
  ]);

  const part = partRows[0];
  if (!part) {
    throw new AppError('NOT_FOUND', 'Part FG tidak ditemukan.', 404);
  }

  return ok(c, {
    part,
    ledger: ledgerRows,
    delivery_notes: sjRows,
  });
});

stockRoutes.get('/dashboard', async (c) => {
  const sql = getSql();

  const [stockAggRows, paretoRows, openPendingRows, recentSjRows] =
    await Promise.all([
      sql<{
        total_parts: number;
        before_pcs: number;
        after_cek_pcs: number;
        total_pcs: number;
        total_box: string;
        pending_pcs: number;
        ng_pcs: number;
        hatsu_pcs: number;
        grand_total_pcs: number;
        deficit_ready_parts: number;
        parts_with_pending: number;
        parts_with_hatsu: number;
      }[]>`
        SELECT
          COUNT(*)::int AS total_parts,
          COALESCE(SUM(before_pcs), 0)::int AS before_pcs,
          COALESCE(SUM(after_cek_pcs), 0)::int AS after_cek_pcs,
          COALESCE(SUM(total_pcs), 0)::int AS total_pcs,
          ROUND(COALESCE(SUM(qty_box_otomatis), 0), 2)::text AS total_box,
          COALESCE(SUM(pending_pcs), 0)::int AS pending_pcs,
          COALESCE(SUM(ng_pcs), 0)::int AS ng_pcs,
          COALESCE(SUM(hatsu_pcs), 0)::int AS hatsu_pcs,
          COALESCE(SUM(sub_total_all_pcs), 0)::int AS grand_total_pcs,
          COUNT(*) FILTER (WHERE balance_ready_3d_pcs < 0)::int AS deficit_ready_parts,
          COUNT(*) FILTER (WHERE pending_pcs > 0)::int AS parts_with_pending,
          COUNT(*) FILTER (WHERE hatsu_pcs > 0)::int AS parts_with_hatsu
        FROM public.v_daily_part_stock
        WHERE is_active = true
      `,
      sql<{ defect_name: string; total_ng_pcs: number; count_cases: number }[]>`
        SELECT
          COALESCE(dc.name, 'Tanpa Kategori') AS defect_name,
          COALESCE(SUM(qi.qty_ng), 0)::int AS total_ng_pcs,
          COUNT(*)::int AS count_cases
        FROM public.qc_inspections qi
        LEFT JOIN public.defect_categories dc ON dc.id = qi.defect_category_id
        WHERE qi.qty_ng > 0
        GROUP BY dc.name
        ORDER BY total_ng_pcs DESC
        LIMIT 8
      `,
      sql<{
        part_id: string;
        internal_code: string | null;
        part_no: string;
        part_name: string;
        pending_pcs: number;
        hatsu_pcs: number;
        ng_pcs: number;
      }[]>`
        SELECT part_id, internal_code, part_no, part_name, pending_pcs, hatsu_pcs, ng_pcs
        FROM public.v_daily_part_stock
        WHERE is_active = true AND (pending_pcs > 0 OR hatsu_pcs > 0)
        ORDER BY pending_pcs DESC, hatsu_pcs DESC
        LIMIT 15
      `,
      sql<{
        id: string;
        sj_no: string;
        direction: string;
        sj_date: string;
        counterparty_name: string;
        vehicle_no: string | null;
        driver_name: string | null;
        status: string;
        total_pcs: number;
      }[]>`
        SELECT
          dn.id,
          dn.sj_no,
          dn.direction,
          dn.sj_date::text AS sj_date,
          dn.counterparty_name,
          dn.vehicle_no,
          dn.driver_name,
          dn.status,
          COALESCE(SUM(dni.qty_pcs), 0)::int AS total_pcs
        FROM public.delivery_notes dn
        LEFT JOIN public.delivery_note_items dni ON dni.delivery_note_id = dn.id
        GROUP BY dn.id
        ORDER BY dn.created_at DESC
        LIMIT 10
      `,
    ]);

  const agg = stockAggRows[0]!;
  const totalChecked =
    Number(agg.after_cek_pcs) + Number(agg.ng_pcs) + Number(agg.hatsu_pcs);
  const defectRatePct =
    totalChecked > 0
      ? Number(((Number(agg.ng_pcs) / totalChecked) * 100).toFixed(2))
      : 0;

  return ok(c, {
    summary: {
      ...agg,
      total_box: Number(agg.total_box),
      defect_rate_pct: defectRatePct,
    },
    pareto_defects: paretoRows,
    attention_parts: openPendingRows,
    recent_delivery_notes: recentSjRows,
  });
});

// Export Excel (.xlsx) meniru struktur DOC-01 (DATA STOCK HARIAN TRI KARYA) + Sheet SJ & Pareto
stockRoutes.get('/export', requireRole('leader'), async () => {
  const sql = getSql();
  const [stockRows, sjRows, paretoRows] = await Promise.all([
    sql<DailyPartStockRow[]>`
      SELECT *
      FROM public.v_daily_part_stock
      WHERE is_active = true
      ORDER BY sort_order ASC, part_name ASC
    `,
    sql<{
      sj_no: string;
      direction: string;
      sj_date: string;
      counterparty_name: string;
      vehicle_no: string | null;
      driver_name: string | null;
      total_pallet: number;
      status: string;
      total_pcs: number;
      total_box: string;
    }[]>`
      SELECT
        dn.sj_no,
        dn.direction,
        dn.sj_date::text AS sj_date,
        dn.counterparty_name,
        dn.vehicle_no,
        dn.driver_name,
        dn.total_pallet,
        dn.status,
        COALESCE(SUM(dni.qty_pcs), 0)::int AS total_pcs,
        ROUND(COALESCE(SUM(dni.qty_box), 0), 2)::text AS total_box
      FROM public.delivery_notes dn
      LEFT JOIN public.delivery_note_items dni ON dni.delivery_note_id = dn.id
      GROUP BY dn.id
      ORDER BY dn.sj_date DESC, dn.created_at DESC
      LIMIT 200
    `,
    sql<{ defect_name: string; total_ng_pcs: number; count_cases: number }[]>`
      SELECT
        COALESCE(dc.name, 'Tanpa Kategori') AS defect_name,
        COALESCE(SUM(qi.qty_ng), 0)::int AS total_ng_pcs,
        COUNT(*)::int AS count_cases
      FROM public.qc_inspections qi
      LEFT JOIN public.defect_categories dc ON dc.id = qi.defect_category_id
      WHERE qi.qty_ng > 0
      GROUP BY dc.name
      ORDER BY total_ng_pcs DESC
    `,
  ]);

  const wb = new ExcelJS.Workbook();
  wb.creator = 'QCC-IMS v2.0';
  wb.created = new Date();

  // Sheet 1: DATA STOCK HARIAN (DOC-01 format, bug Qty Box diperbaiki & Balance Ready dipisah)
  const ws1 = wb.addWorksheet('DATA STOCK HARIAN');
  ws1.columns = [
    { header: 'NO', key: 'no', width: 6 },
    { header: 'CODE', key: 'code', width: 9 },
    { header: 'PART NO', key: 'part_no', width: 18 },
    { header: 'PART NAME', key: 'part_name', width: 22 },
    { header: 'Lot Size', key: 'lot_size', width: 10 },
    { header: 'BEFORE (Pcs)', key: 'before_pcs', width: 14 },
    { header: 'BEFORE (Box)', key: 'before_box', width: 13 },
    { header: 'AFTER CEK (Pcs)', key: 'after_cek_pcs', width: 15 },
    { header: 'AFTER CEK (Box)', key: 'after_cek_box', width: 14 },
    { header: 'TOTAL (Pcs)', key: 'total_pcs', width: 13 },
    { header: 'Qty Box (Otomatis)', key: 'qty_box', width: 17 },
    { header: 'PENDING', key: 'pending_pcs', width: 11 },
    { header: 'NG', key: 'ng_pcs', width: 10 },
    { header: 'HATSU', key: 'hatsu_pcs', width: 10 },
    { header: 'SUB TOTAL', key: 'sub_total', width: 13 },
    { header: 'Target 3 Hari', key: 'target_3d', width: 14 },
    { header: 'Balance Ready 3H (Pcs)', key: 'bal_ready_pcs', width: 20 },
    { header: 'Balance Ready 3H (Box)', key: 'bal_ready_box', width: 20 },
    { header: 'Balance Pipeline 3H (Pcs)', key: 'bal_pipe_pcs', width: 22 },
  ];
  ws1.getRow(1).font = { bold: true };

  for (const r of stockRows) {
    ws1.addRow({
      no: r.sort_order,
      code: r.internal_code ?? '-',
      part_no: r.part_no,
      part_name: r.part_name,
      lot_size: r.lot_size,
      before_pcs: r.before_pcs,
      before_box: Number(r.before_box),
      after_cek_pcs: r.after_cek_pcs,
      after_cek_box: Number(r.after_cek_box),
      total_pcs: r.total_pcs,
      qty_box: Number(r.qty_box_otomatis),
      pending_pcs: r.pending_pcs,
      ng_pcs: r.ng_pcs,
      hatsu_pcs: r.hatsu_pcs,
      sub_total: r.sub_total_all_pcs,
      target_3d: r.target_3d_qty,
      bal_ready_pcs: r.balance_ready_3d_pcs,
      bal_ready_box: Number(r.balance_ready_3d_box),
      bal_pipe_pcs: r.balance_pipeline_3d_pcs,
    });
  }

  // Sheet 2: Riwayat Surat Jalan
  const ws2 = wb.addWorksheet('RIWAYAT SURAT JALAN');
  ws2.columns = [
    { header: 'No. Surat Jalan', key: 'sj_no', width: 28 },
    { header: 'Tipe', key: 'direction', width: 22 },
    { header: 'Tanggal', key: 'sj_date', width: 14 },
    { header: 'Pihak Terkait', key: 'counterparty', width: 24 },
    { header: 'No. Kendaraan', key: 'vehicle_no', width: 15 },
    { header: 'Driver', key: 'driver_name', width: 16 },
    { header: 'Total Pcs', key: 'total_pcs', width: 12 },
    { header: 'Total Box', key: 'total_box', width: 12 },
    { header: 'Palet', key: 'total_pallet', width: 8 },
    { header: 'Status', key: 'status', width: 12 },
  ];
  ws2.getRow(1).font = { bold: true };
  for (const s of sjRows) {
    ws2.addRow({
      sj_no: s.sj_no,
      direction: s.direction,
      sj_date: s.sj_date,
      counterparty: s.counterparty_name,
      vehicle_no: s.vehicle_no ?? '-',
      driver_name: s.driver_name ?? '-',
      total_pcs: s.total_pcs,
      total_box: Number(s.total_box),
      total_pallet: s.total_pallet,
      status: s.status,
    });
  }

  // Sheet 3: Pareto Defect NG
  const ws3 = wb.addWorksheet('PARETO DEFECT NG');
  ws3.columns = [
    { header: 'Kategori Defect', key: 'defect_name', width: 28 },
    { header: 'Total NG (Pcs)', key: 'total_ng_pcs', width: 16 },
    { header: 'Jumlah Kejadian', key: 'count_cases', width: 16 },
  ];
  ws3.getRow(1).font = { bold: true };
  for (const p of paretoRows) {
    ws3.addRow(p);
  }

  const buffer = await wb.xlsx.writeBuffer();
  const dateTag = new Date().toISOString().slice(0, 10);
  return new Response(Buffer.from(buffer), {
    status: 200,
    headers: {
      'Content-Type':
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'Content-Disposition': `attachment; filename="DATA-STOCK-HARIAN-QCC-${dateTag}.xlsx"`,
    },
  });
});
