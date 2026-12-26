import { Hono } from 'hono';
import { z } from 'zod';
import { getSql } from '../db/client.js';
import { ok } from '../lib/response.js';
import { requireAuth } from '../middleware/auth.js';
import { parseQuery, parseUuidParam } from '../middleware/validate.js';
import type { AppVariables } from '../types/domain.js';

export const notificationRoutes = new Hono<{ Variables: AppVariables }>();

notificationRoutes.use('*', requireAuth);

const ListNotificationsQuerySchema = z.object({
  status: z.enum(['all', 'unread', 'read']).default('all'),
  limit: z.coerce.number().int().min(1).max(100).default(50),
});

interface NotificationRow {
  id: string;
  title: string;
  body: string;
  event_type: string;
  part_id: string | null;
  part_code: string | null;
  part_name: string | null;
  sj_no: string | null;
  is_read: boolean;
  read_at: string | null;
  created_at: string;
}

/**
 * GET /api/notifications
 * Mengambil Bank Notifikasi milik user login (belum dibaca & riwayat) beserta unread_count.
 */
notificationRoutes.get('/', async (c) => {
  const user = c.get('user');
  const query = parseQuery(c, ListNotificationsQuerySchema);
  const sql = getSql();

  const [countRows, items] = await Promise.all([
    sql<{ unread_count: number }[]>`
      SELECT COUNT(*)::int AS unread_count
      FROM public.user_notifications
      WHERE user_id = ${user.id} AND is_read = FALSE
    `,
    sql<NotificationRow[]>`
      SELECT
        n.id,
        n.title,
        n.body,
        n.event_type,
        n.part_id,
        fp.internal_code AS part_code,
        fp.part_name,
        n.sj_no,
        n.is_read,
        n.read_at,
        n.created_at
      FROM public.user_notifications n
      LEFT JOIN public.fg_parts fp ON fp.id = n.part_id
      WHERE n.user_id = ${user.id}
        AND (
          ${query.status} = 'all'
          OR (${query.status} = 'unread' AND n.is_read = FALSE)
          OR (${query.status} = 'read' AND n.is_read = TRUE)
        )
      ORDER BY n.created_at DESC
      LIMIT ${query.limit}
    `,
  ]);

  return ok(c, {
    unread_count: countRows[0]?.unread_count ?? 0,
    items,
  });
});

/**
 * PATCH /api/notifications/:id/read
 * Menandai 1 notifikasi sebagai sudah dibaca.
 */
notificationRoutes.patch('/:id/read', async (c) => {
  const user = c.get('user');
  const id = parseUuidParam(c, 'id');
  const sql = getSql();

  await sql`
    UPDATE public.user_notifications
    SET is_read = TRUE, read_at = COALESCE(read_at, NOW())
    WHERE id = ${id} AND user_id = ${user.id}
  `;

  return ok(c, { id, is_read: true });
});

/**
 * POST /api/notifications/read-all
 * Menandai seluruh notifikasi belum dibaca milik user login sebagai sudah dibaca.
 */
notificationRoutes.post('/read-all', async (c) => {
  const user = c.get('user');
  const sql = getSql();

  await sql`
    UPDATE public.user_notifications
    SET is_read = TRUE, read_at = NOW()
    WHERE user_id = ${user.id} AND is_read = FALSE
  `;

  return ok(c, { all_read: true });
});
