import 'dart:async';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/draft_store.dart';
import '../theme/app_theme.dart';
import 'batch_list_screen.dart';
import 'leader_dashboard_screen.dart';
import 'master_data_screen.dart';
import 'profile_screen.dart';
import 'qr_scanner_screen.dart';
import 'v2/daily_stock_screen.dart';
import 'v2/delivery_notes_screen.dart';
import 'v2/v2_home_screen.dart';

/// Navigasi utama QCC-IMS v2.0 dengan Floating Dark Pill Bottom Bar.
/// Modul Raw-to-FG v1.0.0 tetap tersimpan utuh sebagai Hidden / Dormant Feature
/// di balik `ENABLE_LEGACY_RAW_FG` (logika AND: build flag && server flag).
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.api,
    required this.draftStore,
    required this.user,
    required this.onLogout,
    this.softUpdateVersion,
    this.offlineVersionWarning = false,
  });

  final ApiClient api;
  final DraftStore draftStore;
  final UserModel user;
  final Future<void> Function({bool allDevices}) onLogout;
  final AppVersionModel? softUpdateVersion;
  final bool offlineVersionWarning;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _tabIndex = 0;
  bool _dismissSoftUpdate = false;
  String _batchFilter = 'ALL';
  int _batchFilterSeq = 0;
  String _masterSection = 'ITEMS';
  int _masterSectionSeq = 0;

  // Sync watcher lintas pengguna + refresh berkala 15 menit
  Timer? _syncTimer;
  Timer? _periodicCacheTimer;
  String? _lastSyncSignature;
  bool _checkingSync = false;

  bool get _legacyRawFgActive =>
      AppConfig.enableLegacyRawFg &&
      (widget.softUpdateVersion?.legacyRawFgEnabled ?? false) &&
      (widget.user.role == 'pengirim' || widget.user.role == 'penerima');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startSyncTimers();
    unawaited(_checkRemoteChanges(initial: true));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopSyncTimers();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startSyncTimers();
      unawaited(_checkRemoteChanges());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _stopSyncTimers();
    }
  }

  void _startSyncTimers() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(_checkRemoteChanges()),
    );

    _periodicCacheTimer?.cancel();
    _periodicCacheTimer = Timer.periodic(
      ApiClient.cacheTtl,
      (_) => widget.api.invalidateCache(),
    );
  }

  void _stopSyncTimers() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _periodicCacheTimer?.cancel();
    _periodicCacheTimer = null;
  }

  Future<void> _checkRemoteChanges({bool initial = false}) async {
    if (_checkingSync) return;
    _checkingSync = true;
    try {
      final v = await widget.api.fetchSyncVersion();
      if (!mounted) return;

      final sig =
          '${v.v2StockVersion}|${v.v2SjVersion}|${v.v2PartsVersion}|${v.usersVersion}|${v.batchesVersion}';

      if (initial || _lastSyncSignature == null) {
        _lastSyncSignature = sig;
        return;
      }

      if (sig != _lastSyncSignature) {
        _lastSyncSignature = sig;
        widget.api.invalidateCache();
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Ada data baru — tampilan diperbarui otomatis.'),
                duration: Duration(seconds: 2),
              ),
            );
        }
      }
    } catch (_) {
      // Abaikan jika sinyal lemah / offline; cache lokal 15 menit tetap dipakai
    } finally {
      _checkingSync = false;
    }
  }

  void _jumpToTab(int idx) {
    setState(() => _tabIndex = idx);
  }

  void _openBatchesWithFilter(String filter) {
    setState(() {
      _batchFilter = filter;
      _batchFilterSeq += 1;
      _tabIndex = 1;
    });
  }

  void _openMasterSection(String section) {
    setState(() {
      _masterSection = section;
      _masterSectionSeq += 1;
      _tabIndex = 2;
    });
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> pages;
    final List<PillNavItem> navItems;

    if (_legacyRawFgActive) {
      // Modul Dormant v1.0.0 — HANYA aktif jika build flag & server flag == true
      final isLeader = widget.user.role == 'leader';
      pages = isLeader
          ? [
              LeaderDashboardScreen(
                api: widget.api,
                draftStore: widget.draftStore,
                user: widget.user,
                onOpenBatchesWithFilter: _openBatchesWithFilter,
                onOpenMasterSection: _openMasterSection,
              ),
              BatchListScreen(
                api: widget.api,
                draftStore: widget.draftStore,
                user: widget.user,
                isHomeMode: false,
                initialFilter: _batchFilter,
                filterTrigger: _batchFilterSeq,
              ),
              MasterDataScreen(
                api: widget.api,
                initialSection: _masterSection,
                sectionTrigger: _masterSectionSeq,
              ),
              ProfileScreen(
                api: widget.api,
                draftStore: widget.draftStore,
                user: widget.user,
                onLogout: widget.onLogout,
              ),
            ]
          : [
              BatchListScreen(
                api: widget.api,
                draftStore: widget.draftStore,
                user: widget.user,
                isHomeMode: true,
                initialFilter: 'ACTIVE',
                onOpenScanner: () => _jumpToTab(2),
                onOpenList: () => _jumpToTab(1),
              ),
              BatchListScreen(
                api: widget.api,
                draftStore: widget.draftStore,
                user: widget.user,
                isHomeMode: false,
                initialFilter: 'ALL',
              ),
              _tabIndex == 2
                  ? QrScannerScreen(
                      api: widget.api,
                      draftStore: widget.draftStore,
                      user: widget.user,
                    )
                  : const SizedBox.shrink(),
              ProfileScreen(
                api: widget.api,
                draftStore: widget.draftStore,
                user: widget.user,
                onLogout: widget.onLogout,
              ),
            ];
      navItems = const [
        PillNavItem(icon: Icons.home_rounded, label: 'Home'),
        PillNavItem(icon: Icons.receipt_long_rounded, label: 'Daftar'),
        PillNavItem(icon: Icons.qr_code_scanner_rounded, label: 'Scan'),
        PillNavItem(icon: Icons.person_rounded, label: 'Profil'),
      ];
    } else {
      // Modul Aktif v2.0 — QC Finish Good, QA Labeling, Buku Stok Harian & Surat Jalan
      pages = [
        V2HomeScreen(
          api: widget.api,
          user: widget.user,
          onJumpToStock: () => _jumpToTab(1),
          onJumpToDelivery: () => _jumpToTab(2),
          onOpenCreateInbound: () =>
              showCreateInboundSjSheet(context, api: widget.api),
          onOpenCreateOutbound: () =>
              showCreateOutboundSjSheet(context, api: widget.api),
        ),
        DailyStockScreen(
          api: widget.api,
          user: widget.user,
        ),
        DeliveryNotesScreen(
          api: widget.api,
          user: widget.user,
        ),
        ProfileScreen(
          api: widget.api,
          draftStore: widget.draftStore,
          user: widget.user,
          onLogout: widget.onLogout,
        ),
      ];
      navItems = const [
        PillNavItem(icon: Icons.home_rounded, label: 'Home'),
        PillNavItem(icon: Icons.table_chart_rounded, label: 'Stok'),
        PillNavItem(icon: Icons.local_shipping_rounded, label: 'SJ'),
        PillNavItem(icon: Icons.person_rounded, label: 'Profil'),
      ];
    }

    return Scaffold(
      extendBody: true,
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          if (widget.offlineVersionWarning)
            const MaterialBanner(
              backgroundColor: AppColors.amberSoft,
              content: Text(
                'Tidak dapat memeriksa pembaruan versi (offline).',
              ),
              actions: [SizedBox.shrink()],
            ),
          if (widget.softUpdateVersion != null && !_dismissSoftUpdate)
            MaterialBanner(
              backgroundColor: AppColors.emeraldSoft,
              content: Text(
                'Versi baru ${widget.softUpdateVersion!.versionName} tersedia.',
              ),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _dismissSoftUpdate = true),
                  child: const Text('Nanti'),
                ),
                TextButton(
                  onPressed: () async {
                    final uri =
                        Uri.tryParse(widget.softUpdateVersion!.downloadUrl);
                    if (uri != null) {
                      await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                    }
                  },
                  child: const Text('Unduh'),
                ),
              ],
            ),
          Expanded(
            child: IndexedStack(
              index: _tabIndex,
              children: pages,
            ),
          ),
        ],
      ),
      bottomNavigationBar: FloatingPillNavBar(
        items: navItems,
        currentIndex: _tabIndex,
        onTap: (idx) => setState(() => _tabIndex = idx),
      ),
    );
  }
}
