-- 1) Settings defaults for the referral task system
INSERT INTO public.app_settings (key, value) VALUES ('referral_spend_threshold', 100)
  ON CONFLICT (key) DO NOTHING;
INSERT INTO public.app_settings (key, value) VALUES ('referral_bonus_sar', 1)
  ON CONFLICT (key) DO NOTHING;

-- 2) Reward only when the referred friend reaches the spend threshold (English notifications)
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
  IF NEW.product_slug = 'wallet-topup' THEN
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

DROP TRIGGER IF EXISTS reward_referral_after_order ON public.orders;
CREATE TRIGGER reward_referral_after_order
AFTER INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.reward_referral_on_first_order();

-- 3) English signup / referral join notifications
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  ref_code_input TEXT;
  referrer_uuid UUID;
  new_code TEXT;
BEGIN
  ref_code_input := upper(trim(COALESCE(NEW.raw_user_meta_data->>'ref_code', '')));
  IF ref_code_input <> '' THEN
    SELECT id INTO referrer_uuid FROM public.profiles WHERE referral_code = ref_code_input;
  END IF;
  new_code := public.generate_referral_code();

  INSERT INTO public.profiles (id, full_name, name, email, phone, avatar_url, referral_code, referred_by)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data->>'full_name', NEW.raw_user_meta_data->>'name', ''),
    COALESCE(NEW.raw_user_meta_data->>'name', NEW.raw_user_meta_data->>'full_name', split_part(NEW.email, '@', 1)),
    NEW.email,
    COALESCE(NEW.raw_user_meta_data->>'phone', ''),
    NEW.raw_user_meta_data->>'avatar_url',
    new_code,
    referrer_uuid
  )
  ON CONFLICT (id) DO UPDATE SET
    email = COALESCE(EXCLUDED.email, public.profiles.email),
    name = COALESCE(public.profiles.name, EXCLUDED.name);

  IF referrer_uuid IS NOT NULL THEN
    INSERT INTO public.referrals (referrer_id, referred_id, status)
    VALUES (referrer_uuid, NEW.id, 'pending')
    ON CONFLICT (referred_id) DO NOTHING;

    INSERT INTO public.notifications (user_id, title, message, type)
    VALUES (referrer_uuid, 'New referral joined',
      'Someone just signed up using your referral link. Your reward unlocks once they complete the required spend.', 'referral');
  END IF;

  INSERT INTO public.user_roles (user_id, role)
  VALUES (NEW.id, 'viewer')
  ON CONFLICT (user_id, role) DO NOTHING;

  RETURN NEW;
END;
$function$;

-- 4) Referral dashboard data (names + progress) for the signed-in user only
CREATE OR REPLACE FUNCTION public.get_my_referrals()
RETURNS TABLE (
  id uuid,
  status text,
  bonus_amount numeric,
  created_at timestamptz,
  rewarded_at timestamptz,
  referred_name text,
  referred_spent numeric,
  spend_threshold numeric
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT
    r.id,
    r.status,
    r.bonus_amount,
    r.created_at,
    r.rewarded_at,
    COALESCE(NULLIF(trim(p.name), ''), NULLIF(trim(p.full_name), ''), 'User ' || upper(left(r.referred_id::text, 4))) AS referred_name,
    COALESCE((SELECT SUM(o.price) FROM public.orders o
               WHERE o.user_id = r.referred_id
                 AND o.product_slug <> 'wallet-topup'
                 AND o.status <> 'cancelled'), 0) AS referred_spent,
    COALESCE((SELECT value FROM public.app_settings WHERE key = 'referral_spend_threshold'), 100) AS spend_threshold
  FROM public.referrals r
  JOIN public.profiles p ON p.id = r.referred_id
  WHERE r.referrer_id = auth.uid()
  ORDER BY r.created_at DESC;
$function$;

REVOKE ALL ON FUNCTION public.get_my_referrals() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_my_referrals() FROM anon;
GRANT EXECUTE ON FUNCTION public.get_my_referrals() TO authenticated;