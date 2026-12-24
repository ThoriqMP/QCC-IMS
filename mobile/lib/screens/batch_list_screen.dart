import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/draft_store.dart';
import '../theme/app_theme.dart';
import '../utils/ui_helpers.dart';
import 'batch_action_screen.dart';
import 'create_batch_screen.dart';

/// Home & daftar batch bergaya clean light-minimalist (DocSpot):
/// Greeting + pin emerald, pill search bar, 3x2 bento menu cepat,
/// kartu tanggal emerald + ringkasan, serta kartu batch bersih.
class BatchListScreen extends StatefulWidget {
  const BatchListScreen({
    super.key,
    required this.api,
    required this.draftStore,
    required this.user,
    this.isHomeMode = false,
    this.onOpenScanner,
    this.onOpenList,
    this.initialFilter = 'ALL',
    this.filterTrigger = 0,
  });

  final ApiClient api;
  final DraftStore draftStore;
  final UserModel user;
  final bool isHomeMode;
  final VoidCallback? onOpenScanner;
  final VoidCallback? onOpenList;
  final String initialFilter;
  final int filterTrigger;

  @override
  State<BatchListScreen> createState() => _BatchListScreenState();
}

class _BatchListScreenState extends State<BatchListScreen> {
  final _searchCtrl = TextEditingController();
  // ALL | ACTIVE | OPEN | OVERDUE | REQUESTED | DIKIRIM | DITERIMA | SELESAI_PROSES | DIKIRIM_BALIK | CLOSED
  String _filter = 'ALL';
  String? _selectedMonth; // YYYY-MM
  ItemModel? _selectedItem;
  List<ItemModel> _allItems = [];
  bool _loading = true;
  String? _error;
  List<BatchModel> _batches = [];

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
    widget.api.dataRevision.addListener(_onDataRevisionChanged);
    _loadItemsCatalog();
    _load();
  }

  void _onDataRevisionChanged() {
    if (!mounted) return;
    _loadItemsCatalog();
    _load();
  }

  Future<void> _loadItemsCatalog({bool forceRefresh = false}) async {
    try {
      final items = await widget.api.listItems(forceRefresh: forceRefresh);
      if (mounted) setState(() => _allItems = items);
    } catch (_) {}
  }

  @override
  void didUpdateWidget(covariant BatchListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filterTrigger != widget.filterTrigger ||
        oldWidget.initialFilter != widget.initialFilter) {
      setState(() => _filter = widget.initialFilter);
      _load();
    }
  }

  @override
  void dispose() {
    widget.api.dataRevision.removeListener(_onDataRevisionChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  static const _statusFilters = {
    'REQUESTED',
    'DIKIRIM',
    'DITERIMA',
    'SELESAI_PROSES',
    'DIKIRIM_BALIK',
    'CLOSED',
  };

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.api.listBatches(
        status: _statusFilters.contains(_filter) ? _filter : null,
        discrepancyStatus: _filter == 'OPEN' ? 'OPEN' : null,
        overdue: _filter == 'OVERDUE' ? true : null,
        month: _selectedMonth,
        itemId: _selectedItem?.id,
        search: _searchCtrl.text.trim(),
        forceRefresh: forceRefresh,
      );
      final filtered = _filter == 'ACTIVE'
          ? list.where((b) => b.status != 'CLOSED').toList()
          : list;
      if (mounted) setState(() => _batches = filtered);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Gagal memuat daftar batch. Periksa jaringan.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _monthLabel(String? ym) {
    if (ym == null) return 'Bulan';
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
    final parts = ym.split('-');
    if (parts.length != 2) return ym;
    final m = int.tryParse(parts[1]) ?? 1;
    return '${months[(m - 1).clamp(0, 11)]} ${parts[0]}';
  }

  String _processFilterLabel(String f) {
    return switch (f) {
      'ALL' => 'Proses',
      'ACTIVE' => 'Aktif',
      'OPEN' => 'Perlu Approval',
      'OVERDUE' => 'Overdue',
      _ => statusLabel(f),
    };
  }

  Future<void> _pickMonth() async {
    final now = DateTime.now();
    final options = List.generate(12, (i) {
      final d = DateTime(now.year, now.month - i, 1);
      return '${d.year}-${d.month.toString().padLeft(2, '0')}';
    });

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Filter Berdasarkan Bulan',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            ListTile(
              title: const Text('Semua Bulan'),
              trailing: _selectedMonth == null
                  ? const Icon(Icons.check, color: AppColors.emerald)
                  : null,
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _selectedMonth = null);
                _load();
              },
            ),
            ...options.map(
              (ym) => ListTile(
                title: Text(_monthLabel(ym)),
                trailing: _selectedMonth == ym
                    ? const Icon(Icons.check, color: AppColors.emerald)
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedMonth = ym);
                  _load();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickItem() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Filter Berdasarkan Jenis Item',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            ListTile(
              title: const Text('Semua Item (RAW & FG)'),
              trailing: _selectedItem == null
                  ? const Icon(Icons.check, color: AppColors.emerald)
                  : null,
              onTap: () {
                Navigator.pop(ctx);
                setState(() => _selectedItem = null);
                _load();
              },
            ),
            ..._allItems.map(
              (item) => ListTile(
                leading: CircleAvatar(
                  backgroundColor: item.tipe == 'RAW'
                      ? AppColors.limeSoft
                      : AppColors.emeraldSoft,
                  child: Text(
                    item.tipe,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: item.tipe == 'RAW'
                          ? AppColors.moss
                          : AppColors.emerald,
                    ),
                  ),
                ),
                title: Text(item.namaItem),
                subtitle: Text(item.kodePart),
                trailing: _selectedItem?.id == item.id
                    ? const Icon(Icons.check, color: AppColors.emerald)
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _selectedItem = item);
                  _load();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickProcess() async {
    const options = [
      ('ALL', 'Semua Proses'),
      ('REQUESTED', 'Diminta (Request)'),
      ('DIKIRIM', 'Dikirim'),
      ('DITERIMA', 'Diterima'),
      ('SELESAI_PROSES', 'Selesai Proses'),
      ('DIKIRIM_BALIK', 'Dikirim Balik'),
      ('CLOSED', 'Selesai (Terkunci)'),
      ('OPEN', 'Selisih — Perlu Approval'),
      ('OVERDUE', 'Terlambat (Overdue)'),
    ];

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(16),
          children: [
            const Text(
              'Filter Berdasarkan Proses',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            ...options.map(
              (opt) => ListTile(
                title: Text(opt.$2),
                trailing: _filter == opt.$1
                    ? const Icon(Icons.check, color: AppColors.emerald)
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  _setFilter(opt.$1);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _resetAllFilters() {
    _searchCtrl.clear();
    setState(() {
      _filter = 'ALL';
      _selectedMonth = null;
      _selectedItem = null;
    });
    _load();
  }

  Future<void> _openCreateBatch({bool isRequestMode = false}) async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => CreateBatchScreen(
          api: widget.api,
          draftStore: widget.draftStore,
          isRequestMode: isRequestMode,
        ),
      ),
    );
    if (created == true) _load();
  }

  Future<void> _openBatch(BatchModel batch) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => BatchActionScreen(
          api: widget.api,
          draftStore: widget.draftStore,
          user: widget.user,
          batchId: batch.id,
        ),
      ),
    );
    if (changed == true) _load();
  }

  void _setFilter(String next) {
    setState(() => _filter = next);
    _load();
  }

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) return 'Q';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
  }

  ({String dayName, String dayNum, String monthName}) _todayIndonesian() {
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
    return (
      dayName: days[now.weekday - 1],
      dayNum: '${now.day}',
      monthName: months[now.month - 1],
    );
  }

  Widget _buildBentoTile({
    required IconData icon,
    required Color iconColor,
    required Color tint,
    required String label,
    required VoidCallback onTap,
    bool selected = false,
  }) {
    return SoftCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      radius: 20,
      color: selected ? AppColors.emeraldSoft : AppColors.card,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: iconColor, size: 22),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? AppColors.emerald : AppColors.textDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBatchCard(BatchModel b) {
    final color = batchStatusColor(b);
    final isOpen = b.discrepancyStatus == 'OPEN';
    return SoftCard(
      padding: const EdgeInsets.all(16),
      radius: 22,
      onTap: () => _openBatch(b),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: isOpen ? AppColors.dangerSoft : AppColors.emeraldSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  isOpen
                      ? Icons.report_problem_outlined
                      : Icons.inventory_2_outlined,
                  color: isOpen ? AppColors.danger : AppColors.emerald,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      b.batchNo,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${b.rawNamaItem} → ${b.fgNamaItem}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: AppColors.textMuted),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                isOpen ? Icons.error_outline : Icons.check_circle_outline,
                size: 16,
                color: color,
              ),
              const SizedBox(width: 5),
              Text(
                isOpen ? 'Selisih — Perlu Approval' : statusLabel(b.status),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
              if (b.isOverdue) ...[
                const SizedBox(width: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.amberSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    'Overdue',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.amber,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.bg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.person_pin_circle_outlined,
                      size: 15,
                      color: AppColors.emerald,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        b.originSummary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textDark,
                        ),
                      ),
                    ),
                  ],
                ),
                if (b.receiverSummary != null) ...[
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      const Icon(
                        Icons.subdirectory_arrow_right_rounded,
                        size: 15,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          b.receiverSummary!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: AppColors.borderSoft),
          ),
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    const Icon(
                      Icons.scale_outlined,
                      size: 16,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Kirim',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                          Text(
                            '${b.qtyKirim} ${b.rawSatuan}',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Row(
                  children: [
                    const Icon(
                      Icons.schedule_outlined,
                      size: 16,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.qtyJadi != null ? 'Hasil OK' : 'Umur Batch',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                          Text(
                            b.qtyJadi != null
                                ? '${b.qtyJadi} ${b.fgSatuan}'
                                : '${b.elapsedJam} jam',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = widget.user.role;
    final today = _todayIndonesian();
    final openCount =
        _batches.where((b) => b.discrepancyStatus == 'OPEN').length;
    final overdueCount = _batches.where((b) => b.isOverdue).length;
    final activeCount = _batches.where((b) => b.status != 'CLOSED').length;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.emerald,
          onRefresh: () async {
            await _loadItemsCatalog(forceRefresh: true);
            await _load(forceRefresh: true);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
            children: [
              // 1. Header: Greeting di Home, atau Judul + Search & Filter di halaman Daftar
              if (widget.isHomeMode) ...[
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
                              Expanded(
                                child: Text(
                                  widget.user.lokasi ?? roleLabel(role),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    CircleIconButton(
                      icon: Icons.notifications_none_rounded,
                      badgeCount: openCount + overdueCount,
                      onTap: () =>
                          _setFilter(openCount > 0 ? 'OPEN' : 'OVERDUE'),
                    ),
                    const SizedBox(width: 10),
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
              ] else ...[
                const Text(
                  'Daftar & Tracking Batch',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textDark,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Cari berdasarkan nama, bulan, jenis item, dan proses',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
                const SizedBox(height: 14),

                // 2. Pill Search Bar (HANYA di halaman khusus Daftar)
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(8),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: TextField(
                    controller: _searchCtrl,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _load(),
                    decoration: InputDecoration(
                      hintText: 'Cari nama barang, orang, atau no. batch...',
                      hintStyle: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 13.5,
                      ),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: AppColors.textMuted,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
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

                // 2B. Bar Filter Tracking Cepat (By Bulan, By Jenis Item, By Proses)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ActionChip(
                        avatar: Icon(
                          Icons.calendar_month_rounded,
                          size: 16,
                          color: _selectedMonth != null
                              ? Colors.white
                              : AppColors.emerald,
                        ),
                        label: Text(
                          _monthLabel(_selectedMonth),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _selectedMonth != null
                                ? Colors.white
                                : AppColors.textDark,
                          ),
                        ),
                        backgroundColor: _selectedMonth != null
                            ? AppColors.emerald
                            : AppColors.card,
                        side: const BorderSide(color: AppColors.borderSoft),
                        onPressed: _pickMonth,
                      ),
                      const SizedBox(width: 8),
                      ActionChip(
                        avatar: Icon(
                          Icons.inventory_2_outlined,
                          size: 16,
                          color: _selectedItem != null
                              ? Colors.white
                              : AppColors.moss,
                        ),
                        label: Text(
                          _selectedItem != null
                              ? _selectedItem!.namaItem
                              : 'Jenis Item',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _selectedItem != null
                                ? Colors.white
                                : AppColors.textDark,
                          ),
                        ),
                        backgroundColor: _selectedItem != null
                            ? AppColors.moss
                            : AppColors.card,
                        side: const BorderSide(color: AppColors.borderSoft),
                        onPressed: _pickItem,
                      ),
                      const SizedBox(width: 8),
                      ActionChip(
                        avatar: Icon(
                          Icons.sync_alt_rounded,
                          size: 16,
                          color:
                              _filter != 'ALL' ? Colors.white : AppColors.amber,
                        ),
                        label: Text(
                          _processFilterLabel(_filter),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _filter != 'ALL'
                                ? Colors.white
                                : AppColors.textDark,
                          ),
                        ),
                        backgroundColor: _filter != 'ALL'
                            ? AppColors.charcoal
                            : AppColors.card,
                        side: const BorderSide(color: AppColors.borderSoft),
                        onPressed: _pickProcess,
                      ),
                      if (_filter != 'ALL' ||
                          _selectedMonth != null ||
                          _selectedItem != null ||
                          _searchCtrl.text.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        ActionChip(
                          avatar: const Icon(
                            Icons.refresh_rounded,
                            size: 16,
                            color: AppColors.danger,
                          ),
                          label: const Text(
                            'Reset',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.danger,
                            ),
                          ),
                          backgroundColor: AppColors.dangerSoft,
                          side: BorderSide.none,
                          onPressed: _resetAllFilters,
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // 3. Bento 3x2 Quick Action Grid (HANYA di Beranda pengirim & penerima)
              if (widget.isHomeMode && role != 'leader') ...[
                GridView.count(
                  padding: EdgeInsets.zero,
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.12,
                  children: role == 'pengirim'
                      ? [
                          _buildBentoTile(
                            icon: Icons.add_box_rounded,
                            iconColor: AppColors.emerald,
                            tint: AppColors.emeraldSoft,
                            label: 'Kirim Batch',
                            onTap: _openCreateBatch,
                          ),
                          _buildBentoTile(
                            icon: Icons.qr_code_scanner_rounded,
                            iconColor: AppColors.moss,
                            tint: AppColors.mossSoft,
                            label: 'Scan Balik',
                            onTap: widget.onOpenScanner ?? () {},
                          ),
                          _buildBentoTile(
                            icon: Icons.inbox_rounded,
                            iconColor: AppColors.amber,
                            tint: AppColors.amberSoft,
                            label: 'Permintaan',
                            selected: _filter == 'REQUESTED',
                            onTap: () => _setFilter('REQUESTED'),
                          ),
                          _buildBentoTile(
                            icon: Icons.report_problem_rounded,
                            iconColor: AppColors.danger,
                            tint: AppColors.dangerSoft,
                            label: 'Selisih',
                            selected: _filter == 'OPEN',
                            onTap: () => _setFilter('OPEN'),
                          ),
                          _buildBentoTile(
                            icon: Icons.autorenew_rounded,
                            iconColor: AppColors.lime,
                            tint: AppColors.limeSoft,
                            label: 'Aktif',
                            selected: _filter == 'ACTIVE',
                            onTap: () => _setFilter('ACTIVE'),
                          ),
                          _buildBentoTile(
                            icon: Icons.verified_rounded,
                            iconColor: AppColors.moss,
                            tint: AppColors.mossSoft,
                            label: 'Selesai',
                            selected: _filter == 'CLOSED',
                            onTap: () => _setFilter('CLOSED'),
                          ),
                        ]
                      : [
                          _buildBentoTile(
                            icon: Icons.qr_code_scanner_rounded,
                            iconColor: AppColors.emerald,
                            tint: AppColors.emeraldSoft,
                            label: 'Scan QR',
                            onTap: widget.onOpenScanner ?? () {},
                          ),
                          _buildBentoTile(
                            icon: Icons.add_shopping_cart_rounded,
                            iconColor: AppColors.amber,
                            tint: AppColors.amberSoft,
                            label: 'Request',
                            onTap: () => _openCreateBatch(isRequestMode: true),
                          ),
                          _buildBentoTile(
                            icon: Icons.pending_actions_rounded,
                            iconColor: AppColors.lime,
                            tint: AppColors.limeSoft,
                            label: 'Aktif',
                            selected: _filter == 'ACTIVE',
                            onTap: () => _setFilter('ACTIVE'),
                          ),
                          _buildBentoTile(
                            icon: Icons.report_problem_rounded,
                            iconColor: AppColors.danger,
                            tint: AppColors.dangerSoft,
                            label: 'Selisih',
                            selected: _filter == 'OPEN',
                            onTap: () => _setFilter('OPEN'),
                          ),
                          _buildBentoTile(
                            icon: Icons.schedule_rounded,
                            iconColor: AppColors.moss,
                            tint: AppColors.mossSoft,
                            label: 'Terlambat',
                            selected: _filter == 'OVERDUE',
                            onTap: () => _setFilter('OVERDUE'),
                          ),
                          _buildBentoTile(
                            icon: Icons.verified_rounded,
                            iconColor: AppColors.charcoal,
                            tint: AppColors.emeraldSoft,
                            label: 'Selesai',
                            selected: _filter == 'CLOSED',
                            onTap: () => _setFilter('CLOSED'),
                          ),
                        ],
                ),
                const SizedBox(height: 12),

                // 4. Feature Row: Kartu Tanggal Emerald + Kartu Ringkasan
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
                            today.dayName,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          Text(
                            today.dayNum,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              height: 1.1,
                            ),
                          ),
                          Text(
                            today.monthName,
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
                              const Text(
                                'Ringkasan Hari Ini',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  _MiniStat(
                                    label: 'Aktif',
                                    value: '$activeCount',
                                    color: AppColors.emerald,
                                  ),
                                  _MiniStat(
                                    label: 'Selisih',
                                    value: '$openCount',
                                    color: AppColors.danger,
                                  ),
                                  _MiniStat(
                                    label: 'Overdue',
                                    value: '$overdueCount',
                                    color: AppColors.amber,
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
              ] else ...[
                // Filter pill ringkas untuk tab Batch di role Leader
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final entry in const [
                        ('ALL', 'Semua'),
                        ('ACTIVE', 'Aktif'),
                        ('OPEN', 'Perlu Approval'),
                        ('OVERDUE', 'Terlambat'),
                        ('CLOSED', 'Selesai'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(entry.$2),
                            selected: _filter == entry.$1,
                            selectedColor: AppColors.emeraldSoft,
                            onSelected: (_) => _setFilter(entry.$1),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // 5. Section Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.isHomeMode
                        ? (_filter == 'ACTIVE'
                            ? 'Butuh Aksi Terbaru'
                            : 'Aksi: ${_processFilterLabel(_filter)}')
                        : 'Hasil (${_batches.length} Batch)',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textDark,
                    ),
                  ),
                  if (widget.isHomeMode && widget.onOpenList != null)
                    TextButton(
                      onPressed: widget.onOpenList,
                      child: const Text(
                        'Lihat Daftar ›',
                        style: TextStyle(
                          color: AppColors.emerald,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),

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
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _load,
                        child: const Text('Coba Lagi'),
                      ),
                    ],
                  ),
                )
              else if (_batches.isEmpty)
                SoftCard(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      role == 'pengirim'
                          ? 'Belum ada batch pada filter ini.\nKetuk "Kirim Batch" untuk membuat pengiriman baru.'
                          : 'Tidak ada batch pada filter ini.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                )
              else
                ..._batches.map(
                  (b) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildBatchCard(b),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 20,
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
