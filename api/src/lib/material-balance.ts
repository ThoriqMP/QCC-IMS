/**
 * Kalkulator Material Balance resmi (backend source of truth).
 * Menggunakan pembulatan deterministik 3 desimal (selaras NUMERIC(14,3) PostgreSQL)
 * dengan skala integer untuk menghindari floating-point drift.
 */

export interface MaterialBalanceInput {
  qtyDiterima: number;
  qtyJadi: number;
  qtyNg: number;
  qtySisa: number;
  rasioKonversi: number;
  toleranceLossPct: number;
}

export interface MaterialBalanceResult {
  totalRawTerhitung: number;
  selisihRaw: number;
  batasToleransiRaw: number;
  yieldPct: number | null;
  isWithinTolerance: boolean;
  isNegativeAnomaly: boolean;
}

export function round3(value: number): number {
  return Math.round((value + Number.EPSILON) * 1000) / 1000;
}

export function round2(value: number): number {
  return Math.round((value + Number.EPSILON) * 100) / 100;
}

export function toScaledMillis(value: number): number {
  return Math.round((value + Number.EPSILON) * 1000);
}

export function evaluateMaterialBalance(
  input: MaterialBalanceInput,
): MaterialBalanceResult {
  const totalOutput = input.qtyJadi + input.qtyNg;
  const totalRawTerhitung = round3(
    totalOutput * input.rasioKonversi + input.qtySisa,
  );
  const selisihRaw = round3(input.qtyDiterima - totalRawTerhitung);
  const batasToleransiRaw = round3(
    input.qtyDiterima * (input.toleranceLossPct / 100),
  );

  // Perbandingan berbasis milis (integer) mencegah drift biner seperti 0.1 + 0.2
  const selisihMillis = toScaledMillis(selisihRaw);
  const batasMillis = toScaledMillis(batasToleransiRaw);

  const isNegativeAnomaly = selisihMillis < 0;
  // Syarat resmi: selisih_raw >= 0 AND selisih_raw <= batas_toleransi_raw
  const isWithinTolerance = selisihMillis >= 0 && selisihMillis <= batasMillis;

  const yieldPct =
    totalOutput > 0 ? round2((input.qtyJadi / totalOutput) * 100) : null;

  return {
    totalRawTerhitung,
    selisihRaw,
    batasToleransiRaw,
    yieldPct,
    isWithinTolerance,
    isNegativeAnomaly,
  };
}
