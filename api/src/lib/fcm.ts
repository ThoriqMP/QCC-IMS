import { SignJWT, importPKCS8 } from 'jose';
import { getEnv } from '../config/env.js';
import { getSql } from '../db/client.js';
import type { UserRole } from '../types/domain.js';

interface CachedOAuthToken {
  accessToken: string;
  expiresAtMs: number;
}

let cachedGoogleToken: CachedOAuthToken | null = null;

function isFcmConfigured(): boolean {
  const env = getEnv();
  return Boolean(
    env.FIREBASE_PROJECT_ID?.trim() &&
      env.FIREBASE_CLIENT_EMAIL?.trim() &&
      env.FIREBASE_PRIVATE_KEY?.trim(),
  );
}

async function getGoogleAccessToken(): Promise<string | null> {
  if (!isFcmConfigured()) return null;

  const now = Date.now();
  if (cachedGoogleToken && cachedGoogleToken.expiresAtMs - now > 60_000) {
    return cachedGoogleToken.accessToken;
  }

  const env = getEnv();
  const privateKeyPem = env.FIREBASE_PRIVATE_KEY!.replace(/\\n/g, '\n');
  const key = await importPKCS8(privateKeyPem, 'RS256');

  const assertion = await new SignJWT({
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
  })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
    .setIssuer(env.FIREBASE_CLIENT_EMAIL!)
    .setSubject(env.FIREBASE_CLIENT_EMAIL!)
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
    if (process.env.NODE_ENV !== 'test') {
      console.error('[FCM] OAuth token exchange gagal:', res.status);
    }
    return null;
  }

  const json = (await res.json()) as {
    access_token?: string;
    expires_in?: number;
  };
  if (!json.access_token) return null;

  cachedGoogleToken = {
    accessToken: json.access_token,
    expiresAtMs: now + (json.expires_in ?? 3600) * 1000,
  };
  return json.access_token;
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
 * Mengirim push notification real-time via FCM HTTP v1 API ke perangkat aktif
 * milik role target. Bersifat aman (no-op jika FIREBASE_* belum dikonfigurasi
 * atau saat NODE_ENV=test) dan otomatis menonaktifkan token UNREGISTERED.
 */
export async function sendPushToRoles(
  payload: PushPayload,
): Promise<PushDeliveryReport> {
  if (process.env.NODE_ENV === 'test') {
    return { configured: false, targeted: 0, sent: 0, failed: 0, errors: [] };
  }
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
  if (payload.roles.length === 0) {
    return { configured: true, targeted: 0, sent: 0, failed: 0, errors: [] };
  }

  try {
    const sql = getSql();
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

    const accessToken = await getGoogleAccessToken();
    if (!accessToken) {
      return {
        configured: true,
        targeted: tokenRows.length,
        sent: 0,
        failed: tokenRows.length,
        errors: ['Gagal menukar Google OAuth2 access token dari Service Account.'],
      };
    }

    const projectId = getEnv().FIREBASE_PROJECT_ID!.trim();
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
