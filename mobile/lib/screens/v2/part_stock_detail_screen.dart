import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../models/v2_models.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import 'qc_qa_ops_screen.dart';

/// Halaman Detail Visual untuk 1 Part FG pada Buku Stok Harian.
/// Memudahkan pengguna langsung memahami komposisi 5 bucket, kesiapan target 3 hari,
/// tanggal masuk/QC/keluar terakhir, riwayat Surat Jalan, serta kronologi stok & foto bukti.
class PartStockDetailScreen extends StatefulWidget {
  const PartStockDetailScreen({
    super.key,
    required this.api,
    required this.user,
    required this.initialPart,
    required this.allStockRows,
  });

  final ApiClient api;
  final UserModel user;
  final DailyPartStockModel initialPart;
  final List<DailyPartStockModel> allStockRows;

  @override
  State<PartStockDetailScreen> createState() => _PartStockDetailScreenState();
}

class _PartStockDetailScreenState extends State<PartStockDetailScreen> {
  late DailyPartStockModel _part;
  List<StockLedgerEntryModel> _ledger = [];
  List<PartDeliveryHistoryModel> _deliveryNotes = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _part = widget.initialPart;
    widget.api.dataRevision.addListener(_onRev);
    _load();
  }

  @override
  void dispose() {
    widget.api.dataRevision.removeListener(_onRev);
    super.dispose();
  }

  void _onRev() {
    if (mounted) _load(forceRefresh: true);
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.api.getPartStockDetail(
        widget.initialPart.partId,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _part = res.part;
        _ledger = res.ledger;
        _deliveryNotes = res.deliveryNotes;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat detail part.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _fmtDateTime(String? iso) {
    if (iso == null || iso.isEmpty) return 'Belum ada';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return iso.length >= 10 ? iso.substring(0, 10) : iso;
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
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}, $hh:$mm';
  }

  String _refLabel(String refType) {
    return switch (refType) {
      'OPENING_BALANCE' => 'Saldo Awal',
      'INBOUND_SJ' => 'SJ Masuk',
      'QC_INSPECT' => 'Inspeksi QC',
      'PENDING_DECISION' => 'Approval PENDING',
      'HATSU_DECISION' => 'Approval HATSU',
      'OUTBOUND_SJ' => 'SJ Keluar',
      'ADJUSTMENT' => 'Koreksi',
      _ => refType,
    };
  }

  Future<void> _openPhotoGallery(List<String> paths) async {
    final urls = <String>[];
    for (final p in paths) {
      try {
        urls.add(await widget.api.requestDownloadUrl(p));
      } catch (_) {}
    }
    if (!mounted || urls.isEmpty) return;

    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Foto Bukti (${urls.length})',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              SizedBox(
                height: 320,
                child: PageView.builder(
                  itemCount: urls.length,
                  itemBuilder: (_, idx) => Column(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.network(
                            urls[idx],
                            fit: BoxFit.contain,
                            loadingBuilder: (_, child, p) => p == null
                                ? child
                                : const Center(
                                    child: CircularProgressIndicator(),
                                  ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Foto ${idx + 1} dari ${urls.length}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _part;
    final role = widget.user.role;
    final grand = p.subTotalAllPcs > 0 ? p.subTotalAllPcs : 1;
    final readyRatio = p.target3dQty > 0
        ? (p.afterCekPcs / p.target3dQty).clamp(0.0, 1.0)
        : 1.0;
    final pipeRatio =
        p.target3dQty > 0 ? (p.totalPcs / p.target3dQty).clamp(0.0, 1.0) : 1.0;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text('${p.internalCode ?? '-'} • ${p.partName}'),
      ),
      body: RefreshIndicator(
        color: AppColors.emerald,
        onRefresh: () => _load(forceRefresh: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 36),
          children: [
            // 1. Hero Ringkasan Part & Visual Stacked Bar 5 Bucket
            SoftCard(
              padding: const EdgeInsets.all(18),
              radius: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.emeraldSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'CODE ${p.internalCode ?? '-'}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.emerald,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${p.qtyBoxOtomatis.toStringAsFixed(0)} Box',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    p.partName,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textDark,
                    ),
                  ),
                  Text(
                    '${p.partNo} • Lot Size ${p.lotSize} pcs/box',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Visual Stacked Bar Distribusi 5 Bucket
                  const Text(
                    'Distribusi Stok 5 Status',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      height: 16,
                      child: p.subTotalAllPcs == 0
                          ? Container(color: AppColors.bg)
                          : Row(
                              children: [
                                if (p.beforePcs > 0)
                                  Expanded(
                                    flex: p.beforePcs,
                                    child: Container(color: AppColors.textDark),
                                  ),
                                if (p.afterCekPcs > 0)
                                  Expanded(
                                    flex: p.afterCekPcs,
                                    child: Container(color: AppColors.emerald),
                                  ),
                                if (p.pendingPcs > 0)
                                  Expanded(
                                    flex: p.pendingPcs,
                                    child: Container(color: AppColors.amber),
                                  ),
                                if (p.ngPcs > 0)
                                  Expanded(
                                    flex: p.ngPcs,
                                    child: Container(color: AppColors.danger),
                                  ),
                                if (p.hatsuPcs > 0)
                                  Expanded(
                                    flex: p.hatsuPcs,
                                    child: Container(color: AppColors.lime),
                                  ),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      _LegendStat(
                          'BEFORE', p.beforePcs, grand, AppColors.textDark),
                      _LegendStat(
                          'AFTER CEK', p.afterCekPcs, grand, AppColors.emerald),
                      _LegendStat(
                          'PENDING', p.pendingPcs, grand, AppColors.amber),
                      _LegendStat('NG', p.ngPcs, grand, AppColors.danger),
                      _LegendStat('HATSU', p.hatsuPcs, grand, AppColors.lime),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 2. Visual Kesiapan Target 3 Hari (Ready vs Pipeline)
            SoftCard(
              padding: const EdgeInsets.all(16),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Kesiapan Target 3 Hari',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'Target: ${p.target3dQty} pcs',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _TargetBar(
                    title: 'Siap Kirim (AFTER CEK)',
                    currentPcs: p.afterCekPcs,
                    balancePcs: p.balanceReady3dPcs,
                    ratio: readyRatio,
                    color: p.balanceReady3dPcs < 0
                        ? AppColors.danger
                        : AppColors.emerald,
                  ),
                  const SizedBox(height: 12),
                  _TargetBar(
                    title: 'Total Pipeline (BEFORE + AFTER)',
                    currentPcs: p.totalPcs,
                    balancePcs: p.balancePipeline3dPcs,
                    ratio: pipeRatio,
                    color: p.balancePipeline3dPcs < 0
                        ? AppColors.amber
                        : AppColors.moss,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 3. Kartu Tanggal Pergerakan Masuk / QC / Keluar
            SoftCard(
              padding: const EdgeInsets.all(16),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Waktu Pergerakan Terakhir',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _DateInfoRow(
                    Icons.move_to_inbox_rounded,
                    'Barang Masuk (SJ Masuk)',
                    _fmtDateTime(p.lastInboundAt),
                    AppColors.emerald,
                  ),
                  const SizedBox(height: 8),
                  _DateInfoRow(
                    Icons.fact_check_rounded,
                    'Inspeksi QC Terakhir',
                    _fmtDateTime(p.lastQcAt),
                    AppColors.moss,
                  ),
                  const SizedBox(height: 8),
                  _DateInfoRow(
                    Icons.local_shipping_rounded,
                    'Barang Keluar (SJ Keluar)',
                    _fmtDateTime(p.lastOutboundAt),
                    AppColors.amber,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 4. Tombol Aksi Cepat Sesuai Role
            Row(
              children: [
                if ((role == 'qc_operator' || role == 'leader') &&
                    p.beforePcs > 0)
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => showQcInspectionSheet(
                        context,
                        api: widget.api,
                        stockRows: widget.allStockRows,
                        initialPart: p,
                      ),
                      icon: const Icon(Icons.fact_check_rounded, size: 18),
                      label: const Text('Inspeksi QC'),
                    ),
                  ),
                if ((role == 'qa_admin' || role == 'leader') &&
                    p.afterCekPcs > 0) ...[
                  if ((role == 'qc_operator' || role == 'leader') &&
                      p.beforePcs > 0)
                    const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => showQaLabelSheet(
                        context,
                        api: widget.api,
                        stockRows: widget.allStockRows,
                        initialPart: p,
                      ),
                      icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                      label: const Text('Label QA'),
                    ),
                  ),
                ],
              ],
            ),
            if (role == 'leader' && (p.pendingPcs > 0 || p.hatsuPcs > 0)) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => showLeaderResolveSheet(
                  context,
                  api: widget.api,
                  part: p,
                ),
                icon: const Icon(Icons.verified_user_rounded,
                    color: AppColors.amber),
                label: const Text('Approval Leader (PENDING / HATSU)'),
              ),
            ],
            const SizedBox(height: 18),

            // 5. Riwayat Surat Jalan Masuk & Keluar Part Ini
            const Text(
              'Riwayat Surat Jalan Part Ini',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            if (_loading && _deliveryNotes.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_deliveryNotes.isEmpty)
              const SoftCard(
                padding: EdgeInsets.all(14),
                child: Text(
                  'Belum ada riwayat Surat Jalan untuk part ini.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
                ),
              )
            else
              ..._deliveryNotes.map(
                (dn) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SoftCard(
                    padding: const EdgeInsets.all(13),
                    radius: 16,
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: dn.direction == 'INBOUND'
                                ? AppColors.emeraldSoft
                                : AppColors.amberSoft,
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            dn.direction == 'INBOUND'
                                ? Icons.south_west_rounded
                                : Icons.north_east_rounded,
                            size: 18,
                            color: dn.direction == 'INBOUND'
                                ? AppColors.emerald
                                : AppColors.amber,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                dn.sjNo,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                '${dn.sjDate}${dn.transporterCompany != null ? ' • ${dn.transporterCompany}' : ''}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${dn.direction == 'INBOUND' ? '+' : '-'}${dn.qtyPcs} pcs',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: dn.direction == 'INBOUND'
                                ? AppColors.emerald
                                : AppColors.amber,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 16),

            // 6. Kronologi Mutasi Stok (Ledger)
            const Text(
              'Kronologi Mutasi Stok',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            if (_error != null)
              SoftCard(padding: const EdgeInsets.all(14), child: Text(_error!))
            else
              ..._ledger.map((e) {
                final pos = e.qtyPcsDelta > 0;
                final photos = e.allPhotos;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SoftCard(
                    padding: const EdgeInsets.all(13),
                    radius: 16,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: pos
                                ? AppColors.emeraldSoft
                                : AppColors.amberSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${pos ? '+' : ''}${e.qtyPcsDelta}',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                              color: pos ? AppColors.emerald : AppColors.amber,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${_refLabel(e.refType)} • ${e.bucket}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                              if (e.catatan != null && e.catatan!.isNotEmpty)
                                Text(
                                  e.catatan!,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              Text(
                                '${e.actorName} • ${_fmtDateTime(e.createdAt)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (photos.isNotEmpty)
                          TextButton.icon(
                            onPressed: () => _openPhotoGallery(photos),
                            icon: const Icon(Icons.photo_library_rounded,
                                size: 15),
                            label: Text('${photos.length}'),
                          ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _LegendStat extends StatelessWidget {
  const _LegendStat(this.label, this.qty, this.total, this.color);

  final String label;
  final int qty;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final pct = ((qty / total) * 100).round();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          '$label: $qty ($pct%)',
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: AppColors.textDark,
          ),
        ),
      ],
    );
  }
}

class _TargetBar extends StatelessWidget {
  const _TargetBar({
    required this.title,
    required this.currentPcs,
    required this.balancePcs,
    required this.ratio,
    required this.color,
  });

  final String title;
  final int currentPcs;
  final int balancePcs;
  final double ratio;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            Text(
              '${balancePcs >= 0 ? '+' : ''}$balancePcs pcs',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 8,
            backgroundColor: AppColors.bg,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _DateInfoRow extends StatelessWidget {
  const _DateInfoRow(this.icon, this.label, this.value, this.color);

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.textDark,
          ),
        ),
      ],
    );
  }
}
