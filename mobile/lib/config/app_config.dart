/// Konfigurasi build-time aplikasi Flutter.
/// ZERO SECRET IN APK: Hanya boleh mengetahui `API_BASE_URL` (HTTPS).
class AppConfig {
  const AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://api-qcc-ims.vercel.app',
  );

  /// Harus selalu selaras dengan `version` di `pubspec.yaml` (`1.0.0+1`).
  static const String appVersionName = '1.0.0';
  static const int appVersionCode = 1;
}
