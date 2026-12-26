-- =============================================================================
-- QCC-IMS v2.3 — Firebase Cloud Messaging (FCM) Device Tokens
-- Aditif: menyimpan token perangkat Android untuk Push Notification real-time.
-- Keamanan: RLS aktif tanpa policy publik (akses server-side via Transaction Pooler).
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.user_device_tokens (
  id          UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     UUID         NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  fcm_token   TEXT         NOT NULL,
  platform    VARCHAR(20)  NOT NULL DEFAULT 'android' CHECK (platform IN ('android', 'ios', 'web')),
  device_name VARCHAR(120),
  is_active   BOOLEAN      NOT NULL DEFAULT TRUE,
  created_at  TIMESTAMPTZ  NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ  NOT NULL DEFAULT now(),
  CONSTRAINT uq_user_device_tokens_fcm_token UNIQUE (fcm_token)
);

CREATE INDEX IF NOT EXISTS idx_user_device_tokens_user_active
  ON public.user_device_tokens (user_id)
  WHERE is_active = TRUE;

DROP TRIGGER IF EXISTS trg_user_device_tokens_updated_at ON public.user_device_tokens;
CREATE TRIGGER trg_user_device_tokens_updated_at
  BEFORE UPDATE ON public.user_device_tokens
  FOR EACH ROW EXECUTE FUNCTION public.fn_set_updated_at();

ALTER TABLE public.user_device_tokens ENABLE ROW LEVEL SECURITY;
