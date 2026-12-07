
-- =========================================================================
-- 1) Authoritative order price + atomic wallet debit (INPUT_VALIDATION)
-- =========================================================================

CREATE OR REPLACE FUNCTION public.enforce_order_price_and_debit()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  prod            public.products%ROWTYPE;
  pkg             jsonb;
  found_pkg       jsonb := NULL;
  base_price      numeric := 0;
  adj             numeric := 0;
  instant_pct     numeric := 0;
  is_instant      boolean := false;
  final_price     numeric := 0;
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

  -- Overwrite client-supplied price with server-authoritative value
  NEW.price := final_price;

  -- Atomic wallet debit for Wallet Pay orders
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


-- =========================================================================
-- 2) Prevent customer self-edits to sensitive profile fields
--    (profiles_balance_selfwrite)
-- =========================================================================

CREATE OR REPLACE FUNCTION public.guard_profile_sensitive_columns()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  is_admin_caller  boolean := false;
  allow_bal        boolean := false;
BEGIN
  -- Explicit bypass flag set by trusted server-side code (e.g. order trigger)
  allow_bal := COALESCE(current_setting('app.allow_balance_write', true), '') = '1';

  -- Admin bypass (via admin_access allow-list)
  IF auth.uid() IS NOT NULL THEN
    SELECT EXISTS(SELECT 1 FROM public.admin_access WHERE user_id = auth.uid())
      INTO is_admin_caller;
  END IF;

  IF NOT (allow_bal OR is_admin_caller) THEN
    NEW.balance      := OLD.balance;
    NEW.banned       := OLD.banned;
    NEW.referred_by  := OLD.referred_by;
    NEW.referral_code := OLD.referral_code;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_profile_sensitive_columns ON public.profiles;
CREATE TRIGGER trg_guard_profile_sensitive_columns
BEFORE UPDATE ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.guard_profile_sensitive_columns();

REVOKE EXECUTE ON FUNCTION public.guard_profile_sensitive_columns() FROM PUBLIC, anon, authenticated;

-- Tighten the existing owner-update policy with a matching WITH CHECK
DROP POLICY IF EXISTS "own profile update" ON public.profiles;
CREATE POLICY "own profile update"
ON public.profiles
FOR UPDATE
TO authenticated
USING (auth.uid() = id)
WITH CHECK (auth.uid() = id);


-- =========================================================================
-- 3) device_bans: remove overly permissive public policies
--    (device_bans_public_update_escalation, device_bans_public_insert_abuse,
--     device_bans_duplicate_public_read, SUPA_rls_policy_always_true)
-- =========================================================================

DROP POLICY IF EXISTS "device_bans update" ON public.device_bans;
DROP POLICY IF EXISTS "device_bans insert" ON public.device_bans;
DROP POLICY IF EXISTS "device_bans read all" ON public.device_bans;
-- Kept: "device bans read public" (SELECT, USING true — needed for pre-auth lockout check)
-- Kept: "device bans admin insert" / "device bans admin update" (admin-only writes)


-- =========================================================================
-- 4) SECURITY DEFINER function EXECUTE grants
--    (SUPA_anon_security_definer_function_executable,
--     SUPA_authenticated_security_definer_function_executable)
--    Trigger functions should never be callable via RPC.
--    Internal helpers should not be callable by anon.
-- =========================================================================

REVOKE EXECUTE ON FUNCTION public.handle_new_user()                       FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_on_order_insert()                FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_on_order_status_change()         FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.prevent_non_super_admin_elevated_role() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.reward_referral_on_first_order()        FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.sync_admin_access_on_user()             FROM PUBLIC, anon, authenticated;

-- Internal helpers used by RLS/app logic — no public / anon access
REVOKE EXECUTE ON FUNCTION public.has_role(uuid, app_role)                FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.is_super_admin(uuid)                    FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.ai_permission_allowed(text, uuid)       FROM PUBLIC, anon;
-- has_role / is_super_admin / ai_permission_allowed remain callable by `authenticated`
-- because RLS policies and the admin app invoke them as the signed-in user.

-- check_device_ban and record_admin_attempt intentionally remain callable by anon
-- (needed for the pre-authentication device-lockout check on the login screen).
