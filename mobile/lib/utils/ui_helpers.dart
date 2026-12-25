import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../models/models.dart';
import '../theme/app_theme.dart';

String statusLabel(String status) {
  return switch (status) {
    'REQUESTED' => 'Diminta',
    'DIKIRIM' => 'Dikirim',
    'DITERIMA' => 'Diterima',
    'SELESAI_PROSES' => 'Selesai Proses',
    'DIKIRIM_BALIK' => 'Dikirim Balik',
    'CLOSED' => 'Selesai (Terkunci)',
    _ => status,
  };
}

String roleLabel(String role) {
  return switch (role) {
    'qc_operator' => 'Operator QC',
    'qa_admin' => 'Admin QA & SJ',
    'leader' => 'Leader QC/QA',
    'pengirim' => 'Gudang Pengirim',
    'penerima' => 'Operator / Penerima',
    _ => role,
  };
}

int statusStepIndex(String status) {
  return switch (status) {
    'REQUESTED' => 0,
    'DIKIRIM' => 1,
    'DITERIMA' => 2,
    'SELESAI_PROSES' => 3,
    'DIKIRIM_BALIK' => 4,
    'CLOSED' => 5,
    _ => 1,
  };
}

Color batchStatusColor(BatchModel b) {
  if (b.discrepancyStatus == 'OPEN') return AppColors.danger;
  if (b.isOverdue) return AppColors.amber;
  return switch (b.status) {
    'REQUESTED' => AppColors.amber,
    'CLOSED' => AppColors.charcoal,
    'DIKIRIM_BALIK' => AppColors.emerald,
    'SELESAI_PROSES' => AppColors.moss,
    'DITERIMA' => AppColors.lime,
    _ => AppColors.emerald,
  };
}

/// Indikator progres siklus tertutup (termasuk tahap Request Bahan).
class BatchProgressStepper extends StatelessWidget {
  const BatchProgressStepper({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final current = statusStepIndex(status);
    const steps = ['Minta', 'Kirim', 'Terima', 'Proses', 'Balik', 'Tutup'];

    return Row(
      children: List.generate(steps.length, (i) {
        final done = i <= current;
        final isLast = i == steps.length - 1;
        final color = done ? AppColors.moss : AppColors.borderSoft;
        return Expanded(
          child: Row(
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircleAvatar(
                    radius: 12,
                    backgroundColor: color,
                    child: Icon(
                      done ? Icons.check : Icons.circle,
                      size: done ? 14 : 6,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    steps[i],
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: done ? FontWeight.bold : FontWeight.normal,
                      color: done ? Colors.black87 : Colors.black45,
                    ),
                  ),
                ],
              ),
              if (!isLast)
                Expanded(
                  child: Container(
                    height: 2,
                    margin: const EdgeInsets.only(bottom: 16),
                    color: i < current ? AppColors.moss : AppColors.borderSoft,
                  ),
                ),
            ],
          ),
        );
      }),
    );
  }
}

/// Thumbnail visual barang (menampilkan foto opsional atau placeholder lembut RAW/FG).
class ItemThumbnail extends StatelessWidget {
  const ItemThumbnail({
    super.key,
    required this.item,
    this.height = 92,
    this.radius = 16,
  });

  final ItemModel item;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final isRaw = item.tipe == 'RAW';
    final placeholderBg = isRaw ? AppColors.limeSoft : AppColors.emeraldSoft;
    final placeholderIconColor = isRaw ? AppColors.moss : AppColors.emerald;

    Widget fallback() => Container(
          height: height,
          width: double.infinity,
          decoration: BoxDecoration(
            color: placeholderBg,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Center(
            child: Icon(
              isRaw
                  ? Icons.layers_rounded
                  : Icons.precision_manufacturing_rounded,
              size: 34,
              color: placeholderIconColor,
            ),
          ),
        );

    final url = item.fotoUrl;
    if (url == null || url.isEmpty) {
      return fallback();
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image.network(
        url,
        height: height,
        width: double.infinity,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback(),
        loadingBuilder: (_, child, progress) => progress == null
            ? child
            : Container(
                height: height,
                width: double.infinity,
                color: placeholderBg,
                child: const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.emerald,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Modal QR Handshake di layar HP untuk fitur Saling Scan antara Pengirim & Penerima.
/// Payload QR HANYA `qrToken` (UUID acak) sesuai aturan keamanan PRD v1.1.
Future<void> showQrHandshakeSheet(
  BuildContext context, {
  required String batchNo,
  required String qrToken,
  required String title,
  required String subtitle,
  VoidCallback? onPrintPdf,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderSoft,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 18),
            Center(
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(14),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    QrImageView(
                      data: qrToken,
                      version: QrVersions.auto,
                      size: 210,
                      backgroundColor: Colors.white,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      batchNo,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            if (onPrintPdf != null) ...[
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  onPrintPdf();
                },
                icon: const Icon(Icons.print_rounded),
                label: const Text('Cetak / Bagikan PDF Stiker 50×50 mm'),
              ),
              const SizedBox(height: 10),
            ],
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
          ],
        ),
      ),
    ),
  );
}
