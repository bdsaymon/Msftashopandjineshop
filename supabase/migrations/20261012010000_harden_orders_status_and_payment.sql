-- =========================================================
-- Harden orders.status / orders.payment_status
-- Date: 2026-10-12
--
-- Why this exists
--   public.orders grants `SELECT, INSERT` to `authenticated`, and the
--   only INSERT policy ("own orders insert") checks `auth.uid() = user_id`.
--   That means a signed-in customer fully controls every other column on
--   insert, including:
--     - status          (can self-set to 'complete')
--     - payment_status  (can self-set to 'verified' and bypass manual review)
--     - verified_at     (can forge the verification timestamp)
--     - user_id is fine, but the rest is not.
--
--   The existing BEFORE INSERT trigger trg_enforce_order_price_and_debit
--   already overwrites NEW.price, so price was never the hole. These two
--   columns were.
--
-- What this migration does
--   1. BEFORE INSERT trigger: force status / payment_status / verified_at
--      to their initial values for every caller EXCEPT service_role.
--      service_role is what the admin app, the payment verifier and the
--      partner API all use — they must stay in control.
--   2. CHECK constraints on both columns so no writer can inject a value
--      that is outside the known domain.
--   3. Added NOT VALID on purpose: existing bad rows will not block the
--      migration. A repair query + VALIDATE step is included at the bottom.
--      Read the report query output before you run VALIDATE.
--
-- Safe to re-run.
-- =========================================================

-- ---------------------------------------------------------------
-- 1) Force the initial state on insert
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.force_orders_initial_state()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  caller_role text;
BEGIN
  -- auth.role() reads the role claim off the JWT. PostgREST sets this for
  -- both anon/authenticated (publishable key) and service_role (secret key).
  caller_role := coalesce(auth.role(), '');

  -- Server-side callers keep full control: admin app, payment verifier,
  -- partner API, wallet top-ups, AI tools.
  IF caller_role = 'service_role' THEN
    RETURN NEW;
  END IF;

  NEW.status          := coalesce(NEW.status, 'pending');
  NEW.payment_status  := coalesce(NEW.payment_status, 'unpaid');
  NEW.verified_at     := NULL;
  RETURN NEW;
END;
$$;

COMMENT ON FUNCTION public.force_orders_initial_state() IS
  'Blocks clients from self-assigning status / payment_status / verified_at on orders insert.';

DROP TRIGGER IF EXISTS trg_force_orders_initial_state ON public.orders;

CREATE TRIGGER trg_force_orders_initial_state
BEFORE INSERT ON public.orders
FOR EACH ROW
EXECUTE FUNCTION public.force_orders_initial_state();

-- ---------------------------------------------------------------
-- 2) Constrain the value domain
--
-- orders.status values in use by the admin UI and the AI tool:
--   pending | processing | complete | cancelled
--
-- orders.payment_status values actually written by the app:
--   unpaid (column default) | verified | manual_review
--   (src/lib/payment-verify.server.ts:50 and :67)
-- ---------------------------------------------------------------

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'orders_status_check'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_status_check
      CHECK (status IN ('pending', 'processing', 'complete', 'cancelled'))
      NOT VALID;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'orders_payment_status_check'
  ) THEN
    ALTER TABLE public.orders
      ADD CONSTRAINT orders_payment_status_check
      CHECK (payment_status IN ('unpaid', 'verified', 'manual_review'))
      NOT VALID;
  END IF;
END;
$$;

-- ---------------------------------------------------------------
-- 3) Report offenders (read this BEFORE running VALIDATE)
-- ---------------------------------------------------------------

DO $$
DECLARE
  bad_status        bigint;
  bad_payment       bigint;
  forged_verified   bigint;
BEGIN
  SELECT count(*) INTO bad_status
    FROM public.orders
   WHERE status NOT IN ('pending', 'processing', 'complete', 'cancelled');

  SELECT count(*) INTO bad_payment
    FROM public.orders
   WHERE payment_status NOT IN ('unpaid', 'verified', 'manual_review');

  SELECT count(*) INTO forged_verified
    FROM public.orders
   WHERE payment_status = 'verified' AND verified_at IS NULL;

  RAISE NOTICE 'orders with an out-of-domain status      : %', bad_status;
  RAISE NOTICE 'orders with an out-of-domain payment_status: %', bad_payment;
  RAISE NOTICE 'verified orders missing verified_at        : %', forged_verified;

  IF bad_status > 0 THEN
    RAISE WARNING 'orders_status_check is NOT VALID — % row(s) would fail it', bad_status;
  END IF;
  IF bad_payment > 0 THEN
    RAISE WARNING 'orders_payment_status_check is NOT VALID — % row(s) would fail it', bad_payment;
  END IF;
END;
$$;

-- ---------------------------------------------------------------
-- 4) Repair (only run after reading the report above)
--
-- Uncomment, run once, inspect, then run the two VALIDATE statements
-- at the bottom of this file.
--
-- UPDATE public.orders SET status = 'pending'
--  WHERE status NOT IN ('pending', 'processing', 'complete', 'cancelled');
--
-- UPDATE public.orders SET payment_status = 'unpaid'
--  WHERE payment_status NOT IN ('unpaid', 'verified', 'manual_review');
--
-- -- Final step, once the counts above are 0:
-- -- ALTER TABLE public.orders VALIDATE CONSTRAINT orders_status_check;
-- -- ALTER TABLE public.orders VALIDATE CONSTRAINT orders_payment_status_check;
-- =========================================================