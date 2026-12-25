class UserModel {
  const UserModel({
    required this.id,
    required this.username,
    required this.name,
    required this.role,
    this.lokasi,
    this.isActive = true,
  });

  final String id;
  final String username;
  final String name;
  final String role; // pengirim | penerima | leader
  final String? lokasi;
  final bool isActive;

  factory UserModel.fromJson(Map<String, dynamic> json) => UserModel(
        id: json['id'] as String,
        username: json['username'] as String,
        name: json['name'] as String,
        role: json['role'] as String,
        lokasi: json['lokasi'] as String?,
        isActive: (json['is_active'] as bool?) ?? true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'name': name,
        'role': role,
        'lokasi': lokasi,
        'is_active': isActive,
      };
}

class AppVersionModel {
  const AppVersionModel({
    required this.platform,
    required this.versionName,
    required this.versionCode,
    required this.minVersionCode,
    required this.downloadUrl,
    this.releaseNotes,
    this.legacyRawFgEnabled = false,
  });

  final String platform;
  final String versionName;
  final int versionCode;
  final int minVersionCode;
  final String downloadUrl;
  final String? releaseNotes;
  final bool legacyRawFgEnabled;

  bool needsForceUpdate(int installedCode) => installedCode < minVersionCode;
  bool hasSoftUpdate(int installedCode) =>
      installedCode >= minVersionCode && installedCode < versionCode;

  factory AppVersionModel.fromJson(Map<String, dynamic> json) {
    final features = json['features'] as Map<String, dynamic>?;
    return AppVersionModel(
      platform: (json['platform'] as String?) ?? 'android',
      versionName: json['version_name'] as String,
      versionCode: (json['version_code'] as num).toInt(),
      minVersionCode: (json['min_version_code'] as num).toInt(),
      downloadUrl: json['download_url'] as String,
      releaseNotes: json['release_notes'] as String?,
      legacyRawFgEnabled: (features?['legacy_raw_fg'] as bool?) ?? false,
    );
  }
}

class ItemModel {
  const ItemModel({
    required this.id,
    required this.kodePart,
    required this.namaItem,
    required this.tipe,
    required this.satuan,
    required this.rasioKonversi,
    required this.toleranceLossPct,
    required this.isActive,
    this.fotoItem,
    this.fotoUrl,
  });

  final String id;
  final String kodePart;
  final String namaItem;
  final String tipe; // RAW | FG
  final String satuan;
  final double rasioKonversi;
  final double toleranceLossPct;
  final bool isActive;
  final String? fotoItem;
  final String? fotoUrl;

  factory ItemModel.fromJson(Map<String, dynamic> json) => ItemModel(
        id: json['id'] as String,
        kodePart: json['kode_part'] as String,
        namaItem: json['nama_item'] as String,
        tipe: json['tipe'] as String,
        satuan: json['satuan'] as String,
        rasioKonversi: _toDouble(json['rasio_konversi']) ?? 1.0,
        toleranceLossPct: _toDouble(json['tolerance_loss_pct']) ?? 0.0,
        isActive: (json['is_active'] as bool?) ?? true,
        fotoItem: json['foto_item'] as String?,
        fotoUrl: json['foto_url'] as String?,
      );
}

class BatchModel {
  const BatchModel({
    required this.id,
    required this.batchNo,
    required this.qrToken,
    required this.status,
    required this.discrepancyStatus,
    this.discrepancyStage,
    required this.rawKodePart,
    required this.rawNamaItem,
    required this.rawSatuan,
    required this.fgKodePart,
    required this.fgNamaItem,
    required this.fgSatuan,
    required this.rasioKonversi,
    required this.toleranceLossPct,
    required this.qtyKirim,
    this.qtyDiterima,
    this.qtyJadi,
    this.qtyNg,
    this.qtySisa,
    this.qtyTerimaBalik,
    this.totalRawTerhitung,
    this.selisihRaw,
    this.batasToleransiRaw,
    this.yieldPct,
    this.leadTimeJam,
    required this.elapsedJam,
    required this.isOverdue,
    required this.sentAt,
    required this.dueAt,
    this.catatan,
    this.createdByName,
    this.createdByLokasi,
    this.requestedByName,
    this.requestedByLokasi,
    this.receivedByName,
    this.receivedByLokasi,
    this.processedByName,
    this.processedByLokasi,
    this.returnedByName,
    this.returnedByLokasi,
    this.closedByName,
    this.closedByLokasi,
  });

