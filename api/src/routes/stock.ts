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

const ExportStockQuerySchema = z.object({
  date: z
    .string()
    .regex(/^\d{4}-\d{2}-\d{2}$/, 'Format tanggal harus YYYY-MM-DD')
    .optional(),
  shift: z.enum(['1', '2', '3']).default('1'),
});

const HARI_ID = [
  'MINGGU',
  'SENIN',
  'SELASA',
  'RABU',
  'KAMIS',
  'JUMAT',
  'SABTU',
];

const BULAN_DOC01 = [
  'JANUARY',
  'FEBRUARY',
  'MARCH',
  'APRIL',
  'MAY',
  'JUNE',
  'JULY',
  'AUGUST',
  'SEPTEMBER',
  'OCTOBER',
  'NOVEMBER',
  'DECEMBER',
];

function parseReportDateMeta(dateStr?: string) {
  const iso =
    dateStr ??
    new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Jakarta' }).format(
      new Date(),
    );
  const [yStr, mStr, dStr] = iso.split('-');
  const year = Number(yStr);
  const monthIdx = Number(mStr) - 1;
  const day = Number(dStr);
  const dt = new Date(Date.UTC(year, monthIdx, day));
  return {
    iso,
    hari: HARI_ID[dt.getUTCDay()] ?? '-',
    tanggal: day,
    bulanTahun: `${BULAN_DOC01[monthIdx] ?? ''} ${year}`.trim(),
  };
}

