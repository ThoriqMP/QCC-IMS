import 'package:flutter_test/flutter_test.dart';
import 'package:qcc_ims_mobile/models/models.dart';

void main() {
  group('AppVersionModel', () {
    test('memicu Force Update saat installedCode < minVersionCode', () {
      const v = AppVersionModel(
        platform: 'android',
        versionName: '1.1.0',
        versionCode: 3,
        minVersionCode: 2,
        downloadUrl: 'https://example.com/app.apk',
      );
      expect(v.needsForceUpdate(1), isTrue);
      expect(v.hasSoftUpdate(1), isFalse);
    });

    test(
        'memicu Soft Update saat minVersionCode <= installedCode < versionCode',
        () {
      const v = AppVersionModel(
        platform: 'android',
        versionName: '1.1.0',
        versionCode: 3,
        minVersionCode: 2,
        downloadUrl: 'https://example.com/app.apk',
      );
      expect(v.needsForceUpdate(2), isFalse);
      expect(v.hasSoftUpdate(2), isTrue);
      expect(v.hasSoftUpdate(3), isFalse);
    });
  });
}
