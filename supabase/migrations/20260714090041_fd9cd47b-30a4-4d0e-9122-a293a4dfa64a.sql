-- Single-admin allow-list table. This avoids exposing security-definer helper functions as browser RPCs.
CREATE TABLE IF NOT EXISTS public.admin_access (
  user_id uuid PRIMARY KEY,
  email text NOT NULL UNIQUE,
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.admin_access TO authenticated;
GRANT ALL ON public.admin_access TO service_role;
ALTER TABLE public.admin_access ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins read own admin access" ON public.admin_access;
CREATE POLICY "Admins read own admin access"
  ON public.admin_access FOR SELECT TO authenticated
  USING (auth.uid() = user_id);

-- Add the already verified admin account to the allow-list.
INSERT INTO public.admin_access (user_id, email, note)
SELECT u.id, lower(u.email), 'Only allowed admin account'
FROM auth.users u
WHERE lower(u.email) = 'msftashop@gmail.com'
  AND u.email_confirmed_at IS NOT NULL
ON CONFLICT (user_id) DO UPDATE SET
  email = EXCLUDED.email,
  note = EXCLUDED.note;

-- Keep role marker for UI/backward compatibility only for allow-listed admin.
INSERT INTO public.user_roles (user_id, role)
SELECT aa.user_id, 'admin'::public.app_role
FROM public.admin_access aa
ON CONFLICT (user_id, role) DO NOTHING;

DELETE FROM public.user_roles ur
WHERE ur.role IN ('admin', 'moderator')
  AND NOT EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = ur.user_id);

CREATE OR REPLACE FUNCTION public.prevent_non_super_admin_elevated_role()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.role IN ('admin'::public.app_role, 'moderator'::public.app_role)
     AND NOT EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = NEW.user_id) THEN
    RAISE EXCEPTION 'Only the configured admin account can receive admin access';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.prevent_non_super_admin_elevated_role() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.prevent_non_super_admin_elevated_role() TO service_role;

-- New signups receive viewer only. Admin access is never auto-granted to arbitrary signups.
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

  INSERT INTO public.user_roles (user_id, role)
  VALUES (NEW.id, 'viewer')
  ON CONFLICT (user_id, role) DO NOTHING;

  RETURN NEW;
END;
$$;

-- Helper expression for policies is an EXISTS check against admin_access.
DROP POLICY IF EXISTS "Users read own roles" ON public.user_roles;
CREATE POLICY "Users read own roles"
  ON public.user_roles FOR SELECT TO authenticated
  USING (
    auth.uid() = user_id
    OR EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
  );

DROP POLICY IF EXISTS "Single admin manages roles" ON public.user_roles;
DROP POLICY IF EXISTS "Super admin manages roles" ON public.user_roles;
DROP POLICY IF EXISTS "Admins manage roles" ON public.user_roles;
CREATE POLICY "Allow-listed admin manages roles"
  ON public.user_roles FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin reads super_admins" ON public.super_admins;
CREATE POLICY "Allow-listed admin reads super_admins"
  ON public.super_admins FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin reads all profiles" ON public.profiles;
DROP POLICY IF EXISTS "Super admin read all profiles" ON public.profiles;
CREATE POLICY "Allow-listed admin reads all profiles"
  ON public.profiles FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin updates all profiles" ON public.profiles;
DROP POLICY IF EXISTS "Super admin update profiles" ON public.profiles;
CREATE POLICY "Allow-listed admin updates all profiles"
  ON public.profiles FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin writes categories" ON public.categories;
CREATE POLICY "Allow-listed admin writes categories" ON public.categories FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin writes products" ON public.products;
CREATE POLICY "Allow-listed admin writes products" ON public.products FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin writes offers" ON public.offers;
CREATE POLICY "Allow-listed admin writes offers" ON public.offers FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin reads admin_settings" ON public.admin_settings;
CREATE POLICY "Allow-listed admin reads admin_settings" ON public.admin_settings FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin writes admin_settings" ON public.admin_settings;
CREATE POLICY "Allow-listed admin writes admin_settings" ON public.admin_settings FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin reads permissions" ON public.ai_permissions;
CREATE POLICY "Allow-listed admin reads permissions" ON public.ai_permissions FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin manages permissions" ON public.ai_permissions;
CREATE POLICY "Allow-listed admin manages permissions" ON public.ai_permissions FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin reads audit" ON public.ai_permission_audit;
CREATE POLICY "Allow-listed admin reads audit" ON public.ai_permission_audit FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin inserts audit" ON public.ai_permission_audit;
CREATE POLICY "Allow-listed admin inserts audit" ON public.ai_permission_audit FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    AND auth.uid() = actor_id
  );

DROP POLICY IF EXISTS "Single admin reads activity" ON public.activity_log;
CREATE POLICY "Allow-listed admin reads activity" ON public.activity_log FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin writes activity" ON public.activity_log;
CREATE POLICY "Allow-listed admin writes activity" ON public.activity_log FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    AND auth.uid() = user_id
  );

DROP POLICY IF EXISTS "Single admin manages shards" ON public.db_shards;
CREATE POLICY "Allow-listed admin manages shards" ON public.db_shards FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin views routing" ON public.shard_routing;
CREATE POLICY "Allow-listed admin views routing" ON public.shard_routing FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin manages routing" ON public.shard_routing;
CREATE POLICY "Allow-listed admin manages routing" ON public.shard_routing FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin reads all orders" ON public.orders;
CREATE POLICY "Allow-listed admin reads all orders" ON public.orders FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin updates orders" ON public.orders;
CREATE POLICY "Allow-listed admin updates orders" ON public.orders FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

DROP POLICY IF EXISTS "Single admin writes app settings" ON public.app_settings;
CREATE POLICY "Allow-listed admin writes app settings" ON public.app_settings FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));