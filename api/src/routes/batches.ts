import { Hono } from 'hono';
import { z } from 'zod';
import { getEnv } from '../config/env.js';
import { getSql, type SqlTransaction } from '../db/client.js';
import { enableLeaderAdjustmentInTx } from '../db/transaction.js';
import { AppError } from '../lib/errors.js';
import { executeIdempotent } from '../lib/idempotency.js';
import {
  evaluateMaterialBalance,
  toScaledMillis,
} from '../lib/material-balance.js';
import { buildQrLabelPdf, type QrPdfLayout } from '../lib/qr-pdf.js';
import { ok } from '../lib/response.js';
import { sanitizeStoragePath } from '../lib/supabase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { parseJsonBody, parseQuery, parseUuidParam } from '../middleware/validate.js';
import type {
  AppVariables,
  BatchStatus,
  BatchSummaryRow,
  DiscrepancyStage,
  DiscrepancyStatus,
} from '../types/domain.js';

export const batchRoutes = new Hono<{ Variables: AppVariables }>();

batchRoutes.use('*', requireAuth);

interface RawBatchRow {
  id: string;
  batch_no: string;
  qr_token: string;
  item_raw_id: string;
  item_fg_id: string;
  qty_kirim: string | number;
  qty_diterima: string | number | null;
  qty_jadi: string | number | null;
  qty_ng: string | number | null;
  qty_sisa: string | number | null;
  qty_terima_balik: string | number | null;
  status: BatchStatus;
  discrepancy_status: DiscrepancyStatus;
  discrepancy_stage: DiscrepancyStage | null;
  created_by: string;
  sent_at: string | Date;
  received_by: string | null;
  received_at: string | Date | null;
  processed_by: string | null;
  processed_at: string | Date | null;
  returned_by: string | null;
  returned_at: string | Date | null;
  closed_by: string | null;
  closed_at: string | Date | null;
  due_at: string | Date;
  catatan: string | null;
}

const CreateBatchSchema = z.object({
  item_raw_id: z.string().uuid('item_raw_id harus berupa UUID valid'),
  item_fg_id: z.string().uuid('item_fg_id harus berupa UUID valid'),
  qty_kirim: z.number().positive('qty_kirim harus lebih dari 0'),
  due_at: z.string().datetime({ offset: true }).optional(),
  catatan: z.string().trim().max(500).nullable().optional(),
});

const ListBatchesQuerySchema = z.object({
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
  discrepancy_status: z.enum(['NONE', 'OPEN', 'RESOLVED']).optional(),
  overdue: z
    .enum(['true', 'false'])
    .transform((v) => v === 'true')
    .optional(),
  from: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
  to: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
  month: z.string().regex(/^\d{4}-\d{2}$/).optional(),
  item_id: z.string().uuid().optional(),
  search: z.string().trim().optional(),
  sort: z.enum(['sent_at_desc', 'due_at_asc']).default('sent_at_desc'),
  page: z.coerce.number().int().min(1).default(1),
  limit: z.coerce.number().int().min(1).max(100).default(20),
});

const DispatchBatchSchema = z.object({
  qty_kirim: z.number().positive('qty_kirim harus lebih dari 0').optional(),
  catatan: z.string().trim().max(500).nullable().optional(),
});

const ReceiveBatchSchema = z.object({
  qty_diterima: z.number().min(0, 'qty_diterima tidak boleh negatif'),
  catatan: z.string().trim().max(500).nullable().optional(),
});

const ConvertBatchSchema = z.object({
  qty_jadi: z.number().min(0, 'qty_jadi tidak boleh negatif'),
  qty_ng: z.number().min(0, 'qty_ng tidak boleh negatif'),
  qty_sisa: z.number().min(0, 'qty_sisa tidak boleh negatif'),
  catatan: z.string().trim().max(500).nullable().optional(),
});

const ReturnBatchSchema = z.object({
  catatan: z.string().trim().max(500).nullable().optional(),
});

const CloseBatchSchema = z.object({
  qty_terima_balik: z.number().min(0, 'qty_terima_balik tidak boleh negatif'),
  catatan: z.string().trim().max(500).nullable().optional(),
});

const DiscrepancySchema = z.object({
  stage: z.enum(['PENERIMAAN', 'KONVERSI', 'TERIMA_BALIK']),
  qty_input: z.number().min(0).nullable().optional(),
  qty_ng: z.number().min(0).nullable().optional(),
  qty_sisa: z.number().min(0).nullable().optional(),
  catatan: z.string().optional(),
  foto_bukti: z.string().optional(),
});

const ApproveBatchSchema = z.object({
  action: z
    .enum(['RESOLVE_AND_ADVANCE', 'RESOLVE_ONLY', 'CLOSED_ADJUSTMENT'])
    .default('RESOLVE_AND_ADVANCE'),
  adjustments: z
    .object({
      qty_diterima: z.number().min(0).optional(),
      qty_jadi: z.number().min(0).optional(),
      qty_ng: z.number().min(0).optional(),
      qty_sisa: z.number().min(0).optional(),
      qty_terima_balik: z.number().min(0).optional(),
    })
    .optional(),
  catatan: z.string().trim().min(1, 'Catatan persetujuan Leader wajib diisi').max(1000),
});

async function lockBatchForUpdate(
  tx: SqlTransaction,
  batchId: string,
): Promise<RawBatchRow> {
  const rows = await tx<RawBatchRow[]>`
    SELECT *
    FROM public.job_batches
    WHERE id = ${batchId}
    FOR UPDATE
  `;
  const batch = rows[0];
  if (!batch) {
    throw new AppError('NOT_FOUND', 'Batch tidak ditemukan.', 404);
  }
  return batch;
}

function assertNotOpenDiscrepancy(batch: RawBatchRow): void {
  if (batch.discrepancy_status === 'OPEN') {
    throw new AppError(
      'DISCREPANCY_OPEN',
      'Aksi terblokir karena masih ada Flag Selisih berstatus OPEN yang menunggu persetujuan Leader.',
      409,
    );
  }
}

