-- ============================================================================
-- MSFTA SHOP v9.3 — 3/6: orders, coupons, payments, wallet
-- Date: 2026-12-07
--
-- Two jobs:
--   A. REPAIR — recreate the tables from 20261006090000 / 20261130000000 that
--      may be missing because that migration aborted on public.has_role(),
--      and re-grant them. Without them create_user_order() (which writes
--      coupons, coupon_redemptions and inventory_movements) fails at runtime.
--   B. COMPLETE — line items, order numbers, denormalized totals, coupon
--      expiry enforcement, and a strict initial-state guard.
--
-- Safe to re-run. No table or row is dropped.
-- ============================================================================

-- ============================================================================
-- A. Tables that must exist before the order functions can work
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.coupons (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code            text NOT NULL UNIQUE CHECK (code = upper(code)),
  description     text NOT NULL DEFAULT '',
  discount_type   text NOT NULL CHECK (discount_type IN ('percent', 'fixed')),
  discount_value  numeric(12,2) NOT NULL CHECK (discount_value > 0),
  starts_at       timestamptz,
  expires_at      timestamptz,
  usage_limit     integer CHECK (usage_limit IS NULL OR usage_limit > 0),
  usage_count     integer NOT NULL DEFAULT 0 CHECK (usage_count >= 0),
  min_order_amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (min_order_amount >= 0),
  is_active       boolean NOT NULL DEFAULT true,
  created_by      uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at      timestamptz NOT NULL DEFAULT now(),
  updated_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (discount_type <> 'percent' OR discount_value <= 100),
  CHECK (expires_at IS NULL OR starts_at IS NULL OR expires_at > starts_at)
);

CREATE TABLE IF NOT EXISTS public.coupon_redemptions (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  coupon_id       uuid NOT NULL REFERENCES public.coupons(id) ON DELETE RESTRICT,
  user_id         uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  order_id        uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  discount_amount numeric(12,2) NOT NULL CHECK (discount_amount >= 0),
  created_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (coupon_id, order_id)
);

