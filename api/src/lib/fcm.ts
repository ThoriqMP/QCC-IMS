import { SignJWT, importPKCS8 } from 'jose';
import { getEnv } from '../config/env.js';
import { getSql } from '../db/client.js';
import type { UserRole } from '../types/domain.js';

interface CachedOAuthToken {
  accessToken: string;
  expiresAtMs: number;
}

let cachedGoogleToken: CachedOAuthToken | null = null;

function cleanEnvVal(v?: string): string {
  if (!v) return '';
  let s = v.trim();
  if (
    (s.startsWith('"') && s.endsWith('"')) ||
    (s.startsWith("'") && s.endsWith("'"))
  ) {
    s = s.slice(1, -1).trim();
  }
  return s;
}

function isFcmConfigured(): boolean {
  const env = getEnv();
  return Boolean(
    cleanEnvVal(env.FIREBASE_PROJECT_ID) &&
      cleanEnvVal(env.FIREBASE_CLIENT_EMAIL) &&
      cleanEnvVal(env.FIREBASE_PRIVATE_KEY),
  );
}

async function getGoogleAccessToken(): Promise<{
  token: string | null;
  error?: string;
}> {
  if (!isFcmConfigured()) return { token: null, error: 'FCM belum dikonfigurasi.' };

  const now = Date.now();
  if (cachedGoogleToken && cachedGoogleToken.expiresAtMs - now > 60_000) {
    return { token: cachedGoogleToken.accessToken };
  }

  const env = getEnv();
  const clientEmail = cleanEnvVal(env.FIREBASE_CLIENT_EMAIL);
  const privateKeyPem = cleanEnvVal(env.FIREBASE_PRIVATE_KEY)
    .replace(/\\r\\n/g, '\n')
    .replace(/\\n/g, '\n')
    .replace(/\r\n/g, '\n');

  let key;
  try {
    key = await importPKCS8(privateKeyPem, 'RS256');
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    return {
      token: null,
      error: `Format FIREBASE_PRIVATE_KEY tidak valid: ${msg}`,
    };
  }

  const assertion = await new SignJWT({
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
  })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
    .setIssuer(clientEmail)
    .setSubject(clientEmail)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt()
    .setExpirationTime('1h')
    .sign(key);

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });

  if (!res.ok) {
    const errBody = await res.text();
    if (process.env.NODE_ENV !== 'test') {
      console.error('[FCM] OAuth token exchange gagal:', res.status, errBody);
    }
    return {
      token: null,
      error: `Google OAuth HTTP ${res.status}: ${errBody.slice(0, 220)}`,
    };
  }

  const json = (await res.json()) as {
    access_token?: string;
    expires_in?: number;
  };
  if (!json.access_token) {
    return { token: null, error: 'Google OAuth tidak mengembalikan access_token.' };
  }

  cachedGoogleToken = {
    accessToken: json.access_token,
    expiresAtMs: now + (json.expires_in ?? 3600) * 1000,
  };
  return { token: json.access_token };
}

export interface PushPayload {
  roles: UserRole[];
  excludeUserId?: string;
  title: string;
  body: string;
  data?: Record<string, string>;
}

export interface PushDeliveryReport {
  configured: boolean;
  targeted: number;
  sent: number;
  failed: number;
  errors: string[];
}

/**
 * Menyimpan notifikasi ke Bank Notifikasi (`user_notifications`) untuk seluruh user aktif
 * pada role target, lalu mengirim push notification real-time via FCM HTTP v1 API.
 */
