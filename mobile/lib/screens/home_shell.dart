import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/draft_store.dart';
import '../theme/app_theme.dart';
import 'batch_list_screen.dart';
import 'leader_dashboard_screen.dart';
import 'master_data_screen.dart';
import 'profile_screen.dart';
import 'qr_scanner_screen.dart';

/// Navigasi utama dengan Floating Dark Pill Bottom Bar bergaya DocSpot.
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

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;
  bool _dismissSoftUpdate = false;
  String _batchFilter = 'ALL';
  int _batchFilterSeq = 0;
  String _masterSection = 'ITEMS';
  int _masterSectionSeq = 0;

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
    final isLeader = widget.user.role == 'leader';

    final pages = isLeader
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
            QrScannerScreen(
              api: widget.api,
              draftStore: widget.draftStore,
              user: widget.user,
            ),
            ProfileScreen(
              api: widget.api,
              draftStore: widget.draftStore,
              user: widget.user,
              onLogout: widget.onLogout,
            ),
          ];

    final navItems = isLeader
        ? const [
            PillNavItem(icon: Icons.home_rounded, label: 'Home'),
            PillNavItem(icon: Icons.receipt_long_rounded, label: 'Daftar'),
            PillNavItem(icon: Icons.inventory_2_rounded, label: 'Barang'),
            PillNavItem(icon: Icons.person_rounded, label: 'Profil'),
          ]
        : const [
            PillNavItem(icon: Icons.home_rounded, label: 'Home'),
            PillNavItem(icon: Icons.receipt_long_rounded, label: 'Daftar'),
            PillNavItem(icon: Icons.qr_code_scanner_rounded, label: 'Scan'),
            PillNavItem(icon: Icons.person_rounded, label: 'Profil'),
          ];

    return Scaffold(
      extendBody: true,
      backgroundColor: AppColors.bg,
      body: Column(
        children: [
          if (widget.offlineVersionWarning)
            MaterialBanner(
              backgroundColor: AppColors.amberSoft,
              content: const Text(
                'Tidak dapat memeriksa pembaruan versi (offline).',
              ),
              actions: const [SizedBox.shrink()],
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
          Expanded(child: pages[_tabIndex]),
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
