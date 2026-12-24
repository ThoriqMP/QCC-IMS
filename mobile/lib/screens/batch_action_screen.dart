import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/draft_store.dart';
import '../services/photo_service.dart';
import '../theme/app_theme.dart';
import '../utils/material_balance.dart';
import '../utils/ui_helpers.dart';

/// Satu layar cerdas untuk seluruh aksi batch sesuai role & status:
/// Terima, Konversi (+ kalkulator live), Kirim Balik, Terima Balik/Close,
/// Flag Selisih inline (wajib alasan + foto terkompresi), Approval Leader, dan Audit Trail.
class BatchActionScreen extends StatefulWidget {
  const BatchActionScreen({
    super.key,
    required this.api,
    required this.draftStore,
    required this.user,
    required this.batchId,
  });

  final ApiClient api;
  final DraftStore draftStore;
  final UserModel user;
  final String batchId;

  @override
  State<BatchActionScreen> createState() => _BatchActionScreenState();
}

class _BatchActionScreenState extends State<BatchActionScreen> {
  final PhotoService _photoService = PhotoService();

  bool _loading = true;
  bool _submitting = false;
  bool _mutated = false;
  String? _error;

  BatchModel? _batch;
  List<MovementLogModel> _logs = [];

  // Input controllers
  final _qtyReceiveCtrl = TextEditingController();
  final _qtyJadiCtrl = TextEditingController();
  final _qtyNgCtrl = TextEditingController(text: '0');
  final _qtySisaCtrl = TextEditingController(text: '0');
  final _qtyReturnCloseCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  // Inline Flag Selisih
  PreparedEvidencePhoto? _evidencePhoto;
  String _idempotencyKey = const Uuid().v4();

  // Leader approval
  String _approvalAction = 'RESOLVE_AND_ADVANCE';
  bool _showClosedCorrection = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qtyReceiveCtrl.dispose();
    _qtyJadiCtrl.dispose();
    _qtyNgCtrl.dispose();
    _qtySisaCtrl.dispose();
    _qtyReturnCloseCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getBatchDetail(
        widget.batchId,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _batch = res.batch;
        _logs = res.logs;
        _qtyReceiveCtrl.text = res.batch.qtyKirim.toString();
        if (res.batch.qtyJadi != null) {
          _qtyReturnCloseCtrl.text = res.batch.qtyJadi.toString();
        }
        _evidencePhoto = null;
        _noteCtrl.clear();
        _idempotencyKey = const Uuid().v4();
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat detail batch.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double? _parseNum(String s) => double.tryParse(s.trim().replaceAll(',', '.'));

  Future<void> _pickPhoto(ImageSource source) async {
    try {
      final prepared = await _photoService.pickAndCompress(source: source);
      if (prepared != null && mounted) {
        setState(() => _evidencePhoto = prepared);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Gagal mengambil atau mengompres foto.')),
        );
      }
    }
  }

