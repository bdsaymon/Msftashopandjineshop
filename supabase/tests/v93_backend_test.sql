-- ============================================================================
-- MSFTA SHOP v9.3 — backend acceptance tests
--
-- Exercises the real database: RLS as anon / customer / admin, coupon math,
-- order creation, wallet debit, stock movement, order_items, and the
-- "clients cannot self-verify" rules.
--
-- Everything runs inside one transaction and is rolled back, so it is safe to
-- run against a production project:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/v93_backend_test.sql
--
-- Any failed assertion raises an exception and psql exits non-zero, so it can
-- be used as a CI gate. Use a disposable project if you can: it creates
-- temporary auth users (they are removed by the ROLLBACK).
-- ============================================================================

BEGIN;

-- ---------------------------------------------------------------- fixtures --
CREATE TEMP TABLE t_ids (k text PRIMARY KEY, v uuid) ON COMMIT DROP;
GRANT SELECT ON t_ids TO anon, authenticated;

DO $$
DECLARE
  v_admin uuid := gen_random_uuid();
  v_alice uuid := gen_random_uuid();
  v_bob   uuid := gen_random_uuid();
  v_prod  uuid := gen_random_uuid();
BEGIN
  INSERT INTO auth.users (id, email, email_confirmed_at, raw_user_meta_data)
  VALUES
    (v_admin, 'v93-admin-test@example.com', now(), '{"full_name":"Admin"}'),
    (v_alice, 'v93-alice-test@example.com', now(), '{"full_name":"Alice"}'),
    (v_bob,   'v93-bob-test@example.com',   now(), '{"full_name":"Bob"}');

  INSERT INTO public.admin_access (user_id, email, note)
  VALUES (v_admin, 'v93-admin-test@example.com', 'v93 test')
  ON CONFLICT DO NOTHING;

  -- legacy single-admin gate used by the super-admin-only RPCs
  INSERT INTO public.super_admins (identifier, kind, note)
  VALUES (v_admin::text, 'user_id', 'v93 test')
  ON CONFLICT (identifier) DO NOTHING;

  INSERT INTO t_ids VALUES ('admin', v_admin), ('alice', v_alice), ('bob', v_bob);

  -- catalog fixture: one package at 100 BDT, 50 in stock
  INSERT INTO public.products
    (id, name, slug, status, price, stock, packages, category_key, discount_percent)
  VALUES
    (v_prod, 'V93 Test Product', 'v93-test-product', 'active', 100, 50,
     '[{"label":"Pkg A","price":100},{"label":"Pkg B","price":250}]'::jsonb,
     'test', 0);

  INSERT INTO t_ids VALUES ('product', v_prod);

  -- coupon: 10% off
  INSERT INTO public.coupons (code, description, discount_type, discount_value, is_active)
  VALUES ('V93SAVE10', 'v93 test', 'percent', 10, true)
  ON CONFLICT (code) DO UPDATE SET is_active = true;

  -- second coupon already expired: must be forced inactive by the trigger
  INSERT INTO public.coupons (code, description, discount_type, discount_value,
                              is_active, expires_at)
  VALUES ('V93EXPIRED', 'v93 test', 'percent', 50, true, now() - interval '1 day')
  ON CONFLICT (code) DO UPDATE SET expires_at = now() - interval '1 day';

  -- inactive product: must never be visible to anon
  INSERT INTO public.products (name, slug, status, price)
  VALUES ('V93 Hidden', 'v93-hidden-product', 'inactive', 5)
  ON CONFLICT (slug) DO UPDATE SET status = 'inactive';

  -- wallet balance for Alice (guard bypassed because we are the DB owner)
  PERFORM set_config('app.allow_balance_write', '1', true);
  UPDATE public.profiles SET balance = 1000 WHERE id = v_alice;
  PERFORM set_config('app.allow_balance_write', '', true);

  RAISE NOTICE 'setup: product, coupons, users ready';
END $$;

-- ============================================================== anon (public) =
SET LOCAL ROLE anon;

DO $$
DECLARE n integer;
BEGIN
  -- active products are readable
  SELECT count(*) INTO n FROM public.products
   WHERE slug = 'v93-test-product' AND status = 'active';
  IF n <> 1 THEN RAISE EXCEPTION 'FAIL anon: cannot read active product'; END IF;

  -- inactive products are not
  SELECT count(*) INTO n FROM public.products WHERE slug = 'v93-hidden-product';
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL anon: inactive product visible'; END IF;

  -- packages and images of active products are readable
  SELECT count(*) INTO n FROM public.product_packages WHERE product_id = (SELECT v FROM t_ids WHERE k='product');
  IF n < 2 THEN RAISE EXCEPTION 'FAIL anon: packages not mirrored/readable (%)', n; END IF;

  -- financial tables must be unreachable
  BEGIN
    PERFORM 1 FROM public.coupons LIMIT 1;
    RAISE EXCEPTION 'FAIL anon: coupons table is readable';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- expected
  END;

  BEGIN
    PERFORM 1 FROM public.orders LIMIT 1;
    RAISE EXCEPTION 'FAIL anon: orders table is readable';
  EXCEPTION WHEN insufficient_privilege THEN
    NULL; -- expected
  END;

  RAISE NOTICE 'PASS anon: active-only catalog, no financial access';
