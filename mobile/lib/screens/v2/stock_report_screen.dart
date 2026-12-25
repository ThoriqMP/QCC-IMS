import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../models/models.dart';
import '../../models/v2_models.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import 'part_stock_detail_screen.dart';

/// Halaman "Lihat Laporan" — Visualisasi data stok harian (DOC-01),
/// pemilih Hari/Tanggal/Shift, grafik distribusi 5 bucket, kesiapan 3 hari,
/// Pareto Defect NG, pratinjau tabel DOC-01, dan tombol Export Excel (.xlsx).
class StockReportScreen extends StatefulWidget {
  const StockReportScreen({
    super.key,
    required this.api,
    required this.user,
  });

  final ApiClient api;
  final UserModel user;

  @override
  State<StockReportScreen> createState() => _StockReportScreenState();
}

class _StockReportScreenState extends State<StockReportScreen> {
  DateTime _reportDate = DateTime.now();
  int _shift = 1;

  bool _loading = true;
  bool _exporting = false;
  String? _error;

  StockSummaryModel? _summary;
  List<DailyPartStockModel> _rows = [];
  double _defectRatePct = 0;
  List<Map<String, dynamic>> _paretoDefects = [];
  int _partsWithPending = 0;
  int _partsWithHatsu = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.api.getDailyStock(forceRefresh: forceRefresh),
        widget.api.getStockDashboard(forceRefresh: forceRefresh),
      ]);
      final daily = results[0] as ({
        StockSummaryModel summary,
        List<DailyPartStockModel> rows
      });
      final dash = results[1] as Map<String, dynamic>;
      final dashSum = (dash['summary'] as Map<String, dynamic>?) ?? {};
      final pareto = ((dash['pareto_defects'] as List<dynamic>?) ?? [])
          .cast<Map<String, dynamic>>();

      if (!mounted) return;
      setState(() {
        _summary = daily.summary;
        _rows = daily.rows;
        _defectRatePct = (dashSum['defect_rate_pct'] as num?)?.toDouble() ?? 0;
        _partsWithPending = (dashSum['parts_with_pending'] as num?)?.toInt() ??
            daily.rows.where((r) => r.pendingPcs > 0).length;
        _partsWithHatsu = (dashSum['parts_with_hatsu'] as num?)?.toInt() ??
            daily.rows.where((r) => r.hatsuPcs > 0).length;
        _paretoDefects = pareto;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _reportDate,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 2),
    );
    if (picked != null && mounted) {
      setState(() => _reportDate = picked);
    }
  }

  Future<void> _exportExcel() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final iso = _isoDate(_reportDate);
      final bytes = await widget.api.downloadBytes(
        '/api/stock/export?date=$iso&shift=$_shift',
      );
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/DATA-STOCK-HARIAN-TRI-KARYA-$iso-SHIFT-$_shift.xlsx',
      );
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path)],
        text:
            'DATA STOCK HARIAN TRI KARYA — ${_hariId(_reportDate)}, ${_reportDate.day} ${_bulanDoc01(_reportDate)} (Shift $_shift)',
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLeader = widget.user.role == 'leader';
    final s = _summary;

    final topDeficit = [..._rows]
      ..sort((a, b) => a.balanceReady3dPcs.compareTo(b.balanceReady3dPcs));
    final deficitTop5 =
        topDeficit.where((r) => r.balanceReady3dPcs < 0).take(5).toList();

    final surplusReadyCount =
        _rows.where((r) => r.balanceReady3dPcs >= 0).length;
    final deficitReadyCount =
        _rows.where((r) => r.balanceReady3dPcs < 0).length;
    final surplusPipeCount =
        _rows.where((r) => r.balancePipeline3dPcs >= 0).length;
    final deficitPipeCount =
        _rows.where((r) => r.balancePipeline3dPcs < 0).length;

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('Lihat Laporan Stok'),
        actions: [
          IconButton(
            tooltip: 'Muat ulang',
            onPressed: () => _load(forceRefresh: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.emerald,
        onRefresh: () => _load(forceRefresh: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
          children: [
            // 1. Kartu Header Dokumen DOC-01 (HARI / TANGGAL / BULAN / SHIFT)
            SoftCard(
              padding: const EdgeInsets.all(16),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppColors.emeraldSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.assessment_rounded,
                          color: AppColors.emerald,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'DATA STOCK HARIAN TRI KARYA',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                                color: AppColors.textDark,
                              ),
                            ),
                            Text(
                              'Format laporan DOC-01 • Pilih tanggal & shift',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Grid Info HARI | TANGGAL | BULAN (Tappable Date Picker)
                  InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: _pickDate,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.bg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.borderSoft),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _MetaLine('HARI', _hariId(_reportDate)),
                                const SizedBox(height: 3),
                                _MetaLine('TANGGAL', '${_reportDate.day}'),
                                const SizedBox(height: 3),
                                _MetaLine('BULAN', _bulanDoc01(_reportDate)),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.card,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: AppColors.borderSoft),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.edit_calendar_rounded,
                                  size: 16,
                                  color: AppColors.emerald,
                                ),
                                SizedBox(width: 5),
                                Text(
                                  'Ubah',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.emerald,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Pemilih Shift (Card Chips — Zero Dropdown)
                  Row(
                    children: [
                      const Text(
                        'SHIFT :',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 10),
                      for (final sh in [1, 2, 3]) ...[
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => setState(() => _shift = sh),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _shift == sh
                                    ? AppColors.emerald
                                    : AppColors.bg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: _shift == sh
                                      ? AppColors.emerald
                                      : AppColors.borderSoft,
                                ),
                              ),
                              child: Text(
                                'Shift $sh',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: _shift == sh
                                      ? Colors.white
                                      : AppColors.textDark,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (sh < 3) const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            if (_loading && s == null)
              const Padding(
                padding: EdgeInsets.all(36),
                child: Center(
                  child: CircularProgressIndicator(color: AppColors.emerald),
                ),
              )
            else if (_error != null)
              SoftCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () => _load(forceRefresh: true),
                      child: const Text('Coba Lagi'),
                    ),
                  ],
                ),
              )
            else if (s != null) ...[
              // 2. Hero KPI Ringkasan Stok
              SoftCard(
                padding: const EdgeInsets.all(16),
                radius: 22,
                color: AppColors.emerald,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'GRAND TOTAL STOK',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            '${s.totalParts} Part Aktif',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          _fmtInt(s.grandTotalPcs),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Pcs',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${s.totalBox.toStringAsFixed(0)} Box',
                          style: const TextStyle(
                            color: AppColors.lime,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _HeroMiniMetric(
                          'Defect Rate',
                          '${_defectRatePct.toStringAsFixed(1)}%',
                        ),
                        const SizedBox(width: 8),
                        _HeroMiniMetric(
                          'Part PENDING',
                          '$_partsWithPending part',
                        ),
                        const SizedBox(width: 8),
                        _HeroMiniMetric(
                          'Part HATSU',
                          '$_partsWithHatsu part',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 3. Visualisasi Distribusi 5 Bucket Stok
              SoftCard(
                padding: const EdgeInsets.all(16),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Visualisasi Distribusi 5 Status Stok',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Proporsi keseluruhan ${_fmtInt(s.grandTotalPcs)} pcs di area QC/QA',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    _StackedBucketBar(summary: s),
                    const SizedBox(height: 12),
                    _BucketBarRow(
                      label: 'BEFORE (Menunggu Cek)',
                      pcs: s.beforePcs,
                      total: s.grandTotalPcs,
                      color: AppColors.moss,
                    ),
                    _BucketBarRow(
                      label: 'AFTER CEK (Siap Kirim)',
                      pcs: s.afterCekPcs,
                      total: s.grandTotalPcs,
                      color: AppColors.lime,
                    ),
                    _BucketBarRow(
                      label: 'PENDING (Holding 100%)',
                      pcs: s.pendingPcs,
                      total: s.grandTotalPcs,
                      color: AppColors.amber,
                    ),
                    _BucketBarRow(
                      label: 'NG (Reject)',
                      pcs: s.ngPcs,
                      total: s.grandTotalPcs,
                      color: AppColors.danger,
                    ),
                    _BucketBarRow(
                      label: 'HATSU (Belum Standar)',
                      pcs: s.hatsuPcs,
                      total: s.grandTotalPcs,
                      color: AppColors.emerald,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 4. Visualisasi Kesiapan Target 3 Hari (Ready vs Pipeline)
              SoftCard(
                padding: const EdgeInsets.all(16),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Kesiapan Target Stok 3 Hari',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _ReadinessCard(
                            title: 'Ready Kirim (AFTER CEK)',
                            surplus: surplusReadyCount,
                            deficit: deficitReadyCount,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ReadinessCard(
                            title: 'Pipeline (BEFORE+AFTER)',
                            surplus: surplusPipeCount,
                            deficit: deficitPipeCount,
                          ),
                        ),
                      ],
                    ),
                    if (deficitTop5.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      const Text(
                        'Top 5 Part Defisit Siap Kirim (Ketuk untuk detail)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...deficitTop5.map((p) {
                        final ratio = p.target3dQty > 0
                            ? (p.afterCekPcs / p.target3dQty).clamp(0.0, 1.0)
                            : 0.0;
                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => PartStockDetailScreen(
                                api: widget.api,
                                user: widget.user,
                                initialPart: p,
                                allStockRows: _rows,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${p.internalCode ?? '-'} • ${p.partName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${_fmtInt(p.balanceReady3dPcs)} pcs',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        color: AppColors.danger,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: ratio,
                                    minHeight: 7,
                                    backgroundColor: AppColors.dangerSoft,
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(
                                      AppColors.emerald,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 5. Visualisasi Pareto Defect NG
              SoftCard(
                padding: const EdgeInsets.all(16),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pareto Kategori Defect (NG)',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (_paretoDefects.isEmpty)
                      const Text(
                        'Belum ada pencatatan defect NG.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      )
                    else
                      ..._buildParetoBars(),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 6. Pratinjau Tabel Format DOC-01 (Geser Horizontal)
              SoftCard(
                padding: const EdgeInsets.all(14),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Pratinjau Tabel DOC-01',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textDark,
                          ),
                        ),
                        Text(
                          'Geser kanan →',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.emerald.withAlpha(200),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: _Doc01PreviewTable(rows: _rows, summary: s),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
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
          child: isLeader
              ? FilledButton.icon(
                  onPressed: _exporting ? null : _exportExcel,
                  icon: Icon(
                    _exporting
                        ? Icons.hourglass_top_rounded
                        : Icons.table_view_rounded,
                  ),
                  label: Text(
                    _exporting
                        ? 'Menyiapkan Excel DOC-01...'
                        : 'Export Excel (.xlsx) • Shift $_shift',
                  ),
                )
              : const Text(
                  'Ekspor file Excel (.xlsx) hanya tersedia untuk role Leader QC/QA.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
        ),
      ),
    );
  }

  List<Widget> _buildParetoBars() {
    final totalNg = _paretoDefects.fold<int>(
      0,
      (sum, e) => sum + ((e['total_ng_pcs'] as num?)?.toInt() ?? 0),
    );
    return _paretoDefects.map((e) {
      final name = (e['defect_name'] as String?) ?? 'Lainnya';
      final pcs = (e['total_ng_pcs'] as num?)?.toInt() ?? 0;
      final cases = (e['count_cases'] as num?)?.toInt() ?? 0;
      final frac = totalNg > 0 ? (pcs / totalNg).clamp(0.0, 1.0) : 0.0;
      return Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                Text(
                  '${_fmtInt(pcs)} pcs ($cases kasus • ${(frac * 100).toStringAsFixed(0)}%)',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.danger,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: frac,
                minHeight: 7,
                backgroundColor: AppColors.dangerSoft,
                valueColor:
                    const AlwaysStoppedAnimation<Color>(AppColors.danger),
              ),
            ),
          ],
        ),
      );
    }).toList();
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
            ),
          ),
        ),
        Text(
          ': $value',
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: AppColors.textDark,
          ),
        ),
      ],
    );
  }
}

