-- =========================================================
-- Phase 2 — orders / payments / pricing fixes
-- Date: 2026-11-29 (FIX_REPORT_BN.md: S3/D1, I1, I2, I3, I5, I7, D2)
--
-- What this migration does
--   S3/D1  Add the missing `orders.trx_key` column (nullable, indexed)
--          that `create_user_order` / `create_wallet_topup` already
--          read and write (20261013 migration lines ~130,142-145,306).
--          Without it every checkout fails with "column does not exist".
--   I7     New orders start as `status = 'pending'` (not 'processing')
--          so the admin pending filter actually matches shop orders.
--          `create_user_order` and the `create_wallet_topup` tracking
--          order both change. `approve_wallet_topup` still moves its
--          tracking order to 'complete' on approval.
--   I2     `discount_percent` is finally charged, not just displayed:
--          both `create_user_order` and the BEFORE INSERT price trigger
--          now apply `products.discount_percent` to the package price,
--          so the charged price equals the discounted price the shop
--          shows (use-live-catalog.ts) — and the wallet-balance check
--          in the trigger uses that same discounted price.
--   I5     Real coupon checkout: `orders.coupon_code` /
--          `orders.coupon_discount`, a `validate_coupon()` quote
--          function for the checkout UI, and coupon validation +
--          `coupon_redemptions` recording inside `create_user_order`.
--          The price trigger re-derives the coupon discount from the
--          `coupons` table, so a forged `coupon_discount` on a direct
--          insert is always overwritten with the real value (or 0).
--   I3     Stock is decremented when money is actually taken — at
--          order creation for Wallet Pay (already debited there) and
--          via `decrement_product_stock()` from the payment-verify
--          server path when a gateway payment is verified — never
--          below zero (`stock > 0` guard), with an
--          `inventory_movements` row so the sale shows in Inventory.
--          Deliberately NO hard block on `stock <= 0` here: the
--          historic seed left every product at the DB default 0, so a
--          DB-level block could stop all checkout. The shop UI blocks
--          ordering a product whose stock is 0 instead; see the
--          backfill below, which gives never-touched products the
--          same 999 the admin product form already defaults to.
--   I1     `orders.payment_status` may now also be 'failed', so an
--          admin rejection can be stored on the order (it used to be
--          writable only on the verification log). The check is kept
--          NOT VALID, as before — run VALIDATE after repairing rows.
--   D2     Create the `avatars` and `ai-chat-uploads` storage
--          buckets (policies for `avatars` already exist; minimal
--          own-folder policies are added for `ai-chat-uploads`).
--
-- Safe to re-run (all DDL is IF NOT EXISTS / CREATE OR REPLACE).
-- =========================================================

-- ---------------------------------------------------------------
-- S3/D1 — orders.trx_key (+ coupon columns for I5)
-- ---------------------------------------------------------------

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS trx_key text;

CREATE INDEX IF NOT EXISTS orders_trx_key_idx
  ON public.orders (trx_key);

-- A TrxID may only ever settle one order (the functions already check
-- this, the index enforces it even for direct writes).
CREATE UNIQUE INDEX IF NOT EXISTS orders_trx_key_uniq
  ON public.orders (trx_key) WHERE trx_key IS NOT NULL;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS coupon_code text;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS coupon_discount numeric(12,2) NOT NULL DEFAULT 0;

-- ---------------------------------------------------------------
-- I1 — allow payment_status 'failed' (admin rejection)
-- ---------------------------------------------------------------

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'orders_payment_status_check'
  ) THEN
    ALTER TABLE public.orders DROP CONSTRAINT orders_payment_status_check;
  END IF;
  ALTER TABLE public.orders
    ADD CONSTRAINT orders_payment_status_check
    CHECK (payment_status IN ('unpaid', 'verified', 'manual_review', 'failed'))
    NOT VALID;
END $$;

-- ---------------------------------------------------------------
-- D2 — storage buckets the app already uses
-- ---------------------------------------------------------------

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('avatars', 'avatars', true, 5242880,
        ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT (id) DO NOTHING;

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('ai-chat-uploads', 'ai-chat-uploads', false, 10485760,
        ARRAY['image/jpeg','image/png','image/webp','image/gif','application/pdf',
              'text/plain','audio/mpeg','audio/mp4','audio/wav','audio/webm'])
ON CONFLICT (id) DO NOTHING;

-- Minimal own-folder policies for the private chat-uploads bucket,
-- same shape as the avatars policies from 20260620052238
-- (avatars policies already exist, so they are not repeated here).
DROP POLICY IF EXISTS "Users can view their own chat uploads" ON storage.objects;
CREATE POLICY "Users can view their own chat uploads"
  ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'ai-chat-uploads' AND auth.uid()::text = (storage.foldername(name))[1]);

