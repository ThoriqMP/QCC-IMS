import { beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import { resetEnvCache } from '../src/config/env.js';
import { setSqlClientForTest, type SqlClient } from '../src/db/client.js';
import { signAccessToken } from '../src/lib/crypto.js';
import { resetRateLimiters } from '../src/middleware/rate-limit.js';
import { resolveBoxLotQuantity } from '../src/routes/delivery-notes.js';
import type { AuthUser } from '../src/types/domain.js';

const QC_USER: AuthUser = {
  id: '22222222-2222-4222-8222-222222222201',
  username: 'qc_shift1',
  name: 'Rudi Hartono',
  role: 'qc_operator',
  lokasi: 'Area QC Finish Good — Shift 1',
  is_active: true,
  token_version: 1,
};

const PART_FRAME_END_0040_ID = '33333333-3333-4333-8333-333333333301';

describe('QCC-IMS v2.2 — Input Berbasis BOX + LOT SIZE & Snapshot Historis', () => {
  const app = createApp();

  beforeAll(() => {
    process.env.NODE_ENV = 'test';
    process.env.DATABASE_URL = 'postgresql://user:pass@localhost:6543/postgres';
    process.env.SUPABASE_URL = 'https://example.supabase.co';
    process.env.SUPABASE_SERVICE_ROLE_KEY = 'test-service-role-key';
    process.env.SUPABASE_STORAGE_BUCKET = 'bukti-selisih';
    process.env.JWT_ACCESS_SECRET = 'test-access-secret-minimum-32-chars!!';
    process.env.JWT_REFRESH_SECRET = 'test-refresh-secret-minimum-32-chars!';
    process.env.ENABLE_LEGACY_RAW_FG = 'false';
    resetEnvCache();
  });

  beforeEach(() => {
    resetRateLimiters();
  });

  it('INBOUND dengan qty_box=30 & lot_size=36 menyimpan qty_pcs=1080 dan lot_size_snapshot=36 (tetap utuh meski fg_parts.lot_size berubah)', async () => {
    // State simulasi DB: fg_parts.lot_size awalnya 36, lalu diubah ke 48 setelah SJ terbit
    const fgPartState = { id: PART_FRAME_END_0040_ID, lot_size: 36, is_active: true };
    const savedDnItems: Array<{
      lot_size_snapshot: number;
      qty_box_input: number | null;
      is_partial_box: boolean;
      source_lot_ref: string | null;
      qty_pcs: number;
      qty_box: number;
    }> = [];

    const mockSql = ((strings: TemplateStringsArray, ...values: unknown[]) => {
      const q = strings.join('?').replace(/\s+/g, ' ').trim();
      if (q.includes('FROM public.users WHERE id =')) {
        return Promise.resolve([QC_USER]);
      }
      if (q.includes('FROM public.idempotency_keys')) {
        return Promise.resolve([]);
      }
      if (q.includes('INSERT INTO public.idempotency_keys')) {
        return Promise.resolve([]);
      }
      if (q.includes('INSERT INTO public.delivery_notes')) {
        return Promise.resolve([
          {
            id: '44444444-4444-4444-8444-444444444401',
            sj_no: '078/PRO/DMIA/DEC/2026',
            origin_type: 'REGULER_PRO',
            status: 'LOCKED',
          },
        ]);
      }
      if (q.includes('FROM public.fg_parts WHERE id =')) {
        return Promise.resolve([{ ...fgPartState }]);
      }
      if (q.includes('INSERT INTO public.delivery_note_items')) {
        savedDnItems.push({
          lot_size_snapshot: values[3] as number,
          qty_box_input: values[4] as number | null,
          is_partial_box: values[5] as boolean,
          source_lot_ref: values[6] as string | null,
          qty_pcs: values[9] as number,
          qty_box: values[10] as number,
        });
        return Promise.resolve([]);
      }
      if (q.includes('INSERT INTO public.stock_ledger')) {
        return Promise.resolve([]);
      }
      return Promise.resolve([]);
    }) as unknown as SqlClient;

    (mockSql as unknown as { begin: (cb: (tx: SqlClient) => Promise<unknown>) => Promise<unknown> }).begin =
      async (cb) => cb(mockSql);
    setSqlClientForTest(mockSql);

    const { token } = await signAccessToken({
      sub: QC_USER.id,
      username: QC_USER.username,
      role: QC_USER.role,
      tv: QC_USER.token_version,
    });

    const res = await app.request('/api/delivery-notes/inbound', {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${token}`,
        'Content-Type': 'application/json',
        'Idempotency-Key': '55555555-5555-4555-8555-555555555501',
      },
      body: JSON.stringify({
        sj_no: '078/PRO/DMIA/DEC/2026',
        origin_type: 'REGULER_PRO',
        items: [
          {
            part_id: PART_FRAME_END_0040_ID,
            qty_box: 30,
            source_lot_ref: '#4',
          },
        ],
      }),
    });

    expect(res.status).toBe(201);
    const json = (await res.json()) as {
      data: {
        origin_type: string;
        items: Array<{
          qty_pcs: number;
          qty_box_input: number;
          lot_size_snapshot: number;
        }>;
      };
    };
    expect(json.data.origin_type).toBe('REGULER_PRO');
    expect(json.data.items[0]!.qty_pcs).toBe(1080);
    expect(json.data.items[0]!.qty_box_input).toBe(30);
    expect(json.data.items[0]!.lot_size_snapshot).toBe(36);

    // Simulasi perubahan master fg_parts.lot_size setelah SJ terbit (36 -> 48)
    fgPartState.lot_size = 48;

    // Verifikasi snapshot SJ historis tidak ikut berubah
    expect(savedDnItems).toHaveLength(1);
    expect(savedDnItems[0]!.lot_size_snapshot).toBe(36);
    expect(savedDnItems[0]!.qty_box_input).toBe(30);
    expect(savedDnItems[0]!.qty_pcs).toBe(1080);
    expect(savedDnItems[0]!.source_lot_ref).toBe('#4');
  });

  it('menolak is_partial_box=false saat qty_pcs bukan kelipatan lot_size (HTTP 400)', () => {
    expect(() =>
      resolveBoxLotQuantity({
        lotSize: 36,
        qtyPcs: 100, // bukan kelipatan 36
        isPartialBox: false,
      }),
    ).toThrow(/bukan kelipatan Lot Size/i);
  });

  it('menolak is_partial_box=true tanpa alasan (HTTP 400)', () => {
    expect(() =>
      resolveBoxLotQuantity({
        lotSize: 36,
        qtyPcs: 100,
        isPartialBox: true,
        revisionReason: '',
      }),
    ).toThrow(/Alasan wajib diisi/i);
  });

  it('mengizinkan is_partial_box=true saat alasan dan qty_pcs valid', () => {
    const out = resolveBoxLotQuantity({
      lotSize: 36,
      qtyPcs: 100,
      isPartialBox: true,
      revisionReason: 'Box terakhir tidak penuh dari pengiriman malam',
    });
    expect(out.qtyPcs).toBe(100);
    expect(out.qtyBoxInput).toBeNull();
    expect(out.qtyBoxDecimal).toBe(2.78);
    expect(out.lotSizeSnapshot).toBe(36);
    expect(out.isPartialBox).toBe(true);
  });
});
