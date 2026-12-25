import type { ContentfulStatusCode } from 'hono/utils/http-status';

export type ErrorCode =
  | 'VALIDATION_ERROR'
  | 'MISSING_EVIDENCE'
  | 'UNAUTHORIZED'
  | 'TOKEN_EXPIRED'
  | 'TOKEN_REVOKED'
  | 'FORBIDDEN_ROLE'
  | 'NOT_FOUND'
  | 'DUPLICATE_KEY'
  | 'INVALID_TRANSITION'
  | 'DISCREPANCY_OPEN'
  | 'BATCH_LOCKED'
  | 'IDEMPOTENCY_CONFLICT'
  | 'MATERIAL_BALANCE_EXCEEDED'
  | 'RATE_LIMITED'
  | 'LOG_IMMUTABLE'
  | 'FEATURE_DISABLED'
  | 'INSUFFICIENT_STOCK'
  | 'INTERNAL_ERROR';

export class AppError extends Error {
  public readonly code: ErrorCode;
  public readonly status: ContentfulStatusCode;
  public readonly details?: unknown;

  constructor(
    code: ErrorCode,
    message: string,
    status: ContentfulStatusCode,
    details?: unknown,
  ) {
    super(message);
    this.name = 'AppError';
    this.code = code;
    this.status = status;
    this.details = details;
  }
}

export interface PostgresLikeError {
  code?: string;
  constraint_name?: string;
  constraint?: string;
  detail?: string;
  message?: string;
  hint?: string;
}

export function isPostgresError(err: unknown): err is PostgresLikeError {
  return (
    typeof err === 'object' &&
    err !== null &&
    'code' in err &&
    typeof (err as { code?: unknown }).code === 'string'
  );
}

/**
 * Memetakan error PostgreSQL (termasuk trigger kustom QCC01 & QCC02) ke AppError HTTP.
 */
export function mapPostgresError(err: unknown): AppError | null {
  if (!isPostgresError(err)) {
    return null;
  }

  switch (err.code) {
    case 'QCC01':
      return new AppError(
        'BATCH_LOCKED',
        err.message ||
          'Batch sudah berstatus CLOSED dan terkunci. Koreksi hanya diizinkan melalui approval Leader.',
        409,
      );
    case 'QCC02':
      return new AppError(
        'LOG_IMMUTABLE',
        err.message || 'Audit trail movement_logs bersifat append-only dan tidak dapat diubah.',
        500,
      );
    case '23505':
      return new AppError(
        'DUPLICATE_KEY',
        'Data sudah terdaftar (konflik nilai unik).',
        409,
        { constraint: err.constraint_name ?? err.constraint },
      );
    case '23514':
      return new AppError(
        'VALIDATION_ERROR',
        'Data melanggar aturan integritas database.',
        400,
        { constraint: err.constraint_name ?? err.constraint },
      );
    case '23503':
      return new AppError(
        'VALIDATION_ERROR',
        'Referensi data terkait tidak ditemukan atau masih digunakan.',
        400,
        { constraint: err.constraint_name ?? err.constraint },
      );
    case '22P02':
      return new AppError('VALIDATION_ERROR', 'Format parameter atau UUID tidak valid.', 400);
    default:
      return null;
  }
}
