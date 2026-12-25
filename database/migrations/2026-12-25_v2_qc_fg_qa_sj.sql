-- =============================================================================
-- QCC-IMS v2.0 — Migrasi Aditif Domain QC Finish Good, QA Labeling & Surat Jalan
-- PT Progress Diecast <-> PT Tri Karya Harmegi (Takagi)
--
-- ATURAN HIDDEN / DORMANT FEATURE:
--   DILARANG DROP tabel/view v1.0.0 (items, job_batches, movement_logs, v_qcc_batch_summary).
--   Seluruh tabel v1.0.0 dipertahankan utuh di balik ENABLE_LEGACY_RAW_FG=false.
-- =============================================================================

-- 1. Perluasan enum role pada tabel `users` (aditif, mempertahankan role dormant v1.0.0)
ALTER TABLE public.users DROP CONSTRAINT IF EXISTS chk_users_role;
ALTER TABLE public.users
    ADD CONSTRAINT chk_users_role CHECK (
        role IN ('pengirim', 'penerima', 'leader', 'qc_operator', 'qa_admin')
    );

-- 2. Master Part Finish Good (`fg_parts`)
CREATE TABLE IF NOT EXISTS public.fg_parts (
    id              UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    internal_code   VARCHAR(20),
    part_no         VARCHAR(60)     NOT NULL,
    part_name       VARCHAR(150)    NOT NULL,
    display_alias   VARCHAR(150),
    lot_size        INTEGER         NOT NULL DEFAULT 40,
    target_3d_qty   INTEGER         NOT NULL DEFAULT 0,
    foto_part       TEXT,
    sort_order      INTEGER         NOT NULL DEFAULT 999,
    is_active       BOOLEAN         NOT NULL DEFAULT true,
    created_at      TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_fg_parts_part_no UNIQUE (part_no),
    CONSTRAINT chk_fg_parts_part_no_not_blank CHECK (NULLIF(BTRIM(part_no), '') IS NOT NULL),
    CONSTRAINT chk_fg_parts_part_name_not_blank CHECK (NULLIF(BTRIM(part_name), '') IS NOT NULL),
    CONSTRAINT chk_fg_parts_lot_size_pos CHECK (lot_size > 0),
    CONSTRAINT chk_fg_parts_target_3d_nonneg CHECK (target_3d_qty >= 0)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_fg_parts_internal_code
    ON public.fg_parts (internal_code)
    WHERE internal_code IS NOT NULL AND BTRIM(internal_code) <> '';

CREATE INDEX IF NOT EXISTS idx_fg_parts_sort_order
    ON public.fg_parts (sort_order ASC, part_name ASC);

DROP TRIGGER IF EXISTS trg_fg_parts_set_updated_at ON public.fg_parts;
CREATE TRIGGER trg_fg_parts_set_updated_at
    BEFORE UPDATE ON public.fg_parts
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_set_updated_at();

-- 3. Master Kategori Defect (`defect_categories`)
CREATE TABLE IF NOT EXISTS public.defect_categories (
    id          UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    code        VARCHAR(30)     NOT NULL,
    name        VARCHAR(100)    NOT NULL,
    is_active   BOOLEAN         NOT NULL DEFAULT true,
    created_at  TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_defect_categories_code UNIQUE (code),
    CONSTRAINT chk_defect_categories_code_not_blank CHECK (NULLIF(BTRIM(code), '') IS NOT NULL),
    CONSTRAINT chk_defect_categories_name_not_blank CHECK (NULLIF(BTRIM(name), '') IS NOT NULL)
);

DROP TRIGGER IF EXISTS trg_defect_categories_set_updated_at ON public.defect_categories;
CREATE TRIGGER trg_defect_categories_set_updated_at
    BEFORE UPDATE ON public.defect_categories
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_set_updated_at();

-- 4. Header Surat Jalan Masuk & Keluar (`delivery_notes`)
CREATE TABLE IF NOT EXISTS public.delivery_notes (
    id                  UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    sj_no               VARCHAR(80)     NOT NULL,
    direction           VARCHAR(30)     NOT NULL,
    sj_date             DATE            NOT NULL DEFAULT CURRENT_DATE,
    counterparty_name   VARCHAR(150)    NOT NULL,
    vehicle_no          VARCHAR(30),
    driver_name         VARCHAR(100),
    total_pallet        INTEGER         NOT NULL DEFAULT 0,
    status              VARCHAR(20)     NOT NULL DEFAULT 'LOCKED',
    attachment_photo    TEXT,
    revision_note       TEXT,
    created_by          UUID            NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    issued_by           UUID            REFERENCES public.users(id) ON DELETE RESTRICT,
    issued_at           TIMESTAMPTZ,
    locked_at           TIMESTAMPTZ,
    idempotency_key     VARCHAR(128),
    created_at          TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_delivery_notes_sj_no UNIQUE (sj_no),
    CONSTRAINT chk_delivery_notes_sj_no_not_blank CHECK (NULLIF(BTRIM(sj_no), '') IS NOT NULL),
    CONSTRAINT chk_delivery_notes_direction CHECK (
        direction IN ('INBOUND', 'OUTBOUND_REGULER', 'OUTBOUND_REPLACEMENT')
    ),
    CONSTRAINT chk_delivery_notes_status CHECK (
        status IN ('DRAFT', 'ISSUED', 'LOCKED')
    ),
    CONSTRAINT chk_delivery_notes_total_pallet_nonneg CHECK (total_pallet >= 0)
);

CREATE INDEX IF NOT EXISTS idx_delivery_notes_direction_date
    ON public.delivery_notes (direction, sj_date DESC, created_at DESC);

CREATE UNIQUE INDEX IF NOT EXISTS uq_delivery_notes_idempotency_key
    ON public.delivery_notes (idempotency_key)
    WHERE idempotency_key IS NOT NULL;

-- Trigger lock dokumen LOCKED (QCC01) — bypass HANYA melalui transaksi Leader dengan SET LOCAL
CREATE OR REPLACE FUNCTION public.fn_lock_issued_delivery_note()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status = 'LOCKED' THEN
            RAISE EXCEPTION 'DELIVERY_NOTE_LOCKED: Surat Jalan berstatus LOCKED tidak boleh dihapus.'
                USING ERRCODE = 'QCC01',
                      HINT = 'Gunakan prosedur koreksi resmi oleh Leader.';
        END IF;
        RETURN OLD;
    END IF;

    IF OLD.status = 'LOCKED' THEN
        IF COALESCE(current_setting('app.allow_leader_adjustment', true), '') <> 'true' THEN
            RAISE EXCEPTION 'DELIVERY_NOTE_LOCKED: Surat Jalan sudah terkunci (LOCKED). Hanya Leader melalui transaksi koreksi resmi yang dapat mengubahnya.'
                USING ERRCODE = 'QCC01',
                      HINT = 'Jalankan SET LOCAL app.allow_leader_adjustment = ''true'' dalam transaksi koreksi Leader.';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_01_delivery_notes_lock ON public.delivery_notes;
CREATE TRIGGER trg_01_delivery_notes_lock
    BEFORE UPDATE OR DELETE ON public.delivery_notes
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_lock_issued_delivery_note();

DROP TRIGGER IF EXISTS trg_02_delivery_notes_set_updated_at ON public.delivery_notes;
CREATE TRIGGER trg_02_delivery_notes_set_updated_at
    BEFORE UPDATE ON public.delivery_notes
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_set_updated_at();

-- 5. Detail Multi-Item Surat Jalan (`delivery_note_items`)
CREATE TABLE IF NOT EXISTS public.delivery_note_items (
    id                  UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    delivery_note_id    UUID            NOT NULL REFERENCES public.delivery_notes(id) ON DELETE CASCADE,
    part_id             UUID            NOT NULL REFERENCES public.fg_parts(id) ON DELETE RESTRICT,
    line_no             INTEGER         NOT NULL DEFAULT 1,
    original_part_no    VARCHAR(60),
    original_qty_pcs    INTEGER,
    qty_pcs             INTEGER         NOT NULL,
    qty_box             NUMERIC(10,2)   NOT NULL,
    pallet_note         VARCHAR(60),
    remarks             TEXT,
    revision_reason     TEXT,
    created_at          TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT chk_dni_line_no_pos CHECK (line_no > 0),
    CONSTRAINT chk_dni_qty_pcs_pos CHECK (qty_pcs > 0),
    CONSTRAINT chk_dni_original_qty_pos CHECK (original_qty_pcs IS NULL OR original_qty_pcs > 0),
    CONSTRAINT chk_dni_qty_box_nonneg CHECK (qty_box >= 0)
);

CREATE INDEX IF NOT EXISTS idx_delivery_note_items_dn_id
    ON public.delivery_note_items (delivery_note_id, line_no ASC);

CREATE INDEX IF NOT EXISTS idx_delivery_note_items_part_id
    ON public.delivery_note_items (part_id);

-- 6. Riwayat Inspeksi QC (`qc_inspections`)
CREATE TABLE IF NOT EXISTS public.qc_inspections (
    id                  UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    inspection_no       VARCHAR(50)     NOT NULL,
    part_id             UUID            NOT NULL REFERENCES public.fg_parts(id) ON DELETE RESTRICT,
    shift               SMALLINT        NOT NULL DEFAULT 1,
    inspected_date      DATE            NOT NULL DEFAULT CURRENT_DATE,
    qty_checked         INTEGER         NOT NULL,
    qty_ok              INTEGER         NOT NULL DEFAULT 0,
    qty_ng              INTEGER         NOT NULL DEFAULT 0,
    qty_pending         INTEGER         NOT NULL DEFAULT 0,
    qty_hatsu           INTEGER         NOT NULL DEFAULT 0,
    defect_category_id  UUID            REFERENCES public.defect_categories(id) ON DELETE RESTRICT,
    discrepancy_status  VARCHAR(20)     NOT NULL DEFAULT 'NONE',
    catatan             TEXT,
    foto_bukti          TEXT,
    inspector_id        UUID            NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    approved_by         UUID            REFERENCES public.users(id) ON DELETE RESTRICT,
    resolved_at         TIMESTAMPTZ,
    idempotency_key     VARCHAR(128),
    created_at          TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_qc_inspections_no UNIQUE (inspection_no),
    CONSTRAINT chk_qc_shift CHECK (shift IN (1, 2, 3)),
    CONSTRAINT chk_qc_qty_checked_pos CHECK (qty_checked > 0),
    CONSTRAINT chk_qc_qty_nonneg CHECK (
        qty_ok >= 0 AND qty_ng >= 0 AND qty_pending >= 0 AND qty_hatsu >= 0
    ),
    CONSTRAINT chk_qc_qty_balance CHECK (
        qty_checked = qty_ok + qty_ng + qty_pending + qty_hatsu
    ),
    CONSTRAINT chk_qc_discrepancy_status CHECK (
        discrepancy_status IN ('NONE', 'OPEN', 'RESOLVED')
    )
);

CREATE INDEX IF NOT EXISTS idx_qc_inspections_part_date
    ON public.qc_inspections (part_id, inspected_date DESC, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_qc_inspections_open
    ON public.qc_inspections (discrepancy_status)
    WHERE discrepancy_status = 'OPEN';

CREATE UNIQUE INDEX IF NOT EXISTS uq_qc_inspections_idempotency_key
    ON public.qc_inspections (idempotency_key)
    WHERE idempotency_key IS NOT NULL;

-- 7. Label QA Pass (`qa_labels`)
CREATE TABLE IF NOT EXISTS public.qa_labels (
    id                      UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    qa_label_no             VARCHAR(50)     NOT NULL,
    qr_token                UUID            NOT NULL DEFAULT gen_random_uuid(),
    inspection_id           UUID            REFERENCES public.qc_inspections(id) ON DELETE SET NULL,
    part_id                 UUID            NOT NULL REFERENCES public.fg_parts(id) ON DELETE RESTRICT,
    qty_pcs                 INTEGER         NOT NULL,
    shift                   SMALLINT        NOT NULL DEFAULT 1,
    status                  VARCHAR(20)     NOT NULL DEFAULT 'PRINTED',
    delivery_note_item_id   UUID            REFERENCES public.delivery_note_items(id) ON DELETE SET NULL,
    labeled_by              UUID            NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    labeled_at              TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    void_reason             TEXT,
    idempotency_key         VARCHAR(128),

    CONSTRAINT uq_qa_labels_no UNIQUE (qa_label_no),
    CONSTRAINT uq_qa_labels_qr_token UNIQUE (qr_token),
    CONSTRAINT chk_qa_labels_qty_pos CHECK (qty_pcs > 0),
    CONSTRAINT chk_qa_labels_shift CHECK (shift IN (1, 2, 3)),
    CONSTRAINT chk_qa_labels_status CHECK (status IN ('PRINTED', 'LOADED', 'VOID'))
);

CREATE INDEX IF NOT EXISTS idx_qa_labels_part_status
    ON public.qa_labels (part_id, status, labeled_at DESC);

CREATE UNIQUE INDEX IF NOT EXISTS uq_qa_labels_idempotency_key
    ON public.qa_labels (idempotency_key)
    WHERE idempotency_key IS NOT NULL;

-- 8. Buku Besar Stok 5 Bucket Append-Only (`stock_ledger`)
CREATE TABLE IF NOT EXISTS public.stock_ledger (
    id              UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    part_id         UUID            NOT NULL REFERENCES public.fg_parts(id) ON DELETE RESTRICT,
    bucket          VARCHAR(20)     NOT NULL,
    qty_pcs_delta   INTEGER         NOT NULL,
    ref_type        VARCHAR(30)     NOT NULL,
    ref_id          UUID,
    idempotency_key VARCHAR(128),
    user_id         UUID            NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    approved_by     UUID            REFERENCES public.users(id) ON DELETE RESTRICT,
    catatan         TEXT,
    foto_bukti      TEXT,
    payload_diff    JSONB,
    created_at      TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT chk_stock_ledger_bucket CHECK (
        bucket IN ('BEFORE', 'AFTER_CEK', 'PENDING', 'NG', 'HATSU')
    ),
    CONSTRAINT chk_stock_ledger_delta_nonzero CHECK (qty_pcs_delta <> 0),
    CONSTRAINT chk_stock_ledger_ref_type CHECK (
        ref_type IN ('OPENING_BALANCE', 'INBOUND_SJ', 'QC_INSPECT', 'PENDING_DECISION', 'HATSU_DECISION', 'OUTBOUND_SJ', 'ADJUSTMENT')
    )
);

CREATE INDEX IF NOT EXISTS idx_stock_ledger_part_bucket
    ON public.stock_ledger (part_id, bucket);

CREATE INDEX IF NOT EXISTS idx_stock_ledger_created_at
    ON public.stock_ledger (created_at DESC);

CREATE UNIQUE INDEX IF NOT EXISTS uq_stock_ledger_idempotency_key
    ON public.stock_ledger (idempotency_key)
    WHERE idempotency_key IS NOT NULL;

-- Trigger append-only (QCC02) — melarang UPDATE dan DELETE pada stock_ledger
DROP TRIGGER IF EXISTS trg_stock_ledger_immutable ON public.stock_ledger;
CREATE TRIGGER trg_stock_ledger_immutable
    BEFORE UPDATE OR DELETE ON public.stock_ledger
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_prevent_log_mutation();

-- 9. View Buku Stok Harian Real-Time (`v_daily_part_stock`)
-- Menghilangkan bug Qty Box Excel & memisahkan Balance Ready 3 Hari vs Pipeline 3 Hari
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
        MAX(created_at) AS last_movement_at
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

    -- Indikator Utama: Kesiapan Kirim 3 Hari (HANYA dari stok AFTER_CEK yang siap kirim)
    (COALESCE(a.after_cek_pcs, 0) - p.target_3d_qty) AS balance_ready_3d_pcs,
    ROUND((COALESCE(a.after_cek_pcs, 0) - p.target_3d_qty)::numeric / p.lot_size, 2) AS balance_ready_3d_box,

    -- Indikator Pendamping: Total Pipeline 3 Hari (BEFORE + AFTER_CEK vs Target)
    ((COALESCE(a.before_pcs, 0) + COALESCE(a.after_cek_pcs, 0)) - p.target_3d_qty) AS balance_pipeline_3d_pcs,
    ROUND(((COALESCE(a.before_pcs, 0) + COALESCE(a.after_cek_pcs, 0)) - p.target_3d_qty)::numeric / p.lot_size, 2) AS balance_pipeline_3d_box,

    a.last_movement_at
FROM public.fg_parts p
LEFT JOIN agg a ON a.part_id = p.id;

-- 10. Row Level Security (RLS) Terkunci Tanpa Policy Publik untuk Seluruh Tabel v2.0
ALTER TABLE public.fg_parts             ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.defect_categories    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_notes       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_note_items  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.qc_inspections       ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.qa_labels            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.stock_ledger         ENABLE ROW LEVEL SECURITY;
