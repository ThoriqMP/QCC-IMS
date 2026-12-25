export type UserRole =
  | 'pengirim'
  | 'penerima'
  | 'leader'
  | 'qc_operator'
  | 'qa_admin';

export type StockBucket = 'BEFORE' | 'AFTER_CEK' | 'PENDING' | 'NG' | 'HATSU';

export type DeliveryDirection =
  | 'INBOUND'
  | 'OUTBOUND_REGULER'
  | 'OUTBOUND_REPLACEMENT';

export type OriginType =
  | 'REGULER_PRO'
  | 'CUSTOMER_RETURN'
  | 'REWORK_SORTING'
  | 'OTHER';

export type DeliveryStatus = 'DRAFT' | 'ISSUED' | 'LOCKED';

export type QaLabelStatus = 'PRINTED' | 'LOADED' | 'VOID';

export type ItemTipe = 'RAW' | 'FG';

export type BatchStatus =
  | 'REQUESTED'
  | 'DIKIRIM'
  | 'DITERIMA'
  | 'SELESAI_PROSES'
  | 'DIKIRIM_BALIK'
  | 'CLOSED';

export type DiscrepancyStatus = 'NONE' | 'OPEN' | 'RESOLVED';

export type DiscrepancyStage = 'PENERIMAAN' | 'KONVERSI' | 'TERIMA_BALIK';

export type MovementTahap =
  | 'REQUESTED'
  | 'DIKIRIM'
  | 'DITERIMA'
  | 'FLAG_SELISIH'
  | 'APPROVAL_KOREKSI'
  | 'SELESAI_PROSES'
  | 'DIKIRIM_BALIK'
  | 'CLOSED';

export interface AuthUser {
  id: string;
  username: string;
  name: string;
  role: UserRole;
  lokasi: string | null;
  is_active: boolean;
  token_version: number;
}

export interface AppVariables {
  user: AuthUser;
}

export interface BatchSummaryRow {
  id: string;
  batch_no: string;
  qr_token: string;
  status: BatchStatus;
  discrepancy_status: DiscrepancyStatus;
  discrepancy_stage: DiscrepancyStage | null;
  item_raw_id: string;
  raw_kode_part: string;
  raw_nama_item: string;
  raw_satuan: string;
  item_fg_id: string;
  fg_kode_part: string;
  fg_nama_item: string;
  fg_satuan: string;
  rasio_konversi: string | number;
  tolerance_loss_pct: string | number;
  qty_kirim: string | number;
  qty_diterima: string | number | null;
  qty_jadi: string | number | null;
  qty_ng: string | number | null;
  qty_sisa: string | number | null;
  qty_terima_balik: string | number | null;
  total_raw_terhitung: string | number | null;
  selisih_raw: string | number | null;
  batas_toleransi_raw: string | number | null;
  is_within_tolerance: boolean | null;
  yield_pct: string | number | null;
  lead_time_jam: string | number | null;
  elapsed_jam: string | number;
  is_overdue: boolean;
  created_by: string;
  created_by_name: string;
  received_by: string | null;
  received_by_name: string | null;
  processed_by: string | null;
  processed_by_name: string | null;
  returned_by: string | null;
  returned_by_name: string | null;
  closed_by: string | null;
  closed_by_name: string | null;
  sent_at: string | Date;
  received_at: string | Date | null;
  processed_at: string | Date | null;
  returned_at: string | Date | null;
  closed_at: string | Date | null;
  due_at: string | Date;
  catatan: string | null;
  created_at: string | Date;
  updated_at: string | Date;
  requested_by?: string | null;
  requested_at?: string | Date | null;
  requested_by_name?: string | null;
  requested_by_lokasi?: string | null;
  created_by_lokasi?: string | null;
  received_by_lokasi?: string | null;
  processed_by_lokasi?: string | null;
  returned_by_lokasi?: string | null;
  closed_by_lokasi?: string | null;
}

export interface FgPartRow {
  id: string;
  internal_code: string | null;
  part_no: string;
  part_name: string;
  display_alias: string | null;
  lot_size: number;
  target_3d_qty: number;
  foto_part: string | null;
  sort_order: number;
  is_active: boolean;
  created_at: string | Date;
  updated_at: string | Date;
}

export interface DailyPartStockRow {
  part_id: string;
  sort_order: number;
  internal_code: string | null;
  part_no: string;
  part_name: string;
  display_alias: string | null;
  lot_size: number;
  target_3d_qty: number;
  foto_part: string | null;
  is_active: boolean;
  before_pcs: number;
  before_box: string | number;
  after_cek_pcs: number;
  after_cek_box: string | number;
  total_pcs: number;
  qty_box_otomatis: string | number;
  pending_pcs: number;
  ng_pcs: number;
  hatsu_pcs: number;
  sub_total_all_pcs: number;
  balance_ready_3d_pcs: number;
  balance_ready_3d_box: string | number;
  balance_pipeline_3d_pcs: number;
  balance_pipeline_3d_box: string | number;
  last_movement_at: string | Date | null;
  last_inbound_at?: string | Date | null;
  last_outbound_at?: string | Date | null;
  last_qc_at?: string | Date | null;
  before_box_int?: number;
  before_rem_pcs?: number;
  after_cek_box_int?: number;
  after_cek_rem_pcs?: number;
  total_box_otomatis?: string | number;
}