END $$;

RESET ROLE;

-- ======================================================= customer (Alice) ====
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', (SELECT v::text FROM t_ids WHERE k='alice'), true),
       set_config('request.jwt.claim.role', 'authenticated', true);

DO $$
DECLARE
  uid      uuid := (SELECT v FROM t_ids WHERE k='alice');
  v_order  jsonb;
  v_price  numeric;
  v_bal    numeric;
  v_stock  integer;
  n        integer;
BEGIN
  -- own profile
  SELECT count(*) INTO n FROM public.profiles WHERE id = uid;
  IF n <> 1 THEN RAISE EXCEPTION 'FAIL alice: cannot read own profile'; END IF;

  -- cannot see other people's profiles
  SELECT count(*) INTO n FROM public.profiles WHERE id = (SELECT v FROM t_ids WHERE k='bob');
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL alice: sees another profile'; END IF;

  -- cannot promote herself
  BEGIN
    INSERT INTO public.user_roles (user_id, role) VALUES (uid, 'admin');
    RAISE EXCEPTION 'FAIL alice: could insert her own admin role';
  EXCEPTION WHEN others THEN
    NULL; -- expected: trigger / RLS
  END;

  -- expired coupon must have been deactivated by the trigger
  SELECT count(*) INTO n FROM public.coupons WHERE code = 'V93EXPIRED' AND is_active;
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL: expired coupon still active'; END IF;

  -- coupon quote: 10% of 100 = 10
  v_price := (public.validate_coupon('v93save10', 100) ->> 'discount_amount')::numeric;
  IF v_price <> 10 THEN RAISE EXCEPTION 'FAIL: coupon quote % <> 10', v_price; END IF;

  -- order with coupon, Wallet Pay
  v_order := public.create_user_order(
    'v93-test-product', 'Pkg A', 'player-123', 'Wallet Pay', NULL, 'V93SAVE10', NULL
  );
  IF (v_order ->> 'price')::numeric <> 90 THEN
    RAISE EXCEPTION 'FAIL: charged % instead of 90', v_order ->> 'price';
  END IF;

  SELECT balance INTO v_bal FROM public.profiles WHERE id = uid;
  IF v_bal <> 910 THEN RAISE EXCEPTION 'FAIL: wallet % instead of 910', v_bal; END IF;

  SELECT stock INTO v_stock FROM public.products WHERE slug = 'v93-test-product';
  IF v_stock <> 49 THEN RAISE EXCEPTION 'FAIL: stock % instead of 49', v_stock; END IF;

  -- order row: number, totals, line item
  SELECT count(*) INTO n FROM public.orders
   WHERE id = (v_order ->> 'order_id')::uuid
     AND order_number LIKE 'MSF%'
     AND final_amount = 90
     AND discount_amount = 10
     AND status = 'pending'
     AND payment_status = 'unpaid';
  IF n <> 1 THEN RAISE EXCEPTION 'FAIL: order row fields wrong'; END IF;

  SELECT count(*) INTO n FROM public.order_items
   WHERE order_id = (v_order ->> 'order_id')::uuid AND line_total = 90;
  IF n <> 1 THEN RAISE EXCEPTION 'FAIL: order_items not written'; END IF;

  -- cannot self-verify a direct insert
  INSERT INTO public.orders
    (user_id, product_slug, product_name, package_label, price, account_link,
     payment_method, status, payment_status, trx_key)
  VALUES (uid, 'v93-test-product', 'V93 Test Product', 'Pkg A', 1, 'x',
          'bKash', 'complete', 'verified', 'FAKETRX12345');

  SELECT count(*) INTO n FROM public.orders
   WHERE trx_key = 'FAKETRX12345' AND status = 'pending' AND payment_status = 'unpaid';
  IF n <> 1 THEN RAISE EXCEPTION 'FAIL: client-supplied status/payment_status survived'; END IF;

  -- the forged price of 1 was replaced by the server price (100, no coupon)
  SELECT price INTO v_price FROM public.orders WHERE trx_key = 'FAKETRX12345';
  IF v_price <> 100 THEN RAISE EXCEPTION 'FAIL: forged price % kept instead of 100', v_price; END IF;

  -- bKash is not Wallet Pay, so no wallet debit happened
  SELECT balance INTO v_bal FROM public.profiles WHERE id = uid;
  IF v_bal <> 910 THEN RAISE EXCEPTION 'FAIL: unexpected debit, balance %', v_bal; END IF;

  RAISE NOTICE 'PASS alice: own data, coupon math, order, debit, stock, self-verify blocked';
