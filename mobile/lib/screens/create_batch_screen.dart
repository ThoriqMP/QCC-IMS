import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/draft_store.dart';
import '../theme/app_theme.dart';
import '../utils/ui_helpers.dart';

/// Form Kirim Batch Baru berbasis Katalog Visual (tanpa dropdown):
/// Operator cukup mengetuk kartu barang RAW & kartu target FG dengan foto opsional.
class CreateBatchScreen extends StatefulWidget {
  const CreateBatchScreen({
    super.key,
    required this.api,
    required this.draftStore,
    this.isRequestMode = false,
  });

  final ApiClient api;
  final DraftStore draftStore;
  final bool isRequestMode;

  @override
  State<CreateBatchScreen> createState() => _CreateBatchScreenState();
}

class _CreateBatchScreenState extends State<CreateBatchScreen> {
  final _formKey = GlobalKey<FormState>();
  final _qtyCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  final String _idempotencyKey = const Uuid().v4();

  bool _loadingItems = true;
  bool _submitting = false;
  List<ItemModel> _rawItems = [];
  List<ItemModel> _fgItems = [];
  ItemModel? _selectedRaw;
  ItemModel? _selectedFg;
  int _slaHours = 48;

  Map<String, dynamic>? _createdBatch;
  bool _sharingPdf = false;

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  @override
  void dispose() {
    _qtyCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadItems() async {
    try {
      final all = await widget.api.listItems(isActive: true);
      if (!mounted) return;
      setState(() {
        _rawItems = all.where((i) => i.tipe == 'RAW').toList();
        _fgItems = all.where((i) => i.tipe == 'FG').toList();
        _selectedRaw = _rawItems.isNotEmpty ? _rawItems.first : null;
        _selectedFg = _fgItems.isNotEmpty ? _fgItems.first : null;
        _loadingItems = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingItems = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting || !(_formKey.currentState?.validate() ?? false)) return;
    if (_selectedRaw == null || _selectedFg == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih bahan RAW dan target produk FG dari katalog.'),
        ),
      );
      return;
    }

    final qty = double.parse(_qtyCtrl.text.trim().replaceAll(',', '.'));
    final dueAt = DateTime.now()
        .toUtc()
        .add(Duration(hours: _slaHours))
        .toIso8601String();
    final payload = {
      'item_raw_id': _selectedRaw!.id,
      'item_fg_id': _selectedFg!.id,
      'qty_kirim': qty,
      'due_at': dueAt,
      if (_noteCtrl.text.trim().isNotEmpty) 'catatan': _noteCtrl.text.trim(),
    };

    setState(() => _submitting = true);
    final endpoint =
        widget.isRequestMode ? '/api/batches/request' : '/api/batches';
    try {
      final data = await widget.api.postMutation(
        endpoint,
        payload,
        idempotencyKey: _idempotencyKey,
      );
      if (!mounted) return;
      setState(() => _createdBatch = data);
    } on ApiException catch (e) {
      if (e.isNetworkError) {
        await widget.draftStore.addDraft(
          OfflineDraftModel(
            id: const Uuid().v4(),
            label:
                '${widget.isRequestMode ? 'Request' : 'Buat Batch'} ${_selectedRaw!.kodePart} ($qty)',
            endpointPath: endpoint,
            idempotencyKey: _idempotencyKey,
            payload: payload,
            createdAtIso: DateTime.now().toIso8601String(),
          ),
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Koneksi putus. Draf tersimpan di menu Profil untuk dikirim ulang.',
            ),
          ),
        );
        Navigator.pop(context, false);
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

  Future<void> _shareQrPdf(String layout) async {
    final batch = _createdBatch;
    if (batch == null || _sharingPdf) return;
    setState(() => _sharingPdf = true);
    try {
      final bytes = await widget.api.downloadBytes(
        '/api/batches/${batch['id']}/qr-pdf?layout=$layout',
      );
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/QR-${batch['batch_no']}.pdf');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Label QR Batch ${batch['batch_no']}',
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _sharingPdf = false);
    }
  }

  Widget _buildCatalogCarousel({
    required List<ItemModel> items,
    required ItemModel? selected,
    required ValueChanged<ItemModel> onSelect,
  }) {
    if (items.isEmpty) {
      return const SoftCard(
        child: Text(
          'Belum ada item aktif pada katalog ini.',
          style: TextStyle(color: AppColors.textMuted),
        ),
      );
    }

    return SizedBox(
      height: 178,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, idx) {
          final item = items[idx];
          final isSelected = selected?.id == item.id;
          return GestureDetector(
            onTap: _submitting ? null : () => onSelect(item),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 152,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isSelected ? AppColors.emeraldSoft : AppColors.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSelected ? AppColors.emerald : AppColors.borderSoft,
                  width: isSelected ? 2 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(8),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      ItemThumbnail(item: item, height: 84, radius: 13),
                      if (isSelected)
                        const Positioned(
                          top: 6,
                          right: 6,
                          child: CircleAvatar(
                            radius: 12,
                            backgroundColor: AppColors.emerald,
                            child: Icon(
                              Icons.check_rounded,
                              size: 15,
                              color: Colors.white,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    item.namaItem,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textDark,
                      height: 1.2,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${item.kodePart} • ${item.satuan}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_createdBatch != null) {
      final batchNo = _createdBatch!['batch_no'] as String;
      final qrToken = (_createdBatch!['qr_token'] as String?) ?? '';
      return Scaffold(
        backgroundColor: AppColors.bg,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: SoftCard(
                padding: const EdgeInsets.all(24),
                radius: 26,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: const BoxDecoration(
                          color: AppColors.emeraldSoft,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 36,
                          color: AppColors.emerald,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      widget.isRequestMode
                          ? 'Permintaan Bahan Terkirim'
                          : 'Batch Siap Diserahterimakan',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      batchNo,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!widget.isRequestMode && qrToken.isNotEmpty) ...[
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppColors.borderSoft),
                          ),
                          child: QrImageView(
                            data: qrToken,
                            version: QrVersions.auto,
                            size: 185,
                            backgroundColor: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Tunjukkan QR ini ke Penerima untuk Saling Scan langsung, atau cetak stiker PDF.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: _sharingPdf
                            ? null
                            : () => _shareQrPdf('label_50x50'),
                        icon: const Icon(Icons.print_rounded),
                        label: const Text('Cetak Label 50×50 mm'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed:
                            _sharingPdf ? null : () => _shareQrPdf('a4_grid'),
                        icon: const Icon(Icons.grid_view_rounded),
                        label: const Text('Bagikan Format A4 Grid'),
                      ),
                    ] else ...[
                      const Text(
                        'Permintaan Anda sudah masuk ke antrean Gudang Pengirim. Tunggu pengiriman & lakukan Saling Scan saat bahan tiba.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Kembali ke Beranda'),
                      ),
                    ],
                    if (!widget.isRequestMode) ...[
                      const SizedBox(height: 14),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text(
                          'Selesai & Kembali',
                          style: TextStyle(
                            color: AppColors.emerald,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: _loadingItems
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.emerald),
              )
            : Form(
                key: _formKey,
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                  children: [
                    // Top Bar bersih
                    Row(
                      children: [
                        CircleIconButton(
                          icon: Icons.arrow_back_rounded,
                          onTap: () => Navigator.pop(context, false),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.isRequestMode
                                    ? 'Request Bahan Baru'
                                    : 'Kirim Batch Baru',
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.textDark,
                                ),
                              ),
                              Text(
                                widget.isRequestMode
                                    ? 'Pesan bahan mentah ke Gudang Pengirim'
                                    : 'Ketuk barang dari katalog di bawah ini',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // Katalog 1: Bahan Mentah (RAW)
                    const Text(
                      '1. Pilih Bahan Mentah (RAW)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildCatalogCarousel(
                      items: _rawItems,
                      selected: _selectedRaw,
                      onSelect: (item) => setState(() => _selectedRaw = item),
                    ),
                    const SizedBox(height: 18),

                    // Katalog 2: Target Barang Jadi (FG)
                    const Text(
                      '2. Pilih Target Barang Jadi (FG)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildCatalogCarousel(
                      items: _fgItems,
                      selected: _selectedFg,
                      onSelect: (item) => setState(() => _selectedFg = item),
                    ),
                    if (_selectedFg != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.emeraldSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: AppColors.emerald,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Standar ${_selectedFg!.namaItem}: ${_selectedFg!.rasioKonversi} ${_selectedRaw?.satuan ?? 'kg'}/${_selectedFg!.satuan} • Toleransi ${_selectedFg!.toleranceLossPct}%',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.emerald,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),

                    // Kartu 3: Jumlah Kirim & Target SLA
                    SoftCard(
                      padding: const EdgeInsets.all(18),
                      radius: 22,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '3. Jumlah Kirim & Target SLA',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textDark,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _qtyCtrl,
                            enabled: !_submitting,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Jumlah Kirim',
                              hintText: 'Contoh: 100',
                              fillColor: AppColors.bg,
                              suffixText: _selectedRaw?.satuan ?? 'kg',
                            ),
                            validator: (v) {
                              final n = double.tryParse(
                                (v ?? '').replaceAll(',', '.'),
                              );
                              if (n == null || n <= 0) {
                                return 'Masukkan angka lebih dari 0';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Batas Waktu Proses (SLA)',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              for (final opt in const [
                                (24, '24 Jam'),
                                (48, '48 Jam'),
                                (72, '72 Jam'),
                              ])
                                Expanded(
                                  child: Padding(
                                    padding: EdgeInsets.only(
                                      right: opt.$1 == 72 ? 0 : 8,
                                    ),
                                    child: GestureDetector(
                                      onTap: _submitting
                                          ? null
                                          : () => setState(
                                                () => _slaHours = opt.$1,
                                              ),
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 180),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 12,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _slaHours == opt.$1
                                              ? AppColors.emerald
                                              : AppColors.bg,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                        ),
                                        child: Text(
                                          opt.$2,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: _slaHours == opt.$1
                                                ? Colors.white
                                                : AppColors.textDark,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _noteCtrl,
                            enabled: !_submitting,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Catatan Pengiriman (Opsional)',
                              hintText: 'Contoh: Shift pagi ke Line A',
                              fillColor: AppColors.bg,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),

                    FilledButton.icon(
                      onPressed: _submitting ? null : _submit,
                      icon: _submitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              widget.isRequestMode
                                  ? Icons.send_rounded
                                  : Icons.qr_code_rounded,
                            ),
                      label: Text(
                        widget.isRequestMode
                            ? 'Kirim Permintaan Bahan'
                            : 'Buat Batch & Generate QR',
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
