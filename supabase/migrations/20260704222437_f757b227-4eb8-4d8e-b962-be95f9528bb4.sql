
-- Add referral columns to profiles
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS referral_code TEXT UNIQUE,
  ADD COLUMN IF NOT EXISTS referred_by UUID REFERENCES public.profiles(id);

CREATE INDEX IF NOT EXISTS profiles_referred_by_idx ON public.profiles(referred_by);

-- Referrals table
CREATE TABLE public.referrals (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  referrer_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  referred_id UUID NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
  bonus_amount NUMERIC NOT NULL DEFAULT 5,
  status TEXT NOT NULL DEFAULT 'pending', -- 'pending' | 'rewarded'
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  rewarded_at TIMESTAMPTZ
);

GRANT SELECT ON public.referrals TO authenticated;
GRANT ALL ON public.referrals TO service_role;

ALTER TABLE public.referrals ENABLE ROW LEVEL SECURITY;

-- Only see referrals I'm involved in
CREATE POLICY "own referrals read" ON public.referrals
  FOR SELECT USING (auth.uid() = referrer_id OR auth.uid() = referred_id);

CREATE INDEX referrals_referrer_idx ON public.referrals(referrer_id);

ALTER PUBLICATION supabase_realtime ADD TABLE public.referrals;
ALTER TABLE public.referrals REPLICA IDENTITY FULL;

-- Helper: generate short referral code
CREATE OR REPLACE FUNCTION public.generate_referral_code()
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
  code TEXT;
  chars TEXT := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  i INT;
BEGIN
  LOOP
    code := '';
    FOR i IN 1..8 LOOP
      code := code || substr(chars, 1 + floor(random() * length(chars))::int, 1);
    END LOOP;
    -- ensure unique
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.profiles WHERE referral_code = code);
  END LOOP;
  RETURN code;
END;
$$;

-- Replace handle_new_user to add referral_code and referred_by
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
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

  INSERT INTO public.profiles (id, full_name, phone, referral_code, referred_by)
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data->>'full_name', ''),
    COALESCE(NEW.raw_user_meta_data->>'phone', ''),
    new_code,
    referrer_uuid
  );

  -- Track pending referral
  IF referrer_uuid IS NOT NULL THEN
    INSERT INTO public.referrals (referrer_id, referred_id, status)
    VALUES (referrer_uuid, NEW.id, 'pending')
    ON CONFLICT (referred_id) DO NOTHING;

    -- Notify referrer of new signup
    INSERT INTO public.notifications (user_id, title, message, type)
    VALUES (
      referrer_uuid,
      '🎉 নতুন Referral!',
      'আপনার referral link দিয়ে একজন নতুন user join করেছেন। তারা প্রথম order দিলে দুজনেই 5 SAR bonus পাবেন।',
      'referral'
    );
  END IF;

  RETURN NEW;
END;
$$;

-- Backfill referral_code for existing profiles without one
DO $$
DECLARE
  r RECORD;
BEGIN
  FOR r IN SELECT id FROM public.profiles WHERE referral_code IS NULL LOOP
    UPDATE public.profiles SET referral_code = public.generate_referral_code() WHERE id = r.id;
  END LOOP;
END $$;

-- Trigger: on first non-wallet order, reward referrer + referred
CREATE OR REPLACE FUNCTION public.reward_referral_on_first_order()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  ref_row RECORD;
  bonus NUMERIC;
BEGIN
  -- Skip wallet top-up "orders"
  IF NEW.product_slug = 'wallet-topup' THEN
    RETURN NEW;
  END IF;

  SELECT * INTO ref_row FROM public.referrals
  WHERE referred_id = NEW.user_id AND status = 'pending';

  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  -- Ensure this is the referred user's FIRST real order
  IF (SELECT count(*) FROM public.orders
      WHERE user_id = NEW.user_id
        AND product_slug <> 'wallet-topup'
        AND id <> NEW.id) > 0 THEN
    RETURN NEW;
  END IF;

  bonus := ref_row.bonus_amount;

  -- Credit both wallets
  UPDATE public.profiles SET balance = balance + bonus WHERE id = ref_row.referrer_id;
  UPDATE public.profiles SET balance = balance + bonus WHERE id = ref_row.referred_id;

  -- Mark rewarded
  UPDATE public.referrals
    SET status = 'rewarded', rewarded_at = now()
    WHERE id = ref_row.id;

  -- Notify both
  INSERT INTO public.notifications (user_id, title, message, type, reference_id)
  VALUES
    (ref_row.referrer_id, '🎁 Referral Bonus পেয়েছেন!',
     bonus || ' SAR আপনার wallet এ যোগ হয়েছে (referral reward)।', 'referral', ref_row.id),
    (ref_row.referred_id, '🎁 Welcome Bonus!',
     bonus || ' SAR আপনার wallet এ যোগ হয়েছে (referral bonus)।', 'referral', ref_row.id);

  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_reward_referral_on_first_order
AFTER INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.reward_referral_on_first_order();

-- Lock down function execution
REVOKE EXECUTE ON FUNCTION public.generate_referral_code() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.reward_referral_on_first_order() FROM PUBLIC, anon, authenticated;
