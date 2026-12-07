-- =========================================================
-- Schema reconciliation: remove all hardcoded email checks
-- Replaces `OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'`
-- with a DB-only check against admin_access + super_admins tables.
-- =========================================================

-- Helper: returns TRUE when the caller is an allow-listed admin or super admin.
CREATE OR REPLACE FUNCTION public.is_admin(_uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = _uid)
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(
        (SELECT u.email FROM auth.users u WHERE u.id = _uid), ''
      ))
    )
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = _uid::text
    )
$$;

REVOKE EXECUTE ON FUNCTION public.is_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_admin(uuid) TO authenticated, service_role;

-- =========================================================
-- Seed super_admins: ensure at least the primary admin is
-- reachable by user_id (not just email) so a missing auth.users
-- row for the email-based entry does not cause a lockout.
-- =========================================================
INSERT INTO public.super_admins (identifier, kind, note)
  SELECT id::text, 'user_id', 'Seeded from a3 migration — primary admin by user_id'
  FROM auth.users
  WHERE lower(email) = lower(coalesce(current_setting('app.seed_admin_email', true), 'msftashop@gmail.com'))
  ON CONFLICT DO NOTHING;

INSERT INTO public.super_admins (identifier, kind, note)
  VALUES ('msftashop@gmail.com', 'email', 'Seeded from a3 migration — primary admin by email')
  ON CONFLICT DO NOTHING;

-- =========================================================
-- user_roles
-- =========================================================
DROP POLICY IF EXISTS "Single admin manages roles" ON public.user_roles;
DROP POLICY IF EXISTS "Allow-listed admin manages roles" ON public.user_roles;
DROP POLICY IF EXISTS "Super admin manages roles" ON public.user_roles;
DROP POLICY IF EXISTS "Admins manage roles" ON public.user_roles;

