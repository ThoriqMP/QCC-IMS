import { Hono } from 'hono';
import { z } from 'zod';
import { getSql } from '../db/client.js';
import { AppError } from '../lib/errors.js';
import { ok } from '../lib/response.js';
import { requireAuth } from '../middleware/auth.js';
import { parseQuery } from '../middleware/validate.js';
import type {
  AppVariables,
  BatchStatus,
  BatchSummaryRow,
  DiscrepancyStatus,
  UserRole,
} from '../types/domain.js';

export const scanRoutes = new Hono<{ Variables: AppVariables }>();

scanRoutes.use('*', requireAuth);

const LookupQuerySchema = z
  .object({
    qr_token: z.string().uuid('qr_token harus berupa UUID valid').optional(),
    batch_no: z.string().trim().min(1).max(40).optional(),
  })
  .refine((q) => Boolean(q.qr_token || q.batch_no), {
    message: 'Wajib menyertakan parameter qr_token atau batch_no.',
  });

export function computeAllowedNextActions(
  role: UserRole,
  status: BatchStatus,
  discrepancyStatus: DiscrepancyStatus,
): string[] {
  if (discrepancyStatus === 'OPEN') {
    return role === 'leader' ? ['APPROVE'] : [];
  }

  if (status === 'CLOSED') {
    return role === 'leader' ? ['CLOSED_ADJUSTMENT'] : [];
  }

  if (role === 'penerima') {
    if (status === 'DIKIRIM') return ['RECEIVE', 'FLAG_SELISIH'];
    if (status === 'DITERIMA') return ['CONVERT', 'FLAG_SELISIH'];
    if (status === 'SELESAI_PROSES') return ['RETURN'];
  }

  if (role === 'pengirim') {
    if (status === 'REQUESTED') return ['DISPATCH'];
    if (status === 'DIKIRIM_BALIK') return ['CLOSE', 'FLAG_SELISIH'];
  }

  return [];
}

scanRoutes.get('/lookup', async (c) => {
  const user = c.get('user');
  const query = parseQuery(c, LookupQuerySchema);
  const sql = getSql();

  const rows = query.qr_token
    ? await sql<BatchSummaryRow[]>`
        SELECT *
        FROM public.v_qcc_batch_summary
        WHERE qr_token = ${query.qr_token}
        LIMIT 1
      `
    : await sql<BatchSummaryRow[]>`
        SELECT *
        FROM public.v_qcc_batch_summary
        WHERE UPPER(batch_no) = UPPER(${query.batch_no!})
        LIMIT 1
      `;

  const batch = rows[0];
  if (!batch) {
    throw new AppError(
      'NOT_FOUND',
      'Batch tidak ditemukan. Periksa kembali QR Code atau Nomor Batch.',
      404,
    );
  }

  if (
    user.role === 'pengirim' &&
    batch.created_by !== user.id &&
    batch.status !== 'REQUESTED'
  ) {
    throw new AppError(
      'FORBIDDEN_ROLE',
      'Anda hanya dapat mengakses batch yang Anda buat atau permintaan masuk.',
      403,
    );
  }

  const allowed_next_actions = computeAllowedNextActions(
    user.role,
    batch.status,
    batch.discrepancy_status,
  );

  return ok(c, {
    batch,
    allowed_next_actions,
  });
});
