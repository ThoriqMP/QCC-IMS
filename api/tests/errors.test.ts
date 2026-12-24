import { describe, expect, it } from 'vitest';
import { mapPostgresError } from '../src/lib/errors.js';

describe('mapPostgresError', () => {
  it('memetakan ERRCODE QCC01 ke HTTP 409 BATCH_LOCKED', () => {
    const mapped = mapPostgresError({
      code: 'QCC01',
      message: 'BATCH_LOCKED: Batch QCC-2026-001 terkunci.',
    });
    expect(mapped?.code).toBe('BATCH_LOCKED');
    expect(mapped?.status).toBe(409);
  });

  it('memetakan ERRCODE QCC02 ke HTTP 500 LOG_IMMUTABLE', () => {
    const mapped = mapPostgresError({
      code: 'QCC02',
      message: 'LOG_IMMUTABLE: Audit trail bersifat append-only.',
    });
    expect(mapped?.code).toBe('LOG_IMMUTABLE');
    expect(mapped?.status).toBe(500);
  });

  it('memetakan ERRCODE 23505 ke HTTP 409 DUPLICATE_KEY', () => {
    const mapped = mapPostgresError({
      code: '23505',
      constraint_name: 'uq_items_kode_part',
    });
    expect(mapped?.code).toBe('DUPLICATE_KEY');
    expect(mapped?.status).toBe(409);
  });

  it('memetakan ERRCODE 23514 ke HTTP 400 VALIDATION_ERROR', () => {
    const mapped = mapPostgresError({
      code: '23514',
      constraint_name: 'chk_movement_logs_flag_requires_evidence',
    });
    expect(mapped?.code).toBe('VALIDATION_ERROR');
    expect(mapped?.status).toBe(400);
  });
});
