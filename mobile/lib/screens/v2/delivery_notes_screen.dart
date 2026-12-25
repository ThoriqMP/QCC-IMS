import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../../models/models.dart';
import '../../models/v2_models.dart';
import '../../services/api_client.dart';
import '../../services/photo_service.dart';
import '../../theme/app_theme.dart';
import 'v2_part_picker.dart';

/// Layar Surat Jalan Masuk (`INBOUND`) & Surat Jalan Keluar (`REGULER` / `REPLACEMENT`).
/// Tampilan rapi berbasis Card (tanpa dropdown!).
class DeliveryNotesScreen extends StatefulWidget {
  const DeliveryNotesScreen({
    super.key,
    required this.api,
    required this.user,
  });

  final ApiClient api;
  final UserModel user;

  @override
  State<DeliveryNotesScreen> createState() => _DeliveryNotesScreenState();
}

class _DeliveryNotesScreenState extends State<DeliveryNotesScreen> {
  String? _directionFilter;
  bool _loading = true;
  String? _error;
  List<DeliveryNoteModel> _notes = [];

  @override
  void initState() {
    super.initState();
    widget.api.dataRevision.addListener(_onRev);
    _load();
  }

  @override
  void dispose() {
    widget.api.dataRevision.removeListener(_onRev);
    super.dispose();
  }

