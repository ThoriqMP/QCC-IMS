import postgres from 'postgres';
import { getEnv } from '../config/env.js';

export type SqlClient = postgres.Sql;
export type SqlTransaction = postgres.TransactionSql;
export type SqlExecutor = SqlClient | SqlTransaction;

let singletonSql: SqlClient | null = null;

/**
 * Mengembalikan instance koneksi PostgreSQL melalui Supabase Transaction Pooler
 * (port 6543, SSL aktif, `prepare: false` WAJIB untuk mode transaksi PgBouncer).
 */
export function getSql(): SqlClient {
  if (singletonSql) {
    return singletonSql;
  }
  const env = getEnv();
  singletonSql = postgres(env.DATABASE_URL, {
    prepare: false, // WAJIB untuk Supabase Transaction Pooler (port 6543)
    ssl: 'require',
    max: 5,
    idle_timeout: 20,
    connect_timeout: 10,
  });
  return singletonSql;
}

/**
 * Mengganti koneksi SQL (khusus untuk automated testing / dependency injection).
 */
export function setSqlClientForTest(client: SqlClient | null): void {
  singletonSql = client;
}

export async function closeSql(): Promise<void> {
  if (singletonSql) {
    await singletonSql.end({ timeout: 5 });
    singletonSql = null;
  }
}
