-- =========================================================
-- Admin: storefront URL setting, wallet top-up realtime, top-up statuses
-- Date: 2026-10-13
--
-- Context
--   The Android SMS gateway app posts to the STOREFRONT domain, which owns
--   SMS matching and wallet crediting. The admin only issues API keys and
--   reviews wallet top-ups by hand.
--
--   This migration supports that split:
--     1. public_site_url  — where the Android app should point (app_config,
--                           deliberately NOT in app_settings, because
--                           app_settings has a public anon-readable policy).
--     2. wallet_topups    — added to supabase_realtime so the admin list
--                           updates when the storefront auto-approves a row.
--     3. topup status domain widened to include 'failed' (the admin Reject
--                           action) alongside pending/approved/manual_review.
--
-- No schema changes to payment_api_keys or wallet_topups columns. Safe to re-run.
-- =========================================================

-- ---------------------------------------------------------------
-- 1) Storefront public URL
--
-- app_config.value is jsonb and the admin UI stores { "value": "..." },
-- matching every other app_config row. is_public is false: nothing on the
-- public site needs to read this, and the gateway URL should not be
-- enumerable by anon callers.
-- ---------------------------------------------------------------

INSERT INTO public.app_config (key, value, is_public)
VALUES ('public_site_url', jsonb_build_object('value', ''), false)
ON CONFLICT (key) DO NOTHING;

-- ---------------------------------------------------------------
-- 2) wallet_topups in the realtime publication
--
-- The admin subscribes to postgres_changes so an approve that happens on
-- the storefront appears without a manual refresh. REPLICA IDENTITY FULL
-- so UPDATE payloads carry the new status.
-- ---------------------------------------------------------------

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
     WHERE pubname = 'supabase_realtime'
       AND schemaname = 'public'
       AND tablename = 'wallet_topups'
  ) THEN
    BEGIN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.wallet_topups;
      RAISE NOTICE 'added wallet_topups to supabase_realtime';
    EXCEPTION WHEN duplicate_object THEN
      RAISE NOTICE 'wallet_topups already in supabase_realtime';
    END;
  END IF;
END;
$$;

ALTER TABLE public.wallet_topups REPLICA IDENTITY FULL;

-- ---------------------------------------------------------------
-- 3) Top-up status domain
--
-- 'failed' is what the admin Reject button writes. The column has no CHECK
-- constraint today; adding one NOT VALID keeps this migration from failing
-- on existing rows while still constraining every new write.
--
-- 'rejected' is included because older admin rejections wrote that value;
-- without it, the constraint would reject a retry on historical rows.
-- ---------------------------------------------------------------

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'wallet_topups_status_check'
  ) THEN
    ALTER TABLE public.wallet_topups
      ADD CONSTRAINT wallet_topups_status_check
      CHECK (status IN ('pending', 'approved', 'failed', 'manual_review', 'rejected'))
      NOT VALID;
  END IF;
END;
$$;

-- Report offenders. Read before running VALIDATE at the bottom.
DO $$
DECLARE bad bigint;
BEGIN
  SELECT count(*) INTO bad
    FROM public.wallet_topups
   WHERE status NOT IN ('pending','approved','failed','manual_review','rejected');

  RAISE NOTICE 'wallet_topups with an out-of-domain status: %', bad;
  IF bad > 0 THEN
    RAISE WARNING 'wallet_topups_status_check is NOT VALID — % row(s) would fail it', bad;
  END IF;
END;
$$;

-- Once the count above is 0:
-- ALTER TABLE public.wallet_topups VALIDATE CONSTRAINT wallet_topups_status_check;
-- =========================================================