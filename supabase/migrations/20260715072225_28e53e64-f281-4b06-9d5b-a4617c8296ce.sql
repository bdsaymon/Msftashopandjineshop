
-- ============ CATEGORIES: rich fields ============
ALTER TABLE public.categories
  ADD COLUMN IF NOT EXISTS title text,
  ADD COLUMN IF NOT EXISTS subtitle text,
  ADD COLUMN IF NOT EXISTS sort_order integer NOT NULL DEFAULT 0;

-- ============ PRODUCTS: rich fields ============
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS slug text,
  ADD COLUMN IF NOT EXISTS icon text,
  ADD COLUMN IF NOT EXISTS image text,
  ADD COLUMN IF NOT EXISTS gradient text,
  ADD COLUMN IF NOT EXISTS packages jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS input_label text,
  ADD COLUMN IF NOT EXISTS input_placeholder text,
  ADD COLUMN IF NOT EXISTS rules jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS description text,
  ADD COLUMN IF NOT EXISTS delivery_time text,
  ADD COLUMN IF NOT EXISTS category_key text;

CREATE UNIQUE INDEX IF NOT EXISTS products_slug_key ON public.products(slug) WHERE slug IS NOT NULL;

-- ============ SEED CATEGORIES ============
INSERT INTO public.categories (name, slug, status, title, subtitle, sort_order)
VALUES
  ('Social', 'social', 'active', 'LIKE • FOLLOW • SUBSCRIBE', 'Social Media Boost', 1),
  ('Subscription', 'subscription', 'active', 'SUBSCRIPTION', 'Premium Memberships', 2),
  ('VPN', 'vpn', 'active', 'PREMIUM VPN', 'Secure Browsing', 3),
  ('Accessories', 'accessories', 'active', 'COMPUTER ACCESSORIES', 'Gaming Gear', 4),
  ('Other', 'other', 'active', 'OTHER SERVICES', 'Design & Development', 5)
ON CONFLICT (slug) DO UPDATE SET
  title = EXCLUDED.title,
  subtitle = EXCLUDED.subtitle,
  sort_order = EXCLUDED.sort_order;

-- ============ SITE BRANDING DEFAULTS ============
INSERT INTO public.app_config (key, value, is_public)
VALUES
  ('site_name', to_jsonb('MSFTA SHOP'::text), true),
  ('logo_url', to_jsonb(''::text), true),
  ('primary_color', to_jsonb('#000000'::text), true),
  ('site_tagline', to_jsonb('Fast top-up, SMM panel & premium subscriptions'::text), true)
ON CONFLICT (key) DO NOTHING;

-- ============ ADMIN EXEC SQL RPC ============
-- Called only by service-role client (supabaseAdmin) from tools that already
-- gate on super-admin. Returns rows as jsonb array; DDL/DML returns row_count.
CREATE OR REPLACE FUNCTION public.admin_exec_sql(sql text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  result jsonb;
  is_select boolean;
  trimmed text;
BEGIN
  trimmed := lower(trim(sql));
  is_select := trimmed LIKE 'select%' OR trimmed LIKE 'with%' OR trimmed LIKE 'show%' OR trimmed LIKE 'explain%';

  IF is_select THEN
    EXECUTE 'SELECT COALESCE(jsonb_agg(t), ''[]''::jsonb) FROM (' || sql || ') t'
      INTO result;
    RETURN jsonb_build_object('rows', result);
  ELSE
    EXECUTE sql;
    RETURN jsonb_build_object('ok', true, 'command', trimmed);
  END IF;
EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('error', SQLERRM, 'sqlstate', SQLSTATE);
END;
$$;

-- Only service_role can call this
REVOKE ALL ON FUNCTION public.admin_exec_sql(text) FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_exec_sql(text) TO service_role;
