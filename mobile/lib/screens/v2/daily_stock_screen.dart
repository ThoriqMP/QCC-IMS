import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../models/v2_models.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import 'qc_qa_ops_screen.dart';

/// Buku Stok Harian Real-Time (`v_daily_part_stock`) — pengganti Excel DOC-01.
/// Menampilkan 5 bucket (`BEFORE`, `AFTER_CEK`, `PENDING`, `NG`, `HATSU`),
/// `Qty Box` otomatis tanpa bug rumus, serta pemisahan Balance Ready 3H vs Pipeline 3H.
class DailyStockScreen extends StatefulWidget {
  const DailyStockScreen({
    super.key,
    required this.api,
    required this.user,
  });

  final ApiClient api;
  final UserModel user;

  @override
  State<DailyStockScreen> createState() => _DailyStockScreenState();
}

class _DailyStockScreenState extends State<DailyStockScreen> {
  final _searchCtrl = TextEditingController();
  String _filter = 'ALL'; // ALL | STOCK | PENDING | DEFICIT
  bool _loading = true;
  String? _error;
  StockSummaryModel? _summary;
  List<DailyPartStockModel> _rows = [];

  @override
  void initState() {
    super.initState();
    widget.api.dataRevision.addListener(_onRev);
    _load();
  }

  @override
  void dispose() {
    widget.api.dataRevision.removeListener(_onRev);
    _searchCtrl.dispose();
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
      final res = await widget.api.getDailyStock(
        search: _searchCtrl.text.trim(),
        onlyWithStock: _filter == 'STOCK',
        hasPending: _filter == 'PENDING',
        lowReady: _filter == 'DEFICIT',
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _summary = res.summary;
        _rows = res.rows;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat buku stok harian.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openPartAction(DailyPartStockModel part) async {
    final role = widget.user.role;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${part.internalCode ?? '-'} • ${part.partName}',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${part.partNo} (Lot ${part.lotSize} pcs/box)',
                style:
                    const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),
              if (role == 'qc_operator' || role == 'leader')
                ListTile(
                  leading: const Icon(Icons.fact_check_rounded,
                      color: AppColors.moss),
                  title: const Text('Input Inspeksi QC'),
                  subtitle:
                      Text('Saldo BEFORE tersedia: ${part.beforePcs} pcs'),
                  enabled: part.beforePcs > 0,
                  onTap: () {
                    Navigator.pop(ctx);
                    showQcInspectionSheet(
                      context,
                      api: widget.api,
                      initialPart: part,
                      stockRows: _rows,
                    );
                  },
                ),
              if (role == 'qa_admin' || role == 'leader')
                ListTile(
                  leading: const Icon(Icons.qr_code_2_rounded,
                      color: AppColors.emerald),
                  title: const Text('Terbitkan & Cetak Label QA Pass'),
                  subtitle:
                      Text('Saldo AFTER CEK tersedia: ${part.afterCekPcs} pcs'),
                  enabled: part.afterCekPcs > 0,
                  onTap: () {
                    Navigator.pop(ctx);
                    showQaLabelSheet(
                      context,
                      api: widget.api,
                      initialPart: part,
                      stockRows: _rows,
                    );
                  },
                ),
              if (role == 'leader' &&
                  (part.pendingPcs > 0 || part.hatsuPcs > 0))
                ListTile(
                  leading: const Icon(Icons.verified_user_rounded,
                      color: AppColors.amber),
                  title: const Text('Approval Leader (PENDING / HATSU)'),
                  subtitle: Text(
                    'PENDING: ${part.pendingPcs} pcs • HATSU: ${part.hatsuPcs} pcs',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    showLeaderResolveSheet(
                      context,
                      api: widget.api,
                      part: part,
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.emerald,
          onRefresh: () => _load(forceRefresh: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 112),
            children: [
              const Text(
                'Buku Stok Harian',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                ),
              ),
              Text(
                s == null
                    ? 'Memuat 37 part Finish Good...'
                    : '${s.totalParts} part • Total ${s.totalPcs} pcs (${s.totalBox.toStringAsFixed(0)} box)',
                style:
                    const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              ),
              const SizedBox(height: 12),

              // Search Bar
              Container(
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: _searchCtrl,
                  onSubmitted: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: 'Cari CODE, Part No, atau Part Name...',
                    prefixIcon: const Icon(Icons.search_rounded),
                    border: InputBorder.none,
                    suffixIcon: _searchCtrl.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchCtrl.clear();
                              _load();
                            },
                            icon: const Icon(Icons.close, size: 18),
                          )
                        : null,
                  ),
                ),
              ),
              const SizedBox(height: 10),

              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final opt in const [
                      ('ALL', 'Semua'),
                      ('STOCK', 'Ada Stok'),
                      ('PENDING', 'Ada PENDING'),
                      ('DEFICIT', 'Defisit 3H'),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(opt.$2),
                          selected: _filter == opt.$1,
                          selectedColor: AppColors.emeraldSoft,
                          onSelected: (_) {
                            setState(() => _filter = opt.$1);
                            _load();
                          },
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              if (_loading && _rows.isEmpty)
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
              else
                ..._rows.map(
                  (r) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SoftCard(
                      padding: const EdgeInsets.all(14),
                      radius: 20,
                      onTap: () => _openPartAction(r),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.emeraldSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  r.internalCode ?? '-',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.emerald,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.partName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                    Text(
                                      '${r.partNo} • Lot ${r.lotSize} • Target 3H: ${r.target3dQty}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '${r.qtyBoxOtomatis.toStringAsFixed(0)} Box',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: AppColors.textDark,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              _BucketBox('BEFORE', r.beforePcs,
                                  AppColors.textDark, AppColors.bg),
                              const SizedBox(width: 6),
                              _BucketBox('AFTER', r.afterCekPcs,
                                  AppColors.emerald, AppColors.emeraldSoft),
                              const SizedBox(width: 6),
                              _BucketBox(
                                'PND',
                                r.pendingPcs,
                                r.pendingPcs > 0
                                    ? AppColors.amber
                                    : AppColors.textMuted,
                                r.pendingPcs > 0
                                    ? AppColors.amberSoft
                                    : AppColors.bg,
                              ),
                              const SizedBox(width: 6),
                              _BucketBox(
                                'NG',
                                r.ngPcs,
                                r.ngPcs > 0
                                    ? AppColors.danger
                                    : AppColors.textMuted,
                                r.ngPcs > 0
                                    ? AppColors.dangerSoft
                                    : AppColors.bg,
                              ),
                              const SizedBox(width: 6),
                              _BucketBox(
                                'HATSU',
                                r.hatsuPcs,
                                r.hatsuPcs > 0
                                    ? AppColors.moss
                                    : AppColors.textMuted,
                                r.hatsuPcs > 0
                                    ? AppColors.limeSoft
                                    : AppColors.bg,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Ready 3H: ${r.balanceReady3dPcs >= 0 ? '+' : ''}${r.balanceReady3dPcs} pcs',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: r.balanceReady3dPcs < 0
                                      ? AppColors.danger
                                      : AppColors.emerald,
                                ),
                              ),
                              Text(
                                'Pipeline: ${r.balancePipeline3dPcs >= 0 ? '+' : ''}${r.balancePipeline3dPcs} pcs',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textMuted,
                                ),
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

class _BucketBox extends StatelessWidget {
  const _BucketBox(this.label, this.qty, this.fg, this.bg);

  final String label;
  final int qty;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w700,
                color: fg.withAlpha(190),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '$qty',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
