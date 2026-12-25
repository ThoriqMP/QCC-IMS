import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../../models/v2_models.dart';
import '../../services/api_client.dart';
import '../../services/photo_service.dart';
import '../../theme/app_theme.dart';
import 'v2_part_picker.dart';

/// Membuka halaman penuh Inspeksi QC Finish Good (tidak lagi bottom sheet sempit
/// sehingga notifikasi/validasi tidak pernah ketutupan form).
Future<void> showQcInspectionSheet(
  BuildContext context, {
  required ApiClient api,
  required List<DailyPartStockModel> stockRows,
  DailyPartStockModel? initialPart,
}) async {
  final available = stockRows.where((r) => r.beforePcs > 0).toList();
  if (available.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Belum ada saldo BEFORE untuk diinspeksi QC.'),
      ),
    );
    return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => _QcInspectionPage(
        api: api,
        available: available,
        initialPart: initialPart,
      ),
    ),
  );
}

class _QcInspectionPage extends StatefulWidget {
  const _QcInspectionPage({
    required this.api,
    required this.available,
    this.initialPart,
  });

  final ApiClient api;
  final List<DailyPartStockModel> available;
  final DailyPartStockModel? initialPart;

  @override
  State<_QcInspectionPage> createState() => _QcInspectionPageState();
}

class _QcInspectionPageState extends State<_QcInspectionPage> {
  late DailyPartStockModel _selectedPart;
  List<DefectCategoryModel> _defects = [];
  String? _defectId;
  int _shift = 1;
  DateTime _inspectedDate = DateTime.now();

  final _okCtrl = TextEditingController(text: '0');
  final _pendingCtrl = TextEditingController(text: '0');
  final _ngCtrl = TextEditingController(text: '0');
  final _hatsuCtrl = TextEditingController(text: '0');
  final _noteCtrl = TextEditingController();
  final _photoService = PhotoService();

  final List<PreparedEvidencePhoto> _photos = [];
  bool _submitting = false;
  String? _inlineError;
  final String _idempotencyKey = const Uuid().v4();

  @override
  void initState() {
    super.initState();
    _selectedPart =
        widget.initialPart != null && widget.initialPart!.beforePcs > 0
            ? widget.initialPart!
            : widget.available.first;
    _loadDefects();
  }

