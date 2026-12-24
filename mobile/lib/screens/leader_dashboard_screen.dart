import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/draft_store.dart';
import '../theme/app_theme.dart';
import '../utils/ui_helpers.dart';
import 'batch_action_screen.dart';

/// Dashboard Leader QCC bergaya clean light-minimalist (DocSpot):
/// Greeting + 3x2 bento menu cepat (Approval, Terlambat, Barang, Akun, Excel, PDF),
/// kartu tanggal emerald + KPI utama, dan daftar alert overdue.
class LeaderDashboardScreen extends StatefulWidget {
  const LeaderDashboardScreen({
    super.key,
    required this.api,
    required this.draftStore,
    required this.user,
    this.onOpenBatchesWithFilter,
    this.onOpenMasterSection,
  });

  final ApiClient api;
  final DraftStore draftStore;
  final UserModel user;
  final ValueChanged<String>? onOpenBatchesWithFilter;
  final ValueChanged<String>? onOpenMasterSection;

  @override
  State<LeaderDashboardScreen> createState() => _LeaderDashboardScreenState();
}

class _LeaderDashboardScreenState extends State<LeaderDashboardScreen> {
  int _days = 30;
  bool _loading = true;
  bool _exporting = false;
  String? _error;
  DashboardSummaryModel? _summary;

  @override
  void initState() {
    super.initState();
    widget.api.dataRevision.addListener(_onDataRevisionChanged);
    _load();
  }

  @override
  void dispose() {
    widget.api.dataRevision.removeListener(_onDataRevisionChanged);
    super.dispose();
  }

  void _onDataRevisionChanged() {
    if (mounted) _load();
  }