function assertNotClosed(batch: RawBatchRow): void {
  if (batch.status === 'CLOSED') {
    throw new AppError(
      'BATCH_LOCKED',
      'Batch sudah berstatus CLOSED dan terkunci.',
      409,
    );
  }
}

async function generateNextBatchNo(tx: SqlTransaction): Promise<string> {
  const env = getEnv();
  const yearStr = new Intl.DateTimeFormat('en-CA', {
    timeZone: env.APP_TIMEZONE,
    year: 'numeric',
  }).format(new Date());
  const year = Number(yearStr);

  // Kunci advisory level transaksi per tahun agar penomoran QCC-YYYY-NNN aman dari race condition
  await tx`SELECT pg_advisory_xact_lock(${year})`;

  const prefix = `${env.BATCH_NO_PREFIX}-${year}-`;
  const rows = await tx<{ max_seq: string | null }[]>`
    SELECT MAX(SUBSTRING(batch_no FROM ${prefix.length + 1})::integer)::text AS max_seq
    FROM public.job_batches
    WHERE batch_no LIKE ${`${prefix}%`}
      AND SUBSTRING(batch_no FROM ${prefix.length + 1}) ~ '^[0-9]+$'
  `;
  const nextSeq = Number(rows[0]?.max_seq ?? '0') + 1;
  return `${prefix}${String(nextSeq).padStart(3, '0')}`;
}

// ---------------------------------------------------------------------------
// POST /api/batches/request — Phase 0: Request Bahan oleh Penerima (Pull/Kanban)
// ---------------------------------------------------------------------------
batchRoutes.post('/request', requireRole('penerima'), async (c) => {
  const user = c.get('user');
  const body = await parseJsonBody(c, CreateBatchSchema);

  if (body.item_raw_id === body.item_fg_id) {
    throw new AppError(
      'VALIDATION_ERROR',
      'Item bahan mentah (RAW) dan barang jadi (FG) tidak boleh sama.',
      400,
    );
  }

  const env = getEnv();
  const dueAtIso =
    body.due_at ??
    new Date(Date.now() + env.DEFAULT_SLA_HOURS * 3600 * 1000).toISOString();

  return executeIdempotent(c, user.id, body, 201, async (tx, idempotencyKey) => {
    const items = await tx<{ id: string; tipe: string; is_active: boolean }[]>`
      SELECT id, tipe, is_active
      FROM public.items
      WHERE id IN (${body.item_raw_id}, ${body.item_fg_id})
    `;
    const rawItem = items.find((i) => i.id === body.item_raw_id);
    const fgItem = items.find((i) => i.id === body.item_fg_id);

    if (!rawItem || !rawItem.is_active || rawItem.tipe !== 'RAW') {
      throw new AppError(
        'VALIDATION_ERROR',
        'item_raw_id harus merujuk ke item RAW yang aktif.',
        400,
      );
    }
    if (!fgItem || !fgItem.is_active || fgItem.tipe !== 'FG') {
      throw new AppError(
        'VALIDATION_ERROR',
        'item_fg_id harus merujuk ke item FG yang aktif.',
        400,
      );
    }

    const batchNo = await generateNextBatchNo(tx);

    const inserted = await tx<RawBatchRow[]>`
      INSERT INTO public.job_batches (
        batch_no, item_raw_id, item_fg_id, qty_kirim,
        status, requested_by, requested_at, created_by, due_at, catatan, idempotency_key
      ) VALUES (
        ${batchNo},
        ${body.item_raw_id},
        ${body.item_fg_id},
        ${body.qty_kirim},
        'REQUESTED',
        ${user.id},
        NOW(),
        ${user.id},
        ${dueAtIso}::timestamptz,
        ${body.catatan ?? null},
        ${idempotencyKey}
      )
      RETURNING *
    `;
    const batch = inserted[0]!;

    await tx`
      INSERT INTO public.movement_logs (
        batch_id, tahap, qty_input, user_id, catatan, idempotency_key
      ) VALUES (
        ${batch.id},
        'REQUESTED',
        ${body.qty_kirim},
        ${user.id},
        ${body.catatan ?? 'Permintaan bahan diajukan oleh penerima.'},
        ${`${idempotencyKey}:REQUESTED`}
      )
    `;

    return {
      data: {
        id: batch.id,
        batch_no: batch.batch_no,
        qr_token: batch.qr_token,
        status: batch.status,
        discrepancy_status: batch.discrepancy_status,
        qty_kirim: Number(batch.qty_kirim),
        sent_at: batch.sent_at,
        due_at: batch.due_at,
      },
    };
  });
});

