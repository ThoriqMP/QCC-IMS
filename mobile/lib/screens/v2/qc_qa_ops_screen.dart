import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import '../../models/v2_models.dart';
import '../../services/api_client.dart';
import '../../services/photo_service.dart';
import '../../theme/app_theme.dart';
import 'v2_part_picker.dart';

/// Modal Form Inspeksi QC Multi-Bucket (`BEFORE` -> `AFTER_CEK`, `PENDING`, `NG`, `HATSU`)
/// 100% berbasis Card (tanpa dropdown!) agar nyaman disentuh di layar HP.
Future<void> showQcInspectionSheet(
  BuildContext context, {
  required ApiClient api,
  required List<DailyPartStockModel> stockRows,
  DailyPartStockModel? initialPart,
}) async {
  final available = stockRows.where((r) => r.beforePcs > 0).toList();
  if (available.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Belum ada saldo BEFORE untuk diinspeksi QC.'),
      ),
    );
    return;
  }

  List<DefectCategoryModel> defects = [];
  try {
    defects = await api.listDefectCategories();
  } catch (_) {}

  if (!context.mounted) return;

  DailyPartStockModel selectedPart =
      initialPart != null && initialPart.beforePcs > 0
          ? initialPart
          : available.first;
  int shift = 1;
  String? defectId = defects.isNotEmpty ? defects.first.id : null;
  final okCtrl = TextEditingController(text: '0');
  final pendingCtrl = TextEditingController(text: '0');
  final ngCtrl = TextEditingController(text: '0');
  final hatsuCtrl = TextEditingController(text: '0');
  final noteCtrl = TextEditingController();
  final photoService = PhotoService();
  PreparedEvidencePhoto? photo;
  bool submitting = false;
  final idempotencyKey = const Uuid().v4();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final okQty = int.tryParse(okCtrl.text) ?? 0;
        final pndQty = int.tryParse(pendingCtrl.text) ?? 0;
        final ngQty = int.tryParse(ngCtrl.text) ?? 0;
        final htsQty = int.tryParse(hatsuCtrl.text) ?? 0;
        final totalChecked = okQty + pndQty + ngQty + htsQty;
        final needPhoto = ngQty > 0 || pndQty > 0;

        return Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            16,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.borderSoft,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Input Inspeksi QC Finish Good',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                PartSelectionCard(
                  label: 'Part FG (Saldo BEFORE)',
                  code: selectedPart.internalCode,
                  partName: selectedPart.partName,
                  partNo: selectedPart.partNo,
                  badgeText: 'BEFORE: ${selectedPart.beforePcs} pcs',
                  onTap: () async {
                    final picked = await pickStockPartCard(
                      ctx,
                      title: 'Pilih Part untuk Inspeksi QC',
                      items: available,
                      selectedPartId: selectedPart.partId,
                      badgeBuilder: (p) => '${p.beforePcs} pcs',
                    );
                    if (picked != null) setS(() => selectedPart = picked);
                  },
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text(
                      'Shift:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 10),
                    for (final s in const [1, 2, 3])
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('Shift $s'),
                          selected: shift == s,
                          selectedColor: AppColors.emeraldSoft,
                          onSelected: (_) => setS(() => shift = s),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: okCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setS(() {}),
                              decoration: const InputDecoration(
                                labelText: 'OK (AFTER CEK)',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: pendingCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setS(() {}),
                              decoration: const InputDecoration(
                                labelText: 'PENDING (Hold)',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: ngCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setS(() {}),
                              decoration: const InputDecoration(
                                labelText: 'NG (Reject)',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: TextField(
                              controller: hatsuCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setS(() {}),
                              decoration: const InputDecoration(
                                labelText: 'HATSU (Blm Std)',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Total dicek: $totalChecked / ${selectedPart.beforePcs} pcs di BEFORE',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: totalChecked > selectedPart.beforePcs
                                ? AppColors.danger
                                : AppColors.emerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (ngQty > 0 && defects.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Pilih Kategori Defect (Wajib untuk NG)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.danger,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: defects.map((d) {
                      final active = defectId == d.id;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => setS(() => defectId = d.id),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color:
                                active ? AppColors.dangerSoft : AppColors.card,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: active
                                  ? AppColors.danger
                                  : AppColors.borderSoft,
                              width: active ? 1.5 : 1,
                            ),
                          ),
                          child: Text(
                            d.name,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: active
                                  ? AppColors.danger
                                  : AppColors.textDark,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: InputDecoration(
                    labelText: (pndQty > 0 || htsQty > 0)
                        ? 'Catatan Temuan (Wajib untuk PENDING/HATSU)'
                        : 'Catatan (Opsional)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: submitting
                      ? null
                      : () async {
                          final p = await photoService.pickAndCompress(
                            source: ImageSource.camera,
                          );
                          if (p != null) setS(() => photo = p);
                        },
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: Text(
                    photo == null
                        ? (needPhoto
                            ? 'Ambil Foto Bukti (Wajib)'
                            : 'Ambil Foto (Opsional)')
                        : 'Foto siap (${photo!.sizeKb} KB)',
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: submitting ||
                          totalChecked <= 0 ||
                          totalChecked > selectedPart.beforePcs
                      ? null
                      : () async {
                          if (needPhoto && photo == null) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Foto bukti wajib dilampirkan untuk NG atau PENDING.',
                                ),
                              ),
                            );
                            return;
                          }
                          setS(() => submitting = true);
                          try {
                            String? photoPath;
                            if (photo != null) {
                              photoPath = await photoService.uploadV2Photo(
                                api: api,
                                category: 'qc-evidence',
                                photo: photo!,
                              );
                            }
                            await api.postMutation(
                              '/api/qc-inspections',
                              {
                                'part_id': selectedPart.partId,
                                'shift': shift,
                                'qty_ok': okQty,
                                'qty_pending': pndQty,
                                'qty_ng': ngQty,
                                'qty_hatsu': htsQty,
                                if (ngQty > 0 && defectId != null)
                                  'defect_category_id': defectId,
                                if (noteCtrl.text.trim().isNotEmpty)
                                  'catatan': noteCtrl.text.trim(),
                                if (photoPath != null) 'foto_bukti': photoPath,
                              },
                              idempotencyKey: idempotencyKey,
                            );
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Hasil inspeksi QC berhasil disimpan.',
                                  ),
                                ),
                              );
                            }
                          } on ApiException catch (e) {
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(content: Text(e.message)),
                              );
                            }
                          } finally {
                            if (ctx.mounted) setS(() => submitting = false);
                          }
                        },
                  child: Text(submitting ? 'Menyimpan...' : 'Simpan Hasil QC'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Modal Approval Leader atas barang di bucket `PENDING` (sortir 100%)
/// atau `HATSU` (OK belum standar pabrik).
Future<void> showLeaderResolveSheet(
  BuildContext context, {
  required ApiClient api,
  required DailyPartStockModel part,
}) async {
  String sourceBucket = part.pendingPcs > 0 ? 'PENDING' : 'HATSU';
  final okCtrl = TextEditingController(text: '0');
  final reworkCtrl = TextEditingController(text: '0');
  final ngCtrl = TextEditingController(text: '0');
  final noteCtrl = TextEditingController();
  bool submitting = false;
  final idempotencyKey = const Uuid().v4();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final maxQty =
            sourceBucket == 'PENDING' ? part.pendingPcs : part.hatsuPcs;
        final qOk = int.tryParse(okCtrl.text) ?? 0;
        final qRw = int.tryParse(reworkCtrl.text) ?? 0;
        final qNg = int.tryParse(ngCtrl.text) ?? 0;
        final total = qOk + qRw + qNg;

        return Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            16,
            18,
            MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.borderSoft,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Approval Leader — ${part.partName}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    if (part.pendingPcs > 0)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('PENDING (${part.pendingPcs})'),
                          selected: sourceBucket == 'PENDING',
                          selectedColor: AppColors.amberSoft,
                          onSelected: (_) =>
                              setS(() => sourceBucket = 'PENDING'),
                        ),
                      ),
                    if (part.hatsuPcs > 0)
                      ChoiceChip(
                        label: Text('HATSU (${part.hatsuPcs})'),
                        selected: sourceBucket == 'HATSU',
                        selectedColor: AppColors.limeSoft,
                        onSelected: (_) => setS(() => sourceBucket = 'HATSU'),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                SoftCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: okCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setS(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Release OK',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: reworkCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setS(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Rework',
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: ngCtrl,
                              keyboardType: TextInputType.number,
                              onChanged: (_) => setS(() {}),
                              decoration: const InputDecoration(
                                labelText: 'Scrap NG',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Total diputuskan: $total / $maxQty pcs di $sourceBucket',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: total > maxQty
                                ? AppColors.danger
                                : AppColors.emerald,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan Keputusan Leader (Wajib min. 5 huruf)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton(
                  onPressed: submitting || total <= 0 || total > maxQty
                      ? null
                      : () async {
                          if (noteCtrl.text.trim().length < 5) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Catatan keputusan Leader minimal 5 karakter.',
                                ),
                              ),
                            );
                            return;
                          }
                          setS(() => submitting = true);
                          try {
                            await api.postMutation(
                              '/api/qc-inspections/resolve-bucket',
                              {
                                'part_id': part.partId,
                                'source_bucket': sourceBucket,
                                'qty_to_after_cek': qOk,
                                'qty_to_before': qRw,
                                'qty_to_ng': qNg,
                                'catatan': noteCtrl.text.trim(),
                              },
                              idempotencyKey: idempotencyKey,
                            );
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Keputusan Leader berhasil disimpan.',
                                  ),
                                ),
                              );
                            }
                          } on ApiException catch (e) {
                            if (ctx.mounted) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                SnackBar(content: Text(e.message)),
                              );
                            }
                          } finally {
                            if (ctx.mounted) setS(() => submitting = false);
                          }
                        },
                  child: Text(submitting ? 'Memproses...' : 'Simpan Keputusan'),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Modal Penerbitan & Cetak PDF Label QA PASS (50x50 mm thermal) — 100% Card Picker.
