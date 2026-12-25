import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/models.dart';
import '../../models/v2_models.dart';
import '../../services/api_client.dart';
import '../../services/photo_service.dart';
import '../../theme/app_theme.dart';

/// Layar Manajemen Produk / Part FG & Kategori Defect (v2.2).
/// - `leader`: dapat menambah & mengubah jenis produk FG (termasuk Lot Size, Target 3H & foto)
///   serta menambah kategori defect baru.
/// - `qc_operator` / `qa_admin`: dapat melihat katalog produk yang diinspeksi.
class FgPartManagementScreen extends StatefulWidget {
  const FgPartManagementScreen({
    super.key,
    required this.api,
    required this.user,
  });

  final ApiClient api;
  final UserModel user;

  @override
  State<FgPartManagementScreen> createState() => _FgPartManagementScreenState();
}

class _FgPartManagementScreenState extends State<FgPartManagementScreen> {
  final _searchCtrl = TextEditingController();
  int _tab = 0; // 0 = Produk FG, 1 = Kategori Defect
  bool _loading = true;
  String? _error;
  List<FgPartModel> _parts = [];
  List<DefectCategoryModel> _defects = [];

  bool get _canEdit => widget.user.role == 'leader';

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
      final results = await Future.wait([
        widget.api.listFgParts(
          search: _searchCtrl.text.trim(),
          forceRefresh: forceRefresh,
        ),
        widget.api.listDefectCategories(forceRefresh: forceRefresh),
      ]);
      if (!mounted) return;
      setState(() {
        _parts = results[0] as List<FgPartModel>;
        _defects = results[1] as List<DefectCategoryModel>;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal memuat data master produk.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openPartForm({FgPartModel? existing}) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _FgPartFormPage(
          api: widget.api,
          existing: existing,
        ),
      ),
    );
    if (saved == true) _load(forceRefresh: true);
  }

  Future<void> _openAddDefectDialog() async {
    final codeCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    bool saving = false;
    String? err;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Tambah Kategori Defect'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (err != null) ...[
                Text(err!, style: const TextStyle(color: AppColors.danger)),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Kode (cth: FLASHING)',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Defect (cth: Sisa Flashing)',
                  isDense: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (codeCtrl.text.trim().length < 2 ||
                          nameCtrl.text.trim().length < 2) {
                        setS(() => err = 'Kode & nama defect wajib diisi.');
                        return;
                      }
                      setS(() {
                        saving = true;
                        err = null;
                      });
                      try {
                        await widget.api.createDefectCategory(
                          code: codeCtrl.text,
                          name: nameCtrl.text,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        _load(forceRefresh: true);
                      } on ApiException catch (e) {
                        setS(() => err = e.message);
                      } finally {
                        if (ctx.mounted) setS(() => saving = false);
                      }
                    },
              child: Text(saving ? 'Menyimpan...' : 'Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('Manajemen Produk FG'),
      ),
      floatingActionButton: _canEdit
          ? FloatingActionButton.extended(
              onPressed: _tab == 0
                  ? () => _openPartForm()
                  : () => _openAddDefectDialog(),
              backgroundColor: AppColors.emerald,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: Text(_tab == 0 ? 'Tambah Produk' : 'Tambah Defect'),
            )
          : null,
      body: RefreshIndicator(
        color: AppColors.emerald,
        onRefresh: () => _load(forceRefresh: true),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 96),
          children: [
            // Switcher 2 Tab: Produk FG & Kategori Defect
            Row(
              children: [
                Expanded(
                  child: _TabPill(
                    label: 'Produk FG (${_parts.length})',
                    selected: _tab == 0,
                    onTap: () => setState(() => _tab = 0),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _TabPill(
                    label: 'Kategori Defect (${_defects.length})',
                    selected: _tab == 1,
                    onTap: () => setState(() => _tab = 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            if (_tab == 0) ...[
              Container(
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: TextField(
                  controller: _searchCtrl,
                  onSubmitted: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: 'Cari CODE, Part No, atau Nama Produk...',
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
              const SizedBox(height: 12),
            ],

            if (_loading && _parts.isEmpty)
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
            else if (_tab == 0)
              ..._parts.map(
                (p) => Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: SoftCard(
                    padding: const EdgeInsets.all(14),
                    radius: 18,
                    onTap: _canEdit ? () => _openPartForm(existing: p) : null,
                    child: Row(
                      children: [
                        if (p.fotoUrl != null)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.network(
                              p.fotoUrl!,
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                            ),
                          )
                        else
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: p.isActive
                                  ? AppColors.emeraldSoft
                                  : AppColors.bg,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              p.internalCode ?? '-',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                color: p.isActive
                                    ? AppColors.emerald
                                    : AppColors.textMuted,
                              ),
                            ),
                          ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      p.partName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                  ),
                                  if (!p.isActive)
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.dangerSoft,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text(
                                        'Nonaktif',
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: AppColors.danger,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              Text(
                                '${p.partNo} • Lot ${p.lotSize} pcs/box • Target 3H: ${p.target3dQty}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                              if (p.displayAlias != null &&
                                  p.displayAlias!.isNotEmpty)
                                Text(
                                  'Alias SJ: ${p.displayAlias}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppColors.moss,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (_canEdit)
                          const Icon(
                            Icons.edit_outlined,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                      ],
                    ),
                  ),
                ),
              )
            else
              ..._defects.map(
                (d) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SoftCard(
                    padding: const EdgeInsets.all(14),
                    radius: 16,
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.dangerSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            d.code,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 11.5,
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            d.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FgPartFormPage extends StatefulWidget {
  const _FgPartFormPage({required this.api, this.existing});

  final ApiClient api;
  final FgPartModel? existing;

  @override
  State<_FgPartFormPage> createState() => _FgPartFormPageState();
}

class _FgPartFormPageState extends State<_FgPartFormPage> {
  late TextEditingController _codeCtrl;
  late TextEditingController _partNoCtrl;
  late TextEditingController _nameCtrl;
  late TextEditingController _aliasCtrl;
  late TextEditingController _lotCtrl;
  late TextEditingController _targetCtrl;
  late TextEditingController _sortCtrl;
  late bool _isActive;
  PreparedEvidencePhoto? _pickedPhoto;
  final _photoService = PhotoService();
  bool _saving = false;
  String? _inlineError;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _codeCtrl = TextEditingController(text: e?.internalCode ?? '');
    _partNoCtrl = TextEditingController(text: e?.partNo ?? '');
    _nameCtrl = TextEditingController(text: e?.partName ?? '');
    _aliasCtrl = TextEditingController(text: e?.displayAlias ?? '');
    _lotCtrl = TextEditingController(text: '${e?.lotSize ?? 40}');
    _targetCtrl = TextEditingController(text: '${e?.target3dQty ?? 0}');
    _sortCtrl = TextEditingController(text: '${e?.sortOrder ?? 99}');
    _isActive = e?.isActive ?? true;
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _partNoCtrl.dispose();
    _nameCtrl.dispose();
    _aliasCtrl.dispose();
    _lotCtrl.dispose();
    _targetCtrl.dispose();
    _sortCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final partNo = _partNoCtrl.text.trim();
    final name = _nameCtrl.text.trim();
    final lot = int.tryParse(_lotCtrl.text) ?? 0;
    final target = int.tryParse(_targetCtrl.text) ?? 0;
    final sortOrder = int.tryParse(_sortCtrl.text) ?? 99;

    if (partNo.length < 2 || name.length < 2) {
      setState(() => _inlineError = 'Part No dan Nama Produk wajib diisi.');
      return;
    }
    if (lot <= 0) {
      setState(() => _inlineError = 'Lot Size (pcs/box) harus lebih dari 0.');
      return;
    }

    setState(() {
      _saving = true;
      _inlineError = null;
    });
    try {
      String? photoPath = widget.existing?.fotoPart;
      if (_pickedPhoto != null) {
        photoPath = await _photoService.uploadV2Photo(
          api: widget.api,
          category: 'fg-part',
          photo: _pickedPhoto!,
        );
      }

      final payload = <String, dynamic>{
        'internal_code':
            _codeCtrl.text.trim().isEmpty ? null : _codeCtrl.text.trim(),
        'part_no': partNo,
        'part_name': name,
        'display_alias':
            _aliasCtrl.text.trim().isEmpty ? null : _aliasCtrl.text.trim(),
        'lot_size': lot,
        'target_3d_qty': target < 0 ? 0 : target,
        'sort_order': sortOrder > 0 ? sortOrder : 99,
        if (photoPath != null) 'foto_part': photoPath,
        if (_isEdit) 'is_active': _isActive,
      };

      if (_isEdit) {
        await widget.api.updateFgPart(widget.existing!.id, payload);
      } else {
        await widget.api.createFgPart(payload);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEdit
                ? 'Produk FG berhasil diperbarui.'
                : 'Jenis produk FG baru berhasil ditambahkan.',
          ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) setState(() => _inlineError = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text(_isEdit ? 'Edit Produk FG' : 'Tambah Jenis Produk FG'),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
              children: [
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _codeCtrl,
                              decoration: const InputDecoration(
                                labelText: 'CODE Internal (cth: 153)',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _sortCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Urutan Tampil',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _partNoCtrl,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (_) => setState(() => _inlineError = null),
                        decoration: const InputDecoration(
                          labelText:
                              'Part No Resmi (Wajib, cth: AE160881-0040)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _nameCtrl,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (_) => setState(() => _inlineError = null),
                        decoration: const InputDecoration(
                          labelText:
                              'Nama Produk FG (Wajib, cth: FRAME END 0040)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _aliasCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Alias di Surat Jalan (Opsional)',
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _lotCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) =>
                                  setState(() => _inlineError = null),
                              decoration: const InputDecoration(
                                labelText: 'Lot Size (Pcs/Box)',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: _targetCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Target 3 Hari (Pcs)',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_isEdit) ...[
                        const SizedBox(height: 6),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Produk Aktif (tampil di daftar inspeksi)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          value: _isActive,
                          onChanged: (v) => setState(() => _isActive = v),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Foto Produk (Opsional)',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_pickedPhoto != null) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Image.memory(
                            _pickedPhoto!.bytes,
                            height: 130,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final p = await _photoService.pickAndCompress(
                                  source: ImageSource.camera,
                                );
                                if (p != null) setState(() => _pickedPhoto = p);
                              },
                              icon: const Icon(Icons.camera_alt_rounded,
                                  size: 18),
                              label: const Text('Kamera'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                final p = await _photoService.pickAndCompress(
                                  source: ImageSource.gallery,
                                );
                                if (p != null) setState(() => _pickedPhoto = p);
                              },
                              icon: const Icon(Icons.photo_library_rounded,
                                  size: 18),
                              label: const Text('Galeri'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
            decoration: const BoxDecoration(
              color: AppColors.card,
              border: Border(top: BorderSide(color: AppColors.borderSoft)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_inlineError != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      margin: const EdgeInsets.only(bottom: 10),
                      decoration: BoxDecoration(
                        color: AppColors.dangerSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        _inlineError!,
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.save_rounded),
                    label: Text(
                      _saving
                          ? 'Menyimpan...'
                          : (_isEdit
                              ? 'Simpan Perubahan'
                              : 'Simpan Produk Baru'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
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
        padding: const EdgeInsets.symmetric(vertical: 11),
        alignment: Alignment.center,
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
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : AppColors.textDark,
          ),
        ),
      ),
    );
  }
}
