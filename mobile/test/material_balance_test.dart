import 'package:flutter_test/flutter_test.dart';
import 'package:qcc_ims_mobile/utils/material_balance.dart';

void main() {
  group('MaterialBalanceCalc (Client Preview)', () {
    test('lolos tepat di batas toleransi 2% (contoh PRD v1.1)', () {
      final res = MaterialBalanceCalc.evaluate(
        qtyDiterima: 100,
        qtyJadi: 180,
        qtyNg: 6,
        qtySisa: 5,
        rasioKonversi: 0.5,
        toleranceLossPct: 2,
      );
      expect(res.totalRawTerhitung, 98.0);
      expect(res.selisihRaw, 2.0);
      expect(res.batasToleransiRaw, 2.0);
      expect(res.isWithinTolerance, isTrue);
      expect(res.isNegativeAnomaly, isFalse);
    });

    test('gagal saat selisih melewati batas toleransi', () {
      final res = MaterialBalanceCalc.evaluate(
        qtyDiterima: 100,
        qtyJadi: 170,
        qtyNg: 6,
        qtySisa: 5,
        rasioKonversi: 0.5,
        toleranceLossPct: 2,
      );
      expect(res.selisihRaw, 7.0);
      expect(res.isWithinTolerance, isFalse);
    });

    test('gagal saat selisih negatif (output melebihi input)', () {
      final res = MaterialBalanceCalc.evaluate(
        qtyDiterima: 100,
        qtyJadi: 200,
        qtyNg: 6,
        qtySisa: 5,
        rasioKonversi: 0.5,
        toleranceLossPct: 2,
      );
      expect(res.selisihRaw, -8.0);
      expect(res.isWithinTolerance, isFalse);
      expect(res.isNegativeAnomaly, isTrue);
    });
  });
}
