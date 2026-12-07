-- Add a safe email fallback for the single admin login while keeping all other users blocked.
-- The password is still checked by auth; this only gates admin data after login.

DROP POLICY IF EXISTS "Users read own roles" ON public.user_roles;
CREATE POLICY "Users read own roles"
  ON public.user_roles FOR SELECT TO authenticated
  USING (
    auth.uid() = user_id
    OR EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
  );

DROP POLICY IF EXISTS "Allow-listed admin manages roles" ON public.user_roles;
CREATE POLICY "Single admin manages roles"
  ON public.user_roles FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
  );

DROP POLICY IF EXISTS "Allow-listed admin reads super_admins" ON public.super_admins;
CREATE POLICY "Single admin reads super_admins"
  ON public.super_admins FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin reads all profiles" ON public.profiles;
CREATE POLICY "Single admin reads all profiles"
  ON public.profiles FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin updates all profiles" ON public.profiles;
CREATE POLICY "Single admin updates all profiles"
  ON public.profiles FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin writes categories" ON public.categories;
CREATE POLICY "Single admin writes categories" ON public.categories FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin writes products" ON public.products;
CREATE POLICY "Single admin writes products" ON public.products FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin writes offers" ON public.offers;
CREATE POLICY "Single admin writes offers" ON public.offers FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin reads admin_settings" ON public.admin_settings;
CREATE POLICY "Single admin reads admin_settings" ON public.admin_settings FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin writes admin_settings" ON public.admin_settings;
CREATE POLICY "Single admin writes admin_settings" ON public.admin_settings FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin reads permissions" ON public.ai_permissions;
CREATE POLICY "Single admin reads permissions" ON public.ai_permissions FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin manages permissions" ON public.ai_permissions;
CREATE POLICY "Single admin manages permissions" ON public.ai_permissions FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin reads audit" ON public.ai_permission_audit;
CREATE POLICY "Single admin reads audit" ON public.ai_permission_audit FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin inserts audit" ON public.ai_permission_audit;
CREATE POLICY "Single admin inserts audit" ON public.ai_permission_audit FOR INSERT TO authenticated
  WITH CHECK ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com') AND auth.uid() = actor_id);

DROP POLICY IF EXISTS "Allow-listed admin reads activity" ON public.activity_log;
CREATE POLICY "Single admin reads activity" ON public.activity_log FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin writes activity" ON public.activity_log;
CREATE POLICY "Single admin writes activity" ON public.activity_log FOR INSERT TO authenticated
  WITH CHECK ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com') AND auth.uid() = user_id);

DROP POLICY IF EXISTS "Allow-listed admin manages shards" ON public.db_shards;
CREATE POLICY "Single admin manages shards" ON public.db_shards FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin views routing" ON public.shard_routing;
CREATE POLICY "Single admin views routing" ON public.shard_routing FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin manages routing" ON public.shard_routing;
CREATE POLICY "Single admin manages routing" ON public.shard_routing FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin reads all orders" ON public.orders;
CREATE POLICY "Single admin reads all orders" ON public.orders FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin updates orders" ON public.orders;
CREATE POLICY "Single admin updates orders" ON public.orders FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Allow-listed admin writes app settings" ON public.app_settings;
CREATE POLICY "Single admin writes app settings" ON public.app_settings FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()) OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');