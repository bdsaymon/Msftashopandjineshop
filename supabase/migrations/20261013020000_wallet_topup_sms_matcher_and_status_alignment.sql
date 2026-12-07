-- =========================================================
-- Payment flow alignment: wallet top-up SMS matching + payment_status fix
-- Date: 2026-10-13
--
-- Why
--   The storefront repo added create_user_order / create_wallet_topup /
--   try_credit_wallet_topup in its own migration file. Two problems:
--
--   1. try_credit_wallet_topup was never called from anywhere, so an SMS
--      arriving from the Android gateway never settled a top-up.
--      The server code that calls it now lives in
--      src/lib/payment-verify.server.ts (ingestSmsRecord).
--
--   2. create_user_order wrote payment_status = 'pending', but this
--      database's canonical initial value is 'unpaid' (column default
--      since 20260819212033), and the CHECK constraint added in
--      20261012010000_harden_orders_status_and_payment.sql only allows
--      unpaid / verified / manual_review. 'pending' would have made every
--      storefront checkout throw a check_violation.
--
-- This migration is the admin repo's copy of the corrected definitions and
-- supersedes the storefront file. All three functions are CREATE OR REPLACE,
-- so applying it after (or before) the storefront migration converges on
-- the same body either way.
--
-- Safe to re-run.
-- =========================================================

-- ---------------------------------------------------------------
-- 1. create_user_order — payment_status 'unpaid', not 'pending'
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.create_user_order(
  p_product_slug   text,
  p_package_label  text,
  p_account_link   text,
  p_payment_method text,
  p_trx_id         text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  uid          uuid := auth.uid();
  prod         public.products%ROWTYPE;
  pkg          jsonb;
  found_pkg    jsonb := NULL;
  base_price   numeric := 0;
  adj          numeric := 0;
  instant_pct  numeric := 5;
  is_instant   boolean := false;
  final_price  numeric := 0;
  v_method     text;
  v_trx_key    text;
  v_row        public.orders%ROWTYPE;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '28000';
  END IF;

  IF coalesce(btrim(p_product_slug), '') = '' OR length(p_product_slug) > 160
     OR coalesce(btrim(p_package_label), '') = '' OR length(p_package_label) > 240
     OR length(coalesce(p_account_link, '')) > 4000
     OR coalesce(btrim(p_payment_method), '') = '' OR length(p_payment_method) > 400
     OR length(coalesce(p_trx_id, '')) > 60 THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = 'check_violation';
  END IF;

  -- Fail closed: this function relies on the pricing/debit trigger being present.
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgname = 'trg_enforce_order_price_and_debit'
      AND tgrelid = 'public.orders'::regclass
      AND NOT tgisinternal
  ) THEN
    RAISE EXCEPTION 'order_pricing_trigger_missing' USING ERRCODE = 'check_violation';
  END IF;

  IF p_product_slug = 'wallet-topup' THEN
    RAISE EXCEPTION 'use_create_wallet_topup' USING ERRCODE = 'check_violation';
  END IF;

  SELECT * INTO prod FROM public.products WHERE slug = p_product_slug AND status = 'active' LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'unknown_product' USING ERRCODE = 'check_violation';
  END IF;

  IF prod.packages IS NOT NULL AND jsonb_typeof(prod.packages) = 'array' THEN
    FOR pkg IN SELECT * FROM jsonb_array_elements(prod.packages) LOOP
      IF coalesce(pkg->>'label', '') = p_package_label THEN
        found_pkg := pkg;
        EXIT;
      END IF;
    END LOOP;
  END IF;
  IF found_pkg IS NULL THEN
    RAISE EXCEPTION 'unknown_package' USING ERRCODE = 'check_violation';
  END IF;
  base_price := coalesce((found_pkg->>'price')::numeric, 0);

  SELECT coalesce((value)::text::numeric, 0) INTO adj
    FROM public.app_settings WHERE key = 'price_adjustment_sar' LIMIT 1;
  adj := coalesce(adj, 0);
  SELECT coalesce((value)::text::numeric, 5) INTO instant_pct
    FROM public.app_settings WHERE key = 'instant_pay_extra_percent' LIMIT 1;
  instant_pct := coalesce(instant_pct, 5);

  v_method := btrim(p_payment_method);
  IF lower(v_method) = 'wallet pay' THEN
    v_method := 'Wallet Pay';
  END IF;

  is_instant := v_method ILIKE 'instant%' OR v_method ILIKE '%instant pay%';
  final_price := base_price + adj;
  IF is_instant THEN
    final_price := final_price * (1 + instant_pct / 100.0);
  END IF;
  final_price := round(final_price::numeric, 2);

  IF final_price <= 0 THEN
    RAISE EXCEPTION 'invalid_price' USING ERRCODE = 'check_violation';
  END IF;

  v_trx_key := upper(regexp_replace(coalesce(p_trx_id, ''), '[^A-Za-z0-9]', '', 'g'));
  IF v_trx_key <> '' THEN
    IF length(v_trx_key) < 6 THEN
      RAISE EXCEPTION 'invalid_trx' USING ERRCODE = 'check_violation';
    END IF;
    IF EXISTS (SELECT 1 FROM public.orders WHERE trx_key = v_trx_key)
       OR EXISTS (SELECT 1 FROM public.wallet_topups WHERE trx_key = v_trx_key)
       OR EXISTS (SELECT 1 FROM public.payment_verification_logs
                  WHERE trx_key = v_trx_key AND status = 'verified') THEN
      RAISE EXCEPTION 'duplicate_trx' USING ERRCODE = 'unique_violation';
    END IF;
  ELSIF v_method <> 'Wallet Pay' THEN
    RAISE EXCEPTION 'trx_required' USING ERRCODE = 'check_violation';
  END IF;

  INSERT INTO public.orders (
    user_id, product_slug, product_name, package_label, price,
    account_link, payment_method, status, payment_status, trx_key
  ) VALUES (
    uid, prod.slug, prod.name, p_package_label, final_price,
    coalesce(p_account_link, ''), v_method, 'processing', 'unpaid', NULLIF(v_trx_key, '')
  )
  RETURNING * INTO v_row;

  RETURN jsonb_build_object(
    'order_id', v_row.id,
    'price', v_row.price,
    'status', v_row.status,
    'payment_status', v_row.payment_status,
    'created_at', v_row.created_at
  );
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'duplicate_trx' USING ERRCODE = 'unique_violation';
END;
$$;