// ---------------------------------------------------------------------------
// POST /api/batches/:id/dispatch — Pengirim Memenuhi Request -> DIKIRIM
// ---------------------------------------------------------------------------
batchRoutes.post('/:id/dispatch', requireRole('pengirim'), async (c) => {
  const user = c.get('user');
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, DispatchBatchSchema);

  return executeIdempotent(c, user.id, body, 200, async (tx, idempotencyKey) => {
    const batch = await lockBatchForUpdate(tx, id);
    assertNotClosed(batch);

    if (batch.status !== 'REQUESTED') {
      throw new AppError(
        'INVALID_TRANSITION',
        `Batch berstatus ${batch.status}; dispatch hanya berlaku pada status REQUESTED.`,
        409,
      );
    }

    const nextQty = body.qty_kirim ?? Number(batch.qty_kirim);
    const updated = await tx<RawBatchRow[]>`
      UPDATE public.job_batches
      SET status = 'DIKIRIM',
          qty_kirim = ${nextQty},
          created_by = ${user.id},
          sent_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;

    await tx`
      INSERT INTO public.movement_logs (
        batch_id, tahap, qty_input, user_id, catatan, idempotency_key
      ) VALUES (
        ${id},
        'DIKIRIM',
        ${nextQty},
        ${user.id},
        ${body.catatan ?? 'Permintaan bahan disiapkan dan dikirim oleh gudang.'},
        ${idempotencyKey}
      )
    `;

    return { data: updated[0]! };
  });
});

// ---------------------------------------------------------------------------
// POST /api/batches — Phase 1: Buat Batch + Log DIKIRIM (pengirim)
// ---------------------------------------------------------------------------
batchRoutes.post('/', requireRole('pengirim'), async (c) => {
  const user = c.get('user');
  const body = await parseJsonBody(c, CreateBatchSchema);

  if (body.item_raw_id === body.item_fg_id) {
    throw new AppError(
      'VALIDATION_ERROR',
      'Item bahan mentah (RAW) dan barang jadi (FG) tidak boleh sama.',
      400,
    );
  }

  const env = getEnv();
  const dueAtIso =
    body.due_at ??
    new Date(Date.now() + env.DEFAULT_SLA_HOURS * 3600 * 1000).toISOString();

  return executeIdempotent(c, user.id, body, 201, async (tx, idempotencyKey) => {
    const items = await tx<{ id: string; tipe: string; is_active: boolean }[]>`
      SELECT id, tipe, is_active
      FROM public.items
      WHERE id IN (${body.item_raw_id}, ${body.item_fg_id})
    `;
    const rawItem = items.find((i) => i.id === body.item_raw_id);
    const fgItem = items.find((i) => i.id === body.item_fg_id);

    if (!rawItem || !rawItem.is_active || rawItem.tipe !== 'RAW') {
      throw new AppError(
        'VALIDATION_ERROR',
        'item_raw_id harus merujuk ke item RAW yang aktif.',
        400,
      );
    }
    if (!fgItem || !fgItem.is_active || fgItem.tipe !== 'FG') {
      throw new AppError(
        'VALIDATION_ERROR',
        'item_fg_id harus merujuk ke item FG yang aktif.',
        400,
      );
    }

    const batchNo = await generateNextBatchNo(tx);

    const inserted = await tx<RawBatchRow[]>`
      INSERT INTO public.job_batches (
        batch_no, item_raw_id, item_fg_id, qty_kirim,
        created_by, due_at, catatan, idempotency_key
      ) VALUES (
        ${batchNo},
        ${body.item_raw_id},
        ${body.item_fg_id},
        ${body.qty_kirim},
        ${user.id},
        ${dueAtIso}::timestamptz,
        ${body.catatan ?? null},
        ${idempotencyKey}
      )
      RETURNING *
    `;
    const batch = inserted[0]!;

    await tx`
      INSERT INTO public.movement_logs (
        batch_id, tahap, qty_input, user_id, catatan, idempotency_key
      ) VALUES (
        ${batch.id},
        'DIKIRIM',
        ${body.qty_kirim},
        ${user.id},
        ${body.catatan ?? 'Batch pengiriman dibuat.'},
        ${`${idempotencyKey}:DIKIRIM`}
      )
    `;

    return {
      data: {
        id: batch.id,
        batch_no: batch.batch_no,
        qr_token: batch.qr_token,
        status: batch.status,
        discrepancy_status: batch.discrepancy_status,
        qty_kirim: Number(batch.qty_kirim),
        sent_at: batch.sent_at,
        due_at: batch.due_at,
        qr_pdf_url: `/api/batches/${batch.id}/qr-pdf`,
      },
    };
  });
});

// ---------------------------------------------------------------------------
// GET /api/batches — Daftar Batch (v_qcc_batch_summary)
// ---------------------------------------------------------------------------
batchRoutes.get('/', async (c) => {
  const user = c.get('user');
  const query = parseQuery(c, ListBatchesQuerySchema);
  const sql = getSql();
  const offset = (query.page - 1) * query.limit;

  const ownerFilter = user.role === 'pengirim' ? user.id : null;
  const fromTs = query.from ? `${query.from}T00:00:00+07:00` : null;
  const toTs = query.to ? `${query.to}T23:59:59.999+07:00` : null;
  const monthFilter = query.month ?? null;
  const itemIdFilter = query.item_id ?? null;
  const searchPattern = query.search ? `%${query.search}%` : null;

  const [rows, countRows] = await Promise.all([
    query.sort === 'due_at_asc'
      ? sql<BatchSummaryRow[]>`
          SELECT *
          FROM public.v_qcc_batch_summary
          WHERE (${ownerFilter}::uuid IS NULL OR created_by = ${ownerFilter} OR status = 'REQUESTED')
            AND (${query.status ?? null}::varchar IS NULL OR status = ${query.status ?? null})
            AND (${query.discrepancy_status ?? null}::varchar IS NULL OR discrepancy_status = ${query.discrepancy_status ?? null})
            AND (${query.overdue ?? null}::boolean IS NULL OR is_overdue = ${query.overdue ?? null})
            AND (${fromTs}::timestamptz IS NULL OR sent_at >= ${fromTs}::timestamptz)
            AND (${toTs}::timestamptz IS NULL OR sent_at <= ${toTs}::timestamptz)
            AND (${monthFilter}::text IS NULL OR TO_CHAR(sent_at AT TIME ZONE 'Asia/Jakarta', 'YYYY-MM') = ${monthFilter})
            AND (${itemIdFilter}::uuid IS NULL OR item_raw_id = ${itemIdFilter} OR item_fg_id = ${itemIdFilter})
            AND (
              ${searchPattern}::text IS NULL
              OR batch_no ILIKE ${searchPattern}
              OR raw_kode_part ILIKE ${searchPattern}
              OR raw_nama_item ILIKE ${searchPattern}
              OR fg_kode_part ILIKE ${searchPattern}
              OR fg_nama_item ILIKE ${searchPattern}
              OR created_by_name ILIKE ${searchPattern}
              OR COALESCE(created_by_lokasi, '') ILIKE ${searchPattern}
              OR COALESCE(requested_by_name, '') ILIKE ${searchPattern}
              OR COALESCE(requested_by_lokasi, '') ILIKE ${searchPattern}
              OR COALESCE(received_by_name, '') ILIKE ${searchPattern}
              OR COALESCE(received_by_lokasi, '') ILIKE ${searchPattern}
              OR COALESCE(processed_by_name, '') ILIKE ${searchPattern}
            )
          ORDER BY due_at ASC
          LIMIT ${query.limit}
          OFFSET ${offset}
        `
      : sql<BatchSummaryRow[]>`
          SELECT *
          FROM public.v_qcc_batch_summary
          WHERE (${ownerFilter}::uuid IS NULL OR created_by = ${ownerFilter} OR status = 'REQUESTED')
            AND (${query.status ?? null}::varchar IS NULL OR status = ${query.status ?? null})
            AND (${query.discrepancy_status ?? null}::varchar IS NULL OR discrepancy_status = ${query.discrepancy_status ?? null})
            AND (${query.overdue ?? null}::boolean IS NULL OR is_overdue = ${query.overdue ?? null})
            AND (${fromTs}::timestamptz IS NULL OR sent_at >= ${fromTs}::timestamptz)
            AND (${toTs}::timestamptz IS NULL OR sent_at <= ${toTs}::timestamptz)
            AND (${monthFilter}::text IS NULL OR TO_CHAR(sent_at AT TIME ZONE 'Asia/Jakarta', 'YYYY-MM') = ${monthFilter})
            AND (${itemIdFilter}::uuid IS NULL OR item_raw_id = ${itemIdFilter} OR item_fg_id = ${itemIdFilter})
            AND (
              ${searchPattern}::text IS NULL
              OR batch_no ILIKE ${searchPattern}
              OR raw_kode_part ILIKE ${searchPattern}
              OR raw_nama_item ILIKE ${searchPattern}
              OR fg_kode_part ILIKE ${searchPattern}
              OR fg_nama_item ILIKE ${searchPattern}
              OR created_by_name ILIKE ${searchPattern}
              OR COALESCE(created_by_lokasi, '') ILIKE ${searchPattern}
              OR COALESCE(requested_by_name, '') ILIKE ${searchPattern}
              OR COALESCE(requested_by_lokasi, '') ILIKE ${searchPattern}
              OR COALESCE(received_by_name, '') ILIKE ${searchPattern}
              OR COALESCE(received_by_lokasi, '') ILIKE ${searchPattern}
              OR COALESCE(processed_by_name, '') ILIKE ${searchPattern}
            )
          ORDER BY sent_at DESC
          LIMIT ${query.limit}
          OFFSET ${offset}
        `,
    sql<{ total: string }[]>`
      SELECT COUNT(*)::text AS total
      FROM public.v_qcc_batch_summary
      WHERE (${ownerFilter}::uuid IS NULL OR created_by = ${ownerFilter} OR status = 'REQUESTED')
        AND (${query.status ?? null}::varchar IS NULL OR status = ${query.status ?? null})
        AND (${query.discrepancy_status ?? null}::varchar IS NULL OR discrepancy_status = ${query.discrepancy_status ?? null})
        AND (${query.overdue ?? null}::boolean IS NULL OR is_overdue = ${query.overdue ?? null})
        AND (${fromTs}::timestamptz IS NULL OR sent_at >= ${fromTs}::timestamptz)
        AND (${toTs}::timestamptz IS NULL OR sent_at <= ${toTs}::timestamptz)
        AND (${monthFilter}::text IS NULL OR TO_CHAR(sent_at AT TIME ZONE 'Asia/Jakarta', 'YYYY-MM') = ${monthFilter})
        AND (${itemIdFilter}::uuid IS NULL OR item_raw_id = ${itemIdFilter} OR item_fg_id = ${itemIdFilter})
        AND (
          ${searchPattern}::text IS NULL
          OR batch_no ILIKE ${searchPattern}
          OR raw_kode_part ILIKE ${searchPattern}
          OR raw_nama_item ILIKE ${searchPattern}
          OR fg_kode_part ILIKE ${searchPattern}
          OR fg_nama_item ILIKE ${searchPattern}
          OR created_by_name ILIKE ${searchPattern}
          OR COALESCE(created_by_lokasi, '') ILIKE ${searchPattern}
          OR COALESCE(requested_by_name, '') ILIKE ${searchPattern}
          OR COALESCE(requested_by_lokasi, '') ILIKE ${searchPattern}
          OR COALESCE(received_by_name, '') ILIKE ${searchPattern}
          OR COALESCE(received_by_lokasi, '') ILIKE ${searchPattern}
          OR COALESCE(processed_by_name, '') ILIKE ${searchPattern}
        )
    `,
  ]);

  const total = Number(countRows[0]?.total ?? '0');
  return ok(c, rows, { page: query.page, limit: query.limit, total });
});

// ---------------------------------------------------------------------------
// GET /api/batches/:id — Detail Batch + Kronologi movement_logs
// ---------------------------------------------------------------------------
batchRoutes.get('/:id', async (c) => {
  const user = c.get('user');
  const id = parseUuidParam(c, 'id');
  const sql = getSql();

  const batchRows = await sql<BatchSummaryRow[]>`
    SELECT *
    FROM public.v_qcc_batch_summary
    WHERE id = ${id}
    LIMIT 1
  `;
  const batch = batchRows[0];
  if (!batch) {
    throw new AppError('NOT_FOUND', 'Batch tidak ditemukan.', 404);
  }
  if (
    user.role === 'pengirim' &&
    batch.created_by !== user.id &&
    batch.status !== 'REQUESTED'
  ) {
    throw new AppError(
      'FORBIDDEN_ROLE',
      'Anda tidak memiliki akses untuk melihat batch ini.',
      403,
    );
  }

  const logs = await sql`
    SELECT
      ml.id, ml.batch_id, ml.tahap, ml.qty_input, ml.qty_ng, ml.qty_sisa,
      ml.user_id, u.name AS actor_name,
      ml.approved_by, ap.name AS approver_name,
      ml.waktu_scan, ml.catatan, ml.foto_bukti, ml.payload_diff, ml.created_at
    FROM public.movement_logs ml
    JOIN public.users u ON u.id = ml.user_id
    LEFT JOIN public.users ap ON ap.id = ml.approved_by
    WHERE ml.batch_id = ${id}
    ORDER BY ml.waktu_scan DESC, ml.created_at DESC
  `;

  return ok(c, { batch, logs });
});

// ---------------------------------------------------------------------------
// GET /api/batches/:id/qr-pdf — Cetak Label QR 50x50 mm / A4 Grid
// ---------------------------------------------------------------------------
const QrPdfQuerySchema = z.object({
  layout: z.enum(['label_50x50', 'a4_grid']).default('label_50x50'),
});

batchRoutes.get('/:id/qr-pdf', requireRole('pengirim', 'leader'), async (c) => {
  const user = c.get('user');
  const id = parseUuidParam(c, 'id');
  const query = parseQuery(c, QrPdfQuerySchema);
  const sql = getSql();

  const rows = await sql<BatchSummaryRow[]>`
    SELECT *
    FROM public.v_qcc_batch_summary
    WHERE id = ${id}
    LIMIT 1
  `;
  const batch = rows[0];
  if (!batch) {
    throw new AppError('NOT_FOUND', 'Batch tidak ditemukan.', 404);
  }
  if (user.role === 'pengirim' && batch.created_by !== user.id) {
    throw new AppError(
      'FORBIDDEN_ROLE',
      'Anda tidak memiliki akses untuk mencetak label batch ini.',
      403,
    );
  }

  const pdfBuffer = await buildQrLabelPdf(
    {
      batchNo: batch.batch_no,
      qrToken: batch.qr_token,
      rawKodePart: batch.raw_kode_part,
      fgKodePart: batch.fg_kode_part,
    },
    query.layout as QrPdfLayout,
  );

  return new Response(new Uint8Array(pdfBuffer), {
    status: 200,
    headers: {
      'Content-Type': 'application/pdf',
      'Content-Disposition': `inline; filename="QR-${batch.batch_no}.pdf"`,
    },
  });
});

// ---------------------------------------------------------------------------
// POST /api/batches/:id/receive — Phase 2: Terima Bahan (penerima)
// ---------------------------------------------------------------------------
batchRoutes.post('/:id/receive', requireRole('penerima'), async (c) => {
  const user = c.get('user');
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, ReceiveBatchSchema);

  return executeIdempotent(c, user.id, body, 200, async (tx, idempotencyKey) => {
    const batch = await lockBatchForUpdate(tx, id);
    assertNotClosed(batch);
    assertNotOpenDiscrepancy(batch);

    if (batch.status !== 'DIKIRIM') {
      throw new AppError(
        'INVALID_TRANSITION',
        `Batch berstatus ${batch.status}; konfirmasi terima hanya berlaku pada status DIKIRIM.`,
        409,
      );
    }

    const qtyKirim = Number(batch.qty_kirim);
    if (toScaledMillis(body.qty_diterima) !== toScaledMillis(qtyKirim)) {
      throw new AppError(
        'INVALID_TRANSITION',
        `Kuantitas terima (${body.qty_diterima}) tidak cocok dengan qty kirim (${qtyKirim}). Ajukan Flag Selisih dengan foto bukti.`,
        422,
        { qty_kirim: qtyKirim, qty_diterima: body.qty_diterima, stage: 'PENERIMAAN' },
      );
    }

    const updated = await tx<RawBatchRow[]>`
      UPDATE public.job_batches
      SET status = 'DITERIMA',
          qty_diterima = ${body.qty_diterima},
          received_by = ${user.id},
          received_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;

    await tx`
      INSERT INTO public.movement_logs (
        batch_id, tahap, qty_input, user_id, catatan, idempotency_key
      ) VALUES (
        ${id},
        'DITERIMA',
        ${body.qty_diterima},
        ${user.id},
        ${body.catatan ?? 'Bahan diterima sesuai kuantitas kirim.'},
        ${idempotencyKey}
      )
    `;

    return { data: updated[0]! };
  });
});

