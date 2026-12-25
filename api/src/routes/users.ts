import { Hono } from 'hono';
import { z } from 'zod';
import { getSql } from '../db/client.js';
import { withTransaction } from '../db/transaction.js';
import { hashPassword } from '../lib/crypto.js';
import { AppError } from '../lib/errors.js';
import { ok } from '../lib/response.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { parseJsonBody, parseQuery, parseUuidParam } from '../middleware/validate.js';
import type { AppVariables, UserRole } from '../types/domain.js';

export const userRoutes = new Hono<{ Variables: AppVariables }>();

userRoutes.use('*', requireAuth);

const ROLE_ENUM = z.enum([
  'qc_operator',
  'qa_admin',
  'leader',
  'pengirim',
  'penerima',
]);

const ListUsersQuerySchema = z.object({
  role: ROLE_ENUM.optional(),
  is_active: z
    .enum(['true', 'false'])
    .transform((v) => v === 'true')
    .optional(),
  search: z.string().trim().optional(),
  page: z.coerce.number().int().min(1).default(1),
  limit: z.coerce.number().int().min(1).max(100).default(20),
});

const CreateUserSchema = z.object({
  username: z
    .string()
    .trim()
    .min(3, 'Username minimal 3 karakter')
    .max(64)
    .regex(/^[a-zA-Z0-9._-]+$/, 'Username hanya boleh huruf, angka, titik, garis bawah, atau strip'),
  password: z.string().min(8, 'Kata sandi minimal 8 karakter').max(128),
  name: z.string().trim().min(1, 'Nama wajib diisi').max(120),
  role: ROLE_ENUM,
  lokasi: z.string().trim().max(120).nullable().optional(),
});

const UpdateUserSchema = z
  .object({
    name: z.string().trim().min(1).max(120).optional(),
    role: ROLE_ENUM.optional(),
    lokasi: z.string().trim().max(120).nullable().optional(),
    is_active: z.boolean().optional(),
    new_password: z.string().min(8, 'Kata sandi baru minimal 8 karakter').max(128).optional(),
  })
  .refine((data) => Object.keys(data).length > 0, {
    message: 'Minimal satu field harus diubah.',
  });

interface SafeUserRow {
  id: string;
  username: string;
  name: string;
  role: UserRole;
  lokasi: string | null;
  is_active: boolean;
  created_at: string | Date;
  updated_at: string | Date;
}

userRoutes.get('/', async (c) => {
  const query = parseQuery(c, ListUsersQuerySchema);
  const sql = getSql();
  const offset = (query.page - 1) * query.limit;
  const searchPattern = query.search ? `%${query.search}%` : null;

  const [rows, countRows] = await Promise.all([
    sql<SafeUserRow[]>`
      SELECT id, username, name, role, lokasi, is_active, created_at, updated_at
      FROM public.users
      WHERE (${query.role ?? null}::varchar IS NULL OR role = ${query.role ?? null})
        AND (${query.is_active ?? null}::boolean IS NULL OR is_active = ${query.is_active ?? null})
        AND (
          ${searchPattern}::text IS NULL
          OR username ILIKE ${searchPattern}
          OR name ILIKE ${searchPattern}
          OR COALESCE(lokasi, '') ILIKE ${searchPattern}
        )
      ORDER BY created_at DESC
      LIMIT ${query.limit}
      OFFSET ${offset}
    `,
    sql<{ total: string }[]>`
      SELECT COUNT(*)::text AS total
      FROM public.users
      WHERE (${query.role ?? null}::varchar IS NULL OR role = ${query.role ?? null})
        AND (${query.is_active ?? null}::boolean IS NULL OR is_active = ${query.is_active ?? null})
        AND (
          ${searchPattern}::text IS NULL
          OR username ILIKE ${searchPattern}
          OR name ILIKE ${searchPattern}
          OR COALESCE(lokasi, '') ILIKE ${searchPattern}
        )
    `,
  ]);

  const total = Number(countRows[0]?.total ?? '0');
  return ok(c, rows, { page: query.page, limit: query.limit, total });
});

userRoutes.post('/', requireRole('leader'), async (c) => {
  const body = await parseJsonBody(c, CreateUserSchema);
  const passwordHash = await hashPassword(body.password);
  const sql = getSql();

  const rows = await sql<SafeUserRow[]>`
    INSERT INTO public.users (username, password_hash, name, role, lokasi)
    VALUES (${body.username}, ${passwordHash}, ${body.name}, ${body.role}, ${body.lokasi ?? null})
    RETURNING id, username, name, role, lokasi, is_active, created_at, updated_at
  `;

  return ok(c, rows[0], undefined, 201);
});

userRoutes.patch('/:id', requireRole('leader'), async (c) => {
  const id = parseUuidParam(c, 'id');
  const body = await parseJsonBody(c, UpdateUserSchema);

  const updated = await withTransaction(async (tx) => {
    const existingRows = await tx<
      (SafeUserRow & { token_version: number })[]
    >`
      SELECT id, username, name, role, lokasi, is_active, token_version, created_at, updated_at
      FROM public.users
      WHERE id = ${id}
      FOR UPDATE
    `;
    const existing = existingRows[0];
    if (!existing) {
      throw new AppError('NOT_FOUND', 'Pengguna tidak ditemukan.', 404);
    }

    const nextName = body.name ?? existing.name;
    const nextRole = body.role ?? existing.role;
    const nextLokasi = body.lokasi !== undefined ? body.lokasi : existing.lokasi;
    const nextIsActive = body.is_active ?? existing.is_active;

    const shouldRevokeSessions =
      (body.is_active === false && existing.is_active) ||
      (body.role !== undefined && body.role !== existing.role) ||
      body.new_password !== undefined;

    const nextTokenVersion = shouldRevokeSessions
      ? existing.token_version + 1
      : existing.token_version;

    let rows: SafeUserRow[];
    if (body.new_password !== undefined) {
      const nextHash = await hashPassword(body.new_password);
      rows = await tx<SafeUserRow[]>`
        UPDATE public.users
        SET name = ${nextName},
            role = ${nextRole},
            lokasi = ${nextLokasi},
            is_active = ${nextIsActive},
            password_hash = ${nextHash},
            token_version = ${nextTokenVersion}
        WHERE id = ${id}
        RETURNING id, username, name, role, lokasi, is_active, created_at, updated_at
      `;
    } else {
      rows = await tx<SafeUserRow[]>`
        UPDATE public.users
        SET name = ${nextName},
            role = ${nextRole},
            lokasi = ${nextLokasi},
            is_active = ${nextIsActive},
            token_version = ${nextTokenVersion}
        WHERE id = ${id}
        RETURNING id, username, name, role, lokasi, is_active, created_at, updated_at
      `;
    }

    if (shouldRevokeSessions) {
      await tx`
        UPDATE public.refresh_tokens
        SET revoked_at = NOW()
        WHERE user_id = ${id}
          AND revoked_at IS NULL
      `;
    }

    return rows[0]!;
  });

  return ok(c, updated);
});
