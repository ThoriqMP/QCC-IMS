import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../services/photo_service.dart';
import '../theme/app_theme.dart';
import '../utils/ui_helpers.dart';

/// Katalog Master Barang (Grid 2 kolom dengan foto opsional) & Daftar Akun Pengguna.
class MasterDataScreen extends StatefulWidget {
  const MasterDataScreen({
    super.key,
    required this.api,
    this.initialSection = 'ITEMS',
    this.sectionTrigger = 0,
  });

  final ApiClient api;
  final String initialSection;
  final int sectionTrigger;

  @override
  State<MasterDataScreen> createState() => _MasterDataScreenState();
}

class _MasterDataScreenState extends State<MasterDataScreen> {
  final PhotoService _photoService = PhotoService();
  String _section = 'ITEMS'; // ITEMS | USERS
  String _itemTypeFilter = 'ALL'; // ALL | RAW | FG
  bool _loading = true;
  String? _error;
  List<ItemModel> _items = [];
  List<UserModel> _users = [];

  @override
  void initState() {
    super.initState();
    _section = widget.initialSection;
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

  @override
  void didUpdateWidget(covariant MasterDataScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sectionTrigger != widget.sectionTrigger ||
        oldWidget.initialSection != widget.initialSection) {
      setState(() => _section = widget.initialSection);
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.api.listItems(forceRefresh: forceRefresh),
        widget.api.listUsers(forceRefresh: forceRefresh),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0] as List<ItemModel>;
        _users = results[1] as List<UserModel>;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat data master.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showItemDialog({ItemModel? existing}) async {
    final isEdit = existing != null;
    final kodeCtrl = TextEditingController(text: existing?.kodePart ?? '');
    final namaCtrl = TextEditingController(text: existing?.namaItem ?? '');
    final satuanCtrl = TextEditingController(text: existing?.satuan ?? 'pcs');
    final rasioCtrl = TextEditingController(
      text: existing != null ? existing.rasioKonversi.toString() : '0.5',
    );
    final tolCtrl = TextEditingController(
      text: existing != null ? existing.toleranceLossPct.toString() : '2',
    );
    String tipe = existing?.tipe ?? 'FG';
    PreparedEvidencePhoto? pickedPhoto;
    bool removeExistingPhoto = false;
    bool saving = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text(isEdit ? 'Ubah Data Barang' : 'Tambah Barang Baru'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Preview & pemilih foto opsional
                if (pickedPhoto != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.memory(
                      pickedPhoto!.bytes,
                      height: 120,
                      fit: BoxFit.cover,
                    ),
                  )
                else if (isEdit &&
                    !removeExistingPhoto &&
                    existing.fotoUrl != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.network(
                      existing.fotoUrl!,
                      height: 120,
                      fit: BoxFit.cover,
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: saving
                            ? null
                            : () async {
                                final p = await _photoService.pickAndCompress(
                                  source: ImageSource.camera,
                                );
                                if (p != null) {
                                  setDlgState(() {
                                    pickedPhoto = p;
                                    removeExistingPhoto = false;
                                  });
                                }
                              },
                        icon: const Icon(Icons.camera_alt_outlined, size: 18),
                        label: const Text('Kamera',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: saving
                            ? null
                            : () async {
                                final p = await _photoService.pickAndCompress(
                                  source: ImageSource.gallery,
                                );
                                if (p != null) {
                                  setDlgState(() {
                                    pickedPhoto = p;
                                    removeExistingPhoto = false;
                                  });
                                }
                              },
                        icon: const Icon(Icons.photo_outlined, size: 18),
                        label: const Text('Galeri',
                            style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ),
                if (pickedPhoto != null ||
                    (isEdit &&
                        !removeExistingPhoto &&
                        existing.fotoUrl != null))
                  TextButton(
                    onPressed: saving
                        ? null
                        : () => setDlgState(() {
                              pickedPhoto = null;
                              removeExistingPhoto = true;
                            }),
                    child: const Text(
                      'Hapus Foto (Opsional)',
                      style: TextStyle(color: AppColors.danger, fontSize: 12),
                    ),
                  ),
                const SizedBox(height: 8),
                if (!isEdit) ...[
                  TextField(
                    controller: kodeCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Kode Part (mis. FG-BRK-002)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: tipe,
                    isExpanded: true,
                    decoration:
                        const InputDecoration(labelText: 'Jenis Barang'),
                    items: const [
                      DropdownMenuItem(
                        value: 'RAW',
                        child: Text('RAW — Bahan Mentah'),
                      ),
                      DropdownMenuItem(
                        value: 'FG',
                        child: Text('FG — Barang Jadi / Produk'),
                      ),
                    ],
                    onChanged: (v) {
                      setDlgState(() {
                        tipe = v ?? 'FG';
                        if (tipe == 'RAW') {
                          satuanCtrl.text = 'kg';
                          rasioCtrl.text = '1';
                          tolCtrl.text = '0';
                        } else {
                          satuanCtrl.text = 'pcs';
                          rasioCtrl.text = '0.5';
                          tolCtrl.text = '2';
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: namaCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Barang / Produk',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: satuanCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Satuan (kg / pcs)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: rasioCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Rasio Konversi (RAW per 1 FG)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: tolCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Toleransi Susut (%)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final nama = namaCtrl.text.trim();
                      final satuan = satuanCtrl.text.trim();
                      final rasio =
                          double.tryParse(rasioCtrl.text.replaceAll(',', '.'));
                      final tol =
                          double.tryParse(tolCtrl.text.replaceAll(',', '.'));
                      if (nama.isEmpty ||
                          satuan.isEmpty ||
                          rasio == null ||
                          rasio <= 0 ||
                          tol == null ||
                          tol < 0 ||
                          tol > 100) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Periksa kembali nama, satuan, rasio, dan toleransi.',
                            ),
                          ),
                        );
                        return;
                      }

                      setDlgState(() => saving = true);
                      try {
                        String? uploadedFotoPath;
                        if (pickedPhoto != null) {
                          uploadedFotoPath =
                              await _photoService.uploadItemPhoto(
                            api: widget.api,
                            photo: pickedPhoto!,
                          );
                        }

                        if (isEdit) {
                          await widget.api.updateItem(existing.id, {
                            'nama_item': nama,
                            'satuan': satuan,
                            'rasio_konversi': rasio,
                            'tolerance_loss_pct': tol,
                            if (uploadedFotoPath != null)
                              'foto_item': uploadedFotoPath
                            else if (removeExistingPhoto)
                              'foto_item': null,
                          });
                        } else {
                          await widget.api.createItem({
                            'kode_part': kodeCtrl.text.trim(),
                            'nama_item': nama,
                            'tipe': tipe,
                            'satuan': satuan,
                            'rasio_konversi': rasio,
                            'tolerance_loss_pct': tol,
                            if (uploadedFotoPath != null)
                              'foto_item': uploadedFotoPath,
                          });
                        }
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } on ApiException catch (e) {
                        if (ctx.mounted) {
                          ScaffoldMessenger.of(ctx)
                              .showSnackBar(SnackBar(content: Text(e.message)));
                        }
                      } finally {
                        if (ctx.mounted) setDlgState(() => saving = false);
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) _load();
  }

  Future<void> _showAddUserDialog() async {
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final lokasiCtrl = TextEditingController();
    String role = 'penerima';

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: const Text('Tambah Akun Baru'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(labelText: 'Username'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: passCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Kata Sandi (min. 8 karakter)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nama Lengkap'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Peran (Role)'),
                  items: const [
                    DropdownMenuItem(
                        value: 'pengirim', child: Text('Pengirim')),
                    DropdownMenuItem(
                        value: 'penerima', child: Text('Penerima')),
                    DropdownMenuItem(
                        value: 'leader', child: Text('Leader QCC')),
                  ],
                  onChanged: (v) => setDlgState(() => role = v ?? 'penerima'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: lokasiCtrl,
                  decoration: const InputDecoration(labelText: 'Lokasi / Line'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await widget.api.createUser({
                    'username': userCtrl.text.trim(),
                    'password': passCtrl.text,
                    'name': nameCtrl.text.trim(),
                    'role': role,
                    'lokasi': lokasiCtrl.text.trim(),
                  });
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } on ApiException catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx)
                        .showSnackBar(SnackBar(content: Text(e.message)));
                  }
                }
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final visibleItems = _itemTypeFilter == 'ALL'
        ? _items
        : _items.where((i) => i.tipe == _itemTypeFilter).toList();

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: const Text('Katalog Barang & Akun')),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 78),
        child: FloatingActionButton.extended(
          backgroundColor: AppColors.charcoal,
          foregroundColor: Colors.white,
          onPressed: _section == 'ITEMS'
              ? () => _showItemDialog()
              : _showAddUserDialog,
          icon: const Icon(Icons.add),
          label: Text(_section == 'ITEMS' ? 'Tambah Barang' : 'Tambah Akun'),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'ITEMS',
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: Text('Katalog (${_items.length})'),
                ),
                ButtonSegment(
                  value: 'USERS',
                  icon: const Icon(Icons.people_outline),
                  label: Text('Akun (${_users.length})'),
                ),
              ],
              selected: {_section},
              onSelectionChanged: (s) => setState(() => _section = s.first),
            ),
          ),
          if (_section == 'ITEMS')
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
              child: Row(
                children: [
                  for (final f in const [
                    ('ALL', 'Semua'),
                    ('RAW', 'Bahan RAW'),
                    ('FG', 'Produk FG'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(f.$2),
                        selected: _itemTypeFilter == f.$1,
                        selectedColor: AppColors.emeraldSoft,
                        onSelected: (_) =>
                            setState(() => _itemTypeFilter = f.$1),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.emerald,
              onRefresh: () => _load(forceRefresh: true),
              child: _loading
                  ? const Center(
                      child:
                          CircularProgressIndicator(color: AppColors.emerald),
                    )
                  : _error != null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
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
                      : _section == 'ITEMS'
                          ? GridView.builder(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 4, 16, 150),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 2,
                                mainAxisSpacing: 12,
                                crossAxisSpacing: 12,
                                childAspectRatio: 0.78,
                              ),
                              itemCount: visibleItems.length,
                              itemBuilder: (_, idx) {
                                final item = visibleItems[idx];
                                final isRaw = item.tipe == 'RAW';
                                return SoftCard(
                                  padding: const EdgeInsets.all(10),
                                  radius: 20,
                                  onTap: () => _showItemDialog(existing: item),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Stack(
                                        children: [
                                          ItemThumbnail(
                                            item: item,
                                            height: 92,
                                            radius: 14,
                                          ),
                                          Positioned(
                                            top: 6,
                                            left: 6,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 3,
                                              ),
                                              decoration: BoxDecoration(
                                                color: isRaw
                                                    ? AppColors.lime
                                                    : AppColors.emerald,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: Text(
                                                item.tipe,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                          ),
                                          if (!item.isActive)
                                            Positioned(
                                              top: 6,
                                              right: 6,
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: Colors.black54,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: const Text(
                                                  'Nonaktif',
                                                  style: TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 9,
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        item.namaItem,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                          color: AppColors.textDark,
                                          height: 1.2,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${item.kodePart} • ${item.satuan}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: AppColors.textMuted,
                                        ),
                                      ),
                                      const Spacer(),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              isRaw
                                                  ? 'Bahan Baku'
                                                  : 'Rasio ${item.rasioKonversi}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.emerald,
                                              ),
                                            ),
                                          ),
                                          SizedBox(
                                            height: 28,
                                            child: Switch(
                                              value: item.isActive,
                                              materialTapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              onChanged: (val) async {
                                                await widget.api.updateItem(
                                                  item.id,
                                                  {'is_active': val},
                                                );
                                                _load();
                                              },
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                );
                              },
                            )
                          : ListView.separated(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 6, 16, 150),
                              itemCount: _users.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 10),
                              itemBuilder: (_, idx) {
                                final u = _users[idx];
                                return SoftCard(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  child: Row(
                                    children: [
                                      const CircleAvatar(
                                        backgroundColor: AppColors.emeraldSoft,
                                        child: Icon(
                                          Icons.person_outline,
                                          color: AppColors.emerald,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              u.name,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14.5,
                                              ),
                                            ),
                                            Text(
                                              '${u.username} • ${roleLabel(u.role)}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textMuted,
                                              ),
                                            ),
                                            Text(
                                              u.lokasi ?? '-',
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                color: AppColors.textMuted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Switch(
                                        value: u.isActive,
                                        onChanged: (val) async {
                                          await widget.api.updateUser(
                                            u.id,
                                            {'is_active': val},
                                          );
                                          _load();
                                        },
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