  final String id;
  final String batchNo;
  final String qrToken;
  final String status;
  final String discrepancyStatus;
  final String? discrepancyStage;
  final String rawKodePart;
  final String rawNamaItem;
  final String rawSatuan;
  final String fgKodePart;
  final String fgNamaItem;
  final String fgSatuan;
  final double rasioKonversi;
  final double toleranceLossPct;
  final double qtyKirim;
  final double? qtyDiterima;
  final double? qtyJadi;
  final double? qtyNg;
  final double? qtySisa;
  final double? qtyTerimaBalik;
  final double? totalRawTerhitung;
  final double? selisihRaw;
  final double? batasToleransiRaw;
  final double? yieldPct;
  final double? leadTimeJam;
  final double elapsedJam;
  final bool isOverdue;
  final String sentAt;
  final String dueAt;
  final String? catatan;
  final String? createdByName;
  final String? createdByLokasi;
  final String? requestedByName;
  final String? requestedByLokasi;
  final String? receivedByName;
  final String? receivedByLokasi;
  final String? processedByName;
  final String? processedByLokasi;
  final String? returnedByName;
  final String? returnedByLokasi;
  final String? closedByName;
  final String? closedByLokasi;

  /// Ringkasan singkat "siapa & dari mana" untuk kartu daftar batch.
  String get originSummary {
    if (status == 'REQUESTED') {
      final name = requestedByName ?? createdByName ?? '-';
      final loc = requestedByLokasi ?? createdByLokasi;
      return loc != null && loc.isNotEmpty
          ? 'Diminta: $name • $loc'
          : 'Diminta: $name';
    }
    final name = createdByName ?? '-';
    final loc = createdByLokasi;
    return loc != null && loc.isNotEmpty ? 'Dari: $name • $loc' : 'Dari: $name';
  }

  String? get receiverSummary {
    if (receivedByName != null && receivedByName!.isNotEmpty) {
      final loc = receivedByLokasi;
      return loc != null && loc.isNotEmpty
          ? 'Ke: $receivedByName • $loc'
          : 'Ke: $receivedByName';
    }
    if (status != 'REQUESTED' &&
        requestedByName != null &&
        requestedByName!.isNotEmpty) {
      final loc = requestedByLokasi;
      return loc != null && loc.isNotEmpty
          ? 'Permintaan: $requestedByName • $loc'
          : 'Permintaan: $requestedByName';
    }
    return null;
  }

  factory BatchModel.fromJson(Map<String, dynamic> json) => BatchModel(
        id: json['id'] as String,
        batchNo: json['batch_no'] as String,
        qrToken: (json['qr_token'] as String?) ?? '',
        status: json['status'] as String,
        discrepancyStatus: (json['discrepancy_status'] as String?) ?? 'NONE',
        discrepancyStage: json['discrepancy_stage'] as String?,
        rawKodePart: (json['raw_kode_part'] as String?) ?? '-',
        rawNamaItem: (json['raw_nama_item'] as String?) ?? '-',
        rawSatuan: (json['raw_satuan'] as String?) ?? 'kg',
        fgKodePart: (json['fg_kode_part'] as String?) ?? '-',
        fgNamaItem: (json['fg_nama_item'] as String?) ?? '-',
        fgSatuan: (json['fg_satuan'] as String?) ?? 'pcs',
        rasioKonversi: _toDouble(json['rasio_konversi']) ?? 1.0,
        toleranceLossPct: _toDouble(json['tolerance_loss_pct']) ?? 0.0,
        qtyKirim: _toDouble(json['qty_kirim']) ?? 0.0,
        qtyDiterima: _toDouble(json['qty_diterima']),
        qtyJadi: _toDouble(json['qty_jadi']),
        qtyNg: _toDouble(json['qty_ng']),
        qtySisa: _toDouble(json['qty_sisa']),
        qtyTerimaBalik: _toDouble(json['qty_terima_balik']),
        totalRawTerhitung: _toDouble(json['total_raw_terhitung']),
        selisihRaw: _toDouble(json['selisih_raw']),
        batasToleransiRaw: _toDouble(json['batas_toleransi_raw']),
        yieldPct: _toDouble(json['yield_pct']),
        leadTimeJam: _toDouble(json['lead_time_jam']),
        elapsedJam: _toDouble(json['elapsed_jam']) ?? 0.0,
        isOverdue: (json['is_overdue'] as bool?) ?? false,
        sentAt: (json['sent_at'] as String?) ?? '',
        dueAt: (json['due_at'] as String?) ?? '',
        catatan: json['catatan'] as String?,
        createdByName: json['created_by_name'] as String?,
        createdByLokasi: json['created_by_lokasi'] as String?,
        requestedByName: json['requested_by_name'] as String?,
        requestedByLokasi: json['requested_by_lokasi'] as String?,
        receivedByName: json['received_by_name'] as String?,
        receivedByLokasi: json['received_by_lokasi'] as String?,
        processedByName: json['processed_by_name'] as String?,
        processedByLokasi: json['processed_by_lokasi'] as String?,
        returnedByName: json['returned_by_name'] as String?,
        returnedByLokasi: json['returned_by_lokasi'] as String?,
        closedByName: json['closed_by_name'] as String?,
        closedByLokasi: json['closed_by_lokasi'] as String?,
      );
}

