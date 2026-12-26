import { Hono } from 'hono';
import { z } from 'zod';
import { getSql, type SqlTransaction } from '../db/client.js';
import { AppError } from '../lib/errors.js';
import { sendPushToRoles } from '../lib/fcm.js';
import { executeIdempotent } from '../lib/idempotency.js';
import { ok } from '../lib/response.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { parseJsonBody, parseQuery } from '../middleware/validate.js';
import type { AppVariables, StockBucket } from '../types/domain.js';

export const qcInspectionRoutes = new Hono<{ Variables: AppVariables }>();

qcInspectionRoutes.use('*', requireAuth);

const ListInspectionsQuerySchema = z.object({
  part_id: z.string().uuid().optional(),
  discrepancy_status: z.enum(['NONE', 'OPEN', 'RESOLVED']).optional(),
  shift: z.coerce.number().int().min(1).max(3).optional(),
  limit: z.coerce.number().int().min(1).max(100).default(50),
});

const CreateInspectionSchema = z
  .object({
    part_id: z.string().uuid('part_id wajib UUID valid'),
    shift: z.coerce.number().int().min(1).max(3).default(1),
    inspected_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
    qty_ok: z.coerce.number().int().min(0).default(0),
    qty_pending: z.coerce.number().int().min(0).default(0),
    qty_ng: z.coerce.number().int().min(0).default(0),
    qty_hatsu: z.coerce.number().int().min(0).default(0),
    defect_category_id: z.string().uuid().nullable().optional(),
    catatan: z.string().trim().max(1000).nullable().optional(),
    foto_bukti: z.string().trim().max(500).nullable().optional(),
    foto_bukti_list: z.array(z.string().trim().min(1).max(500)).max(10).optional(),
  })
  .refine(
    (d) => d.qty_ok + d.qty_pending + d.qty_ng + d.qty_hatsu > 0,
    { message: 'Minimal satu kuantitas hasil QC (OK/PENDING/NG/HATSU) harus > 0.' },
  );

const ResolveBucketSchema = z
  .object({
    part_id: z.string().uuid('part_id wajib UUID valid'),
    source_bucket: z.enum(['PENDING', 'HATSU']),
    qty_to_after_cek: z.coerce.number().int().min(0).default(0),
    qty_to_before: z.coerce.number().int().min(0).default(0),
    qty_to_ng: z.coerce.number().int().min(0).default(0),
    catatan: z
      .string()
      .trim()
      .min(5, 'Catatan keputusan Leader wajib diisi (min. 5 karakter)')
      .max(1000),
    foto_bukti: z.string().trim().max(500).nullable().optional(),
  })
  .refine(
    (d) => d.qty_to_after_cek + d.qty_to_before + d.qty_to_ng > 0,
    { message: 'Total kuantitas keputusan harus lebih dari 0.' },
  );

async function getLockedBucketBalance(
  tx: SqlTransaction,
  partId: string,
  bucket: StockBucket,
): Promise<{ bal: number; lotSize: number }> {
  // Kunci baris master fg_parts agar pembacaan & pemotongan saldo atomik (anti race-condition)
  const parts = await tx<{ id: string; lot_size: number; is_active: boolean }[]>`
    SELECT id, lot_size, is_active FROM public.fg_parts WHERE id = ${partId} FOR UPDATE
  `;
  if (!parts[0] || !parts[0].is_active) {
    throw new AppError('NOT_FOUND', 'Part FG tidak ditemukan atau nonaktif.', 404);
  }
  const rows = await tx<{ bal: number }[]>`
    SELECT COALESCE(SUM(qty_pcs_delta), 0)::int AS bal
    FROM public.stock_ledger
    WHERE part_id = ${partId} AND bucket = ${bucket}
  `;
  return { bal: Number(rows[0]?.bal ?? 0), lotSize: parts[0].lot_size };
}

