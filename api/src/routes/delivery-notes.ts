import { Hono } from 'hono';
import PDFDocument from 'pdfkit';
import { z } from 'zod';
import { getEnv } from '../config/env.js';
import { getSql } from '../db/client.js';
import { AppError } from '../lib/errors.js';
import { sendPushToRoles } from '../lib/fcm.js';
import { executeIdempotent } from '../lib/idempotency.js';
import { ok } from '../lib/response.js';
import { getStorageProvider } from '../lib/supabase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import {
  parseJsonBody,
  parseQuery,
  parseUuidParam,
} from '../middleware/validate.js';
import type { AppVariables } from '../types/domain.js';

export const deliveryNoteRoutes = new Hono<{ Variables: AppVariables }>();

deliveryNoteRoutes.use('*', requireAuth);

const ListDeliveryNotesQuerySchema = z.object({
  direction: z
    .enum(['INBOUND', 'OUTBOUND_REGULER', 'OUTBOUND_REPLACEMENT'])
    .optional(),
  search: z.string().trim().optional(),
  limit: z.coerce.number().int().min(1).max(100).default(50),
});

const ORIGIN_TYPE_ENUM = z.enum([
  'REGULER_PRO',
  'CUSTOMER_RETURN',
  'REWORK_SORTING',
  'OTHER',
]);

export interface ResolvedBoxLotQty {
  qtyPcs: number;
  qtyBoxInput: number | null;
  qtyBoxDecimal: number;
  lotSizeSnapshot: number;
  isPartialBox: boolean;
}

/**
 * Menghitung & memvalidasi kuantitas berbasis BOX + LOT SIZE di sisi server.
 * - Mode default (`isPartialBox = false`): wajib kelipatan `lotSize` (dari `qty_box` atau `qty_pcs`).
 * - Mode pengecualian (`isPartialBox = true`): izinkan `qty_pcs` non-kelipatan, wajib `revisionReason`.
 */
export function resolveBoxLotQuantity(params: {
  lotSize: number;
  qtyBox?: number | null;
  qtyPcs?: number | null;
  isPartialBox?: boolean;
  revisionReason?: string | null;
}): ResolvedBoxLotQty {
  const { lotSize, qtyBox, qtyPcs, isPartialBox = false, revisionReason } = params;

  if (lotSize <= 0 || !Number.isInteger(lotSize)) {
    throw new AppError('VALIDATION_ERROR', 'Lot Size part tidak valid.', 400);
  }

  if (isPartialBox) {
    if (!revisionReason || revisionReason.trim().length < 3) {
      throw new AppError(
        'VALIDATION_ERROR',
        'Alasan wajib diisi (min. 3 karakter) saat mengaktifkan mode box tidak penuh (is_partial_box).',
        400,
      );
    }
    if (qtyPcs === undefined || qtyPcs === null || qtyPcs <= 0) {
      throw new AppError(
        'VALIDATION_ERROR',
        'Qty Pcs wajib diisi (> 0) pada mode box tidak penuh.',
        400,
      );
    }
    const exactBoxes = qtyPcs % lotSize === 0 ? qtyPcs / lotSize : null;
    return {
      qtyPcs,
      qtyBoxInput: exactBoxes,
      qtyBoxDecimal: Number((qtyPcs / lotSize).toFixed(2)),
      lotSizeSnapshot: lotSize,
      isPartialBox: true,
    };
  }

  // Mode default: berbasis Box penuh & kelipatan Lot Size
  if (qtyBox !== undefined && qtyBox !== null) {
    if (!Number.isInteger(qtyBox) || qtyBox <= 0) {
      throw new AppError(
        'VALIDATION_ERROR',
        'Jumlah Box harus bilangan bulat positif (> 0).',
        400,
      );
    }
    const computedPcs = qtyBox * lotSize;
    if (qtyPcs !== undefined && qtyPcs !== null && qtyPcs !== computedPcs) {
      throw new AppError(
        'VALIDATION_ERROR',
        `Qty Pcs (${qtyPcs}) tidak sesuai dengan ${qtyBox} Box × ${lotSize} pcs/box (${computedPcs} pcs).`,
        400,
      );
    }
    return {
      qtyPcs: computedPcs,
      qtyBoxInput: qtyBox,
      qtyBoxDecimal: qtyBox,
      lotSizeSnapshot: lotSize,
      isPartialBox: false,
    };
  }

  // Kompatibilitas mundur: klien hanya mengirim qty_pcs (wajib kelipatan lot_size)
  if (qtyPcs !== undefined && qtyPcs !== null) {
    if (!Number.isInteger(qtyPcs) || qtyPcs <= 0) {
      throw new AppError(
        'VALIDATION_ERROR',
        'Qty Pcs harus bilangan bulat positif (> 0).',
        400,
      );
    }
    if (qtyPcs % lotSize !== 0) {
      throw new AppError(
        'VALIDATION_ERROR',
        `Qty Pcs (${qtyPcs}) bukan kelipatan Lot Size (${lotSize} pcs/box). Gunakan input Box penuh atau aktifkan mode box tidak penuh.`,
        400,
      );
    }
    const derivedBoxes = qtyPcs / lotSize;
    return {
      qtyPcs,
      qtyBoxInput: derivedBoxes,
      qtyBoxDecimal: derivedBoxes,
      lotSizeSnapshot: lotSize,
      isPartialBox: false,
    };
  }

  throw new AppError(
    'VALIDATION_ERROR',
    'Wajib menyertakan qty_box (atau qty_pcs kelipatan Lot Size).',
    400,
  );
}