// ---------------------------------------------------------------------------
// POST /api/batches/:id/convert — Phase 3: Hasil Produksi & Material Balance
// ---------------------------------------------------------------------------
batchRoutes.post('/:id/convert', requireRole('penerima'), async (c) => {
  const user = c.get('user');
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, ConvertBatchSchema);

  return executeIdempotent(c, user.id, body, 200, async (tx, idempotencyKey) => {
    const batch = await lockBatchForUpdate(tx, id);
    assertNotClosed(batch);
    assertNotOpenDiscrepancy(batch);

    if (batch.status !== 'DITERIMA') {
      throw new AppError(
        'INVALID_TRANSITION',
        `Batch berstatus ${batch.status}; input konversi hanya berlaku pada status DITERIMA.`,
        409,
      );
    }
    if (batch.qty_diterima === null) {
      throw new AppError(
        'INVALID_TRANSITION',
        'Kuantitas penerimaan belum tercatat pada batch ini.',
        409,
      );
    }

    const fgRows = await tx<
      { rasio_konversi: string | number; tolerance_loss_pct: string | number }[]
    >`
      SELECT rasio_konversi, tolerance_loss_pct
      FROM public.items
      WHERE id = ${batch.item_fg_id}
      LIMIT 1
    `;
    const fgItem = fgRows[0];
    if (!fgItem) {
      throw new AppError('NOT_FOUND', 'Master item FG tidak ditemukan.', 404);
    }

    const mb = evaluateMaterialBalance({
      qtyDiterima: Number(batch.qty_diterima),
      qtyJadi: body.qty_jadi,
      qtyNg: body.qty_ng,
      qtySisa: body.qty_sisa,
      rasioKonversi: Number(fgItem.rasio_konversi),
      toleranceLossPct: Number(fgItem.tolerance_loss_pct),
    });

    if (!mb.isWithinTolerance) {
      const reason = mb.isNegativeAnomaly
        ? `Anomali negatif: total RAW terhitung (${mb.totalRawTerhitung}) melebihi qty diterima (${Number(batch.qty_diterima)}). Wajib ajukan Flag Selisih dengan foto bukti.`
        : `Selisih bahan mentah (${mb.selisihRaw}) melebihi batas toleransi (${mb.batasToleransiRaw}). Wajib ajukan Flag Selisih dengan foto bukti.`;
      throw new AppError('MATERIAL_BALANCE_EXCEEDED', reason, 422, {
        total_raw_terhitung: mb.totalRawTerhitung,
        selisih_raw: mb.selisihRaw,
        batas_toleransi_raw: mb.batasToleransiRaw,
        is_negative_anomaly: mb.isNegativeAnomaly,
      });
    }

    const updated = await tx<RawBatchRow[]>`
      UPDATE public.job_batches
      SET status = 'SELESAI_PROSES',
          qty_jadi = ${body.qty_jadi},
          qty_ng = ${body.qty_ng},
          qty_sisa = ${body.qty_sisa},
          processed_by = ${user.id},
          processed_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;

    const diffPayload = {
      total_raw_terhitung: mb.totalRawTerhitung,
      selisih_raw: mb.selisihRaw,
      batas_toleransi_raw: mb.batasToleransiRaw,
      yield_pct: mb.yieldPct,
    };

    await tx`
      INSERT INTO public.movement_logs (
        batch_id, tahap, qty_input, qty_ng, qty_sisa,
        user_id, catatan, payload_diff, idempotency_key
      ) VALUES (
        ${id},
        'SELESAI_PROSES',
        ${body.qty_jadi},
        ${body.qty_ng},
        ${body.qty_sisa},
        ${user.id},
        ${body.catatan ?? 'Konversi selesai dan lulus material balance.'},
        ${JSON.stringify(diffPayload)}::jsonb,
        ${idempotencyKey}
      )
    `;

    return {
      data: {
        batch: updated[0]!,
        material_balance: diffPayload,
      },
    };
  });
});

// ---------------------------------------------------------------------------
// POST /api/batches/:id/return — Phase 4a: Kirim Balik Barang Jadi (penerima)
// ---------------------------------------------------------------------------
batchRoutes.post('/:id/return', requireRole('penerima'), async (c) => {
  const user = c.get('user');
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, ReturnBatchSchema);

  return executeIdempotent(c, user.id, body, 200, async (tx, idempotencyKey) => {
    const batch = await lockBatchForUpdate(tx, id);
    assertNotClosed(batch);
    assertNotOpenDiscrepancy(batch);

    if (batch.status !== 'SELESAI_PROSES') {
      throw new AppError(
        'INVALID_TRANSITION',
        `Batch berstatus ${batch.status}; kirim balik hanya berlaku pada status SELESAI_PROSES.`,
        409,
      );
    }

    const updated = await tx<RawBatchRow[]>`
      UPDATE public.job_batches
      SET status = 'DIKIRIM_BALIK',
          returned_by = ${user.id},
          returned_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;

    await tx`
      INSERT INTO public.movement_logs (
        batch_id, tahap, qty_input, user_id, catatan, idempotency_key
      ) VALUES (
        ${id},
        'DIKIRIM_BALIK',
        ${batch.qty_jadi !== null ? Number(batch.qty_jadi) : null},
        ${user.id},
        ${body.catatan ?? 'Barang jadi dikirim kembali ke gudang asal.'},
        ${idempotencyKey}
      )
    `;

    return { data: updated[0]! };
  });
});

