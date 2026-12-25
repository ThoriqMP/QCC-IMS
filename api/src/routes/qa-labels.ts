import { Hono } from 'hono';
import PDFDocument from 'pdfkit';
import QRCode from 'qrcode';
import { z } from 'zod';
import { getSql } from '../db/client.js';
import { AppError } from '../lib/errors.js';
import { executeIdempotent } from '../lib/idempotency.js';
import { ok } from '../lib/response.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import {
  parseJsonBody,
  parseQuery,
  parseUuidParam,
} from '../middleware/validate.js';
import type { AppVariables } from '../types/domain.js';

export const qaLabelRoutes = new Hono<{ Variables: AppVariables }>();

qaLabelRoutes.use('*', requireAuth);

const ListLabelsQuerySchema = z.object({
  status: z.enum(['PRINTED', 'LOADED', 'VOID']).optional(),
  part_id: z.string().uuid().optional(),
  limit: z.coerce.number().int().min(1).max(100).default(50),
});

const LookupLabelQuerySchema = z
  .object({
    qr_token: z.string().uuid('qr_token harus UUID valid').optional(),
    qa_label_no: z.string().trim().min(1).max(50).optional(),
  })
  .refine((q) => Boolean(q.qr_token || q.qa_label_no), {
    message: 'Wajib menyertakan qr_token atau qa_label_no.',
  });

const CreateQaLabelSchema = z.object({
  part_id: z.string().uuid('part_id wajib UUID valid'),
  qty_pcs: z.coerce.number().int().positive('Qty Pcs wajib > 0'),
  shift: z.coerce.number().int().min(1).max(3).default(1),
  inspection_id: z.string().uuid().nullable().optional(),
});

const VoidQaLabelSchema = z.object({
  void_reason: z
    .string()
    .trim()
    .min(5, 'Alasan pembatalan label wajib diisi (min. 5 karakter)')
    .max(300),
});

interface QaLabelJoinedRow {
  id: string;
  qa_label_no: string;
  qr_token: string;
  part_id: string;
  qty_pcs: number;
  shift: number;
  status: string;
  labeled_at: string | Date;
  void_reason: string | null;
  internal_code: string | null;
  part_no: string;
  part_name: string;
  lot_size: number;
  labeled_by_name: string;
}

qaLabelRoutes.get('/', async (c) => {
  const query = parseQuery(c, ListLabelsQuerySchema);
  const sql = getSql();

  const rows = await sql<QaLabelJoinedRow[]>`
    SELECT
      ql.id, ql.qa_label_no, ql.qr_token, ql.part_id, ql.qty_pcs, ql.shift,
      ql.status, ql.labeled_at, ql.void_reason,
      p.internal_code, p.part_no, p.part_name, p.lot_size,
      u.name AS labeled_by_name
    FROM public.qa_labels ql
    JOIN public.fg_parts p ON p.id = ql.part_id
    JOIN public.users u ON u.id = ql.labeled_by
    WHERE (${query.status ?? null}::varchar IS NULL OR ql.status = ${query.status ?? null})
      AND (${query.part_id ?? null}::uuid IS NULL OR ql.part_id = ${query.part_id ?? null})
    ORDER BY ql.labeled_at DESC
    LIMIT ${query.limit}
  `;

  return ok(c, rows);
});

