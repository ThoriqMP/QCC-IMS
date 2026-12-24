-- =============================================================================
-- database/schema.sql
-- Sistem Inventori Siklus Tertutup QCC — PT Progress Diecast
-- Target DBMS : Supabase PostgreSQL 15+
-- Acuan       : docs/PRD_Sistem_Inventori_QCC_PT_Progress_Diecast_v1.1.md
-- Prinsip     :
--   1. Server-side only via Supabase Transaction Pooler (port 6543, SSL,
--      prepared statements dimatikan / `prepare: false`).
--   2. Row Level Security (RLS) aktif di seluruh 7 tabel TANPA policy publik
--      (5 tabel domain inti PRD v1.1 + 2 tabel keamanan/operasional:
--      `refresh_tokens` dan `idempotency_keys`).
--   3. Audit trail `movement_logs` bersifat append-only (immutable, ERRCODE QCC02).
--   4. Batch berstatus `CLOSED` terkunci trigger (ERRCODE QCC01) kecuali dalam
--      transaksi Leader yang menyetel `SET LOCAL app.allow_leader_adjustment = 'true'`.
-- =============================================================================

-- CATATAN: PostgreSQL 15+ sudah menyediakan `gen_random_uuid()` secara bawaan.
-- Tidak wajib mengaktifkan ekstensi tambahan; bila diperlukan untuk utilitas
-- hashing/kriptografi lain di luar Node.js, ekstensi `pgcrypto` tersedia di Supabase.

-- =============================================================================
-- 1. FUNGSI TRIGGER UTILITAS
-- =============================================================================

-- 1.1 Otomatis memperbarui kolom `updated_at` saat baris di-UPDATE
CREATE OR REPLACE FUNCTION public.fn_set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;

-- 1.2 Mengunci baris `job_batches` yang sudah berstatus `CLOSED`
--     - DELETE pada batch CLOSED selalu ditolak.
--     - UPDATE pada batch CLOSED hanya diizinkan jika transaksi saat ini
--       menyetel `SET LOCAL app.allow_leader_adjustment = 'true';`
--     - Menggunakan ERRCODE kustom 'QCC01' (tidak bentrok dengan kode bawaan
--       PostgreSQL) agar API dapat memetakan ke HTTP 409 (BATCH_LOCKED).
CREATE OR REPLACE FUNCTION public.fn_lock_closed_batch()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        IF OLD.status = 'CLOSED' THEN
            RAISE EXCEPTION 'BATCH_LOCKED: Batch % sudah berstatus CLOSED dan tidak dapat dihapus.', OLD.batch_no
                USING ERRCODE = 'QCC01', HINT = 'BATCH_LOCKED';
        END IF;
        RETURN OLD;
    END IF;

    IF TG_OP = 'UPDATE' AND OLD.status = 'CLOSED' THEN
        IF COALESCE(current_setting('app.allow_leader_adjustment', true), 'false') <> 'true' THEN
            RAISE EXCEPTION 'BATCH_LOCKED: Batch % sudah berstatus CLOSED dan terkunci. Koreksi hanya diizinkan melalui transaksi approval Leader.', OLD.batch_no
                USING ERRCODE = 'QCC01', HINT = 'BATCH_LOCKED';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

-- 1.3 Menjaga tabel `movement_logs` bersifat append-only (tidak boleh UPDATE/DELETE)
--     Menggunakan ERRCODE kustom 'QCC02' (tidak bentrok dengan kode bawaan
--     PostgreSQL seperti P0002 = `no_data_found`).
CREATE OR REPLACE FUNCTION public.fn_prevent_log_mutation()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'LOG_IMMUTABLE: Audit trail movement_logs bersifat append-only; operasi % tidak diizinkan.', TG_OP
        USING ERRCODE = 'QCC02', HINT = 'LOG_IMMUTABLE';
END;
$$;