const InboundItemSchema = z.object({
  part_id: z.string().uuid('part_id wajib UUID valid'),
  qty_box: z.coerce.number().int().positive('Jumlah Box harus > 0').optional(),
  qty_pcs: z.coerce.number().int().positive('Qty Pcs harus > 0').optional(),
  is_partial_box: z.boolean().default(false),
  source_lot_ref: z.string().trim().max(100).nullable().optional(),
  original_part_no: z.string().trim().max(60).nullable().optional(),
  original_qty_pcs: z.coerce.number().int().positive().nullable().optional(),
  pallet_note: z.string().trim().max(60).nullable().optional(),
  remarks: z.string().trim().max(300).nullable().optional(),
  revision_reason: z.string().trim().max(300).nullable().optional(),
});

const CreateInboundSjSchema = z.object({
  sj_no: z.string().trim().min(3, 'Nomor Surat Jalan Masuk wajib diisi').max(80),
  origin_type: ORIGIN_TYPE_ENUM.default('REGULER_PRO'),
  sj_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
  counterparty_name: z
    .string()
    .trim()
    .min(2)
    .max(150)
    .default('PT PROGRESS DIECAST'),
  vehicle_no: z.string().trim().max(30).nullable().optional(),
  driver_name: z.string().trim().max(100).nullable().optional(),
  total_pallet: z.coerce.number().int().min(0).default(0),
  attachment_photo: z.string().trim().max(500).nullable().optional(),
  revision_note: z.string().trim().max(500).nullable().optional(),
  items: z.array(InboundItemSchema).min(1, 'Minimal 1 item part wajib diisi'),
});

const OutboundItemSchema = z.object({
  part_id: z.string().uuid('part_id wajib UUID valid'),
  qty_box: z.coerce.number().int().positive('Jumlah Box harus > 0').optional(),
  qty_pcs: z.coerce.number().int().positive('Qty Pcs harus > 0').optional(),
  is_partial_box: z.boolean().default(false),
  source_lot_ref: z.string().trim().max(100).nullable().optional(),
  pallet_note: z.string().trim().max(60).nullable().optional(),
  remarks: z.string().trim().max(300).nullable().optional(),
  revision_reason: z.string().trim().max(300).nullable().optional(),
  qa_label_ids: z.array(z.string().uuid()).optional(),
});

const CreateOutboundSjSchema = z.object({
  direction: z.enum(['OUTBOUND_REGULER', 'OUTBOUND_REPLACEMENT']),
  sj_no: z.string().trim().max(80).optional(),
  sj_date: z.string().regex(/^\d{4}-\d{2}-\d{2}$/).optional(),
  counterparty_name: z
    .string()
    .trim()
    .min(2)
    .max(150)
    .default('PT PROGRESS DIECAST'),
  transporter_company: z
    .string()
    .trim()
    .min(2, 'Nama perusahaan pengangkut wajib diisi')
    .max(150),
  vehicle_no: z.string().trim().min(2, 'No. Kendaraan wajib diisi').max(30),
  driver_name: z.string().trim().min(2, 'Nama Pengemudi wajib diisi').max(100),
  total_pallet: z.coerce.number().int().min(0).default(0),
  revision_note: z.string().trim().max(500).nullable().optional(),
  items: z.array(OutboundItemSchema).min(1, 'Minimal 1 item part wajib diisi'),
});