  void _onRev() {
    if (mounted) _load();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.api.listDeliveryNotes(
        direction: _directionFilter,
        forceRefresh: forceRefresh,
      );
      if (mounted) setState(() => _notes = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat daftar Surat Jalan.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sharePdf(DeliveryNoteModel dn) async {
    try {
      final bytes =
          await widget.api.downloadBytes('/api/delivery-notes/${dn.id}/pdf');
      final dir = await getTemporaryDirectory();
      final safeName = dn.sjNo.replaceAll(RegExp(r'[/\\]'), '-');
      final file = File('${dir.path}/$safeName.pdf');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Surat Jalan ${dn.sjNo}',
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  String _dirLabel(String d) {
    return switch (d) {
      'INBOUND' => 'SJ Masuk',
      'OUTBOUND_REGULER' => 'SJ Keluar Reguler',
      'OUTBOUND_REPLACEMENT' => 'SJ Replacement',
      _ => d,
    };
  }

  Color _dirColor(String d) {
    return switch (d) {
      'INBOUND' => AppColors.emerald,
      'OUTBOUND_REPLACEMENT' => AppColors.danger,
      _ => AppColors.amber,
    };
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.user.role;
    final canInbound = role == 'qc_operator' || role == 'leader';
    final canOutbound = role == 'qa_admin' || role == 'leader';

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.emerald,
          onRefresh: () => _load(forceRefresh: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 114),
            children: [
              const Text(
                'Surat Jalan',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Catat penerimaan barang masuk & terbitkan Surat Jalan keluar',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),

              // Kartu Aksi Besar & Nyaman Disentuh
              Row(
                children: [
                  if (canInbound)
                    Expanded(
                      child: SoftCard(
                        padding: const EdgeInsets.all(14),
                        radius: 18,
                        color: AppColors.emeraldSoft,
                        onTap: () => showCreateInboundSjSheet(
                          context,
                          api: widget.api,
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.move_to_inbox_rounded,
                              color: AppColors.emerald,
                              size: 24,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '+ SJ Masuk',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: AppColors.emerald,
                                    ),
                                  ),
                                  Text(
                                    'Tambah BEFORE',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (canInbound && canOutbound) const SizedBox(width: 10),
                  if (canOutbound)
                    Expanded(
                      child: SoftCard(
                        padding: const EdgeInsets.all(14),
                        radius: 18,
                        color: AppColors.amberSoft,
                        onTap: () => showCreateOutboundSjSheet(
                          context,
                          api: widget.api,
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.local_shipping_rounded,
                              color: AppColors.amber,
                              size: 24,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '+ SJ Keluar',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: AppColors.amber,
                                    ),
                                  ),
                                  Text(
                                    'Potong AFTER CEK',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),

              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final opt in const [
                      (null, 'Semua'),
                      ('INBOUND', 'SJ Masuk'),
                      ('OUTBOUND_REGULER', 'Reguler'),
                      ('OUTBOUND_REPLACEMENT', 'Replacement'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(opt.$2),
                          selected: _directionFilter == opt.$1,
                          selectedColor: AppColors.emeraldSoft,
                          onSelected: (_) {
                            setState(() => _directionFilter = opt.$1);
                            _load();
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (_loading && _notes.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.emerald),
                  ),
                )
              else if (_error != null)
                SoftCard(
                  padding: const EdgeInsets.all(16),
                  child: Text(_error!, textAlign: TextAlign.center),
                )
              else if (_notes.isEmpty)
                const SoftCard(
                  padding: EdgeInsets.all(22),
                  radius: 20,
                  child: Text(
                    'Belum ada Surat Jalan tercatat.\nKetuk kartu + SJ Masuk atau + SJ Keluar di atas.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted, height: 1.45),
                  ),
                )
              else
                ..._notes.map(
                  (dn) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      padding: const EdgeInsets.all(15),
                      radius: 20,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _dirColor(dn.direction).withAlpha(28),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  _dirLabel(dn.direction),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: _dirColor(dn.direction),
                                  ),
                                ),
                              ),
                              const Spacer(),
                              Text(
                                dn.sjDate,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            dn.sjNo,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15.5,
                              color: AppColors.textDark,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${dn.counterpartyName}${dn.vehicleNo != null ? ' • ${dn.vehicleNo}' : ''}${dn.driverName != null ? ' (${dn.driverName})' : ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child:
                                Divider(height: 1, color: AppColors.borderSoft),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${dn.itemCount} item • ${dn.totalPcs} pcs (${dn.totalBox.toStringAsFixed(1)} box)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12.5,
                                ),
                              ),
                              if (dn.direction != 'INBOUND')
                                FilledButton.tonalIcon(
                                  onPressed: () => _sharePdf(dn),
                                  icon: const Icon(
                                    Icons.picture_as_pdf_rounded,
                                    size: 16,
                                  ),
                                  label: const Text('PDF SJ'),
                                ),
                            ],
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
    );
  }
}

/// Modal Registrasi Surat Jalan Masuk (`INBOUND` — DOC-04) — 100% Card Picker.
Future<void> showCreateInboundSjSheet(
  BuildContext context, {
  required ApiClient api,
}) async {
  List<FgPartModel> parts = [];
  try {
    parts = await api.listFgParts(isActive: true);
  } catch (_) {}
  if (!context.mounted) return;
  if (parts.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Master Part FG masih kosong.')),
    );
    return;
  }

  final sjNoCtrl = TextEditingController();
  final palletCtrl = TextEditingController(text: '0');
  final qtyCtrl = TextEditingController(text: '${parts.first.lotSize}');
  final origQtyCtrl = TextEditingController();
  final revReasonCtrl = TextEditingController();
  FgPartModel selectedPart = parts.first;
  bool hasRevision = false;
  PreparedEvidencePhoto? photo;
  final photoService = PhotoService();
  bool submitting = false;
  final idempotencyKey = const Uuid().v4();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          16,
          18,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderSoft,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Catat Surat Jalan Masuk (INBOUND)',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: sjNoCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'No. Surat Jalan (cth: 078/PRO/DMIA/DEC/2026)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              PartSelectionCard(
                label: 'Part FG Masuk (→ Saldo BEFORE)',
                code: selectedPart.internalCode,
                partName: selectedPart.partName,
                partNo: selectedPart.partNo,
                badgeText: 'Lot ${selectedPart.lotSize} pcs/box',
                onTap: () async {
                  final picked = await pickMasterPartCard(
                    ctx,
                    title: 'Pilih Part FG Masuk',
                    items: parts,
                    selectedPartId: selectedPart.id,
                  );
                  if (picked != null) {
                    setS(() {
                      selectedPart = picked;
                      qtyCtrl.text = '${picked.lotSize}';
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Qty Fisik Masuk (Pcs)',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: palletCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Total Palet',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Ada coretan revisi salah ketik pada SJ fisik?',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                value: hasRevision,
                onChanged: (v) => setS(() => hasRevision = v),
              ),
              if (hasRevision) ...[
                TextField(
                  controller: origQtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Qty Awal di Kertas SJ (Sebelum Dicoret)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: revReasonCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Alasan Revisi (cth: Salah ketik admin)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final p = await photoService.pickAndCompress(
                      source: ImageSource.camera,
                    );
                    if (p != null) setS(() => photo = p);
                  },
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: Text(
                    photo == null
                        ? 'Foto SJ Fisik (Wajib untuk Revisi)'
                        : 'Foto SJ siap (${photo!.sizeKb} KB)',
                  ),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton(
                onPressed: submitting
                    ? null
                    : () async {
                        final sjNo = sjNoCtrl.text.trim();
                        final qty = int.tryParse(qtyCtrl.text) ?? 0;
                        if (sjNo.length < 3 || qty <= 0) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Nomor SJ dan Qty Pcs wajib diisi benar.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (hasRevision && photo == null) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Foto dokumen SJ fisik wajib dilampirkan untuk revisi.',
                              ),
                            ),
                          );
                          return;
                        }
                        setS(() => submitting = true);
                        try {
                          String? photoPath;
                          if (photo != null) {
                            photoPath = await photoService.uploadV2Photo(
                              api: api,
                              category: 'sj-revision',
                              photo: photo!,
                            );
                          }
                          await api.postMutation(
                            '/api/delivery-notes/inbound',
                            {
                              'sj_no': sjNo,
                              'total_pallet':
                                  int.tryParse(palletCtrl.text) ?? 0,
                              if (photoPath != null)
                                'attachment_photo': photoPath,
                              if (revReasonCtrl.text.trim().isNotEmpty)
                                'revision_note': revReasonCtrl.text.trim(),
                              'items': [
                                {
                                  'part_id': selectedPart.id,
                                  'qty_pcs': qty,
                                  if (hasRevision &&
                                      int.tryParse(origQtyCtrl.text) != null)
                                    'original_qty_pcs':
                                        int.parse(origQtyCtrl.text),
                                  if (hasRevision &&
                                      revReasonCtrl.text.trim().isNotEmpty)
                                    'revision_reason':
                                        revReasonCtrl.text.trim(),
                                }
                              ],
                            },
                            idempotencyKey: idempotencyKey,
                          );
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'SJ Masuk tercatat & saldo BEFORE bertambah.',
                                ),
                              ),
                            );
                          }
                        } on ApiException catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text(e.message)),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setS(() => submitting = false);
                        }
                      },
                child: Text(submitting ? 'Menyimpan...' : 'Simpan SJ Masuk'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Modal Penerbitan Surat Jalan Keluar (`OUTBOUND_REGULER` / `OUTBOUND_REPLACEMENT`) — 100% Card Picker.
Future<void> showCreateOutboundSjSheet(
  BuildContext context, {
  required ApiClient api,
}) async {
  List<DailyPartStockModel> readyParts = [];
  try {
    final daily = await api.getDailyStock();
    readyParts = daily.rows.where((r) => r.afterCekPcs > 0).toList();
  } catch (_) {}
  if (!context.mounted) return;
  if (readyParts.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Belum ada saldo AFTER CEK yang siap dikirim.'),
      ),
    );
    return;
  }

  String direction = 'OUTBOUND_REGULER';
  DailyPartStockModel selectedPart = readyParts.first;
  final qtyCtrl = TextEditingController(text: '${selectedPart.afterCekPcs}');
  final vehicleCtrl = TextEditingController(text: 'B 9851 FFX');
  final driverCtrl = TextEditingController(text: 'ADAM');
  final palletCtrl = TextEditingController(text: '0');
  bool submitting = false;
  final idempotencyKey = const Uuid().v4();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          16,
          18,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderSoft,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Terbitkan Surat Jalan Keluar',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Reguler (SJ/TRI)')),
                      selected: direction == 'OUTBOUND_REGULER',
                      selectedColor: AppColors.emeraldSoft,
                      onSelected: (_) =>
                          setS(() => direction = 'OUTBOUND_REGULER'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Replacement')),
                      selected: direction == 'OUTBOUND_REPLACEMENT',
                      selectedColor: AppColors.dangerSoft,
                      onSelected: (_) =>
                          setS(() => direction = 'OUTBOUND_REPLACEMENT'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              PartSelectionCard(
                label: 'Part FG Dikirim (Potong AFTER CEK)',
                code: selectedPart.internalCode,
                partName: selectedPart.partName,
                partNo: selectedPart.partNo,
                badgeText: 'Ready: ${selectedPart.afterCekPcs} pcs',
                badgeColor: AppColors.amber,
                badgeBg: AppColors.amberSoft,
                onTap: () async {
                  final picked = await pickStockPartCard(
                    ctx,
                    title: 'Pilih Part Siap Kirim (AFTER CEK)',
                    items: readyParts,
                    selectedPartId: selectedPart.partId,
                    badgeBuilder: (p) => '${p.afterCekPcs} pcs',
                  );
                  if (picked != null) {
                    setS(() {
                      selectedPart = picked;
                      qtyCtrl.text = '${picked.afterCekPcs}';
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: qtyCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText:
                            'Qty Kirim (maks ${selectedPart.afterCekPcs})',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: palletCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Palet',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: vehicleCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'No. Kendaraan',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: driverCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Driver',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: submitting
                    ? null
                    : () async {
                        final qty = int.tryParse(qtyCtrl.text) ?? 0;
                        if (qty <= 0 || qty > selectedPart.afterCekPcs) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Qty kirim melebihi saldo AFTER CEK yang tersedia.',
                              ),
                            ),
                          );
                          return;
                        }
                        setS(() => submitting = true);
                        try {
                          final res = await api.postMutation(
                            '/api/delivery-notes/outbound',
                            {
                              'direction': direction,
                              'vehicle_no': vehicleCtrl.text.trim(),
                              'driver_name': driverCtrl.text.trim(),
                              'total_pallet':
                                  int.tryParse(palletCtrl.text) ?? 0,
                              'items': [
                                {
                                  'part_id': selectedPart.partId,
                                  'qty_pcs': qty,
                                }
                              ],
                            },
                            idempotencyKey: idempotencyKey,
                          );
                          final pdfUrl = res['pdf_url'] as String?;
                          final sjNo = (res['sj_no'] as String?) ?? 'SJ';
                          if (pdfUrl != null) {
                            final bytes = await api.downloadBytes(pdfUrl);
                            final dir = await getTemporaryDirectory();
                            final safe = sjNo.replaceAll(RegExp(r'[/\\]'), '-');
                            final file = File('${dir.path}/$safe.pdf');
                            await file.writeAsBytes(bytes, flush: true);
                            await Share.shareXFiles(
                              [XFile(file.path)],
                              text: 'Surat Jalan $sjNo',
                            );
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                        } on ApiException catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text(e.message)),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setS(() => submitting = false);
                        }
                      },
                icon: const Icon(Icons.picture_as_pdf_rounded),
                label: Text(
                  submitting ? 'Menerbitkan...' : 'Terbitkan & Cetak PDF SJ',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