-- =============================================================================
-- 2. TABEL `users`
-- Menyimpan akun pengguna untuk 3 role: pengirim, penerima, leader.
-- =============================================================================
CREATE TABLE IF NOT EXISTS public.users (
    id              UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    username        VARCHAR(64)     NOT NULL,
    password_hash   TEXT            NOT NULL,
    name            VARCHAR(120)    NOT NULL,
    role            VARCHAR(20)     NOT NULL,
    lokasi          VARCHAR(120),
    is_active       BOOLEAN         NOT NULL DEFAULT true,
    token_version   INTEGER         NOT NULL DEFAULT 1,
    created_at      TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_users_username UNIQUE (username),
    CONSTRAINT chk_users_username_not_blank CHECK (NULLIF(BTRIM(username), '') IS NOT NULL),
    CONSTRAINT chk_users_role CHECK (role IN ('pengirim', 'penerima', 'leader')),
    CONSTRAINT chk_users_token_version_pos CHECK (token_version >= 1)
);

CREATE INDEX IF NOT EXISTS idx_users_role_active
    ON public.users (role, is_active);

DROP TRIGGER IF EXISTS trg_users_set_updated_at ON public.users;
CREATE TRIGGER trg_users_set_updated_at
    BEFORE UPDATE ON public.users
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_set_updated_at();

COMMENT ON TABLE public.users IS 'Akun pengguna aplikasi QCC IMS dengan RBAC: pengirim, penerima, leader.';
COMMENT ON COLUMN public.users.password_hash IS 'Hash kata sandi kuat (Argon2id atau bcrypt cost >= 10). Jangan pernah simpan plaintext.';
COMMENT ON COLUMN public.users.token_version IS 'Dinaikkan saat logout-semua-perangkat, ganti password, ubah role, atau nonaktifkan akun untuk membatalkan JWT lama.';

