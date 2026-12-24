import { createClient, type SupabaseClient } from '@supabase/supabase-js';
import { getEnv } from '../config/env.js';
import { AppError } from './errors.js';

export interface StorageProvider {
  createSignedUploadUrl(
    bucket: string,
    objectPath: string,
  ): Promise<{ signedUrl: string; token: string; path: string }>;
  createSignedDownloadUrl(
    bucket: string,
    objectPath: string,
    expiresInSeconds: number,
  ): Promise<{ signedUrl: string }>;
}

let cachedSupabase: SupabaseClient | null = null;
let overrideProvider: StorageProvider | null = null;

function getSupabaseClient(): SupabaseClient {
  if (cachedSupabase) {
    return cachedSupabase;
  }
  const env = getEnv();
  cachedSupabase = createClient(env.SUPABASE_URL, env.SUPABASE_SERVICE_ROLE_KEY, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
    },
  });
  return cachedSupabase;
}

export function setStorageProviderForTest(provider: StorageProvider | null): void {
  overrideProvider = provider;
}

export function getStorageProvider(): StorageProvider {
  if (overrideProvider) {
    return overrideProvider;
  }
  return {
    async createSignedUploadUrl(bucket: string, objectPath: string) {
      const client = getSupabaseClient();
      const { data, error } = await client.storage
        .from(bucket)
        .createSignedUploadUrl(objectPath);
      if (error || !data) {
        throw new AppError(
          'INTERNAL_ERROR',
          `Gagal membuat Signed Upload URL: ${error?.message ?? 'unknown error'}`,
          500,
        );
      }
      return {
        signedUrl: data.signedUrl,
        token: data.token,
        path: data.path,
      };
    },

    async createSignedDownloadUrl(
      bucket: string,
      objectPath: string,
      expiresInSeconds: number,
    ) {
      const client = getSupabaseClient();
      const { data, error } = await client.storage
        .from(bucket)
        .createSignedUrl(objectPath, expiresInSeconds);
      if (error || !data) {
        throw new AppError(
          'INTERNAL_ERROR',
          `Gagal membuat Signed Download URL: ${error?.message ?? 'unknown error'}`,
          500,
        );
      }
      return { signedUrl: data.signedUrl };
    },
  };
}

/**
 * Validasi path objek storage untuk mencegah path traversal (`..`).
 */
export function sanitizeStoragePath(rawPath: string): string {
  const normalized = rawPath.trim().replace(/\\/g, '/');
  if (
    !normalized ||
    normalized.startsWith('/') ||
    normalized.includes('..') ||
    normalized.includes('\0')
  ) {
    throw new AppError('VALIDATION_ERROR', 'Path objek storage tidak valid.', 400);
  }
  return normalized;
}

/**
 * Menyelesaikan `app_versions.download_url`:
 * - URL HTTPS publik -> dikembalikan apa adanya.
 * - `private://<bucket>/<path>` -> ditukar menjadi Signed Download URL segar (TTL 1800s).
 *   Melarang penggunaan bucket bukti-selisih untuk APK.
 */
export async function resolveApkDownloadUrl(rawUrl: string): Promise<string> {
  const trimmed = rawUrl.trim();
  if (!trimmed.startsWith('private://')) {
    return trimmed;
  }

  const withoutScheme = trimmed.slice('private://'.length);
  const slashIdx = withoutScheme.indexOf('/');
  if (slashIdx <= 0 || slashIdx === withoutScheme.length - 1) {
    throw new AppError(
      'INTERNAL_ERROR',
      'Format path privat download_url pada app_versions tidak valid.',
      500,
    );
  }

  const bucket = withoutScheme.slice(0, slashIdx);
  const objectPath = sanitizeStoragePath(withoutScheme.slice(slashIdx + 1));
  const evidenceBucket = getEnv().SUPABASE_STORAGE_BUCKET;

  if (bucket === evidenceBucket) {
    throw new AppError(
      'INTERNAL_ERROR',
      'Konfigurasi tidak aman: file APK dilarang disimpan di bucket bukti-selisih.',
      500,
    );
  }

  const { signedUrl } = await getStorageProvider().createSignedDownloadUrl(
    bucket,
    objectPath,
    1800,
  );
  return signedUrl;
}