REVOKE ALL ON FUNCTION public.create_user_order(text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_user_order(text, text, text, text, text) TO authenticated;

-- ---------------------------------------------------------------
-- 2. try_credit_wallet_topup — SMS <-> pending top-up matcher
--
-- Exact TrxID + amount match credits through approve_wallet_topup, which
-- is already atomic and idempotent. Anything doubtful goes to
-- manual_review and is never auto-credited.
--
-- service_role only: the Android gateway reaches this through the server
-- endpoint, never straight from a browser.
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.try_credit_wallet_topup(_trx_key text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  t        public.wallet_topups%ROWTYPE;
  s        public.payment_sms_inbox%ROWTYPE;
  reason   text := NULL;
  t_method text;
  s_method text;
  t_phone  text;
  s_phone  text;
  result   jsonb;
BEGIN
  IF coalesce(_trx_key, '') = '' THEN
    RETURN jsonb_build_object('matched', false, 'reason', 'no_trx');
  END IF;

  SELECT * INTO t FROM public.wallet_topups
   WHERE trx_key = _trx_key AND status = 'pending' FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('matched', false, 'reason', 'no_pending_topup');
  END IF;

  SELECT * INTO s FROM public.payment_sms_inbox WHERE trx_key = _trx_key FOR UPDATE;
  IF NOT FOUND THEN
    -- The SMS has not reached the server yet: stay pending. A later SMS
    -- will call this again and settle it.
    RETURN jsonb_build_object('matched', false, 'reason', 'sms_not_found', 'topup_id', t.id);
  END IF;

  IF s.consumed_at IS NOT NULL THEN
    UPDATE public.wallet_topups
       SET status = 'failed', note = 'This TrxID was already used for another payment.'
     WHERE id = t.id;
    RETURN jsonb_build_object('matched', true, 'status', 'failed', 'topup_id', t.id,
                              'reason', 'sms_already_consumed');
  END IF;

  IF s.amount IS NULL OR abs(round(s.amount, 2) - round(t.amount, 2)) > 0.01 THEN
    reason := format('Amount mismatch: requested %s, SMS %s', round(t.amount, 2),
                     coalesce(round(s.amount, 2)::text, 'unknown'));
  END IF;

  IF reason IS NULL THEN
    t_method := lower(coalesce(t.method, ''));
    s_method := lower(coalesce(s.payment_method, 'unknown'));
    IF s_method <> 'unknown' AND position(s_method IN t_method) = 0 THEN
      reason := format('Payment method mismatch: requested %s, SMS %s', t.method, s.payment_method);
    END IF;
  END IF;

  IF reason IS NULL THEN
    t_phone := right(regexp_replace(coalesce(t.sender, ''), '\D', '', 'g'), 11);
    s_phone := right(regexp_replace(coalesce(s.sender_number, ''), '\D', '', 'g'), 11);
    IF length(t_phone) = 11 AND length(s_phone) = 11 AND t_phone <> s_phone THEN
      reason := 'Sender number differs from the number in the SMS';
    END IF;
  END IF;

  IF reason IS NOT NULL THEN
    UPDATE public.wallet_topups
       SET status = 'manual_review', note = reason, matched_sms = s.raw_sms_text
     WHERE id = t.id;
    RETURN jsonb_build_object('matched', true, 'status', 'manual_review', 'topup_id', t.id,
                              'reason', reason);
  END IF;

  result := public.approve_wallet_topup(t.id, NULL, s.raw_sms_text);
  IF coalesce((result->>'ok')::boolean, false) THEN
    UPDATE public.payment_sms_inbox SET consumed_at = now() WHERE id = s.id;
    UPDATE public.wallet_topups SET note = 'Auto-verified from payment SMS' WHERE id = t.id;
    RETURN jsonb_build_object('matched', true, 'status', 'approved', 'topup_id', t.id,
                              'amount', t.amount);
  END IF;

  RETURN jsonb_build_object('matched', true, 'status', 'failed', 'topup_id', t.id,
                            'reason', coalesce(result->>'reason', 'approve_failed'));
END;
$$;

REVOKE ALL ON FUNCTION public.try_credit_wallet_topup(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.try_credit_wallet_topup(text) TO service_role;

-- ---------------------------------------------------------------
-- 3. create_wallet_topup — customer requests a top-up
--
-- order_id is set by the server so a customer can no longer point a
-- top-up at someone else's order. The tracking order uses
-- payment_status 'unpaid' for the same reason as create_user_order.
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.create_wallet_topup(
  p_amount  numeric,
  p_method  text,
  p_sender  text,
  p_trx_id  text
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  uid        uuid := auth.uid();
  v_trx_key  text;
  v_order_id uuid;
  v_topup_id uuid;
  v_match    jsonb;
  v_status   text;
  v_symbol   text := '৳';
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '28000';
  END IF;
  IF p_amount IS NULL OR p_amount < 50 OR p_amount > 500000 THEN
    RAISE EXCEPTION 'invalid_amount' USING ERRCODE = 'check_violation';
  END IF;
  IF coalesce(btrim(p_method), '') = '' OR length(p_method) > 120
     OR length(coalesce(p_sender, '')) > 120 THEN
    RAISE EXCEPTION 'invalid_input' USING ERRCODE = 'check_violation';
  END IF;

  v_trx_key := upper(regexp_replace(coalesce(p_trx_id, ''), '[^A-Za-z0-9]', '', 'g'));
  IF length(v_trx_key) < 6 OR length(v_trx_key) > 40 THEN
    RAISE EXCEPTION 'invalid_trx' USING ERRCODE = 'check_violation';
  END IF;

  IF EXISTS (SELECT 1 FROM public.wallet_topups WHERE trx_key = v_trx_key)
     OR EXISTS (SELECT 1 FROM public.orders WHERE trx_key = v_trx_key)
     OR EXISTS (SELECT 1 FROM public.payment_verification_logs
                WHERE trx_key = v_trx_key AND status = 'verified') THEN
    RAISE EXCEPTION 'duplicate_trx' USING ERRCODE = 'unique_violation';
  END IF;

  INSERT INTO public.orders (
    user_id, product_slug, product_name, package_label, price,
    account_link, payment_method, status, payment_status
  ) VALUES (
    uid, 'wallet-topup', 'Wallet Add Money', '+' || trim_scale(round(p_amount, 2))::text || ' ' || v_symbol,
    round(p_amount, 2),
    coalesce((SELECT email FROM auth.users WHERE id = uid), 'wallet'),
    btrim(p_method) || ' • ' || coalesce(nullif(btrim(p_sender), ''), 'n/a') || ' • TrxID: ' || v_trx_key,
    'processing', 'unpaid'
  ) RETURNING id INTO v_order_id;

  INSERT INTO public.wallet_topups (user_id, order_id, amount, method, sender, trx_id)
  VALUES (uid, v_order_id, round(p_amount, 2), btrim(p_method), nullif(btrim(p_sender), ''), v_trx_key)
  RETURNING id INTO v_topup_id;

  -- The SMS may already be waiting in the inbox: settle immediately.
  v_match := public.try_credit_wallet_topup(v_trx_key);
  SELECT status INTO v_status FROM public.wallet_topups WHERE id = v_topup_id;

  RETURN jsonb_build_object(
    'topup_id', v_topup_id,
    'order_id', v_order_id,
    'status', v_status,
    'reason', v_match->>'reason'
  );
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'duplicate_trx' USING ERRCODE = 'unique_violation';
END;
$$;

REVOKE ALL ON FUNCTION public.create_wallet_topup(numeric, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_wallet_topup(numeric, text, text, text) TO authenticated;

-- ---------------------------------------------------------------
-- 4. wallet_topups realtime (idempotent — the storefront migration and
--    20261013010000 both try to add it)
-- ---------------------------------------------------------------

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = 'wallet_topups'
  ) THEN
    BEGIN
      ALTER PUBLICATION supabase_realtime ADD TABLE public.wallet_topups;
    EXCEPTION WHEN duplicate_object THEN
      NULL;
    END;
  END IF;
END $$;
-- =========================================================