-- =============================================================================
-- 2B. TABEL `refresh_tokens` (Tabel Keamanan Tambahan — Pencabutan Server-Side)
-- Menyimpan hash SHA-256 refresh token agar logout, rotasi token, deteksi reuse,
-- dan penonaktifan akun langsung membatalkan refresh token lama di server.
-- =============================================================================
CREATE TABLE IF NOT EXISTS public.refresh_tokens (
    id              UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id         UUID            NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    token_hash      VARCHAR(64)     NOT NULL,
    expires_at      TIMESTAMPTZ     NOT NULL,
    revoked_at      TIMESTAMPTZ,
    replaced_by_id  UUID            REFERENCES public.refresh_tokens(id) ON DELETE SET NULL,
    created_at      TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_refresh_tokens_token_hash UNIQUE (token_hash),
    CONSTRAINT chk_refresh_tokens_hash_not_blank CHECK (NULLIF(BTRIM(token_hash), '') IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_refresh_tokens_user_active
    ON public.refresh_tokens (user_id, expires_at)
    WHERE revoked_at IS NULL;

COMMENT ON TABLE public.refresh_tokens IS 'Daftar hash SHA-256 refresh token aktif/tercabut untuk logout server-side dan rotasi aman.';
COMMENT ON COLUMN public.refresh_tokens.token_hash IS 'Hash SHA-256 heksadesimal (64 karakter) dari refresh token. Token asli tidak pernah disimpan.';

-- =============================================================================
-- 2C. TABEL `idempotency_keys` (Tabel Operasional — Replay Respons Akurat)
-- Menyimpan hash SHA-256 payload kanonis dan snapshot respons JSON agar retry
-- dengan `Idempotency-Key` yang sama tetap mengembalikan respons sukses asli
-- meskipun status `job_batches` sudah berubah di kemudian hari.
-- =============================================================================
CREATE TABLE IF NOT EXISTS public.idempotency_keys (
    id              UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    idempotency_key VARCHAR(128)    NOT NULL,
    user_id         UUID            NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
    method          VARCHAR(10)     NOT NULL,
    path            TEXT            NOT NULL,
    request_hash    VARCHAR(64)     NOT NULL,
    response_status INTEGER         NOT NULL,
    response_body   JSONB           NOT NULL,
    created_at      TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    expires_at      TIMESTAMPTZ     NOT NULL DEFAULT (NOW() + INTERVAL '24 hours'),

    CONSTRAINT uq_idempotency_keys_scope UNIQUE (user_id, method, path, idempotency_key),
    CONSTRAINT chk_idempotency_key_not_blank CHECK (NULLIF(BTRIM(idempotency_key), '') IS NOT NULL),
    CONSTRAINT chk_idempotency_hash_not_blank CHECK (NULLIF(BTRIM(request_hash), '') IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS idx_idempotency_keys_expires_at
    ON public.idempotency_keys (expires_at);

COMMENT ON TABLE public.idempotency_keys IS 'Snapshot respons & SHA-256 payload kanonis untuk replay idempotency yang akurat lintas perubahan status batch.';

-- =============================================================================
-- 3. TABEL `items`
-- Master item bahan mentah (RAW) dan barang jadi (FG).
-- CATATAN DESAIN:
--   `rasio_konversi` & `tolerance_loss_pct` disimpan per item; pada perhitungan
--   material balance siklus RAW -> FG, nilai yang dipakai sebagai acuan utama
--   adalah milik item FG (`item_fg_id`), yaitu berapa satuan RAW yang dibutuhkan
--   untuk menghasilkan 1 satuan FG (mis. 0.5000 kg Aluminium per 1 pcs Housing).
--   Untuk item RAW, isi `rasio_konversi = 1.0000` (identitas).
-- =============================================================================
CREATE TABLE IF NOT EXISTS public.items (
    id                  UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    kode_part           VARCHAR(64)     NOT NULL,
    nama_item           VARCHAR(160)    NOT NULL,
    tipe                VARCHAR(10)     NOT NULL,
    satuan              VARCHAR(24)     NOT NULL,
    rasio_konversi      NUMERIC(12,4)   NOT NULL DEFAULT 1.0000,
    tolerance_loss_pct  NUMERIC(5,2)    NOT NULL DEFAULT 0.00,
    foto_item           TEXT,
    is_active           BOOLEAN         NOT NULL DEFAULT true,
    created_at          TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_items_kode_part UNIQUE (kode_part),
    CONSTRAINT chk_items_kode_part_not_blank CHECK (NULLIF(BTRIM(kode_part), '') IS NOT NULL),
    CONSTRAINT chk_items_tipe CHECK (tipe IN ('RAW', 'FG')),
    CONSTRAINT chk_items_satuan_not_blank CHECK (NULLIF(BTRIM(satuan), '') IS NOT NULL),
    CONSTRAINT chk_items_rasio_positive CHECK (rasio_konversi > 0),
    CONSTRAINT chk_items_tolerance_range CHECK (tolerance_loss_pct >= 0 AND tolerance_loss_pct <= 100)
);

CREATE INDEX IF NOT EXISTS idx_items_tipe_active
    ON public.items (tipe, is_active);

DROP TRIGGER IF EXISTS trg_items_set_updated_at ON public.items;
CREATE TRIGGER trg_items_set_updated_at
    BEFORE UPDATE ON public.items
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_set_updated_at();

COMMENT ON TABLE public.items IS 'Master barang RAW (bahan mentah) dan FG (barang jadi) beserta rasio konversi dan toleransi susut.';
COMMENT ON COLUMN public.items.rasio_konversi IS 'Pada item FG: jumlah satuan RAW per 1 satuan FG. Pada item RAW: 1.0000.';
COMMENT ON COLUMN public.items.tolerance_loss_pct IS 'Persentase batas susut yang diizinkan (0.00 s.d. 100.00).';

-- =============================================================================
-- 4. TABEL `job_batches`
-- Header transaksi siklus tertutup (1 Nomor Batch & 1 QR Token per siklus).
-- CATATAN:
--   - Validasi bahwa `item_raw_id` bertipe 'RAW' dan `item_fg_id` bertipe 'FG'
--     wajib ditegakkan di backend API dalam transaksi pembuatan batch.
--   - `idempotency_key` opsional (nullable) mencegah duplikasi batch saat
--     pengiriman ulang dari Android karena jaringan gudang putus.
-- =============================================================================
CREATE TABLE IF NOT EXISTS public.job_batches (
    id                  UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    batch_no            VARCHAR(40)     NOT NULL,
    qr_token            UUID            NOT NULL DEFAULT gen_random_uuid(),
    item_raw_id         UUID            NOT NULL REFERENCES public.items(id) ON DELETE RESTRICT,
    item_fg_id          UUID            NOT NULL REFERENCES public.items(id) ON DELETE RESTRICT,

    -- Kuantitas tiap fase
    qty_kirim           NUMERIC(14,3)   NOT NULL,
    qty_diterima        NUMERIC(14,3),
    qty_jadi            NUMERIC(14,3),
    qty_ng              NUMERIC(14,3),
    qty_sisa            NUMERIC(14,3),
    qty_terima_balik    NUMERIC(14,3),

    -- Status linear utama & status selisih paralel
    status              VARCHAR(20)     NOT NULL DEFAULT 'DIKIRIM',
    discrepancy_status  VARCHAR(15)     NOT NULL DEFAULT 'NONE',
    discrepancy_stage   VARCHAR(20),

    -- Aktor & timestamp per fase
    requested_by        UUID            REFERENCES public.users(id) ON DELETE RESTRICT,
    requested_at        TIMESTAMPTZ,
    created_by          UUID            NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    sent_at             TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    received_by         UUID            REFERENCES public.users(id) ON DELETE RESTRICT,
    received_at         TIMESTAMPTZ,
    processed_by        UUID            REFERENCES public.users(id) ON DELETE RESTRICT,
    processed_at        TIMESTAMPTZ,
    returned_by         UUID            REFERENCES public.users(id) ON DELETE RESTRICT,
    returned_at         TIMESTAMPTZ,
    closed_by           UUID            REFERENCES public.users(id) ON DELETE RESTRICT,
    closed_at           TIMESTAMPTZ,

    -- SLA & metadata tambahan
    due_at              TIMESTAMPTZ     NOT NULL,
    catatan             TEXT,
    idempotency_key     VARCHAR(128),
    created_at          TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    -- Unik
    CONSTRAINT uq_job_batches_batch_no UNIQUE (batch_no),
    CONSTRAINT uq_job_batches_qr_token UNIQUE (qr_token),

    -- Validasi nilai enum & kuantitas
    CONSTRAINT chk_job_batches_batch_no_not_blank CHECK (NULLIF(BTRIM(batch_no), '') IS NOT NULL),
    CONSTRAINT chk_distinct_raw_fg CHECK (item_raw_id <> item_fg_id),
    CONSTRAINT chk_job_batches_qty_kirim_pos CHECK (qty_kirim > 0),
    CONSTRAINT chk_job_batches_qty_diterima_nonneg CHECK (qty_diterima IS NULL OR qty_diterima >= 0),
    CONSTRAINT chk_job_batches_qty_jadi_nonneg CHECK (qty_jadi IS NULL OR qty_jadi >= 0),
    CONSTRAINT chk_job_batches_qty_ng_nonneg CHECK (qty_ng IS NULL OR qty_ng >= 0),
    CONSTRAINT chk_job_batches_qty_sisa_nonneg CHECK (qty_sisa IS NULL OR qty_sisa >= 0),
    CONSTRAINT chk_job_batches_qty_terima_balik_nonneg CHECK (qty_terima_balik IS NULL OR qty_terima_balik >= 0),
    CONSTRAINT chk_job_batches_status CHECK (
        status IN ('REQUESTED', 'DIKIRIM', 'DITERIMA', 'SELESAI_PROSES', 'DIKIRIM_BALIK', 'CLOSED')
    ),
    CONSTRAINT chk_job_batches_discrepancy_status CHECK (
        discrepancy_status IN ('NONE', 'OPEN', 'RESOLVED')
    ),
    CONSTRAINT chk_job_batches_discrepancy_stage CHECK (
        discrepancy_stage IS NULL
        OR discrepancy_stage IN ('PENERIMAAN', 'KONVERSI', 'TERIMA_BALIK')
    ),
    CONSTRAINT chk_job_batches_discrepancy_sync CHECK (
        (discrepancy_status = 'NONE' AND discrepancy_stage IS NULL)
        OR (discrepancy_status IN ('OPEN', 'RESOLVED') AND discrepancy_stage IS NOT NULL)
    ),
    CONSTRAINT chk_closed_requires_timestamps CHECK (
        status <> 'CLOSED' OR (
            sent_at IS NOT NULL
            AND received_at IS NOT NULL
            AND processed_at IS NOT NULL
            AND returned_at IS NOT NULL
            AND closed_at IS NOT NULL
            AND received_by IS NOT NULL
            AND processed_by IS NOT NULL
            AND returned_by IS NOT NULL
            AND closed_by IS NOT NULL
            AND qty_diterima IS NOT NULL
            AND qty_jadi IS NOT NULL
            AND qty_ng IS NOT NULL
            AND qty_sisa IS NOT NULL
            AND qty_terima_balik IS NOT NULL
            AND discrepancy_status <> 'OPEN'
        )
    )
);

-- Index untuk performa query operasional, dashboard QCC, dan deteksi overdue
CREATE INDEX IF NOT EXISTS idx_job_batches_status
    ON public.job_batches (status);

CREATE INDEX IF NOT EXISTS idx_job_batches_discrepancy_status
    ON public.job_batches (discrepancy_status)
    WHERE discrepancy_status = 'OPEN';

CREATE INDEX IF NOT EXISTS idx_job_batches_due_at_active
    ON public.job_batches (due_at)
    WHERE status <> 'CLOSED';

CREATE INDEX IF NOT EXISTS idx_job_batches_sent_at
    ON public.job_batches (sent_at DESC);

CREATE INDEX IF NOT EXISTS idx_job_batches_item_raw_id
    ON public.job_batches (item_raw_id);

CREATE INDEX IF NOT EXISTS idx_job_batches_item_fg_id
    ON public.job_batches (item_fg_id);

CREATE INDEX IF NOT EXISTS idx_job_batches_created_by
    ON public.job_batches (created_by);

CREATE UNIQUE INDEX IF NOT EXISTS uq_job_batches_idempotency_key
    ON public.job_batches (idempotency_key)
    WHERE idempotency_key IS NOT NULL;

-- Urutan eksekusi trigger BEFORE UPDATE di PostgreSQL adalah alfabetis:
-- `trg_01_...` (cek lock CLOSED) berjalan SEBELUM `trg_02_...` (set updated_at).
DROP TRIGGER IF EXISTS trg_01_job_batches_lock_closed ON public.job_batches;
CREATE TRIGGER trg_01_job_batches_lock_closed
    BEFORE UPDATE OR DELETE ON public.job_batches
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_lock_closed_batch();

DROP TRIGGER IF EXISTS trg_02_job_batches_set_updated_at ON public.job_batches;
CREATE TRIGGER trg_02_job_batches_set_updated_at
    BEFORE UPDATE ON public.job_batches
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_set_updated_at();

COMMENT ON TABLE public.job_batches IS 'Transaksi siklus tertutup 1 batch pengiriman bahan mentah hingga terima balik barang jadi.';
COMMENT ON COLUMN public.job_batches.qr_token IS 'Satu-satunya payload yang dienkode ke dalam QR Code (UUID v4 acak, tanpa data bisnis polos).';
COMMENT ON COLUMN public.job_batches.batch_no IS 'Nomor batch ramah manusia (format QCC-YYYY-NNN) yang dicetak sebagai fallback teks di bawah QR.';
COMMENT ON COLUMN public.job_batches.sent_at IS 'Timestamp operasional resmi pengiriman batch; dipakai untuk lead_time_jam, elapsed_jam, filter tanggal, dan urutan default.';
COMMENT ON COLUMN public.job_batches.created_at IS 'Metadata audit waktu baris dibuat di database (selaras dengan updated_at; bukan acuan utama SLA/KPI).';

-- =============================================================================
-- 5. TABEL `movement_logs`
-- Audit trail append-only untuk seluruh peristiwa serah terima, selisih, dan
-- koreksi approval Leader.
-- =============================================================================
CREATE TABLE IF NOT EXISTS public.movement_logs (
    id              UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    batch_id        UUID            NOT NULL REFERENCES public.job_batches(id) ON DELETE RESTRICT,
    tahap           VARCHAR(24)     NOT NULL,
    qty_input       NUMERIC(14,3),
    qty_ng          NUMERIC(14,3),
    qty_sisa        NUMERIC(14,3),
    user_id         UUID            NOT NULL REFERENCES public.users(id) ON DELETE RESTRICT,
    approved_by     UUID            REFERENCES public.users(id) ON DELETE RESTRICT,
    waktu_scan      TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    catatan         TEXT,
    foto_bukti      TEXT,
    payload_diff    JSONB,
    idempotency_key VARCHAR(128),
    created_at      TIMESTAMPTZ     NOT NULL DEFAULT NOW(),

    CONSTRAINT chk_movement_logs_tahap CHECK (
        tahap IN (
            'REQUESTED',
            'DIKIRIM',
            'DITERIMA',
            'FLAG_SELISIH',
            'APPROVAL_KOREKSI',
            'SELESAI_PROSES',
            'DIKIRIM_BALIK',
            'CLOSED'
        )
    ),
    CONSTRAINT chk_movement_logs_qty_input_nonneg CHECK (qty_input IS NULL OR qty_input >= 0),
    CONSTRAINT chk_movement_logs_qty_ng_nonneg CHECK (qty_ng IS NULL OR qty_ng >= 0),
    CONSTRAINT chk_movement_logs_qty_sisa_nonneg CHECK (qty_sisa IS NULL OR qty_sisa >= 0),
    -- FLAG_SELISIH wajib menyertakan alasan (`catatan`) dan path objek foto bukti
    CONSTRAINT chk_movement_logs_flag_requires_evidence CHECK (
        tahap <> 'FLAG_SELISIH' OR (
            NULLIF(BTRIM(catatan), '') IS NOT NULL
            AND NULLIF(BTRIM(foto_bukti), '') IS NOT NULL
        )
    ),
    -- APPROVAL_KOREKSI wajib menyertakan approver (`approved_by`) dan alasan (`catatan`)
    CONSTRAINT chk_movement_logs_approval_requires_reason CHECK (
        tahap <> 'APPROVAL_KOREKSI' OR (
            approved_by IS NOT NULL
            AND NULLIF(BTRIM(catatan), '') IS NOT NULL
        )
    )
);

CREATE INDEX IF NOT EXISTS idx_movement_logs_batch_waktu
    ON public.movement_logs (batch_id, waktu_scan DESC);

CREATE INDEX IF NOT EXISTS idx_movement_logs_tahap
    ON public.movement_logs (tahap);

CREATE INDEX IF NOT EXISTS idx_movement_logs_user_id
    ON public.movement_logs (user_id);

CREATE INDEX IF NOT EXISTS idx_movement_logs_approved_by
    ON public.movement_logs (approved_by)
    WHERE approved_by IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_movement_logs_idempotency_key
    ON public.movement_logs (idempotency_key)
    WHERE idempotency_key IS NOT NULL;

DROP TRIGGER IF EXISTS trg_movement_logs_prevent_mutation ON public.movement_logs;
CREATE TRIGGER trg_movement_logs_prevent_mutation
    BEFORE UPDATE OR DELETE ON public.movement_logs
    FOR EACH ROW
    EXECUTE FUNCTION public.fn_prevent_log_mutation();

COMMENT ON TABLE public.movement_logs IS 'Log audit append-only seluruh pergerakan batch, Flag Selisih, dan Approval Koreksi Leader.';
COMMENT ON COLUMN public.movement_logs.foto_bukti IS 'Path objek relatif di bucket privat Supabase Storage `bukti-selisih` (bukan URL publik permanen).';
COMMENT ON COLUMN public.movement_logs.payload_diff IS 'Snapshot perubahan before/after atau detail perhitungan material balance dalam format JSONB.';

-- =============================================================================
-- 6. TABEL `app_versions`
-- Kontrol versi rilis Android `.apk` (mendukung soft update & force update).
-- =============================================================================
CREATE TABLE IF NOT EXISTS public.app_versions (
    id                UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    platform          VARCHAR(20)   NOT NULL DEFAULT 'android',
    version_name      VARCHAR(32)   NOT NULL,
    version_code      INTEGER       NOT NULL,
    min_version_code  INTEGER       NOT NULL,
    download_url      TEXT          NOT NULL,
    release_notes     TEXT,
    is_active         BOOLEAN       NOT NULL DEFAULT true,
    created_at        TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    CONSTRAINT uq_app_versions_platform_code UNIQUE (platform, version_code),
    CONSTRAINT chk_app_versions_platform CHECK (platform IN ('android')),
    CONSTRAINT chk_app_versions_version_name_not_blank CHECK (NULLIF(BTRIM(version_name), '') IS NOT NULL),
    CONSTRAINT chk_app_versions_code_positive CHECK (version_code > 0),
    CONSTRAINT chk_app_versions_min_code_valid CHECK (min_version_code > 0 AND min_version_code <= version_code),
    CONSTRAINT chk_app_versions_download_url_not_blank CHECK (NULLIF(BTRIM(download_url), '') IS NOT NULL)
);

-- Menjamin hanya ada maksimal 1 versi aktif per platform untuk endpoint GET /api/app/version
CREATE UNIQUE INDEX IF NOT EXISTS uq_app_versions_active_platform
    ON public.app_versions (platform)
    WHERE is_active = true;

COMMENT ON TABLE public.app_versions IS 'Metadata rilis distribusi internal APK Android untuk mekanisme in-app / force update.';
COMMENT ON COLUMN public.app_versions.download_url IS 'URL HTTPS rilis publik (mis. GitHub Releases / bucket publik terpisah) ATAU path objek bucket privat berformat `private://<bucket>/<path>` yang wajib ditukar Signed URL segar oleh GET /api/app/version. Jangan simpan APK di bucket bukti-selisih.';

-- =============================================================================
-- 7. VIEW `v_qcc_batch_summary`
-- Agregasi otomatis metrik material balance, yield, lead time, dan overdue.
-- Menggunakan `security_invoker = true` (fitur PostgreSQL 15+) agar selalu
-- menghormati RLS tabel sumber jika diakses oleh role non-superuser.
-- =============================================================================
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
    -- Total RAW Terhitung = ((qty_jadi + qty_ng) * rasio_konversi) + qty_sisa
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
    -- (nilai negatif < 0 berarti output melebihi bahan diterima dan dianggap anomali)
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

    -- Lead time siklus selesai dalam jam (NULL bila batch belum CLOSED agar AVG tidak bias)
    CASE
        WHEN jb.closed_at IS NOT NULL
        THEN ROUND((EXTRACT(EPOCH FROM (jb.closed_at - jb.sent_at)) / 3600.0)::numeric, 2)
        ELSE NULL
    END AS lead_time_jam,

    -- Durasi berjalan (aging) untuk monitoring real-time batch aktif maupun selesai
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

COMMENT ON VIEW public.v_qcc_batch_summary IS 'View agregasi KPI QCC: total_raw_terhitung, selisih_raw, yield_pct, lead_time_jam, dan is_overdue.';

-- =============================================================================
-- 8. ROW LEVEL SECURITY (RLS) — TERKUNCI TANPA POLICY PUBLIK
-- Seluruh akses data WAJIB melalui Vercel Serverless API (server-side role).
-- Tidak ada CREATE POLICY untuk `anon` atau `authenticated`.
-- =============================================================================
ALTER TABLE public.users            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.refresh_tokens   ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.idempotency_keys ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.items            ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.job_batches      ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.movement_logs    ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_versions     ENABLE ROW LEVEL SECURITY;
