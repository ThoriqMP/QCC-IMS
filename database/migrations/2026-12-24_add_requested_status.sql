-- Migrasi idempotent: Menambahkan dukungan Request Pemesanan Bahan oleh Penerima (status REQUESTED)
-- serta kolom foto_item opsional pada items.

ALTER TABLE public.items
    ADD COLUMN IF NOT EXISTS foto_item TEXT;

ALTER TABLE public.job_batches
    ADD COLUMN IF NOT EXISTS requested_by UUID REFERENCES public.users(id) ON DELETE RESTRICT,
    ADD COLUMN IF NOT EXISTS requested_at TIMESTAMPTZ;

ALTER TABLE public.job_batches
    DROP CONSTRAINT IF EXISTS chk_job_batches_status;
ALTER TABLE public.job_batches
    ADD CONSTRAINT chk_job_batches_status CHECK (
        status IN ('REQUESTED', 'DIKIRIM', 'DITERIMA', 'SELESAI_PROSES', 'DIKIRIM_BALIK', 'CLOSED')
    );

ALTER TABLE public.movement_logs
    DROP CONSTRAINT IF EXISTS chk_movement_logs_tahap;
ALTER TABLE public.movement_logs
    ADD CONSTRAINT chk_movement_logs_tahap CHECK (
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
    );