DROP POLICY IF EXISTS "Users can upload their own chat uploads" ON storage.objects;
CREATE POLICY "Users can upload their own chat uploads"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'ai-chat-uploads' AND auth.uid()::text = (storage.foldername(name))[1]);

DROP POLICY IF EXISTS "Users can delete their own chat uploads" ON storage.objects;
CREATE POLICY "Users can delete their own chat uploads"
  ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'ai-chat-uploads' AND auth.uid()::text = (storage.foldername(name))[1]);

-- ---------------------------------------------------------------
-- I3 — one-time stock backfill for never-touched products
--
-- The historic catalog seed never set `stock`, so every seeded
-- product sits at the DB default 0 — which the admin UI already
-- counts as "out of stock" (admin/products.tsx). Products an admin
-- deliberately adjusted are recorded in `inventory_movements` and
-- are left exactly as the admin left them; everything else gets
-- the same 999 the admin product form defaults new products to.
-- ---------------------------------------------------------------

UPDATE public.products
   SET stock = 999
 WHERE stock <= 0
   AND id NOT IN (SELECT DISTINCT product_id FROM public.inventory_movements);

-- ---------------------------------------------------------------
-- I5 — validate_coupon(): price quote for the checkout UI
--
-- Read-only; the authoritative check + redemption recording happen
-- inside create_user_order, so a stale quote can never over-charge
-- or under-charge. Returns:
--   { valid, code, discount_type, discount_value, discount_amount, reason }
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.validate_coupon(p_code text, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  c      public.coupons%ROWTYPE;
  amt    numeric := GREATEST(COALESCE(p_amount, 0), 0);
  disc   numeric := 0;
  reason text := NULL;
BEGIN
  IF COALESCE(btrim(p_code), '') = '' THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'empty');
  END IF;

  SELECT * INTO c FROM public.coupons WHERE code = upper(btrim(p_code)) LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'not_found');
  END IF;
  IF NOT c.is_active THEN
    RETURN jsonb_build_object('valid', false, 'code', c.code, 'reason', 'inactive');
  END IF;
  IF c.starts_at IS NOT NULL AND c.starts_at > now() THEN
    RETURN jsonb_build_object('valid', false, 'code', c.code, 'reason', 'not_started');
  END IF;
  IF c.expires_at IS NOT NULL AND c.expires_at <= now() THEN
    RETURN jsonb_build_object('valid', false, 'code', c.code, 'reason', 'expired');
  END IF;
  IF c.usage_limit IS NOT NULL AND c.usage_count >= c.usage_limit THEN
    RETURN jsonb_build_object('valid', false, 'code', c.code, 'reason', 'usage_limit');
  END IF;
  IF amt < COALESCE(c.min_order_amount, 0) THEN
    RETURN jsonb_build_object('valid', false, 'code', c.code, 'reason', 'min_order',
                              'min_order_amount', c.min_order_amount);
  END IF;

  IF c.discount_type = 'percent' THEN
    disc := round(amt * LEAST(c.discount_value, 100) / 100.0, 2);
  ELSE
    disc := LEAST(c.discount_value, amt);
  END IF;

  RETURN jsonb_build_object(
    'valid', true, 'code', c.code,
    'discount_type', c.discount_type, 'discount_value', c.discount_value,
    'discount_amount', disc
  );
END;
$$;