// ---------------------------------------------------------------------------
// POST /api/batches/:id/close — Phase 4b: Terima Balik & Kunci Batch (pengirim)
// ---------------------------------------------------------------------------
batchRoutes.post('/:id/close', requireRole('pengirim'), async (c) => {
  const user = c.get('user');
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, CloseBatchSchema);

  return executeIdempotent(c, user.id, body, 200, async (tx, idempotencyKey) => {
    const batch = await lockBatchForUpdate(tx, id);
    assertNotClosed(batch);
    assertNotOpenDiscrepancy(batch);

    if (batch.created_by !== user.id) {
      throw new AppError(
        'FORBIDDEN_ROLE',
        'Hanya pengirim pembuat batch yang dapat menutup batch ini.',
        403,
      );
    }
    if (batch.status !== 'DIKIRIM_BALIK') {
      throw new AppError(
        'INVALID_TRANSITION',
        `Batch berstatus ${batch.status}; terima balik hanya berlaku pada status DIKIRIM_BALIK.`,
        409,
      );
    }
    if (batch.qty_jadi === null) {
      throw new AppError(
        'INVALID_TRANSITION',
        'Kuantitas barang jadi belum tercatat pada batch ini.',
        409,
      );
    }

    const qtyJadi = Number(batch.qty_jadi);
    if (toScaledMillis(body.qty_terima_balik) !== toScaledMillis(qtyJadi)) {
      throw new AppError(
        'INVALID_TRANSITION',
        `Kuantitas terima balik (${body.qty_terima_balik}) tidak cocok dengan qty jadi (${qtyJadi}). Ajukan Flag Selisih dengan foto bukti.`,
        422,
        {
          qty_jadi: qtyJadi,
          qty_terima_balik: body.qty_terima_balik,
          stage: 'TERIMA_BALIK',
        },
      );
    }

    const updated = await tx<RawBatchRow[]>`
      UPDATE public.job_batches
      SET status = 'CLOSED',
          qty_terima_balik = ${body.qty_terima_balik},
          closed_by = ${user.id},
          closed_at = NOW()
      WHERE id = ${id}
      RETURNING *
    `;

    await tx`
      INSERT INTO public.movement_logs (
        batch_id, tahap, qty_input, user_id, catatan, idempotency_key
      ) VALUES (
        ${id},
        'CLOSED',
        ${body.qty_terima_balik},
        ${user.id},
        ${body.catatan ?? 'Barang jadi diterima sesuai dan batch ditutup.'},
        ${idempotencyKey}
      )
    `;

    return { data: updated[0]! };
  });
});

