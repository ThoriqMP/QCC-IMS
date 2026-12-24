import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/draft_store.dart';
import '../theme/app_theme.dart';
import 'batch_action_screen.dart';

/// Scanner QR native dengan tombol Flash/Torch + input fallback `batch_no` di layar yang sama.
/// Menangani lifecycle kamera (pause saat navigasi / background), error builder ramah pengguna,
/// serta deteksi otomatis payload UUID (`qr_token`) maupun teks nomor batch (`batch_no`).
class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({
    super.key,
    required this.api,
    required this.draftStore,
    required this.user,
  });

  final ApiClient api;
  final DraftStore draftStore;
  final UserModel user;

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen>
    with WidgetsBindingObserver {
  static final _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  late final MobileScannerController _scannerCtrl;
  final TextEditingController _manualCtrl = TextEditingController();
  bool _torchOn = false;
  bool _busy = false;
  DateTime? _lastScanAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scannerCtrl = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [BarcodeFormat.qrCode],
      facing: CameraFacing.back,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_scannerCtrl.value.hasCameraPermission) return;
    switch (state) {
      case AppLifecycleState.resumed:
        if (!_busy) {
          unawaited(_safeStart());
        }
        break;
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        unawaited(_safeStop());
        break;
    }
  }

  Future<void> _safeStart() async {
    try {
      await _scannerCtrl.start();
    } catch (_) {}
  }

  Future<void> _safeStop() async {
    try {
      await _scannerCtrl.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scannerCtrl.dispose();
    _manualCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleTorch() async {
    try {
      await _scannerCtrl.toggleTorch();
      if (mounted) setState(() => _torchOn = !_torchOn);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Flash/senter tidak tersedia pada kamera ini.'),
        ),
      );
    }
  }

  void _handleDetectedRaw(String raw) {
    if (_busy) return;
    final now = DateTime.now();
    if (_lastScanAt != null &&
        now.difference(_lastScanAt!) < const Duration(milliseconds: 1200)) {
      return;
    }
    _lastScanAt = now;

    final cleaned = raw.trim();
    if (cleaned.isEmpty) return;

    if (_uuidRegex.hasMatch(cleaned)) {
      _lookup(qrToken: cleaned);
    } else {
      _lookup(batchNo: cleaned);
    }
  }

  Future<void> _lookup({String? qrToken, String? batchNo}) async {
    if (_busy) return;
    setState(() => _busy = true);
    await _safeStop();
    try {
      final result = await widget.api.scanLookup(
        qrToken: qrToken,
        batchNo: batchNo,
      );
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => BatchActionScreen(
            api: widget.api,
            draftStore: widget.draftStore,
            user: widget.user,
            batchId: result.batch.id,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Gagal membaca data QR. Periksa koneksi internet lalu coba lagi.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        await _safeStart();
      }
    }
  }

  String _cameraErrorMessage(MobileScannerException error) {
    return switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied =>
        'Izin kamera ditolak. Aktifkan izin Kamera untuk QCC IMS di Pengaturan HP, atau ketik Nomor Batch di bawah.',
      MobileScannerErrorCode.unsupported =>
        'Perangkat ini tidak mendukung pemindaian kamera. Gunakan input Nomor Batch di bawah.',
      _ =>
        'Kamera scanner belum siap (${error.errorCode.name}). Tekan "Muat Ulang Kamera" atau ketik Nomor Batch di bawah.',
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan QR Batch'),
        actions: [
          IconButton(
            tooltip: 'Flash / Senter',
            onPressed: _toggleTorch,
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                MobileScanner(
                  controller: _scannerCtrl,
                  onDetect: (capture) {
                    if (_busy) return;
                    final raw = capture.barcodes.firstOrNull?.rawValue?.trim();
                    if (raw != null && raw.isNotEmpty) {
                      _handleDetectedRaw(raw);
                    }
                  },
                  errorBuilder: (context, error, child) {
                    return Container(
                      color: AppColors.textDark,
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.videocam_off_rounded,
                              color: Colors.white70,
                              size: 48,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _cameraErrorMessage(error),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed: () => _safeStart(),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Muat Ulang Kamera'),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                IgnorePointer(
                  child: Center(
                    child: Container(
                      width: 240,
                      height: 240,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white, width: 3),
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                if (_busy)
                  const ColoredBox(
                    color: Colors.black45,
                    child: Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
          // Fallback input manual batch_no — diberi jarak aman di atas floating pill nav bar
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 104),
            decoration: const BoxDecoration(
              color: AppColors.bg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _manualCtrl,
                    enabled: !_busy,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'QR rusak? Ketik Nomor Batch',
                      hintText: 'QCC-2026-001',
                      isDense: true,
                    ),
                    onSubmitted: (v) {
                      if (v.trim().isNotEmpty) _lookup(batchNo: v.trim());
                    },
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () {
                          final v = _manualCtrl.text.trim();
                          if (v.isNotEmpty) _lookup(batchNo: v);
                        },
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(84, 48),
                  ),
                  child: const Text('Cari'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
