import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

/// Layar Force Update penuh saat `version_code < min_version_code` (FR-13).
class ForceUpdateScreen extends StatelessWidget {
  const ForceUpdateScreen({super.key, required this.version});

  final AppVersionModel version;

  Future<void> _openDownload(BuildContext context) async {
    final uri = Uri.tryParse(version.downloadUrl);
    if (uri == null ||
        !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Gagal membuka tautan unduhan APK.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Image.asset(
                    'assets/images/logo_ims.png',
                    width: 84,
                    height: 84,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Pembaruan Aplikasi Wajib',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Text(
                  'Versi terpasang (${AppConfig.appVersionName}) sudah tidak didukung. '
                  'Unduh versi terbaru ${version.versionName} untuk melanjutkan.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15),
                ),
                if (version.releaseNotes != null &&
                    version.releaseNotes!.trim().isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.emeraldSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Catatan rilis:\n${version.releaseNotes}',
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () => _openDownload(context),
                  icon: const Icon(Icons.download),
                  label: const Text('Unduh Pembaruan (.apk)'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
