-- 1. partners
CREATE TABLE public.partners (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  website_url text,
  contact_email text,
  api_key text NOT NULL UNIQUE,
  api_secret text NOT NULL,
  is_enabled boolean NOT NULL DEFAULT true,
  can_read boolean NOT NULL DEFAULT true,
  can_write boolean NOT NULL DEFAULT true,
  scopes jsonb NOT NULL DEFAULT '["products","orders","wallet"]'::jsonb,
  rate_limit_per_min integer NOT NULL DEFAULT 60,
  webhook_url text,
  wallet_balance numeric NOT NULL DEFAULT 0,
  subscription_plan text NOT NULL DEFAULT 'free',
  subscription_expires_at timestamptz,
  last_request_at timestamptz,
  last_error text,
  last_error_at timestamptz,
  avg_response_ms numeric NOT NULL DEFAULT 0,
  request_count bigint NOT NULL DEFAULT 0,
  error_count bigint NOT NULL DEFAULT 0,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.partners TO authenticated;
GRANT ALL ON public.partners TO service_role;
ALTER TABLE public.partners ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Admins manage partners" ON public.partners FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access a WHERE a.user_id = auth.uid()));
CREATE TRIGGER trg_partners_touch BEFORE UPDATE ON public.partners
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- 2. partner wallet transactions
CREATE TABLE public.partner_wallet_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id uuid NOT NULL REFERENCES public.partners(id) ON DELETE CASCADE,
  kind text NOT NULL DEFAULT 'credit',
  amount numeric NOT NULL,
  balance_after numeric NOT NULL DEFAULT 0,
  reference text,
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT ON public.partner_wallet_transactions TO authenticated;
GRANT ALL ON public.partner_wallet_transactions TO service_role;
ALTER TABLE public.partner_wallet_transactions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Admins read partner txns" ON public.partner_wallet_transactions FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access a WHERE a.user_id = auth.uid()));
CREATE POLICY "Admins insert partner txns" ON public.partner_wallet_transactions FOR INSERT TO authenticated
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access a WHERE a.user_id = auth.uid()));
CREATE INDEX idx_partner_txn_partner ON public.partner_wallet_transactions(partner_id, created_at DESC);