// ---------------------------------------------------------------------------
// POST /api/batches/:id/discrepancy — FLAG_SELISIH (Wajib Alasan + Foto Bukti)
// ---------------------------------------------------------------------------
batchRoutes.post(
  '/:id/discrepancy',
  requireRole('pengirim', 'penerima'),
  async (c) => {
    const user = c.get('user');
    const id = parseUuidParam(c, 'id');
    const body = await parseJsonBody(c, DiscrepancySchema);

    const trimmedNote = body.catatan?.trim() ?? '';
    const trimmedPhoto = body.foto_bukti?.trim() ?? '';
    if (!trimmedNote || !trimmedPhoto) {
      throw new AppError(
        'MISSING_EVIDENCE',
        'Flag Selisih wajib menyertakan alasan (catatan) dan foto bukti.',
        400,
      );
    }
    const safePhotoPath = sanitizeStoragePath(trimmedPhoto);

    // Validasi role terhadap stage
    if (
      (body.stage === 'PENERIMAAN' || body.stage === 'KONVERSI') &&
      user.role !== 'penerima'
    ) {
      throw new AppError(
        'FORBIDDEN_ROLE',
        'Hanya penerima yang dapat melaporkan Flag Selisih pada tahap ini.',
        403,
      );
    }
    if (body.stage === 'TERIMA_BALIK' && user.role !== 'pengirim') {
      throw new AppError(
        'FORBIDDEN_ROLE',
        'Hanya pengirim yang dapat melaporkan Flag Selisih pada tahap TERIMA_BALIK.',
        403,
      );
    }

    return executeIdempotent(c, user.id, body, 200, async (tx, idempotencyKey) => {
      const batch = await lockBatchForUpdate(tx, id);
      assertNotClosed(batch);

      if (body.stage === 'TERIMA_BALIK' && batch.created_by !== user.id) {
        throw new AppError(
          'FORBIDDEN_ROLE',
          'Hanya pengirim pembuat batch yang dapat melaporkan selisih terima balik.',
          403,
        );
      }

      const expectedStatus: Record<DiscrepancyStage, BatchStatus> = {
        PENERIMAAN: 'DIKIRIM',
        KONVERSI: 'DITERIMA',
        TERIMA_BALIK: 'DIKIRIM_BALIK',
      };
      if (batch.status !== expectedStatus[body.stage]) {
        throw new AppError(
          'INVALID_TRANSITION',
          `Flag Selisih tahap ${body.stage} hanya diizinkan pada status ${expectedStatus[body.stage]} (saat ini: ${batch.status}).`,
          409,
        );
      }

      // Status batch TETAP tertahan di fase saat ini (processed_at tetap NULL pada KONVERSI)
      const nextQtyJadi =
        body.stage === 'KONVERSI' && body.qty_input !== undefined
          ? body.qty_input
          : batch.qty_jadi !== null
            ? Number(batch.qty_jadi)
            : null;
      const nextQtyNg =
        body.stage === 'KONVERSI' && body.qty_ng !== undefined
          ? body.qty_ng
          : batch.qty_ng !== null
            ? Number(batch.qty_ng)
            : null;
      const nextQtySisa =
        body.stage === 'KONVERSI' && body.qty_sisa !== undefined
          ? body.qty_sisa
          : batch.qty_sisa !== null
            ? Number(batch.qty_sisa)
            : null;

      const updated = await tx<RawBatchRow[]>`
        UPDATE public.job_batches
        SET discrepancy_status = 'OPEN',
            discrepancy_stage = ${body.stage},
            qty_jadi = ${nextQtyJadi},
            qty_ng = ${nextQtyNg},
            qty_sisa = ${nextQtySisa}
        WHERE id = ${id}
        RETURNING *
      `;

      const diffPayload = {
        stage: body.stage,
        qty_input: body.qty_input ?? null,
        qty_ng: body.qty_ng ?? null,
        qty_sisa: body.qty_sisa ?? null,
      };

      await tx`
        INSERT INTO public.movement_logs (
          batch_id, tahap, qty_input, qty_ng, qty_sisa,
          user_id, catatan, foto_bukti, payload_diff, idempotency_key
        ) VALUES (
          ${id},
          'FLAG_SELISIH',
          ${body.qty_input ?? null},
          ${body.qty_ng ?? null},
          ${body.qty_sisa ?? null},
          ${user.id},
          ${trimmedNote},
          ${safePhotoPath},
          ${JSON.stringify(diffPayload)}::jsonb,
          ${idempotencyKey}
        )
      `;

      return { data: updated[0]! };
    });
  },
);

