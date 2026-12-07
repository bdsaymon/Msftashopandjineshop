-- v9.3 — রিডিম ফ্লো (ইউজার-সাইড) + চেকআউট ডিসকাউন্ট।
--
-- সমস্যা ছিল:
--   (ক) `redeem_codes`-এ used_count/usage_limit থাকলেও কোনো ইউজার
--       কোন কোড ব্যবহার করেছে তার রেকর্ড ছিল না — একই কোড একই
--       ইউজার দুইবার ব্যবহার করতে পারত।
--   (খ) শতাংশের কোড চেকআউটে ছাড় দিত না — `create_user_order` ও
--       দামের ট্রিগার শুধু `coupons` টেবিল চিনত।
--   (গ) ইউজার নিজে ওয়ালেটে ক্রেডিট নেওয়ার কোনো নিরাপদ পথ ছিল
--       না — `admin_adjust_wallet_balance` শুধু সুপার-অ্যাডমিনের।
--
-- এই মাইগ্রেশন:
--   1. `redeem_code_redemptions` — প্রতি ইউজার প্রতি কোড একবারই
--      (UNIQUE(code_id, user_id))। ক্রেডিট ও ডিসকাউন্ট দুই রকম
--      রিডেমশনই এখানে লেখা হয়; order_id থাকলে বোঝা যায় কোন
--      অর্ডারে ছাড়টা গেছে।
--   2. `orders.redeem_code` / `orders.redeem_discount` — কুপনের
--      মতোই অর্ডারে রিডিম ছাড়ের রেকর্ড।
--   3. `redeem_discount_percent(value)` — SQL-পাশে % পার্সার;
--      `parseRedeemValue`-এর ডিসকাউন্ট শাখার আয়না (বাংলা সংখ্যা,
--      "%"/"শতাংশ"/"percent"; টাকা ও % একসাথে থাকলে NULL — আন্দাজে
--      কিছু নয়; ১–১০০-এর বাইরে NULL)।
--   4. `validate_redeem_discount(p_code, p_amount)` — চেকআউটের
--      কোট (read-only; কুপনের `validate_coupon`-এর মতোই, সার্ভার
--      অর্ডার তৈরির সময় আবার যাচাই করে)।
--   5. `apply_redeem_credit(...)` — service_role-অনলি; কোডের রো
--      FOR UPDATE লক করে এক অ্যাটমিক ধাপে: রিডেমশন লেখা +
--      used_count বাড়ানো + ব্যালান্স ক্রেডিট (allow_balance_write
--      গার্ড মেনে) + wallet_transactions + নোটিফিকেশন। ব্রাউজার
--      থেকে সরাসরি ব্যালান্স লেখা হয় না।
--   6. `create_user_order` — নতুন ঐচ্ছিক প্যারামিটার
--      `p_redeem_code`; রিডিম ছাড় কুপন ছাড়ের পরে বাকি অঙ্কের
--      ওপর হিসাব হয় (subtotal − coupon_disc)। পুরনো ৬-আর্গুমেন্ট
--      ওভারলোড ড্রপ করা হয়েছে (আগের মাইগ্রেশনের মতোই — নইলে
--      নাম-দিয়ে কলে ৬-আর্গুমেন্টটাই জিতত আর রিডিম উপেক্ষা হতো)।
--   7. `enforce_order_price_and_debit` (দামের ট্রিগার) — রিডিম
--      ছাড়ও টেবিল থেকে আবার হিসাব করে, যাতে সরাসরি INSERT-ও
--      ভুল দাম ঢোকাতে না পারে। অবৈধ/আগে-ব্যবহৃত কোড শূন্য করে
--      দেওয়া হয় (কুপনের মতোই), অর্ডার ভাঙে না।
--
-- যা ইচ্ছা করে করা হয়নি:
--   - `redeem_codes.expires` ফ্রি-টেক্সট ("৩০ জুন") — তারিখ
--     হিসেবে নির্ভরযোগ্যভাবে পার্স করা যায় না, তাই সার্ভার
--     মেয়াদ-যাচাই করে না; মেয়াদোত্তীর্ণ কোড অ্যাডমিনকে status
--     inactive করতে হয় (অ্যাডমিন redeem পেজের দায়িত্ব)।
--   - কোনো টেবিল মোছা/ড্রপ করা হয়নি; `payment_gateways`-এ
--     `is_active` যোগ করা হয়নি — সেখানে চালু/বন্ধের একমাত্র
--     সত্যি আগেই `status` ('active'/'inactive'), চেকআউট
--     `status='active'` ফিল্টার করে; দ্বিতীয় ফ্ল্যাগ যোগ করলে
--     দুই সত্যি তৈরি হতো। মেথড মুছলে গেটওয়ে status='inactive'
--     হয় (অ্যাপ কোডে — `disableGatewayForMethod`)।

