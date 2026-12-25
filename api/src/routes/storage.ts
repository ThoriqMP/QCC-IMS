import { randomBytes } from 'node:crypto';
import { Hono } from 'hono';
import { z } from 'zod';
import { getEnv } from '../config/env.js';
import { getSql } from '../db/client.js';
import { AppError } from '../lib/errors.js';
import { ok } from '../lib/response.js';
import { getStorageProvider, sanitizeStoragePath } from '../lib/supabase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { parseJsonBody, parseQuery } from '../middleware/validate.js';
import type { AppVariables } from '../types/domain.js';

export const storageRoutes = new Hono<{ Variables: AppVariables }>();

storageRoutes.use('*', requireAuth);

const ALLOWED_MIME = ['image/jpeg', 'image/png', 'image/webp'] as const;

const MIME_TO_EXT: Record<(typeof ALLOWED_MIME)[number], string> = {
  'image/jpeg': 'jpg',
  'image/png': 'png',
  'image/webp': 'webp',
};

const UploadUrlSchema = z.object({
  batch_id: z.string().uuid('batch_id harus berupa UUID valid'),
  stage: z.enum(['PENERIMAAN', 'KONVERSI', 'TERIMA_BALIK']),
  content_type: z.enum(ALLOWED_MIME, {
    errorMap: () => ({
      message: 'Format gambar harus JPEG, PNG, atau WebP.',
    }),
  }),
  file_size_bytes: z.number().int().positive('Ukuran file harus lebih dari 0 byte'),
});

const DownloadUrlQuerySchema = z.object({
  path: z.string().min(1, 'Parameter path wajib diisi'),
});

storageRoutes.post('/upload-url', async (c) => {
  const user = c.get('user');
  const body = await parseJsonBody(c, UploadUrlSchema);
  const env = getEnv();

  if (body.file_size_bytes > env.MAX_EVIDENCE_UPLOAD_BYTES) {
    throw new AppError(
      'VALIDATION_ERROR',
      `Ukuran file melebihi batas maksimal ${Math.round(env.MAX_EVIDENCE_UPLOAD_BYTES / 1024 / 1024)} MB.`,
      400,
    );
  }

  const sql = getSql();
  const batches = await sql<{ id: string; created_by: string }[]>`
    SELECT id, created_by
    FROM public.job_batches
    WHERE id = ${body.batch_id}
    LIMIT 1
  `;
  const batch = batches[0];
  if (!batch) {
    throw new AppError('NOT_FOUND', 'Batch tidak ditemukan.', 404);
  }
  if (user.role === 'pengirim' && batch.created_by !== user.id) {
    throw new AppError(
      'FORBIDDEN_ROLE',
      'Anda tidak memiliki akses untuk mengunggah bukti pada batch ini.',
      403,
    );
  }

  const ext = MIME_TO_EXT[body.content_type];
  const suffix = randomBytes(4).toString('hex');
  const stageSlug = body.stage.toLowerCase();
  const objectPath = `batches/${body.batch_id}/${stageSlug}-${Date.now()}-${suffix}.${ext}`;

  const bucket = env.SUPABASE_STORAGE_BUCKET;
  const signed = await getStorageProvider().createSignedUploadUrl(
    bucket,
    objectPath,
  );

  return ok(c, {
    bucket,
    object_path: signed.path || objectPath,
    signed_upload_url: signed.signedUrl,
    token: signed.token,
    expires_in: env.SIGNED_UPLOAD_TTL_SECONDS,
  });
});

const ItemUploadUrlSchema = z.object({
  content_type: z.enum(ALLOWED_MIME, {
    errorMap: () => ({
      message: 'Format gambar harus JPEG, PNG, atau WebP.',
    }),
  }),
  file_size_bytes: z.number().int().positive('Ukuran file harus lebih dari 0 byte'),
});

