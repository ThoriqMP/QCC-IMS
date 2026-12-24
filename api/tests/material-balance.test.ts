import { describe, expect, it } from 'vitest';
import { evaluateMaterialBalance } from '../src/lib/material-balance.js';

describe('evaluateMaterialBalance', () => {
  it('lolos pada kasus normal di bawah batas toleransi (TC-06.1)', () => {
    const res = evaluateMaterialBalance({
      qtyDiterima: 100,
      qtyJadi: 190,
      qtyNg: 4,
      qtySisa: 2,
      rasioKonversi: 0.5,
      toleranceLossPct: 2,
    });
    expect(res.totalRawTerhitung).toBe(99);
    expect(res.selisihRaw).toBe(1);
    expect(res.batasToleransiRaw).toBe(2);
    expect(res.yieldPct).toBe(97.94);
    expect(res.isWithinTolerance).toBe(true);
    expect(res.isNegativeAnomaly).toBe(false);
  });

  it('lolos tepat pada batas toleransi <= (TC-06.2, contoh PRD v1.1)', () => {
    const res = evaluateMaterialBalance({
      qtyDiterima: 100,
      qtyJadi: 180,
      qtyNg: 6,
      qtySisa: 5,
      rasioKonversi: 0.5,
      toleranceLossPct: 2,
    });
    expect(res.totalRawTerhitung).toBe(98);
    expect(res.selisihRaw).toBe(2);
    expect(res.batasToleransiRaw).toBe(2);
    expect(res.yieldPct).toBe(96.77);
    expect(res.isWithinTolerance).toBe(true);
    expect(res.isNegativeAnomaly).toBe(false);
  });

  it('gagal saat selisih melewati batas toleransi > (TC-06.3)', () => {
    const res = evaluateMaterialBalance({
      qtyDiterima: 100,
      qtyJadi: 170,
      qtyNg: 6,
      qtySisa: 5,
      rasioKonversi: 0.5,
      toleranceLossPct: 2,
    });
    expect(res.totalRawTerhitung).toBe(93);
    expect(res.selisihRaw).toBe(7);
    expect(res.batasToleransiRaw).toBe(2);
    expect(res.isWithinTolerance).toBe(false);
    expect(res.isNegativeAnomaly).toBe(false);
  });

  it('gagal pada anomali negatif selisih_raw < 0 (TC-06.4)', () => {
    const res = evaluateMaterialBalance({
      qtyDiterima: 100,
      qtyJadi: 200,
      qtyNg: 6,
      qtySisa: 5,
      rasioKonversi: 0.5,
      toleranceLossPct: 2,
    });
    expect(res.totalRawTerhitung).toBe(108);
    expect(res.selisihRaw).toBe(-8);
    expect(res.isWithinTolerance).toBe(false);
    expect(res.isNegativeAnomaly).toBe(true);
  });

  it('bebas floating-point drift pada angka desimal 0.1 + 0.2', () => {
    const res = evaluateMaterialBalance({
      qtyDiterima: 10,
      qtyJadi: 1,
      qtyNg: 2,
      qtySisa: 9.4,
      rasioKonversi: 0.1,
      toleranceLossPct: 3,
    });
    // (3 * 0.1) + 9.4 = 9.7 -> selisih = 0.3 == batas 0.3
    expect(res.totalRawTerhitung).toBe(9.7);
    expect(res.selisihRaw).toBe(0.3);
    expect(res.batasToleransiRaw).toBe(0.3);
    expect(res.isWithinTolerance).toBe(true);
  });
});
