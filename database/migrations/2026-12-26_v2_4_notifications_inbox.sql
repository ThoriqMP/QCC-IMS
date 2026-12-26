-- =============================================================================
-- QCC-IMS v2.4 — Bank Notifikasi (In-App Notification Inbox & History)
-- Menyimpan seluruh notifikasi per user (belum dibaca & riwayat) agar notifikasi
-- tidak pernah hilang meski token habis atau notifikasi OS di-swipe.
-- Keamanan: RLS aktif tanpa policy publik.
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.user_notifications (
  id         UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id    UUID         NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  title      VARCHAR(160) NOT NULL,
  body       TEXT         NOT NULL,
  event_type VARCHAR(40)  NOT NULL DEFAULT 'general',
  part_id    UUID         REFERENCES public.fg_parts(id) ON DELETE SET NULL,
  sj_no      VARCHAR(80),
  payload    JSONB        NOT NULL DEFAULT '{}'::jsonb,
  is_read    BOOLEAN      NOT NULL DEFAULT FALSE,
  read_at    TIMESTAMPTZ,
  created_at TIMESTAMPTZ  NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_user_notifications_user_created
  ON public.user_notifications (user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_user_notifications_user_unread
  ON public.user_notifications (user_id)
  WHERE is_read = FALSE;

ALTER TABLE public.user_notifications ENABLE ROW LEVEL SECURITY;
