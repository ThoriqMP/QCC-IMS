import { Hono } from 'hono';
import { z } from 'zod';
import { getEnv } from '../config/env.js';
import { getSql } from '../db/client.js';
import { AppError } from '../lib/errors.js';
import { ok } from '../lib/response.js';
import { getStorageProvider, sanitizeStoragePath } from '../lib/supabase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { parseJsonBody, parseQuery, parseUuidParam } from '../middleware/validate.js';
import type { AppVariables, ItemTipe } from '../types/domain.js';

export const itemRoutes = new Hono<{ Variables: AppVariables }>();

itemRoutes.use('*', requireAuth);

const ListItemsQuerySchema = z.object({
  tipe: z.enum(['RAW', 'FG']).optional(),
  is_active: z
    .enum(['true', 'false'])
    .transform((v) => v === 'true')
    .optional(),
  search: z.string().trim().optional(),
  page: z.coerce.number().int().min(1).default(1),
  limit: z.coerce.number().int().min(1).max(100).default(50),
});

const CreateItemSchema = z.object({
  kode_part: z.string().trim().min(1, 'Kode part wajib diisi').max(64),
  nama_item: z.string().trim().min(1, 'Nama item wajib diisi').max(160),
  tipe: z.enum(['RAW', 'FG']),
  satuan: z.string().trim().min(1, 'Satuan wajib diisi').max(24),
  rasio_konversi: z.number().positive('Rasio konversi harus lebih dari 0'),
  tolerance_loss_pct: z
    .number()
    .min(0, 'Toleransi minimal 0%')
    .max(100, 'Toleransi maksimal 100%')
    .default(0),
  foto_item: z.string().trim().max(500).nullable().optional(),
});

const UpdateItemSchema = z
  .object({
    nama_item: z.string().trim().min(1).max(160).optional(),
    satuan: z.string().trim().min(1).max(24).optional(),
    rasio_konversi: z.number().positive().optional(),
    tolerance_loss_pct: z.number().min(0).max(100).optional(),
    foto_item: z.string().trim().max(500).nullable().optional(),
    is_active: z.boolean().optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: 'Minimal satu field harus diubah.',
  });

interface ItemRow {
  id: string;
  kode_part: string;
  nama_item: string;
  tipe: ItemTipe;
  satuan: string;
  rasio_konversi: string | number;
  tolerance_loss_pct: string | number;
  foto_item: string | null;
  is_active: boolean;
  created_at: string | Date;
  updated_at: string | Date;
}

function normalizeFotoItem(raw?: string | null): string | null {
  if (!raw || raw.trim().length === 0) return null;
  const trimmed = raw.trim();
  if (trimmed.startsWith('https://') || trimmed.startsWith('http://')) {
    return trimmed;
  }
  return sanitizeStoragePath(trimmed);
}

async function formatItem(row: ItemRow) {
  let fotoUrl: string | null = null;
  if (row.foto_item) {
    if (
      row.foto_item.startsWith('https://') ||
      row.foto_item.startsWith('http://')
    ) {
      fotoUrl = row.foto_item;
    } else {
      try {
        const signed = await getStorageProvider().createSignedDownloadUrl(
          getEnv().SUPABASE_STORAGE_BUCKET,
          row.foto_item,
          1800,
        );
        fotoUrl = signed.signedUrl;
      } catch {
        fotoUrl = null;
      }
    }
  }
  return {
    ...row,
    rasio_konversi: Number(row.rasio_konversi),
    tolerance_loss_pct: Number(row.tolerance_loss_pct),
    foto_url: fotoUrl,
  };
}

