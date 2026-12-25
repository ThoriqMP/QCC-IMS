-- =============================================================================
-- QCC-IMS v2.2 — Migrasi Aditif Input Berbasis BOX + LOT SIZE & Asal Barang
-- Mempertahankan seluruh tabel & fitur dormant v1.0.0 tanpa DROP.
-- =============================================================================

-- 1. Tambah kolom asal barang (`origin_type`) pada `delivery_notes`
ALTER TABLE public.delivery_notes
    ADD COLUMN IF NOT EXISTS origin_type VARCHAR(30) NOT NULL DEFAULT 'REGULER_PRO';

ALTER TABLE public.delivery_notes DROP CONSTRAINT IF EXISTS chk_delivery_notes_origin_type;
ALTER TABLE public.delivery_notes
    ADD CONSTRAINT chk_delivery_notes_origin_type CHECK (
        origin_type IN ('REGULER_PRO', 'CUSTOMER_RETURN', 'REWORK_SORTING', 'OTHER')
    );

-- 2. Tambah kolom snapshot lot size, input box, partial flag & cavity/lot ref pada `delivery_note_items`
ALTER TABLE public.delivery_note_items
    ADD COLUMN IF NOT EXISTS lot_size_snapshot INTEGER,
    ADD COLUMN IF NOT EXISTS qty_box_input INTEGER,
    ADD COLUMN IF NOT EXISTS is_partial_box BOOLEAN NOT NULL DEFAULT FALSE,
    ADD COLUMN IF NOT EXISTS source_lot_ref VARCHAR(100);

-- Backfill data historis dari `fg_parts.lot_size`
UPDATE public.delivery_note_items dni
SET lot_size_snapshot = p.lot_size
FROM public.fg_parts p
WHERE p.id = dni.part_id
  AND dni.lot_size_snapshot IS NULL;

-- Backfill `qty_box_input` bila habis dibagi; tandai `is_partial_box = TRUE` jika ada sisa pecahan historis
UPDATE public.delivery_note_items
SET qty_box_input = CASE
        WHEN qty_pcs % lot_size_snapshot = 0 THEN (qty_pcs / lot_size_snapshot)::integer
        ELSE NULL
    END,
    is_partial_box = CASE
        WHEN qty_pcs % lot_size_snapshot = 0 THEN FALSE
        ELSE TRUE
    END
WHERE qty_box_input IS NULL
  AND is_partial_box = FALSE;

ALTER TABLE public.delivery_note_items
    ALTER COLUMN lot_size_snapshot SET NOT NULL;

ALTER TABLE public.delivery_note_items DROP CONSTRAINT IF EXISTS chk_dni_lot_size_snapshot_pos;
ALTER TABLE public.delivery_note_items
    ADD CONSTRAINT chk_dni_lot_size_snapshot_pos CHECK (lot_size_snapshot > 0);

ALTER TABLE public.delivery_note_items DROP CONSTRAINT IF EXISTS chk_dni_box_lot_consistency;
ALTER TABLE public.delivery_note_items
    ADD CONSTRAINT chk_dni_box_lot_consistency CHECK (
        is_partial_box = TRUE
        OR (
            qty_box_input IS NOT NULL
            AND qty_box_input > 0
            AND qty_pcs = qty_box_input * lot_size_snapshot
        )
    );

-- 3. Perbarui `v_daily_part_stock` (tambahkan kolom box integer & sisa pcs di akhir agar CREATE OR REPLACE aman)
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
    a.last_qc_at,

    -- Tambahan v2.2: Box integer & sisa pcs berdasarkan fg_parts.lot_size
    (COALESCE(a.before_pcs, 0) / p.lot_size)::integer AS before_box_int,
    (COALESCE(a.before_pcs, 0) % p.lot_size)::integer AS before_rem_pcs,
    (COALESCE(a.after_cek_pcs, 0) / p.lot_size)::integer AS after_cek_box_int,
    (COALESCE(a.after_cek_pcs, 0) % p.lot_size)::integer AS after_cek_rem_pcs,
    ROUND((COALESCE(a.before_pcs, 0) + COALESCE(a.after_cek_pcs, 0))::numeric / p.lot_size, 2) AS total_box_otomatis
FROM public.fg_parts p
LEFT JOIN agg a ON a.part_id = p.id;
