
-- =========================================================
-- ADMIN PANEL SCHEMA MERGE
-- Preserves existing shop tables & data
-- =========================================================

-- 1. touch_updated_at helper
CREATE OR REPLACE FUNCTION public.touch_updated_at() RETURNS TRIGGER
LANGUAGE plpgsql SET search_path = public AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END;
$$;

-- 2. Extend existing profiles with admin columns (keeps existing data)
ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS name TEXT,
  ADD COLUMN IF NOT EXISTS email TEXT,
  ADD COLUMN IF NOT EXISTS avatar_url_new TEXT;

-- Backfill name from full_name if empty
UPDATE public.profiles SET name = full_name WHERE name IS NULL AND full_name IS NOT NULL;

-- 3. app_role enum + user_roles
DO $$ BEGIN
  CREATE TYPE public.app_role AS ENUM ('admin', 'moderator', 'viewer');
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

CREATE TABLE IF NOT EXISTS public.user_roles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role public.app_role NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, role)
);
GRANT SELECT ON public.user_roles TO authenticated;
GRANT ALL ON public.user_roles TO service_role;
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role public.app_role)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.user_roles WHERE user_id = _user_id AND role = _role)
$$;

DROP POLICY IF EXISTS "Users read own roles" ON public.user_roles;
CREATE POLICY "Users read own roles" ON public.user_roles
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR public.has_role(auth.uid(), 'admin'));

DROP POLICY IF EXISTS "Admins manage roles" ON public.user_roles;
CREATE POLICY "Admins manage roles" ON public.user_roles
  FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), 'admin'))
  WITH CHECK (public.has_role(auth.uid(), 'admin'));

