/// Model Domain QCC-IMS v2.0:
/// Master Part FG, Buku Stok Harian 5 Bucket, Kategori Defect,
/// Inspeksi QC, Label QA Pass (QR 50x50 mm), dan Surat Jalan Masuk/Keluar.

class FgPartModel {
  const FgPartModel({
    required this.id,
    this.internalCode,
    required this.partNo,
    required this.partName,
    this.displayAlias,
    required this.lotSize,
    required this.target3dQty,
    this.fotoPart,
    this.fotoUrl,
    required this.sortOrder,
    this.isActive = true,
  });

  final String id;
  final String? internalCode;
  final String partNo;
  final String partName;
  final String? displayAlias;
  final int lotSize;
  final int target3dQty;
  final String? fotoPart;
  final String? fotoUrl;
  final int sortOrder;
  final bool isActive;

  factory FgPartModel.fromJson(Map<String, dynamic> json) => FgPartModel(
        id: json['id'] as String,
        internalCode: json['internal_code'] as String?,
        partNo: json['part_no'] as String,
        partName: json['part_name'] as String,
        displayAlias: json['display_alias'] as String?,
        lotSize: _asInt(json['lot_size'], 40),
        target3dQty: _asInt(json['target_3d_qty'], 0),
        fotoPart: json['foto_part'] as String?,
        fotoUrl: json['foto_url'] as String?,
        sortOrder: _asInt(json['sort_order'], 999),
        isActive: (json['is_active'] as bool?) ?? true,
      );
}

class DefectCategoryModel {
  const DefectCategoryModel({
    required this.id,
    required this.code,
    required this.name,
  });

  final String id;
  final String code;
  final String name;

  factory DefectCategoryModel.fromJson(Map<String, dynamic> json) =>
      DefectCategoryModel(
        id: json['id'] as String,
        code: json['code'] as String,
        name: json['name'] as String,
      );
}

class DailyPartStockModel {
  const DailyPartStockModel({
    required this.partId,
    required this.sortOrder,
    this.internalCode,
    required this.partNo,
    required this.partName,
    this.displayAlias,
    required this.lotSize,
    required this.target3dQty,
    required this.beforePcs,
    required this.beforeBox,
    required this.afterCekPcs,
    required this.afterCekBox,
    required this.totalPcs,
    required this.qtyBoxOtomatis,
    required this.pendingPcs,
    required this.ngPcs,
    required this.hatsuPcs,
    required this.subTotalAllPcs,
    required this.balanceReady3dPcs,
    required this.balanceReady3dBox,
    required this.balancePipeline3dPcs,
    required this.balancePipeline3dBox,
    this.lastMovementAt,
    this.lastInboundAt,
    this.lastOutboundAt,
    this.lastQcAt,
    required this.beforeBoxInt,
    required this.beforeRemPcs,
    required this.afterCekBoxInt,
    required this.afterCekRemPcs,
    required this.totalBoxOtomatis,
  });

  final String partId;
  final int sortOrder;
  final String? internalCode;
  final String partNo;
  final String partName;
  final String? displayAlias;
  final int lotSize;
  final int target3dQty;
  final int beforePcs;
  final double beforeBox;
  final int afterCekPcs;
  final double afterCekBox;
  final int totalPcs;
  final double qtyBoxOtomatis;
  final int pendingPcs;
  final int ngPcs;
  final int hatsuPcs;
  final int subTotalAllPcs;
  final int balanceReady3dPcs;
  final double balanceReady3dBox;
  final int balancePipeline3dPcs;
  final double balancePipeline3dBox;
  final String? lastMovementAt;
  final String? lastInboundAt;
  final String? lastOutboundAt;
  final String? lastQcAt;
  final int beforeBoxInt;
  final int beforeRemPcs;
  final int afterCekBoxInt;
  final int afterCekRemPcs;
  final double totalBoxOtomatis;

  /// Format ringkas saldo BEFORE: "X Box (Y pcs)" atau "X Box + Z pcs (Y pcs)"
  String get beforeBoxSummary {
    if (beforeRemPcs > 0) {
      return '$beforeBoxInt Box + $beforeRemPcs pcs ($beforePcs pcs)';
    }
    return '$beforeBoxInt Box ($beforePcs pcs)';
  }