const LeaderCorrectSjSchema = z.object({
  vehicle_no: z.string().trim().max(30).nullable().optional(),
  driver_name: z.string().trim().max(100).nullable().optional(),
  total_pallet: z.coerce.number().int().min(0).optional(),
  revision_note: z
    .string()
    .trim()
    .min(5, 'Alasan koreksi Leader wajib diisi (min. 5 karakter)')
    .max(500),
});

const MONTHS_EN = [
  'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
  'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC',
];

deliveryNoteRoutes.get('/', async (c) => {
  const query = parseQuery(c, ListDeliveryNotesQuerySchema);
  const sql = getSql();
  const searchPattern = query.search ? `%${query.search}%` : null;

  const rows = await sql`
    SELECT
      dn.*,
      uc.name AS created_by_name,
      COUNT(dni.id)::int AS item_count,
      COALESCE(SUM(dni.qty_pcs), 0)::int AS total_pcs,
      ROUND(COALESCE(SUM(dni.qty_box), 0), 2) AS total_box
    FROM public.delivery_notes dn
    JOIN public.users uc ON uc.id = dn.created_by
    LEFT JOIN public.delivery_note_items dni ON dni.delivery_note_id = dn.id
    WHERE (${query.direction ?? null}::varchar IS NULL OR dn.direction = ${query.direction ?? null})
      AND (
        ${searchPattern}::text IS NULL
        OR dn.sj_no ILIKE ${searchPattern}
        OR dn.counterparty_name ILIKE ${searchPattern}
        OR COALESCE(dn.vehicle_no, '') ILIKE ${searchPattern}
        OR COALESCE(dn.driver_name, '') ILIKE ${searchPattern}
      )
    GROUP BY dn.id, uc.name
    ORDER BY dn.sj_date DESC, dn.created_at DESC
    LIMIT ${query.limit}
  `;

  return ok(c, rows);
});

deliveryNoteRoutes.get('/:id', async (c) => {
  const id = parseUuidParam(c, 'id');
  const sql = getSql();

  const headers = await sql<{
    id: string;
    sj_no: string;
    direction: string;
    sj_date: string;
    counterparty_name: string;
    transporter_company: string | null;
    vehicle_no: string | null;
    driver_name: string | null;
    total_pallet: number;
    status: string;
    attachment_photo: string | null;
    revision_note: string | null;
    created_by_name: string;
    issued_at: string | Date | null;
  }[]>`
    SELECT
      dn.*,
      uc.name AS created_by_name
    FROM public.delivery_notes dn
    JOIN public.users uc ON uc.id = dn.created_by
    WHERE dn.id = ${id}
    LIMIT 1
  `;
  const header = headers[0];
  if (!header) {
    throw new AppError('NOT_FOUND', 'Surat Jalan tidak ditemukan.', 404);
  }

  const items = await sql`
    SELECT
      dni.*,
      p.internal_code,
      p.part_no,
      p.part_name,
      p.display_alias,
      p.lot_size
    FROM public.delivery_note_items dni
    JOIN public.fg_parts p ON p.id = dni.part_id
    WHERE dni.delivery_note_id = ${id}
    ORDER BY dni.line_no ASC
  `;

  let attachmentPhotoUrl: string | null = null;
  if (header.attachment_photo) {
    try {
      const env = getEnv();
      const signed = await getStorageProvider().createSignedDownloadUrl(
        env.SUPABASE_STORAGE_BUCKET,
        header.attachment_photo,
        env.SIGNED_DOWNLOAD_TTL_SECONDS,
      );
      attachmentPhotoUrl = signed.signedUrl;
    } catch {
      attachmentPhotoUrl = null;
    }
  }

  return ok(c, {
    delivery_note: { ...header, attachment_photo_url: attachmentPhotoUrl },
    items,
  });
});

/**
 * POST /api/delivery-notes/inbound
 * Registrasi Surat Jalan Masuk (DOC-04) → menambah saldo BEFORE per item secara atomik.
 * Jika ada revisi salah ketik SJ fisik (original_part_no / original_qty_pcs), foto SJ fisik wajib dilampirkan.
 */