CREATE TABLE IF NOT EXISTS public.inventory_movements (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  change     integer NOT NULL CHECK (change <> 0),
  reason     text NOT NULL,
  actor_id   uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.wallet_transactions (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id          uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  transaction_type text NOT NULL CHECK (transaction_type IN ('topup', 'adjustment', 'refund', 'purchase')),
  amount           numeric(12,2) NOT NULL CHECK (amount <> 0),
  reason           text NOT NULL,
  reference_id     text,
  actor_id         uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at       timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.wallet_refunds (
  id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id     uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  order_id    uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  amount      numeric(12,2) NOT NULL CHECK (amount > 0),
  reason      text NOT NULL,
  status      text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  requested_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_by  uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  review_note  text,
  created_at   timestamptz NOT NULL DEFAULT now(),
  reviewed_at  timestamptz
);

CREATE TABLE IF NOT EXISTS public.payment_methods (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name           text NOT NULL,
  account_number text NOT NULL DEFAULT '',
  account_type   text NOT NULL DEFAULT 'Personal'
                 CHECK (account_type IN ('Personal', 'Agent', 'Bank', 'Crypto')),
  description    text NOT NULL DEFAULT '',
  is_active      boolean NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS inventory_movements_product_created_idx
  ON public.inventory_movements (product_id, created_at DESC);
CREATE INDEX IF NOT EXISTS coupons_active_expires_idx
  ON public.coupons (is_active, expires_at);
CREATE INDEX IF NOT EXISTS wallet_transactions_user_created_idx
  ON public.wallet_transactions (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS wallet_refunds_status_created_idx
  ON public.wallet_refunds (status, created_at DESC);

-- Grants: the aborted 20261006 migration created these tables but never reached
-- its GRANT statement, leaving them unreadable for every non-owner role.
GRANT SELECT, INSERT, UPDATE, DELETE ON public.coupons             TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.coupon_redemptions  TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.inventory_movements TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.wallet_transactions TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.wallet_refunds      TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.payment_methods     TO authenticated;
GRANT ALL ON public.coupons, public.coupon_redemptions, public.inventory_movements,
             public.wallet_transactions, public.wallet_refunds, public.payment_methods
  TO service_role;

-- ============================================================================
-- B. Orders — extra commercial columns (additive; `price` stays authoritative)
-- ============================================================================

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS order_number   text,
  ADD COLUMN IF NOT EXISTS product_id     uuid REFERENCES public.products(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS package_id     uuid REFERENCES public.product_packages(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS quantity       integer NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS subtotal       numeric(12,2),
  ADD COLUMN IF NOT EXISTS discount_amount numeric(12,2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS final_amount   numeric(12,2);

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'orders_quantity_positive') THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_quantity_positive CHECK (quantity > 0) NOT VALID;
  END IF;
END $$;

CREATE SEQUENCE IF NOT EXISTS public.orders_order_number_seq;

CREATE UNIQUE INDEX IF NOT EXISTS orders_order_number_uidx
  ON public.orders (order_number) WHERE order_number IS NOT NULL;
CREATE INDEX IF NOT EXISTS orders_user_created_idx
  ON public.orders (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS orders_status_created_idx
  ON public.orders (status, created_at DESC);
CREATE INDEX IF NOT EXISTS orders_payment_status_idx
  ON public.orders (payment_status);
CREATE INDEX IF NOT EXISTS orders_product_idx
  ON public.orders (product_id);

-- ---------------------------------------------------------------------------
-- B1. Strict initial state.
--
-- 20261012010000 intended to stop clients self-assigning status /
-- payment_status, but it used `coalesce(NEW.status,'pending')` — a supplied
-- 'complete' or 'verified' passed straight through. This replaces it with an
-- unconditional reset for every caller that is not service_role, so a
-- customer-signed insert can never arrive pre-paid.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.force_orders_initial_state()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  caller_role text := coalesce(auth.role(), '');
BEGIN
  -- Server-side callers keep full control: admin app, payment verifier,
  -- partner API, wallet top-ups, AI tools.
  IF caller_role = 'service_role' THEN
    RETURN NEW;
  END IF;

  NEW.status         := 'pending';
  NEW.payment_status := 'unpaid';
  NEW.verified_at    := NULL;
  RETURN NEW;
END;
$$;

COMMENT ON FUNCTION public.force_orders_initial_state() IS
  'Forces orders.status=pending / payment_status=unpaid for every non-service_role insert (v9.3).';

DROP TRIGGER IF EXISTS trg_force_orders_initial_state ON public.orders;
CREATE TRIGGER trg_force_orders_initial_state
  BEFORE INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.force_orders_initial_state();

-- ---------------------------------------------------------------------------
-- B2. Order number, totals and product/package links.
-- Runs after trg_enforce_order_price_and_debit (alphabetical trigger order),
-- so `price` and coupon discounts are already final.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.finalize_order_row()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  pkg_id uuid;
  prod_id uuid;
BEGIN
  IF NEW.order_number IS NULL OR btrim(NEW.order_number) = '' THEN
    NEW.order_number := 'MSF' || to_char(now(), 'YYMMDD') || '-' ||
                        lpad(nextval('public.orders_order_number_seq')::text, 6, '0');
  END IF;

  IF NEW.product_id IS NULL AND COALESCE(NEW.product_slug, '') <> '' THEN
    SELECT id INTO prod_id FROM public.products WHERE slug = NEW.product_slug LIMIT 1;
    NEW.product_id := prod_id;
  END IF;

  IF NEW.package_id IS NULL AND NEW.product_id IS NOT NULL THEN
    SELECT id INTO pkg_id FROM public.product_packages
     WHERE product_id = NEW.product_id AND label = NEW.package_label LIMIT 1;
    NEW.package_id := pkg_id;
  END IF;

  -- price already includes product discount, coupon and redeem discounts.
  NEW.final_amount    := COALESCE(NEW.price, 0);
  NEW.discount_amount := COALESCE(NEW.coupon_discount, 0) + COALESCE(NEW.redeem_discount, 0);
  NEW.subtotal        := COALESCE(NEW.subtotal,
                                 round(COALESCE(NEW.price, 0) + NEW.discount_amount, 2));
  NEW.quantity        := COALESCE(NULLIF(NEW.quantity, 0), 1);

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_orders_finalize_amount ON public.orders;
CREATE TRIGGER trg_orders_finalize_amount
  BEFORE INSERT OR UPDATE OF price, coupon_discount, redeem_discount ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.finalize_order_row();

-- ---------------------------------------------------------------------------
-- B3. order_items — one line per order, written by trigger.
-- The app keeps inserting plain `orders` rows; the line item is derived, so
-- there is no second write path to drift out of sync.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.order_items (
  id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id        uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  product_id      uuid REFERENCES public.products(id) ON DELETE SET NULL,
  product_slug    text NOT NULL,
  product_name    text,
  package_id      uuid REFERENCES public.product_packages(id) ON DELETE SET NULL,
  package_label   text NOT NULL,
  quantity        integer NOT NULL DEFAULT 1 CHECK (quantity > 0),
  unit_price      numeric(12,2) NOT NULL DEFAULT 0 CHECK (unit_price >= 0),
  line_total      numeric(12,2) NOT NULL DEFAULT 0 CHECK (line_total >= 0),
  discount_amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  metadata        jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at      timestamptz NOT NULL DEFAULT now(),
  UNIQUE (order_id, product_slug, package_label)
);

CREATE INDEX IF NOT EXISTS order_items_order_idx    ON public.order_items (order_id);
CREATE INDEX IF NOT EXISTS order_items_product_idx  ON public.order_items (product_id);

CREATE OR REPLACE FUNCTION public.create_order_item_from_order()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.order_items
    (order_id, product_id, product_slug, product_name, package_id,
     package_label, quantity, unit_price, line_total, discount_amount)
  VALUES (
    NEW.id, NEW.product_id, NEW.product_slug, NEW.product_name, NEW.package_id,
    COALESCE(NEW.package_label, ''),
    COALESCE(NEW.quantity, 1),
    COALESCE(NEW.subtotal, NEW.price, 0),
    COALESCE(NEW.final_amount, NEW.price, 0),
    COALESCE(NEW.discount_amount, 0)
  )
  ON CONFLICT (order_id, product_slug, package_label) DO UPDATE
    SET unit_price      = EXCLUDED.unit_price,
        line_total      = EXCLUDED.line_total,
        discount_amount = EXCLUDED.discount_amount,
        quantity        = EXCLUDED.quantity;

  RETURN NEW;
EXCEPTION
  WHEN others THEN
    -- Never let bookkeeping break a paid checkout; the order itself is valid.
    RAISE WARNING 'order_items sync failed for order %: %', NEW.id, SQLERRM;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_create_order_item ON public.orders;
CREATE TRIGGER trg_create_order_item
  AFTER INSERT ON public.orders
  FOR EACH ROW EXECUTE FUNCTION public.create_order_item_from_order();

-- Backfill existing orders (idempotent).
INSERT INTO public.order_items
  (order_id, product_id, product_slug, product_name, package_id,
   package_label, quantity, unit_price, line_total, discount_amount)
SELECT o.id, o.product_id, o.product_slug, o.product_name, o.package_id,
       COALESCE(o.package_label, ''), 1,
       COALESCE(o.price, 0) + COALESCE(o.coupon_discount, 0) + COALESCE(o.redeem_discount, 0),
       COALESCE(o.price, 0),
       COALESCE(o.coupon_discount, 0) + COALESCE(o.redeem_discount, 0)
FROM public.orders o
ON CONFLICT (order_id, product_slug, package_label) DO NOTHING;

-- Backfill the denormalized order columns for historical rows.
UPDATE public.orders
   SET final_amount    = COALESCE(final_amount, price, 0),
       discount_amount = COALESCE(coupon_discount, 0) + COALESCE(redeem_discount, 0),
       subtotal        = COALESCE(subtotal, round(COALESCE(price, 0)
                                    + COALESCE(coupon_discount, 0)
                                    + COALESCE(redeem_discount, 0), 2))
 WHERE final_amount IS NULL OR subtotal IS NULL;

ALTER TABLE public.order_items ENABLE ROW LEVEL SECURITY;

-- ============================================================================
-- C. Coupons — expiry enforcement
-- ============================================================================

CREATE OR REPLACE FUNCTION public.sync_coupon_state()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF NEW.expires_at IS NOT NULL AND NEW.expires_at <= now() THEN
    NEW.is_active := false;
  END IF;
  IF NEW.starts_at IS NOT NULL AND NEW.starts_at > now() THEN
    -- Not yet redeemable: is_active stays as the admin set it, but the
    -- validity helper below also checks the window.
    NEW.is_active := COALESCE(NEW.is_active, true);
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_coupon_state ON public.coupons;
CREATE TRIGGER trg_sync_coupon_state
  BEFORE INSERT OR UPDATE ON public.coupons
  FOR EACH ROW EXECUTE FUNCTION public.sync_coupon_state();

DROP TRIGGER IF EXISTS trg_coupons_touch ON public.coupons;
CREATE TRIGGER trg_coupons_touch
  BEFORE UPDATE ON public.coupons
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

CREATE OR REPLACE FUNCTION public.expire_stale_coupons()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  changed integer;
BEGIN
  UPDATE public.coupons
     SET is_active = false
   WHERE expires_at IS NOT NULL AND expires_at <= now() AND is_active;
  GET DIAGNOSTICS changed = ROW_COUNT;
  RETURN changed;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_stale_coupons() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.expire_stale_coupons() TO authenticated, service_role;

-- Single validity predicate, reused by the quote RPC and the UI.
CREATE OR REPLACE FUNCTION public.coupon_is_valid(_code text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.coupons c
    WHERE c.code = upper(btrim(_code))
      AND c.is_active
      AND (c.starts_at IS NULL OR c.starts_at <= now())
      AND (c.expires_at IS NULL OR c.expires_at > now())
      AND (c.usage_limit IS NULL OR c.usage_count < c.usage_limit)
  );
$$;

REVOKE ALL ON FUNCTION public.coupon_is_valid(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.coupon_is_valid(text) TO authenticated, service_role;

-- validate_coupon() is defined in 20261129000000. Recreate only if this
-- project never got that file, so the checkout quote keeps working.
DO $$
BEGIN
  IF to_regprocedure('public.validate_coupon(text,numeric)') IS NULL THEN
    CREATE FUNCTION public.validate_coupon(p_code text, p_amount numeric)
    RETURNS jsonb
    LANGUAGE plpgsql
    SECURITY DEFINER
    SET search_path = public
    AS $fn$
    DECLARE
      c      public.coupons%ROWTYPE;
      amt    numeric := GREATEST(COALESCE(p_amount, 0), 0);
      disc   numeric := 0;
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
    $fn$;

    REVOKE ALL ON FUNCTION public.validate_coupon(text, numeric) FROM PUBLIC, anon;
    GRANT EXECUTE ON FUNCTION public.validate_coupon(text, numeric) TO authenticated;
  END IF;
END $$;

-- Sweep once so expired coupons cannot be redeemed after this migration.
SELECT public.expire_stale_coupons();

-- ============================================================================
-- D. Payments — keep manual verification explicit
-- ============================================================================

ALTER TABLE public.payment_gateways
  ADD COLUMN IF NOT EXISTS requires_manual_verification boolean NOT NULL DEFAULT true;

COMMENT ON COLUMN public.payment_gateways.requires_manual_verification IS
  'When true an order is only marked paid after an admin/server verification step (bKash, Nagad, Rocket manual TrxID checks).';

-- wallet_topups: one TrxID may only be submitted once.
CREATE UNIQUE INDEX IF NOT EXISTS wallet_topups_trx_key_uidx
  ON public.wallet_topups (trx_key) WHERE trx_key IS NOT NULL;