-- 4. super_admins
CREATE TABLE IF NOT EXISTS public.super_admins (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  identifier TEXT NOT NULL UNIQUE,
  kind TEXT NOT NULL CHECK (kind IN ('email','user_id')),
  note TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT ON public.super_admins TO authenticated;
GRANT ALL ON public.super_admins TO service_role;
ALTER TABLE public.super_admins ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "authenticated can read super_admins" ON public.super_admins;
CREATE POLICY "authenticated can read super_admins"
  ON public.super_admins FOR SELECT TO authenticated USING (true);

INSERT INTO public.super_admins (kind, identifier, note)
VALUES ('email', 'msftashop@gmail.com', 'Initial Super Admin')
ON CONFLICT (identifier) DO NOTHING;

CREATE OR REPLACE FUNCTION public.is_super_admin(_uid uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT EXISTS (
    SELECT 1 FROM auth.users u
    JOIN public.super_admins sa
      ON (sa.kind = 'email' AND lower(trim(u.email)) = lower(trim(sa.identifier)))
      OR (sa.kind = 'user_id' AND sa.identifier = u.id::text)
    WHERE u.id = _uid AND u.email_confirmed_at IS NOT NULL
  );
$$;

-- 5. MERGED handle_new_user — keeps shop referral logic + adds role assignment
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  ref_code_input TEXT;
  referrer_uuid UUID;
  new_code TEXT;
  user_count int;
  assigned_role public.app_role;
  is_sa boolean;
BEGIN
  -- Shop referral logic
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

  -- Referral tracking
  IF referrer_uuid IS NOT NULL THEN
    INSERT INTO public.referrals (referrer_id, referred_id, status)
    VALUES (referrer_uuid, NEW.id, 'pending')
    ON CONFLICT (referred_id) DO NOTHING;

    INSERT INTO public.notifications (user_id, title, message, type)
    VALUES (referrer_uuid, '🎉 নতুন Referral!',
      'আপনার referral link দিয়ে একজন নতুন user join করেছেন।', 'referral');
  END IF;

  -- Admin role assignment
  SELECT EXISTS (
    SELECT 1 FROM public.super_admins
    WHERE (kind = 'email' AND lower(trim(identifier)) = lower(trim(NEW.email)))
       OR (kind = 'user_id' AND identifier = NEW.id::text)
  ) INTO is_sa;

  SELECT COUNT(*) INTO user_count FROM public.user_roles;
  IF is_sa OR user_count = 0 THEN
    assigned_role := 'admin';
  ELSE
    assigned_role := 'viewer';
  END IF;

  INSERT INTO public.user_roles (user_id, role)
  VALUES (NEW.id, assigned_role)
  ON CONFLICT (user_id, role) DO NOTHING;

  RETURN NEW;
END;
$$;

-- 6. Admin-managed catalog (independent of shop's product catalog)
CREATE TABLE IF NOT EXISTS public.categories (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  slug TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL DEFAULT 'active',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT ON public.categories TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.categories TO authenticated;
GRANT ALL ON public.categories TO service_role;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Anyone read categories" ON public.categories;
CREATE POLICY "Anyone read categories" ON public.categories FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS "Staff write categories" ON public.categories;
CREATE POLICY "Staff write categories" ON public.categories FOR ALL TO authenticated
  USING (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'))
  WITH CHECK (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'));

CREATE TABLE IF NOT EXISTS public.products (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  category_id UUID REFERENCES public.categories(id) ON DELETE SET NULL,
  price NUMERIC NOT NULL DEFAULT 0,
  stock INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'active',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT ON public.products TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.products TO authenticated;
GRANT ALL ON public.products TO service_role;
ALTER TABLE public.products ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Anyone read products" ON public.products;
CREATE POLICY "Anyone read products" ON public.products FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS "Staff write products" ON public.products;
CREATE POLICY "Staff write products" ON public.products FOR ALL TO authenticated
  USING (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'))
  WITH CHECK (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'));

CREATE TABLE IF NOT EXISTS public.offers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'percent',
  discount TEXT NOT NULL DEFAULT '0%',
  expires TEXT,
  status TEXT NOT NULL DEFAULT 'active',
  product_id UUID REFERENCES public.products(id) ON DELETE SET NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT ON public.offers TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.offers TO authenticated;
GRANT ALL ON public.offers TO service_role;
ALTER TABLE public.offers ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Anyone read offers" ON public.offers;
CREATE POLICY "Anyone read offers" ON public.offers FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS "Staff write offers" ON public.offers;
CREATE POLICY "Staff write offers" ON public.offers FOR ALL TO authenticated
  USING (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'))
  WITH CHECK (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'));

DROP TRIGGER IF EXISTS trg_categories_touch ON public.categories;
CREATE TRIGGER trg_categories_touch BEFORE UPDATE ON public.categories FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
DROP TRIGGER IF EXISTS trg_products_touch ON public.products;
CREATE TRIGGER trg_products_touch BEFORE UPDATE ON public.products FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
DROP TRIGGER IF EXISTS trg_offers_touch ON public.offers;
CREATE TRIGGER trg_offers_touch BEFORE UPDATE ON public.offers FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- 7. admin_settings (JSONB config - separate from shop's numeric app_settings)
CREATE TABLE IF NOT EXISTS public.admin_settings (
  key TEXT PRIMARY KEY,
  value JSONB NOT NULL DEFAULT '{}'::jsonb,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT ON public.admin_settings TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.admin_settings TO authenticated;
GRANT ALL ON public.admin_settings TO service_role;
ALTER TABLE public.admin_settings ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Anyone read admin_settings" ON public.admin_settings;
CREATE POLICY "Anyone read admin_settings" ON public.admin_settings FOR SELECT TO anon, authenticated USING (true);
DROP POLICY IF EXISTS "Staff write admin_settings" ON public.admin_settings;
CREATE POLICY "Staff write admin_settings" ON public.admin_settings FOR ALL TO authenticated
  USING (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'))
  WITH CHECK (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'));
DROP TRIGGER IF EXISTS trg_admin_settings_touch ON public.admin_settings;
CREATE TRIGGER trg_admin_settings_touch BEFORE UPDATE ON public.admin_settings FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- 8. activity_log
CREATE TABLE IF NOT EXISTS public.activity_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  action text NOT NULL,
  entity text,
  entity_id text,
  meta jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS activity_log_created_at_idx ON public.activity_log (created_at DESC);
GRANT SELECT, INSERT ON public.activity_log TO authenticated;
GRANT ALL ON public.activity_log TO service_role;
ALTER TABLE public.activity_log ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Staff read activity" ON public.activity_log;
CREATE POLICY "Staff read activity" ON public.activity_log FOR SELECT TO authenticated
  USING (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'));
DROP POLICY IF EXISTS "Authenticated write activity" ON public.activity_log;
CREATE POLICY "Authenticated write activity" ON public.activity_log FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id);

-- 9. db_shards + shard_routing
CREATE TABLE IF NOT EXISTS public.db_shards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  supabase_url text NOT NULL,
  anon_key text NOT NULL,
  service_key text NOT NULL,
  priority int NOT NULL DEFAULT 100,
  max_rows bigint NOT NULL DEFAULT 45000,
  max_bytes bigint NOT NULL DEFAULT 450000000,
  row_count bigint NOT NULL DEFAULT 0,
  byte_count bigint NOT NULL DEFAULT 0,
  usage_percent numeric NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true,
  is_full boolean NOT NULL DEFAULT false,
  is_primary boolean NOT NULL DEFAULT false,
  last_checked_at timestamptz,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.db_shards TO authenticated;
GRANT ALL ON public.db_shards TO service_role;
ALTER TABLE public.db_shards ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Admins manage shards" ON public.db_shards;
CREATE POLICY "Admins manage shards" ON public.db_shards FOR ALL TO authenticated
  USING (public.has_role(auth.uid(),'admin')) WITH CHECK (public.has_role(auth.uid(),'admin'));
DROP TRIGGER IF EXISTS touch_db_shards_updated_at ON public.db_shards;
CREATE TRIGGER touch_db_shards_updated_at BEFORE UPDATE ON public.db_shards FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

CREATE TABLE IF NOT EXISTS public.shard_routing (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entity text NOT NULL,
  entity_id text NOT NULL,
  shard_id uuid NOT NULL REFERENCES public.db_shards(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (entity, entity_id)
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.shard_routing TO authenticated;
GRANT ALL ON public.shard_routing TO service_role;
ALTER TABLE public.shard_routing ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Staff view routing" ON public.shard_routing;
CREATE POLICY "Staff view routing" ON public.shard_routing FOR SELECT TO authenticated
  USING (public.has_role(auth.uid(),'admin') OR public.has_role(auth.uid(),'moderator'));
DROP POLICY IF EXISTS "Admins manage routing" ON public.shard_routing;
CREATE POLICY "Admins manage routing" ON public.shard_routing FOR ALL TO authenticated
  USING (public.has_role(auth.uid(),'admin')) WITH CHECK (public.has_role(auth.uid(),'admin'));
CREATE INDEX IF NOT EXISTS idx_shard_routing_shard ON public.shard_routing(shard_id);
CREATE INDEX IF NOT EXISTS idx_shard_routing_entity ON public.shard_routing(entity);

-- 10. AI permissions
CREATE TABLE IF NOT EXISTS public.ai_permissions (
  key TEXT PRIMARY KEY,
  category TEXT NOT NULL,
  label_en TEXT NOT NULL,
  label_bn TEXT NOT NULL,
  description TEXT,
  enabled BOOLEAN NOT NULL DEFAULT false,
  risk TEXT NOT NULL DEFAULT 'medium' CHECK (risk IN ('low','medium','high','critical')),
  requires_confirmation BOOLEAN NOT NULL DEFAULT false,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_by UUID
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.ai_permissions TO authenticated;
GRANT ALL ON public.ai_permissions TO service_role;
ALTER TABLE public.ai_permissions ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "authenticated read permissions" ON public.ai_permissions;
CREATE POLICY "authenticated read permissions" ON public.ai_permissions FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS "admin manage permissions" ON public.ai_permissions;
CREATE POLICY "admin manage permissions" ON public.ai_permissions FOR ALL TO authenticated
  USING (public.has_role(auth.uid(),'admin') OR public.is_super_admin(auth.uid()))
  WITH CHECK (public.has_role(auth.uid(),'admin') OR public.is_super_admin(auth.uid()));
DROP TRIGGER IF EXISTS ai_permissions_touch ON public.ai_permissions;
CREATE TRIGGER ai_permissions_touch BEFORE UPDATE ON public.ai_permissions FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

CREATE TABLE IF NOT EXISTS public.ai_permission_audit (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id UUID,
  actor_email TEXT,
  permission_key TEXT NOT NULL,
  action TEXT NOT NULL,
  before_value JSONB,
  after_value JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT ON public.ai_permission_audit TO authenticated;
GRANT ALL ON public.ai_permission_audit TO service_role;
ALTER TABLE public.ai_permission_audit ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "admin read audit" ON public.ai_permission_audit;
CREATE POLICY "admin read audit" ON public.ai_permission_audit FOR SELECT TO authenticated
  USING (public.has_role(auth.uid(),'admin') OR public.is_super_admin(auth.uid()));
DROP POLICY IF EXISTS "authenticated insert audit" ON public.ai_permission_audit;
CREATE POLICY "authenticated insert audit" ON public.ai_permission_audit FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = actor_id);
CREATE INDEX IF NOT EXISTS ai_permission_audit_created_idx ON public.ai_permission_audit(created_at DESC);

CREATE OR REPLACE FUNCTION public.ai_permission_allowed(_key TEXT, _uid UUID)
RETURNS BOOLEAN LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
  SELECT CASE
    WHEN public.is_super_admin(_uid) THEN true
    ELSE COALESCE((SELECT enabled FROM public.ai_permissions WHERE key = _key), false)
  END;
$$;

-- Seed AI permissions
INSERT INTO public.ai_permissions (key, category, label_en, label_bn, description, enabled, risk, requires_confirmation) VALUES
('db.read_tables','Database','Read Tables','টেবিল পড়া','যেকোনো টেবিল থেকে row পড়া',true,'low',false),
('db.write_tables','Database','Write Tables','টেবিলে লেখা','Insert/Update row',true,'medium',false),
('db.create_tables','Database','Create Tables','নতুন টেবিল তৈরি','নতুন টেবিল/স্কিমা তৈরি',false,'high',true),
('db.delete_tables','Database','Delete Tables','টেবিল মুছুন','টেবিল ড্রপ করা',false,'critical',true),
('db.backup','Database','Backup Database','ব্যাকআপ','সম্পূর্ণ backup তৈরি',true,'low',false),
('db.restore','Database','Restore Database','রিস্টোর','backup থেকে restore',false,'critical',true),
('db.execute_sql','Database','Execute SQL','SQL চালান','যেকোনো SQL চালানো',false,'critical',true),
('db.read_schema','Database','Read Schema','স্কিমা পড়া','structure দেখা',true,'low',false),
('db.modify_schema','Database','Modify Schema','স্কিমা পরিবর্তন','column add/drop',false,'high',true),
('storage.upload','Storage','Upload Files','ফাইল আপলোড','files upload',true,'low',false),
('storage.delete','Storage','Delete Files','ফাইল মুছুন','files delete',false,'high',true),
('storage.rename','Storage','Rename Files','ফাইল রিনেম','files rename',true,'medium',false),
('storage.manage_buckets','Storage','Manage Storage Buckets','বাকেট ব্যবস্থাপনা','bucket create/delete',false,'high',true),
('auth.read_users','Authentication','Read Users','ইউজার পড়া','user list দেখা',true,'low',false),
('auth.create_users','Authentication','Create Users','ইউজার তৈরি','নতুন user তৈরি',true,'medium',false),
('auth.update_users','Authentication','Update Users','ইউজার আপডেট','user info update',true,'medium',false),
('auth.delete_users','Authentication','Delete Users','ইউজার মুছুন','user delete',false,'high',true),
('auth.reset_password','Authentication','Reset Password','পাসওয়ার্ড রিসেট','password reset',true,'medium',false),
('auth.suspend_users','Authentication','Suspend Users','ইউজার সাসপেন্ড','user suspend',false,'high',true),
('roles.read','Roles','Read Roles','রোল পড়া','রোল list',true,'low',false),
('roles.grant','Roles','Grant Role','রোল দিন','role assign',false,'high',true),
('roles.remove','Roles','Remove Role','রোল সরান','role revoke',false,'high',true),
('roles.create','Roles','Create Role','নতুন রোল','role type add',false,'critical',true),
('roles.delete','Roles','Delete Role','রোল মুছুন','role type delete',false,'critical',true),
('server.view_logs','Server','View Logs','লগ দেখা','server logs',true,'low',false),
('server.restart','Server','Restart Services','সার্ভিস রিস্টার্ট','restart',false,'high',true),
('server.deploy','Server','Deploy Updates','আপডেট ডিপ্লয়','deploy new version',false,'critical',true),
('server.maintenance','Server','Run Maintenance','মেইনটেন্যান্স','vacuum, cleanup',false,'medium',true),
('ai.edit_source','AI','Edit Source Code','সোর্স কোড এডিট','কোড ফাইল edit',false,'critical',true),
('ai.generate_code','AI','Generate Code','কোড জেনারেট','new code তৈরি',true,'medium',false),
('ai.install_packages','AI','Install Packages','প্যাকেজ ইনস্টল','npm/bun install',false,'high',true),
('ai.execute_commands','AI','Execute Safe Commands','সেফ কমান্ড','allow-listed shell',false,'high',true),
('ai.read_config','AI','Read Configuration','কনফিগ পড়া','settings পড়া',true,'low',false),
('ai.modify_config','AI','Modify Configuration','কনফিগ পরিবর্তন','settings আপডেট',false,'high',true),
('session.enable','Sessions','Enable Session','সেশন চালু','user session enable',true,'low',false),
('session.disable','Sessions','Disable Session','সেশন বন্ধ','session disable',false,'medium',true),
('session.timeout','Sessions','Session Timeout','সেশন টাইমআউট','timeout config',true,'low',false),
('session.emergency_lock','Sessions','Emergency Lock','জরুরি লক','সব session কেটে দিন',false,'critical',true),
('security.audit_log','Security','Audit Log','অডিট লগ','audit দেখা',true,'low',false),
('security.ip_restrict','Security','IP Restrictions','আইপি ব্লক','IP allow/block',false,'high',true),
('security.two_factor','Security','Two-Factor Authentication','টু-ফ্যাক্টর','2FA config',true,'medium',false),
('security.api_keys','Security','API Key Management','API কী','key create/rotate',false,'critical',true),
('user.update_profiles','User Management','Update User Profiles','প্রোফাইল আপডেট','user profile edit',true,'medium',false),
('user.manage_settings','User Management','Manage User Settings','ইউজার সেটিংস','setting change',true,'medium',false),
('user.update_panel','User Management','Update User Panel','প্যানেল আপডেট','user panel পরিবর্তন',true,'medium',false),
('user.manage_chats','User Management','Manage Chats','চ্যাট','chat moderation',true,'medium',false),
('user.manage_groups','User Management','Manage Groups','গ্রুপ','group manage',true,'medium',false),
('user.manage_media','User Management','Manage Media','মিডিয়া','media manage',true,'medium',false),
('user.manage_notifications','User Management','Manage Notifications','নোটিফিকেশন','notif send/manage',true,'low',false),
('user.manage_themes','User Management','Manage Themes','থিম','theme পরিবর্তন',true,'low',false),
('user.manage_wallpapers','User Management','Manage Wallpapers','ওয়ালপেপার','wallpaper set',true,'low',false),
('user.manage_privacy','User Management','Manage Privacy Settings','প্রাইভেসি','privacy config',false,'high',true)
ON CONFLICT (key) DO NOTHING;

-- 11. Function grants
REVOKE ALL ON FUNCTION public.has_role(uuid, public.app_role) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_role(uuid, public.app_role) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.handle_new_user() TO service_role;
REVOKE ALL ON FUNCTION public.touch_updated_at() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.touch_updated_at() TO authenticated, service_role;
REVOKE EXECUTE ON FUNCTION public.is_super_admin(UUID) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.ai_permission_allowed(TEXT, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_super_admin(UUID) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.ai_permission_allowed(TEXT, UUID) TO authenticated, service_role;

-- 12. Backfill: give msftashop@gmail.com admin role if profile exists
DO $$
DECLARE uid uuid;
BEGIN
  SELECT id INTO uid FROM auth.users WHERE lower(email) = 'msftashop@gmail.com' LIMIT 1;
  IF uid IS NOT NULL THEN
    INSERT INTO public.user_roles (user_id, role) VALUES (uid, 'admin')
    ON CONFLICT (user_id, role) DO NOTHING;
  END IF;
END $$;
