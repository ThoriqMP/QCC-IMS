import 'package:flutter/material.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/draft_store.dart';
import '../theme/app_theme.dart';
import 'v2/fg_part_management_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.api,
    required this.draftStore,
    required this.user,
    required this.onLogout,
  });

  final ApiClient api;
  final DraftStore draftStore;
  final UserModel user;
  final Future<void> Function({bool allDevices}) onLogout;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  List<OfflineDraftModel> _drafts = [];
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    _loadDrafts();
  }

  Future<void> _loadDrafts() async {
    final items = await widget.draftStore.listDrafts();
    if (mounted) setState(() => _drafts = items);
  }

  Future<void> _retryDraft(OfflineDraftModel draft) async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      await widget.api.postMutation(
        draft.endpointPath,
        draft.payload,
        idempotencyKey: draft.idempotencyKey,
      );
      await widget.draftStore.removeDraft(draft.id);
      await _loadDrafts();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Draf "${draft.label}" berhasil dikirim ulang.')),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message)),
      );
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  Future<void> _confirmLogout({required bool allDevices}) async {
    if (_drafts.isNotEmpty) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Masih Ada Draf Belum Terkirim'),
          content: Text(
            'Terdapat ${_drafts.length} draf lokal yang belum dikirim. Tetap keluar?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Tetap Keluar'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }
    await widget.onLogout(allDevices: allDevices);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profil & Draf Lokal')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
        children: [
          Card(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.person)),
              title: Text(
                widget.user.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '${widget.user.username} • Role: ${widget.user.role.toUpperCase()}\n'
                '${widget.user.lokasi ?? '-'}',
              ),
              isThreeLine: true,
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: AppColors.emeraldSoft,
                child:
                    Icon(Icons.inventory_2_rounded, color: AppColors.emerald),
              ),
              title: const Text(
                'Manajemen Produk FG & Defect',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                widget.user.role == 'leader'
                    ? 'Tambah/edit jenis produk FG, Lot Size & kategori defect'
                    : 'Lihat katalog jenis produk FG yang diinspeksi',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => FgPartManagementScreen(
                    api: widget.api,
                    user: widget.user,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Draf Tertunda (${_drafts.length})',
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              IconButton(
                onPressed: _loadDrafts,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          if (_drafts.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Tidak ada draf tertunda. Semua transaksi sudah tersinkronisasi.',
                ),
              ),
            )
          else
            ..._drafts.map(
              (d) => Card(
                color: AppColors.amberSoft,
                child: ListTile(
                  title: Text(d.label),
                  subtitle: Text('Key: ${d.idempotencyKey.substring(0, 8)}...'),
                  trailing: FilledButton(
                    onPressed: _retrying ? null : () => _retryDraft(d),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(110, 40),
                    ),
                    child: const Text('Kirim Ulang'),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () => _confirmLogout(allDevices: false),
            icon: const Icon(Icons.logout),
            label: const Text('Keluar'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
            ),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => _confirmLogout(allDevices: true),
            child: const Text(
              'Keluar dari Semua Perangkat',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Image.asset(
              'assets/images/logo_ims.png',
              width: 44,
              height: 44,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Versi Aplikasi: ${AppConfig.appVersionName} (${AppConfig.appVersionCode})',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ],
      ),
    );
  }
}
