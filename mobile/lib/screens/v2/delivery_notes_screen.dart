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

String _fmtInt(int n) {
  final s = n.toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    final pos = s.length - i;
    buf.write(s[i]);
    if (pos > 1 && pos % 3 == 1) buf.write('.');
  }
  return buf.toString();
}

/// Layar Surat Jalan Masuk (`INBOUND`) & Surat Jalan Keluar (`REGULER` / `REPLACEMENT`).
/// v2.2: Input utama berbasis BOX + LOT SIZE otomatis & multi-item pada SJ Masuk dan SJ Keluar.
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
                'Input berbasis Box × Lot Size otomatis (multi-item)',
                style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),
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
                                    'Multi-item Box',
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
                            '${dn.counterpartyName}${dn.transporterCompany != null ? ' • Pengangkut: ${dn.transporterCompany}' : ''}${dn.vehicleNo != null ? ' • ${dn.vehicleNo}' : ''}${dn.driverName != null ? ' (${dn.driverName})' : ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Divider(
                              height: 1,
                              color: AppColors.borderSoft,
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${dn.itemCount} item • ${_fmtInt(dn.totalPcs)} pcs (${dn.totalBox.toStringAsFixed(1)} box)',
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

/// Membuka halaman penuh Registrasi Surat Jalan Masuk (`INBOUND` — multi-item BOX + LOT SIZE).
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
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => _InboundSjPage(api: api, parts: parts),
    ),
  );
}

class _InboundLine {
  _InboundLine({required this.part})
      : boxCtrl = TextEditingController(text: '1'),
        pcsCtrl = TextEditingController(text: '${part.lotSize}'),
        lotRefCtrl = TextEditingController(),
        origQtyCtrl = TextEditingController(),
        reasonCtrl = TextEditingController();

  FgPartModel part;
  final TextEditingController boxCtrl;
  final TextEditingController pcsCtrl;
  final TextEditingController lotRefCtrl;
  final TextEditingController origQtyCtrl;
  final TextEditingController reasonCtrl;
  bool isPartialBox = false;
  bool hasRevision = false;

  int get resolvedPcs {
    if (isPartialBox) return int.tryParse(pcsCtrl.text) ?? 0;
    return (int.tryParse(boxCtrl.text) ?? 0) * part.lotSize;
  }

  double get resolvedBox {
    if (isPartialBox) return resolvedPcs / part.lotSize;
    return (int.tryParse(boxCtrl.text) ?? 0).toDouble();
  }

  void dispose() {
    boxCtrl.dispose();
    pcsCtrl.dispose();
    lotRefCtrl.dispose();
    origQtyCtrl.dispose();
    reasonCtrl.dispose();
  }
}

class _InboundSjPage extends StatefulWidget {
  const _InboundSjPage({required this.api, required this.parts});

  final ApiClient api;
  final List<FgPartModel> parts;

  @override
  State<_InboundSjPage> createState() => _InboundSjPageState();
}

class _InboundSjPageState extends State<_InboundSjPage> {
  final _sjNoCtrl = TextEditingController();
  final _palletCtrl = TextEditingController(text: '0');
  DateTime _sjDate = DateTime.now();
  String _originType = 'REGULER_PRO';
  late List<_InboundLine> _lines;
  PreparedEvidencePhoto? _photo;
  final _photoService = PhotoService();
  bool _submitting = false;
  String? _inlineError;
  final String _idempotencyKey = const Uuid().v4();

  static const _originOptions = [
    ('REGULER_PRO', 'Reguler Progress'),
    ('CUSTOMER_RETURN', 'Return Customer'),
    ('REWORK_SORTING', 'Rework / Sortir'),
    ('OTHER', 'Lainnya'),
  ];

  @override
  void initState() {
    super.initState();
    _lines = [_InboundLine(part: widget.parts.first)];
  }

