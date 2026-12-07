-- Strict single-account admin lock for MSFTA SHOP

-- Ensure the intended super admin email is registered in the admin allow-list.
INSERT INTO public.super_admins (kind, identifier, note)
VALUES ('email', 'msftashop@gmail.com', 'Only allowed admin account')
ON CONFLICT (identifier) DO UPDATE SET
  kind = EXCLUDED.kind,
  note = EXCLUDED.note;

-- Super admin check: only allow the configured email/user_id after email ownership is verified.
CREATE OR REPLACE FUNCTION public.is_super_admin(_uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM auth.users u
    JOIN public.super_admins sa
      ON (sa.kind = 'email' AND lower(trim(u.email)) = lower(trim(sa.identifier)))
      OR (sa.kind = 'user_id' AND sa.identifier = u.id::text)
    WHERE u.id = _uid
      AND u.email_confirmed_at IS NOT NULL
  );
$$;

GRANT EXECUTE ON FUNCTION public.is_super_admin(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_super_admin(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role public.app_role)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles
    WHERE user_id = _user_id
      AND role = _role
  );
$$;

GRANT EXECUTE ON FUNCTION public.has_role(uuid, public.app_role) TO authenticated;
GRANT EXECUTE ON FUNCTION public.has_role(uuid, public.app_role) TO service_role;

CREATE OR REPLACE FUNCTION public.ai_permission_allowed(_key text, _uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT CASE
    WHEN public.is_super_admin(_uid) THEN true
    ELSE COALESCE((SELECT enabled FROM public.ai_permissions WHERE key = _key), false)
  END;
$$;

GRANT EXECUTE ON FUNCTION public.ai_permission_allowed(text, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.ai_permission_allowed(text, uuid) TO service_role;

-- New signups never become admin because they are the first user; only the allow-listed email can receive admin role.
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
  assigned_role public.app_role := 'viewer';
  is_sa boolean := false;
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
    VALUES (referrer_uuid, '🎉 নতুন Referral!',
      'আপনার referral link দিয়ে একজন নতুন user join করেছেন।', 'referral');
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.super_admins
    WHERE (kind = 'email' AND lower(trim(identifier)) = lower(trim(NEW.email)))
       OR (kind = 'user_id' AND identifier = NEW.id::text)
  ) INTO is_sa;

  IF is_sa THEN
    assigned_role := 'admin';
  END IF;

  INSERT INTO public.user_roles (user_id, role)
  VALUES (NEW.id, assigned_role)
  ON CONFLICT (user_id, role) DO NOTHING;

  RETURN NEW;
END;
$$;

-- Remove old elevated roles from every non-super-admin account.
DELETE FROM public.user_roles ur
USING auth.users u
WHERE ur.user_id = u.id
  AND ur.role IN ('admin', 'moderator')
  AND NOT public.is_super_admin(u.id);

-- Ensure the verified super-admin account, if it already exists, has the admin role marker.
INSERT INTO public.user_roles (user_id, role)
SELECT u.id, 'admin'::public.app_role
FROM auth.users u
WHERE public.is_super_admin(u.id)
ON CONFLICT (user_id, role) DO NOTHING;

-- Lock role management to super admin only.
DROP POLICY IF EXISTS "Users read own roles" ON public.user_roles;
CREATE POLICY "Users read own roles"
  ON public.user_roles FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "Admins manage roles" ON public.user_roles;
CREATE POLICY "Super admin manages roles"
  ON public.user_roles FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

-- Hide the allow-list from normal users.
DROP POLICY IF EXISTS "authenticated can read super_admins" ON public.super_admins;
CREATE POLICY "Super admin reads super_admins"
  ON public.super_admins FOR SELECT TO authenticated
  USING (public.is_super_admin(auth.uid()));

-- Admin-only profile visibility for the users section.
DROP POLICY IF EXISTS "Super admin read all profiles" ON public.profiles;
CREATE POLICY "Super admin read all profiles"
  ON public.profiles FOR SELECT TO authenticated
  USING (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "Super admin update profiles" ON public.profiles;
CREATE POLICY "Super admin update profiles"
  ON public.profiles FOR UPDATE TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

-- Admin catalog writes: public can still read shop catalog, only super admin can change it.
DROP POLICY IF EXISTS "Staff write categories" ON public.categories;
CREATE POLICY "Super admin writes categories" ON public.categories FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "Staff write products" ON public.products;
CREATE POLICY "Super admin writes products" ON public.products FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "Staff write offers" ON public.offers;
CREATE POLICY "Super admin writes offers" ON public.offers FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

-- Admin settings and AI permissions are super-admin only.
DROP POLICY IF EXISTS "Anyone read admin_settings" ON public.admin_settings;
CREATE POLICY "Super admin reads admin_settings" ON public.admin_settings FOR SELECT TO authenticated
  USING (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "Staff write admin_settings" ON public.admin_settings;
CREATE POLICY "Super admin writes admin_settings" ON public.admin_settings FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "authenticated read permissions" ON public.ai_permissions;
CREATE POLICY "Super admin reads permissions" ON public.ai_permissions FOR SELECT TO authenticated
  USING (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "admin manage permissions" ON public.ai_permissions;
CREATE POLICY "Super admin manages permissions" ON public.ai_permissions FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "admin read audit" ON public.ai_permission_audit;
CREATE POLICY "Super admin reads audit" ON public.ai_permission_audit FOR SELECT TO authenticated
  USING (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "authenticated insert audit" ON public.ai_permission_audit;
CREATE POLICY "Super admin inserts audit" ON public.ai_permission_audit FOR INSERT TO authenticated
  WITH CHECK (public.is_super_admin(auth.uid()) AND auth.uid() = actor_id);

-- Activity and shard management are super-admin only.
DROP POLICY IF EXISTS "Staff read activity" ON public.activity_log;
CREATE POLICY "Super admin reads activity" ON public.activity_log FOR SELECT TO authenticated
  USING (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "Authenticated write activity" ON public.activity_log;
CREATE POLICY "Super admin writes activity" ON public.activity_log FOR INSERT TO authenticated
  WITH CHECK (public.is_super_admin(auth.uid()) AND auth.uid() = user_id);

DROP POLICY IF EXISTS "Admins manage shards" ON public.db_shards;
CREATE POLICY "Super admin manages shards" ON public.db_shards FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "Staff view routing" ON public.shard_routing;
CREATE POLICY "Super admin views routing" ON public.shard_routing FOR SELECT TO authenticated
  USING (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "Admins manage routing" ON public.shard_routing;
CREATE POLICY "Super admin manages routing" ON public.shard_routing FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

-- Admin can view/manage all orders; customers keep their own order policies.
DROP POLICY IF EXISTS "Super admin reads all orders" ON public.orders;
CREATE POLICY "Super admin reads all orders" ON public.orders FOR SELECT TO authenticated
  USING (public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "Super admin updates orders" ON public.orders;
CREATE POLICY "Super admin updates orders" ON public.orders FOR UPDATE TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));

-- Site settings remain readable by the shop, but only super admin can change them.
DROP POLICY IF EXISTS "Super admin writes app settings" ON public.app_settings;
CREATE POLICY "Super admin writes app settings" ON public.app_settings FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid()))
  WITH CHECK (public.is_super_admin(auth.uid()));