Future<void> showQaLabelSheet(
  BuildContext context, {
  required ApiClient api,
  required List<DailyPartStockModel> stockRows,
  DailyPartStockModel? initialPart,
}) async {
  final ready = stockRows.where((r) => r.afterCekPcs > 0).toList();
  if (ready.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Belum ada saldo AFTER CEK yang siap dilabel QA.'),
      ),
    );
    return;
  }

  DailyPartStockModel selectedPart =
      initialPart != null && initialPart.afterCekPcs > 0
          ? initialPart
          : ready.first;
  final qtyCtrl = TextEditingController(text: '${selectedPart.lotSize}');
  int shift = 1;
  bool submitting = false;
  final idempotencyKey = const Uuid().v4();

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.bg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          16,
          18,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderSoft,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Terbitkan Label QA Pass (50×50 mm)',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              PartSelectionCard(
                label: 'Part FG (Saldo AFTER CEK)',
                code: selectedPart.internalCode,
                partName: selectedPart.partName,
                partNo: selectedPart.partNo,
                badgeText: 'Ready: ${selectedPart.afterCekPcs} pcs',
                onTap: () async {
                  final picked = await pickStockPartCard(
                    ctx,
                    title: 'Pilih Part Siap Label QA',
                    items: ready,
                    selectedPartId: selectedPart.partId,
                    badgeBuilder: (p) => '${p.afterCekPcs} pcs',
                  );
                  if (picked != null) {
                    setS(() {
                      selectedPart = picked;
                      qtyCtrl.text = '${picked.lotSize}';
                    });
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qtyCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText:
                      'Qty Pcs pada Label (maks ${selectedPart.afterCekPcs})',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text(
                    'Shift:',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 10),
                  for (final s in const [1, 2, 3])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('Shift $s'),
                        selected: shift == s,
                        selectedColor: AppColors.emeraldSoft,
                        onSelected: (_) => setS(() => shift = s),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: submitting
                    ? null
                    : () async {
                        final qty = int.tryParse(qtyCtrl.text) ?? 0;
                        if (qty <= 0 || qty > selectedPart.afterCekPcs) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Qty tidak valid atau melebihi AFTER CEK.',
                              ),
                            ),
                          );
                          return;
                        }
                        setS(() => submitting = true);
                        try {
                          final res = await api.postMutation(
                            '/api/qa-labels',
                            {
                              'part_id': selectedPart.partId,
                              'qty_pcs': qty,
                              'shift': shift,
                            },
                            idempotencyKey: idempotencyKey,
                          );
                          final pdfUrl = res['pdf_url'] as String?;
                          final labelNo =
                              (res['qa_label_no'] as String?) ?? 'QA';
                          if (pdfUrl != null) {
                            final bytes = await api.downloadBytes(pdfUrl);
                            final dir = await getTemporaryDirectory();
                            final file = File('${dir.path}/$labelNo.pdf');
                            await file.writeAsBytes(bytes, flush: true);
                            await Share.shareXFiles(
                              [XFile(file.path)],
                              text:
                                  'Label QA PASS $labelNo (${selectedPart.partName})',
                            );
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                        } on ApiException catch (e) {
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(content: Text(e.message)),
                            );
                          }
                        } finally {
                          if (ctx.mounted) setS(() => submitting = false);
                        }
                      },
                icon: const Icon(Icons.print_rounded),
                label: Text(
                  submitting
                      ? 'Menerbitkan...'
                      : 'Terbitkan & Cetak PDF Label QA',
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