  @override
  void dispose() {
    _sjNoCtrl.dispose();
    _palletCtrl.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  Future<void> _addLine() async {
    final usedIds = _lines.map((e) => e.part.id).toSet();
    final remaining =
        widget.parts.where((p) => !usedIds.contains(p.id)).toList();
    final pool = remaining.isNotEmpty ? remaining : widget.parts;
    final picked = await pickMasterPartCard(
      context,
      title: 'Tambah Part ke SJ Masuk',
      items: pool,
      selectedPartId: pool.first.id,
    );
    if (picked != null && mounted) {
      setState(() {
        _lines.add(_InboundLine(part: picked));
        _inlineError = null;
      });
    }
  }

  Future<void> _submit() async {
    final sjNo = _sjNoCtrl.text.trim();
    if (sjNo.length < 3) {
      setState(() => _inlineError = 'Nomor Surat Jalan Masuk wajib diisi.');
      return;
    }

    bool needsPhoto = false;
    final payloadItems = <Map<String, dynamic>>[];

    for (int i = 0; i < _lines.length; i++) {
      final l = _lines[i];
      if (l.isPartialBox) {
        needsPhoto = true;
        final pcs = int.tryParse(l.pcsCtrl.text) ?? 0;
        if (pcs <= 0) {
          setState(
            () => _inlineError =
                'Item #${i + 1} (${l.part.partName}): Qty Pcs manual wajib > 0.',
          );
          return;
        }
        if (l.reasonCtrl.text.trim().length < 3) {
          setState(
            () => _inlineError =
                'Item #${i + 1} (${l.part.partName}): Alasan wajib diisi untuk box tidak penuh.',
          );
          return;
        }
        payloadItems.add({
          'part_id': l.part.id,
          'qty_pcs': pcs,
          'is_partial_box': true,
          if (l.lotRefCtrl.text.trim().isNotEmpty)
            'source_lot_ref': l.lotRefCtrl.text.trim(),
          if (l.hasRevision && int.tryParse(l.origQtyCtrl.text) != null)
            'original_qty_pcs': int.parse(l.origQtyCtrl.text),
          'revision_reason': l.reasonCtrl.text.trim(),
        });
      } else {
        final boxes = int.tryParse(l.boxCtrl.text) ?? 0;
        if (boxes <= 0) {
          setState(
            () => _inlineError =
                'Item #${i + 1} (${l.part.partName}): Jumlah Box wajib bilangan bulat > 0.',
          );
          return;
        }
        if (l.hasRevision) needsPhoto = true;
        payloadItems.add({
          'part_id': l.part.id,
          'qty_box': boxes,
          'is_partial_box': false,
          if (l.lotRefCtrl.text.trim().isNotEmpty)
            'source_lot_ref': l.lotRefCtrl.text.trim(),
          if (l.hasRevision && int.tryParse(l.origQtyCtrl.text) != null)
            'original_qty_pcs': int.parse(l.origQtyCtrl.text),
          if (l.reasonCtrl.text.trim().isNotEmpty)
            'revision_reason': l.reasonCtrl.text.trim(),
        });
      }
    }

    if (needsPhoto && _photo == null) {
      setState(
        () => _inlineError =
            'Foto dokumen SJ fisik WAJIB dilampirkan untuk box tidak penuh atau revisi salah ketik.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _inlineError = null;
    });
    try {
      String? photoPath;
      if (_photo != null) {
        photoPath = await _photoService.uploadV2Photo(
          api: widget.api,
          category: 'sj-revision',
          photo: _photo!,
        );
      }
      await widget.api.postMutation(
        '/api/delivery-notes/inbound',
        {
          'sj_no': sjNo,
          'sj_date': _formatIsoDate(_sjDate),
          'origin_type': _originType,
          'total_pallet': int.tryParse(_palletCtrl.text) ?? 0,
          if (photoPath != null) 'attachment_photo': photoPath,
          'items': payloadItems,
        },
        idempotencyKey: _idempotencyKey,
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'SJ Masuk (${_lines.length} item) tercatat & saldo BEFORE bertambah.',
          ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _inlineError = e.message);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalPcs = _lines.fold<int>(0, (s, l) => s + l.resolvedPcs);
    final totalBox = _lines.fold<double>(0, (s, l) => s + l.resolvedBox);
    final anyNeedPhoto = _lines.any((l) => l.isPartialBox || l.hasRevision);

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: const Text('Catat Surat Jalan Masuk')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                // 1. Identitas SJ & Palet
                const Text(
                  '1. Identitas Surat Jalan Masuk',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    children: [
                      TextField(
                        controller: _sjNoCtrl,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (_) => setState(() => _inlineError = null),
                        decoration: const InputDecoration(
                          labelText:
                              'No. Surat Jalan (cth: 078/PRO/DMIA/DEC/2026)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: _SjDatePickerTile(
                              label: 'Tanggal SJ Masuk',
                              date: _sjDate,
                              onPicked: (d) => setState(() => _sjDate = d),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _palletCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Total Palet',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 2. Asal Barang (Card Grid)
                const Text(
                  '2. Asal Barang Masuk',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _originOptions.map((opt) {
                    final selected = _originType == opt.$1;
                    return InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => setState(() => _originType = opt.$1),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: selected ? AppColors.emerald : AppColors.card,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected
                                ? AppColors.emerald
                                : AppColors.borderSoft,
                          ),
                        ),
                        child: Text(
                          opt.$2,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: selected ? Colors.white : AppColors.textDark,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),

                // 3. Multi-Item Daftar Part Masuk (Input Utama: Jumlah Box)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '3. Daftar Part Masuk (${_lines.length} item)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textMuted,
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _addLine,
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Tambah Part'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...List.generate(_lines.length, (idx) {
                  final line = _lines[idx];
                  final pcsPreview = line.resolvedPcs;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      padding: const EdgeInsets.all(14),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: PartSelectionCard(
                                  label: 'Item #${idx + 1}',
                                  code: line.part.internalCode,
                                  partName: line.part.partName,
                                  partNo: line.part.partNo,
                                  badgeText:
                                      'Lot Size: ${line.part.lotSize} pcs/box',
                                  onTap: () async {
                                    final picked = await pickMasterPartCard(
                                      context,
                                      title: 'Pilih Part Masuk #${idx + 1}',
                                      items: widget.parts,
                                      selectedPartId: line.part.id,
                                    );
                                    if (picked != null) {
                                      setState(() {
                                        line.part = picked;
                                        line.pcsCtrl.text = '${picked.lotSize}';
                                        _inlineError = null;
                                      });
                                    }
                                  },
                                ),
                              ),
                              if (_lines.length > 1)
                                IconButton(
                                  onPressed: () {
                                    setState(() {
                                      final removed = _lines.removeAt(idx);
                                      removed.dispose();
                                    });
                                  },
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    color: AppColors.danger,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Input Utama: Jumlah Box (atau Pcs Manual jika partial ON)
                          if (!line.isPartialBox)
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: line.boxCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) =>
                                        setState(() => _inlineError = null),
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                    ),
                                    decoration: const InputDecoration(
                                      labelText: 'Jumlah Box',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.emeraldSoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '= ${_fmtInt(pcsPreview)} pcs',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: AppColors.emerald,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else
                            TextField(
                              controller: line.pcsCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) =>
                                  setState(() => _inlineError = null),
                              decoration: InputDecoration(
                                labelText:
                                    'Qty Pcs Manual (Lot ${line.part.lotSize} pcs/box)',
                                isDense: true,
                              ),
                            ),

                          const SizedBox(height: 8),
                          TextField(
                            controller: line.lotRefCtrl,
                            decoration: const InputDecoration(
                              labelText:
                                  'Lot / Cavity Asal (Opsional, cth: #4)',
                              isDense: true,
                            ),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Box tidak penuh / input pcs manual',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            value: line.isPartialBox,
                            onChanged: (v) => setState(() {
                              line.isPartialBox = v;
                              if (v) {
                                line.pcsCtrl.text =
                                    '${(int.tryParse(line.boxCtrl.text) ?? 1) * line.part.lotSize}';
                              }
                              _inlineError = null;
                            }),
                          ),
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Ada coretan revisi salah ketik SJ fisik',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            value: line.hasRevision,
                            onChanged: (v) => setState(() {
                              line.hasRevision = v;
                              _inlineError = null;
                            }),
                          ),
                          if (line.isPartialBox || line.hasRevision) ...[
                            if (line.hasRevision) ...[
                              TextField(
                                controller: line.origQtyCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Qty Awal di Kertas SJ (Sebelum Dicoret)',
                                  isDense: true,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            TextField(
                              controller: line.reasonCtrl,
                              onChanged: (_) =>
                                  setState(() => _inlineError = null),
                              decoration: const InputDecoration(
                                labelText:
                                    'Alasan Wajib (Box tidak penuh / Salah ketik)',
                                isDense: true,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),

                // Ringkasan Total SJ Masuk
                SoftCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  radius: 14,
                  color: AppColors.emeraldSoft,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total SJ Masuk',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                          color: AppColors.emerald,
                        ),
                      ),
                      Text(
                        '${_lines.length} item • ${totalBox.toStringAsFixed(1)} Box (${_fmtInt(totalPcs)} pcs)',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                          color: AppColors.emerald,
                        ),
                      ),
                    ],
                  ),
                ),

                if (anyNeedPhoto) ...[
                  const SizedBox(height: 14),
                  SoftCard(
                    padding: const EdgeInsets.all(14),
                    radius: 18,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Foto Dokumen SJ Fisik (WAJIB untuk revisi / box tidak penuh)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.danger,
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_photo != null) ...[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.memory(
                              _photo!.bytes,
                              height: 130,
                              fit: BoxFit.cover,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                        OutlinedButton.icon(
                          onPressed: () async {
                            final p = await _photoService.pickAndCompress(
                              source: ImageSource.camera,
                            );
                            if (p != null) {
                              setState(() {
                                _photo = p;
                                _inlineError = null;
                              });
                            }
                          },
                          icon: const Icon(Icons.camera_alt_rounded),
                          label: Text(
                            _photo == null
                                ? 'Ambil Foto SJ Fisik'
                                : 'Ganti Foto SJ (${_photo!.sizeKb} KB)',
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          _SjStickyBar(
            errorMessage: _inlineError,
            label: _submitting ? 'Menyimpan...' : 'Simpan SJ Masuk',
            icon: Icons.move_to_inbox_rounded,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}

/// Membuka halaman penuh Penerbitan Surat Jalan Keluar (`REGULER` / `REPLACEMENT`).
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
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => _OutboundSjPage(api: api, readyParts: readyParts),
    ),
  );
}

class _OutboundSjPage extends StatefulWidget {
  const _OutboundSjPage({required this.api, required this.readyParts});

  final ApiClient api;
  final List<DailyPartStockModel> readyParts;

  @override
  State<_OutboundSjPage> createState() => _OutboundSjPageState();
}

class _OutboundLine {
  _OutboundLine({required this.part})
      : boxCtrl = TextEditingController(
          text: '${part.afterCekBoxInt > 0 ? part.afterCekBoxInt : 1}',
        ),
        pcsCtrl = TextEditingController(text: '${part.afterCekPcs}'),
        reasonCtrl = TextEditingController(),
        isPartialBox = part.afterCekBoxInt == 0;

  DailyPartStockModel part;
  final TextEditingController boxCtrl;
  final TextEditingController pcsCtrl;
  final TextEditingController reasonCtrl;
  bool isPartialBox;

  int get resolvedPcs {
    if (isPartialBox) return int.tryParse(pcsCtrl.text) ?? 0;
    return (int.tryParse(boxCtrl.text) ?? 0) * part.lotSize;
  }

  double get resolvedBox {
    if (isPartialBox) return resolvedPcs / part.lotSize;
    return (int.tryParse(boxCtrl.text) ?? 0).toDouble();
  }

  void dispose() {
    boxCtrl.dispose();
    pcsCtrl.dispose();
    reasonCtrl.dispose();
  }
}

class _OutboundSjPageState extends State<_OutboundSjPage> {
  String _direction = 'OUTBOUND_REGULER';
  DateTime _sjDate = DateTime.now();
  late List<_OutboundLine> _lines;
  final _transporterCtrl = TextEditingController();
  final _vehicleCtrl = TextEditingController(text: 'B 9851 FFX');
  final _driverCtrl = TextEditingController(text: 'ADAM');
  final _palletCtrl = TextEditingController(text: '0');
  bool _submitting = false;
  String? _inlineError;
  final String _idempotencyKey = const Uuid().v4();

  @override
  void initState() {
    super.initState();
    _lines = [_OutboundLine(part: widget.readyParts.first)];
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _transporterCtrl.dispose();
    _vehicleCtrl.dispose();
    _driverCtrl.dispose();
    _palletCtrl.dispose();
    super.dispose();
  }

  Future<void> _addLine() async {
    final usedIds = _lines.map((e) => e.part.partId).toSet();
    final remaining =
        widget.readyParts.where((p) => !usedIds.contains(p.partId)).toList();
    if (remaining.isEmpty) {
      setState(
        () => _inlineError = 'Semua part yang siap kirim sudah ditambahkan.',
      );
      return;
    }
    final picked = await pickStockPartCard(
      context,
      title: 'Tambah Part ke Surat Jalan Keluar',
      items: remaining,
      selectedPartId: remaining.first.partId,
      badgeBuilder: (p) => '${p.afterCekBoxInt} Box',
    );
    if (picked != null && mounted) {
      setState(() {
        _lines.add(_OutboundLine(part: picked));
        _inlineError = null;
      });
    }
  }

  Future<void> _submit() async {
    if (_transporterCtrl.text.trim().length < 2) {
      setState(
        () => _inlineError = 'Nama perusahaan pengangkut WAJIB diisi.',
      );
      return;
    }
    if (_vehicleCtrl.text.trim().length < 2 ||
        _driverCtrl.text.trim().length < 2) {
      setState(
        () => _inlineError = 'No. Kendaraan dan Nama Driver wajib diisi.',
      );
      return;
    }

    final payloadItems = <Map<String, dynamic>>[];
    for (final l in _lines) {
      if (l.isPartialBox) {
        final pcs = int.tryParse(l.pcsCtrl.text) ?? 0;
        if (pcs <= 0 || pcs > l.part.afterCekPcs) {
          setState(
            () => _inlineError =
                'Qty ${l.part.partName} harus antara 1 s.d. ${l.part.afterCekPcs} pcs.',
          );
          return;
        }
        if (l.reasonCtrl.text.trim().length < 3) {
          setState(
            () => _inlineError =
                'Alasan wajib diisi untuk box tidak penuh pada ${l.part.partName}.',
          );
          return;
        }
        payloadItems.add({
          'part_id': l.part.partId,
          'qty_pcs': pcs,
          'is_partial_box': true,
          'revision_reason': l.reasonCtrl.text.trim(),
        });
      } else {
        final boxes = int.tryParse(l.boxCtrl.text) ?? 0;
        final pcs = boxes * l.part.lotSize;
        if (boxes <= 0 || pcs > l.part.afterCekPcs) {
          setState(
            () => _inlineError =
                'Jumlah Box ${l.part.partName} harus 1 s.d. ${l.part.afterCekBoxInt} Box (Ready: ${l.part.afterCekPcs} pcs).',
          );
          return;
        }
        payloadItems.add({
          'part_id': l.part.partId,
          'qty_box': boxes,
          'is_partial_box': false,
        });
      }
    }

    setState(() {
      _submitting = true;
      _inlineError = null;
    });
    try {
      final res = await widget.api.postMutation(
        '/api/delivery-notes/outbound',
        {
          'direction': _direction,
          'sj_date': _formatIsoDate(_sjDate),
          'transporter_company': _transporterCtrl.text.trim(),
          'vehicle_no': _vehicleCtrl.text.trim(),
          'driver_name': _driverCtrl.text.trim(),
          'total_pallet': int.tryParse(_palletCtrl.text) ?? 0,
          'items': payloadItems,
        },
        idempotencyKey: _idempotencyKey,
      );
      final pdfUrl = res['pdf_url'] as String?;
      final sjNo = (res['sj_no'] as String?) ?? 'SJ';
      if (pdfUrl != null) {
        final bytes = await widget.api.downloadBytes(pdfUrl);
        final dir = await getTemporaryDirectory();
        final safe = sjNo.replaceAll(RegExp(r'[/\\]'), '-');
        final file = File('${dir.path}/$safe.pdf');
        await file.writeAsBytes(bytes, flush: true);
        await Share.shareXFiles([XFile(file.path)], text: 'Surat Jalan $sjNo');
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
    final totalPcs = _lines.fold<int>(0, (s, l) => s + l.resolvedPcs);
    final totalBox = _lines.fold<double>(0, (s, l) => s + l.resolvedBox);

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: const Text('Terbitkan Surat Jalan Keluar')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                const Text(
                  '1. Tipe Surat Jalan Keluar',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () =>
                            setState(() => _direction = 'OUTBOUND_REGULER'),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _direction == 'OUTBOUND_REGULER'
                                ? AppColors.emerald
                                : AppColors.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _direction == 'OUTBOUND_REGULER'
                                  ? AppColors.emerald
                                  : AppColors.borderSoft,
                            ),
                          ),
                          child: Text(
                            'Reguler (SJ/TRI)',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: _direction == 'OUTBOUND_REGULER'
                                  ? Colors.white
                                  : AppColors.textDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setState(
                          () => _direction = 'OUTBOUND_REPLACEMENT',
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _direction == 'OUTBOUND_REPLACEMENT'
                                ? AppColors.danger
                                : AppColors.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _direction == 'OUTBOUND_REPLACEMENT'
                                  ? AppColors.danger
                                  : AppColors.borderSoft,
                            ),
                          ),
                          child: Text(
                            'Replacement (OTHER)',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12.5,
                              color: _direction == 'OUTBOUND_REPLACEMENT'
                                  ? Colors.white
                                  : AppColors.textDark,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // 2. Multi-Item Daftar Part Dikirim (Input Utama: Jumlah Box)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '2. Daftar Part Dikirim (${_lines.length} item)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textMuted,
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _addLine,
                      icon: const Icon(Icons.add_rounded, size: 17),
                      label: const Text('Tambah Part'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...List.generate(_lines.length, (idx) {
                  final line = _lines[idx];
                  final pcsPreview = line.resolvedPcs;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      padding: const EdgeInsets.all(14),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: PartSelectionCard(
                                  label: 'Item #${idx + 1}',
                                  code: line.part.internalCode,
                                  partName: line.part.partName,
                                  partNo: line.part.partNo,
                                  badgeText:
                                      'Ready: ${line.part.afterCekBoxSummary} • Lot ${line.part.lotSize}',
                                  badgeColor: AppColors.amber,
                                  badgeBg: AppColors.amberSoft,
                                  onTap: () async {
                                    final picked = await pickStockPartCard(
                                      context,
                                      title: 'Pilih Part Item #${idx + 1}',
                                      items: widget.readyParts,
                                      selectedPartId: line.part.partId,
                                      badgeBuilder: (p) =>
                                          '${p.afterCekBoxInt} Box',
                                    );
                                    if (picked != null) {
                                      setState(() {
                                        line.part = picked;
                                        line.isPartialBox =
                                            picked.afterCekBoxInt == 0;
                                        line.boxCtrl.text =
                                            '${picked.afterCekBoxInt > 0 ? picked.afterCekBoxInt : 1}';
                                        line.pcsCtrl.text =
                                            '${picked.afterCekPcs}';
                                        _inlineError = null;
                                      });
                                    }
                                  },
                                ),
                              ),
                              if (_lines.length > 1)
                                IconButton(
                                  onPressed: () {
                                    setState(() {
                                      final removed = _lines.removeAt(idx);
                                      removed.dispose();
                                    });
                                  },
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    color: AppColors.danger,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (!line.isPartialBox)
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: line.boxCtrl,
                                    keyboardType: TextInputType.number,
                                    onChanged: (_) =>
                                        setState(() => _inlineError = null),
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                    ),
                                    decoration: InputDecoration(
                                      labelText:
                                          'Jumlah Box (maks ${line.part.afterCekBoxInt})',
                                      isDense: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 11,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.amberSoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '= ${_fmtInt(pcsPreview)} pcs',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                      color: AppColors.amber,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else ...[
                            TextField(
                              controller: line.pcsCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) =>
                                  setState(() => _inlineError = null),
                              decoration: InputDecoration(
                                labelText:
                                    'Qty Pcs Manual (maks ${line.part.afterCekPcs})',
                                isDense: true,
                              ),
                            ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: line.reasonCtrl,
                              onChanged: (_) =>
                                  setState(() => _inlineError = null),
                              decoration: const InputDecoration(
                                labelText: 'Alasan Box Tidak Penuh (Wajib)',
                                isDense: true,
                              ),
                            ),
                          ],
                          SwitchListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: const Text(
                              'Box tidak penuh / input pcs manual',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            value: line.isPartialBox,
                            onChanged: (v) => setState(() {
                              line.isPartialBox = v;
                              _inlineError = null;
                            }),
                          ),
                        ],
                      ),
                    ),
                  );
                }),

                // Ringkasan Total Muatan
                SoftCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  radius: 14,
                  color: AppColors.emeraldSoft,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total Muatan SJ',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                          color: AppColors.emerald,
                        ),
                      ),
                      Text(
                        '${_lines.length} item • ${totalBox.toStringAsFixed(1)} Box (${_fmtInt(totalPcs)} pcs)',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                          color: AppColors.emerald,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 3. Pengangkut & Kendaraan (Wajib)
                const Text(
                  '3. Perusahaan Pengangkut & Kendaraan (Wajib)',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    children: [
                      TextField(
                        controller: _transporterCtrl,
                        textCapitalization: TextCapitalization.words,
                        onChanged: (_) => setState(() => _inlineError = null),
                        decoration: const InputDecoration(
                          labelText: 'Nama Perusahaan Pengangkut (Wajib)',
                          hintText: 'cth: PT Ekspedisi / Armada Internal',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _vehicleCtrl,
                              textCapitalization: TextCapitalization.characters,
                              onChanged: (_) =>
                                  setState(() => _inlineError = null),
                              decoration: const InputDecoration(
                                labelText: 'No. Kendaraan',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _driverCtrl,
                              textCapitalization: TextCapitalization.characters,
                              onChanged: (_) =>
                                  setState(() => _inlineError = null),
                              decoration: const InputDecoration(
                                labelText: 'Driver',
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
                            flex: 3,
                            child: _SjDatePickerTile(
                              label: 'Tanggal SJ Keluar',
                              date: _sjDate,
                              onPicked: (d) => setState(() => _sjDate = d),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _palletCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Total Palet',
                                isDense: true,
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
          ),
          _SjStickyBar(
            errorMessage: _inlineError,
            label: _submitting ? 'Menerbitkan...' : 'Terbitkan & Cetak PDF SJ',
            icon: Icons.picture_as_pdf_rounded,
            onPressed: _submitting ? null : _submit,
          ),
        ],
      ),
    );
  }
}

class _SjStickyBar extends StatelessWidget {
  const _SjStickyBar({
    required this.errorMessage,
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String? errorMessage;
  final String label;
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
            if (errorMessage != null)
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
            FilledButton.icon(
              onPressed: onPressed,
              icon: Icon(icon),
              label: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatIsoDate(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

String _formatHumanDate(DateTime d) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];
  return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
}

class _SjDatePickerTile extends StatelessWidget {
  const _SjDatePickerTile({
    required this.label,
    required this.date,
    required this.onPicked,
  });

  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onPicked;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDatePicker(
          context: context,
          initialDate: date,
          firstDate: DateTime(now.year - 2),
          lastDate: DateTime(now.year + 2),
        );
        if (picked != null) onPicked(picked);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.bg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.borderSoft),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.calendar_today_rounded,
              size: 16,
              color: AppColors.emerald,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMuted,
                    ),
                  ),
                  Text(
                    _formatHumanDate(date),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textDark,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.edit_calendar_rounded,
              size: 16,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}
