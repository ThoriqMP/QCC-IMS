import { Hono } from 'hono';
import { z } from 'zod';
import { getSql } from '../db/client.js';
import { sendPushToRoles } from '../lib/fcm.js';
import { ok } from '../lib/response.js';
import { requireAuth, requireRole } from '../middleware/auth.js';
import { parseJsonBody } from '../middleware/validate.js';
import type { AppVariables } from '../types/domain.js';

export const deviceRoutes = new Hono<{ Variables: AppVariables }>();

deviceRoutes.use('*', requireAuth);

const RegisterDeviceSchema = z.object({
  fcm_token: z.string().trim().min(20, 'FCM token tidak valid').max(4096),
  platform: z.enum(['android', 'ios', 'web']).default('android'),
  device_name: z.string().trim().max(120).optional(),
});

const UnregisterDeviceSchema = z.object({
  fcm_token: z.string().trim().min(20, 'FCM token tidak valid').max(4096),
});

deviceRoutes.post('/register', async (c) => {
  const body = await parseJsonBody(c, RegisterDeviceSchema);
  const user = c.get('user');
  const sql = getSql();

  await sql`
    INSERT INTO public.user_device_tokens (
      user_id, fcm_token, platform, device_name, is_active
    )
    VALUES (
      ${user.id},
      ${body.fcm_token},
      ${body.platform},
      ${body.device_name ?? null},
      TRUE
    )
    ON CONFLICT (fcm_token) DO UPDATE
    SET
      user_id = EXCLUDED.user_id,
      platform = EXCLUDED.platform,
      device_name = COALESCE(EXCLUDED.device_name, public.user_device_tokens.device_name),
      is_active = TRUE,
      updated_at = now()
  `;

  return ok(c, { registered: true });
});

deviceRoutes.post('/unregister', async (c) => {
  const body = await parseJsonBody(c, UnregisterDeviceSchema);
  const user = c.get('user');
  const sql = getSql();

  await sql`
    UPDATE public.user_device_tokens
    SET is_active = FALSE, updated_at = now()
    WHERE fcm_token = ${body.fcm_token} AND user_id = ${user.id}
  `;

  return ok(c, { unregistered: true });
});

const TestPushSchema = z.object({
  roles: z
    .array(z.enum(['qc_operator', 'qa_admin', 'leader']))
    .min(1)
    .default(['leader', 'qc_operator', 'qa_admin']),
  title: z.string().trim().min(1).max(120).default('Tes Notifikasi QCC IMS'),
  body: z
    .string()
    .trim()
    .min(1)
    .max(300)
    .default('Simulasi perubahan data: push notification real-time berfungsi.'),
  event_type: z
    .enum([
      'test',
      'sj_inbound',
      'qc_alert',
      'qa_ready',
      'leader_approval',
      'sj_outbound',
    ])
    .default('test'),
});

/**
 * POST /api/devices/test-push
 * Endpoint khusus pengujian push notification (tanpa mengubah data stok/SJ).
 * Hanya dapat dipanggil oleh role `leader`.
 */
deviceRoutes.post('/test-push', requireRole('leader'), async (c) => {
  const body = await parseJsonBody(c, TestPushSchema);
  const report = await sendPushToRoles({
    roles: body.roles,
    title: body.title,
    body: body.body,
    data: {
      type: body.event_type,
      is_test: 'true',
    },
  });

  return ok(c, report);
});