export async function sendPushToRoles(
  payload: PushPayload,
): Promise<PushDeliveryReport> {
  if (process.env.NODE_ENV === 'test') {
    return { configured: false, targeted: 0, sent: 0, failed: 0, errors: [] };
  }
  if (payload.roles.length === 0) {
    return {
      configured: isFcmConfigured(),
      targeted: 0,
      sent: 0,
      failed: 0,
      errors: [],
    };
  }

  try {
    const sql = getSql();

    // 1. Simpan ke Bank Notifikasi (user_notifications) agar tidak pernah hilang
    const eventType = payload.data?.type ?? 'general';
    const rawPartId = payload.data?.part_id;
    const partId =
      rawPartId &&
      /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
        rawPartId,
      )
        ? rawPartId
        : null;
    const sjNo = payload.data?.sj_no ?? null;

    await sql`
      INSERT INTO public.user_notifications (
        user_id, title, body, event_type, part_id, sj_no, payload
      )
      SELECT
        u.id,
        ${payload.title.slice(0, 160)},
        ${payload.body},
        ${eventType.slice(0, 40)},
        ${partId}::uuid,
        ${sjNo},
        ${sql.json(payload.data ?? {})}
      FROM public.users u
      WHERE u.is_active = TRUE
        AND u.role = ANY(${payload.roles}::text[])
        AND (${payload.excludeUserId ?? null}::uuid IS NULL OR u.id <> ${payload.excludeUserId ?? null}::uuid)
    `;

    if (!isFcmConfigured()) {
      return {
        configured: false,
        targeted: 0,
        sent: 0,
        failed: 0,
        errors: [
          'FIREBASE_PROJECT_ID / FIREBASE_CLIENT_EMAIL / FIREBASE_PRIVATE_KEY belum lengkap di environment server.',
        ],
      };
    }

    // 2. Kirim FCM Push Notification ke perangkat aktif
    const tokenRows = await sql<{ id: string; fcm_token: string }[]>`
      SELECT udt.id, udt.fcm_token
      FROM public.user_device_tokens udt
      JOIN public.users u ON u.id = udt.user_id
      WHERE udt.is_active = TRUE
        AND u.is_active = TRUE
        AND u.role = ANY(${payload.roles}::text[])
        AND (${payload.excludeUserId ?? null}::uuid IS NULL OR udt.user_id <> ${payload.excludeUserId ?? null}::uuid)
      LIMIT 200
    `;

    if (tokenRows.length === 0) {
      return { configured: true, targeted: 0, sent: 0, failed: 0, errors: [] };
    }

    const oauth = await getGoogleAccessToken();
    if (!oauth.token) {
      return {
        configured: true,
        targeted: tokenRows.length,
        sent: 0,
        failed: tokenRows.length,
        errors: [
          oauth.error ??
            'Gagal menukar Google OAuth2 access token dari Service Account.',
        ],
      };
    }

    const projectId = cleanEnvVal(getEnv().FIREBASE_PROJECT_ID);
    const accessToken = oauth.token;
    const endpoint = `https://fcm.googleapis.com/v1/projects/${projectId}/messages:send`;
    const invalidTokenIds: string[] = [];
    const errors: string[] = [];
    let sent = 0;
    let failed = 0;

    await Promise.allSettled(
      tokenRows.map(async (row) => {
        const res = await fetch(endpoint, {
          method: 'POST',
          headers: {
            Authorization: `Bearer ${accessToken}`,
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            message: {
              token: row.fcm_token,
              notification: {
                title: payload.title,
                body: payload.body,
              },
              android: {
                priority: 'high',
                notification: {
                  channel_id: 'qcc_ims_high_priority',
                  sound: 'default',
                },
              },
              data: {
                ...(payload.data ?? {}),
                sent_at: new Date().toISOString(),
              },
            },
          }),
        });

        if (res.ok) {
          sent += 1;
        } else {
          failed += 1;
          const text = await res.text();
          errors.push(`HTTP ${res.status}: ${text.slice(0, 180)}`);
          if (
            res.status === 404 ||
            text.includes('UNREGISTERED') ||
            text.includes('INVALID_ARGUMENT')
          ) {
            invalidTokenIds.push(row.id);
          }
        }
      }),
    );

    if (invalidTokenIds.length > 0) {
      await sql`
        UPDATE public.user_device_tokens
        SET is_active = FALSE, updated_at = now()
        WHERE id = ANY(${invalidTokenIds}::uuid[])
      `;
    }

    return {
      configured: true,
      targeted: tokenRows.length,
      sent,
      failed,
      errors,
    };
  } catch (err) {
    const msg = err instanceof Error ? err.message : String(err);
    if (process.env.NODE_ENV !== 'test') {
      console.error('[FCM] Gagal mengirim push notification:', err);
    }
    return {
      configured: true,
      targeted: 0,
      sent: 0,
      failed: 1,
      errors: [msg],
    };
  }
}
