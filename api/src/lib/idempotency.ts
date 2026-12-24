import type { Context } from 'hono';
import type { ContentfulStatusCode } from 'hono/utils/http-status';
import type { SqlExecutor, SqlTransaction } from '../db/client.js';
import { getSql } from '../db/client.js';
import { computeRequestHash } from './crypto.js';
import { AppError, isPostgresError } from './errors.js';
import { buildSuccessBody } from './response.js';

export interface IdempotencyRecord {
  id: string;
  idempotency_key: string;
  request_hash: string;
  response_status: number;
  response_body: Record<string, unknown>;
}

export interface IdempotencyScope {
  idempotencyKey: string;
  userId: string;
  method: string;
  path: string;
  requestHash: string;
}

export function extractIdempotencyKey(c: Context, required = true): string | null {
  const raw = c.req.header('Idempotency-Key')?.trim() ?? '';
  if (!raw) {
    if (required) {
      throw new AppError(
        'VALIDATION_ERROR',
        'Header Idempotency-Key wajib disertakan pada operasi mutasi.',
        400,
      );
    }
    return null;
  }
  if (raw.length > 128) {
    throw new AppError(
      'VALIDATION_ERROR',
      'Header Idempotency-Key maksimal 128 karakter.',
      400,
    );
  }
  return raw;
}

export function buildIdempotencyScope(
  c: Context,
  userId: string,
  idempotencyKey: string,
  payload: unknown,
): IdempotencyScope {
  return {
    idempotencyKey,
    userId,
    method: c.req.method.toUpperCase(),
    path: c.req.path,
    requestHash: computeRequestHash(payload),
  };
}

export async function findIdempotencyRecord(
  sql: SqlExecutor,
  scope: IdempotencyScope,
): Promise<IdempotencyRecord | null> {
  const rows = await sql<IdempotencyRecord[]>`
    SELECT id, idempotency_key, request_hash, response_status, response_body
    FROM public.idempotency_keys
    WHERE user_id = ${scope.userId}
      AND method = ${scope.method}
      AND path = ${scope.path}
      AND idempotency_key = ${scope.idempotencyKey}
      AND expires_at > NOW()
    LIMIT 1
  `;
  return rows[0] ?? null;
}

export async function saveIdempotencyRecord(
  tx: SqlTransaction,
  scope: IdempotencyScope,
  responseStatus: number,
  responseBody: Record<string, unknown>,
): Promise<void> {
  await tx`
    INSERT INTO public.idempotency_keys (
      idempotency_key, user_id, method, path,
      request_hash, response_status, response_body
    ) VALUES (
      ${scope.idempotencyKey},
      ${scope.userId},
      ${scope.method},
      ${scope.path},
      ${scope.requestHash},
      ${responseStatus},
      ${JSON.stringify(responseBody)}::jsonb
    )
  `;
}

function replayResponse(c: Context, existing: IdempotencyRecord, requestHash: string) {
  if (existing.request_hash !== requestHash) {
    throw new AppError(
      'IDEMPOTENCY_CONFLICT',
      'Idempotency-Key yang sama digunakan ulang dengan payload request yang berbeda.',
      409,
    );
  }
  c.header('Idempotency-Replayed', 'true');
  const body = { ...existing.response_body };
  const prevMeta =
    typeof body.meta === 'object' && body.meta !== null
      ? (body.meta as Record<string, unknown>)
      : {};
  body.meta = { ...prevMeta, replayed: true };
  return c.json(body, existing.response_status as ContentfulStatusCode);
}

/**
 * Menjalankan operasi mutasi secara idempotent:
 * 1. Cek `idempotency_keys` sebelum mutasi -> replay jika sudah ada & request_hash cocok.
 * 2. Jalankan mutasi + simpan snapshot response ke `idempotency_keys` dalam 1 transaksi DB.
 * 3. Jika terjadi race condition (`23505` pada unique index idempotency), baca ulang dan replay.
 */
export async function executeIdempotent<T>(
  c: Context,
  userId: string,
  payload: unknown,
  successStatus: ContentfulStatusCode,
  handler: (
    tx: SqlTransaction,
    idempotencyKey: string,
    requestHash: string,
  ) => Promise<{ data: T; meta?: Record<string, unknown> }>,
) {
  const idempotencyKey = extractIdempotencyKey(c, true)!;
  const scope = buildIdempotencyScope(c, userId, idempotencyKey, payload);
  const sql = getSql();

  const preExisting = await findIdempotencyRecord(sql, scope);
  if (preExisting) {
    return replayResponse(c, preExisting, scope.requestHash);
  }

  try {
    const responseBody = await sql.begin(async (tx) => {
      const lockedExisting = await findIdempotencyRecord(tx, scope);
      if (lockedExisting) {
        return { __replayed: true as const, record: lockedExisting };
      }

      const result = await handler(tx, idempotencyKey, scope.requestHash);
      const envelope = buildSuccessBody(result.data, result.meta) as unknown as Record<
        string,
        unknown
      >;
      await saveIdempotencyRecord(tx, scope, successStatus, envelope);
      return { __replayed: false as const, envelope };
    });

    if (responseBody.__replayed) {
      return replayResponse(c, responseBody.record, scope.requestHash);
    }
    return c.json(responseBody.envelope, successStatus);
  } catch (err) {
    if (isPostgresError(err) && err.code === '23505') {
      const constraint = err.constraint_name ?? err.constraint ?? '';
      if (constraint.includes('idempotency')) {
        const afterRace = await findIdempotencyRecord(sql, scope);
        if (afterRace) {
          return replayResponse(c, afterRace, scope.requestHash);
        }
      }
    }
    throw err;
  }
}