qaLabelRoutes.get('/lookup', async (c) => {
  const query = parseQuery(c, LookupLabelQuerySchema);
  const sql = getSql();

  const rows = query.qr_token
    ? await sql<QaLabelJoinedRow[]>`
        SELECT
          ql.id, ql.qa_label_no, ql.qr_token, ql.part_id, ql.qty_pcs, ql.shift,
          ql.status, ql.labeled_at, ql.void_reason,
          p.internal_code, p.part_no, p.part_name, p.lot_size,
          u.name AS labeled_by_name
        FROM public.qa_labels ql
        JOIN public.fg_parts p ON p.id = ql.part_id
        JOIN public.users u ON u.id = ql.labeled_by
        WHERE ql.qr_token = ${query.qr_token}
        LIMIT 1
      `
    : await sql<QaLabelJoinedRow[]>`
        SELECT
          ql.id, ql.qa_label_no, ql.qr_token, ql.part_id, ql.qty_pcs, ql.shift,
          ql.status, ql.labeled_at, ql.void_reason,
          p.internal_code, p.part_no, p.part_name, p.lot_size,
          u.name AS labeled_by_name
        FROM public.qa_labels ql
        JOIN public.fg_parts p ON p.id = ql.part_id
        JOIN public.users u ON u.id = ql.labeled_by
        WHERE UPPER(ql.qa_label_no) = UPPER(${query.qa_label_no!})
        LIMIT 1
      `;

  if (!rows[0]) {
    throw new AppError('NOT_FOUND', 'Label QA tidak ditemukan.', 404);
  }
  return ok(c, rows[0]);
});

qaLabelRoutes.post('/', requireRole('qa_admin', 'leader'), async (c) => {
  const user = c.get('user');
  const body = await parseJsonBody(c, CreateQaLabelSchema);

  return executeIdempotent(c, user.id, body, 201, async (tx, idempotencyKey) => {
    const parts = await tx<{ id: string; is_active: boolean }[]>`
      SELECT id, is_active FROM public.fg_parts WHERE id = ${body.part_id} FOR UPDATE
    `;
    if (!parts[0] || !parts[0].is_active) {
      throw new AppError('NOT_FOUND', 'Part FG tidak ditemukan.', 404);
    }

    const [balRow] = await tx<{ bal: number }[]>`
      SELECT COALESCE(SUM(qty_pcs_delta), 0)::int AS bal
      FROM public.stock_ledger
      WHERE part_id = ${body.part_id} AND bucket = 'AFTER_CEK'
    `;
    const afterCekBal = Number(balRow?.bal ?? 0);
    if (body.qty_pcs > afterCekBal) {
      throw new AppError(
        'INSUFFICIENT_STOCK',
        `Saldo AFTER_CEK tidak mencukupi untuk cetak Label QA (tersedia ${afterCekBal} pcs).`,
        409,
      );
    }

    const dateTag = new Date().toISOString().slice(0, 10).replace(/-/g, '');
    const [seqRow] = await tx<{ cnt: number }[]>`
      SELECT (COUNT(*) + 1)::int AS cnt
      FROM public.qa_labels
      WHERE labeled_at::date = CURRENT_DATE
    `;
    const qaLabelNo = `QA-${dateTag}-${String(seqRow?.cnt ?? 1).padStart(3, '0')}`;

    const [created] = await tx<{
      id: string;
      qa_label_no: string;
      qr_token: string;
      part_id: string;
      qty_pcs: number;
      status: string;
    }[]>`
      INSERT INTO public.qa_labels (
        qa_label_no, inspection_id, part_id, qty_pcs, shift,
        status, labeled_by, idempotency_key
      ) VALUES (
        ${qaLabelNo},
        ${body.inspection_id ?? null},
        ${body.part_id},
        ${body.qty_pcs},
        ${body.shift},
        'PRINTED',
        ${user.id},
        ${idempotencyKey}
      )
      RETURNING id, qa_label_no, qr_token, part_id, qty_pcs, status
    `;

    return {
      data: {
        ...created!,
        pdf_url: `/api/qa-labels/${created!.id}/pdf`,
      },
    };
  });
});

qaLabelRoutes.post('/:id/void', requireRole('qa_admin', 'leader'), async (c) => {
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, VoidQaLabelSchema);
  const sql = getSql();

  const updated = await sql`
    UPDATE public.qa_labels
    SET status = 'VOID', void_reason = ${body.void_reason}
    WHERE id = ${id} AND status = 'PRINTED'
    RETURNING id, qa_label_no, status, void_reason
  `;
  if (!updated[0]) {
    throw new AppError(
      'INVALID_TRANSITION',
      'Label QA tidak ditemukan atau sudah berstatus LOADED/VOID.',
      409,
    );
  }
  return ok(c, updated[0]);
});