-- ---------------------------------------------------------------
-- 1. redeem_code_redemptions
-- ---------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.redeem_code_redemptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code_id uuid NOT NULL REFERENCES public.redeem_codes(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('credit', 'discount')),
  amount numeric(12,2),
  percent numeric(5,2),
  order_id uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT redeem_code_redemptions_one_per_user UNIQUE (code_id, user_id)
);
CREATE INDEX IF NOT EXISTS redeem_code_redemptions_user_idx
  ON public.redeem_code_redemptions (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS redeem_code_redemptions_code_idx
  ON public.redeem_code_redemptions (code_id);

GRANT SELECT ON public.redeem_code_redemptions TO authenticated;
GRANT ALL ON public.redeem_code_redemptions TO service_role;
ALTER TABLE public.redeem_code_redemptions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users read own redemptions" ON public.redeem_code_redemptions;
CREATE POLICY "Users read own redemptions" ON public.redeem_code_redemptions
  FOR SELECT TO authenticated USING (user_id = auth.uid());
-- লেখা (INSERT/UPDATE/DELETE) শুধু service_role — SECURITY DEFINER
-- ফাংশনগুলোই লেখে; ব্রাউজার থেকে সরাসরি লেখা RLS-এ আটকায়।

-- ---------------------------------------------------------------
-- 2. orders.redeem_code / redeem_discount
-- ---------------------------------------------------------------

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS redeem_code text;
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS redeem_discount numeric(12,2) NOT NULL DEFAULT 0;

-- ---------------------------------------------------------------
-- 3. redeem_discount_percent(value) — SQL-পাশে % পার্সার
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.redeem_discount_percent(p_value text)
RETURNS numeric
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v    text;
  rest text;
  m    text[];
BEGIN
  IF p_value IS NULL THEN
    RETURN NULL;
  END IF;
  -- বাংলা সংখ্যা → ইংরেজি সংখ্যা।
  v := translate(btrim(p_value), '০১২৩৪৫৬৭৮৯', '0123456789');
  IF strpos(v, '%') = 0
     AND strpos(lower(v), 'শতাংশ') = 0
     AND strpos(lower(v), 'percent') = 0 THEN
    RETURN NULL;
  END IF;
  -- % অংশটুকু সরিয়ে দেখো আর কোনো সংখ্যা পড়ে আছে কি না —
  -- "৳ ৫০০ বা ২৫%"-এর মতো মিশ্রণ অস্পষ্ট, NULL।
  rest := regexp_replace(v, '[0-9]+(\.[0-9]+)?\s*(%|শতাংশ|percent)', '', 'gi');
  rest := regexp_replace(rest, '[৳,]', '', 'g');
  rest := regexp_replace(rest, 'টাকা|bdt|tk', '', 'gi');
  IF rest ~ '[0-9]' THEN
    RETURN NULL;
  END IF;
  m := regexp_match(v, '([0-9]+(\.[0-9]+)?)\s*(%|শতাংশ|percent)', 'i');
  IF m IS NULL THEN
    RETURN NULL;
  END IF;
  IF m[1]::numeric <= 0 OR m[1]::numeric > 100 THEN
    RETURN NULL;
  END IF;
  RETURN m[1]::numeric;
END;
$$;

REVOKE ALL ON FUNCTION public.redeem_discount_percent(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.redeem_discount_percent(text) TO authenticated, service_role;

-- ---------------------------------------------------------------
-- 4. validate_redeem_discount(p_code, p_amount) — চেকআউটের কোট
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.validate_redeem_discount(p_code text, p_amount numeric)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  uid   uuid := auth.uid();
  rc    public.redeem_codes%ROWTYPE;
  amt   numeric := GREATEST(COALESCE(p_amount, 0), 0);
  pct   numeric;
  disc  numeric := 0;
  reason text := NULL;
BEGIN
  IF uid IS NULL THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'not_authenticated');
  END IF;
  IF COALESCE(btrim(p_code), '') = '' THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'empty');
  END IF;

  SELECT * INTO rc FROM public.redeem_codes
    WHERE code = upper(btrim(p_code)) LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'not_found');
  END IF;
  IF rc.status <> 'active' THEN
    RETURN jsonb_build_object('valid', false, 'code', rc.code, 'reason', 'inactive');
  END IF;
  IF rc.usage_limit IS NOT NULL AND rc.used_count >= rc.usage_limit THEN
    RETURN jsonb_build_object('valid', false, 'code', rc.code, 'reason', 'usage_limit');
  END IF;
  IF EXISTS (SELECT 1 FROM public.redeem_code_redemptions r
             WHERE r.code_id = rc.id AND r.user_id = uid) THEN
    RETURN jsonb_build_object('valid', false, 'code', rc.code, 'reason', 'already_redeemed');
  END IF;

  pct := public.redeem_discount_percent(rc.value);
  IF pct IS NULL THEN
    -- টাকার অঙ্কের কোড: এটা ওয়ালেট ক্রেডিট, ছাড় নয়।
    RETURN jsonb_build_object('valid', false, 'code', rc.code, 'reason', 'not_discount');
  END IF;

  disc := round(amt * LEAST(pct, 100) / 100.0, 2);
  RETURN jsonb_build_object(
    'valid', true, 'code', rc.code,
    'discount_type', 'percent', 'discount_value', pct,
    'discount_amount', disc
  );
