/// Kalkulator Material Balance sisi klien (umpan balik instan untuk operator).
/// Sumber kebenaran resmi tetap dihitung ulang oleh backend API.
class MaterialBalanceCalc {
  const MaterialBalanceCalc({
    required this.totalRawTerhitung,
    required this.selisihRaw,
    required this.batasToleransiRaw,
    required this.isWithinTolerance,
    required this.isNegativeAnomaly,
    this.yieldPct,
  });

  final double totalRawTerhitung;
  final double selisihRaw;
  final double batasToleransiRaw;
  final bool isWithinTolerance;
  final bool isNegativeAnomaly;
  final double? yieldPct;

  static double _round3(double v) => (v * 1000).round() / 1000.0;
  static double _round2(double v) => (v * 100).round() / 100.0;

  static MaterialBalanceCalc evaluate({
    required double qtyDiterima,
    required double qtyJadi,
    required double qtyNg,
    required double qtySisa,
    required double rasioKonversi,
    required double toleranceLossPct,
  }) {
    final totalOut = qtyJadi + qtyNg;
    final totalRaw = _round3((totalOut * rasioKonversi) + qtySisa);
    final selisih = _round3(qtyDiterima - totalRaw);
    final batas = _round3(qtyDiterima * (toleranceLossPct / 100.0));

    final selisihMillis = (selisih * 1000).round();
    final batasMillis = (batas * 1000).round();

    final isNeg = selisihMillis < 0;
    final within = selisihMillis >= 0 && selisihMillis <= batasMillis;
    final yieldVal =
        totalOut > 0 ? _round2((qtyJadi / totalOut) * 100.0) : null;

    return MaterialBalanceCalc(
      totalRawTerhitung: totalRaw,
      selisihRaw: selisih,
      batasToleransiRaw: batas,
      isWithinTolerance: within,
      isNegativeAnomaly: isNeg,
      yieldPct: yieldVal,
    );
  }
}