// Export Excel (.xlsx) meniru struktur & pewarnaan DOC-01 (DATA STOCK HARIAN TRI KARYA) + Sheet Kesiapan Kirim, SJ & Pareto
stockRoutes.get('/export', requireRole('leader'), async (c) => {
  const query = parseQuery(c, ExportStockQuerySchema);
  const dateMeta = parseReportDateMeta(query.date);
  const shift = query.shift;

  const sql = getSql();
  const [stockRows, sjRows, paretoRows, paretoPartRows] = await Promise.all([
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
      transporter_company: string | null;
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
        dn.transporter_company,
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
    sql<{
      defect_name: string;
      total_ng_pcs: number;
      count_cases: number;
      affected_parts: string | null;
    }[]>`
      SELECT
        COALESCE(dc.name, 'Tanpa Kategori') AS defect_name,
        COALESCE(SUM(qi.qty_ng), 0)::int AS total_ng_pcs,
        COUNT(*)::int AS count_cases,
        STRING_AGG(
          DISTINCT COALESCE(fp.internal_code, '-') || ' (' || fp.part_name || ')',
          ', '
          ORDER BY COALESCE(fp.internal_code, '-') || ' (' || fp.part_name || ')'
        ) AS affected_parts
      FROM public.qc_inspections qi
      JOIN public.fg_parts fp ON fp.id = qi.part_id
      LEFT JOIN public.defect_categories dc ON dc.id = qi.defect_category_id
      WHERE qi.qty_ng > 0
      GROUP BY dc.name
      ORDER BY total_ng_pcs DESC
    `,
    sql<{
      part_id: string;
      internal_code: string | null;
      part_no: string;
      part_name: string;
      defect_name: string;
      total_ng_pcs: number;
      count_cases: number;
    }[]>`
      SELECT
        fp.id AS part_id,
        fp.internal_code,
        fp.part_no,
        fp.part_name,
        COALESCE(dc.name, 'Tanpa Kategori') AS defect_name,
        COALESCE(SUM(qi.qty_ng), 0)::int AS total_ng_pcs,
        COUNT(*)::int AS count_cases
      FROM public.qc_inspections qi
      JOIN public.fg_parts fp ON fp.id = qi.part_id
      LEFT JOIN public.defect_categories dc ON dc.id = qi.defect_category_id
      WHERE qi.qty_ng > 0
      GROUP BY fp.id, fp.internal_code, fp.part_no, fp.part_name, dc.name
      ORDER BY total_ng_pcs DESC, fp.internal_code ASC
    `,
  ]);

  const wb = new ExcelJS.Workbook();
  wb.creator = 'QCC-IMS v2.2';
  wb.created = new Date();

  // =========================================================================
  // Sheet 1: DATA STOCK HARIAN TRI KARYA (Sesuai format & warna DOC-01)
  // =========================================================================
  const ws1 = wb.addWorksheet('DATA STOCK HARIAN', {
    views: [{ state: 'frozen', ySplit: 6 }],
  });

  ws1.columns = [
    { width: 5.5 }, // A: NO
    { width: 7.5 }, // B: CODE
    { width: 22 }, // C: PART NAME
    { width: 8 }, // D: Lot Size
    { width: 10 }, // E: BEFORE (Pcs)
    { width: 7 }, // F: BEFORE (Box)
    { width: 10 }, // G: AFTER CEK (Pcs)
    { width: 7 }, // H: AFTER CEK (Box)
    { width: 11 }, // I: TOTAL
    { width: 8.5 }, // J: Qty Box
    { width: 10 }, // K: PENDING
    { width: 9 }, // L: NG
    { width: 9 }, // M: HATSU
    { width: 11.5 }, // N: SUB TOTAL
    { width: 2.5 }, // O: separator
    { width: 12 }, // P: Target 3 Hari Stok
    { width: 14 }, // Q: Balance Stok untuk 3 Hari
    { width: 10 }, // R: QTY BOX
  ];

  const thinBorder: Partial<ExcelJS.Borders> = {
    top: { style: 'thin', color: { argb: 'FF333333' } },
    left: { style: 'thin', color: { argb: 'FF333333' } },
    bottom: { style: 'thin', color: { argb: 'FF333333' } },
    right: { style: 'thin', color: { argb: 'FF333333' } },
  };
  const fillHeaderGreen: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: 'FF92D050' },
  };
  const fillBeforeBox: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: 'FFC6E0B4' },
  };
  const fillAfterBox: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: 'FFFFD966' },
  };
  const fillYellow: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: 'FFFFFF00' },
  };
  const fillBlack: ExcelJS.Fill = {
    type: 'pattern',
    pattern: 'solid',
    fgColor: { argb: 'FF000000' },
  };

  // Row 1: Judul Utama
  ws1.mergeCells('A1:R1');
  const titleCell = ws1.getCell('A1');
  titleCell.value = 'DATA STOCK HARIAN TRI KARYA';
  titleCell.font = { name: 'Arial', size: 15, bold: true };
  titleCell.alignment = { horizontal: 'center', vertical: 'middle' };
  ws1.getRow(1).height = 26;

  // Row 2-5: Info HARI, TANGGAL, BULAN, SHIFT
  const metaRows: [number, string, string | number][] = [
    [2, 'HARI', `:  ${dateMeta.hari}`],
    [3, 'TANGGAL', `:  ${dateMeta.tanggal}`],
    [4, 'BULAN', `:  ${dateMeta.bulanTahun}`],
    [5, 'SHIFT', `:  ${shift}`],
  ];
  for (const [rIdx, label, val] of metaRows) {
    ws1.mergeCells(`A${rIdx}:B${rIdx}`);
    ws1.mergeCells(`C${rIdx}:G${rIdx}`);
    const lblCell = ws1.getCell(`A${rIdx}`);
    const valCell = ws1.getCell(`C${rIdx}`);
    lblCell.value = label;
    lblCell.font = { name: 'Arial', size: 10, bold: true };
    lblCell.alignment = { horizontal: 'left', vertical: 'middle' };
    valCell.value = val;
    valCell.font = { name: 'Arial', size: 10, bold: true };
    valCell.alignment = { horizontal: 'left', vertical: 'middle' };
    for (let col = 1; col <= 7; col++) {
      ws1.getCell(rIdx, col).border = thinBorder;
    }
    ws1.getRow(rIdx).height = 18;
  }

  // Row 6: Header Tabel DOC-01
  ws1.mergeCells('E6:F6');
  ws1.mergeCells('G6:H6');
  const headerMap: Record<string, string> = {
    A6: 'NO',
    B6: 'CODE',
    C6: 'PART NAME',
    D6: 'Lot Size',
    E6: 'BEFORE',
    G6: 'AFTER CEK',
    I6: 'TOTAL',
    J6: 'Qty Box',
    K6: 'PENDING',
    L6: 'NG',
    M6: 'HATSU',
    N6: 'SUB TOTAL',
    P6: 'Target 3 Hari Stok',
    Q6: 'Balance Stok untuk 3 Hari',
    R6: 'QTY BOX',
  };
  ws1.getRow(6).height = 38;
  for (const [addr, text] of Object.entries(headerMap)) {
    const cell = ws1.getCell(addr);
    cell.value = text;
    cell.font = { name: 'Arial', size: 9.5, bold: true };
    cell.alignment = {
      horizontal: 'center',
      vertical: 'middle',
      wrapText: true,
    };
  }
  for (let col = 1; col <= 18; col++) {
    if (col === 15) continue; // separator O
    const cell = ws1.getCell(6, col);
    cell.border = thinBorder;
    if (col === 5 || col === 6 || col === 7 || col === 8 || col === 14) {
      cell.fill = fillHeaderGreen;
    } else if (col === 11 || col === 12 || col === 13) {
      cell.fill = fillYellow;
    }
  }

  // Data Rows mulai Row 7
  let sumBeforePcs = 0;
  let sumTotalPcs = 0;
  let sumQtyBox = 0;
  let sumPending = 0;
  let sumNg = 0;
  let sumHatsu = 0;
  let sumSubTotal = 0;

  stockRows.forEach((r, idx) => {
    const rowNum = 7 + idx;
    const beforePcs = Number(r.before_pcs);
    const beforeBox = Number(r.before_box);
    const afterPcs = Number(r.after_cek_pcs);
    const afterBox = Number(r.after_cek_box);
    const totalPcs = Number(r.total_pcs);
    const qtyBox = Number(r.qty_box_otomatis);
    const pendingPcs = Number(r.pending_pcs);
    const ngPcs = Number(r.ng_pcs);
    const hatsuPcs = Number(r.hatsu_pcs);
    const subTotal = Number(r.sub_total_all_pcs);
    const target3d = Number(r.target_3d_qty);
    const balPipePcs = Number(r.balance_pipeline_3d_pcs);
    const balPipeBox = Number(r.balance_pipeline_3d_box);

    sumBeforePcs += beforePcs;
    sumTotalPcs += totalPcs;
    sumQtyBox += qtyBox;
    sumPending += pendingPcs;
    sumNg += ngPcs;
    sumHatsu += hatsuPcs;
    sumSubTotal += subTotal;

    const row = ws1.getRow(rowNum);
    row.height = 20;
    row.getCell(1).value = r.sort_order;
    row.getCell(2).value = r.internal_code ?? '-';
    row.getCell(3).value = r.part_name;
    row.getCell(4).value = r.lot_size;
    row.getCell(5).value = beforePcs;
    row.getCell(6).value = beforeBox;
    row.getCell(7).value = afterPcs;
    row.getCell(8).value = afterBox;
    row.getCell(9).value = totalPcs;
    row.getCell(10).value = qtyBox;
    row.getCell(11).value = pendingPcs > 0 ? pendingPcs : null;
    row.getCell(12).value = ngPcs;
    row.getCell(13).value = hatsuPcs;
    row.getCell(14).value = subTotal;
    row.getCell(16).value = target3d;
    row.getCell(17).value = balPipePcs;
    row.getCell(18).value = balPipeBox;

    for (let col = 1; col <= 18; col++) {
      if (col === 15) continue;
      const cell = row.getCell(col);
      cell.border = thinBorder;
      cell.font = { name: 'Arial', size: 9.5 };
      if (col === 3) {
        cell.alignment = { horizontal: 'left', vertical: 'middle' };
      } else if (col <= 2 || col === 4) {
        cell.alignment = { horizontal: 'center', vertical: 'middle' };
      } else {
        cell.alignment = { horizontal: 'right', vertical: 'middle' };
      }
      if (col === 6) cell.fill = fillBeforeBox;
      if (col === 8) cell.fill = fillAfterBox;
      if (col === 11 || col === 12 || col === 13) cell.fill = fillYellow;
      if ([5, 7, 9, 11, 12, 13, 14, 16, 17].includes(col)) {
        cell.numFmt = '#,##0';
      } else if ([6, 8, 10, 18].includes(col)) {
        cell.numFmt = '#,##0.##';
      }
      if (col === 17 && balPipePcs < 0) {
        cell.font = { name: 'Arial', size: 9.5, color: { argb: 'FFC00000' } };
      }
      if (col === 18 && balPipeBox < 0) {
        cell.font = { name: 'Arial', size: 9.5, color: { argb: 'FFC00000' } };
      }
    }
  });

  // Baris SUMMARY (mengikuti DOC-01)
  const summaryRowNum = 7 + stockRows.length;
  const sRow = ws1.getRow(summaryRowNum);
  sRow.height = 22;
  ws1.mergeCells(`G${summaryRowNum}:H${summaryRowNum}`);
  sRow.getCell(5).value = sumBeforePcs;
  sRow.getCell(7).value = 'SUMMARY';
  sRow.getCell(9).value = sumTotalPcs;
  sRow.getCell(10).value = Number(sumQtyBox.toFixed(2));
  sRow.getCell(11).value = sumPending;
  sRow.getCell(12).value = sumNg;
  sRow.getCell(13).value = sumHatsu;
  sRow.getCell(14).value = sumSubTotal;

  for (const col of [5, 7, 8, 9, 10, 11, 12, 13, 14]) {
    const cell = sRow.getCell(col);
    cell.border = thinBorder;
    cell.font = { name: 'Arial', size: 9.5, bold: true };
    cell.alignment = {
      horizontal: col === 7 ? 'center' : 'right',
      vertical: 'middle',
    };
    if (col === 10) cell.numFmt = '#,##0.##';
    else if (col !== 7 && col !== 8) cell.numFmt = '#,##0';
  }

  // Baris GRAND TOTAL Pcs (Hitam teks putih sesuai DOC-01)
  const grandRowNum = summaryRowNum + 1;
  const gRow = ws1.getRow(grandRowNum);
  gRow.height = 24;
  ws1.mergeCells(`G${grandRowNum}:H${grandRowNum}`);
  ws1.mergeCells(`I${grandRowNum}:M${grandRowNum}`);
  gRow.getCell(7).value = 'GRAND TOTAL';
  gRow.getCell(9).value = 'Pcs';
  gRow.getCell(14).value = sumSubTotal;
  for (let col = 7; col <= 14; col++) {
    const cell = gRow.getCell(col);
    cell.fill = fillBlack;
    cell.font = {
      name: 'Arial',
      size: 10.5,
      bold: true,
      color: { argb: 'FFFFFFFF' },
    };
    cell.alignment = {
      horizontal: col === 14 ? 'right' : 'center',
      vertical: 'middle',
    };
    if (col === 14) cell.numFmt = '#,##0';
  }

  // =========================================================================
  // Sheet 2: KESIAPAN KIRIM 3 HARI (Pemisahan Ready AFTER_CEK vs Pipeline)
  // =========================================================================
  const wsReady = wb.addWorksheet('KESIAPAN KIRIM 3 HARI');
  wsReady.columns = [
    { header: 'NO', key: 'no', width: 6 },
    { header: 'CODE', key: 'code', width: 9 },
    { header: 'PART NO', key: 'part_no', width: 18 },
    { header: 'PART NAME', key: 'part_name', width: 22 },
    { header: 'Lot Size', key: 'lot_size', width: 10 },
    { header: 'AFTER CEK (Pcs)', key: 'after_pcs', width: 15 },
    { header: 'Target 3 Hari', key: 'target_3d', width: 14 },
    { header: 'Balance Ready 3H (Pcs)', key: 'bal_ready_pcs', width: 21 },
    { header: 'Balance Ready 3H (Box)', key: 'bal_ready_box', width: 21 },
    { header: 'Balance Pipeline 3H (Pcs)', key: 'bal_pipe_pcs', width: 23 },
  ];
  wsReady.getRow(1).font = { bold: true };
  for (const r of stockRows) {
    wsReady.addRow({
      no: r.sort_order,
      code: r.internal_code ?? '-',
      part_no: r.part_no,
      part_name: r.part_name,
      lot_size: r.lot_size,
      after_pcs: r.after_cek_pcs,
      target_3d: r.target_3d_qty,
      bal_ready_pcs: r.balance_ready_3d_pcs,
      bal_ready_box: Number(r.balance_ready_3d_box),
      bal_pipe_pcs: r.balance_pipeline_3d_pcs,
    });
  }

  // =========================================================================
  // Sheet 3: Riwayat Surat Jalan
  // =========================================================================
  const ws2 = wb.addWorksheet('RIWAYAT SURAT JALAN');
  ws2.columns = [
    { header: 'No. Surat Jalan', key: 'sj_no', width: 28 },
    { header: 'Tipe', key: 'direction', width: 22 },
    { header: 'Tanggal', key: 'sj_date', width: 14 },
    { header: 'Pihak Terkait', key: 'counterparty', width: 24 },
    { header: 'Pengangkut', key: 'transporter', width: 22 },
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
      transporter: s.transporter_company ?? '-',
      vehicle_no: s.vehicle_no ?? '-',
      driver_name: s.driver_name ?? '-',
      total_pcs: s.total_pcs,
      total_box: Number(s.total_box),
      total_pallet: s.total_pallet,
      status: s.status,
    });
  }

  // =========================================================================
  // Sheet 4: Pareto Defect NG + Rincian Code Part dengan NG
  // =========================================================================
  const ws3 = wb.addWorksheet('PARETO DEFECT NG');
  ws3.columns = [
    { width: 12 }, // A: CODE / Kategori
    { width: 20 }, // B: PART NO / Total NG
    { width: 26 }, // C: PART NAME / Kejadian
    { width: 26 }, // D: Kategori Defect / Code Part Terdampak
    { width: 16 }, // E: Total NG (Pcs)
    { width: 16 }, // F: Jumlah Kejadian
  ];

  // Bagian A: Daftar Code Part yang Memiliki Saldo NG Aktif
  const ngStockParts = stockRows
    .filter((r) => Number(r.ng_pcs) > 0)
    .sort((a, b) => Number(b.ng_pcs) - Number(a.ng_pcs));

  const defectByPart = new Map<string, string[]>();
  for (const pp of paretoPartRows) {
    const list = defectByPart.get(pp.part_id) ?? [];
    list.push(`${pp.defect_name} (${pp.total_ng_pcs} pcs)`);
    defectByPart.set(pp.part_id, list);
  }

  const titleA = ws3.addRow(['DAFTAR CODE PART DENGAN SALDO NG AKTIF']);
  titleA.font = { bold: true, size: 11 };
  const hdrA = ws3.addRow([
    'CODE',
    'PART NO',
    'PART NAME',
    'Kategori Defect Tercatat',
    'Saldo NG (Pcs)',
    'Lot Size',
  ]);
  hdrA.font = { bold: true };
  for (let col = 1; col <= 6; col++) {
    hdrA.getCell(col).fill = fillYellow;
    hdrA.getCell(col).border = thinBorder;
  }

  for (const r of ngStockParts) {
    const defectNotes =
      defectByPart.get(r.part_id)?.join(', ') ?? 'Saldo NG (Belum dikategori)';
    const row = ws3.addRow([
      r.internal_code ?? '-',
      r.part_no,
      r.part_name,
      defectNotes,
      Number(r.ng_pcs),
      r.lot_size,
    ]);
    row.getCell(5).numFmt = '#,##0';
    for (let col = 1; col <= 6; col++) {
      row.getCell(col).border = thinBorder;
    }
  }
  if (ngStockParts.length === 0) {
    ws3.addRow(['-', '-', 'Tidak ada saldo NG aktif', '-', 0, 0]);
  }

  ws3.addRow([]);

  // Bagian B: Ringkasan Pareto per Kategori Defect (+ Daftar Code Part)
  const titleB = ws3.addRow(['RINGKASAN PARETO PER KATEGORI DEFECT']);
  titleB.font = { bold: true, size: 11 };
  const hdrB = ws3.addRow([
    'Kategori Defect',
    'Total NG (Pcs)',
    'Jumlah Kejadian',
    'Code Part Terdampak',
  ]);
  hdrB.font = { bold: true };
  for (let col = 1; col <= 4; col++) {
    hdrB.getCell(col).fill = fillHeaderGreen;
    hdrB.getCell(col).border = thinBorder;
  }
  for (const p of paretoRows) {
    const row = ws3.addRow([
      p.defect_name,
      p.total_ng_pcs,
      p.count_cases,
      p.affected_parts ?? '-',
    ]);
    row.getCell(2).numFmt = '#,##0';
    for (let col = 1; col <= 4; col++) {
      row.getCell(col).border = thinBorder;
    }
  }

  ws3.addRow([]);

  // Bagian C: Rincian Inspeksi NG per Code Part & Kategori Defect
  const titleC = ws3.addRow(['RINCIAN INSPEKSI NG PER CODE PART & DEFECT']);
  titleC.font = { bold: true, size: 11 };
  const hdrC = ws3.addRow([
    'CODE',
    'PART NO',
    'PART NAME',
    'Kategori Defect',
    'Total NG (Pcs)',
    'Jumlah Kejadian',
  ]);
  hdrC.font = { bold: true };
  for (let col = 1; col <= 6; col++) {
    hdrC.getCell(col).fill = fillBeforeBox;
    hdrC.getCell(col).border = thinBorder;
  }
  for (const pp of paretoPartRows) {
    const row = ws3.addRow([
      pp.internal_code ?? '-',
      pp.part_no,
      pp.part_name,
      pp.defect_name,
      pp.total_ng_pcs,
      pp.count_cases,
    ]);
    row.getCell(5).numFmt = '#,##0';
    for (let col = 1; col <= 6; col++) {
      row.getCell(col).border = thinBorder;
    }
  }

  const buffer = await wb.xlsx.writeBuffer();
  return new Response(Buffer.from(buffer), {
    status: 200,
    headers: {
      'Content-Type':
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'Content-Disposition': `attachment; filename="DATA-STOCK-HARIAN-TRI-KARYA-${dateMeta.iso}-SHIFT-${shift}.xlsx"`,
    },
  });
});
