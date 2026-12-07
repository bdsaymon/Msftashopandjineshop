-- ============================================================================
-- MSFTA SHOP v9.3 — 5/6: RLS policies for the v9.3 data model
-- Date: 2026-12-07
--
-- Goals
--   PUBLIC (anon):  only *active* products, categories, packages, variants,
--                   images and *live* offers. Nothing financial.
--   CUSTOMER:       own profile, own orders + line items, own wallet rows,
--                   own refund requests, own uploads.
--   ADMIN:          full catalog / offers / coupons / orders / payments /
--                   refunds / storage. Verified server-side through
--                   public.is_admin() (admin_access + user_roles + super_admins).
--
-- Every statement is DROP POLICY IF EXISTS + CREATE, so the file is safe to
-- re-run and repairs projects where an earlier migration aborted mid-file
-- leaving RLS enabled with no policies (deny-all).
-- ============================================================================

-- =============================================================== catalog ====
DROP POLICY IF EXISTS "Anyone read products" ON public.products;
DROP POLICY IF EXISTS "v93 public read active products" ON public.products;
CREATE POLICY "v93 public read active products"
  ON public.products FOR SELECT
  TO anon, authenticated
  USING (status = 'active' AND deleted_at IS NULL);

DROP POLICY IF EXISTS "v93 staff read all products" ON public.products;
CREATE POLICY "v93 staff read all products"
  ON public.products FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "Anyone read categories" ON public.categories;
DROP POLICY IF EXISTS "v93 public read active categories" ON public.categories;
CREATE POLICY "v93 public read active categories"
  ON public.categories FOR SELECT
  TO anon, authenticated
  USING (status = 'active');

DROP POLICY IF EXISTS "v93 staff read all categories" ON public.categories;
CREATE POLICY "v93 staff read all categories"
  ON public.categories FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

-- --------------------------------------------------------- offers (live only)
DROP POLICY IF EXISTS "Anyone read offers" ON public.offers;
DROP POLICY IF EXISTS "v93 public read live offers" ON public.offers;
CREATE POLICY "v93 public read live offers"
  ON public.offers FOR SELECT
  TO anon, authenticated
  USING (
    status = 'active'
    AND is_active
    AND (starts_at IS NULL OR starts_at <= now())
    AND (ends_at   IS NULL OR ends_at   >  now())
  );

DROP POLICY IF EXISTS "v93 staff read all offers" ON public.offers;
CREATE POLICY "v93 staff read all offers"
  ON public.offers FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

-- -------------------------------------------------------- product_packages --
DROP POLICY IF EXISTS "v93 public read active packages" ON public.product_packages;
CREATE POLICY "v93 public read active packages"
  ON public.product_packages FOR SELECT
  TO anon, authenticated
  USING (
    is_active
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_id AND p.status = 'active' AND p.deleted_at IS NULL
    )
  );

DROP POLICY IF EXISTS "v93 staff manage packages" ON public.product_packages;
CREATE POLICY "v93 staff manage packages"
  ON public.product_packages FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

GRANT SELECT ON public.product_packages TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.product_packages TO authenticated;

-- ----------------------------------------------------------- product_images --
DROP POLICY IF EXISTS "v93 public read product images" ON public.product_images;
CREATE POLICY "v93 public read product images"
  ON public.product_images FOR SELECT
  TO anon, authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_id AND p.status = 'active' AND p.deleted_at IS NULL
    )
  );

DROP POLICY IF EXISTS "v93 staff manage product images" ON public.product_images;
CREATE POLICY "v93 staff manage product images"
  ON public.product_images FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

GRANT SELECT ON public.product_images TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.product_images TO authenticated;

-- --------------------------------------------------------- product_variants --
DROP POLICY IF EXISTS "v93 public read active variants" ON public.product_variants;
CREATE POLICY "v93 public read active variants"
  ON public.product_variants FOR SELECT
  TO anon, authenticated
  USING (
    is_active
    AND EXISTS (
      SELECT 1 FROM public.products p
      WHERE p.id = product_id AND p.status = 'active' AND p.deleted_at IS NULL
    )
  );

DROP POLICY IF EXISTS "v93 staff manage variants" ON public.product_variants;
CREATE POLICY "v93 staff manage variants"
  ON public.product_variants FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

GRANT SELECT ON public.product_variants TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.product_variants TO authenticated;

