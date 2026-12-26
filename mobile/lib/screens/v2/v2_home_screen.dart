import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../models/v2_models.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import '../../utils/ui_helpers.dart';
import 'fg_part_management_screen.dart';
import 'notifications_screen.dart';
import 'qc_qa_ops_screen.dart';
import 'stock_report_screen.dart';

/// Beranda utama QCC-IMS v2.0 (QC Finish Good, QA Labeling & Surat Jalan).
/// Menampilkan menu cepat 3x2 sesuai role, ringkasan 5 bucket stok harian,
/// dan daftar part yang membutuhkan aksi QC / QA / Approval Leader.
class V2HomeScreen extends StatefulWidget {
  const V2HomeScreen({
    super.key,
    required this.api,
    required this.user,
    required this.onJumpToStock,
    required this.onJumpToDelivery,
    required this.onOpenCreateInbound,
    required this.onOpenCreateOutbound,
  });

  final ApiClient api;
  final UserModel user;
  final VoidCallback onJumpToStock;
  final VoidCallback onJumpToDelivery;
  final VoidCallback onOpenCreateInbound;
  final VoidCallback onOpenCreateOutbound;

  @override
  State<V2HomeScreen> createState() => _V2HomeScreenState();
}

class _V2HomeScreenState extends State<V2HomeScreen> {
  bool _loading = true;
  String? _error;
  StockSummaryModel? _summary;
  List<DailyPartStockModel> _rows = [];
  int _unreadNotifCount = 0;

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
      final res = await widget.api.getDailyStock(forceRefresh: forceRefresh);
      int unread = _unreadNotifCount;
      try {
        final notif = await widget.api.listNotifications(
          status: 'unread',
          limit: 1,
          forceRefresh: forceRefresh,
        );
        unread = notif.unreadCount;
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _summary = res.summary;
        _rows = res.rows;
        _unreadNotifCount = unread;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Gagal memuat ringkasan stok harian.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openReport() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => StockReportScreen(
          api: widget.api,
          user: widget.user,
        ),
      ),
    );
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return 'Q';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  Future<void> _openQcInspection([DailyPartStockModel? part]) async {
    await showQcInspectionSheet(
      context,
      api: widget.api,
      initialPart: part,
      stockRows: _rows,
    );
  }

  Future<void> _openQaLabel([DailyPartStockModel? part]) async {
    await showQaLabelSheet(
      context,
      api: widget.api,
      initialPart: part,
      stockRows: _rows,
    );
  }

  Future<void> _openLeaderResolve(DailyPartStockModel part) async {
    await showLeaderResolveSheet(context, api: widget.api, part: part);
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.user.role;
    final s = _summary;

    final attentionRows = _rows
        .where((r) {
          if (role == 'leader') return r.pendingPcs > 0 || r.hatsuPcs > 0;
          if (role == 'qa_admin') return r.afterCekPcs > 0;
          return r.beforePcs > 0;
        })
        .take(6)
        .toList();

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
              // Header Greeting
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Halo, ${widget.user.name.split(' ').first}',
                          style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textDark,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            const Icon(
                              Icons.location_on,
                              size: 14,
                              color: AppColors.emerald,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                widget.user.lokasi ?? roleLabel(role),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Ikon Bank Notifikasi + Badge Belum Dibaca
                  InkWell(
                    borderRadius: BorderRadius.circular(22),
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => NotificationsScreen(
                            api: widget.api,
                            user: widget.user,
                          ),
                        ),
                      );
                      if (mounted) _load(forceRefresh: true);
                    },
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: AppColors.card,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.borderSoft),
                          ),
                          child: const Icon(
                            Icons.notifications_outlined,
                            color: AppColors.textDark,
                            size: 22,
                          ),
                        ),
                        if (_unreadNotifCount > 0)
                          Positioned(
                            right: -2,
                            top: -2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5.5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.danger,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: AppColors.bg,
                                  width: 1.5,
                                ),
                              ),
                              child: Text(
                                _unreadNotifCount > 99
                                    ? '99+'
                                    : '$_unreadNotifCount',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: AppColors.emeraldSoft,
                    child: Text(
                      _initials(widget.user.name),
                      style: const TextStyle(
                        color: AppColors.emerald,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Bento Menu Cepat v2.0 — 2x2 simetris (QC/QA) atau 3x2 simetris (Leader)
              GridView.count(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: role == 'leader' ? 3 : 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: role == 'leader' ? 1.05 : 1.75,
                children: [
                  if (role == 'qc_operator' || role == 'leader')
                    _BentoAction(
                      icon: Icons.move_to_inbox_rounded,
                      color: AppColors.emerald,
                      tint: AppColors.emeraldSoft,
                      label: 'SJ Masuk',
                      onTap: widget.onOpenCreateInbound,
                    ),
                  if (role == 'qc_operator' || role == 'leader')
                    _BentoAction(
                      icon: Icons.fact_check_rounded,
                      color: AppColors.moss,
                      tint: AppColors.limeSoft,
                      label: 'Inspeksi QC',
                      onTap: () => _openQcInspection(),
                    ),
                  if (role == 'qa_admin' || role == 'leader')
                    _BentoAction(
                      icon: Icons.qr_code_2_rounded,
                      color: AppColors.emerald,
                      tint: AppColors.emeraldSoft,
                      label: 'Label QA',
                      onTap: () => _openQaLabel(),
                    ),
                  if (role == 'qa_admin' || role == 'leader')
                    _BentoAction(
                      icon: Icons.local_shipping_rounded,
                      color: AppColors.amber,
                      tint: AppColors.amberSoft,
                      label: 'SJ Keluar',
                      onTap: widget.onOpenCreateOutbound,
                    ),
                  if (role == 'leader')
                    _BentoAction(
                      icon: Icons.inventory_2_rounded,
                      color: AppColors.textDark,
                      tint: AppColors.bg,
                      label: 'Master Produk',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => FgPartManagementScreen(
                            api: widget.api,
                            user: widget.user,
                          ),
                        ),
                      ),
                    )
                  else
                    _BentoAction(
                      icon: Icons.table_chart_rounded,
                      color: AppColors.textDark,
                      tint: AppColors.bg,
                      label: 'Stok Harian',
                      onTap: widget.onJumpToStock,
                    ),
                  if (role == 'leader')
                    _BentoAction(
                      icon: Icons.bar_chart_rounded,
                      color: AppColors.moss,
                      tint: AppColors.limeSoft,
                      label: 'Lihat Laporan',
                      onTap: _openReport,
                    )
                  else
                    _BentoAction(
                      icon: Icons.bar_chart_rounded,
                      color: AppColors.amber,
                      tint: AppColors.amberSoft,
                      label: 'Lihat Laporan',
                      onTap: _openReport,
                    ),
                ],
              ),
              const SizedBox(height: 14),

              // Ringkasan 5 Bucket Stok Harian
              if (_loading && s == null)
                const Padding(
                  padding: EdgeInsets.all(24),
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
                            'Buku Stok Harian (Live)',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${s.totalBox.toStringAsFixed(0)} Box',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _KpiPill('BEFORE', '${s.beforePcs}'),
                          const SizedBox(width: 8),
                          _KpiPill('AFTER CEK', '${s.afterCekPcs}'),
                          const SizedBox(width: 8),
                          _KpiPill('TOTAL', '${s.totalPcs}'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          _KpiPill('PENDING', '${s.pendingPcs}', warn: true),
                          const SizedBox(width: 8),
                          _KpiPill('NG', '${s.ngPcs}', warn: true),
                          const SizedBox(width: 8),
                          _KpiPill('HATSU', '${s.hatsuPcs}', warn: true),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      role == 'leader'
                          ? 'Perlu Approval (PENDING / HATSU)'
                          : role == 'qa_admin'
                              ? 'Siap Label QA & Kirim (AFTER CEK)'
                              : 'Antrean Inspeksi QC (BEFORE)',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                      ),
                    ),
                    TextButton(
                      onPressed: widget.onJumpToStock,
                      child: const Text('Semua'),
                    ),
                  ],
                ),
                if (attentionRows.isEmpty)
                  const SoftCard(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Tidak ada antrean mendesak saat ini.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  )
                else
                  ...attentionRows.map(
                    (part) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SoftCard(
                        padding: const EdgeInsets.all(14),
                        radius: 18,
                        onTap: () {
                          if (role == 'leader') {
                            _openLeaderResolve(part);
                          } else if (role == 'qa_admin') {
                            _openQaLabel(part);
                          } else {
                            _openQcInspection(part);
                          }
                        },
                        child: Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: role == 'leader'
                                    ? AppColors.amberSoft
                                    : AppColors.emeraldSoft,
                                borderRadius: BorderRadius.circular(13),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                part.internalCode ?? '-',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  color: role == 'leader'
                                      ? AppColors.amber
                                      : AppColors.emerald,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    part.partName,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    '${part.partNo} • Lot ${part.lotSize}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (role == 'leader') ...[
                                  if (part.pendingPcs > 0)
                                    Text(
                                      'PND ${part.pendingPcs}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                        color: AppColors.amber,
                                      ),
                                    ),
                                  if (part.hatsuPcs > 0)
                                    Text(
                                      'HTS ${part.hatsuPcs}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 11.5,
                                        color: AppColors.moss,
                                      ),
                                    ),
                                ] else if (role == 'qa_admin')
                                  Text(
                                    '${part.afterCekPcs} pcs',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: AppColors.emerald,
                                    ),
                                  )
                                else
                                  Text(
                                    '${part.beforePcs} pcs',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                      color: AppColors.textDark,
                                    ),
                                  ),
                                const Text(
                                  'Ketuk aksi',
                                  style: TextStyle(
                                    fontSize: 10.5,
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
            ],
          ),
        ),
      ),
    );
  }
}

class _BentoAction extends StatelessWidget {
  const _BentoAction({
    required this.icon,
    required this.color,
    required this.tint,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final Color tint;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      radius: 18,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          const SizedBox(height: 7),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.textDark,
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiPill extends StatelessWidget {
  const _KpiPill(this.label, this.value, {this.warn = false});

  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: warn ? Colors.black12 : Colors.white12,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