class _HeroMiniMetric extends StatelessWidget {
  const _HeroMiniMetric(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(28),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StackedBucketBar extends StatelessWidget {
  const _StackedBucketBar({required this.summary});

  final StockSummaryModel summary;

  @override
  Widget build(BuildContext context) {
    final total = summary.grandTotalPcs;
    if (total <= 0) {
      return Container(
        height: 14,
        decoration: BoxDecoration(
          color: AppColors.borderSoft,
          borderRadius: BorderRadius.circular(8),
        ),
      );
    }
    final segments = [
      (summary.beforePcs, AppColors.moss),
      (summary.afterCekPcs, AppColors.lime),
      (summary.pendingPcs, AppColors.amber),
      (summary.ngPcs, AppColors.danger),
      (summary.hatsuPcs, AppColors.emerald),
    ].where((e) => e.$1 > 0).toList();

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 16,
        child: Row(
          children: segments
              .map(
                (seg) => Expanded(
                  flex: seg.$1,
                  child: Container(color: seg.$2),
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _BucketBarRow extends StatelessWidget {
  const _BucketBarRow({
    required this.label,
    required this.pcs,
    required this.total,
    required this.color,
  });

  final String label;
  final int pcs;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final pct = total > 0 ? (pcs / total * 100) : 0.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textDark,
              ),
            ),
          ),
          Text(
            '${_fmtInt(pcs)} pcs',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 44,
            child: Text(
              '${pct.toStringAsFixed(1)}%',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadinessCard extends StatelessWidget {
  const _ReadinessCard({
    required this.title,
    required this.surplus,
    required this.deficit,
  });

  final String title;
  final int surplus;
  final int deficit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                '$surplus OK',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                  color: AppColors.emerald,
                ),
              ),
              const Text(' • '),
              Text(
                '$deficit Defisit',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w900,
                  color: AppColors.danger,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Doc01PreviewTable extends StatelessWidget {
  const _Doc01PreviewTable({required this.rows, required this.summary});

  final List<DailyPartStockModel> rows;
  final StockSummaryModel summary;

  @override
  Widget build(BuildContext context) {
    const headerGreen = Color(0xFF92D050);
    const beforeBoxBg = Color(0xFFC6E0B4);
    const afterBoxBg = Color(0xFFFFD966);
    const yellowBg = Color(0xFFFFFF99);

    return Table(
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      border: TableBorder.all(color: const Color(0xFFCCCCCC), width: 0.7),
      columnWidths: const {
        0: FixedColumnWidth(36), // NO
        1: FixedColumnWidth(46), // CODE
        2: FixedColumnWidth(138), // PART NAME
        3: FixedColumnWidth(42), // Lot
        4: FixedColumnWidth(58), // BEFORE pcs
        5: FixedColumnWidth(42), // BEFORE box
        6: FixedColumnWidth(58), // AFTER pcs
        7: FixedColumnWidth(42), // AFTER box
        8: FixedColumnWidth(62), // TOTAL
        9: FixedColumnWidth(48), // Qty Box
        10: FixedColumnWidth(52), // PENDING
        11: FixedColumnWidth(48), // NG
        12: FixedColumnWidth(50), // HATSU
        13: FixedColumnWidth(66), // SUB TOTAL
        14: FixedColumnWidth(62), // Target 3H
        15: FixedColumnWidth(68), // Balance 3H
      },
      children: [
        TableRow(
          children: [
            _tCell('NO', bold: true, center: true),
            _tCell('CODE', bold: true, center: true),
            _tCell('PART NAME', bold: true, center: true),
            _tCell('Lot', bold: true, center: true),
            _tCell('BEFORE', bold: true, center: true, bg: headerGreen),
            _tCell('Box', bold: true, center: true, bg: headerGreen),
            _tCell('AFTER', bold: true, center: true, bg: headerGreen),
            _tCell('Box', bold: true, center: true, bg: headerGreen),
            _tCell('TOTAL', bold: true, center: true),
            _tCell('Box', bold: true, center: true),
            _tCell('PND', bold: true, center: true, bg: yellowBg),
            _tCell('NG', bold: true, center: true, bg: yellowBg),
            _tCell('HATSU', bold: true, center: true, bg: yellowBg),
            _tCell('SUB TOT', bold: true, center: true, bg: headerGreen),
            _tCell('Tgt 3H', bold: true, center: true),
            _tCell('Bal 3H', bold: true, center: true),
          ],
        ),
        ...rows.map((r) {
          final neg = r.balancePipeline3dPcs < 0;
          return TableRow(
            children: [
              _tCell('${r.sortOrder}', center: true),
              _tCell(r.internalCode ?? '-', center: true),
              _tCell(r.partName),
              _tCell('${r.lotSize}', center: true),
              _tCell(_fmtInt(r.beforePcs), right: true),
              _tCell(
                r.beforeBox.toStringAsFixed(0),
                right: true,
                bg: beforeBoxBg,
              ),
              _tCell(_fmtInt(r.afterCekPcs), right: true),
              _tCell(
                r.afterCekBox.toStringAsFixed(0),
                right: true,
                bg: afterBoxBg,
              ),
              _tCell(_fmtInt(r.totalPcs), right: true),
              _tCell(r.qtyBoxOtomatis.toStringAsFixed(0), right: true),
              _tCell(
                r.pendingPcs > 0 ? _fmtInt(r.pendingPcs) : '',
                right: true,
                bg: yellowBg,
              ),
              _tCell(_fmtInt(r.ngPcs), right: true, bg: yellowBg),
              _tCell(_fmtInt(r.hatsuPcs), right: true, bg: yellowBg),
              _tCell(_fmtInt(r.subTotalAllPcs), right: true),
              _tCell(_fmtInt(r.target3dQty), right: true),
              _tCell(
                _fmtInt(r.balancePipeline3dPcs),
                right: true,
                color: neg ? const Color(0xFFC00000) : AppColors.textDark,
              ),
            ],
          );
        }),
        // Baris SUMMARY
        TableRow(
          decoration: const BoxDecoration(color: Color(0xFFF3F4F6)),
          children: [
            _tCell(''),
            _tCell(''),
            _tCell('SUMMARY', bold: true),
            _tCell(''),
            _tCell(_fmtInt(summary.beforePcs), bold: true, right: true),
            _tCell(''),
            _tCell(_fmtInt(summary.afterCekPcs), bold: true, right: true),
            _tCell(''),
            _tCell(_fmtInt(summary.totalPcs), bold: true, right: true),
            _tCell(summary.totalBox.toStringAsFixed(0),
                bold: true, right: true),
            _tCell(_fmtInt(summary.pendingPcs), bold: true, right: true),
            _tCell(_fmtInt(summary.ngPcs), bold: true, right: true),
            _tCell(_fmtInt(summary.hatsuPcs), bold: true, right: true),
            _tCell(_fmtInt(summary.grandTotalPcs), bold: true, right: true),
            _tCell(''),
            _tCell(''),
          ],
        ),
        // Baris GRAND TOTAL (Hitam teks putih sesuai DOC-01)
        TableRow(
          decoration: const BoxDecoration(color: Colors.black),
          children: [
            _tCell(''),
            _tCell(''),
            _tCell('GRAND TOTAL', bold: true, color: Colors.white),
            _tCell(''),
            _tCell(''),
            _tCell(''),
            _tCell(''),
            _tCell(''),
            _tCell('Pcs', bold: true, center: true, color: Colors.white),
            _tCell(''),
            _tCell(''),
            _tCell(''),
            _tCell(''),
            _tCell(
              _fmtInt(summary.grandTotalPcs),
              bold: true,
              right: true,
              color: Colors.white,
            ),
            _tCell(''),
            _tCell(''),
          ],
        ),
      ],
    );
  }

  Widget _tCell(
    String text, {
    bool bold = false,
    bool center = false,
    bool right = false,
    Color? bg,
    Color? color,
  }) {
    return Container(
      color: bg,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: center
            ? TextAlign.center
            : right
                ? TextAlign.right
                : TextAlign.left,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
          color: color ?? AppColors.textDark,
        ),
      ),
    );
  }
}

String _isoDate(DateTime d) {
  final y = d.year.toString().padLeft(4, '0');
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '$y-$m-$day';
}

String _hariId(DateTime d) {
  const days = [
    'SENIN',
    'SELASA',
    'RABU',
    'KAMIS',
    'JUMAT',
    'SABTU',
    'MINGGU',
  ];
  return days[d.weekday - 1];
}

String _bulanDoc01(DateTime d) {
  const months = [
    'JANUARY',
    'FEBRUARY',
    'MARCH',
    'APRIL',
    'MAY',
    'JUNE',
    'JULY',
    'AUGUST',
    'SEPTEMBER',
    'OCTOBER',
    'NOVEMBER',
    'DECEMBER',
  ];
  return '${months[d.month - 1]} ${d.year}';
}

String _fmtInt(int value) {
  final neg = value < 0;
  final s = value.abs().toString();
  final buf = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
    buf.write(s[i]);
  }
  return neg ? '-$buf' : buf.toString();
}