deliveryNoteRoutes.post(
  '/inbound',
  requireRole('qc_operator', 'leader'),
  async (c) => {
    const user = c.get('user');
    const body = await parseJsonBody(c, CreateInboundSjSchema);

    const hasRevisionOrPartial = body.items.some(
      (i) =>
        i.is_partial_box ||
        Boolean(i.original_part_no) ||
        (i.original_qty_pcs !== null &&
          i.original_qty_pcs !== undefined &&
          i.original_qty_pcs !== i.qty_pcs),
    );
    if (hasRevisionOrPartial && !body.attachment_photo) {
      throw new AppError(
        'VALIDATION_ERROR',
        'Foto dokumen Surat Jalan fisik wajib dilampirkan apabila terdapat revisi salah ketik atau box tidak penuh (is_partial_box).',
        400,
      );
    }

    let notifSjNo = body.sj_no.toUpperCase();
    let notifTotalPcs = 0;

    const res = await executeIdempotent(c, user.id, body, 201, async (tx, idempotencyKey) => {
      const sjDate = body.sj_date ?? new Date().toISOString().slice(0, 10);

      const [dn] = await tx<{ id: string; sj_no: string; origin_type: string; status: string }[]>`
        INSERT INTO public.delivery_notes (
          sj_no, direction, origin_type, sj_date, counterparty_name,
          vehicle_no, driver_name, total_pallet, status,
          attachment_photo, revision_note,
          created_by, issued_by, issued_at, locked_at, idempotency_key
        ) VALUES (
          ${body.sj_no.toUpperCase()},
          'INBOUND',
          ${body.origin_type},
          ${sjDate}::date,
          ${body.counterparty_name},
          ${body.vehicle_no ?? null},
          ${body.driver_name ?? null},
          ${body.total_pallet},
          'LOCKED',
          ${body.attachment_photo ?? null},
          ${body.revision_note ?? null},
          ${user.id},
          ${user.id},
          NOW(),
          NOW(),
          ${idempotencyKey}
        )
        RETURNING id, sj_no, origin_type, status
      `;

      let lineNo = 1;
      const savedItems: Array<{
        part_id: string;
        qty_pcs: number;
        qty_box_input: number | null;
        lot_size_snapshot: number;
        is_partial_box: boolean;
      }> = [];

      for (const item of body.items) {
        const [part] = await tx<{ id: string; lot_size: number; is_active: boolean }[]>`
          SELECT id, lot_size, is_active FROM public.fg_parts WHERE id = ${item.part_id} FOR UPDATE
        `;
        if (!part || !part.is_active) {
          throw new AppError('NOT_FOUND', 'Salah satu Part FG tidak ditemukan atau nonaktif.', 404);
        }

        const resolved = resolveBoxLotQuantity({
          lotSize: part.lot_size,
          qtyBox: item.qty_box,
          qtyPcs: item.qty_pcs,
          isPartialBox: item.is_partial_box,
          revisionReason: item.revision_reason ?? body.revision_note,
        });

        await tx`
          INSERT INTO public.delivery_note_items (
            delivery_note_id, part_id, line_no,
            lot_size_snapshot, qty_box_input, is_partial_box, source_lot_ref,
            original_part_no, original_qty_pcs,
            qty_pcs, qty_box, pallet_note, remarks, revision_reason
          ) VALUES (
            ${dn!.id}, ${item.part_id}, ${lineNo},
            ${resolved.lotSizeSnapshot}, ${resolved.qtyBoxInput}, ${resolved.isPartialBox}, ${item.source_lot_ref ?? null},
            ${item.original_part_no ?? null}, ${item.original_qty_pcs ?? null},
            ${resolved.qtyPcs}, ${resolved.qtyBoxDecimal},
            ${item.pallet_note ?? null}, ${item.remarks ?? null}, ${item.revision_reason ?? null}
          )
        `;

        await tx`
          INSERT INTO public.stock_ledger (
            part_id, bucket, qty_pcs_delta, ref_type, ref_id,
            idempotency_key, user_id, catatan, foto_bukti
          ) VALUES (
            ${item.part_id}, 'BEFORE', ${resolved.qtyPcs}, 'INBOUND_SJ', ${dn!.id},
            ${`${idempotencyKey}:L${lineNo}`}, ${user.id},
            ${item.revision_reason
              ? `SJ Masuk ${dn!.sj_no} (${body.origin_type}; Revisi: ${item.revision_reason})`
              : `SJ Masuk ${dn!.sj_no} (${body.origin_type})`},
            ${body.attachment_photo ?? null}
          )
        `;

        savedItems.push({
          part_id: item.part_id,
          qty_pcs: resolved.qtyPcs,
          qty_box_input: resolved.qtyBoxInput,
          lot_size_snapshot: resolved.lotSizeSnapshot,
          is_partial_box: resolved.isPartialBox,
        });
        notifTotalPcs += resolved.qtyPcs;
        lineNo += 1;
      }

      notifSjNo = dn!.sj_no;
      return { data: { ...dn!, items: savedItems } };
    });

    if (!res.headers.get('Idempotency-Replayed')) {
      await sendPushToRoles({
        roles: ['qc_operator', 'leader'],
        excludeUserId: user.id,
        title: 'Surat Jalan Masuk Baru',
        body: `${notifSjNo} (${body.items.length} part • ${notifTotalPcs} pcs) siap inspeksi QC`,
        data: { type: 'sj_inbound', sj_no: notifSjNo },
      });
    }

    return res;
  },
);

