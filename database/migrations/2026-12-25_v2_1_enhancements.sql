-- =============================================================================
-- QCC-IMS v2.1 — Enhancement:
-- 1. Tanggal masuk/keluar/QC terakhir di v_daily_part_stock
-- 2. Nama perusahaan pengangkut (transporter_company) di delivery_notes
-- 3. Multi-foto bukti (foto_bukti_list TEXT[]) di qc_inspections & stock_ledger
-- =============================================================================

ALTER TABLE public.delivery_notes
    ADD COLUMN IF NOT EXISTS transporter_company VARCHAR(150);

ALTER TABLE public.qc_inspections
    ADD COLUMN IF NOT EXISTS foto_bukti_list TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[];

ALTER TABLE public.stock_ledger
    ADD COLUMN IF NOT EXISTS foto_bukti_list TEXT[] NOT NULL DEFAULT ARRAY[]::TEXT[];

-- Update view v_daily_part_stock (menambahkan 3 kolom tanggal baru di akhir agar CREATE OR REPLACE aman)
CREATE OR REPLACE VIEW public.v_daily_part_stock
WITH (security_invoker = true) AS
WITH agg AS (
    SELECT
        part_id,
        COALESCE(SUM(CASE WHEN bucket = 'BEFORE'    THEN qty_pcs_delta ELSE 0 END), 0)::integer AS before_pcs,
        COALESCE(SUM(CASE WHEN bucket = 'AFTER_CEK' THEN qty_pcs_delta ELSE 0 END), 0)::integer AS after_cek_pcs,
        COALESCE(SUM(CASE WHEN bucket = 'PENDING'   THEN qty_pcs_delta ELSE 0 END), 0)::integer AS pending_pcs,
        COALESCE(SUM(CASE WHEN bucket = 'NG'        THEN qty_pcs_delta ELSE 0 END), 0)::integer AS ng_pcs,
        COALESCE(SUM(CASE WHEN bucket = 'HATSU'     THEN qty_pcs_delta ELSE 0 END), 0)::integer AS hatsu_pcs,
        MAX(created_at) AS last_movement_at,
        MAX(created_at) FILTER (WHERE ref_type = 'INBOUND_SJ')  AS last_inbound_at,
        MAX(created_at) FILTER (WHERE ref_type = 'OUTBOUND_SJ') AS last_outbound_at,
        MAX(created_at) FILTER (WHERE ref_type = 'QC_INSPECT')  AS last_qc_at
    FROM public.stock_ledger
    GROUP BY part_id
)
SELECT
    p.id AS part_id,
    p.sort_order,
    p.internal_code,
    p.part_no,
    p.part_name,
    p.display_alias,
    p.lot_size,
    p.target_3d_qty,
    p.foto_part,
    p.is_active,

    COALESCE(a.before_pcs, 0) AS before_pcs,
    ROUND(COALESCE(a.before_pcs, 0)::numeric / p.lot_size, 2) AS before_box,

    COALESCE(a.after_cek_pcs, 0) AS after_cek_pcs,
    ROUND(COALESCE(a.after_cek_pcs, 0)::numeric / p.lot_size, 2) AS after_cek_box,

    (COALESCE(a.before_pcs, 0) + COALESCE(a.after_cek_pcs, 0)) AS total_pcs,
    ROUND((COALESCE(a.before_pcs, 0) + COALESCE(a.after_cek_pcs, 0))::numeric / p.lot_size, 2) AS qty_box_otomatis,

    COALESCE(a.pending_pcs, 0) AS pending_pcs,
    COALESCE(a.ng_pcs, 0) AS ng_pcs,
    COALESCE(a.hatsu_pcs, 0) AS hatsu_pcs,

    (
        COALESCE(a.before_pcs, 0)
        + COALESCE(a.after_cek_pcs, 0)
        + COALESCE(a.pending_pcs, 0)
        + COALESCE(a.ng_pcs, 0)
        + COALESCE(a.hatsu_pcs, 0)
    ) AS sub_total_all_pcs,

    (COALESCE(a.after_cek_pcs, 0) - p.target_3d_qty) AS balance_ready_3d_pcs,
    ROUND((COALESCE(a.after_cek_pcs, 0) - p.target_3d_qty)::numeric / p.lot_size, 2) AS balance_ready_3d_box,

    ((COALESCE(a.before_pcs, 0) + COALESCE(a.after_cek_pcs, 0)) - p.target_3d_qty) AS balance_pipeline_3d_pcs,
    ROUND(((COALESCE(a.before_pcs, 0) + COALESCE(a.after_cek_pcs, 0)) - p.target_3d_qty)::numeric / p.lot_size, 2) AS balance_pipeline_3d_box,

    a.last_movement_at,
    a.last_inbound_at,
    a.last_outbound_at,
    a.last_qc_at
FROM public.fg_parts p
LEFT JOIN agg a ON a.part_id = p.id;