END;
$$;

REVOKE ALL ON FUNCTION public.validate_redeem_discount(text, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.validate_redeem_discount(text, numeric) TO authenticated;

-- ---------------------------------------------------------------
-- 5. apply_redeem_credit(...) — service_role-অনলি, অ্যাটমিক ক্রেডিট
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.apply_redeem_credit(
  _code_id uuid,
  _user_id uuid,
  _amount numeric,
  _reason text
)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  rc          public.redeem_codes%ROWTYPE;
  new_balance numeric;
BEGIN
  IF _amount IS NULL OR _amount <= 0 OR _amount > 1000000
     OR char_length(trim(coalesce(_reason, ''))) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'invalid_redeem_amount' USING ERRCODE = 'check_violation';
  END IF;

  -- কোডের রো লক — একই কোডে দুই রিডিম একসাথে চলতে পারবে না।
  SELECT * INTO rc FROM public.redeem_codes WHERE id = _code_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'redeem_not_found' USING ERRCODE = 'check_violation';
  END IF;
  IF rc.status <> 'active' THEN
    RAISE EXCEPTION 'redeem_inactive' USING ERRCODE = 'check_violation';
  END IF;
  IF rc.usage_limit IS NOT NULL AND rc.used_count >= rc.usage_limit THEN
    RAISE EXCEPTION 'redeem_usage_limit' USING ERRCODE = 'check_violation';
  END IF;

  -- একই ইউজার দ্বিতীয়বার — UNIQUE ভায়োলেশন ধরা হয়।
  BEGIN
    INSERT INTO public.redeem_code_redemptions (code_id, user_id, kind, amount)
    VALUES (_code_id, _user_id, 'credit', _amount);
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'redeem_already_redeemed' USING ERRCODE = 'unique_violation';
  END;

  UPDATE public.redeem_codes
     SET used_count = used_count + 1
   WHERE id = _code_id
     AND (usage_limit IS NULL OR used_count < usage_limit);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'redeem_usage_limit' USING ERRCODE = 'check_violation';
  END IF;

  PERFORM 1 FROM public.profiles WHERE id = _user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'check_violation';
  END IF;
  PERFORM set_config('app.allow_balance_write', '1', true);
  UPDATE public.profiles SET balance = COALESCE(balance, 0) + _amount
    WHERE id = _user_id RETURNING balance INTO new_balance;
  PERFORM set_config('app.allow_balance_write', '', true);

  INSERT INTO public.wallet_transactions (user_id, transaction_type, amount, reason, actor_id)
  VALUES (_user_id, 'adjustment', _amount, trim(_reason), _user_id);
  INSERT INTO public.notifications (user_id, title, message, type, reference_id)
  VALUES (_user_id, 'রিডিম কোড — ওয়ালেট ক্রেডিট', trim(_reason), 'wallet', _user_id::text);

  RETURN new_balance;
END;
$$;

REVOKE ALL ON FUNCTION public.apply_redeem_credit(uuid, uuid, numeric, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_redeem_credit(uuid, uuid, numeric, text) TO service_role;

-- ---------------------------------------------------------------
-- 6. create_user_order — p_redeem_code যোগ (৭ আর্গুমেন্ট)
--    (নিচের পুরো ফাংশন 20261129000000 মাইগ্রেশনের ৬-আর্গুমেন্ট
--    সংস্করণের অনুলিপি + রিডিম অংশ; অন্য কিছু বদলানো হয়নি।)
-- ---------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.create_user_order(
  p_product_slug   text,
  p_package_label  text,
  p_account_link   text,
  p_payment_method text,
  p_trx_id         text DEFAULT NULL,
  p_coupon_code    text DEFAULT NULL,
  p_redeem_code    text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  uid          uuid := auth.uid();
  prod         public.products%ROWTYPE;
  coup         public.coupons%ROWTYPE;
  rc           public.redeem_codes%ROWTYPE;
  pkg          jsonb;
  found_pkg    jsonb := NULL;
  base_price   numeric := 0;
  disc_pct     numeric := 0;
  adj          numeric := 0;
  instant_pct  numeric := 5;
  is_instant   boolean := false;
  subtotal     numeric := 0;
  coupon_disc  numeric := 0;
  redeem_pct   numeric;
  redeem_disc  numeric := 0;
  final_price  numeric := 0;
  v_method     text;
  v_trx_key    text;
  v_coupon     text;
  v_redeem     text;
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
     OR length(coalesce(p_coupon_code, '')) > 60
     OR length(coalesce(p_redeem_code, '')) > 60 THEN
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

  -- v9.3: redeem discount — কুপনের মতোই FOR UPDATE লক; ছাড়
  -- কুপনের পরে বাকি অঙ্কের (subtotal − coupon_disc) ওপর হিসাব হয়।
  -- টাকার অঙ্কের (ক্রেডিট) কোড এখানে ছাড় দেবে না — সেটা /codes-এ
  -- রিডিম করতে হয়।
  v_redeem := upper(btrim(coalesce(p_redeem_code, '')));
  IF v_redeem <> '' THEN
    SELECT * INTO rc FROM public.redeem_codes WHERE code = v_redeem FOR UPDATE;
    IF NOT FOUND OR rc.status <> 'active'
       OR (rc.usage_limit IS NOT NULL AND rc.used_count >= rc.usage_limit)
       OR EXISTS (SELECT 1 FROM public.redeem_code_redemptions r
                  WHERE r.code_id = rc.id AND r.user_id = uid) THEN
      RAISE EXCEPTION 'invalid_redeem' USING ERRCODE = 'check_violation';
    END IF;
    redeem_pct := public.redeem_discount_percent(rc.value);
    IF redeem_pct IS NULL THEN
      RAISE EXCEPTION 'invalid_redeem' USING ERRCODE = 'check_violation';
    END IF;
    redeem_disc := round(
      GREATEST(subtotal - coupon_disc, 0) * LEAST(redeem_pct, 100) / 100.0, 2);
  END IF;

  final_price := round(subtotal - coupon_disc - redeem_disc, 2);
  IF final_price < 0 THEN
    final_price := 0;
  END IF;

  -- A free order is only possible when a discount covers the whole price.
  IF final_price <= 0 AND coupon_disc <= 0 AND redeem_disc <= 0 THEN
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
    coupon_code, coupon_discount, redeem_code, redeem_discount
  ) VALUES (
    uid, prod.slug, prod.name, p_package_label, final_price,
    coalesce(p_account_link, ''), v_method, 'pending', 'unpaid', NULLIF(v_trx_key, ''),
    NULLIF(v_coupon, ''), coupon_disc, NULLIF(v_redeem, ''), redeem_disc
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

  -- v9.3: record the redeem-code redemption against the order.
  IF v_redeem <> '' THEN
    UPDATE public.redeem_codes
       SET used_count = used_count + 1
     WHERE id = rc.id
       AND (usage_limit IS NULL OR used_count < usage_limit);
    IF NOT FOUND THEN
      RAISE EXCEPTION 'invalid_redeem' USING ERRCODE = 'check_violation';
    END IF;
    INSERT INTO public.redeem_code_redemptions (code_id, user_id, kind, percent, order_id)
    VALUES (rc.id, uid, 'discount', redeem_pct, v_row.id);
  END IF;

  RETURN jsonb_build_object(
    'order_id', v_row.id,
    'price', v_row.price,
    'status', v_row.status,
    'payment_status', v_row.payment_status,
    'coupon_discount', v_row.coupon_discount,
    'redeem_discount', v_row.redeem_discount,
    'created_at', v_row.created_at
  );
EXCEPTION
  WHEN unique_violation THEN
    RAISE EXCEPTION 'duplicate_trx' USING ERRCODE = 'unique_violation';
END;
$$;

REVOKE ALL ON FUNCTION public.create_user_order(text, text, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_user_order(text, text, text, text, text, text, text) TO authenticated;

-- CREATE OR REPLACE with a new signature does NOT remove the old
-- 6-argument overload, which would win named-argument calls and
-- silently ignore p_redeem_code. Drop it (same pattern as the
-- 20261129 migration, which dropped the stale 5-argument overload).
DROP FUNCTION IF EXISTS public.create_user_order(text, text, text, text, text, text);

-- ---------------------------------------------------------------
-- 7. enforce_order_price_and_debit — রিডিম ছাড়ও আবার হিসাব করে
--    (নিচের পুরো ফাংশন 20261129 মাইগ্রেশনের সংস্করণের অনুলিপি +
--    রিডিম অংশ; অন্য কিছু বদলানো হয়নি।)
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
  rc              public.redeem_codes%ROWTYPE;
  pkg             jsonb;
  found_pkg       jsonb := NULL;
  base_price      numeric := 0;
  disc_pct        numeric := 0;
  adj             numeric := 0;
  instant_pct     numeric := 0;
  is_instant      boolean := false;
  final_price     numeric := 0;
  coupon_disc     numeric := 0;
  redeem_pct      numeric;
  redeem_disc     numeric := 0;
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

  -- v9.3: re-derive the redeem discount from the redeem_codes table
  -- (same fail-closed pattern: invalid / already-redeemed codes are
  -- zeroed instead of raising, so a stale client-sent code can never
  -- break an admin/partner insert). Percent applies to the amount
  -- left after the coupon discount, matching create_user_order.
  IF NEW.redeem_code IS NOT NULL AND btrim(NEW.redeem_code) <> '' THEN
    SELECT * INTO rc FROM public.redeem_codes WHERE code = upper(btrim(NEW.redeem_code)) LIMIT 1;
    redeem_pct := CASE WHEN FOUND THEN public.redeem_discount_percent(rc.value) ELSE NULL END;
    IF FOUND AND rc.status = 'active'
       AND (rc.usage_limit IS NULL OR rc.used_count < rc.usage_limit)
       AND redeem_pct IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM public.redeem_code_redemptions r
                       WHERE r.code_id = rc.id AND r.user_id = NEW.user_id) THEN
      redeem_disc := round(
        GREATEST(final_price - coupon_disc, 0) * LEAST(redeem_pct, 100) / 100.0, 2);
      NEW.redeem_code := rc.code;
      NEW.redeem_discount := redeem_disc;
    ELSE
      NEW.redeem_code := NULL;
      NEW.redeem_discount := 0;
      redeem_disc := 0;
    END IF;
  ELSE
    NEW.redeem_code := NULL;
    NEW.redeem_discount := 0;
  END IF;

  final_price := GREATEST(round(final_price - coupon_disc - redeem_disc, 2), 0);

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