/**
 * POST /api/delivery-notes/outbound
 * Penerbitan Surat Jalan Keluar (OUTBOUND_REGULER / OUTBOUND_REPLACEMENT)
 * Memvalidasi saldo AFTER_CEK (SELECT ... FOR UPDATE), memotong AFTER_CEK,
 * menandai Label QA menjadi LOADED (jika di-scan), dan mengunci SJ (LOCKED).
 */
deliveryNoteRoutes.post(
  '/outbound',
  requireRole('qa_admin', 'leader'),
  async (c) => {
    const user = c.get('user');
    const body = await parseJsonBody(c, CreateOutboundSjSchema);

    let outSjNo = '';
    let outTotalPcs = 0;

    const res = await executeIdempotent(c, user.id, body, 201, async (tx, idempotencyKey) => {
      const sjDate = body.sj_date ?? new Date().toISOString().slice(0, 10);
      const d = new Date(`${sjDate}T00:00:00Z`);
      const mon = MONTHS_EN[d.getUTCMonth()] ?? 'DEC';
      const year = d.getUTCFullYear();

      // Auto-generate nomor SJ sesuai pola DOC-02 (/TRI/PRO/) & DOC-03 (/TKG/PRO/OTHER-)
      let sjNo = body.sj_no?.trim().toUpperCase();
      if (!sjNo) {
        const [cntRow] = await tx<{ cnt: number }[]>`
          SELECT (COUNT(*) + 1)::int AS cnt
          FROM public.delivery_notes
          WHERE direction = ${body.direction}
            AND EXTRACT(YEAR FROM sj_date) = ${year}
        `;
        const seq = String(cntRow?.cnt ?? 1).padStart(3, '0');
        sjNo =
          body.direction === 'OUTBOUND_REPLACEMENT'
            ? `SJ${seq}/TKG/PRO/OTHER-${mon}/${year}`
            : `SJ${seq}/TRI/PRO/${mon}/${year}`;
      }

      // Kunci seluruh part unik & hitung kuantitas berbasis BOX + LOT SIZE di server
      const uniquePartIds = Array.from(new Set(body.items.map((i) => i.part_id)));
      const partInfoMap = new Map<
        string,
        { part_name: string; lot_size: number; available: number }
      >();

      for (const partId of uniquePartIds) {
        const [part] = await tx<{ id: string; part_name: string; lot_size: number; is_active: boolean }[]>`
          SELECT id, part_name, lot_size, is_active
          FROM public.fg_parts
          WHERE id = ${partId}
          FOR UPDATE
        `;
        if (!part || !part.is_active) {
          throw new AppError('NOT_FOUND', 'Part FG tidak ditemukan atau nonaktif.', 404);
        }
        const [balRow] = await tx<{ bal: number }[]>`
          SELECT COALESCE(SUM(qty_pcs_delta), 0)::int AS bal
          FROM public.stock_ledger
          WHERE part_id = ${partId} AND bucket = 'AFTER_CEK'
        `;
        partInfoMap.set(partId, {
          part_name: part.part_name,
          lot_size: part.lot_size,
          available: Number(balRow?.bal ?? 0),
        });
      }

      const resolvedLines = body.items.map((item) => {
        const info = partInfoMap.get(item.part_id)!;
        const resolved = resolveBoxLotQuantity({
          lotSize: info.lot_size,
          qtyBox: item.qty_box,
          qtyPcs: item.qty_pcs,
          isPartialBox: item.is_partial_box,
          revisionReason: item.revision_reason ?? body.revision_note,
        });
        return { item, resolved };
      });

      const partTotals = new Map<string, number>();
      for (const { item, resolved } of resolvedLines) {
        partTotals.set(
          item.part_id,
          (partTotals.get(item.part_id) ?? 0) + resolved.qtyPcs,
        );
      }

      for (const [partId, reqQty] of partTotals.entries()) {
        const info = partInfoMap.get(partId)!;
        if (reqQty > info.available) {
          throw new AppError(
            'INSUFFICIENT_STOCK',
            `Saldo AFTER_CEK untuk ${info.part_name} tidak mencukupi (tersedia ${info.available} pcs, diminta ${reqQty} pcs).`,
            409,
          );
        }
      }

      const [dn] = await tx<{ id: string; sj_no: string; direction: string; status: string }[]>`
        INSERT INTO public.delivery_notes (
          sj_no, direction, sj_date, counterparty_name, transporter_company,
          vehicle_no, driver_name, total_pallet, status,
          revision_note, created_by, issued_by, issued_at, locked_at, idempotency_key
        ) VALUES (
          ${sjNo},
          ${body.direction},
          ${sjDate}::date,
          ${body.counterparty_name},
          ${body.transporter_company},
          ${body.vehicle_no.toUpperCase()},
          ${body.driver_name.toUpperCase()},
          ${body.total_pallet},
          'LOCKED',
          ${body.revision_note ?? null},
          ${user.id},
          ${user.id},
          NOW(),
          NOW(),
          ${idempotencyKey}
        )
        RETURNING id, sj_no, direction, status
      `;

      let lineNo = 1;
      for (const { item, resolved } of resolvedLines) {
        const [dni] = await tx<{ id: string }[]>`
          INSERT INTO public.delivery_note_items (
            delivery_note_id, part_id, line_no,
            lot_size_snapshot, qty_box_input, is_partial_box, source_lot_ref,
            qty_pcs, qty_box, pallet_note, remarks, revision_reason
          ) VALUES (
            ${dn!.id}, ${item.part_id}, ${lineNo},
            ${resolved.lotSizeSnapshot}, ${resolved.qtyBoxInput}, ${resolved.isPartialBox}, ${item.source_lot_ref ?? null},
            ${resolved.qtyPcs}, ${resolved.qtyBoxDecimal},
            ${item.pallet_note ?? null}, ${item.remarks ?? null}, ${item.revision_reason ?? null}
          )
          RETURNING id
        `;

        if (item.qa_label_ids && item.qa_label_ids.length > 0) {
          await tx`
            UPDATE public.qa_labels
            SET status = 'LOADED', delivery_note_item_id = ${dni!.id}
            WHERE id = ANY(${item.qa_label_ids}::uuid[])
              AND part_id = ${item.part_id}
              AND status = 'PRINTED'
          `;
        }

        await tx`
          INSERT INTO public.stock_ledger (
            part_id, bucket, qty_pcs_delta, ref_type, ref_id,
            idempotency_key, user_id, catatan
          ) VALUES (
            ${item.part_id}, 'AFTER_CEK', ${-resolved.qtyPcs}, 'OUTBOUND_SJ', ${dn!.id},
            ${`${idempotencyKey}:L${lineNo}`}, ${user.id},
            ${`SJ Keluar (${body.direction === 'OUTBOUND_REPLACEMENT' ? 'REPLACEMENT' : 'REGULER'}) ${dn!.sj_no}`}
          )
        `;
        outTotalPcs += resolved.qtyPcs;
        lineNo += 1;
      }

      outSjNo = dn!.sj_no;
      return {
        data: {
          ...dn!,
          pdf_url: `/api/delivery-notes/${dn!.id}/pdf`,
        },
      };
    });

    if (!res.headers.get('Idempotency-Replayed') && outSjNo) {
      await sendPushToRoles({
        roles: ['leader'],
        excludeUserId: user.id,
        title: `SJ Keluar Terbit (${body.direction === 'OUTBOUND_REPLACEMENT' ? 'REPLACEMENT' : 'REGULER'})`,
        body: `${outSjNo} (${body.items.length} part • ${outTotalPcs} pcs) • ${body.transporter_company}`,
        data: { type: 'sj_outbound', sj_no: outSjNo },
      });
    }

    return res;
  },
);