// ---------------------------------------------------------------------------
// POST /api/batches/:id/approve — Approval Resolusi / Koreksi Leader
// ---------------------------------------------------------------------------
batchRoutes.post('/:id/approve', requireRole('leader'), async (c) => {
  const user = c.get('user');
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, ApproveBatchSchema);

  return executeIdempotent(c, user.id, body, 200, async (tx, idempotencyKey) => {
    const batch = await lockBatchForUpdate(tx, id);
    const adj = body.adjustments ?? {};

    const beforeSnapshot = {
      status: batch.status,
      discrepancy_status: batch.discrepancy_status,
      discrepancy_stage: batch.discrepancy_stage,
      qty_diterima: batch.qty_diterima !== null ? Number(batch.qty_diterima) : null,
      qty_jadi: batch.qty_jadi !== null ? Number(batch.qty_jadi) : null,
      qty_ng: batch.qty_ng !== null ? Number(batch.qty_ng) : null,
      qty_sisa: batch.qty_sisa !== null ? Number(batch.qty_sisa) : null,
      qty_terima_balik:
        batch.qty_terima_balik !== null ? Number(batch.qty_terima_balik) : null,
    };

    const nextQtyDiterima =
      adj.qty_diterima ??
      (batch.qty_diterima !== null ? Number(batch.qty_diterima) : null);
    const nextQtyJadi =
      adj.qty_jadi ?? (batch.qty_jadi !== null ? Number(batch.qty_jadi) : null);
    const nextQtyNg =
      adj.qty_ng ?? (batch.qty_ng !== null ? Number(batch.qty_ng) : null);
    const nextQtySisa =
      adj.qty_sisa ?? (batch.qty_sisa !== null ? Number(batch.qty_sisa) : null);
    const nextQtyTerimaBalik =
      adj.qty_terima_balik ??
      (batch.qty_terima_balik !== null ? Number(batch.qty_terima_balik) : null);

    let updated: RawBatchRow;

    if (body.action === 'CLOSED_ADJUSTMENT') {
      if (batch.status !== 'CLOSED') {
        throw new AppError(
          'INVALID_TRANSITION',
          'Aksi CLOSED_ADJUSTMENT hanya berlaku untuk batch berstatus CLOSED.',
          409,
        );
      }

      // WAJIB: SET LOCAL hanya untuk transaksi aktif (aman pada Transaction Pooler)
      await enableLeaderAdjustmentInTx(tx);

      const rows = await tx<RawBatchRow[]>`
        UPDATE public.job_batches
        SET qty_diterima = ${nextQtyDiterima},
            qty_jadi = ${nextQtyJadi},
            qty_ng = ${nextQtyNg},
            qty_sisa = ${nextQtySisa},
            qty_terima_balik = ${nextQtyTerimaBalik}
        WHERE id = ${id}
        RETURNING *
      `;
      updated = rows[0]!;
    } else {
      assertNotClosed(batch);
      if (batch.discrepancy_status !== 'OPEN') {
        throw new AppError(
          'INVALID_TRANSITION',
          'Batch tidak memiliki Flag Selisih berstatus OPEN untuk disetujui.',
          409,
        );
      }

      if (body.action === 'RESOLVE_ONLY') {
        // Status tetap di fase saat ini; operator wajib submit ulang angka yang benar
        const rows = await tx<RawBatchRow[]>`
          UPDATE public.job_batches
          SET discrepancy_status = 'RESOLVED',
              qty_diterima = ${nextQtyDiterima},
              qty_jadi = ${batch.status === 'DITERIMA' && adj.qty_jadi === undefined ? null : nextQtyJadi},
              qty_ng = ${batch.status === 'DITERIMA' && adj.qty_ng === undefined ? null : nextQtyNg},
              qty_sisa = ${batch.status === 'DITERIMA' && adj.qty_sisa === undefined ? null : nextQtySisa},
              qty_terima_balik = ${nextQtyTerimaBalik}
          WHERE id = ${id}
          RETURNING *
        `;
        updated = rows[0]!;
      } else {
        // RESOLVE_AND_ADVANCE (default): memajukan status 1 tahap sesuai discrepancy_stage
        let nextStatus: BatchStatus = batch.status;
        if (batch.discrepancy_stage === 'PENERIMAAN') {
          if (nextQtyDiterima === null) {
            throw new AppError(
              'VALIDATION_ERROR',
              'adjustments.qty_diterima wajib diisi untuk memajukan batch ke DITERIMA.',
              400,
            );
          }
          nextStatus = 'DITERIMA';
          const rows = await tx<RawBatchRow[]>`
            UPDATE public.job_batches
            SET status = ${nextStatus},
                discrepancy_status = 'RESOLVED',
                qty_diterima = ${nextQtyDiterima},
                received_by = COALESCE(received_by, ${user.id}),
                received_at = COALESCE(received_at, NOW())
            WHERE id = ${id}
            RETURNING *
          `;
          updated = rows[0]!;
        } else if (batch.discrepancy_stage === 'KONVERSI') {
          if (nextQtyJadi === null || nextQtyNg === null || nextQtySisa === null) {
            throw new AppError(
              'VALIDATION_ERROR',
              'qty_jadi, qty_ng, dan qty_sisa wajib tersedia untuk memajukan batch ke SELESAI_PROSES.',
              400,
            );
          }
          nextStatus = 'SELESAI_PROSES';
          const rows = await tx<RawBatchRow[]>`
            UPDATE public.job_batches
            SET status = ${nextStatus},
                discrepancy_status = 'RESOLVED',
                qty_jadi = ${nextQtyJadi},
                qty_ng = ${nextQtyNg},
                qty_sisa = ${nextQtySisa},
                processed_by = COALESCE(processed_by, ${user.id}),
                processed_at = COALESCE(processed_at, NOW())
            WHERE id = ${id}
            RETURNING *
          `;
          updated = rows[0]!;
        } else if (batch.discrepancy_stage === 'TERIMA_BALIK') {
          if (nextQtyTerimaBalik === null) {
            throw new AppError(
              'VALIDATION_ERROR',
              'adjustments.qty_terima_balik wajib diisi untuk menutup batch ke CLOSED.',
              400,
            );
          }
          nextStatus = 'CLOSED';
          const rows = await tx<RawBatchRow[]>`
            UPDATE public.job_batches
            SET status = ${nextStatus},
                discrepancy_status = 'RESOLVED',
                qty_terima_balik = ${nextQtyTerimaBalik},
                closed_by = COALESCE(closed_by, ${user.id}),
                closed_at = COALESCE(closed_at, NOW())
            WHERE id = ${id}
            RETURNING *
          `;
          updated = rows[0]!;
        } else {
          throw new AppError(
            'INVALID_TRANSITION',
            'Tahap discrepancy tidak valid untuk RESOLVE_AND_ADVANCE.',
            409,
          );
        }
      }
    }

    const afterSnapshot = {
      status: updated.status,
      discrepancy_status: updated.discrepancy_status,
      discrepancy_stage: updated.discrepancy_stage,
      qty_diterima:
        updated.qty_diterima !== null ? Number(updated.qty_diterima) : null,
      qty_jadi: updated.qty_jadi !== null ? Number(updated.qty_jadi) : null,
      qty_ng: updated.qty_ng !== null ? Number(updated.qty_ng) : null,
      qty_sisa: updated.qty_sisa !== null ? Number(updated.qty_sisa) : null,
      qty_terima_balik:
        updated.qty_terima_balik !== null
          ? Number(updated.qty_terima_balik)
          : null,
    };

    const payloadDiff = {
      action: body.action,
      before: beforeSnapshot,
      after: afterSnapshot,
    };

    await tx`
      INSERT INTO public.movement_logs (
        batch_id, tahap, qty_input, qty_ng, qty_sisa,
        user_id, approved_by, catatan, payload_diff, idempotency_key
      ) VALUES (
        ${id},
        'APPROVAL_KOREKSI',
        ${afterSnapshot.qty_jadi ?? afterSnapshot.qty_diterima ?? afterSnapshot.qty_terima_balik},
        ${afterSnapshot.qty_ng},
        ${afterSnapshot.qty_sisa},
        ${user.id},
        ${user.id},
        ${body.catatan},
        ${JSON.stringify(payloadDiff)}::jsonb,
        ${idempotencyKey}
      )
    `;

    return {
      data: {
        batch: updated,
        approval: payloadDiff,
      },
    };
  });
});