itemRoutes.get('/', async (c) => {
  const query = parseQuery(c, ListItemsQuerySchema);
  const sql = getSql();
  const offset = (query.page - 1) * query.limit;
  const searchPattern = query.search ? `%${query.search}%` : null;

  const [rows, countRows] = await Promise.all([
    sql<ItemRow[]>`
      SELECT id, kode_part, nama_item, tipe, satuan, rasio_konversi, tolerance_loss_pct, foto_item, is_active, created_at, updated_at
      FROM public.items
      WHERE (${query.tipe ?? null}::varchar IS NULL OR tipe = ${query.tipe ?? null})
        AND (${query.is_active ?? null}::boolean IS NULL OR is_active = ${query.is_active ?? null})
        AND (
          ${searchPattern}::text IS NULL
          OR kode_part ILIKE ${searchPattern}
          OR nama_item ILIKE ${searchPattern}
        )
      ORDER BY tipe ASC, kode_part ASC
      LIMIT ${query.limit}
      OFFSET ${offset}
    `,
    sql<{ total: string }[]>`
      SELECT COUNT(*)::text AS total
      FROM public.items
      WHERE (${query.tipe ?? null}::varchar IS NULL OR tipe = ${query.tipe ?? null})
        AND (${query.is_active ?? null}::boolean IS NULL OR is_active = ${query.is_active ?? null})
        AND (
          ${searchPattern}::text IS NULL
          OR kode_part ILIKE ${searchPattern}
          OR nama_item ILIKE ${searchPattern}
        )
    `,
  ]);

  const total = Number(countRows[0]?.total ?? '0');
  const formatted = await Promise.all(rows.map(formatItem));
  return ok(c, formatted, {
    page: query.page,
    limit: query.limit,
    total,
  });
});

itemRoutes.get('/:id', async (c) => {
  const id = parseUuidParam(c, 'id');
  const sql = getSql();
  const rows = await sql<ItemRow[]>`
    SELECT id, kode_part, nama_item, tipe, satuan, rasio_konversi, tolerance_loss_pct, foto_item, is_active, created_at, updated_at
    FROM public.items
    WHERE id = ${id}
    LIMIT 1
  `;
  const item = rows[0];
  if (!item) {
    throw new AppError('NOT_FOUND', 'Item tidak ditemukan.', 404);
  }
  return ok(c, await formatItem(item));
});

itemRoutes.post('/', requireRole('leader'), async (c) => {
  const body = await parseJsonBody(c, CreateItemSchema);
  const fotoItem = normalizeFotoItem(body.foto_item);
  const sql = getSql();

  const rows = await sql<ItemRow[]>`
    INSERT INTO public.items (
      kode_part, nama_item, tipe, satuan, rasio_konversi, tolerance_loss_pct, foto_item
    ) VALUES (
      ${body.kode_part},
      ${body.nama_item},
      ${body.tipe},
      ${body.satuan},
      ${body.rasio_konversi},
      ${body.tolerance_loss_pct},
      ${fotoItem}
    )
    RETURNING id, kode_part, nama_item, tipe, satuan, rasio_konversi, tolerance_loss_pct, foto_item, is_active, created_at, updated_at
  `;

  return ok(c, await formatItem(rows[0]!), undefined, 201);
});

itemRoutes.patch('/:id', requireRole('leader'), async (c) => {
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, UpdateItemSchema);
  const sql = getSql();

  const existingRows = await sql<ItemRow[]>`
    SELECT id, kode_part, nama_item, tipe, satuan, rasio_konversi, tolerance_loss_pct, foto_item, is_active, created_at, updated_at
    FROM public.items
    WHERE id = ${id}
    LIMIT 1
  `;
  const existing = existingRows[0];
  if (!existing) {
    throw new AppError('NOT_FOUND', 'Item tidak ditemukan.', 404);
  }

  const nextFotoItem =
    body.foto_item !== undefined
      ? normalizeFotoItem(body.foto_item)
      : existing.foto_item;

  const rows = await sql<ItemRow[]>`
    UPDATE public.items
    SET nama_item = ${body.nama_item ?? existing.nama_item},
        satuan = ${body.satuan ?? existing.satuan},
        rasio_konversi = ${body.rasio_konversi ?? Number(existing.rasio_konversi)},
        tolerance_loss_pct = ${body.tolerance_loss_pct ?? Number(existing.tolerance_loss_pct)},
        foto_item = ${nextFotoItem},
        is_active = ${body.is_active ?? existing.is_active}
    WHERE id = ${id}
    RETURNING id, kode_part, nama_item, tipe, satuan, rasio_konversi, tolerance_loss_pct, foto_item, is_active, created_at, updated_at
  `;

  return ok(c, await formatItem(rows[0]!));
});