/**
 * POST /api/delivery-notes/:id/leader-correct
 * Koreksi resmi oleh Leader atas Surat Jalan LOCKED menggunakan SET LOCAL app.allow_leader_adjustment = 'true'.
 */
deliveryNoteRoutes.post(
  '/:id/leader-correct',
  requireRole('leader'),
  async (c) => {
    const user = c.get('user');
    const id = parseUuidParam(c, 'id');
    const body = await parseJsonBody(c, LeaderCorrectSjSchema);

    return executeIdempotent(c, user.id, body, 200, async (tx) => {
      const [existing] = await tx<{
        id: string;
        sj_no: string;
        vehicle_no: string | null;
        driver_name: string | null;
        total_pallet: number;
      }[]>`
        SELECT id, sj_no, vehicle_no, driver_name, total_pallet
        FROM public.delivery_notes
        WHERE id = ${id}
        FOR UPDATE
      `;
      if (!existing) {
        throw new AppError('NOT_FOUND', 'Surat Jalan tidak ditemukan.', 404);
      }

      await tx`SET LOCAL app.allow_leader_adjustment = 'true'`;
      const [updated] = await tx`
        UPDATE public.delivery_notes
        SET vehicle_no   = ${body.vehicle_no !== undefined ? body.vehicle_no : existing.vehicle_no},
            driver_name  = ${body.driver_name !== undefined ? body.driver_name : existing.driver_name},
            total_pallet = ${body.total_pallet ?? existing.total_pallet},
            revision_note = ${body.revision_note}
        WHERE id = ${id}
        RETURNING *
      `;

      return { data: updated };
    });
  },
);