  ({String from, String to}) _dateRange() {
    final now = DateTime.now();
    final from = now.subtract(Duration(days: _days));
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    return (from: fmt(from), to: fmt(now));
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final range = _dateRange();
    try {
      final data = await widget.api.getDashboardSummary(
        from: range.from,
        to: range.to,
        forceRefresh: forceRefresh,
      );
      if (mounted) setState(() => _summary = data);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat dashboard QCC.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _export(String format) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final range = _dateRange();
    try {
      final bytes = await widget.api.downloadBytes(
        '/api/reports/export?format=$format&from=${range.from}&to=${range.to}',
      );
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/laporan-qcc-${range.to}.$format');
      await file.writeAsBytes(bytes, flush: true);
      await Share.shareXFiles(
        [XFile(file.path)],
        text:
            'Laporan QCC PT Progress Diecast (${range.from} s.d. ${range.to})',
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _bentoTile({
    required IconData icon,
    required Color color,
    required Color tint,
    required String label,
    required VoidCallback onTap,
    String? badge,
  }) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      radius: 20,
      onTap: onTap,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textDark,
                ),
              ),
            ],
          ),
          if (badge != null)
            Positioned(
              right: 4,
              top: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.danger,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badge,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _summary;
    final now = DateTime.now();
    const days = [
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Minggu',
    ];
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

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.emerald,
          onRefresh: () => _load(forceRefresh: true),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
            children: [
              // 1. Header Greeting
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
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            const Icon(
                              Icons.location_on,
                              size: 15,
                              color: AppColors.emerald,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              widget.user.lokasi ?? 'Supervisor Tim QCC',
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  CircleIconButton(
                    icon: Icons.notifications_none_rounded,
                    badgeCount:
                        (s?.openDiscrepancyCount ?? 0) + (s?.overdueCount ?? 0),
                    onTap: () {
                      final target = (s?.openDiscrepancyCount ?? 0) > 0
                          ? 'OPEN'
                          : ((s?.overdueCount ?? 0) > 0 ? 'OVERDUE' : 'ALL');
                      widget.onOpenBatchesWithFilter?.call(target);
                    },
                  ),
                  const SizedBox(width: 10),
                  const CircleAvatar(
                    radius: 22,
                    backgroundColor: AppColors.emeraldSoft,
                    child: Text(
                      'LQ',
                      style: TextStyle(
                        color: AppColors.emerald,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // 2. Bento 3x2 Quick Actions Leader
              GridView.count(
                padding: EdgeInsets.zero,
                crossAxisCount: 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 1.12,
                children: [
                  _bentoTile(
                    icon: Icons.fact_check_rounded,
                    color: AppColors.danger,
                    tint: AppColors.dangerSoft,
                    label: 'Approval',
                    badge: (s != null && s.openDiscrepancyCount > 0)
                        ? '${s.openDiscrepancyCount}'
                        : null,
                    onTap: () => widget.onOpenBatchesWithFilter?.call('OPEN'),
                  ),
                  _bentoTile(
                    icon: Icons.schedule_rounded,
                    color: AppColors.amber,
                    tint: AppColors.amberSoft,
                    label: 'Overdue',
                    badge: (s != null && s.overdueCount > 0)
                        ? '${s.overdueCount}'
                        : null,
                    onTap: () =>
                        widget.onOpenBatchesWithFilter?.call('OVERDUE'),
                  ),
                  _bentoTile(
                    icon: Icons.inventory_2_rounded,
                    color: AppColors.emerald,
                    tint: AppColors.emeraldSoft,
                    label: 'Barang',
                    onTap: () => widget.onOpenMasterSection?.call('ITEMS'),
                  ),
                  _bentoTile(
                    icon: Icons.people_alt_rounded,
                    color: AppColors.moss,
                    tint: AppColors.mossSoft,
                    label: 'Akun',
                    onTap: () => widget.onOpenMasterSection?.call('USERS'),
                  ),
                  _bentoTile(
                    icon: Icons.table_chart_rounded,
                    color: AppColors.lime,
                    tint: AppColors.limeSoft,
                    label: 'Excel',
                    onTap: () => _export('xlsx'),
                  ),
                  _bentoTile(
                    icon: Icons.picture_as_pdf_rounded,
                    color: AppColors.amber,
                    tint: AppColors.amberSoft,
                    label: 'PDF',
                    onTap: () => _export('pdf'),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(36),
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.emerald),
                  ),
                )
              else if (_error != null)
                SoftCard(
                  child: Column(
                    children: [
                      Text(_error!),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _load,
                        child: const Text('Coba Lagi'),
                      ),
                    ],
                  ),
                )
              else ...[
                // 3. Feature Row: Kartu Tanggal Emerald + Kartu KPI Yield & Lead Time
                Row(
                  children: [
                    Container(
                      width: 112,
                      height: 112,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.emerald,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.emerald.withAlpha(65),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            days[now.weekday - 1],
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            '${now.day}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              height: 1.1,
                            ),
                          ),
                          Text(
                            months[now.month - 1],
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SoftCard(
                        padding: const EdgeInsets.all(14),
                        radius: 22,
                        child: SizedBox(
                          height: 84,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'KPI $_days Hari',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                    ),
                                  ),
                                  GestureDetector(
                                    onTap: () {
                                      setState(() {
                                        _days = _days == 30
                                            ? 7
                                            : (_days == 7 ? 90 : 30);
                                      });
                                      _load();
                                    },
                                    child: const Text(
                                      'Ganti ›',
                                      style: TextStyle(
                                        color: AppColors.emerald,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  _LeaderMiniKpi(
                                    value: s!.avgYieldPct != null
                                        ? '${s.avgYieldPct}%'
                                        : '-',
                                    label: 'Yield OK',
                                    color: AppColors.emerald,
                                  ),
                                  _LeaderMiniKpi(
                                    value: s.avgLeadTimeJam != null
                                        ? '${s.avgLeadTimeJam}j'
                                        : '-',
                                    label: 'Lead Time',
                                    color: AppColors.textDark,
                                  ),
                                  _LeaderMiniKpi(
                                    value: '${s.totalBatches}',
                                    label: 'Batch',
                                    color: AppColors.moss,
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
                const SizedBox(height: 20),

                // 4. Section Alert Overdue (gaya kartu appointment)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Perlu Perhatian',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textDark,
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          widget.onOpenBatchesWithFilter?.call('ALL'),
                      child: const Text(
                        'Lihat Semua ›',
                        style: TextStyle(
                          color: AppColors.emerald,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (s.overdueBatches.isEmpty && s.openDiscrepancyCount == 0)
                  const SoftCard(
                    child: Text(
                      'Semua batch berjalan tepat waktu dan tanpa selisih terbuka.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  )
                else ...[
                  if (s.openDiscrepancyCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SoftCard(
                        onTap: () =>
                            widget.onOpenBatchesWithFilter?.call('OPEN'),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.dangerSoft,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.fact_check_outlined,
                                color: AppColors.danger,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${s.openDiscrepancyCount} Batch Menunggu Approval',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const Text(
                                    'Selisih aktif — ketuk untuk meninjau bukti foto',
                                    style: TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: AppColors.textMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ...s.overdueBatches.map(
                    (ob) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SoftCard(
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => BatchActionScreen(
                                api: widget.api,
                                draftStore: widget.draftStore,
                                user: widget.user,
                                batchId: ob['id'] as String,
                              ),
                            ),
                          );
                          _load();
                        },
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: AppColors.amberSoft,
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: const Icon(
                                Icons.warning_amber_rounded,
                                color: AppColors.amber,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (ob['batch_no'] as String?) ?? '-',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                    ),
                                  ),
                                  Text(
                                    'Tahap: ${statusLabel((ob['status'] as String?) ?? '')} • Umur ${ob['elapsed_jam']} jam',
                                    style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: AppColors.textMuted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _LeaderMiniKpi extends StatelessWidget {
  const _LeaderMiniKpi({
    required this.value,
    required this.label,
    required this.color,
  });

  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
        ),
      ],
    );
  }
}
