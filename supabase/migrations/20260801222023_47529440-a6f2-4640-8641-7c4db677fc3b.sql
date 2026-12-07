DROP FUNCTION IF EXISTS public.get_my_referrals();

CREATE OR REPLACE FUNCTION public.get_my_referrals(_user_id uuid)
RETURNS TABLE(id uuid, status text, bonus_amount numeric, created_at timestamp with time zone, rewarded_at timestamp with time zone, referred_name text, referred_spent numeric, spend_threshold numeric)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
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
  WHERE r.referrer_id = _user_id
  ORDER BY r.created_at DESC;
$$;

REVOKE ALL ON FUNCTION public.get_my_referrals(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_referrals(uuid) TO service_role;