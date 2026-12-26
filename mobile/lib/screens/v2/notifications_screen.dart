import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../models/v2_models.dart';
import '../../services/api_client.dart';
import '../../theme/app_theme.dart';
import 'part_stock_detail_screen.dart';

/// Bank Notifikasi (In-App Notification Center).
/// Menyimpan & menampilkan seluruh notifikasi masuk, belum dibaca, dan riwayat
/// sehingga notifikasi tidak pernah hilang meski token habis atau notifikasi HP di-swipe.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.api,
    required this.user,
  });

  final ApiClient api;
  final UserModel user;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  String _filter = 'all'; // all | unread | read
  bool _loading = true;
  bool _markingAll = false;
  String? _error;
  int _unreadCount = 0;
  List<AppNotificationModel> _items = [];

  @override
  void initState() {
    super.initState();
    widget.api.dataRevision.addListener(_onRev);
    _load(forceRefresh: true);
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
      final res = await widget.api.listNotifications(
        status: _filter,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _unreadCount = res.unreadCount;
        _items = res.items;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markAllRead() async {
    if (_markingAll || _unreadCount == 0) return;
    setState(() => _markingAll = true);
    try {
      await widget.api.markAllNotificationsRead();
      await _load(forceRefresh: true);
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }

  Future<void> _openNotification(AppNotificationModel item) async {
    if (!item.isRead) {
      try {
        await widget.api.markNotificationRead(item.id);
      } catch (_) {}
    }

    if (item.partId != null && item.partId!.isNotEmpty) {
      try {
        final results = await Future.wait([
          widget.api.getPartStockDetail(item.partId!, forceRefresh: true),
          widget.api.getDailyStock(forceRefresh: true),
        ]);
        final detail = results[0] as ({
          DailyPartStockModel part,
          List<StockLedgerEntryModel> ledger,
          List<PartDeliveryHistoryModel> deliveryNotes,
        });
        final daily = results[1] as ({
          StockSummaryModel summary,
          List<DailyPartStockModel> rows
        });
        if (!mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PartStockDetailScreen(
              api: widget.api,
              user: widget.user,
              initialPart: detail.part,
              allStockRows: daily.rows,
            ),
          ),
        );
      } on ApiException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message)),
          );
        }
      }
    }

    if (mounted) {
      await _load(forceRefresh: true);
    }
  }

  (IconData, Color, Color) _styleForType(String type) {
    switch (type) {
      case 'leader_approval':
        return (
          Icons.warning_amber_rounded,
          AppColors.danger,
          AppColors.dangerSoft,
        );
      case 'qc_alert':
        return (
          Icons.fact_check_rounded,
          AppColors.amber,
          AppColors.amberSoft,
        );
      case 'qa_ready':
        return (
          Icons.qr_code_2_rounded,
          AppColors.emerald,
          AppColors.emeraldSoft,
        );
      case 'sj_inbound':
        return (
          Icons.move_to_inbox_rounded,
          AppColors.moss,
          AppColors.limeSoft,
        );
      case 'sj_outbound':
        return (
          Icons.local_shipping_rounded,
          AppColors.emerald,
          AppColors.emeraldSoft,
        );
      default:
        return (
          Icons.notifications_rounded,
          AppColors.emerald,
          AppColors.emeraldSoft,
        );
    }
  }

  String _formatTime(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Baru saja';
    if (diff.inMinutes < 60) return '${diff.inMinutes} mnt lalu';
    if (diff.inHours < 24) return '${diff.inHours} jam lalu';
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
    return '${dt.day} ${months[dt.month - 1]} • $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text(
          _unreadCount > 0 ? 'Notifikasi ($_unreadCount)' : 'Bank Notifikasi',
        ),
        actions: [
          if (_unreadCount > 0)
            TextButton(
              onPressed: _markingAll ? null : _markAllRead,
              child: Text(
                _markingAll ? '...' : 'Baca Semua',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          // Filter Chips (Semua | Belum Dibaca | Riwayat)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
            child: Row(
              children: [
                _FilterPill(
                  label: 'Semua',
                  selected: _filter == 'all',
                  onTap: () {
                    setState(() => _filter = 'all');
                    _load(forceRefresh: true);
                  },
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Belum Dibaca ($_unreadCount)',
                  selected: _filter == 'unread',
                  onTap: () {
                    setState(() => _filter = 'unread');
                    _load(forceRefresh: true);
                  },
                ),
                const SizedBox(width: 8),
                _FilterPill(
                  label: 'Riwayat',
                  selected: _filter == 'read',
                  onTap: () {
                    setState(() => _filter = 'read');
                    _load(forceRefresh: true);
                  },
                ),
              ],
            ),
          ),

          Expanded(
            child: RefreshIndicator(
              color: AppColors.emerald,
              onRefresh: () => _load(forceRefresh: true),
              child: _loading && _items.isEmpty
                  ? const Center(
                      child:
                          CircularProgressIndicator(color: AppColors.emerald),
                    )
                  : _error != null
                      ? ListView(
                          padding: const EdgeInsets.all(20),
                          children: [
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
                            ),
                          ],
                        )
                      : _items.isEmpty
                          ? ListView(
                              padding: const EdgeInsets.all(24),
                              children: [
                                SoftCard(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    children: [
                                      const Icon(
                                        Icons.notifications_none_rounded,
                                        size: 42,
                                        color: AppColors.textMuted,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _filter == 'unread'
                                            ? 'Semua notifikasi sudah dibaca.'
                                            : 'Belum ada notifikasi tersimpan.',
                                        style: const TextStyle(
                                          color: AppColors.textMuted,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(18, 6, 18, 32),
                              itemCount: _items.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, idx) {
                                final item = _items[idx];
                                final (icon, color, tint) =
                                    _styleForType(item.eventType);
                                return SoftCard(
                                  padding: const EdgeInsets.all(14),
                                  radius: 18,
                                  color: item.isRead
                                      ? AppColors.card
                                      : const Color(0xFFFFFBF2),
                                  onTap: () => _openNotification(item),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 42,
                                        height: 42,
                                        decoration: BoxDecoration(
                                          color: tint,
                                          borderRadius:
                                              BorderRadius.circular(13),
                                        ),
                                        child:
                                            Icon(icon, color: color, size: 22),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    item.title,
                                                    style: TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight: item.isRead
                                                          ? FontWeight.w700
                                                          : FontWeight.w900,
                                                      color: AppColors.textDark,
                                                    ),
                                                  ),
                                                ),
                                                if (!item.isRead)
                                                  Container(
                                                    width: 9,
                                                    height: 9,
                                                    margin:
                                                        const EdgeInsets.only(
                                                            left: 6),
                                                    decoration:
                                                        const BoxDecoration(
                                                      color: AppColors.danger,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              item.body,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                color: AppColors.textDark,
                                                height: 1.35,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            Row(
                                              children: [
                                                Text(
                                                  _formatTime(item.createdAt),
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    color: AppColors.textMuted,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                const Spacer(),
                                                if (item.partId != null)
                                                  const Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        'Lihat Data',
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color:
                                                              AppColors.emerald,
                                                        ),
                                                      ),
                                                      SizedBox(width: 2),
                                                      Icon(
                                                        Icons
                                                            .chevron_right_rounded,
                                                        size: 16,
                                                        color:
                                                            AppColors.emerald,
                                                      ),
                                                    ],
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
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
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: selected ? Colors.white : AppColors.textDark,
          ),
        ),
      ),
    );
  }
}