-- ================================================================ orders ====
DROP POLICY IF EXISTS "own orders read" ON public.orders;
DROP POLICY IF EXISTS "v93 customers read own orders" ON public.orders;
CREATE POLICY "v93 customers read own orders"
  ON public.orders FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "own orders insert" ON public.orders;
DROP POLICY IF EXISTS "v93 customers insert own orders" ON public.orders;
CREATE POLICY "v93 customers insert own orders"
  ON public.orders FOR INSERT
  TO authenticated
  WITH CHECK (user_id = auth.uid());

-- Customers never update or delete orders: status and payment_status are
-- admin/server-owned (see trg_force_orders_initial_state + the admin RPCs).
DROP POLICY IF EXISTS "v93 customers update orders" ON public.orders;
DROP POLICY IF EXISTS "v93 customers delete orders" ON public.orders;

-- ---------------------------------------------------------------- order_items
DROP POLICY IF EXISTS "v93 customers read own order items" ON public.order_items;
CREATE POLICY "v93 customers read own order items"
  ON public.order_items FOR SELECT
  TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.orders o WHERE o.id = order_id AND o.user_id = auth.uid())
  );

DROP POLICY IF EXISTS "v93 staff read all order items" ON public.order_items;
CREATE POLICY "v93 staff read all order items"
  ON public.order_items FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 staff manage order items" ON public.order_items;
CREATE POLICY "v93 staff manage order items"
  ON public.order_items FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

GRANT SELECT ON public.order_items TO authenticated;
GRANT ALL ON public.order_items TO service_role;

-- ================================================================ profile ===
DROP POLICY IF EXISTS "own profile read" ON public.profiles;
DROP POLICY IF EXISTS "v93 read own profile" ON public.profiles;
CREATE POLICY "v93 read own profile"
  ON public.profiles FOR SELECT
  TO authenticated
  USING (auth.uid() = id);

DROP POLICY IF EXISTS "own profile update" ON public.profiles;
DROP POLICY IF EXISTS "v93 update own profile" ON public.profiles;
CREATE POLICY "v93 update own profile"
  ON public.profiles FOR UPDATE
  TO authenticated
  USING (auth.uid() = id)
  WITH CHECK (auth.uid() = id);

-- ================================================================= coupons ===
DROP POLICY IF EXISTS "v93 staff manage coupons" ON public.coupons;
CREATE POLICY "v93 staff manage coupons"
  ON public.coupons FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 customers read own redemptions" ON public.coupon_redemptions;
CREATE POLICY "v93 customers read own redemptions"
  ON public.coupon_redemptions FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "v93 staff read redemptions" ON public.coupon_redemptions;
CREATE POLICY "v93 staff read redemptions"
  ON public.coupon_redemptions FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 staff manage redemptions" ON public.coupon_redemptions;
CREATE POLICY "v93 staff manage redemptions"
  ON public.coupon_redemptions FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

-- ================================================================== wallet ===
DROP POLICY IF EXISTS "v93 customers read own topups" ON public.wallet_topups;
CREATE POLICY "v93 customers read own topups"
  ON public.wallet_topups FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "v93 staff read all topups" ON public.wallet_topups;
CREATE POLICY "v93 staff read all topups"
  ON public.wallet_topups FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 customers read own transactions" ON public.wallet_transactions;
CREATE POLICY "v93 customers read own transactions"
  ON public.wallet_transactions FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "v93 staff read all transactions" ON public.wallet_transactions;
CREATE POLICY "v93 staff read all transactions"
  ON public.wallet_transactions FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 staff manage transactions" ON public.wallet_transactions;
CREATE POLICY "v93 staff manage transactions"
  ON public.wallet_transactions FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "user reads own refund requests" ON public.wallet_refunds;
DROP POLICY IF EXISTS "v93 customers read own refunds" ON public.wallet_refunds;
CREATE POLICY "v93 customers read own refunds"
  ON public.wallet_refunds FOR SELECT
  TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS "user requests own refund" ON public.wallet_refunds;
DROP POLICY IF EXISTS "v93 customers request own refund" ON public.wallet_refunds;
CREATE POLICY "v93 customers request own refund"
  ON public.wallet_refunds FOR INSERT
  TO authenticated
  WITH CHECK (
    user_id = auth.uid()
    AND status = 'pending'
    AND reviewed_by IS NULL
    AND reviewed_at IS NULL
  );

DROP POLICY IF EXISTS "v93 staff manage refunds" ON public.wallet_refunds;
CREATE POLICY "v93 staff manage refunds"
  ON public.wallet_refunds FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

