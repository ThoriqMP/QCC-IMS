import { beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import { resetEnvCache } from '../src/config/env.js';
import { setSqlClientForTest, type SqlClient } from '../src/db/client.js';
import { signAccessToken } from '../src/lib/crypto.js';
import { setStorageProviderForTest } from '../src/lib/supabase.js';
import { resetRateLimiters } from '../src/middleware/rate-limit.js';
import type { AuthUser } from '../src/types/domain.js';

const USERS: Record<string, AuthUser> = {
  '11111111-1111-4111-8111-111111111101': {
    id: '11111111-1111-4111-8111-111111111101',
    username: 'pengirim_qcc',
    name: 'Budi Santoso',
    role: 'pengirim',
    lokasi: 'Gudang Bahan Baku Utama',
    is_active: true,
    token_version: 1,
  },
  '11111111-1111-4111-8111-111111111102': {
    id: '11111111-1111-4111-8111-111111111102',
    username: 'penerima_qcc',
    name: 'Agus Prasetyo',
    role: 'penerima',
    lokasi: 'Line Die Casting A',
    is_active: true,
    token_version: 1,
  },
  '11111111-1111-4111-8111-111111111103': {
    id: '11111111-1111-4111-8111-111111111103',
    username: 'leader_qcc',
    name: 'Siti Rahmawati',
    role: 'leader',
    lokasi: 'Supervisor QCC',
    is_active: true,
    token_version: 1,
  },
};

type QueryHandler = (queryText: string, params: unknown[]) => unknown[];

function createMockSql(handler: QueryHandler): SqlClient {
  const executor = ((strings: TemplateStringsArray, ...values: unknown[]) => {
    const queryText = strings.join('?').replace(/\s+/g, ' ').trim();
    return Promise.resolve(handler(queryText, values));
  }) as unknown as SqlClient;

  (executor as unknown as { begin: (cb: (tx: SqlClient) => Promise<unknown>) => Promise<unknown> }).begin =
    async (cb) => cb(executor);

  return executor;
}

describe('QCC-IMS API Integration (Mocked DB & Storage)', () => {
  const app = createApp();

  beforeAll(() => {
    process.env.NODE_ENV = 'test';
    process.env.DATABASE_URL = 'postgresql://user:pass@localhost:6543/postgres';
    process.env.SUPABASE_URL = 'https://example.supabase.co';
    process.env.SUPABASE_SERVICE_ROLE_KEY = 'test-service-role-key';
    process.env.SUPABASE_STORAGE_BUCKET = 'bukti-selisih';
    process.env.JWT_ACCESS_SECRET = 'test-access-secret-minimum-32-chars!!';
    process.env.JWT_REFRESH_SECRET = 'test-refresh-secret-minimum-32-chars!';
    process.env.ENABLE_LEGACY_RAW_FG = 'true';
    resetEnvCache();
  });

  beforeEach(() => {
    resetRateLimiters();
    setStorageProviderForTest({
      async createSignedUploadUrl(bucket, objectPath) {
        return {
          signedUrl: `https://signed.local/upload/${bucket}/${objectPath}`,
          token: 'mock-upload-token',
          path: objectPath,
        };
      },
      async createSignedDownloadUrl(bucket, objectPath, ttl) {
        return {
          signedUrl: `https://signed.local/download/${bucket}/${objectPath}?ttl=${ttl}`,
        };
      },
    });
  });

  it('GET /api/health mengembalikan status ok & database connected', async () => {
    setSqlClientForTest(createMockSql(() => [{ ok: 1 }]));
    const res = await app.request('/api/health');
    expect(res.status).toBe(200);
    const body = (await res.json()) as { success: boolean; data: { database: string } };
    expect(body.success).toBe(true);
    expect(body.data.database).toBe('connected');
  });

  it('GET /api/app/version menukar path private:// menjadi Signed Download URL segar (TC-13.3)', async () => {
    setSqlClientForTest(
      createMockSql(() => [
        {
          platform: 'android',
          version_name: '1.0.1',
          version_code: 2,
          min_version_code: 1,
          download_url: 'private://app-releases/qcc-ims-v1.0.1.apk',
          release_notes: 'Rilis uji',
        },
      ]),
    );
    const res = await app.request('/api/app/version?platform=android');
    expect(res.status).toBe(200);
    const body = (await res.json()) as { data: { download_url: string } };
    expect(body.data.download_url).toBe(
      'https://signed.local/download/app-releases/qcc-ims-v1.0.1.apk?ttl=1800',
    );
  });

  it('Auth middleware menolak access token jika token_version tidak cocok / akun nonaktif (TC-01.4c)', async () => {
    const { token } = await signAccessToken({
      sub: '11111111-1111-4111-8111-111111111101',
      username: 'pengirim_qcc',
      role: 'pengirim',
      tv: 1,
    });

    setSqlClientForTest(
      createMockSql(() => [
        {
          ...USERS['11111111-1111-4111-8111-111111111101']!,
          token_version: 2, // sudah dinaikkan saat logout all_devices / ganti password
        },
      ]),
    );

    const res = await app.request('/api/auth/me', {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(res.status).toBe(401);
    const body = (await res.json()) as { error: { code: string } };
    expect(body.error.code).toBe('TOKEN_REVOKED');
  });

  it('RBAC menolak akses lintas role dengan HTTP 403 FORBIDDEN_ROLE (TC-01.5)', async () => {
    const { token } = await signAccessToken({
      sub: '11111111-1111-4111-8111-111111111102',
      username: 'penerima_qcc',
      role: 'penerima',
      tv: 1,
    });

    setSqlClientForTest(
      createMockSql((q) => {
        if (q.includes('FROM public.users')) {
          return [USERS['11111111-1111-4111-8111-111111111102']!];
        }
        return [];
      }),
    );

    const res = await app.request('/api/reports/export?format=xlsx', {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(res.status).toBe(403);
    const body = (await res.json()) as { error: { code: string } };
    expect(body.error.code).toBe('FORBIDDEN_ROLE');
  });

  it('FLAG_SELISIH tanpa foto_bukti atau catatan ditolak HTTP 400 MISSING_EVIDENCE (TC-05.3/05.4)', async () => {
    const { token } = await signAccessToken({
      sub: '11111111-1111-4111-8111-111111111102',
      username: 'penerima_qcc',
      role: 'penerima',
      tv: 1,
    });

    setSqlClientForTest(
      createMockSql((q) => {
        if (q.includes('FROM public.users')) {
          return [USERS['11111111-1111-4111-8111-111111111102']!];
        }
        return [];
      }),
    );

    const res = await app.request(
      '/api/batches/33333333-3333-4333-8333-333333333304/discrepancy',
      {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
          'Idempotency-Key': 'key-missing-evidence-1',
        },
        body: JSON.stringify({
          stage: 'KONVERSI',
          qty_input: 170,
          catatan: 'Selisih berat',
          foto_bukti: '',
        }),
      },
    );
    expect(res.status).toBe(400);
    const body = (await res.json()) as { error: { code: string } };
    expect(body.error.code).toBe('MISSING_EVIDENCE');
  });

  it('Idempotency replay mengembalikan snapshot respons asli dan menolak konflik payload (TC-03.4/03.5)', async () => {
    const { token } = await signAccessToken({
      sub: '11111111-1111-4111-8111-111111111102',
      username: 'penerima_qcc',
      role: 'penerima',
      tv: 1,
    });

    const savedIdempotency: Array<{
      id: string;
      idempotency_key: string;
      request_hash: string;
      response_status: number;
      response_body: Record<string, unknown>;
    }> = [];

    setSqlClientForTest(
      createMockSql((q, params) => {
        if (q.includes('FROM public.users')) {
          return [USERS['11111111-1111-4111-8111-111111111102']!];
        }
        if (q.includes('FROM public.idempotency_keys')) {
          const key = params[3] as string;
          return savedIdempotency.filter((r) => r.idempotency_key === key);
        }
        if (q.includes('INSERT INTO public.idempotency_keys')) {
          savedIdempotency.push({
            id: 'idem-1',
            idempotency_key: params[0] as string,
            request_hash: params[4] as string,
            response_status: params[5] as number,
            response_body: JSON.parse(params[6] as string) as Record<string, unknown>,
          });
          return [];
        }
        if (q.includes('FROM public.job_batches') && q.includes('FOR UPDATE')) {
          return [
            {
              id: '33333333-3333-4333-8333-333333333306',
              batch_no: 'QCC-2026-006',
              status: 'DIKIRIM',
              discrepancy_status: 'NONE',
              qty_kirim: '85.000',
              created_by: '11111111-1111-4111-8111-111111111101',
            },
          ];
        }
        if (q.includes('UPDATE public.job_batches')) {
          return [
            {
              id: '33333333-3333-4333-8333-333333333306',
              batch_no: 'QCC-2026-006',
              status: 'DITERIMA',
              discrepancy_status: 'NONE',
              qty_kirim: '85.000',
              qty_diterima: '85.000',
            },
          ];
        }
        return [];
      }),
    );

    const url = '/api/batches/33333333-3333-4333-8333-333333333306/receive';
    const headers = {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
      'Idempotency-Key': 'idem-receive-001',
    };

    // Request pertama -> 200
    const first = await app.request(url, {
      method: 'POST',
      headers,
      body: JSON.stringify({ qty_diterima: 85 }),
    });
    expect(first.status).toBe(200);
    expect(first.headers.get('Idempotency-Replayed')).toBeNull();

    // Retry identik -> 200 replay (bukan 409/500!)
    const replay = await app.request(url, {
      method: 'POST',
      headers,
      body: JSON.stringify({ qty_diterima: 85 }),
    });
    expect(replay.status).toBe(200);
    expect(replay.headers.get('Idempotency-Replayed')).toBe('true');
    const replayJson = (await replay.json()) as { meta: { replayed: boolean } };
    expect(replayJson.meta.replayed).toBe(true);

    // Retry dengan payload berbeda -> 409 IDEMPOTENCY_CONFLICT
    const conflict = await app.request(url, {
      method: 'POST',
      headers,
      body: JSON.stringify({ qty_diterima: 80 }),
    });
    expect(conflict.status).toBe(409);
    const conflictJson = (await conflict.json()) as { error: { code: string } };
    expect(conflictJson.error.code).toBe('IDEMPOTENCY_CONFLICT');
  });

  it('CLOSED_ADJUSTMENT oleh Leader menjalankan SET LOCAL app.allow_leader_adjustment = true (TC-09.6)', async () => {
    const { token } = await signAccessToken({
      sub: '11111111-1111-4111-8111-111111111103',
      username: 'leader_qcc',
      role: 'leader',
      tv: 1,
    });

    let setLocalCalled = false;
    setSqlClientForTest(
      createMockSql((q) => {
        if (q.includes('FROM public.users')) {
          return [USERS['11111111-1111-4111-8111-111111111103']!];
        }
        if (q.includes('SET LOCAL app.allow_leader_adjustment')) {
          setLocalCalled = true;
          return [];
        }
        if (q.includes('FROM public.job_batches') && q.includes('FOR UPDATE')) {
          return [
            {
              id: '33333333-3333-4333-8333-333333333301',
              batch_no: 'QCC-2026-001',
              status: 'CLOSED',
              discrepancy_status: 'NONE',
              discrepancy_stage: null,
              qty_diterima: '100.000',
              qty_jadi: '190.000',
              qty_ng: '4.000',
              qty_sisa: '2.000',
              qty_terima_balik: '190.000',
            },
          ];
        }
        if (q.includes('UPDATE public.job_batches')) {
          return [
            {
              id: '33333333-3333-4333-8333-333333333301',
              batch_no: 'QCC-2026-001',
              status: 'CLOSED',
              discrepancy_status: 'NONE',
              discrepancy_stage: null,
              qty_diterima: '100.000',
              qty_jadi: '189.000',
              qty_ng: '5.000',
              qty_sisa: '2.000',
              qty_terima_balik: '189.000',
            },
          ];
        }
        return [];
      }),
    );

    const res = await app.request(
      '/api/batches/33333333-3333-4333-8333-333333333301/approve',
      {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${token}`,
          'Content-Type': 'application/json',
          'Idempotency-Key': 'idem-closed-adj-1',
        },
        body: JSON.stringify({
          action: 'CLOSED_ADJUSTMENT',
          adjustments: { qty_jadi: 189, qty_ng: 5, qty_terima_balik: 189 },
          catatan: 'Re-inspeksi QC menemukan 1 pcs NG tambahan.',
        }),
      },
    );

    expect(res.status).toBe(200);
    expect(setLocalCalled).toBe(true);
  });

  it('Dashboard KPI avg_yield_pct mengecualikan batch berstatus discrepancy_status = OPEN (TC-10.5)', async () => {
    const { token } = await signAccessToken({
      sub: '11111111-1111-4111-8111-111111111103',
      username: 'leader_qcc',
      role: 'leader',
      tv: 1,
    });

    setSqlClientForTest(
      createMockSql((q) => {
        if (q.includes('FROM public.users')) {
          return [USERS['11111111-1111-4111-8111-111111111103']!];
        }
        if (q.includes('FROM public.v_qcc_batch_summary')) {
          return [
            {
              id: 'b1',
              batch_no: 'QCC-2026-001',
              status: 'CLOSED',
              discrepancy_status: 'NONE',
              yield_pct: '98.00',
              lead_time_jam: '24.00',
              elapsed_jam: '24.00',
              is_overdue: false,
              due_at: new Date().toISOString(),
            },
            {
              id: 'b4',
              batch_no: 'QCC-2026-004',
              status: 'DITERIMA',
              discrepancy_status: 'OPEN',
              yield_pct: '50.00', // kandidat OPEN: WAJIB DIKECUALIKAN!
              lead_time_jam: null,
              elapsed_jam: '26.00',
              is_overdue: false,
              due_at: new Date().toISOString(),
            },
          ];
        }
        return [];
      }),
    );

    const res = await app.request('/api/dashboard/summary', {
      headers: { Authorization: `Bearer ${token}` },
    });
    expect(res.status).toBe(200);
    const body = (await res.json()) as {
      data: { avg_yield_pct: number; open_discrepancy_count: number };
    };
    expect(body.data.open_discrepancy_count).toBe(1);
    expect(body.data.avg_yield_pct).toBe(98); // bukan rata-rata (98+50)/2 = 74!
  });
});
