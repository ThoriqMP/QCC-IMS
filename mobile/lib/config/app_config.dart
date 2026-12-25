/// Konfigurasi build-time aplikasi Flutter.
/// ZERO SECRET IN APK: Hanya boleh mengetahui `API_BASE_URL` (HTTPS).
class AppConfig {
  const AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://qcc-ims.vercel.app',
  );

  /// Feature flag modul dormant v1.0.0 (Raw-to-FG). Default WAJIB false di v2.0.
  static const bool enableLegacyRawFg = bool.fromEnvironment(
    'ENABLE_LEGACY_RAW_FG',
    defaultValue: false,
  );

  /// Harus selalu selaras dengan `version` di `pubspec.yaml` (`2.0.0+2`).
  static const String appVersionName = '2.0.0';
  static const int appVersionCode = 2;
}