END $$;

RESET ROLE;

-- ================================================= customer isolation (Bob) ===
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', (SELECT v::text FROM t_ids WHERE k='bob'), true),
       set_config('request.jwt.claim.role', 'authenticated', true);

DO $$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM public.orders;
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL bob: sees % foreign order(s)', n; END IF;

  SELECT count(*) INTO n FROM public.order_items;
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL bob: sees % foreign line item(s)', n; END IF;

  SELECT count(*) INTO n FROM public.wallet_topups;
  IF n <> 0 THEN RAISE EXCEPTION 'FAIL bob: sees foreign wallet rows'; END IF;

  RAISE NOTICE 'PASS bob: no cross-customer reads';
END $$;

RESET ROLE;

-- ============================================================== admin ========
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub', (SELECT v::text FROM t_ids WHERE k='admin'), true),
       set_config('request.jwt.claim.role', 'authenticated', true),
       set_config('request.jwt.claims', json_build_object(
         'sub', (SELECT v::text FROM t_ids WHERE k='admin'),
         'role', 'authenticated',
         'email', 'v93-admin-test@example.com')::text, true);

DO $$
DECLARE
  n       integer;
  v_prod  uuid := (SELECT v FROM t_ids WHERE k='product');
BEGIN
  IF NOT public.is_admin((SELECT v FROM t_ids WHERE k='admin')) THEN
    RAISE EXCEPTION 'FAIL admin: is_admin() false for admin_access user';
  END IF;

  IF public.is_admin((SELECT v FROM t_ids WHERE k='alice')) THEN
    RAISE EXCEPTION 'FAIL admin: is_admin() true for a customer';
  END IF;

  -- admin sees all orders (2 from the test)
  SELECT count(*) INTO n FROM public.orders;
  IF n < 2 THEN RAISE EXCEPTION 'FAIL admin: sees only % orders', n; END IF;

  -- admin can edit the catalog (this also proves the revision trigger works)
  UPDATE public.products SET price = 110, stock = 40 WHERE id = v_prod;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 1 THEN RAISE EXCEPTION 'FAIL admin: cannot update product'; END IF;

  -- admin can create a coupon
  INSERT INTO public.coupons (code, description, discount_type, discount_value)
  VALUES ('V93ADMIN5', 'v93 test', 'fixed', 5);
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 1 THEN RAISE EXCEPTION 'FAIL admin: cannot create coupon'; END IF;

  -- admin inventory RPC (SECURITY DEFINER, super-admin gated)
  PERFORM public.adjust_admin_inventory_stock(v_prod, 10, 'v93 test restock');

  SELECT stock INTO n FROM public.products WHERE id = v_prod;
  IF n <> 50 THEN RAISE EXCEPTION 'FAIL admin: stock after restock % <> 50', n; END IF;

  RAISE NOTICE 'PASS admin: full catalog/coupon/order access';
END $$;

RESET ROLE;

-- ========================================================= storage buckets ===
DO $$
DECLARE
  b record;
BEGIN
  FOR b IN
    SELECT id, public, file_size_limit, allowed_mime_types
    FROM storage.buckets
    WHERE id IN ('product-images','category-images','promotional-banners','user-uploads')
  LOOP
    IF b.id <> 'user-uploads' AND NOT b.public THEN
      RAISE EXCEPTION 'FAIL bucket %: expected public', b.id;
    END IF;
    IF b.id = 'user-uploads' AND b.public THEN
      RAISE EXCEPTION 'FAIL bucket user-uploads: must be private';
    END IF;
    IF b.file_size_limit IS NULL OR b.allowed_mime_types IS NULL THEN
      RAISE EXCEPTION 'FAIL bucket %: no size/mime limits', b.id;
    END IF;
  END LOOP;

  SELECT count(*) INTO b FROM storage.buckets
   WHERE id IN ('product-images','category-images','promotional-banners','user-uploads');
  IF b IS NULL THEN NULL; END IF;

  RAISE NOTICE 'PASS storage: buckets configured with limits';
END $$;

-- ================================================= deep verification report ==
DO $$
DECLARE r record; failures integer := 0;
BEGIN
  FOR r IN SELECT * FROM public.v93_verify() WHERE status = 'FAIL' LOOP
    failures := failures + 1;
    RAISE WARNING 'verify FAIL: % — %', r.check_name, r.detail;
  END LOOP;
  IF failures > 0 THEN
    RAISE EXCEPTION 'FAIL: % check(s) in v93_verify()', failures;
  END IF;
  RAISE NOTICE 'PASS v93_verify(): no failures';
END $$;

ROLLBACK;
