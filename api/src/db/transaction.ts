import { getSql, type SqlTransaction } from './client.js';

/**
 * Menjalankan callback dalam 1 transaksi PostgreSQL (`BEGIN ... COMMIT` / `ROLLBACK`).
 */
export async function withTransaction<T>(
  fn: (tx: SqlTransaction) => Promise<T>,
): Promise<T> {
  const sql = getSql();
  return sql.begin(async (tx) => fn(tx)) as Promise<T>;
}

/**
 * Menyalakan `SET LOCAL app.allow_leader_adjustment = 'true'` HANYA untuk transaksi aktif.
 * WAJIB dipakai di dalam `withTransaction` saat Leader mengoreksi batch `CLOSED`.
 */
export async function enableLeaderAdjustmentInTx(
  tx: SqlTransaction,
): Promise<void> {
  await tx`SET LOCAL app.allow_leader_adjustment = 'true'`;
}
