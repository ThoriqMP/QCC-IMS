import type { Context } from 'hono';
import { type ZodType, type ZodTypeDef } from 'zod';
import { AppError } from '../lib/errors.js';

export async function parseJsonBody<T>(
  c: Context,
  schema: ZodType<T, ZodTypeDef, unknown>,
): Promise<T> {
  let raw: unknown;
  try {
    raw = await c.req.json();
  } catch {
    throw new AppError(
      'VALIDATION_ERROR',
      'Body request harus berupa JSON yang valid.',
      400,
    );
  }
  const parsed = schema.safeParse(raw);
  if (!parsed.success) {
    throw new AppError(
      'VALIDATION_ERROR',
      'Data input tidak valid. Periksa kembali kolom yang diisi.',
      400,
      parsed.error.flatten(),
    );
  }
  return parsed.data;
}

export function parseQuery<T>(
  c: Context,
  schema: ZodType<T, ZodTypeDef, unknown>,
): T {
  const raw = c.req.query();
  const parsed = schema.safeParse(raw);
  if (!parsed.success) {
    throw new AppError(
      'VALIDATION_ERROR',
      'Parameter query tidak valid.',
      400,
      parsed.error.flatten(),
    );
  }
  return parsed.data;
}

export function parseUuidParam(c: Context, paramName = 'id'): string {
  const value = c.req.param(paramName);
  const uuidRegex =
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
  if (!value || !uuidRegex.test(value)) {
    throw new AppError(
      'VALIDATION_ERROR',
      `Parameter ${paramName} harus berupa UUID yang valid.`,
      400,
    );
  }
  return value;
}