storageRoutes.post('/item-upload-url', requireRole('leader'), async (c) => {
  const body = await parseJsonBody(c, ItemUploadUrlSchema);
  const env = getEnv();

  if (body.file_size_bytes > env.MAX_EVIDENCE_UPLOAD_BYTES) {
    throw new AppError(
      'VALIDATION_ERROR',
      `Ukuran file melebihi batas maksimal ${Math.round(env.MAX_EVIDENCE_UPLOAD_BYTES / 1024 / 1024)} MB.`,
      400,
    );
  }

  const ext = MIME_TO_EXT[body.content_type];
  const suffix = randomBytes(6).toString('hex');
  const objectPath = `items/item-${Date.now()}-${suffix}.${ext}`;
  const bucket = env.SUPABASE_STORAGE_BUCKET;

  const signed = await getStorageProvider().createSignedUploadUrl(
    bucket,
    objectPath,
  );

  return ok(c, {
    bucket,
    object_path: signed.path || objectPath,
    signed_upload_url: signed.signedUrl,
    token: signed.token,
    expires_in: env.SIGNED_UPLOAD_TTL_SECONDS,
  });
});

const V2UploadUrlSchema = z.object({
  category: z.enum(['qc-evidence', 'sj-revision', 'fg-part']),
  content_type: z.enum(ALLOWED_MIME, {
    errorMap: () => ({
      message: 'Format gambar harus JPEG, PNG, atau WebP.',
    }),
  }),
  file_size_bytes: z.number().int().positive('Ukuran file harus lebih dari 0 byte'),
});

storageRoutes.post('/v2-upload-url', async (c) => {
  const user = c.get('user');
  const body = await parseJsonBody(c, V2UploadUrlSchema);
  const env = getEnv();

  if (body.category === 'fg-part' && user.role !== 'leader') {
    throw new AppError(
      'FORBIDDEN_ROLE',
      'Hanya Leader yang dapat mengunggah foto master part FG.',
      403,
    );
  }

  if (body.file_size_bytes > env.MAX_EVIDENCE_UPLOAD_BYTES) {
    throw new AppError(
      'VALIDATION_ERROR',
      `Ukuran file melebihi batas maksimal ${Math.round(env.MAX_EVIDENCE_UPLOAD_BYTES / 1024 / 1024)} MB.`,
      400,
    );
  }

  const ext = MIME_TO_EXT[body.content_type];
  const suffix = randomBytes(6).toString('hex');
  const objectPath = `v2/${body.category}/${Date.now()}-${suffix}.${ext}`;
  const bucket = env.SUPABASE_STORAGE_BUCKET;

  const signed = await getStorageProvider().createSignedUploadUrl(
    bucket,
    objectPath,
  );

  return ok(c, {
    bucket,
    object_path: signed.path || objectPath,
    signed_upload_url: signed.signedUrl,
    token: signed.token,
    expires_in: env.SIGNED_UPLOAD_TTL_SECONDS,
  });
});

storageRoutes.get('/download-url', async (c) => {
  const user = c.get('user');
  const query = parseQuery(c, DownloadUrlQuerySchema);
  const safePath = sanitizeStoragePath(query.path);
  const env = getEnv();

  const sql = getSql();
  const logs = await sql<{ batch_id: string; created_by: string }[]>`
    SELECT ml.batch_id, jb.created_by
    FROM public.movement_logs ml
    JOIN public.job_batches jb ON jb.id = ml.batch_id
    WHERE ml.foto_bukti = ${safePath}
    LIMIT 1
  `;
  const match = logs[0];
  if (!match) {
    throw new AppError(
      'NOT_FOUND',
      'Foto bukti tidak ditemukan pada catatan audit batch.',
      404,
    );
  }
  if (user.role === 'pengirim' && match.created_by !== user.id) {
    throw new AppError(
      'FORBIDDEN_ROLE',
      'Anda tidak memiliki akses untuk melihat foto bukti batch ini.',
      403,
    );
  }

  const signed = await getStorageProvider().createSignedDownloadUrl(
    env.SUPABASE_STORAGE_BUCKET,
    safePath,
    env.SIGNED_DOWNLOAD_TTL_SECONDS,
  );

  return ok(c, {
    signed_url: signed.signedUrl,
    expires_in: env.SIGNED_DOWNLOAD_TTL_SECONDS,
  });
});