  String get afterCekBoxSummary {
    if (afterCekRemPcs > 0) {
      return '$afterCekBoxInt Box + $afterCekRemPcs pcs ($afterCekPcs pcs)';
    }
    return '$afterCekBoxInt Box ($afterCekPcs pcs)';
  }

  factory DailyPartStockModel.fromJson(Map<String, dynamic> json) =>
      DailyPartStockModel(
        partId: json['part_id'] as String,
        sortOrder: _asInt(json['sort_order'], 999),
        internalCode: json['internal_code'] as String?,
        partNo: json['part_no'] as String,
        partName: json['part_name'] as String,
        displayAlias: json['display_alias'] as String?,
        lotSize: _asInt(json['lot_size'], 40),
        target3dQty: _asInt(json['target_3d_qty'], 0),
        beforePcs: _asInt(json['before_pcs'], 0),
        beforeBox: _asDouble(json['before_box']),
        afterCekPcs: _asInt(json['after_cek_pcs'], 0),
        afterCekBox: _asDouble(json['after_cek_box']),
        totalPcs: _asInt(json['total_pcs'], 0),
        qtyBoxOtomatis: _asDouble(json['qty_box_otomatis']),
        pendingPcs: _asInt(json['pending_pcs'], 0),
        ngPcs: _asInt(json['ng_pcs'], 0),
        hatsuPcs: _asInt(json['hatsu_pcs'], 0),
        subTotalAllPcs: _asInt(json['sub_total_all_pcs'], 0),
        balanceReady3dPcs: _asInt(json['balance_ready_3d_pcs'], 0),
        balanceReady3dBox: _asDouble(json['balance_ready_3d_box']),
        balancePipeline3dPcs: _asInt(json['balance_pipeline_3d_pcs'], 0),
        balancePipeline3dBox: _asDouble(json['balance_pipeline_3d_box']),
        lastMovementAt: json['last_movement_at']?.toString(),
        lastInboundAt: json['last_inbound_at']?.toString(),
        lastOutboundAt: json['last_outbound_at']?.toString(),
        lastQcAt: json['last_qc_at']?.toString(),
        beforeBoxInt: _asInt(
          json['before_box_int'],
          _asInt(json['before_pcs'], 0) ~/ _asInt(json['lot_size'], 40),
        ),
        beforeRemPcs: _asInt(
          json['before_rem_pcs'],
          _asInt(json['before_pcs'], 0) % _asInt(json['lot_size'], 40),
        ),
        afterCekBoxInt: _asInt(
          json['after_cek_box_int'],
          _asInt(json['after_cek_pcs'], 0) ~/ _asInt(json['lot_size'], 40),
        ),
        afterCekRemPcs: _asInt(
          json['after_cek_rem_pcs'],
          _asInt(json['after_cek_pcs'], 0) % _asInt(json['lot_size'], 40),
        ),
        totalBoxOtomatis: _asDouble(
          json['total_box_otomatis'] ?? json['qty_box_otomatis'],
        ),
      );
}

class StockSummaryModel {
  const StockSummaryModel({
    required this.totalParts,
    required this.beforePcs,
    required this.afterCekPcs,
    required this.totalPcs,
    required this.totalBox,
    required this.pendingPcs,
    required this.ngPcs,
    required this.hatsuPcs,
    required this.grandTotalPcs,
    required this.deficitReadyParts,
    this.defectRatePct = 0.0,
  });

  final int totalParts;
  final int beforePcs;
  final int afterCekPcs;
  final int totalPcs;
  final double totalBox;
  final int pendingPcs;
  final int ngPcs;
  final int hatsuPcs;
  final int grandTotalPcs;
  final int deficitReadyParts;
  final double defectRatePct;

  factory StockSummaryModel.fromJson(Map<String, dynamic> json) =>
      StockSummaryModel(
        totalParts: _asInt(json['total_parts'], 0),
        beforePcs: _asInt(json['before_pcs'], 0),
        afterCekPcs: _asInt(json['after_cek_pcs'], 0),
        totalPcs: _asInt(json['total_pcs'], 0),
        totalBox: _asDouble(json['total_box']),
        pendingPcs: _asInt(json['pending_pcs'], 0),
        ngPcs: _asInt(json['ng_pcs'], 0),
        hatsuPcs: _asInt(json['hatsu_pcs'], 0),
        grandTotalPcs: _asInt(json['grand_total_pcs'], 0),
        deficitReadyParts: _asInt(json['deficit_ready_parts'], 0),
        defectRatePct: _asDouble(json['defect_rate_pct']),
      );
}

