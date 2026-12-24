import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/draft_store.dart';
import '../theme/app_theme.dart';
import 'batch_action_screen.dart';

/// Scanner QR native dengan tombol Flash/Torch + input fallback `batch_no` di layar yang sama.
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

class _QrScannerScreenState extends State<QrScannerScreen> {
  final MobileScannerController _scannerCtrl = MobileScannerController();
  final TextEditingController _manualCtrl = TextEditingController();
  bool _torchOn = false;
  bool _busy = false;

  @override
  void dispose() {
    _scannerCtrl.dispose();
    _manualCtrl.dispose();
    super.dispose();
  }

  Future<void> _lookup({String? qrToken, String? batchNo}) async {
    if (_busy) return;
    setState(() => _busy = true);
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
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan QR Batch'),
        actions: [
          IconButton(
            tooltip: 'Flash / Senter',
            onPressed: () {
              _scannerCtrl.toggleTorch();
              setState(() => _torchOn = !_torchOn);
            },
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
                      _lookup(qrToken: raw);
                    }
                  },
                ),
                Center(
                  child: Container(
                    width: 240,
                    height: 240,
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.white, width: 3),
                      borderRadius: BorderRadius.circular(16),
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