DROP POLICY IF EXISTS "Users read own roles" ON public.user_roles;
CREATE POLICY "Users read own roles"
  ON public.user_roles FOR SELECT TO authenticated
  USING (
    auth.uid() = user_id
    OR EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

CREATE POLICY "Admin manages roles"
  ON public.user_roles FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- super_admins
-- =========================================================
DROP POLICY IF EXISTS "Single admin reads super_admins" ON public.super_admins;
DROP POLICY IF EXISTS "Allow-listed admin reads super_admins" ON public.super_admins;
DROP POLICY IF EXISTS "Super admin reads super_admins" ON public.super_admins;
DROP POLICY IF EXISTS "authenticated can read super_admins" ON public.super_admins;

CREATE POLICY "Admin reads super_admins"
  ON public.super_admins FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- profiles
-- =========================================================
DROP POLICY IF EXISTS "Single admin reads all profiles" ON public.profiles;
DROP POLICY IF EXISTS "Allow-listed admin reads all profiles" ON public.profiles;
DROP POLICY IF EXISTS "Super admin read all profiles" ON public.profiles;
CREATE POLICY "Admin reads all profiles"
  ON public.profiles FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Single admin updates all profiles" ON public.profiles;
DROP POLICY IF EXISTS "Allow-listed admin updates all profiles" ON public.profiles;
DROP POLICY IF EXISTS "Super admin update profiles" ON public.profiles;
CREATE POLICY "Admin updates all profiles"
  ON public.profiles FOR UPDATE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- categories
-- =========================================================
DROP POLICY IF EXISTS "Single admin writes categories" ON public.categories;
DROP POLICY IF EXISTS "Allow-listed admin writes categories" ON public.categories;
DROP POLICY IF EXISTS "Super admin writes categories" ON public.categories;
CREATE POLICY "Admin writes categories" ON public.categories FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- products
-- =========================================================
DROP POLICY IF EXISTS "Single admin writes products" ON public.products;
DROP POLICY IF EXISTS "Allow-listed admin writes products" ON public.products;
DROP POLICY IF EXISTS "Super admin writes products" ON public.products;
CREATE POLICY "Admin writes products" ON public.products FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- offers
-- =========================================================
DROP POLICY IF EXISTS "Single admin writes offers" ON public.offers;
DROP POLICY IF EXISTS "Allow-listed admin writes offers" ON public.offers;
DROP POLICY IF EXISTS "Super admin writes offers" ON public.offers;
CREATE POLICY "Admin writes offers" ON public.offers FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- admin_settings
-- =========================================================
DROP POLICY IF EXISTS "Single admin reads admin_settings" ON public.admin_settings;
DROP POLICY IF EXISTS "Allow-listed admin reads admin_settings" ON public.admin_settings;
DROP POLICY IF EXISTS "Super admin reads admin_settings" ON public.admin_settings;
DROP POLICY IF EXISTS "Anyone read admin_settings" ON public.admin_settings;
CREATE POLICY "Admin reads admin_settings" ON public.admin_settings FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Single admin writes admin_settings" ON public.admin_settings;
DROP POLICY IF EXISTS "Allow-listed admin writes admin_settings" ON public.admin_settings;
DROP POLICY IF EXISTS "Super admin writes admin_settings" ON public.admin_settings;
DROP POLICY IF EXISTS "Staff write admin_settings" ON public.admin_settings;
CREATE POLICY "Admin writes admin_settings" ON public.admin_settings FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- ai_permissions
-- =========================================================
DROP POLICY IF EXISTS "Single admin reads permissions" ON public.ai_permissions;
DROP POLICY IF EXISTS "Allow-listed admin reads permissions" ON public.ai_permissions;
DROP POLICY IF EXISTS "Super admin reads permissions" ON public.ai_permissions;
DROP POLICY IF EXISTS "authenticated read permissions" ON public.ai_permissions;
CREATE POLICY "Admin reads permissions" ON public.ai_permissions FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Single admin manages permissions" ON public.ai_permissions;
DROP POLICY IF EXISTS "Allow-listed admin manages permissions" ON public.ai_permissions;
DROP POLICY IF EXISTS "Super admin manages permissions" ON public.ai_permissions;
DROP POLICY IF EXISTS "admin manage permissions" ON public.ai_permissions;
CREATE POLICY "Admin manages permissions" ON public.ai_permissions FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- ai_permission_audit
-- =========================================================
DROP POLICY IF EXISTS "Single admin reads audit" ON public.ai_permission_audit;
DROP POLICY IF EXISTS "Allow-listed admin reads audit" ON public.ai_permission_audit;
DROP POLICY IF EXISTS "Super admin reads audit" ON public.ai_permission_audit;
DROP POLICY IF EXISTS "admin read audit" ON public.ai_permission_audit;
CREATE POLICY "Admin reads audit" ON public.ai_permission_audit FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Single admin inserts audit" ON public.ai_permission_audit;
DROP POLICY IF EXISTS "Allow-listed admin inserts audit" ON public.ai_permission_audit;
DROP POLICY IF EXISTS "Super admin inserts audit" ON public.ai_permission_audit;
DROP POLICY IF EXISTS "authenticated insert audit" ON public.ai_permission_audit;
CREATE POLICY "Admin inserts audit" ON public.ai_permission_audit FOR INSERT TO authenticated
  WITH CHECK (
    (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
     OR EXISTS (
       SELECT 1 FROM public.super_admins sa
       WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
     ))
    AND auth.uid() = actor_id
  );

-- =========================================================
-- activity_log
-- =========================================================
DROP POLICY IF EXISTS "Single admin reads activity" ON public.activity_log;
DROP POLICY IF EXISTS "Allow-listed admin reads activity" ON public.activity_log;
DROP POLICY IF EXISTS "Super admin reads activity" ON public.activity_log;
DROP POLICY IF EXISTS "Staff read activity" ON public.activity_log;
CREATE POLICY "Admin reads activity" ON public.activity_log FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Single admin writes activity" ON public.activity_log;
DROP POLICY IF EXISTS "Allow-listed admin writes activity" ON public.activity_log;
DROP POLICY IF EXISTS "Super admin writes activity" ON public.activity_log;
DROP POLICY IF EXISTS "Authenticated write activity" ON public.activity_log;
CREATE POLICY "Admin writes activity" ON public.activity_log FOR INSERT TO authenticated
  WITH CHECK (
    (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
     OR EXISTS (
       SELECT 1 FROM public.super_admins sa
       WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
     ))
    AND auth.uid() = user_id
  );

-- =========================================================
-- db_shards
-- =========================================================
DROP POLICY IF EXISTS "Single admin manages shards" ON public.db_shards;
DROP POLICY IF EXISTS "Allow-listed admin manages shards" ON public.db_shards;
DROP POLICY IF EXISTS "Super admin manages shards" ON public.db_shards;
DROP POLICY IF EXISTS "Admins manage shards" ON public.db_shards;
CREATE POLICY "Admin manages shards" ON public.db_shards FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- shard_routing
-- =========================================================
DROP POLICY IF EXISTS "Single admin views routing" ON public.shard_routing;
DROP POLICY IF EXISTS "Allow-listed admin views routing" ON public.shard_routing;
DROP POLICY IF EXISTS "Super admin views routing" ON public.shard_routing;
DROP POLICY IF EXISTS "Staff view routing" ON public.shard_routing;
CREATE POLICY "Admin views routing" ON public.shard_routing FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Single admin manages routing" ON public.shard_routing;
DROP POLICY IF EXISTS "Allow-listed admin manages routing" ON public.shard_routing;
DROP POLICY IF EXISTS "Super admin manages routing" ON public.shard_routing;
DROP POLICY IF EXISTS "Admins manage routing" ON public.shard_routing;
CREATE POLICY "Admin manages routing" ON public.shard_routing FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- orders
-- =========================================================
DROP POLICY IF EXISTS "Single admin reads all orders" ON public.orders;
DROP POLICY IF EXISTS "Allow-listed admin reads all orders" ON public.orders;
DROP POLICY IF EXISTS "Super admin reads all orders" ON public.orders;
CREATE POLICY "Admin reads all orders" ON public.orders FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Single admin updates orders" ON public.orders;
DROP POLICY IF EXISTS "Allow-listed admin updates orders" ON public.orders;
DROP POLICY IF EXISTS "Super admin updates orders" ON public.orders;
CREATE POLICY "Admin updates all orders" ON public.orders FOR UPDATE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Admin deletes orders" ON public.orders;
CREATE POLICY "Admin deletes orders" ON public.orders FOR DELETE TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Admin inserts orders" ON public.orders;
CREATE POLICY "Admin inserts orders" ON public.orders FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- app_settings
-- =========================================================
DROP POLICY IF EXISTS "Single admin writes app settings" ON public.app_settings;
DROP POLICY IF EXISTS "Allow-listed admin writes app settings" ON public.app_settings;
DROP POLICY IF EXISTS "Super admin writes app settings" ON public.app_settings;
CREATE POLICY "Admin writes app settings" ON public.app_settings FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- app_config
-- =========================================================
DROP POLICY IF EXISTS "Single admin manages app config" ON public.app_config;
CREATE POLICY "Admin manages app config" ON public.app_config FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- payment_gateways
-- =========================================================
DROP POLICY IF EXISTS "Admins read payment gateways" ON public.payment_gateways;
CREATE POLICY "Admin reads payment gateways" ON public.payment_gateways FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Admins manage payment gateways" ON public.payment_gateways;
CREATE POLICY "Admin manages payment gateways" ON public.payment_gateways FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- redeem_codes
-- =========================================================
DROP POLICY IF EXISTS "Admins read redeem_codes" ON public.redeem_codes;
CREATE POLICY "Admin reads redeem_codes" ON public.redeem_codes FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Admins manage redeem_codes" ON public.redeem_codes;
CREATE POLICY "Admin manages redeem_codes" ON public.redeem_codes FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- social_links
-- =========================================================
DROP POLICY IF EXISTS "Admins read social_links" ON public.social_links;
CREATE POLICY "Admin reads social_links" ON public.social_links FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Admins manage social_links" ON public.social_links;
CREATE POLICY "Admin manages social_links" ON public.social_links FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- support_links
-- =========================================================
DROP POLICY IF EXISTS "Admins read support_links" ON public.support_links;
CREATE POLICY "Admin reads support_links" ON public.support_links FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Admins manage support_links" ON public.support_links;
CREATE POLICY "Admin manages support_links" ON public.support_links FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- offer_types
-- =========================================================
DROP POLICY IF EXISTS "Admins read offer_types" ON public.offer_types;
CREATE POLICY "Admin reads offer_types" ON public.offer_types FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

DROP POLICY IF EXISTS "Admins manage offer_types" ON public.offer_types;
CREATE POLICY "Admin manages offer_types" ON public.offer_types FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR EXISTS (
      SELECT 1 FROM public.super_admins sa
      WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
    )
  );