class MovementLogModel {
  const MovementLogModel({
    required this.id,
    required this.tahap,
    this.qtyInput,
    this.qtyNg,
    this.qtySisa,
    this.actorName,
    this.approverName,
    required this.waktuScan,
    this.catatan,
    this.fotoBukti,
  });

  final String id;
  final String tahap;
  final double? qtyInput;
  final double? qtyNg;
  final double? qtySisa;
  final String? actorName;
  final String? approverName;
  final String waktuScan;
  final String? catatan;
  final String? fotoBukti;

  factory MovementLogModel.fromJson(Map<String, dynamic> json) =>
      MovementLogModel(
        id: json['id'] as String,
        tahap: json['tahap'] as String,
        qtyInput: _toDouble(json['qty_input']),
        qtyNg: _toDouble(json['qty_ng']),
        qtySisa: _toDouble(json['qty_sisa']),
        actorName: json['actor_name'] as String?,
        approverName: json['approver_name'] as String?,
        waktuScan: (json['waktu_scan'] as String?) ?? '',
        catatan: json['catatan'] as String?,
        fotoBukti: json['foto_bukti'] as String?,
      );
}

class DashboardSummaryModel {
  const DashboardSummaryModel({
    required this.totalBatches,
    required this.overdueCount,
    required this.openDiscrepancyCount,
    this.avgLeadTimeJam,
    this.avgYieldPct,
    required this.discrepancyRatePct,
    required this.countsByStatus,
    required this.overdueBatches,
  });

  final int totalBatches;
  final int overdueCount;
  final int openDiscrepancyCount;
  final double? avgLeadTimeJam;
  final double? avgYieldPct;
  final double discrepancyRatePct;
  final Map<String, int> countsByStatus;
  final List<Map<String, dynamic>> overdueBatches;

  factory DashboardSummaryModel.fromJson(Map<String, dynamic> json) {
    final rawCounts = (json['counts_by_status'] as Map<String, dynamic>?) ?? {};
    final counts = rawCounts.map((k, v) => MapEntry(k, (v as num).toInt()));
    final rawOverdue = (json['overdue_batches'] as List<dynamic>?) ?? [];

    return DashboardSummaryModel(
      totalBatches: (json['total_batches'] as num?)?.toInt() ?? 0,
      overdueCount: (json['overdue_count'] as num?)?.toInt() ?? 0,
      openDiscrepancyCount:
          (json['open_discrepancy_count'] as num?)?.toInt() ?? 0,
      avgLeadTimeJam: _toDouble(json['avg_lead_time_jam']),
      avgYieldPct: _toDouble(json['avg_yield_pct']),
      discrepancyRatePct: _toDouble(json['discrepancy_rate_pct']) ?? 0.0,
      countsByStatus: counts,
      overdueBatches: rawOverdue.map((e) => e as Map<String, dynamic>).toList(),
    );
  }
}

class OfflineDraftModel {
  const OfflineDraftModel({
    required this.id,
    required this.label,
    required this.endpointPath,
    required this.idempotencyKey,
    required this.payload,
    required this.createdAtIso,
  });

  final String id;
  final String label;
  final String endpointPath;
  final String idempotencyKey;
  final Map<String, dynamic> payload;
  final String createdAtIso;

  factory OfflineDraftModel.fromJson(Map<String, dynamic> json) =>
      OfflineDraftModel(
        id: json['id'] as String,
        label: json['label'] as String,
        endpointPath: json['endpoint_path'] as String,
        idempotencyKey: json['idempotency_key'] as String,
        payload: Map<String, dynamic>.from(json['payload'] as Map),
        createdAtIso: json['created_at_iso'] as String,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'endpoint_path': endpointPath,
        'idempotency_key': idempotencyKey,
        'payload': payload,
        'created_at_iso': createdAtIso,
      };
}

double? _toDouble(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}
