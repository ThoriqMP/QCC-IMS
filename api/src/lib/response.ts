import type { Context } from 'hono';
import type { ContentfulStatusCode } from 'hono/utils/http-status';
import type { ErrorCode } from './errors.js';

export interface ApiSuccessEnvelope<T> {
  success: true;
  data: T;
  meta: Record<string, unknown>;
}

export interface ApiErrorEnvelope {
  success: false;
  error: {
    code: ErrorCode;
    message: string;
    details?: unknown;
  };
}

export function buildSuccessBody<T>(
  data: T,
  meta?: Record<string, unknown>,
): ApiSuccessEnvelope<T> {
  return {
    success: true,
    data,
    meta: {
      timestamp: new Date().toISOString(),
      ...meta,
    },
  };
}

export function ok<T>(
  c: Context,
  data: T,
  meta?: Record<string, unknown>,
  status: ContentfulStatusCode = 200,
) {
  return c.json(buildSuccessBody(data, meta), status);
}

export function fail(
  c: Context,
  code: ErrorCode,
  message: string,
  status: ContentfulStatusCode,
  details?: unknown,
) {
  const body: ApiErrorEnvelope = {
    success: false,
    error: {
      code,
      message,
      ...(details !== undefined ? { details } : {}),
    },
  };
  return c.json(body, status);
}
