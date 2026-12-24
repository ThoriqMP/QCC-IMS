import { Hono } from 'hono';
import { z } from 'zod';
import { getEnv } from '../config/env.js';
import { getSql } from '../db/client.js';
import { withTransaction } from '../db/transaction.js';
import {
  sha256Hex,
  signAccessToken,
  signRefreshToken,
  verifyPassword,
  verifyRefreshToken,
} from '../lib/crypto.js';
import { AppError } from '../lib/errors.js';
import { ok } from '../lib/response.js';
import { requireAuth } from '../middleware/auth.js';
import { createRateLimiter } from '../middleware/rate-limit.js';
import { parseJsonBody } from '../middleware/validate.js';
import type { AppVariables, UserRole } from '../types/domain.js';

export const authRoutes = new Hono<{ Variables: AppVariables }>();

const LoginSchema = z.object({
  username: z.string().trim().min(1, 'Username wajib diisi').max(64),
  password: z.string().min(1, 'Kata sandi wajib diisi').max(128),
});

const RefreshSchema = z.object({
  refresh_token: z.string().min(1, 'Refresh token wajib diisi'),
});

const LogoutSchema = z
  .object({
    refresh_token: z.string().min(1).optional(),
    all_devices: z.boolean().default(false),
  })
  .default({ all_devices: false });

interface UserLoginRow {
  id: string;
  username: string;
  password_hash: string;
  name: string;
  role: UserRole;
  lokasi: string | null;
  is_active: boolean;
  token_version: number;
}

interface RefreshTokenRow {
  id: string;
  user_id: string;
  token_hash: string;
  expires_at: string | Date;
  revoked_at: string | Date | null;
}

authRoutes.post(
  '/login',
  async (c, next) => {
    const env = getEnv();
    const limiter = createRateLimiter({
      name: 'auth-login',
      windowMs: env.RATE_LIMIT_WINDOW_MS,
      maxRequests: env.RATE_LIMIT_LOGIN_MAX_REQUESTS,
    });
    return limiter(c, next);
  },
  async (c) => {
    const body = await parseJsonBody(c, LoginSchema);
    const sql = getSql();

    const rows = await sql<UserLoginRow[]>`
      SELECT id, username, password_hash, name, role, lokasi, is_active, token_version
      FROM public.users
      WHERE username = ${body.username}
      LIMIT 1
    `;
    const user = rows[0];

    if (!user || !user.is_active) {
      throw new AppError(
        'UNAUTHORIZED',
        'Username atau kata sandi salah, atau akun tidak aktif.',
        401,
      );
    }

    const passwordValid = await verifyPassword(body.password, user.password_hash);
    if (!passwordValid) {
      throw new AppError(
        'UNAUTHORIZED',
        'Username atau kata sandi salah.',
        401,
      );
    }

    const access = await signAccessToken({
      sub: user.id,
      username: user.username,
      role: user.role,
      tv: user.token_version,
    });
    const refresh = await signRefreshToken(user.id, user.token_version);
    const refreshHash = sha256Hex(refresh.token);

    await sql`
      INSERT INTO public.refresh_tokens (user_id, token_hash, expires_at)
      VALUES (${user.id}, ${refreshHash}, ${refresh.expiresAt.toISOString()})
    `;

    return ok(c, {
      access_token: access.token,
      refresh_token: refresh.token,
      expires_in: access.expiresIn,
      user: {
        id: user.id,
        username: user.username,
        name: user.name,
        role: user.role,
        lokasi: user.lokasi,
      },
    });
  },
);