  Future<void> _submitMutation(
    String label,
    String path,
    Map<String, dynamic> payload,
  ) async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.api.postMutation(
        path,
        payload,
        idempotencyKey: _idempotencyKey,
      );
      _mutated = true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$label berhasil disimpan.')),
      );
      await _load();
    } on ApiException catch (e) {
      if (e.isNetworkError) {
        await widget.draftStore.addDraft(
          OfflineDraftModel(
            id: const Uuid().v4(),
            label: '$label (${_batch?.batchNo ?? ''})',
            endpointPath: path,
            idempotencyKey: _idempotencyKey,
            payload: payload,
            createdAtIso: DateTime.now().toIso8601String(),
          ),
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Koneksi putus. Draf disimpan di Profil untuk dikirim ulang.',
            ),
          ),
        );
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submitDiscrepancy({
    required String stage,
    double? qtyInput,
    double? qtyNg,
    double? qtySisa,
  }) async {
    final note = _noteCtrl.text.trim();
    if (note.length < 5) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Alasan selisih wajib diisi (min. 5 karakter).')),
      );
      return;
    }
    if (_evidencePhoto == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Foto bukti wajib dilampirkan untuk Flag Selisih.')),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final objectPath = await _photoService.uploadEvidence(
        api: widget.api,
        batchId: widget.batchId,
        stage: stage,
        photo: _evidencePhoto!,
      );
      final payload = {
        'stage': stage,
        if (qtyInput != null) 'qty_input': qtyInput,
        if (qtyNg != null) 'qty_ng': qtyNg,
        if (qtySisa != null) 'qty_sisa': qtySisa,
        'catatan': note,
        'foto_bukti': objectPath,
      };
      await widget.api.postMutation(
        '/api/batches/${widget.batchId}/discrepancy',
        payload,
        idempotencyKey: _idempotencyKey,
      );
      _mutated = true;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:
              Text('Flag Selisih terkirim dan menunggu persetujuan Leader.'),
        ),
      );
      await _load();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openEvidencePhoto(String path) async {
    try {
      final signedUrl = await widget.api.requestDownloadUrl(path);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.network(
                signedUrl,
                fit: BoxFit.contain,
                loadingBuilder: (_, child, progress) => progress == null
                    ? child
                    : const Padding(
                        padding: EdgeInsets.all(32),
                        child: CircularProgressIndicator(),
                      ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Tutup'),
              ),
            ],
          ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Future<void> _shareQr() async {
    if (_batch == null) return;
    try {
      final bytes = await widget.api.downloadBytes(
        '/api/batches/${_batch!.id}/qr-pdf?layout=label_50x50',
      );
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/QR-${_batch!.batchNo}.pdf');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles([XFile(file.path)],
          text: 'Label QR ${_batch!.batchNo}');
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Widget _buildEvidenceInlineBox() {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.amberSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.amber),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Selisih terdeteksi — Wajib Alasan & Foto Bukti',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: AppColors.amber,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _noteCtrl,
            enabled: !_submitting,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Alasan / Kronologi Selisih (Wajib)',
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      _submitting ? null : () => _pickPhoto(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Ambil Foto'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _submitting
                      ? null
                      : () => _pickPhoto(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library),
                  label: const Text('Galeri'),
                ),
              ),
            ],
          ),
          if (_evidencePhoto != null) ...[
            const SizedBox(height: 8),
            Text(
              'Foto siap diunggah (${_evidencePhoto!.sizeKb} KB)',
              style: const TextStyle(
                color: AppColors.moss,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPrimaryActionCard(BatchModel b) {
    final role = widget.user.role;

    // 1. Jika ada selisih OPEN
    if (b.discrepancyStatus == 'OPEN') {
      if (role != 'leader') {
        return Card(
          color: AppColors.dangerSoft,
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Batch ditahan karena ada Flag Selisih OPEN. Menunggu persetujuan Leader.',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        );
      }

      return Card(
        color: AppColors.dangerSoft,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Persetujuan Selisih (${b.discrepancyStage ?? '-'})',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'RESOLVE_AND_ADVANCE',
                    label: Text('Setujui & Lanjut'),
                  ),
                  ButtonSegment(
                    value: 'RESOLVE_ONLY',
                    label: Text('Selesaikan Saja'),
                  ),
                ],
                selected: {_approvalAction},
                onSelectionChanged: (s) =>
                    setState(() => _approvalAction = s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteCtrl,
                enabled: !_submitting,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Catatan Persetujuan Leader (Wajib)',
                  fillColor: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _submitting
                    ? null
                    : () {
                        final note = _noteCtrl.text.trim();
                        if (note.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Catatan persetujuan wajib diisi.'),
                            ),
                          );
                          return;
                        }
                        _submitMutation(
                          'Approval Leader',
                          '/api/batches/${b.id}/approve',
                          {
                            'action': _approvalAction,
                            'adjustments': {
                              if (b.discrepancyStage == 'PENERIMAAN')
                                'qty_diterima': b.qtyDiterima ?? b.qtyKirim,
                              if (b.discrepancyStage == 'TERIMA_BALIK')
                                'qty_terima_balik':
                                    b.qtyTerimaBalik ?? b.qtyJadi ?? 0,
                            },
                            'catatan': note,
                          },
                        );
                      },
                child: const Text('Simpan Persetujuan Leader'),
              ),
            ],
          ),
        ),
      );
    }

    // 2. Jika CLOSED
    if (b.status == 'CLOSED') {
      return Card(
        color: AppColors.mossSoft,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Batch berstatus CLOSED dan terkunci permanen.',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              if (role == 'leader') ...[
                const SizedBox(height: 10),
                if (!_showClosedCorrection)
                  OutlinedButton.icon(
                    onPressed: () =>
                        setState(() => _showClosedCorrection = true),
                    icon: const Icon(Icons.edit_note, color: AppColors.danger),
                    label: const Text('Koreksi Data Batch Terkunci'),
                  )
                else ...[
                  const Text(
                    'Aksi ini akan tercatat permanen sebagai APPROVAL_KOREKSI.',
                    style: TextStyle(color: AppColors.danger, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _qtyJadiCtrl
                      ..text = _qtyJadiCtrl.text.isEmpty
                          ? (b.qtyJadi?.toString() ?? '')
                          : _qtyJadiCtrl.text,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Koreksi Qty Jadi',
                      fillColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Alasan Koreksi (Wajib)',
                      fillColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.danger,
                    ),
                    onPressed: _submitting
                        ? null
                        : () {
                            final qj = _parseNum(_qtyJadiCtrl.text);
                            final note = _noteCtrl.text.trim();
                            if (qj == null || note.isEmpty) return;
                            _submitMutation(
                              'Koreksi CLOSED',
                              '/api/batches/${b.id}/approve',
                              {
                                'action': 'CLOSED_ADJUSTMENT',
                                'adjustments': {
                                  'qty_jadi': qj,
                                  'qty_terima_balik': qj,
                                },
                                'catatan': note,
                              },
                            );
                          },
                    child: const Text('Simpan Koreksi Batch CLOSED'),
                  ),
                ],
              ],
            ],
          ),
        ),
      );
    }

    // 3. Phase 2 — Penerima Terima Bahan (DIKIRIM)
    if (role == 'penerima' && b.status == 'DIKIRIM') {
      final qtyIn = _parseNum(_qtyReceiveCtrl.text);
      final isMismatch = qtyIn != null && (qtyIn - b.qtyKirim).abs() > 0.0005;

      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Konfirmasi Terima Bahan',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _qtyReceiveCtrl,
                enabled: !_submitting,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText:
                      'Jumlah Diterima (${b.rawSatuan}) — Kirim: ${b.qtyKirim}',
                ),
              ),
              if (isMismatch) _buildEvidenceInlineBox(),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: isMismatch ? AppColors.amber : null,
                ),
                onPressed: _submitting || qtyIn == null || qtyIn < 0
                    ? null
                    : () {
                        if (isMismatch) {
                          _submitDiscrepancy(
                            stage: 'PENERIMAAN',
                            qtyInput: qtyIn,
                          );
                        } else {
                          _submitMutation(
                            'Terima Bahan',
                            '/api/batches/${b.id}/receive',
                            {'qty_diterima': qtyIn},
                          );
                        }
                      },
                child: Text(
                  isMismatch
                      ? 'Kirim Flag Selisih (Wajib Foto)'
                      : 'Konfirmasi Terima Bahan',
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 4. Phase 3 — Penerima Input Konversi (DITERIMA)
    if (role == 'penerima' && b.status == 'DITERIMA') {
      final qtyJadi = _parseNum(_qtyJadiCtrl.text);
      final qtyNg = _parseNum(_qtyNgCtrl.text) ?? 0;
      final qtySisa = _parseNum(_qtySisaCtrl.text) ?? 0;
      final mb = (qtyJadi != null && b.qtyDiterima != null)
          ? MaterialBalanceCalc.evaluate(
              qtyDiterima: b.qtyDiterima!,
              qtyJadi: qtyJadi,
              qtyNg: qtyNg,
              qtySisa: qtySisa,
              rasioKonversi: b.rasioKonversi,
              toleranceLossPct: b.toleranceLossPct,
            )
          : null;
      final needFlag = mb != null && !mb.isWithinTolerance;

      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Input Hasil Produksi',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _qtyJadiCtrl,
                enabled: !_submitting,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Qty Barang Jadi OK (${b.fgSatuan})',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _qtyNgCtrl,
                      enabled: !_submitting,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Qty NG (${b.fgSatuan})',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _qtySisaCtrl,
                      enabled: !_submitting,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Sisa RAW (${b.rawSatuan})',
                      ),
                    ),
                  ),
                ],
              ),
              if (mb != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: mb.isWithinTolerance
                        ? AppColors.emeraldSoft
                        : AppColors.dangerSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    'Total RAW Terhitung: ${mb.totalRawTerhitung} ${b.rawSatuan}\n'
                    'Selisih: ${mb.selisihRaw} ${b.rawSatuan} '
                    '(Batas: ${mb.batasToleransiRaw} ${b.rawSatuan})'
                    '${mb.isNegativeAnomaly ? '\n⚠ Output melebihi bahan diterima!' : ''}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: mb.isWithinTolerance
                          ? AppColors.moss
                          : AppColors.danger,
                    ),
                  ),
                ),
              ],
              if (needFlag) _buildEvidenceInlineBox(),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: needFlag ? AppColors.amber : null,
                ),
                onPressed: _submitting || qtyJadi == null || qtyJadi < 0
                    ? null
                    : () {
                        if (needFlag) {
                          _submitDiscrepancy(
                            stage: 'KONVERSI',
                            qtyInput: qtyJadi,
                            qtyNg: qtyNg,
                            qtySisa: qtySisa,
                          );
                        } else {
                          _submitMutation(
                            'Simpan Hasil Produksi',
                            '/api/batches/${b.id}/convert',
                            {
                              'qty_jadi': qtyJadi,
                              'qty_ng': qtyNg,
                              'qty_sisa': qtySisa,
                            },
                          );
                        }
                      },
                child: Text(
                  needFlag
                      ? 'Ajukan Flag Selisih (Wajib Foto)'
                      : 'Simpan & Selesai Proses',
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 5. Phase 4a — Penerima Kirim Balik (SELESAI_PROSES)
    if (role == 'penerima' && b.status == 'SELESAI_PROSES') {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Siap Kirim Balik ${b.qtyJadi ?? 0} ${b.fgSatuan} ${b.fgKodePart}',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _submitting
                    ? null
                    : () => _submitMutation(
                          'Kirim Balik',
                          '/api/batches/${b.id}/return',
                          {'catatan': 'Barang jadi dikirim kembali ke gudang.'},
                        ),
                icon: const Icon(Icons.local_shipping),
                label: const Text('Konfirmasi Kirim Balik'),
              ),
            ],
          ),
        ),
      );
    }

    // 6. Phase 4b — Pengirim Terima Balik & Close (DIKIRIM_BALIK)
    if (role == 'pengirim' && b.status == 'DIKIRIM_BALIK') {
      final qtyBack = _parseNum(_qtyReturnCloseCtrl.text);
      final targetJadi = b.qtyJadi ?? 0;
      final isMismatch =
          qtyBack != null && (qtyBack - targetJadi).abs() > 0.0005;

      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Terima Balik & Tutup Batch',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _qtyReturnCloseCtrl,
                enabled: !_submitting,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText:
                      'Qty Terima Balik (${b.fgSatuan}) — Hasil: $targetJadi',
                ),
              ),
              if (isMismatch) _buildEvidenceInlineBox(),
              const SizedBox(height: 14),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor:
                      isMismatch ? AppColors.amber : AppColors.moss,
                ),
                onPressed: _submitting || qtyBack == null || qtyBack < 0
                    ? null
                    : () {
                        if (isMismatch) {
                          _submitDiscrepancy(
                            stage: 'TERIMA_BALIK',
                            qtyInput: qtyBack,
                          );
                        } else {
                          _submitMutation(
                            'Tutup Batch',
                            '/api/batches/${b.id}/close',
                            {'qty_terima_balik': qtyBack},
                          );
                        }
                      },
                child: Text(
                  isMismatch
                      ? 'Ajukan Flag Selisih (Wajib Foto)'
                      : 'Terima & Tutup Batch (CLOSED)',
                ),
              ),
            ],
          ),
        ),
      );
    }

    // 7. Phase 0 — Pengirim Memenuhi Permintaan Bahan (REQUESTED -> DIKIRIM)
    if (role == 'pengirim' && b.status == 'REQUESTED') {
      final qtyDispatch = _parseNum(_qtyReceiveCtrl.text) ?? b.qtyKirim;
      return SoftCard(
        padding: const EdgeInsets.all(16),
        radius: 20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Permintaan Bahan Masuk',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Penerima meminta ${b.qtyKirim} ${b.rawSatuan} ${b.rawNamaItem} untuk target ${b.fgNamaItem}.',
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _qtyReceiveCtrl,
              enabled: !_submitting,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Jumlah Disiapkan & Dikirim (${b.rawSatuan})',
                fillColor: AppColors.bg,
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _submitting || qtyDispatch <= 0
                  ? null
                  : () => _submitMutation(
                        'Kirim Permintaan',
                        '/api/batches/${b.id}/dispatch',
                        {'qty_kirim': qtyDispatch},
                      ),
              icon: const Icon(Icons.local_shipping_rounded),
              label: const Text('Siapkan & Kirim Sekarang'),
            ),
          ],
        ),
      );
    }

    // 8. Saling Scan — Pengirim Tampilkan QR saat DIKIRIM (di-scan Penerima)
    if (role == 'pengirim' && b.status == 'DIKIRIM') {
      return SoftCard(
        padding: const EdgeInsets.all(16),
        radius: 20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Saling Scan — Serah Terima Bahan',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            const Text(
              'Tunjukkan QR di layar HP ini agar langsung di-scan oleh Penerima saat barang diserahkan.',
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => showQrHandshakeSheet(
                context,
                batchNo: b.batchNo,
                qrToken: b.qrToken,
                title: 'QR Serah Terima Bahan',
                subtitle:
                    'Minta Penerima memindai QR ini untuk mengonfirmasi penerimaan ${b.qtyKirim} ${b.rawSatuan}.',
                onPrintPdf: _shareQr,
              ),
              icon: const Icon(Icons.qr_code_2_rounded),
              label: const Text('Tampilkan QR untuk Di-scan Penerima'),
            ),
          ],
        ),
      );
    }

    // 9. Saling Scan — Penerima Tampilkan QR saat DIKIRIM_BALIK (di-scan Pengirim)
    if (role == 'penerima' && b.status == 'DIKIRIM_BALIK') {
      return SoftCard(
        padding: const EdgeInsets.all(16),
        radius: 20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Saling Scan — Terima Balik Barang Jadi',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Tunjukkan QR di layar HP ini kepada Pengirim untuk serah terima ${b.qtyJadi ?? 0} ${b.fgSatuan} ${b.fgNamaItem}.',
              style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: () => showQrHandshakeSheet(
                context,
                batchNo: b.batchNo,
                qrToken: b.qrToken,
                title: 'QR Terima Balik Barang Jadi',
                subtitle:
                    'Minta Pengirim memindai QR ini untuk menerima balik & menutup batch.',
              ),
              icon: const Icon(Icons.qr_code_2_rounded),
              label: const Text('Tampilkan QR untuk Di-scan Pengirim'),
            ),
          ],
        ),
      );
    }

    return SoftCard(
      padding: const EdgeInsets.all(14),
      radius: 18,
      child: Text(
        b.status == 'REQUESTED'
            ? 'Permintaan sedang menunggu diproses oleh Gudang Pengirim.'
            : 'Tidak ada tindakan yang diperlukan dari role ${roleLabel(role)} pada tahap ${statusLabel(b.status)}.',
        style: const TextStyle(color: AppColors.textMuted),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _mutated);
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: AppColors.emerald),
                )
              : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_error!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: _load,
                              child: const Text('Coba Lagi'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      color: AppColors.emerald,
                      onRefresh: () => _load(forceRefresh: true),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                        children: [
                          // Top Floating Circular Back & QR Share Buttons (DocSpot Right Phone)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              CircleIconButton(
                                icon: Icons.arrow_back_rounded,
                                onTap: () => Navigator.pop(context, _mutated),
                              ),
                              if (_batch != null &&
                                  _batch!.qrToken.isNotEmpty &&
                                  (widget.user.role == 'pengirim' ||
                                      widget.user.role == 'leader' ||
                                      (widget.user.role == 'penerima' &&
                                          _batch!.status == 'DIKIRIM_BALIK')))
                                CircleIconButton(
                                  icon: Icons.qr_code_2_rounded,
                                  iconColor: AppColors.emerald,
                                  onTap: () => showQrHandshakeSheet(
                                    context,
                                    batchNo: _batch!.batchNo,
                                    qrToken: _batch!.qrToken,
                                    title: 'QR Batch ${_batch!.batchNo}',
                                    subtitle:
                                        'Tunjukkan QR ini untuk dipindai oleh pihak penerima/pengirim.',
                                    onPrintPdf:
                                        (widget.user.role == 'pengirim' ||
                                                widget.user.role == 'leader')
                                            ? _shareQr
                                            : null,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Centered Hero Header
                          Center(
                            child: Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                color: _batch!.discrepancyStatus == 'OPEN'
                                    ? AppColors.dangerSoft
                                    : AppColors.emeraldSoft,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _batch!.discrepancyStatus == 'OPEN'
                                    ? Icons.report_problem_rounded
                                    : Icons.inventory_2_rounded,
                                size: 32,
                                color: _batch!.discrepancyStatus == 'OPEN'
                                    ? AppColors.danger
                                    : AppColors.emerald,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                _batch!.batchNo,
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textDark,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _batch!.discrepancyStatus == 'OPEN'
                                      ? AppColors.danger
                                      : AppColors.amber,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Text(
                                  _batch!.discrepancyStatus == 'OPEN'
                                      ? 'OPEN'
                                      : statusLabel(_batch!.status),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_batch!.rawNamaItem} → ${_batch!.fgNamaItem}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 18),

                          // 3 Metric Cards Row (DocSpot Right Phone)
                          Row(
                            children: [
                              Expanded(
                                child: SoftCard(
                                  padding: const EdgeInsets.all(14),
                                  radius: 18,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${_batch!.qtyKirim}',
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textDark,
                                        ),
                                      ),
                                      Text(
                                        'Kirim (${_batch!.rawSatuan})',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: SoftCard(
                                  padding: const EdgeInsets.all(14),
                                  radius: 18,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _batch!.qtyJadi != null
                                            ? '${_batch!.qtyJadi}'
                                            : '-',
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.emerald,
                                        ),
                                      ),
                                      Text(
                                        'Hasil (${_batch!.fgSatuan})',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: SoftCard(
                                  padding: const EdgeInsets.all(14),
                                  radius: 18,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _batch!.yieldPct != null
                                            ? '${_batch!.yieldPct}%'
                                            : '${_batch!.elapsedJam}j',
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w800,
                                          color: AppColors.textDark,
                                        ),
                                      ),
                                      Text(
                                        _batch!.yieldPct != null
                                            ? 'Yield OK'
                                            : 'Umur Batch',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          // Info Siapa & Dari Mana (Pengirim / Peminta / Penerima)
                          SoftCard(
                            padding: const EdgeInsets.all(14),
                            radius: 18,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Asal & Penanggung Jawab',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textDark,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                if (_batch!.requestedByName != null &&
                                    _batch!.requestedByName!.isNotEmpty)
                                  _ActorInfoRow(
                                    icon: Icons.add_shopping_cart_rounded,
                                    label: 'Diminta oleh',
                                    name: _batch!.requestedByName!,
                                    lokasi: _batch!.requestedByLokasi,
                                  ),
                                if (_batch!.status != 'REQUESTED')
                                  _ActorInfoRow(
                                    icon: Icons.local_shipping_outlined,
                                    label: 'Dikirim oleh',
                                    name: _batch!.createdByName ?? '-',
                                    lokasi: _batch!.createdByLokasi,
                                  ),
                                if (_batch!.receivedByName != null &&
                                    _batch!.receivedByName!.isNotEmpty)
                                  _ActorInfoRow(
                                    icon: Icons.how_to_reg_rounded,
                                    label: 'Diterima oleh',
                                    name: _batch!.receivedByName!,
                                    lokasi: _batch!.receivedByLokasi,
                                  ),
                                if (_batch!.closedByName != null &&
                                    _batch!.closedByName!.isNotEmpty)
                                  _ActorInfoRow(
                                    icon: Icons.verified_outlined,
                                    label: 'Ditutup oleh',
                                    name: _batch!.closedByName!,
                                    lokasi: _batch!.closedByLokasi,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),

                          // Progres 5 Langkah Siklus Tertutup
                          SoftCard(
                            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                            radius: 20,
                            child: BatchProgressStepper(status: _batch!.status),
                          ),
                          const SizedBox(height: 14),

                          // Satu Kartu Aksi Utama
                          _buildPrimaryActionCard(_batch!),
                          const SizedBox(height: 20),

                          const Text(
                            'Riwayat Audit Trail',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textDark,
                            ),
                          ),
                          const SizedBox(height: 10),
                          ..._logs.map(
                            (log) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: SoftCard(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                radius: 18,
                                child: Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: log.tahap == 'FLAG_SELISIH'
                                            ? AppColors.dangerSoft
                                            : AppColors.emeraldSoft,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        log.tahap == 'FLAG_SELISIH'
                                            ? Icons.flag_rounded
                                            : Icons.history_rounded,
                                        size: 19,
                                        color: log.tahap == 'FLAG_SELISIH'
                                            ? AppColors.danger
                                            : AppColors.emerald,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            log.tahap,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 13.5,
                                            ),
                                          ),
                                          if (log.catatan != null &&
                                              log.catatan!.isNotEmpty)
                                            Text(
                                              log.catatan!,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                color: AppColors.textMuted,
                                              ),
                                            ),
                                          Text(
                                            '${log.actorName ?? '-'} • ${log.waktuScan.length >= 16 ? log.waktuScan.substring(0, 16) : log.waktuScan}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (log.fotoBukti != null)
                                      TextButton(
                                        onPressed: () =>
                                            _openEvidencePhoto(log.fotoBukti!),
                                        child: const Text(
                                          'Foto',
                                          style: TextStyle(
                                            color: AppColors.emerald,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
        ),
      ),
    );
  }
}

class _ActorInfoRow extends StatelessWidget {
  const _ActorInfoRow({
    required this.icon,
    required this.label,
    required this.name,
    this.lokasi,
  });

  final IconData icon;
  final String label;
  final String name;
  final String? lokasi;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.emeraldSoft,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: AppColors.emerald),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                  ),
                ),
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textDark,
                  ),
                ),
                if (lokasi != null && lokasi!.isNotEmpty)
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 12.5,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(width: 3),
                      Expanded(
                        child: Text(
                          lokasi!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