class DeliveryNoteModel {
  const DeliveryNoteModel({
    required this.id,
    required this.sjNo,
    required this.direction,
    this.originType,
    required this.sjDate,
    required this.counterpartyName,
    this.transporterCompany,
    this.vehicleNo,
    this.driverName,
    required this.totalPallet,
    required this.status,
    this.createdByName,
    this.itemCount = 0,
    this.totalPcs = 0,
    this.totalBox = 0.0,
    this.revisionNote,
    this.attachmentPhotoUrl,
  });

  final String id;
  final String sjNo;
  final String direction; // INBOUND | OUTBOUND_REGULER | OUTBOUND_REPLACEMENT
  final String?
      originType; // REGULER_PRO | CUSTOMER_RETURN | REWORK_SORTING | OTHER
  final String sjDate;
  final String counterpartyName;
  final String? transporterCompany;
  final String? vehicleNo;
  final String? driverName;
  final int totalPallet;
  final String status;
  final String? createdByName;
  final int itemCount;
  final int totalPcs;
  final double totalBox;
  final String? revisionNote;
  final String? attachmentPhotoUrl;

  factory DeliveryNoteModel.fromJson(Map<String, dynamic> json) =>
      DeliveryNoteModel(
        id: json['id'] as String,
        sjNo: json['sj_no'] as String,
        direction: json['direction'] as String,
        originType: json['origin_type'] as String?,
        sjDate: (json['sj_date'] ?? '').toString().split('T').first,
        counterpartyName: (json['counterparty_name'] as String?) ?? '-',
        transporterCompany: json['transporter_company'] as String?,
        vehicleNo: json['vehicle_no'] as String?,
        driverName: json['driver_name'] as String?,
        totalPallet: _asInt(json['total_pallet'], 0),
        status: (json['status'] as String?) ?? 'LOCKED',
        createdByName: json['created_by_name'] as String?,
        itemCount: _asInt(json['item_count'], 0),
        totalPcs: _asInt(json['total_pcs'], 0),
        totalBox: _asDouble(json['total_box']),
        revisionNote: json['revision_note'] as String?,
        attachmentPhotoUrl: json['attachment_photo_url'] as String?,
      );
}

class QaLabelModel {
  const QaLabelModel({
    required this.id,
    required this.qaLabelNo,
    required this.qrToken,
    required this.partId,
    required this.partNo,
    required this.partName,
    this.internalCode,
    required this.qtyPcs,
    required this.lotSize,
    required this.shift,
    required this.status,
    required this.labeledAt,
    required this.labeledByName,
    this.voidReason,
  });

  final String id;
  final String qaLabelNo;
  final String qrToken;
  final String partId;
  final String partNo;
  final String partName;
  final String? internalCode;
  final int qtyPcs;
  final int lotSize;
  final int shift;
  final String status; // PRINTED | LOADED | VOID
  final String labeledAt;
  final String labeledByName;
  final String? voidReason;

  factory QaLabelModel.fromJson(Map<String, dynamic> json) => QaLabelModel(
        id: json['id'] as String,
        qaLabelNo: json['qa_label_no'] as String,
        qrToken: (json['qr_token'] as String?) ?? '',
        partId: json['part_id'] as String,
        partNo: (json['part_no'] as String?) ?? '-',
        partName: (json['part_name'] as String?) ?? '-',
        internalCode: json['internal_code'] as String?,
        qtyPcs: _asInt(json['qty_pcs'], 0),
        lotSize: _asInt(json['lot_size'], 40),
        shift: _asInt(json['shift'], 1),
        status: (json['status'] as String?) ?? 'PRINTED',
        labeledAt: (json['labeled_at'] ?? '').toString(),
        labeledByName: (json['labeled_by_name'] as String?) ?? '-',
        voidReason: json['void_reason'] as String?,
      );
}

