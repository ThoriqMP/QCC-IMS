import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

/// Penyimpanan draf lokal saat sinyal gudang/pabrik lemah.
/// Setiap draf mengikat `Idempotency-Key` persisten agar retry aman dari duplikasi.
class DraftStore {
  static const _kDraftsKey = 'qcc_offline_drafts_v1';

  Future<List<OfflineDraftModel>> listDrafts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kDraftsKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => OfflineDraftModel.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  Future<void> addDraft(OfflineDraftModel draft) async {
    final items = await listDrafts();
    items.removeWhere((d) => d.idempotencyKey == draft.idempotencyKey);
    items.insert(0, draft);
    await _saveAll(items);
  }

  Future<void> removeDraft(String id) async {
    final items = await listDrafts();
    items.removeWhere((d) => d.id == id);
    await _saveAll(items);
  }

  Future<void> _saveAll(List<OfflineDraftModel> items) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kDraftsKey,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }
}