  Future<void> _loadDefects() async {
    try {
      final list = await widget.api.listDefectCategories();
      if (mounted) {
        setState(() {
          _defects = list;
          if (list.isNotEmpty) _defectId = list.first.id;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _okCtrl.dispose();
    _pendingCtrl.dispose();
    _ngCtrl.dispose();
    _hatsuCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource src) async {
    if (_photos.length >= 6) {
      setState(() => _inlineError = 'Maksimal 6 foto bukti per inspeksi.');
      return;
    }
    try {
      final p = await _photoService.pickAndCompress(source: src);
      if (p != null && mounted) {
        setState(() {
          _photos.add(p);
          _inlineError = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _inlineError = 'Gagal mengambil foto. Coba lagi.');
      }
    }
  }

  Future<void> _submit() async {
    final okQty = int.tryParse(_okCtrl.text) ?? 0;
    final pndQty = int.tryParse(_pendingCtrl.text) ?? 0;
    final ngQty = int.tryParse(_ngCtrl.text) ?? 0;
    final htsQty = int.tryParse(_hatsuCtrl.text) ?? 0;
    final total = okQty + pndQty + ngQty + htsQty;

    if (total <= 0) {
      setState(
        () => _inlineError = 'Isi minimal satu kuantitas hasil QC (> 0 pcs).',
      );
      return;
    }
    if (total > _selectedPart.beforePcs) {
      setState(
        () => _inlineError =
            'Total ($total pcs) melebihi saldo BEFORE (${_selectedPart.beforePcs} pcs).',
      );
      return;
    }
    if (ngQty > 0 && _defectId == null) {
      setState(
        () => _inlineError = 'Pilih kategori defect untuk barang NG (reject).',
      );
      return;
    }
    if ((ngQty > 0 || pndQty > 0) && _photos.isEmpty) {
      setState(
        () => _inlineError =
            'Minimal 1 foto bukti WAJIB dilampirkan jika menyertakan NG atau PENDING.',
      );
      return;
    }
    if ((pndQty > 0 || htsQty > 0) && _noteCtrl.text.trim().length < 3) {
      setState(
        () => _inlineError =
            'Catatan temuan wajib diisi untuk status PENDING atau HATSU.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _inlineError = null;
    });

    try {
      final uploadedPaths = <String>[];
      for (final p in _photos) {
        final path = await _photoService.uploadV2Photo(
          api: widget.api,
          category: 'qc-evidence',
          photo: p,
        );
        uploadedPaths.add(path);
      }
      await widget.api.postMutation(
        '/api/qc-inspections',
        {
          'part_id': _selectedPart.partId,
          'shift': _shift,
          'inspected_date':
              '${_inspectedDate.year.toString().padLeft(4, '0')}-${_inspectedDate.month.toString().padLeft(2, '0')}-${_inspectedDate.day.toString().padLeft(2, '0')}',
          'qty_ok': okQty,
          'qty_pending': pndQty,
          'qty_ng': ngQty,
          'qty_hatsu': htsQty,
          if (ngQty > 0 && _defectId != null) 'defect_category_id': _defectId,
          if (_noteCtrl.text.trim().isNotEmpty)
            'catatan': _noteCtrl.text.trim(),
          if (uploadedPaths.isNotEmpty) 'foto_bukti': uploadedPaths.first,
          if (uploadedPaths.isNotEmpty) 'foto_bukti_list': uploadedPaths,
        },
        idempotencyKey: _idempotencyKey,
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Hasil inspeksi QC berhasil disimpan ke buku stok.'),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _inlineError = e.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _inlineError = 'Gagal menyimpan inspeksi. Periksa koneksi.',
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final okQty = int.tryParse(_okCtrl.text) ?? 0;
    final pndQty = int.tryParse(_pendingCtrl.text) ?? 0;
    final ngQty = int.tryParse(_ngCtrl.text) ?? 0;
    final htsQty = int.tryParse(_hatsuCtrl.text) ?? 0;
    final total = okQty + pndQty + ngQty + htsQty;
    final overLimit = total > _selectedPart.beforePcs;
    final needPhoto = ngQty > 0 || pndQty > 0;
    final progress = _selectedPart.beforePcs > 0
        ? (total / _selectedPart.beforePcs).clamp(0.0, 1.0)
        : 0.0;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('Inspeksi QC Finish Good'),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
              children: [
                // 1. Pilihan Part (Card Picker)
                PartSelectionCard(
                  label: '1. Pilih Part FG (Saldo BEFORE)',
                  code: _selectedPart.internalCode,
                  partName: _selectedPart.partName,
                  partNo: _selectedPart.partNo,
                  badgeText: 'BEFORE: ${_selectedPart.beforeBoxSummary}',
                  onTap: () async {
                    final picked = await pickStockPartCard(
                      context,
                      title: 'Pilih Part untuk Inspeksi QC',
                      items: widget.available,
                      selectedPartId: _selectedPart.partId,
                      badgeBuilder: (p) => '${p.beforeBoxInt} Box',
                    );
                    if (picked != null) {
                      setState(() {
                        _selectedPart = picked;
                        _inlineError = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),

                // 2. Tanggal & Shift Inspeksi
                const _SectionLabel('2. Tanggal & Shift Inspeksi'),
                const SizedBox(height: 8),
                SoftCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  radius: 16,
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _inspectedDate,
                      firstDate: DateTime(2024),
                      lastDate: DateTime(2030),
                    );
                    if (picked != null && mounted) {
                      setState(() => _inspectedDate = picked);
                    }
                  },
                  child: Row(
                    children: [
                      const Icon(
                        Icons.calendar_today_rounded,
                        size: 18,
                        color: AppColors.emerald,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${_inspectedDate.day}/${_inspectedDate.month}/${_inspectedDate.year}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      const Text(
                        'Ubah Tanggal',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.emerald,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final s in const [1, 2, 3]) ...[
                      Expanded(
                        child: _SelectPillCard(
                          label: 'Shift $s',
                          selected: _shift == s,
                          onTap: () => setState(() => _shift = s),
                        ),
                      ),
                      if (s < 3) const SizedBox(width: 8),
                    ],
                  ],
                ),
                const SizedBox(height: 16),

                // 3. Kuantitas 4 Bucket Hasil QC
                const _SectionLabel('3. Hasil Pengecekan (Pcs)'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _QtyBucketCard(
                        title: 'OK (AFTER CEK)',
                        subtitle: 'Lolos & siap QA',
                        controller: _okCtrl,
                        accent: AppColors.emerald,
                        tint: AppColors.emeraldSoft,
                        onChanged: () => setState(() => _inlineError = null),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QtyBucketCard(
                        title: 'PENDING',
                        subtitle: 'Hold cek 100%',
                        controller: _pendingCtrl,
                        accent: AppColors.amber,
                        tint: AppColors.amberSoft,
                        onChanged: () => setState(() => _inlineError = null),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (okQty > 0) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: okQty % _selectedPart.lotSize == 0
                          ? AppColors.emeraldSoft
                          : AppColors.amberSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          okQty % _selectedPart.lotSize == 0
                              ? Icons.inventory_2_rounded
                              : Icons.info_outline_rounded,
                          size: 16,
                          color: okQty % _selectedPart.lotSize == 0
                              ? AppColors.emerald
                              : AppColors.amber,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            okQty % _selectedPart.lotSize == 0
                                ? 'Qty OK = ${okQty ~/ _selectedPart.lotSize} Box penuh (Lot ${_selectedPart.lotSize} pcs/box)'
                                : 'Qty OK = ${okQty ~/ _selectedPart.lotSize} Box + ${okQty % _selectedPart.lotSize} pcs sisa pecahan (Lot ${_selectedPart.lotSize})',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: okQty % _selectedPart.lotSize == 0
                                  ? AppColors.emerald
                                  : AppColors.amber,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: _QtyBucketCard(
                        title: 'NG (Reject)',
                        subtitle: 'Wajib defect + foto',
                        controller: _ngCtrl,
                        accent: AppColors.danger,
                        tint: AppColors.dangerSoft,
                        onChanged: () => setState(() => _inlineError = null),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _QtyBucketCard(
                        title: 'HATSU',
                        subtitle: 'OK belum standar',
                        controller: _hatsuCtrl,
                        accent: AppColors.moss,
                        tint: AppColors.limeSoft,
                        onChanged: () => setState(() => _inlineError = null),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Bar Progres Saldo BEFORE
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Total Tercek vs Saldo BEFORE',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textMuted,
                            ),
                          ),
                          Text(
                            '$total / ${_selectedPart.beforeBoxSummary}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: overLimit
                                  ? AppColors.danger
                                  : AppColors.emerald,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 8,
                          backgroundColor: AppColors.bg,
                          color:
                              overLimit ? AppColors.danger : AppColors.emerald,
                        ),
                      ),
                    ],
                  ),
                ),

                // 4. Kategori Defect (Card Grid saat NG > 0)
                if (ngQty > 0 && _defects.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  const _SectionLabel(
                    '4. Kategori Defect NG (Wajib)',
                    color: AppColors.danger,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _defects.map((d) {
                      final active = _defectId == d.id;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(() {
                          _defectId = d.id;
                          _inlineError = null;
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color:
                                active ? AppColors.dangerSoft : AppColors.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: active
                                  ? AppColors.danger
                                  : AppColors.borderSoft,
                              width: active ? 1.6 : 1,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (active) ...[
                                const Icon(
                                  Icons.check_circle_rounded,
                                  size: 15,
                                  color: AppColors.danger,
                                ),
                                const SizedBox(width: 5),
                              ],
                              Text(
                                d.name,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: active
                                      ? AppColors.danger
                                      : AppColors.textDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],

                const SizedBox(height: 16),

                // 5. Bukti Foto & Catatan
                _SectionLabel(
                  needPhoto
                      ? 'Bukti Foto (WAJIB untuk NG / PENDING)'
                      : 'Bukti Foto & Catatan (Opsional)',
                  color: needPhoto ? AppColors.danger : AppColors.textMuted,
                ),
                const SizedBox(height: 8),
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_photos.isNotEmpty) ...[
                        SizedBox(
                          height: 112,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _photos.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, idx) {
                              final item = _photos[idx];
                              return Stack(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(12),
                                    child: Image.memory(
                                      item.bytes,
                                      width: 112,
                                      height: 112,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                  Positioned(
                                    top: 4,
                                    right: 4,
                                    child: CircleAvatar(
                                      radius: 13,
                                      backgroundColor: Colors.black54,
                                      child: IconButton(
                                        padding: EdgeInsets.zero,
                                        icon: const Icon(
                                          Icons.close,
                                          size: 14,
                                          color: Colors.white,
                                        ),
                                        onPressed: () => setState(
                                          () => _photos.removeAt(idx),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${_photos.length} foto siap diunggah (maks 6 foto)',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.emerald,
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _submitting
                                  ? null
                                  : () => _pickPhoto(ImageSource.camera),
                              icon: const Icon(Icons.camera_alt_rounded,
                                  size: 18),
                              label: const Text('Kamera'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _submitting
                                  ? null
                                  : () => _pickPhoto(ImageSource.gallery),
                              icon: const Icon(Icons.photo_library_rounded,
                                  size: 18),
                              label: const Text('Galeri'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _noteCtrl,
                        maxLines: 2,
                        onChanged: (_) => setState(() => _inlineError = null),
                        decoration: InputDecoration(
                          labelText: (pndQty > 0 || htsQty > 0)
                              ? 'Catatan Temuan (Wajib untuk PENDING/HATSU)'
                              : 'Catatan Tambahan (Opsional)',
                          isDense: true,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Sticky Bottom Bar + Banner Validasi Inline (TIDAK PERNAH KETUTUPAN!)
          _StickySubmitBar(
            errorMessage: _inlineError,
            buttonLabel: _submitting ? 'Menyimpan...' : 'Simpan Hasil QC',
            icon: Icons.check_circle_rounded,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Membuka halaman penuh Approval Leader atas bucket PENDING / HATSU.
Future<void> showLeaderResolveSheet(
  BuildContext context, {
  required ApiClient api,
  required DailyPartStockModel part,
}) async {
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => _LeaderResolvePage(api: api, part: part),
    ),
  );
}

class _LeaderResolvePage extends StatefulWidget {
  const _LeaderResolvePage({required this.api, required this.part});

  final ApiClient api;
  final DailyPartStockModel part;

  @override
  State<_LeaderResolvePage> createState() => _LeaderResolvePageState();
}

class _LeaderResolvePageState extends State<_LeaderResolvePage> {
  late String _sourceBucket;
  final _okCtrl = TextEditingController(text: '0');
  final _reworkCtrl = TextEditingController(text: '0');
  final _ngCtrl = TextEditingController(text: '0');
  final _noteCtrl = TextEditingController();
  bool _submitting = false;
  String? _inlineError;
  final String _idempotencyKey = const Uuid().v4();

  @override
  void initState() {
    super.initState();
    _sourceBucket = widget.part.pendingPcs > 0 ? 'PENDING' : 'HATSU';
  }

  @override
  void dispose() {
    _okCtrl.dispose();
    _reworkCtrl.dispose();
    _ngCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final maxQty = _sourceBucket == 'PENDING'
        ? widget.part.pendingPcs
        : widget.part.hatsuPcs;
    final qOk = int.tryParse(_okCtrl.text) ?? 0;
    final qRw = int.tryParse(_reworkCtrl.text) ?? 0;
    final qNg = int.tryParse(_ngCtrl.text) ?? 0;
    final total = qOk + qRw + qNg;

    if (total <= 0 || total > maxQty) {
      setState(
        () => _inlineError =
            'Total keputusan ($total pcs) harus antara 1 s.d. $maxQty pcs.',
      );
      return;
    }
    if (_noteCtrl.text.trim().length < 5) {
      setState(
        () => _inlineError = 'Catatan keputusan Leader minimal 5 karakter.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _inlineError = null;
    });
    try {
      await widget.api.postMutation(
        '/api/qc-inspections/resolve-bucket',
        {
          'part_id': widget.part.partId,
          'source_bucket': _sourceBucket,
          'qty_to_after_cek': qOk,
          'qty_to_before': qRw,
          'qty_to_ng': qNg,
          'catatan': _noteCtrl.text.trim(),
        },
        idempotencyKey: _idempotencyKey,
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keputusan Leader berhasil disimpan.')),
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _inlineError = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final maxQty = _sourceBucket == 'PENDING'
        ? widget.part.pendingPcs
        : widget.part.hatsuPcs;
    final total = (int.tryParse(_okCtrl.text) ?? 0) +
        (int.tryParse(_reworkCtrl.text) ?? 0) +
        (int.tryParse(_ngCtrl.text) ?? 0);

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: const Text('Approval Leader QC/QA')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                SoftCard(
                  padding: const EdgeInsets.all(16),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${widget.part.internalCode ?? '-'} • ${widget.part.partName}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.part.partNo,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const _SectionLabel('1. Sumber Status yang Diputuskan'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (widget.part.pendingPcs > 0)
                      Expanded(
                        child: _SelectPillCard(
                          label: 'PENDING (${widget.part.pendingPcs} pcs)',
                          selected: _sourceBucket == 'PENDING',
                          onTap: () => setState(() {
                            _sourceBucket = 'PENDING';
                            _inlineError = null;
                          }),
                        ),
                      ),
                    if (widget.part.pendingPcs > 0 && widget.part.hatsuPcs > 0)
                      const SizedBox(width: 10),
                    if (widget.part.hatsuPcs > 0)
                      Expanded(
                        child: _SelectPillCard(
                          label: 'HATSU (${widget.part.hatsuPcs} pcs)',
                          selected: _sourceBucket == 'HATSU',
                          onTap: () => setState(() {
                            _sourceBucket = 'HATSU';
                            _inlineError = null;
                          }),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const _SectionLabel('2. Distribusi Keputusan (Pcs)'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _QtyBucketCard(
                        title: 'Release OK',
                        subtitle: 'Ke AFTER CEK',
                        controller: _okCtrl,
                        accent: AppColors.emerald,
                        tint: AppColors.emeraldSoft,
                        onChanged: () => setState(() => _inlineError = null),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _QtyBucketCard(
                        title: 'Rework',
                        subtitle: 'Ke BEFORE',
                        controller: _reworkCtrl,
                        accent: AppColors.amber,
                        tint: AppColors.amberSoft,
                        onChanged: () => setState(() => _inlineError = null),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _QtyBucketCard(
                        title: 'Scrap NG',
                        subtitle: 'Ke Reject NG',
                        controller: _ngCtrl,
                        accent: AppColors.danger,
                        tint: AppColors.dangerSoft,
                        onChanged: () => setState(() => _inlineError = null),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  'Total diputuskan: $total / $maxQty pcs tersedia di $_sourceBucket',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color:
                        total > maxQty ? AppColors.danger : AppColors.emerald,
                  ),
                ),
                const SizedBox(height: 16),
                const _SectionLabel('3. Catatan Keputusan Leader (Wajib)'),
                const SizedBox(height: 8),
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: TextField(
                    controller: _noteCtrl,
                    maxLines: 3,
                    onChanged: (_) => setState(() => _inlineError = null),
                    decoration: const InputDecoration(
                      labelText:
                          'Alasan release / rework / scrap (min. 5 huruf)',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
          _StickySubmitBar(
            errorMessage: _inlineError,
            buttonLabel: _submitting ? 'Memproses...' : 'Simpan Keputusan',
            icon: Icons.verified_user_rounded,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Membuka halaman penuh Penerbitan & Cetak PDF Label QA Pass (50x50 mm).
Future<void> showQaLabelSheet(
  BuildContext context, {
  required ApiClient api,
  required List<DailyPartStockModel> stockRows,
  DailyPartStockModel? initialPart,
}) async {
  final ready = stockRows.where((r) => r.afterCekPcs > 0).toList();
  if (ready.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Belum ada saldo AFTER CEK yang siap dilabel QA.'),
      ),
    );
    return;
  }
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => _QaLabelPage(
        api: api,
        ready: ready,
        initialPart: initialPart,
      ),
    ),
  );
}

class _QaLabelPage extends StatefulWidget {
  const _QaLabelPage({
    required this.api,
    required this.ready,
    this.initialPart,
  });

  final ApiClient api;
  final List<DailyPartStockModel> ready;
  final DailyPartStockModel? initialPart;

  @override
  State<_QaLabelPage> createState() => _QaLabelPageState();
}

class _QaLabelPageState extends State<_QaLabelPage> {
  late DailyPartStockModel _selectedPart;
  late TextEditingController _qtyCtrl;
  int _shift = 1;
  bool _submitting = false;
  String? _inlineError;
  final String _idempotencyKey = const Uuid().v4();

  @override
  void initState() {
    super.initState();
    _selectedPart =
        widget.initialPart != null && widget.initialPart!.afterCekPcs > 0
            ? widget.initialPart!
            : widget.ready.first;
    _qtyCtrl = TextEditingController(
      text: '${_selectedPart.lotSize.clamp(1, _selectedPart.afterCekPcs)}',
    );
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final qty = int.tryParse(_qtyCtrl.text) ?? 0;
    if (qty <= 0 || qty > _selectedPart.afterCekPcs) {
      setState(
        () => _inlineError =
            'Qty label harus antara 1 s.d. ${_selectedPart.afterCekPcs} pcs.',
      );
      return;
    }
    setState(() {
      _submitting = true;
      _inlineError = null;
    });
    try {
      final res = await widget.api.postMutation(
        '/api/qa-labels',
        {
          'part_id': _selectedPart.partId,
          'qty_pcs': qty,
          'shift': _shift,
        },
        idempotencyKey: _idempotencyKey,
      );
      final pdfUrl = res['pdf_url'] as String?;
      final labelNo = (res['qa_label_no'] as String?) ?? 'QA';
      if (pdfUrl != null) {
        final bytes = await widget.api.downloadBytes(pdfUrl);
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/$labelNo.pdf');
        await file.writeAsBytes(bytes, flush: true);
        await Share.shareXFiles(
          [XFile(file.path)],
          text: 'Label QA PASS $labelNo (${_selectedPart.partName})',
        );
      }
      if (!mounted) return;
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _inlineError = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: const Text('Cetak Label QA Pass')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                PartSelectionCard(
                  label: '1. Pilih Part FG (Saldo AFTER CEK)',
                  code: _selectedPart.internalCode,
                  partName: _selectedPart.partName,
                  partNo: _selectedPart.partNo,
                  badgeText: 'Ready: ${_selectedPart.afterCekPcs} pcs',
                  onTap: () async {
                    final picked = await pickStockPartCard(
                      context,
                      title: 'Pilih Part Siap Label QA',
                      items: widget.ready,
                      selectedPartId: _selectedPart.partId,
                      badgeBuilder: (p) => '${p.afterCekPcs} pcs',
                    );
                    if (picked != null) {
                      setState(() {
                        _selectedPart = picked;
                        _qtyCtrl.text =
                            '${picked.lotSize.clamp(1, picked.afterCekPcs)}';
                        _inlineError = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),
                const _SectionLabel('2. Kuantitas pada Label (50×50 mm)'),
                const SizedBox(height: 8),
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _qtyCtrl,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() => _inlineError = null),
                        decoration: InputDecoration(
                          labelText:
                              'Qty Pcs (maks ${_selectedPart.afterCekPcs})',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          ActionChip(
                            label: Text('1 Box (${_selectedPart.lotSize})'),
                            onPressed: () => setState(() {
                              _qtyCtrl.text =
                                  '${_selectedPart.lotSize.clamp(1, _selectedPart.afterCekPcs)}';
                            }),
                          ),
                          ActionChip(
                            label: Text('Semua (${_selectedPart.afterCekPcs})'),
                            onPressed: () => setState(() {
                              _qtyCtrl.text = '${_selectedPart.afterCekPcs}';
                            }),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const _SectionLabel('3. Shift QA'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    for (final s in const [1, 2, 3]) ...[
                      Expanded(
                        child: _SelectPillCard(
                          label: 'Shift $s',
                          selected: _shift == s,
                          onTap: () => setState(() => _shift = s),
                        ),
                      ),
                      if (s < 3) const SizedBox(width: 8),
                    ],
                  ],
                ),
              ],
            ),
          ),
          _StickySubmitBar(
            errorMessage: _inlineError,
            buttonLabel: _submitting
                ? 'Menerbitkan...'
                : 'Terbitkan & Cetak PDF Label QA',
            icon: Icons.print_rounded,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {this.color = AppColors.textMuted});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    );
  }
}

class _SelectPillCard extends StatelessWidget {
  const _SelectPillCard({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? AppColors.emerald : AppColors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? AppColors.emerald : AppColors.borderSoft,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textDark,
          ),
        ),
      ),
    );
  }
}

class _QtyBucketCard extends StatelessWidget {
  const _QtyBucketCard({
    required this.title,
    required this.subtitle,
    required this.controller,
    required this.accent,
    required this.tint,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final TextEditingController controller;
  final Color accent;
  final Color tint;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: tint, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 10.5, color: AppColors.textMuted),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            onChanged: (_) => onChanged(),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
            decoration: const InputDecoration(
              isDense: true,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            ),
          ),
        ],
      ),
    );
  }
}

class _StickySubmitBar extends StatelessWidget {
  const _StickySubmitBar({
    required this.errorMessage,
    required this.buttonLabel,
    required this.icon,
    required this.onPressed,
  });

  final String? errorMessage;
  final String buttonLabel;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: const Border(top: BorderSide(color: AppColors.borderSoft)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(12),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (errorMessage != null) ...[
              Container(
                padding: const EdgeInsets.all(11),
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.danger.withAlpha(90)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: AppColors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        errorMessage!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            FilledButton.icon(
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(buttonLabel),
            ),
          ],
        ),
      ),
    );
  }
}