REVOKE ALL ON FUNCTION public.validate_coupon(text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validate_coupon(text, numeric) TO authenticated;

-- ---------------------------------------------------------------
-- I3 — decrement_product_stock(): atomic, never below zero
--
-- Called by the payment-verify server path (service_role) when a
-- gateway payment is verified. Returns the new stock, or NULL when
-- the product has no tracked stock / does not exist. Wallet Pay
-- orders decrement inside create_user_order instead (money is
-- taken there), and the server path skips them so a paid order is
-- never decremented twice.
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.decrement_product_stock(
  p_product_slug text,
  p_reason text DEFAULT NULL,
  p_actor uuid DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id    uuid;
  v_stock integer;
BEGIN
  UPDATE public.products
     SET stock = stock - 1
   WHERE slug = p_product_slug AND stock > 0
   RETURNING id, stock INTO v_id, v_stock;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.inventory_movements (product_id, change, reason, actor_id)
  VALUES (v_id, -1, COALESCE(NULLIF(btrim(p_reason), ''), 'Order fulfilled'), p_actor);

  RETURN v_stock;
END;
$$;

REVOKE ALL ON FUNCTION public.decrement_product_stock(text, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.decrement_product_stock(text, text, uuid) TO service_role;

-- ---------------------------------------------------------------
-- I2 + I5 + I7 + S3 — create_user_order
--
-- New optional parameter p_coupon_code (DEFAULT NULL) keeps the
-- 5-argument call signature working. Price math, in order:
--   package price -> products.discount_percent -> + price_adjustment
--   -> Instant Pay surcharge -> coupon discount -> charged price.
-- The BEFORE INSERT price trigger recomputes the same math, so the
-- trigger is the final authority and this function can never drift
-- from it (the trigger overwrites NEW.price on insert).
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.create_user_order(
  p_product_slug   text,
  p_package_label  text,
  p_account_link   text,
  p_payment_method text,
  p_trx_id         text DEFAULT NULL,
  p_coupon_code    text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  uid          uuid := auth.uid();
  prod         public.products%ROWTYPE;
  coup         public.coupons%ROWTYPE;
  pkg          jsonb;
  found_pkg    jsonb := NULL;
  base_price   numeric := 0;
  disc_pct     numeric := 0;
  adj          numeric := 0;
  instant_pct  numeric := 5;
  is_instant   boolean := false;
  subtotal     numeric := 0;
  coupon_disc  numeric := 0;
  final_price  numeric := 0;
  v_method     text;
  v_trx_key    text;
  v_coupon     text;
  v_row        public.orders%ROWTYPE;
BEGIN
  IF uid IS NULL THEN
    RAISE EXCEPTION 'not_authenticated' USING ERRCODE = '28000';
  END IF;

  IF coalesce(btrim(p_product_slug), '') = '' OR length(p_product_slug) > 160
     OR coalesce(btrim(p_package_label), '') = '' OR length(p_package_label) > 240
     OR length(coalesce(p_account_link, '')) > 4000
     OR coalesce(btrim(p_payment_method), '') = '' OR length(p_payment_method) > 400
     OR length(coalesce(p_trx_id, '')) > 60
     OR length(coalesce(p_coupon_code, '')) > 60 THEN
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

  -- I2: the admin-set product discount the shop displays.
  disc_pct := LEAST(GREATEST(coalesce(prod.discount_percent, 0), 0), 100);
  base_price := round(base_price * (1 - disc_pct / 100.0), 2);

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
  subtotal := base_price + adj;
  IF is_instant THEN
    subtotal := subtotal * (1 + instant_pct / 100.0);
  END IF;
  subtotal := round(subtotal::numeric, 2);

  -- I5: coupon — locked FOR UPDATE so two concurrent checkouts can
  -- never both take the last redemption.
  v_coupon := upper(btrim(coalesce(p_coupon_code, '')));
  IF v_coupon <> '' THEN
    SELECT * INTO coup FROM public.coupons WHERE code = v_coupon FOR UPDATE;
    IF NOT FOUND OR NOT coup.is_active
       OR (coup.starts_at IS NOT NULL AND coup.starts_at > now())
       OR (coup.expires_at IS NOT NULL AND coup.expires_at <= now())
       OR (coup.usage_limit IS NOT NULL AND coup.usage_count >= coup.usage_limit)
       OR subtotal < coalesce(coup.min_order_amount, 0) THEN
      RAISE EXCEPTION 'invalid_coupon' USING ERRCODE = 'check_violation';
    END IF;
    IF coup.discount_type = 'percent' THEN
      coupon_disc := round(subtotal * LEAST(coup.discount_value, 100) / 100.0, 2);
    ELSE
      coupon_disc := LEAST(coup.discount_value, subtotal);
    END IF;
  END IF;

  final_price := round(subtotal - coupon_disc, 2);
  IF final_price < 0 THEN
    final_price := 0;
  END IF;

  -- A free order is only possible when a coupon covers the whole price.
  IF final_price <= 0 AND coupon_disc <= 0 THEN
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
    account_link, payment_method, status, payment_status, trx_key,
    coupon_code, coupon_discount
  ) VALUES (
    uid, prod.slug, prod.name, p_package_label, final_price,
    coalesce(p_account_link, ''), v_method, 'pending', 'unpaid', NULLIF(v_trx_key, ''),
    NULLIF(v_coupon, ''), coupon_disc
  )
  RETURNING * INTO v_row;

  -- I3: Wallet Pay is debited by the price trigger during this same
  -- insert, so the stock goes down here too — once, and only when
  -- the product actually tracks stock (stock > 0).
  IF v_method = 'Wallet Pay' THEN
    UPDATE public.products SET stock = stock - 1 WHERE id = prod.id AND stock > 0;
    IF FOUND THEN
      INSERT INTO public.inventory_movements (product_id, change, reason, actor_id)
      VALUES (prod.id, -1, 'Order ' || v_row.id || ' (Wallet Pay)', uid);
    END IF;
  END IF;

  -- I5: record the redemption against the order just created.
  IF v_coupon <> '' THEN
    UPDATE public.coupons
       SET usage_count = usage_count + 1
     WHERE id = coup.id
       AND (usage_limit IS NULL OR usage_count < usage_limit);
    IF NOT FOUND THEN
      RAISE EXCEPTION 'invalid_coupon' USING ERRCODE = 'check_violation';
    END IF;
    INSERT INTO public.coupon_redemptions (coupon_id, user_id, order_id, discount_amount)
    VALUES (coup.id, uid, v_row.id, coupon_disc);
  END IF;

  RETURN jsonb_build_object(
    'order_id', v_row.id,
    'price', v_row.price,
    'status', v_row.status,
    'payment_status', v_row.payment_status,
    'coupon_discount', v_row.coupon_discount,
    'created_at', v_row.created_at
  );
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'duplicate_trx' USING ERRCODE = 'unique_violation';
END;
$$;

REVOKE ALL ON FUNCTION public.create_user_order(text, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_user_order(text, text, text, text, text, text) TO authenticated;

-- CREATE OR REPLACE with a new signature does NOT remove the old
-- 5-argument overload, which still writes status='processing' and
-- ignores discounts/coupons. The only live caller (orders-api.ts)
-- now passes 6 arguments, so drop the stale overload outright.
DROP FUNCTION IF EXISTS public.create_user_order(text, text, text, text, text);

-- ---------------------------------------------------------------
-- I2 + I5 — enforce_order_price_and_debit (price trigger)
--
-- Same math as create_user_order, recomputed from the stored rows
-- so direct inserts can never smuggle in a wrong price, a forged
-- coupon discount, or a wallet debit for more than the discounted
-- price. The coupon discount is re-derived from the coupons table
-- (invalid/expired codes are zeroed instead of raising, so a stale
-- client-sent code can never break an admin/partner insert).
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.enforce_order_price_and_debit()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  prod            public.products%ROWTYPE;
  coup            public.coupons%ROWTYPE;
  pkg             jsonb;
  found_pkg       jsonb := NULL;
  base_price      numeric := 0;
  disc_pct        numeric := 0;
  adj             numeric := 0;
  instant_pct     numeric := 0;
  is_instant      boolean := false;
  final_price     numeric := 0;
  coupon_disc     numeric := 0;
  current_bal     numeric := 0;
BEGIN
  -- Skip validation for wallet top-ups (price is user-chosen top-up amount handled elsewhere)
  IF NEW.product_slug = 'wallet-topup' THEN
    RETURN NEW;
  END IF;

  SELECT * INTO prod FROM public.products WHERE slug = NEW.product_slug LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Unknown product: %', NEW.product_slug USING ERRCODE = 'check_violation';
  END IF;

  -- Locate the package by label
  IF prod.packages IS NOT NULL AND jsonb_typeof(prod.packages) = 'array' THEN
    FOR pkg IN SELECT * FROM jsonb_array_elements(prod.packages) LOOP
      IF COALESCE(pkg->>'label','') = COALESCE(NEW.package_label,'') THEN
        found_pkg := pkg;
        EXIT;
      END IF;
    END LOOP;
  END IF;

  IF found_pkg IS NULL THEN
    RAISE EXCEPTION 'Unknown package "%" for product %', NEW.package_label, NEW.product_slug
      USING ERRCODE = 'check_violation';
  END IF;

  base_price := COALESCE((found_pkg->>'price')::numeric, 0);

  -- I2: apply the admin-set product discount the shop displays.
  disc_pct := LEAST(GREATEST(COALESCE(prod.discount_percent, 0), 0), 100);
  base_price := round(base_price * (1 - disc_pct / 100.0), 2);

  SELECT COALESCE((value)::text::numeric, 0) INTO adj
    FROM public.app_settings WHERE key = 'price_adjustment_sar' LIMIT 1;
  adj := COALESCE(adj, 0);

  SELECT COALESCE((value)::text::numeric, 5) INTO instant_pct
    FROM public.app_settings WHERE key = 'instant_pay_extra_percent' LIMIT 1;
  instant_pct := COALESCE(instant_pct, 5);

  is_instant := COALESCE(NEW.payment_method, '') ILIKE 'instant%'
             OR COALESCE(NEW.payment_method, '') ILIKE '%instant pay%';

  final_price := base_price + adj;
  IF is_instant THEN
    final_price := final_price * (1 + instant_pct / 100.0);
  END IF;
  final_price := round(final_price::numeric, 2);

  -- I5: re-derive the coupon discount from the coupons table.
  IF NEW.coupon_code IS NOT NULL AND btrim(NEW.coupon_code) <> '' THEN
    SELECT * INTO coup FROM public.coupons WHERE code = upper(btrim(NEW.coupon_code)) LIMIT 1;
    IF FOUND AND coup.is_active
       AND (coup.starts_at IS NULL OR coup.starts_at <= now())
       AND (coup.expires_at IS NULL OR coup.expires_at > now())
       AND (coup.usage_limit IS NULL OR coup.usage_count < coup.usage_limit)
       AND final_price >= COALESCE(coup.min_order_amount, 0) THEN
      IF coup.discount_type = 'percent' THEN
        coupon_disc := round(final_price * LEAST(coup.discount_value, 100) / 100.0, 2);
      ELSE
        coupon_disc := LEAST(coup.discount_value, final_price);
      END IF;
      NEW.coupon_code := coup.code;
      NEW.coupon_discount := coupon_disc;
    ELSE
      NEW.coupon_code := NULL;
      NEW.coupon_discount := 0;
      coupon_disc := 0;
    END IF;
  ELSE
    NEW.coupon_code := NULL;
    NEW.coupon_discount := 0;
  END IF;

  final_price := GREATEST(round(final_price - coupon_disc, 2), 0);

  -- Overwrite client-supplied price with server-authoritative value
  NEW.price := final_price;

  -- Atomic wallet debit for Wallet Pay orders (at the discounted price)
  IF COALESCE(NEW.payment_method,'') = 'Wallet Pay' THEN
    SELECT COALESCE(balance, 0) INTO current_bal
      FROM public.profiles WHERE id = NEW.user_id FOR UPDATE;

    IF current_bal < final_price THEN
      RAISE EXCEPTION 'Insufficient wallet balance (% < %)', current_bal, final_price
        USING ERRCODE = 'check_violation';
    END IF;

    -- Bypass the self-write guard for this authoritative debit
    PERFORM set_config('app.allow_balance_write', '1', true);
    UPDATE public.profiles SET balance = current_bal - final_price WHERE id = NEW.user_id;
    PERFORM set_config('app.allow_balance_write', '', true);
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enforce_order_price_and_debit ON public.orders;
CREATE TRIGGER trg_enforce_order_price_and_debit
BEFORE INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.enforce_order_price_and_debit();

REVOKE EXECUTE ON FUNCTION public.enforce_order_price_and_debit() FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------
-- I7 + S3 — create_wallet_topup: tracking order starts 'pending'
-- and carries the trx_key (the column now exists).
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
    account_link, payment_method, status, payment_status, trx_key
  ) VALUES (
    uid, 'wallet-topup', 'Wallet Add Money', '+' || trim_scale(round(p_amount, 2))::text || ' ' || v_symbol,
    round(p_amount, 2),
    coalesce((SELECT email FROM auth.users WHERE id = uid), 'wallet'),
    btrim(p_method) || ' • ' || coalesce(nullif(btrim(p_sender), ''), 'n/a') || ' • TrxID: ' || v_trx_key,
    'pending', 'unpaid', v_trx_key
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