authRoutes.post('/refresh', async (c) => {
  const body = await parseJsonBody(c, RefreshSchema);
  const payload = await verifyRefreshToken(body.refresh_token);
  const tokenHash = sha256Hex(body.refresh_token);

  const result = await withTransaction(async (tx) => {
    const tokenRows = await tx<RefreshTokenRow[]>`
      SELECT id, user_id, token_hash, expires_at, revoked_at
      FROM public.refresh_tokens
      WHERE token_hash = ${tokenHash}
      FOR UPDATE
    `;
    const stored = tokenRows[0];

    if (!stored) {
      throw new AppError('TOKEN_REVOKED', 'Refresh token tidak dikenali atau sudah dicabut.', 401);
    }

    // Reuse detection: jika token yang sudah dicabut dipakai lagi, cabut semua sesi user
    if (stored.revoked_at !== null) {
      await tx`
        UPDATE public.refresh_tokens
        SET revoked_at = NOW()
        WHERE user_id = ${stored.user_id}
          AND revoked_at IS NULL
      `;
      await tx`
        UPDATE public.users
        SET token_version = token_version + 1
        WHERE id = ${stored.user_id}
      `;
      throw new AppError(
        'TOKEN_REVOKED',
        'Refresh token sudah pernah digunakan atau dicabut. Silakan masuk kembali.',
        401,
      );
    }

    if (new Date(stored.expires_at).getTime() <= Date.now()) {
      throw new AppError('TOKEN_EXPIRED', 'Refresh token telah kedaluwarsa.', 401);
    }

    const userRows = await tx<UserLoginRow[]>`
      SELECT id, username, password_hash, name, role, lokasi, is_active, token_version
      FROM public.users
      WHERE id = ${stored.user_id}
      FOR UPDATE
    `;
    const user = userRows[0];

    if (!user || !user.is_active || user.token_version !== payload.tv) {
      await tx`
        UPDATE public.refresh_tokens
        SET revoked_at = NOW()
        WHERE id = ${stored.id}
      `;
      throw new AppError(
        'TOKEN_REVOKED',
        'Sesi tidak lagi berlaku atau akun telah dinonaktifkan.',
        401,
      );
    }

    const access = await signAccessToken({
      sub: user.id,
      username: user.username,
      role: user.role,
      tv: user.token_version,
    });
    const nextRefresh = await signRefreshToken(user.id, user.token_version);
    const nextHash = sha256Hex(nextRefresh.token);

    const inserted = await tx<{ id: string }[]>`
      INSERT INTO public.refresh_tokens (user_id, token_hash, expires_at)
      VALUES (${user.id}, ${nextHash}, ${nextRefresh.expiresAt.toISOString()})
      RETURNING id
    `;
    const nextId = inserted[0]?.id ?? null;

    await tx`
      UPDATE public.refresh_tokens
      SET revoked_at = NOW(), replaced_by_id = ${nextId}
      WHERE id = ${stored.id}
    `;

    return {
      access_token: access.token,
      refresh_token: nextRefresh.token,
      expires_in: access.expiresIn,
      user: {
        id: user.id,
        username: user.username,
        name: user.name,
        role: user.role,
        lokasi: user.lokasi,
      },
    };
  });

  return ok(c, result);
});

authRoutes.post('/logout', requireAuth, async (c) => {
  const user = c.get('user');
  let rawBody: unknown = {};
  try {
    const text = await c.req.text();
    if (text.trim().length > 0) {
      rawBody = JSON.parse(text);
    }
  } catch {
    throw new AppError('VALIDATION_ERROR', 'Body JSON logout tidak valid.', 400);
  }
  const parsed = LogoutSchema.safeParse(rawBody);
  if (!parsed.success) {
    throw new AppError('VALIDATION_ERROR', 'Data logout tidak valid.', 400);
  }

  const { refresh_token, all_devices } = parsed.data;

  await withTransaction(async (tx) => {
    if (all_devices) {
      await tx`
        UPDATE public.users
        SET token_version = token_version + 1
        WHERE id = ${user.id}
      `;
      await tx`
        UPDATE public.refresh_tokens
        SET revoked_at = NOW()
        WHERE user_id = ${user.id}
          AND revoked_at IS NULL
      `;
    } else if (refresh_token) {
      const hash = sha256Hex(refresh_token);
      await tx`
        UPDATE public.refresh_tokens
        SET revoked_at = NOW()
        WHERE user_id = ${user.id}
          AND token_hash = ${hash}
          AND revoked_at IS NULL
      `;
    } else {
      // Fallback aman bila klien tidak mengirim refresh_token saat logout
      await tx`
        UPDATE public.refresh_tokens
        SET revoked_at = NOW()
        WHERE user_id = ${user.id}
          AND revoked_at IS NULL
      `;
    }
  });

  return ok(c, { logged_out: true });
});

authRoutes.get('/me', requireAuth, async (c) => {
  const user = c.get('user');
  return ok(c, {
    id: user.id,
    username: user.username,
    name: user.name,
    role: user.role,
    lokasi: user.lokasi,
    is_active: user.is_active,
  });
});
