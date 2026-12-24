import { createMiddleware } from 'hono/factory';
import { getSql } from '../db/client.js';
import { verifyAccessToken } from '../lib/crypto.js';
import { AppError } from '../lib/errors.js';
import type { AppVariables, AuthUser, UserRole } from '../types/domain.js';

/**
 * Middleware autentikasi JWT:
 * 1. Verifikasi signature & expiry JWT.
 * 2. Cek `users.is_active = true` dan `users.token_version === jwt.tv` di DB
 *    agar logout all-devices / penonaktifan akun langsung membatalkan access token lama.
 */
export const requireAuth = createMiddleware<{ Variables: AppVariables }>(
  async (c, next) => {
    const authHeader = c.req.header('Authorization');
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      throw new AppError(
        'UNAUTHORIZED',
        'Token otorisasi tidak ditemukan. Silakan masuk terlebih dahulu.',
        401,
      );
    }

    const token = authHeader.slice('Bearer '.length).trim();
    if (!token) {
      throw new AppError('UNAUTHORIZED', 'Token otorisasi kosong.', 401);
    }

    const payload = await verifyAccessToken(token);
    const sql = getSql();
    const rows = await sql<AuthUser[]>`
      SELECT id, username, name, role, lokasi, is_active, token_version
      FROM public.users
      WHERE id = ${payload.sub}
      LIMIT 1
    `;
    const user = rows[0];

    if (!user) {
      throw new AppError('UNAUTHORIZED', 'Akun pengguna tidak ditemukan.', 401);
    }
    if (!user.is_active) {
      throw new AppError(
        'TOKEN_REVOKED',
        'Akun Anda telah dinonaktifkan. Hubungi Leader QCC.',
        401,
      );
    }
    if (user.token_version !== payload.tv) {
      throw new AppError(
        'TOKEN_REVOKED',
        'Sesi Anda telah dicabut. Silakan masuk kembali.',
        401,
      );
    }

    c.set('user', user);
    await next();
  },
);

/**
 * Middleware RBAC: menolak akses lintas role dengan HTTP 403 FORBIDDEN_ROLE.
 */
export function requireRole(...allowedRoles: UserRole[]) {
  return createMiddleware<{ Variables: AppVariables }>(async (c, next) => {
    const user = c.get('user');
    if (!user) {
      throw new AppError('UNAUTHORIZED', 'Autentikasi diperlukan.', 401);
    }
    if (!allowedRoles.includes(user.role)) {
      throw new AppError(
        'FORBIDDEN_ROLE',
        'Akun Anda tidak memiliki hak akses untuk tindakan ini.',
        403,
      );
    }
    await next();
  });
}