qcInspectionRoutes.get('/', async (c) => {
  const query = parseQuery(c, ListInspectionsQuerySchema);
  const sql = getSql();

  const rows = await sql`
    SELECT
      qi.*,
      p.internal_code,
      p.part_no,
      p.part_name,
      p.lot_size,
      dc.name AS defect_category_name,
      u.name AS inspector_name,
      ua.name AS approver_name
    FROM public.qc_inspections qi
    JOIN public.fg_parts p ON p.id = qi.part_id
    LEFT JOIN public.defect_categories dc ON dc.id = qi.defect_category_id
    JOIN public.users u ON u.id = qi.inspector_id
    LEFT JOIN public.users ua ON ua.id = qi.approved_by
    WHERE (${query.part_id ?? null}::uuid IS NULL OR qi.part_id = ${query.part_id ?? null})
      AND (${query.discrepancy_status ?? null}::varchar IS NULL OR qi.discrepancy_status = ${query.discrepancy_status ?? null})
      AND (${query.shift ?? null}::smallint IS NULL OR qi.shift = ${query.shift ?? null})
    ORDER BY qi.created_at DESC
    LIMIT ${query.limit}
  `;

  return ok(c, rows);
});

qcInspectionRoutes.post(
  '/',
  requireRole('qc_operator', 'leader'),
  async (c) => {
    const user = c.get('user');
    const body = await parseJsonBody(c, CreateInspectionSchema);

    const photoList = Array.from(
      new Set([
        ...(body.foto_bukti_list ?? []),
        ...(body.foto_bukti ? [body.foto_bukti] : []),
      ]),
    );
    const primaryPhoto = photoList[0] ?? null;

    if (body.qty_ng > 0 && !body.defect_category_id) {
      throw new AppError(
        'VALIDATION_ERROR',
        'Kategori defect wajib dipilih apabila terdapat barang NG (reject).',
        400,
      );
    }
    if ((body.qty_ng > 0 || body.qty_pending > 0) && photoList.length === 0) {
      throw new AppError(
        'VALIDATION_ERROR',
        'Minimal 1 foto bukti wajib dilampirkan untuk temuan NG atau PENDING (holding cek 100%).',
        400,
      );
    }
    if (
      (body.qty_pending > 0 || body.qty_hatsu > 0) &&
      (!body.catatan || body.catatan.length < 3)
    ) {
      throw new AppError(
        'VALIDATION_ERROR',
        'Catatan temuan wajib diisi untuk status PENDING atau HATSU.',
        400,
      );
    }

    const qtyChecked =
      body.qty_ok + body.qty_pending + body.qty_ng + body.qty_hatsu;

    const res = await executeIdempotent(c, user.id, body, 201, async (tx, idempotencyKey) => {
      const { bal: beforeBal, lotSize } = await getLockedBucketBalance(
        tx,
        body.part_id,
        'BEFORE',
      );
      if (qtyChecked > beforeBal) {
        throw new AppError(
          'INSUFFICIENT_STOCK',
          `Saldo BEFORE tidak mencukupi (tersedia ${beforeBal} pcs, diinput ${qtyChecked} pcs).`,
          409,
        );
      }

      const inspDate = body.inspected_date ?? new Date().toISOString().slice(0, 10);
      const dateTag = inspDate.replace(/-/g, '');
      const seqRows = await tx<{ cnt: number }[]>`
        SELECT (COUNT(*) + 1)::int AS cnt
        FROM public.qc_inspections
        WHERE inspected_date = ${inspDate}::date
      `;
      const inspectionNo = `QC-${dateTag}-${String(seqRows[0]?.cnt ?? 1).padStart(3, '0')}`;
      const discrepancyStatus =
        body.qty_pending > 0 || body.qty_hatsu > 0 ? 'OPEN' : 'NONE';

      const inserted = await tx<{ id: string; inspection_no: string }[]>`
        INSERT INTO public.qc_inspections (
          inspection_no, part_id, shift, inspected_date, qty_checked,
          qty_ok, qty_ng, qty_pending, qty_hatsu,
          defect_category_id, discrepancy_status,
          catatan, foto_bukti, foto_bukti_list, inspector_id, idempotency_key
        ) VALUES (
          ${inspectionNo},
          ${body.part_id},
          ${body.shift},
          ${inspDate}::date,
          ${qtyChecked},
          ${body.qty_ok},
          ${body.qty_ng},
          ${body.qty_pending},
          ${body.qty_hatsu},
          ${body.defect_category_id ?? null},
          ${discrepancyStatus},
          ${body.catatan ?? null},
          ${primaryPhoto},
          ${photoList},
          ${user.id},
          ${idempotencyKey}
        )
        RETURNING id, inspection_no
      `;
      const insp = inserted[0]!;

      // Kurangi saldo BEFORE secara atomik
      await tx`
        INSERT INTO public.stock_ledger (
          part_id, bucket, qty_pcs_delta, ref_type, ref_id,
          idempotency_key, user_id, catatan, foto_bukti, foto_bukti_list
        ) VALUES (
          ${body.part_id}, 'BEFORE', ${-qtyChecked}, 'QC_INSPECT', ${insp.id},
          ${`${idempotencyKey}:BEFORE`}, ${user.id},
          ${body.catatan ?? `Inspeksi QC ${inspectionNo} Shift ${body.shift}`},
          ${primaryPhoto},
          ${photoList}
        )
      `;

      const destinations: Array<{ bucket: StockBucket; qty: number }> = [
        { bucket: 'AFTER_CEK', qty: body.qty_ok },
        { bucket: 'PENDING', qty: body.qty_pending },
        { bucket: 'NG', qty: body.qty_ng },
        { bucket: 'HATSU', qty: body.qty_hatsu },
      ];

      for (const dest of destinations) {
        if (dest.qty <= 0) continue;
        await tx`
          INSERT INTO public.stock_ledger (
            part_id, bucket, qty_pcs_delta, ref_type, ref_id,
            idempotency_key, user_id, catatan, foto_bukti, foto_bukti_list
          ) VALUES (
            ${body.part_id}, ${dest.bucket}, ${dest.qty}, 'QC_INSPECT', ${insp.id},
            ${`${idempotencyKey}:${dest.bucket}`}, ${user.id},
            ${body.catatan ?? `Hasil QC ${inspectionNo} → ${dest.bucket}`},
            ${primaryPhoto},
            ${photoList}
          )
        `;
      }

      const remainingBefore = beforeBal - qtyChecked;
      return {
        data: {
          id: insp.id,
          inspection_no: insp.inspection_no,
          qty_checked: qtyChecked,
          qty_ok: body.qty_ok,
          qty_pending: body.qty_pending,
          qty_ng: body.qty_ng,
          qty_hatsu: body.qty_hatsu,
          lot_size: lotSize,
          ok_full_box: Math.floor(body.qty_ok / lotSize),
          ok_remainder_pcs: body.qty_ok % lotSize,
          before_box: Number((remainingBefore / lotSize).toFixed(2)),
        },
      };
    });

    if (!res.headers.get('Idempotency-Replayed')) {
      const pushTasks: Promise<unknown>[] = [];
      if (body.qty_pending > 0 || body.qty_ng > 0 || body.qty_hatsu > 0) {
        pushTasks.push(
          sendPushToRoles({
            roles: ['leader'],
            excludeUserId: user.id,
            title: 'Temuan QC Perlu Perhatian',
            body: `Inspeksi QC: ${body.qty_pending} PENDING, ${body.qty_ng} NG, ${body.qty_hatsu} HATSU (oleh ${user.name})`,
            data: { type: 'qc_alert', part_id: body.part_id },
          }),
        );
      }
      if (body.qty_ok > 0) {
        pushTasks.push(
          sendPushToRoles({
            roles: ['qa_admin'],
            excludeUserId: user.id,
            title: 'Stok Siap Label QA',
            body: `+${body.qty_ok} pcs lolos QC ke AFTER CEK (oleh ${user.name})`,
            data: { type: 'qa_ready', part_id: body.part_id },
          }),
        );
      }
      if (pushTasks.length > 0) {
        await Promise.allSettled(pushTasks);
      }
    }

    return res;
  },
);

