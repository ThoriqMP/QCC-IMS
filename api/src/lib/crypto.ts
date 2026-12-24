import { createHash, randomUUID } from 'node:crypto';
import bcrypt from 'bcryptjs';
import { SignJWT, jwtVerify, errors as joseErrors } from 'jose';
import { getEnv } from '../config/env.js';
import { AppError } from './errors.js';
import type { UserRole } from '../types/domain.js';

export interface AccessTokenPayload {
  sub: string;
  username: string;
  role: UserRole;
  tv: number;
}

export interface RefreshTokenPayload {
  sub: string;
  tv: number;
  jti: string;
}

export async function hashPassword(plain: string): Promise<string> {
  const rounds = getEnv().BCRYPT_ROUNDS;
  return bcrypt.hash(plain, rounds);
}

export async function verifyPassword(
  plain: string,
  hash: string,
): Promise<boolean> {
  if (!hash || hash.includes('PLACEHOLDER')) {
    return false;
  }
  return bcrypt.compare(plain, hash);
}

export function sha256Hex(input: string): string {
  return createHash('sha256').update(input).digest('hex');
}

/**
 * Serialisasi JSON kanonis (key terurut rekursif) untuk SHA-256 request_hash idempotency.
 */
export function canonicalJsonStringify(value: unknown): string {
  if (value === null || typeof value !== 'object') {
    return JSON.stringify(value);
  }
  if (Array.isArray(value)) {
    return `[${value.map((item) => canonicalJsonStringify(item)).join(',')}]`;
  }
  const obj = value as Record<string, unknown>;
  const keys = Object.keys(obj)
    .filter((k) => obj[k] !== undefined)
    .sort();
  const pairs = keys.map(
    (k) => `${JSON.stringify(k)}:${canonicalJsonStringify(obj[k])}`,
  );
  return `{${pairs.join(',')}}`;
}

export function computeRequestHash(payload: unknown): string {
  return sha256Hex(canonicalJsonStringify(payload));
}

function secretKey(secret: string): Uint8Array {
  return new TextEncoder().encode(secret);
}

/**
 * Parse durasi ringkas seperti "15m", "7d", "3600s" ke detik.
 */
export function parseDurationToSeconds(expr: string): number {
  const match = /^(\d+)([smhd])$/i.exec(expr.trim());
  if (!match) {
    const asNum = Number(expr);
    return Number.isFinite(asNum) && asNum > 0 ? Math.floor(asNum) : 900;
  }
  const amount = Number(match[1]);
  const unit = (match[2] ?? 's').toLowerCase();
  switch (unit) {
    case 's':
      return amount;
    case 'm':
      return amount * 60;
    case 'h':
      return amount * 3600;
    case 'd':
      return amount * 86400;
    default:
      return 900;
  }
}

export async function signAccessToken(
  payload: AccessTokenPayload,
): Promise<{ token: string; expiresIn: number }> {
  const env = getEnv();
  const expiresIn = parseDurationToSeconds(env.JWT_ACCESS_EXPIRES_IN);
  const token = await new SignJWT({
    username: payload.username,
    role: payload.role,
    tv: payload.tv,
  })
    .setProtectedHeader({ alg: 'HS256' })
    .setSubject(payload.sub)
    .setIssuedAt()
    .setExpirationTime(`${expiresIn}s`)
    .sign(secretKey(env.JWT_ACCESS_SECRET));

  return { token, expiresIn };
}

export async function signRefreshToken(
  sub: string,
  tv: number,
): Promise<{ token: string; jti: string; expiresAt: Date }> {
  const env = getEnv();
  const expiresIn = parseDurationToSeconds(env.JWT_REFRESH_EXPIRES_IN);
  const jti = randomUUID();
  const token = await new SignJWT({ tv })
    .setProtectedHeader({ alg: 'HS256' })
    .setSubject(sub)
    .setJti(jti)
    .setIssuedAt()
    .setExpirationTime(`${expiresIn}s`)
    .sign(secretKey(env.JWT_REFRESH_SECRET));

  const expiresAt = new Date(Date.now() + expiresIn * 1000);
  return { token, jti, expiresAt };
}

export async function verifyAccessToken(
  token: string,
): Promise<AccessTokenPayload> {
  const env = getEnv();
  try {
    const { payload } = await jwtVerify(token, secretKey(env.JWT_ACCESS_SECRET));
    if (
      typeof payload.sub !== 'string' ||
      typeof payload.username !== 'string' ||
      typeof payload.role !== 'string' ||
      typeof payload.tv !== 'number'
    ) {
      throw new AppError('UNAUTHORIZED', 'Payload token akses tidak valid.', 401);
    }
    return {
      sub: payload.sub,
      username: payload.username,
      role: payload.role as UserRole,
      tv: payload.tv,
    };
  } catch (err) {
    if (err instanceof AppError) throw err;
    if (err instanceof joseErrors.JWTExpired) {
      throw new AppError('TOKEN_EXPIRED', 'Access token telah kedaluwarsa.', 401);
    }
    throw new AppError('UNAUTHORIZED', 'Access token tidak valid.', 401);
  }
}

export async function verifyRefreshToken(
  token: string,
): Promise<RefreshTokenPayload> {
  const env = getEnv();
  try {
    const { payload } = await jwtVerify(token, secretKey(env.JWT_REFRESH_SECRET));
    if (
      typeof payload.sub !== 'string' ||
      typeof payload.tv !== 'number' ||
      typeof payload.jti !== 'string'
    ) {
      throw new AppError('UNAUTHORIZED', 'Payload refresh token tidak valid.', 401);
    }
    return {
      sub: payload.sub,
      tv: payload.tv,
      jti: payload.jti,
    };
  } catch (err) {
    if (err instanceof AppError) throw err;
    if (err instanceof joseErrors.JWTExpired) {
      throw new AppError('TOKEN_EXPIRED', 'Refresh token telah kedaluwarsa.', 401);
    }
    throw new AppError('UNAUTHORIZED', 'Refresh token tidak valid.', 401);
  }
}