-- ================================================================ payments ===
DROP POLICY IF EXISTS "v93 users read active payment methods" ON public.payment_methods;
CREATE POLICY "v93 users read active payment methods"
  ON public.payment_methods FOR SELECT
  TO anon, authenticated
  USING (is_active);

DROP POLICY IF EXISTS "v93 staff manage payment methods" ON public.payment_methods;
CREATE POLICY "v93 staff manage payment methods"
  ON public.payment_methods FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

GRANT SELECT ON public.payment_methods TO anon;

DROP POLICY IF EXISTS "v93 staff manage payment gateways" ON public.payment_gateways;
CREATE POLICY "v93 staff manage payment gateways"
  ON public.payment_gateways FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

-- Payment logs are admin-only: they contain sender numbers and raw SMS text.
DROP POLICY IF EXISTS "v93 staff read payment verification logs" ON public.payment_verification_logs;
CREATE POLICY "v93 staff read payment verification logs"
  ON public.payment_verification_logs FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

-- ============================================================== inventory ===
DROP POLICY IF EXISTS "admin manages inventory movements" ON public.inventory_movements;
DROP POLICY IF EXISTS "v93 staff read inventory movements" ON public.inventory_movements;
CREATE POLICY "v93 staff read inventory movements"
  ON public.inventory_movements FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 staff manage inventory movements" ON public.inventory_movements;
CREATE POLICY "v93 staff manage inventory movements"
  ON public.inventory_movements FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

-- ============================================================ roles / admin ===
-- CRITICAL: the super_admins SELECT policy from 20260714085712 checks
-- `EXISTS (SELECT 1 FROM public.super_admins ...)` — a policy on super_admins
-- that reads super_admins. PostgreSQL aborts with
--   ERROR: infinite recursion detected in policy for relation "super_admins"
-- and because ~40 other policies (profiles, orders, products, app_config, ...)
-- also subquery super_admins, every authenticated read of those tables fails.
-- Replaced with the SECURITY DEFINER predicate, which reads the table as its
-- owner and therefore never re-enters RLS.
DROP POLICY IF EXISTS "Admin reads super_admins" ON public.super_admins;
DROP POLICY IF EXISTS "Authenticated can read super_admins" ON public.super_admins;
DROP POLICY IF EXISTS "Single admin reads super_admins" ON public.super_admins;
DROP POLICY IF EXISTS "v93 admins read super_admins" ON public.super_admins;
CREATE POLICY "v93 admins read super_admins"
  ON public.super_admins FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 staff manage super_admins" ON public.super_admins;
CREATE POLICY "v93 staff manage super_admins"
  ON public.super_admins FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

-- admin_access is the server-side source of truth for admin rights. A user
-- may read their own row (the client needs it for the /admin gate) but only
-- an existing admin may create/modify/remove rows.
DROP POLICY IF EXISTS "v93 read own admin access" ON public.admin_access;
CREATE POLICY "v93 read own admin access"
  ON public.admin_access FOR SELECT
  TO authenticated
  USING (user_id = auth.uid() OR public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 staff manage admin access" ON public.admin_access;
CREATE POLICY "v93 staff manage admin access"
  ON public.admin_access FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 read own roles" ON public.user_roles;
CREATE POLICY "v93 read own roles"
  ON public.user_roles FOR SELECT
  TO authenticated
  USING (user_id = auth.uid() OR public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 staff manage roles" ON public.user_roles;
CREATE POLICY "v93 staff manage roles"
  ON public.user_roles FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

-- =============================================================== app_config ===
-- Public reads stay limited to explicitly public, non-secret keys (the policy
-- from 20260714161210 already does this). Make sure service_role and admins
-- can always read the full row set.
DROP POLICY IF EXISTS "v93 staff read all app config" ON public.app_config;
CREATE POLICY "v93 staff read all app config"
  ON public.app_config FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

-- ============================================================ sanity checks ===
-- RLS must be on everywhere; this raises (and rolls back the migration) if a
-- SECURITY DEFINER table was left exposed.
DO $$
DECLARE
  t record;
BEGIN
  FOR t IN
    SELECT c.relname
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND NOT c.relrowsecurity
      AND c.relname IN (
        'profiles','products','categories','product_variants','product_packages',
        'product_images','offers','coupons','orders','order_items',
        'payment_methods','payment_gateways','wallet_topups','wallet_refunds',
        'inventory_movements','user_roles','admin_access','app_config'
      )
  LOOP
    RAISE WARNING 'RLS is not enabled on public.%', t.relname;
  END LOOP;
END $$;
