CREATE TABLE IF NOT EXISTS public.redeem_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  value text NOT NULL DEFAULT '0',
  usage_limit integer,
  used_count integer NOT NULL DEFAULT 0,
  expires text,
  status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.redeem_codes TO authenticated;
GRANT ALL ON public.redeem_codes TO service_role;
ALTER TABLE public.redeem_codes ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Admins read redeem codes" ON public.redeem_codes;
DROP POLICY IF EXISTS "Admins manage redeem codes" ON public.redeem_codes;
CREATE POLICY "Admins read redeem codes" ON public.redeem_codes
FOR SELECT TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));
CREATE POLICY "Admins manage redeem codes" ON public.redeem_codes
FOR ALL TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'))
WITH CHECK ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));

CREATE TABLE IF NOT EXISTS public.support_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  label text NOT NULL,
  type text NOT NULL DEFAULT 'Other',
  url text NOT NULL,
  status text NOT NULL DEFAULT 'active',
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.support_links TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.support_links TO authenticated;
GRANT ALL ON public.support_links TO service_role;
ALTER TABLE public.support_links ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Anyone read active support links" ON public.support_links;
DROP POLICY IF EXISTS "Admins read support links" ON public.support_links;
DROP POLICY IF EXISTS "Admins manage support links" ON public.support_links;
CREATE POLICY "Anyone read active support links" ON public.support_links
FOR SELECT TO anon, authenticated
USING (status = 'active');
CREATE POLICY "Admins read support links" ON public.support_links
FOR SELECT TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));
CREATE POLICY "Admins manage support links" ON public.support_links
FOR ALL TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'))
WITH CHECK ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));

CREATE TABLE IF NOT EXISTS public.offer_types (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  tiers integer NOT NULL DEFAULT 1,
  status text NOT NULL DEFAULT 'active',
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.offer_types TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.offer_types TO authenticated;
GRANT ALL ON public.offer_types TO service_role;
ALTER TABLE public.offer_types ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Anyone read active offer types" ON public.offer_types;
DROP POLICY IF EXISTS "Admins read offer types" ON public.offer_types;
DROP POLICY IF EXISTS "Admins manage offer types" ON public.offer_types;
CREATE POLICY "Anyone read active offer types" ON public.offer_types
FOR SELECT TO anon, authenticated
USING (status = 'active');
CREATE POLICY "Admins read offer types" ON public.offer_types
FOR SELECT TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));
CREATE POLICY "Admins manage offer types" ON public.offer_types
FOR ALL TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'))
WITH CHECK ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));

CREATE TABLE IF NOT EXISTS public.payment_gateways (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  type text NOT NULL DEFAULT 'Other',
  fee text NOT NULL DEFAULT '0%',
  status text NOT NULL DEFAULT 'active',
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.payment_gateways TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.payment_gateways TO authenticated;
GRANT ALL ON public.payment_gateways TO service_role;
ALTER TABLE public.payment_gateways ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Anyone read active payment gateways" ON public.payment_gateways;
DROP POLICY IF EXISTS "Admins read payment gateways" ON public.payment_gateways;
DROP POLICY IF EXISTS "Admins manage payment gateways" ON public.payment_gateways;
CREATE POLICY "Anyone read active payment gateways" ON public.payment_gateways
FOR SELECT TO anon, authenticated
USING (status = 'active');
CREATE POLICY "Admins read payment gateways" ON public.payment_gateways
FOR SELECT TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));
CREATE POLICY "Admins manage payment gateways" ON public.payment_gateways
FOR ALL TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'))
WITH CHECK ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));

CREATE TABLE IF NOT EXISTS public.social_links (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_name text NOT NULL DEFAULT 'primary',
  platform text NOT NULL,
  url text NOT NULL,
  icon text,
  status text NOT NULL DEFAULT 'active',
  sort_order integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.social_links TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.social_links TO authenticated;
GRANT ALL ON public.social_links TO service_role;
ALTER TABLE public.social_links ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Anyone read active social links" ON public.social_links;
DROP POLICY IF EXISTS "Admins read social links" ON public.social_links;
DROP POLICY IF EXISTS "Admins manage social links" ON public.social_links;
CREATE POLICY "Anyone read active social links" ON public.social_links
FOR SELECT TO anon, authenticated
USING (status = 'active');
CREATE POLICY "Admins read social links" ON public.social_links
FOR SELECT TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));
CREATE POLICY "Admins manage social links" ON public.social_links
FOR ALL TO authenticated
USING ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'))
WITH CHECK ((EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())) OR (lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'));

DROP TRIGGER IF EXISTS touch_redeem_codes_updated_at ON public.redeem_codes;
CREATE TRIGGER touch_redeem_codes_updated_at BEFORE UPDATE ON public.redeem_codes FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
DROP TRIGGER IF EXISTS touch_support_links_updated_at ON public.support_links;
CREATE TRIGGER touch_support_links_updated_at BEFORE UPDATE ON public.support_links FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
DROP TRIGGER IF EXISTS touch_offer_types_updated_at ON public.offer_types;
CREATE TRIGGER touch_offer_types_updated_at BEFORE UPDATE ON public.offer_types FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
DROP TRIGGER IF EXISTS touch_payment_gateways_updated_at ON public.payment_gateways;
CREATE TRIGGER touch_payment_gateways_updated_at BEFORE UPDATE ON public.payment_gateways FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
DROP TRIGGER IF EXISTS touch_social_links_updated_at ON public.social_links;
CREATE TRIGGER touch_social_links_updated_at BEFORE UPDATE ON public.social_links FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

CREATE INDEX IF NOT EXISTS redeem_codes_status_idx ON public.redeem_codes (status);
CREATE INDEX IF NOT EXISTS support_links_status_sort_idx ON public.support_links (status, sort_order);
CREATE INDEX IF NOT EXISTS offer_types_status_sort_idx ON public.offer_types (status, sort_order);
CREATE INDEX IF NOT EXISTS payment_gateways_status_sort_idx ON public.payment_gateways (status, sort_order);
CREATE INDEX IF NOT EXISTS social_links_group_status_sort_idx ON public.social_links (group_name, status, sort_order);