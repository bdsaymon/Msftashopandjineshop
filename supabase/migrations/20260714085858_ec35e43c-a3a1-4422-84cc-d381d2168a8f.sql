-- Remove direct browser access to security-definer helper functions.
-- The app and policies now use the signed-in email for the single-admin gate;
-- backend/internal triggers can still use the helpers safely.

-- Safety trigger: only the configured super-admin account may ever receive elevated roles.
CREATE OR REPLACE FUNCTION public.prevent_non_super_admin_elevated_role()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.role IN ('admin'::public.app_role, 'moderator'::public.app_role)
     AND NOT public.is_super_admin(NEW.user_id) THEN
    RAISE EXCEPTION 'Only the configured super-admin account can receive admin access';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_user_roles_single_admin_guard ON public.user_roles;
CREATE TRIGGER trg_user_roles_single_admin_guard
BEFORE INSERT OR UPDATE OF user_id, role ON public.user_roles
FOR EACH ROW EXECUTE FUNCTION public.prevent_non_super_admin_elevated_role();

-- Remove old elevated roles from every non-super-admin account again after installing the guard.
DELETE FROM public.user_roles ur
USING auth.users u
WHERE ur.user_id = u.id
  AND ur.role IN ('admin', 'moderator')
  AND NOT public.is_super_admin(u.id);

INSERT INTO public.user_roles (user_id, role)
SELECT u.id, 'admin'::public.app_role
FROM auth.users u
WHERE public.is_super_admin(u.id)
ON CONFLICT (user_id, role) DO NOTHING;

-- Policies use the signed-in account email as the single admin gate.
-- This keeps admin/user sections separated without exposing helper functions as RPCs.
DROP POLICY IF EXISTS "Users read own roles" ON public.user_roles;
CREATE POLICY "Users read own roles"
  ON public.user_roles FOR SELECT TO authenticated
  USING (
    auth.uid() = user_id
    OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
  );

DROP POLICY IF EXISTS "Admins manage roles" ON public.user_roles;
DROP POLICY IF EXISTS "Super admin manages roles" ON public.user_roles;
CREATE POLICY "Single admin manages roles"
  ON public.user_roles FOR ALL TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin reads super_admins" ON public.super_admins;
DROP POLICY IF EXISTS "authenticated can read super_admins" ON public.super_admins;
CREATE POLICY "Single admin reads super_admins"
  ON public.super_admins FOR SELECT TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin read all profiles" ON public.profiles;
CREATE POLICY "Single admin reads all profiles"
  ON public.profiles FOR SELECT TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin update profiles" ON public.profiles;
CREATE POLICY "Single admin updates all profiles"
  ON public.profiles FOR UPDATE TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin writes categories" ON public.categories;
CREATE POLICY "Single admin writes categories" ON public.categories FOR ALL TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin writes products" ON public.products;
CREATE POLICY "Single admin writes products" ON public.products FOR ALL TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin writes offers" ON public.offers;
CREATE POLICY "Single admin writes offers" ON public.offers FOR ALL TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin reads admin_settings" ON public.admin_settings;
DROP POLICY IF EXISTS "Anyone read admin_settings" ON public.admin_settings;
CREATE POLICY "Single admin reads admin_settings" ON public.admin_settings FOR SELECT TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin writes admin_settings" ON public.admin_settings;
DROP POLICY IF EXISTS "Staff write admin_settings" ON public.admin_settings;
CREATE POLICY "Single admin writes admin_settings" ON public.admin_settings FOR ALL TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin reads permissions" ON public.ai_permissions;
DROP POLICY IF EXISTS "authenticated read permissions" ON public.ai_permissions;
CREATE POLICY "Single admin reads permissions" ON public.ai_permissions FOR SELECT TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin manages permissions" ON public.ai_permissions;
DROP POLICY IF EXISTS "admin manage permissions" ON public.ai_permissions;
CREATE POLICY "Single admin manages permissions" ON public.ai_permissions FOR ALL TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin reads audit" ON public.ai_permission_audit;
DROP POLICY IF EXISTS "admin read audit" ON public.ai_permission_audit;
CREATE POLICY "Single admin reads audit" ON public.ai_permission_audit FOR SELECT TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin inserts audit" ON public.ai_permission_audit;
DROP POLICY IF EXISTS "authenticated insert audit" ON public.ai_permission_audit;
CREATE POLICY "Single admin inserts audit" ON public.ai_permission_audit FOR INSERT TO authenticated
  WITH CHECK (
    lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
    AND auth.uid() = actor_id
  );

DROP POLICY IF EXISTS "Super admin reads activity" ON public.activity_log;
DROP POLICY IF EXISTS "Staff read activity" ON public.activity_log;
CREATE POLICY "Single admin reads activity" ON public.activity_log FOR SELECT TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin writes activity" ON public.activity_log;
DROP POLICY IF EXISTS "Authenticated write activity" ON public.activity_log;
CREATE POLICY "Single admin writes activity" ON public.activity_log FOR INSERT TO authenticated
  WITH CHECK (
    lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
    AND auth.uid() = user_id
  );

DROP POLICY IF EXISTS "Super admin manages shards" ON public.db_shards;
DROP POLICY IF EXISTS "Admins manage shards" ON public.db_shards;
CREATE POLICY "Single admin manages shards" ON public.db_shards FOR ALL TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin views routing" ON public.shard_routing;
DROP POLICY IF EXISTS "Staff view routing" ON public.shard_routing;
CREATE POLICY "Single admin views routing" ON public.shard_routing FOR SELECT TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin manages routing" ON public.shard_routing;
DROP POLICY IF EXISTS "Admins manage routing" ON public.shard_routing;
CREATE POLICY "Single admin manages routing" ON public.shard_routing FOR ALL TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin reads all orders" ON public.orders;
CREATE POLICY "Single admin reads all orders" ON public.orders FOR SELECT TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin updates orders" ON public.orders;
CREATE POLICY "Single admin updates orders" ON public.orders FOR UPDATE TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

DROP POLICY IF EXISTS "Super admin writes app settings" ON public.app_settings;
CREATE POLICY "Single admin writes app settings" ON public.app_settings FOR ALL TO authenticated
  USING (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com')
  WITH CHECK (lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com');

-- Keep helper functions for internal/server usage only.
REVOKE EXECUTE ON FUNCTION public.has_role(uuid, public.app_role) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.is_super_admin(uuid) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.ai_permission_allowed(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.has_role(uuid, public.app_role) TO service_role;
GRANT EXECUTE ON FUNCTION public.is_super_admin(uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.ai_permission_allowed(text, uuid) TO service_role;