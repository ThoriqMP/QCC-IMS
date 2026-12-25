import { Hono } from 'hono';
import { z } from 'zod';
import { getEnv } from '../config/env.js';
import { getSql } from '../db/client.js';
import { AppError } from '../lib/errors.js';
import { ok } from '../lib/response.js';
import { getStorageProvider } from '../lib/supabase.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import {
  parseJsonBody,
  parseQuery,
  parseUuidParam,
} from '../middleware/validate.js';
import type { AppVariables, FgPartRow } from '../types/domain.js';

export const fgPartRoutes = new Hono<{ Variables: AppVariables }>();

fgPartRoutes.use('*', requireAuth);

/** Normalisasi Part No: huruf besar, hapus spasi berlebih & titik di akhir (mis. "AE259924-0690." -> "AE259924-0690") */
export function normalizePartNo(raw: string): string {
  return raw.trim().replace(/\.+$/g, '').replace(/\s+/g, ' ').toUpperCase();
}

const ListFgPartsQuerySchema = z.object({
  is_active: z
    .enum(['true', 'false'])
    .transform((v) => v === 'true')
    .optional(),
  search: z.string().trim().optional(),
  limit: z.coerce.number().int().min(1).max(200).default(100),
});

const CreateFgPartSchema = z.object({
  internal_code: z.string().trim().max(20).nullable().optional(),
  part_no: z.string().trim().min(2, 'Part No wajib diisi').max(60),
  part_name: z.string().trim().min(2, 'Nama Part wajib diisi').max(150),
  display_alias: z.string().trim().max(150).nullable().optional(),
  lot_size: z.coerce.number().int().positive('Lot Size harus > 0'),
  target_3d_qty: z.coerce.number().int().min(0).default(0),
  foto_part: z.string().trim().max(500).nullable().optional(),
  sort_order: z.coerce.number().int().min(1).max(9999).default(999),
});

const UpdateFgPartSchema = z
  .object({
    internal_code: z.string().trim().max(20).nullable().optional(),
    part_no: z.string().trim().min(2).max(60).optional(),
    part_name: z.string().trim().min(2).max(150).optional(),
    display_alias: z.string().trim().max(150).nullable().optional(),
    lot_size: z.coerce.number().int().positive().optional(),
    target_3d_qty: z.coerce.number().int().min(0).optional(),
    foto_part: z.string().trim().max(500).nullable().optional(),
    sort_order: z.coerce.number().int().min(1).max(9999).optional(),
    is_active: z.boolean().optional(),
  })
  .refine((d) => Object.keys(d).length > 0, {
    message: 'Minimal satu field harus diubah.',
  });

async function attachPhotoUrl(
  rows: FgPartRow[],
): Promise<(FgPartRow & { foto_url: string | null })[]> {
  const env = getEnv();
  const storage = getStorageProvider();
  return Promise.all(
    rows.map(async (row) => {
      if (!row.foto_part) return { ...row, foto_url: null };
      try {
        const signed = await storage.createSignedDownloadUrl(
          env.SUPABASE_STORAGE_BUCKET,
          row.foto_part,
          env.SIGNED_DOWNLOAD_TTL_SECONDS,
        );
        return { ...row, foto_url: signed.signedUrl };
      } catch {
        return { ...row, foto_url: null };
      }
    }),
  );
}

fgPartRoutes.get('/', async (c) => {
  const query = parseQuery(c, ListFgPartsQuerySchema);
  const sql = getSql();
  const searchPattern = query.search ? `%${query.search}%` : null;

  const rows = await sql<FgPartRow[]>`
    SELECT *
    FROM public.fg_parts
    WHERE (${query.is_active ?? null}::boolean IS NULL OR is_active = ${query.is_active ?? null})
      AND (
        ${searchPattern}::text IS NULL
        OR part_no ILIKE ${searchPattern}
        OR part_name ILIKE ${searchPattern}
        OR COALESCE(internal_code, '') ILIKE ${searchPattern}
        OR COALESCE(display_alias, '') ILIKE ${searchPattern}
      )
    ORDER BY sort_order ASC, part_name ASC
    LIMIT ${query.limit}
  `;

  const enriched = await attachPhotoUrl(rows);
  return ok(c, enriched, { total: enriched.length });
});