/**
 * POST /api/qc-inspections/resolve-bucket
 * Keputusan Leader atas barang di bucket PENDING (hasil sortir 100%)
 * atau HATSU (OK belum standar pabrik) → pindah ke AFTER_CEK, BEFORE (rework), atau NG.
 */
qcInspectionRoutes.post(
  '/resolve-bucket',
  requireRole('leader'),
  async (c) => {
    const user = c.get('user');
    const body = await parseJsonBody(c, ResolveBucketSchema);
    const totalMove =
      body.qty_to_after_cek + body.qty_to_before + body.qty_to_ng;

    let resolvedPartLabel = 'Part FG';

    const res = await executeIdempotent(c, user.id, body, 200, async (tx, idempotencyKey) => {
      const [partInfo] = await tx<{ internal_code: string | null; part_name: string }[]>`
        SELECT internal_code, part_name FROM public.fg_parts WHERE id = ${body.part_id} LIMIT 1
      `;
      if (partInfo) {
        resolvedPartLabel = partInfo.internal_code
          ? `[${partInfo.internal_code}] ${partInfo.part_name}`
          : partInfo.part_name;
      }

      const { bal: sourceBal } = await getLockedBucketBalance(
        tx,
        body.part_id,
        body.source_bucket,
      );
      if (totalMove > sourceBal) {
        throw new AppError(
          'INSUFFICIENT_STOCK',
          `Saldo ${body.source_bucket} tidak mencukupi (tersedia ${sourceBal} pcs, diputuskan ${totalMove} pcs).`,
          409,
        );
      }

      const refType =
        body.source_bucket === 'PENDING'
          ? 'PENDING_DECISION'
          : 'HATSU_DECISION';

      await tx`
        INSERT INTO public.stock_ledger (
          part_id, bucket, qty_pcs_delta, ref_type,
          idempotency_key, user_id, approved_by, catatan, foto_bukti
        ) VALUES (
          ${body.part_id}, ${body.source_bucket}, ${-totalMove}, ${refType},
          ${`${idempotencyKey}:SRC`}, ${user.id}, ${user.id},
          ${body.catatan}, ${body.foto_bukti ?? null}
        )
      `;

      const targets: Array<{ bucket: StockBucket; qty: number }> = [
        { bucket: 'AFTER_CEK', qty: body.qty_to_after_cek },
        { bucket: 'BEFORE', qty: body.qty_to_before },
        { bucket: 'NG', qty: body.qty_to_ng },
      ];

      for (const t of targets) {
        if (t.qty <= 0) continue;
        await tx`
          INSERT INTO public.stock_ledger (
            part_id, bucket, qty_pcs_delta, ref_type,
            idempotency_key, user_id, approved_by, catatan, foto_bukti
          ) VALUES (
            ${body.part_id}, ${t.bucket}, ${t.qty}, ${refType},
            ${`${idempotencyKey}:${t.bucket}`}, ${user.id}, ${user.id},
            ${body.catatan}, ${body.foto_bukti ?? null}
          )
        `;
      }

      // Jika saldo sumber sekarang 0, tandai inspeksi OPEN pada part ini sebagai RESOLVED
      if (sourceBal - totalMove === 0) {
        await tx`
          UPDATE public.qc_inspections
          SET discrepancy_status = 'RESOLVED',
              approved_by = ${user.id},
              resolved_at = NOW()
          WHERE part_id = ${body.part_id}
            AND discrepancy_status = 'OPEN'
        `;
      }

      return {
        data: {
          part_id: body.part_id,
          source_bucket: body.source_bucket,
          moved_pcs: totalMove,
          remaining_source_pcs: sourceBal - totalMove,
        },
      };
    });

    if (!res.headers.get('Idempotency-Replayed')) {
      const isAnomaly = body.qty_to_before > 0 || body.qty_to_ng > 0;
      const summaryParts: string[] = [];
      if (body.qty_to_before > 0) summaryParts.push(`${body.qty_to_before} Rework`);
      if (body.qty_to_after_cek > 0) summaryParts.push(`${body.qty_to_after_cek} OK`);
      if (body.qty_to_ng > 0) summaryParts.push(`${body.qty_to_ng} NG`);

      await sendPushToRoles({
        roles: isAnomaly ? ['qc_operator'] : ['qc_operator', 'qa_admin'],
        excludeUserId: user.id,
        title: isAnomaly
          ? `Kejanggalan SPV • ${resolvedPartLabel}`
          : `Approval SPV • ${resolvedPartLabel}`,
        body: `${body.catatan} (${summaryParts.join(', ')})`,
        data: {
          type: 'leader_approval',
          part_id: body.part_id,
          source_bucket: body.source_bucket,
        },
      });
    }

    return res;
  },
);