-- 3. api logs
CREATE TABLE public.partner_api_logs (
  id bigserial PRIMARY KEY,
  partner_id uuid REFERENCES public.partners(id) ON DELETE CASCADE,
  api_key_prefix text,
  method text NOT NULL,
  path text NOT NULL,
  status_code integer NOT NULL,
  response_ms integer NOT NULL DEFAULT 0,
  ip text,
  error text,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.partner_api_logs TO authenticated;
GRANT ALL ON public.partner_api_logs TO service_role;
ALTER TABLE public.partner_api_logs ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Admins read api logs" ON public.partner_api_logs FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access a WHERE a.user_id = auth.uid()));
CREATE INDEX idx_api_logs_created ON public.partner_api_logs(created_at DESC);

-- 4. webhook deliveries
CREATE TABLE public.partner_webhook_deliveries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  partner_id uuid NOT NULL REFERENCES public.partners(id) ON DELETE CASCADE,
  order_id uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  event text NOT NULL,
  url text NOT NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  status text NOT NULL DEFAULT 'pending',
  attempts integer NOT NULL DEFAULT 0,
  response_code integer,
  last_error text,
  next_retry_at timestamptz,
  delivered_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.partner_webhook_deliveries TO authenticated;
GRANT ALL ON public.partner_webhook_deliveries TO service_role;
ALTER TABLE public.partner_webhook_deliveries ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Admins read webhook deliveries" ON public.partner_webhook_deliveries FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access a WHERE a.user_id = auth.uid()));
CREATE TRIGGER trg_webhook_deliveries_touch BEFORE UPDATE ON public.partner_webhook_deliveries
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
CREATE INDEX idx_webhook_pending ON public.partner_webhook_deliveries(status, next_retry_at);

-- 5. orders: partner support
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS partner_id uuid REFERENCES public.partners(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS external_ref text,
  ADD COLUMN IF NOT EXISTS delivery_payload jsonb;
ALTER TABLE public.orders ALTER COLUMN user_id DROP NOT NULL;
CREATE INDEX IF NOT EXISTS idx_orders_partner ON public.orders(partner_id, created_at DESC);

-- 6. skip customer automations for partner orders
CREATE OR REPLACE FUNCTION public.notify_on_order_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.user_id IS NULL THEN
    RETURN NEW;
  END IF;
  INSERT INTO public.notifications (user_id, title, message, type, reference_id)
  VALUES (
    NEW.user_id,
    'Thank you! Your order has been placed ✅',
    'You ordered ' || NEW.product_name || ' (' || NEW.package_label || '). Please allow up to 3 days for delivery.',
    'order',
    NEW.id
  );
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.notify_on_order_status_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.user_id IS NULL THEN
    RETURN NEW;
  END IF;
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.notifications (user_id, title, message, type, reference_id)
    VALUES (
      NEW.user_id,
      CASE NEW.status
        WHEN 'processing' THEN 'Order processing started ⚙️'
        WHEN 'complete'   THEN 'Order completed 🎉'
        WHEN 'cancelled'  THEN 'Order cancelled ❌'
        ELSE 'Order status updated'
      END,
      NEW.product_name || ' — ' || NEW.package_label,
      'order',
      NEW.id
    );
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.reward_referral_on_first_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  ref_row   RECORD;
  bonus     numeric;
  threshold numeric;
  spent     numeric;
BEGIN
  IF NEW.product_slug = 'wallet-topup' OR NEW.user_id IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT * INTO ref_row FROM public.referrals
   WHERE referred_id = NEW.user_id AND status = 'pending';
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  SELECT value INTO threshold FROM public.app_settings WHERE key = 'referral_spend_threshold';
  threshold := COALESCE(threshold, 100);

  SELECT value INTO bonus FROM public.app_settings WHERE key = 'referral_bonus_sar';
  bonus := COALESCE(bonus, ref_row.bonus_amount, 1);

  SELECT COALESCE(SUM(price), 0) INTO spent
    FROM public.orders
   WHERE user_id = NEW.user_id
     AND product_slug <> 'wallet-topup'
     AND status <> 'cancelled';

  IF spent < threshold THEN
    RETURN NEW;
  END IF;

  PERFORM set_config('app.allow_balance_write', '1', true);
  UPDATE public.profiles SET balance = balance + bonus WHERE id = ref_row.referrer_id;
  PERFORM set_config('app.allow_balance_write', '', true);

  UPDATE public.referrals
     SET status = 'rewarded', rewarded_at = now(), bonus_amount = bonus
   WHERE id = ref_row.id;

  INSERT INTO public.notifications (user_id, title, message, type, reference_id)
  VALUES (
    ref_row.referrer_id,
    'Referral reward unlocked',
    'Your invited friend reached ' || threshold || ' SAR in orders. ' || bonus || ' SAR has been added to your wallet.',
    'referral',
    ref_row.id
  );

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_order_price_and_debit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- Partner (API) orders are priced and debited by the API gateway
  IF NEW.partner_id IS NOT NULL OR NEW.user_id IS NULL THEN
    RETURN NEW;
  END IF;

  IF NEW.product_slug = 'wallet-topup' THEN
    RETURN NEW;
  END IF;

  SELECT * INTO prod FROM public.products WHERE slug = NEW.product_slug LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Unknown product: %', NEW.product_slug USING ERRCODE = 'check_violation';
  END IF;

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

  NEW.price := final_price;

  IF COALESCE(NEW.payment_method,'') = 'Wallet Pay' THEN
    SELECT COALESCE(balance, 0) INTO current_bal
      FROM public.profiles WHERE id = NEW.user_id FOR UPDATE;

    IF current_bal < final_price THEN
      RAISE EXCEPTION 'Insufficient wallet balance (% < %)', current_bal, final_price
        USING ERRCODE = 'check_violation';
    END IF;

    PERFORM set_config('app.allow_balance_write', '1', true);
    UPDATE public.profiles SET balance = current_bal - final_price WHERE id = NEW.user_id;
    PERFORM set_config('app.allow_balance_write', '', true);
  END IF;

  RETURN NEW;
END;
$function$;

-- 7. atomic partner wallet debit helper (service_role only)
CREATE OR REPLACE FUNCTION public.partner_wallet_debit(_partner_id uuid, _amount numeric, _reference text)
 RETURNS numeric
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  bal numeric;
BEGIN
  SELECT wallet_balance INTO bal FROM public.partners WHERE id = _partner_id FOR UPDATE;
  IF bal IS NULL THEN
    RAISE EXCEPTION 'partner_not_found';
  END IF;
  IF bal < _amount THEN
    RAISE EXCEPTION 'insufficient_balance';
  END IF;
  bal := bal - _amount;
  UPDATE public.partners SET wallet_balance = bal WHERE id = _partner_id;
  INSERT INTO public.partner_wallet_transactions (partner_id, kind, amount, balance_after, reference, note)
  VALUES (_partner_id, 'debit', _amount, bal, _reference, 'API order');
  RETURN bal;
END;
$function$;
REVOKE ALL ON FUNCTION public.partner_wallet_debit(uuid, numeric, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.partner_wallet_debit(uuid, numeric, text) TO service_role;