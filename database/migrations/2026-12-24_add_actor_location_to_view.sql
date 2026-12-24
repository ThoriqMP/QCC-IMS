-- Migrasi: Tambahkan informasi aktor peminta & lokasi ("siapa & dari mana") ke v_qcc_batch_summary
-- Aman dijalankan berulang (CREATE OR REPLACE VIEW, kolom baru ditambahkan di akhir)

CREATE OR REPLACE VIEW public.v_qcc_batch_summary
WITH (security_invoker = true) AS
SELECT
    jb.id,
    jb.batch_no,
    jb.qr_token,
    jb.status,
    jb.discrepancy_status,
    jb.discrepancy_stage,

    -- Info Item RAW & FG
    jb.item_raw_id,
    ir.kode_part AS raw_kode_part,
    ir.nama_item AS raw_nama_item,
    ir.satuan    AS raw_satuan,
    jb.item_fg_id,
    ifg.kode_part          AS fg_kode_part,
    ifg.nama_item          AS fg_nama_item,
    ifg.satuan             AS fg_satuan,
    ifg.rasio_konversi     AS rasio_konversi,
    ifg.tolerance_loss_pct AS tolerance_loss_pct,

    -- Kuantitas
    jb.qty_kirim,
    jb.qty_diterima,
    jb.qty_jadi,
    jb.qty_ng,
    jb.qty_sisa,
    jb.qty_terima_balik,

    -- Perhitungan Material Balance (satuan RAW)
    CASE
        WHEN jb.qty_jadi IS NOT NULL OR jb.qty_ng IS NOT NULL OR jb.qty_sisa IS NOT NULL
        THEN ROUND(
            ((COALESCE(jb.qty_jadi, 0) + COALESCE(jb.qty_ng, 0)) * ifg.rasio_konversi)
            + COALESCE(jb.qty_sisa, 0),
            3
        )
        ELSE NULL
    END AS total_raw_terhitung,

    -- Selisih RAW = qty_diterima - Total RAW Terhitung
    CASE
        WHEN jb.qty_diterima IS NOT NULL
             AND (jb.qty_jadi IS NOT NULL OR jb.qty_ng IS NOT NULL OR jb.qty_sisa IS NOT NULL)
        THEN ROUND(
            jb.qty_diterima - (
                ((COALESCE(jb.qty_jadi, 0) + COALESCE(jb.qty_ng, 0)) * ifg.rasio_konversi)
                + COALESCE(jb.qty_sisa, 0)
            ),
            3
        )
        ELSE NULL
    END AS selisih_raw,

    -- Batas toleransi susut absolut (satuan RAW)
    CASE
        WHEN jb.qty_diterima IS NOT NULL
        THEN ROUND(jb.qty_diterima * (ifg.tolerance_loss_pct / 100.0), 3)
        ELSE NULL
    END AS batas_toleransi_raw,

    -- Status kecocokan material balance: wajib 0 <= selisih_raw <= batas_toleransi_raw
    CASE
        WHEN jb.qty_diterima IS NOT NULL
             AND (jb.qty_jadi IS NOT NULL OR jb.qty_ng IS NOT NULL OR jb.qty_sisa IS NOT NULL)
        THEN (
            ROUND(
                jb.qty_diterima - (
                    ((COALESCE(jb.qty_jadi, 0) + COALESCE(jb.qty_ng, 0)) * ifg.rasio_konversi)
                    + COALESCE(jb.qty_sisa, 0)
                ),
                3
            ) >= 0
            AND
            ROUND(
                jb.qty_diterima - (
                    ((COALESCE(jb.qty_jadi, 0) + COALESCE(jb.qty_ng, 0)) * ifg.rasio_konversi)
                    + COALESCE(jb.qty_sisa, 0)
                ),
                3
            ) <= ROUND(jb.qty_diterima * (ifg.tolerance_loss_pct / 100.0), 3)
        )
        ELSE NULL
    END AS is_within_tolerance,

    -- Persentase Yield (OK vs Total Hasil OK + NG)
    CASE
        WHEN (COALESCE(jb.qty_jadi, 0) + COALESCE(jb.qty_ng, 0)) > 0
        THEN ROUND(
            (COALESCE(jb.qty_jadi, 0) / (COALESCE(jb.qty_jadi, 0) + COALESCE(jb.qty_ng, 0))) * 100.0,
            2
        )
        ELSE NULL
    END AS yield_pct,

    -- Lead time siklus selesai dalam jam
    CASE
        WHEN jb.closed_at IS NOT NULL
        THEN ROUND((EXTRACT(EPOCH FROM (jb.closed_at - jb.sent_at)) / 3600.0)::numeric, 2)
        ELSE NULL
    END AS lead_time_jam,

    -- Durasi berjalan (aging)
    ROUND((EXTRACT(EPOCH FROM (COALESCE(jb.closed_at, NOW()) - jb.sent_at)) / 3600.0)::numeric, 2) AS elapsed_jam,

    -- Status keterlambatan SLA
    CASE
        WHEN jb.status <> 'CLOSED' AND NOW() > jb.due_at THEN true
        ELSE false
    END AS is_overdue,

    -- Aktor & timestamp
    jb.created_by,
    uc.name AS created_by_name,
    jb.received_by,
    ur.name AS received_by_name,
    jb.processed_by,
    up.name AS processed_by_name,
    jb.returned_by,
    urt.name AS returned_by_name,
    jb.closed_by,
    ucl.name AS closed_by_name,

    jb.sent_at,
    jb.received_at,
    jb.processed_at,
    jb.returned_at,
    jb.closed_at,
    jb.due_at,
    jb.catatan,
    jb.created_at,
    jb.updated_at,

    -- Tambahan info "siapa & dari mana" (peminta & lokasi tiap aktor)
    jb.requested_by,
    jb.requested_at,
    ureq.name   AS requested_by_name,
    ureq.lokasi AS requested_by_lokasi,
    uc.lokasi   AS created_by_lokasi,
    ur.lokasi   AS received_by_lokasi,
    up.lokasi   AS processed_by_lokasi,
    urt.lokasi  AS returned_by_lokasi,
    ucl.lokasi  AS closed_by_lokasi
FROM public.job_batches jb
JOIN public.items ir  ON ir.id  = jb.item_raw_id
JOIN public.items ifg ON ifg.id = jb.item_fg_id
JOIN public.users uc  ON uc.id  = jb.created_by
LEFT JOIN public.users ureq ON ureq.id = jb.requested_by
LEFT JOIN public.users ur   ON ur.id   = jb.received_by
LEFT JOIN public.users up   ON up.id   = jb.processed_by
LEFT JOIN public.users urt  ON urt.id  = jb.returned_by
LEFT JOIN public.users ucl  ON ucl.id  = jb.closed_by;
