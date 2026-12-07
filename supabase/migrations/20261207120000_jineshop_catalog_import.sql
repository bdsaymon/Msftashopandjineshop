-- JineShop public catalog import for MSFTA SHOP v9.3
-- Source pages checked on 2026-12-07:
--   https://jineshop.com/giftvoucher/71/unipin-voucher
--   https://jineshop.com/giftvoucher/129/Pubg-offer
-- Only publicly listed product names, package labels, prices and redemption notes
-- are included. JineShop's own artwork/branding is not copied.
-- Historical promotions are inserted as INACTIVE because their current validity
-- could not be confirmed. This migration is safe to run more than once.

DO $$
DECLARE
  v_game_category uuid;
  v_voucher_category uuid;
  v_pubg_id uuid;
  v_unipin_id uuid;
  v_weekly_id uuid;
BEGIN
  INSERT INTO public.categories
    (name, slug, title, subtitle, sort_order, status)
  VALUES
    ('GAME TOP-UP', 'game-topup', 'GAME TOP-UP', 'Mobile game credits and top-ups', 5, 'active'),
    ('GIFT VOUCHERS', 'gift-vouchers', 'GIFT VOUCHERS', 'Digital vouchers and redeem codes', 6, 'active')
  ON CONFLICT (slug) DO UPDATE SET
    name = EXCLUDED.name,
    title = EXCLUDED.title,
    subtitle = EXCLUDED.subtitle,
    sort_order = EXCLUDED.sort_order,
    status = 'active';

  SELECT id INTO v_game_category
  FROM public.categories WHERE slug = 'game-topup' LIMIT 1;

  SELECT id INTO v_voucher_category
  FROM public.categories WHERE slug = 'gift-vouchers' LIMIT 1;

  -- PUBG Mobile UC: package labels and BDT prices shown on the public JineShop page.
  INSERT INTO public.products
    (name, slug, category_id, category_key, icon, image, gradient,
     packages, price, stock, status, input_label, input_placeholder,
     input_fields, rules, description, delivery_time, discount_percent)
  VALUES
    ('PUBG Mobile UC (JineShop listing)', 'jineshop-pubg-uc', v_game_category, 'game-topup',
     '🎮', '/images/products/pubg-uc.webp', 'from-amber-500 to-yellow-700',
     '[{"label":"325 UC","price":500},{"label":"660 UC","price":1000},{"label":"1800 UC","price":2500},{"label":"3850 UC","price":5000},{"label":"8100 UC","price":9500}]'::jsonb,
     500, 0, 'inactive', 'PUBG Player ID', 'Enter your PUBG Mobile Player ID',
     '[]'::jsonb,
     '["Enter the correct PUBG Mobile Player ID before ordering.","Confirm package availability and final price before accepting payment."]'::jsonb,
     'PUBG Mobile UC top-up packages for Bangladesh customers.',
     'Provider-dependent', 0)
  ON CONFLICT (slug) WHERE slug IS NOT NULL DO UPDATE SET
    name = EXCLUDED.name,
    category_id = EXCLUDED.category_id,
    category_key = EXCLUDED.category_key,
    icon = EXCLUDED.icon,
    image = EXCLUDED.image,
    gradient = EXCLUDED.gradient,
    packages = EXCLUDED.packages,
    price = EXCLUDED.price,
    stock = 0,
    status = 'inactive',
    input_label = EXCLUDED.input_label,
    input_placeholder = EXCLUDED.input_placeholder,
    input_fields = EXCLUDED.input_fields,
    rules = EXCLUDED.rules,
    description = EXCLUDED.description,
    delivery_time = EXCLUDED.delivery_time,
    updated_at = now()
  RETURNING id INTO v_pubg_id;

  -- UniPin voucher: public package prices and BD-server redemption notes.
  INSERT INTO public.products
    (name, slug, category_id, category_key, icon, image, gradient,
     packages, price, stock, status, input_label, input_placeholder,
     input_fields, rules, description, delivery_time, discount_percent)
  VALUES
    ('UniPin Voucher (BDT)', 'jineshop-unipin-voucher', v_voucher_category, 'gift-vouchers',
     '🎟️', '/images/products/ff-unipin.webp', 'from-violet-600 to-indigo-800',
     '[{"label":"25 Diamond Code","price":23},{"label":"50 Diamond Code","price":36},{"label":"115 Diamond Code","price":78},{"label":"240 Diamond Code","price":158},{"label":"610 Diamond Code","price":400},{"label":"1240 Diamond Code","price":800},{"label":"2530 Diamond Code","price":1600},{"label":"Weekly Code","price":155},{"label":"Monthly Code","price":775}]'::jsonb,
     23, 999, 'active', 'Email / WhatsApp Number', 'Enter your contact details for voucher delivery',
     '[]'::jsonb,
     '["Voucher top-up is for Bangladesh server only.","The JineShop page instructs customers to redeem codes at shop.garena.my.","If the code displays UPBD, use the UniPin Gift Card flow.","If the code displays BDMB, use the UniPin Voucher flow.","Check the selected denomination before confirming the order."]'::jsonb,
     'UniPin voucher codes with multiple BDT denominations.',
     'Provider-dependent', 0)
  ON CONFLICT (slug) WHERE slug IS NOT NULL DO UPDATE SET
    name = EXCLUDED.name,
    category_id = EXCLUDED.category_id,
    category_key = EXCLUDED.category_key,
    icon = EXCLUDED.icon,
    image = EXCLUDED.image,
    gradient = EXCLUDED.gradient,
    packages = EXCLUDED.packages,
    price = EXCLUDED.price,
    input_label = EXCLUDED.input_label,
    input_placeholder = EXCLUDED.input_placeholder,
    input_fields = EXCLUDED.input_fields,
    rules = EXCLUDED.rules,
    description = EXCLUDED.description,
    delivery_time = EXCLUDED.delivery_time,
    updated_at = now()
  RETURNING id INTO v_unipin_id;

  -- Historical Free Fire weekly price seen in JineShop's public Telegram
  -- channel. Keep it inactive until the owner confirms today's price/stock.
  INSERT INTO public.products
    (name, slug, category_id, category_key, icon, image, gradient,
     packages, price, stock, status, input_label, input_placeholder,
     input_fields, rules, description, delivery_time, discount_percent)
  VALUES
    ('Free Fire Weekly Membership (price check required)', 'jineshop-freefire-weekly',
     v_game_category, 'game-topup', '🎫', '/images/products/ff-weekly-lite.webp',
     'from-violet-600 to-purple-800',
     '[{"label":"Weekly Membership","price":158}]'::jsonb,
     158, 0, 'inactive', 'Free Fire Player UID', 'Enter your Free Fire Player UID',
     '[]'::jsonb,
     '["This is a historical reference price only; verify the current price and availability before activation.","Only process orders after confirming the correct server and Player UID."]'::jsonb,
     'Historical weekly membership listing. Inactive pending current price confirmation.',
     'Not confirmed', 0)
  ON CONFLICT (slug) WHERE slug IS NOT NULL DO UPDATE SET
    name = EXCLUDED.name,
    category_id = EXCLUDED.category_id,
    category_key = EXCLUDED.category_key,
    icon = EXCLUDED.icon,
    image = EXCLUDED.image,
    gradient = EXCLUDED.gradient,
    packages = EXCLUDED.packages,
    price = EXCLUDED.price,
    stock = 0,
    status = 'inactive',
    input_label = EXCLUDED.input_label,
    input_placeholder = EXCLUDED.input_placeholder,
    input_fields = EXCLUDED.input_fields,
    rules = EXCLUDED.rules,
    description = EXCLUDED.description,
    delivery_time = EXCLUDED.delivery_time,
    updated_at = now()
  RETURNING id INTO v_weekly_id;

  -- These promotions were found in historical JineShop channel posts.
  -- Do not activate or turn them into redeemable coupons without reconfirmation.
  IF NOT EXISTS (
    SELECT 1 FROM public.offers
    WHERE title = 'SISTER25 — historical +25 Diamond promotion'
      AND product_id IS NULL
  ) THEN
    INSERT INTO public.offers (title, discount, type, status, product_id)
    VALUES ('SISTER25 — historical +25 Diamond promotion',
            '+25 Diamonds; historical code SISTER25; verify validity',
            'promo', 'inactive', NULL);
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.offers
    WHERE title = 'Free Fire Weekly — historical ৳148 offer'
      AND product_id = v_weekly_id
  ) THEN
    INSERT INTO public.offers (title, discount, type, status, product_id)
    VALUES ('Free Fire Weekly — historical ৳148 offer',
            '৳148 promotional price (regular price previously listed as ৳158); verify validity',
            'promo', 'inactive', v_weekly_id);
  END IF;
END
$$;