/**
 * GET /api/qa-labels/:id/pdf — Label Thermal QA PASS 50x50 mm
 * Payload QR HANYA berisi `qr_token` (UUID acak).
 */
qaLabelRoutes.get('/:id/pdf', async (c) => {
  const id = parseUuidParam(c, 'id');
  const sql = getSql();

  const rows = await sql<QaLabelJoinedRow[]>`
    SELECT
      ql.id, ql.qa_label_no, ql.qr_token, ql.part_id, ql.qty_pcs, ql.shift,
      ql.status, ql.labeled_at, ql.void_reason,
      p.internal_code, p.part_no, p.part_name, p.lot_size,
      u.name AS labeled_by_name
    FROM public.qa_labels ql
    JOIN public.fg_parts p ON p.id = ql.part_id
    JOIN public.users u ON u.id = ql.labeled_by
    WHERE ql.id = ${id}
    LIMIT 1
  `;
  const label = rows[0];
  if (!label) {
    throw new AppError('NOT_FOUND', 'Label QA tidak ditemukan.', 404);
  }

  const qrBuffer = await QRCode.toBuffer(label.qr_token, {
    type: 'png',
    width: 180,
    margin: 1,
    errorCorrectionLevel: 'M',
  });

  // 50mm x 50mm = 141.73 pt x 141.73 pt
  const sizePt = 141.73;
  const pdfBuffer = await new Promise<Buffer>((resolve, reject) => {
    const doc = new PDFDocument({
      size: [sizePt, sizePt],
      margin: 6,
      info: { Title: `QA PASS ${label.qa_label_no}` },
    });
    const chunks: Buffer[] = [];
    doc.on('data', (chunk: Buffer) => chunks.push(chunk));
    doc.on('end', () => resolve(Buffer.concat(chunks)));
    doc.on('error', reject);

    // Header badge QA PASS
    doc.rect(6, 6, sizePt - 12, 16).fill('#2D3F0E');
    doc
      .fillColor('#FFFFFF')
      .font('Helvetica-Bold')
      .fontSize(8)
      .text('QA PASS — QCC IMS', 6, 10, {
        width: sizePt - 12,
        align: 'center',
      });

    // QR Code di kiri, detail di kanan
    doc.image(qrBuffer, 8, 26, { width: 56, height: 56 });

    doc.fillColor('#111111').font('Helvetica-Bold').fontSize(6.5);
    doc.text(label.part_no, 67, 27, { width: 68 });
    doc.font('Helvetica').fontSize(6);
    doc.text(label.part_name, 67, 38, { width: 68, height: 22 });
    doc.font('Helvetica-Bold').fontSize(7.5);
    doc.text(`${label.qty_pcs} Pcs`, 67, 62, { width: 68 });
    doc.font('Helvetica').fontSize(5.5);
    const boxText = (label.qty_pcs / label.lot_size).toFixed(1);
    doc.text(`(${boxText} Box | S${label.shift})`, 67, 73, { width: 68 });

    // Footer info QA & fallback label no
    doc
      .moveTo(6, 88)
      .lineTo(sizePt - 6, 88)
      .strokeColor('#CCCCCC')
      .lineWidth(0.5)
      .stroke();

    const dateStr = new Date(label.labeled_at).toISOString().slice(0, 10);
    doc.fillColor('#222222').font('Helvetica-Bold').fontSize(6.5);
    doc.text(label.qa_label_no, 6, 93, { width: sizePt - 12, align: 'center' });
    doc.font('Helvetica').fontSize(5.5);
    doc.text(
      `Code: ${label.internal_code ?? '-'}  |  Tgl: ${dateStr}`,
      6,
      104,
      { width: sizePt - 12, align: 'center' },
    );
    doc.text(`QA: ${label.labeled_by_name}`, 6, 114, {
      width: sizePt - 12,
      align: 'center',
    });

    doc.end();
  });

  return new Response(pdfBuffer, {
    status: 200,
    headers: {
      'Content-Type': 'application/pdf',
      'Content-Disposition': `inline; filename="${label.qa_label_no}.pdf"`,
    },
  });
});