-- =========================================================
-- digital_codes
-- =========================================================
-- Guard: only alter policies if the table exists (it is created by an
-- earlier migration, but this prevents a hard failure if the DB is
-- in a partially-migrated state).
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' AND table_name = 'digital_codes') THEN
    DROP POLICY IF EXISTS "admin reads digital codes" ON public.digital_codes;
    CREATE POLICY "Admin reads digital codes" ON public.digital_codes FOR SELECT TO authenticated
      USING (
        EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
        OR EXISTS (
          SELECT 1 FROM public.super_admins sa
          WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
        )
      );

    DROP POLICY IF EXISTS "admin inserts digital codes" ON public.digital_codes;
    CREATE POLICY "Admin inserts digital codes" ON public.digital_codes FOR INSERT TO authenticated
      WITH CHECK (
        EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
        OR EXISTS (
          SELECT 1 FROM public.super_admins sa
          WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
        )
      );

    DROP POLICY IF EXISTS "admin updates digital codes" ON public.digital_codes;
    CREATE POLICY "Admin updates digital codes" ON public.digital_codes FOR UPDATE TO authenticated
      USING (
        EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
        OR EXISTS (
          SELECT 1 FROM public.super_admins sa
          WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
        )
      )
      WITH CHECK (
        EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
        OR EXISTS (
          SELECT 1 FROM public.super_admins sa
          WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
        )
      );

    DROP POLICY IF EXISTS "admin deletes digital codes" ON public.digital_codes;
    CREATE POLICY "Admin deletes digital codes" ON public.digital_codes FOR DELETE TO authenticated
      USING (
        EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
        OR EXISTS (
          SELECT 1 FROM public.super_admins sa
          WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', ''))
        )
      );
  END IF;
END
$$;