class StockLedgerEntryModel {
  const StockLedgerEntryModel({
    required this.id,
    required this.bucket,
    required this.qtyPcsDelta,
    required this.refType,
    this.catatan,
    this.fotoBukti,
    this.fotoBuktiList = const [],
    required this.createdAt,
    required this.actorName,
    this.approverName,
  });

  final String id;
  final String bucket;
  final int qtyPcsDelta;
  final String refType;
  final String? catatan;
  final String? fotoBukti;
  final List<String> fotoBuktiList;
  final String createdAt;
  final String actorName;
  final String? approverName;

  List<String> get allPhotos {
    final set = <String>{...fotoBuktiList};
    if (fotoBukti != null && fotoBukti!.isNotEmpty) set.add(fotoBukti!);
    return set.toList();
  }

  factory StockLedgerEntryModel.fromJson(Map<String, dynamic> json) {
    final rawList = (json['foto_bukti_list'] as List<dynamic>?) ?? const [];
    return StockLedgerEntryModel(
      id: json['id'] as String,
      bucket: json['bucket'] as String,
      qtyPcsDelta: _asInt(json['qty_pcs_delta'], 0),
      refType: json['ref_type'] as String,
      catatan: json['catatan'] as String?,
      fotoBukti: json['foto_bukti'] as String?,
      fotoBuktiList: rawList.map((e) => e.toString()).toList(),
      createdAt: (json['created_at'] ?? '').toString(),
      actorName: (json['actor_name'] as String?) ?? '-',
      approverName: json['approver_name'] as String?,
    );
  }
}

class PartDeliveryHistoryModel {
  const PartDeliveryHistoryModel({
    required this.id,
    required this.sjNo,
    required this.direction,
    this.originType,
    required this.sjDate,
    required this.counterpartyName,
    this.transporterCompany,
    this.vehicleNo,
    this.driverName,
    required this.qtyPcs,
    required this.qtyBox,
  });

  final String id;
  final String sjNo;
  final String direction;
  final String? originType;
  final String sjDate;
  final String counterpartyName;
  final String? transporterCompany;
  final String? vehicleNo;
  final String? driverName;
  final int qtyPcs;
  final double qtyBox;

  factory PartDeliveryHistoryModel.fromJson(Map<String, dynamic> json) =>
      PartDeliveryHistoryModel(
        id: json['id'] as String,
        sjNo: json['sj_no'] as String,
        direction: json['direction'] as String,
        sjDate: (json['sj_date'] ?? '').toString(),
        counterpartyName: (json['counterparty_name'] as String?) ?? '-',
        transporterCompany: json['transporter_company'] as String?,
        vehicleNo: json['vehicle_no'] as String?,
        driverName: json['driver_name'] as String?,
        qtyPcs: _asInt(json['qty_pcs'], 0),
        qtyBox: _asDouble(json['qty_box']),
      );
}

class AppNotificationModel {
  AppNotificationModel({
    required this.id,
    required this.title,
    required this.body,
    required this.eventType,
    this.partId,
    this.partCode,
    this.partName,
    this.sjNo,
    required this.isRead,
    this.readAt,
    required this.createdAt,
  });

  final String id;
  final String title;
  final String body;
  final String eventType;
  final String? partId;
  final String? partCode;
  final String? partName;
  final String? sjNo;
  final bool isRead;
  final String? readAt;
  final String createdAt;

  factory AppNotificationModel.fromJson(Map<String, dynamic> json) =>
      AppNotificationModel(
        id: json['id'] as String,
        title: (json['title'] as String?) ?? 'Notifikasi',
        body: (json['body'] as String?) ?? '',
        eventType: (json['event_type'] as String?) ?? 'general',
        partId: json['part_id'] as String?,
        partCode: json['part_code'] as String?,
        partName: json['part_name'] as String?,
        sjNo: json['sj_no'] as String?,
        isRead: json['is_read'] as bool? ?? false,
        readAt: json['read_at'] as String?,
        createdAt: (json['created_at'] ?? '').toString(),
      );
}

int _asInt(dynamic v, int fallback) {
  if (v == null) return fallback;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? fallback;
  return fallback;
}

double _asDouble(dynamic v) {
  if (v == null) return 0.0;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0.0;
  return 0.0;
}