/**
 * GET /api/delivery-notes/:id/pdf
 * PDF Surat Jalan A4 meniru struktur DOC-02 (SJ118) & DOC-03 (SJ015 REPLACEMENT).
 */
deliveryNoteRoutes.get('/:id/pdf', async (c) => {
  const id = parseUuidParam(c, 'id');
  const sql = getSql();

  const [dn] = await sql<{
    id: string;
    sj_no: string;
    direction: string;
    sj_date: string;
    counterparty_name: string;
    transporter_company: string | null;
    vehicle_no: string | null;
    driver_name: string | null;
    total_pallet: number;
    revision_note: string | null;
    created_by_name: string;
  }[]>`
    SELECT dn.*, u.name AS created_by_name
    FROM public.delivery_notes dn
    JOIN public.users u ON u.id = dn.created_by
    WHERE dn.id = ${id}
    LIMIT 1
  `;
  if (!dn) {
    throw new AppError('NOT_FOUND', 'Surat Jalan tidak ditemukan.', 404);
  }

  const items = await sql<{
    line_no: number;
    part_no: string;
    part_name: string;
    display_alias: string | null;
    qty_pcs: number;
    qty_box: string;
    pallet_note: string | null;
    remarks: string | null;
  }[]>`
    SELECT
      dni.line_no, p.part_no, p.part_name, p.display_alias,
      dni.qty_pcs, dni.qty_box::text AS qty_box, dni.pallet_note, dni.remarks
    FROM public.delivery_note_items dni
    JOIN public.fg_parts p ON p.id = dni.part_id
    WHERE dni.delivery_note_id = ${id}
    ORDER BY dni.line_no ASC
  `;

  const pdfBuffer = await new Promise<Buffer>((resolve, reject) => {
    const doc = new PDFDocument({
      size: 'A4',
      margin: 36,
      info: { Title: `Surat Jalan ${dn.sj_no}` },
    });
    const chunks: Buffer[] = [];
    doc.on('data', (chunk: Buffer) => chunks.push(chunk));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    const isReplacement = dn.direction === 'OUTBOUND_REPLACEMENT';

    // Header
    doc.font('Helvetica-Bold').fontSize(14).text('PT TRI KARYA HARMEGI (Takagi)', 36, 36);
    doc.font('Helvetica').fontSize(9).text('SURAT JALAN / DELIVERY NOTE', 390, 38, {
      align: 'right',
      width: 170,
    });
    if (isReplacement) {
      doc
        .rect(445, 54, 115, 18)
        .strokeColor('#CC3300')
        .lineWidth(1.2)
        .stroke();
      doc
        .fillColor('#CC3300')
        .font('Helvetica-Bold')
        .fontSize(10)
        .text('REPLACEMENT', 445, 58, { width: 115, align: 'center' });
      doc.fillColor('#000000');
    }

    doc.moveTo(36, 78).lineTo(559, 78).strokeColor('#222222').lineWidth(1).stroke();

    // Info blok kiri & kanan
    doc.font('Helvetica').fontSize(9);
    doc.text('Delivery To:', 36, 86);
    doc.font('Helvetica-Bold').fontSize(11).text(dn.counterparty_name, 36, 99);
    doc.font('Helvetica').fontSize(8.5).text('Kawasan Industri EJIP, Cikarang Selatan', 36, 114);

    doc.font('Helvetica').fontSize(9);
    doc.text(`No. Surat Jalan : ${dn.sj_no}`, 310, 86);
    doc.text(`Tanggal         : ${dn.sj_date}`, 310, 100);
    doc.text(`Pengangkut      : ${dn.transporter_company ?? '-'}`, 310, 114);
    doc.text(`Kendaraan/Driver: ${dn.vehicle_no ?? '-'} / ${dn.driver_name ?? '-'}`, 310, 128);

    // Tabel Multi-Item
    let y = 154;
    doc.rect(36, y, 523, 20).fill('#2D3F0E');
    doc.fillColor('#FFFFFF').font('Helvetica-Bold').fontSize(8.5);
    doc.text('No', 42, y + 6, { width: 24 });
    doc.text('Part Name', 70, y + 6, { width: 155 });
    doc.text('Part No', 230, y + 6, { width: 115 });
    doc.text('Qty (Pcs)', 350, y + 6, { width: 65, align: 'right' });
    doc.text('Box', 422, y + 6, { width: 45, align: 'right' });
    doc.text('Remarks / Palet', 474, y + 6, { width: 82 });

    y += 22;
    doc.fillColor('#111111').font('Helvetica').fontSize(8.5);
    let totalPcs = 0;
    let totalBox = 0;
    for (const it of items) {
      totalPcs += it.qty_pcs;
      totalBox += Number(it.qty_box);
      doc.text(String(it.line_no), 42, y + 4, { width: 24 });
      doc.text(it.display_alias ?? it.part_name, 70, y + 4, { width: 155 });
      doc.text(it.part_no, 230, y + 4, { width: 115 });
      doc.text(it.qty_pcs.toLocaleString('id-ID'), 350, y + 4, {
        width: 65,
        align: 'right',
      });
      doc.text(String(Number(it.qty_box)), 422, y + 4, {
        width: 45,
        align: 'right',
      });
      doc.text(
        [it.pallet_note, it.remarks].filter(Boolean).join(' ') || '-',
        474,
        y + 4,
        { width: 82 },
      );
      y += 20;
      doc
        .moveTo(36, y)
        .lineTo(559, y)
        .strokeColor('#E0E0E0')
        .lineWidth(0.5)
        .stroke();
    }

    // Total Row
    doc.font('Helvetica-Bold').fontSize(9);
    doc.text('TOTAL', 230, y + 6, { width: 115 });
    doc.text(totalPcs.toLocaleString('id-ID'), 350, y + 6, {
      width: 65,
      align: 'right',
    });
    doc.text(`${Number(totalBox.toFixed(2))} Box`, 415, y + 6, {
      width: 55,
      align: 'right',
    });
    if (dn.total_pallet > 0) {
      doc.text(`${dn.total_pallet} Palet`, 474, y + 6, { width: 82 });
    }

    // Blok 4 Tanda Tangan (Diterima, Diserahkan/Pengemudi, Dicek Oleh/Security, Hormat Kami)
    const sigY = Math.max(y + 56, 460);
    doc.font('Helvetica').fontSize(8.5);
    const cols = [
      { title: 'Diterima,', sub: 'Nama & Stempel', x: 36 },
      { title: 'Diserahkan,', sub: `Pengirim / ${dn.driver_name ?? 'Pengemudi'}`, x: 168 },
      { title: 'Dicek Oleh,', sub: 'Security', x: 300 },
      { title: 'Hormat Kami,', sub: dn.created_by_name, x: 432 },
    ];
    for (const col of cols) {
      doc.text(col.title, col.x, sigY, { width: 120, align: 'center' });
      doc
        .moveTo(col.x + 10, sigY + 52)
        .lineTo(col.x + 110, sigY + 52)
        .strokeColor('#333333')
        .lineWidth(0.6)
        .stroke();
      doc.text(col.sub, col.x, sigY + 56, { width: 120, align: 'center' });
    }

    doc.end();
  });

  return new Response(pdfBuffer, {
    status: 200,
    headers: {
      'Content-Type': 'application/pdf',
      'Content-Disposition': `inline; filename="${dn.sj_no.replace(/[/\\]/g, '-')}.pdf"`,
    },
  });
});