fgPartRoutes.post('/', requireRole('leader'), async (c) => {
  const body = await parseJsonBody(c, CreateFgPartSchema);
  const sql = getSql();
  const normalizedPartNo = normalizePartNo(body.part_no);

  const inserted = await sql<FgPartRow[]>`
    INSERT INTO public.fg_parts (
      internal_code, part_no, part_name, display_alias,
      lot_size, target_3d_qty, foto_part, sort_order
    ) VALUES (
      ${body.internal_code || null},
      ${normalizedPartNo},
      ${body.part_name},
      ${body.display_alias || null},
      ${body.lot_size},
      ${body.target_3d_qty},
      ${body.foto_part ?? null},
      ${body.sort_order}
    )
    RETURNING *
  `;

  const [enriched] = await attachPhotoUrl(inserted);
  return ok(c, enriched, undefined, 201);
});

fgPartRoutes.patch('/:id', requireRole('leader'), async (c) => {
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, UpdateFgPartSchema);
  const sql = getSql();

  const existingRows = await sql<FgPartRow[]>`
    SELECT * FROM public.fg_parts WHERE id = ${id} LIMIT 1
  `;
  const existing = existingRows[0];
  if (!existing) {
    throw new AppError('NOT_FOUND', 'Part FG tidak ditemukan.', 404);
  }

  const nextPartNo =
    body.part_no !== undefined ? normalizePartNo(body.part_no) : existing.part_no;

  const updated = await sql<FgPartRow[]>`
    UPDATE public.fg_parts
    SET internal_code = ${body.internal_code !== undefined ? body.internal_code || null : existing.internal_code},
        part_no       = ${nextPartNo},
        part_name     = ${body.part_name ?? existing.part_name},
        display_alias = ${body.display_alias !== undefined ? body.display_alias || null : existing.display_alias},
        lot_size      = ${body.lot_size ?? existing.lot_size},
        target_3d_qty = ${body.target_3d_qty ?? existing.target_3d_qty},
        foto_part     = ${body.foto_part !== undefined ? body.foto_part : existing.foto_part},
        sort_order    = ${body.sort_order ?? existing.sort_order},
        is_active     = ${body.is_active ?? existing.is_active}
    WHERE id = ${id}
    RETURNING *
  `;

  const [enriched] = await attachPhotoUrl(updated);
  return ok(c, enriched);
});

// Master Defect Categories (ditempel di /api/fg-parts/defect-categories & /api/defect-categories)
export const defectCategoryRoutes = new Hono<{ Variables: AppVariables }>();
defectCategoryRoutes.use('*', requireAuth);

interface DefectCategoryRow {
  id: string;
  code: string;
  name: string;
  is_active: boolean;
}

defectCategoryRoutes.get('/', async (c) => {
  const sql = getSql();
  const rows = await sql<DefectCategoryRow[]>`
    SELECT id, code, name, is_active
    FROM public.defect_categories
    WHERE is_active = true
    ORDER BY name ASC
  `;
  return ok(c, rows);
});

const CreateDefectCategorySchema = z.object({
  code: z.string().trim().min(2).max(30),
  name: z.string().trim().min(2).max(100),
});

defectCategoryRoutes.post('/', requireRole('leader'), async (c) => {
  const body = await parseJsonBody(c, CreateDefectCategorySchema);
  const sql = getSql();
  const rows = await sql<DefectCategoryRow[]>`
    INSERT INTO public.defect_categories (code, name)
    VALUES (${body.code.toUpperCase()}, ${body.name})
    RETURNING id, code, name, is_active
  `;
  return ok(c, rows[0], undefined, 201);
});
