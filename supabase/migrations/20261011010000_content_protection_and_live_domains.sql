-- =====================================================================
-- MSFTA SHOP — Content protection + per-product discount + live domain
-- ---------------------------------------------------------------------
-- 1. Soft delete on products / categories / offers (archived, not gone)
-- 2. content_revisions — every create/update kept, so an accidental edit
--    can always be rolled back
-- 3. products.discount_percent — admin-set discount shown on the site
-- 4. site_domains — which domain the site is currently live on
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Soft delete columns
-- ---------------------------------------------------------------------
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS deleted_at timestamptz,
  ADD COLUMN IF NOT EXISTS deleted_by uuid,
  ADD COLUMN IF NOT EXISTS discount_percent numeric(5,2) NOT NULL DEFAULT 0;

ALTER TABLE public.categories
  ADD COLUMN IF NOT EXISTS deleted_at timestamptz,
  ADD COLUMN IF NOT EXISTS deleted_by uuid;

ALTER TABLE public.offers
  ADD COLUMN IF NOT EXISTS deleted_at timestamptz,
  ADD COLUMN IF NOT EXISTS deleted_by uuid;

CREATE INDEX IF NOT EXISTS idx_products_deleted ON public.products (deleted_at) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_categories_deleted ON public.categories (deleted_at) WHERE deleted_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_offers_deleted ON public.offers (deleted_at) WHERE deleted_at IS NULL;

-- Discount must stay sane: never negative, never above 100%.
ALTER TABLE public.products
  DROP CONSTRAINT IF EXISTS products_discount_percent_range;
ALTER TABLE public.products
  ADD CONSTRAINT products_discount_percent_range
  CHECK (discount_percent >= 0 AND discount_percent <= 100);

-- ---------------------------------------------------------------------
-- 2. Revision history
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.content_revisions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entity text NOT NULL CHECK (entity IN ('product', 'category', 'offer')),
  entity_id uuid NOT NULL,
  action text NOT NULL CHECK (action IN ('create', 'update', 'archive', 'restore', 'delete')),
  snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  changed_fields text[] NOT NULL DEFAULT '{}',
  actor_id uuid,
  actor_label text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_content_revisions_entity
  ON public.content_revisions (entity, entity_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_content_revisions_created
  ON public.content_revisions (created_at DESC);

GRANT SELECT, INSERT, DELETE ON public.content_revisions TO authenticated;
GRANT ALL ON public.content_revisions TO service_role;
ALTER TABLE public.content_revisions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins read content revisions" ON public.content_revisions;
CREATE POLICY "Admins read content revisions" ON public.content_revisions
  FOR SELECT TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access WHERE user_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.super_admins WHERE identifier = auth.uid()::text)
  );

DROP POLICY IF EXISTS "Admins insert content revisions" ON public.content_revisions;
CREATE POLICY "Admins insert content revisions" ON public.content_revisions
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access WHERE user_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.super_admins WHERE identifier = auth.uid()::text)
  );

-- ---------------------------------------------------------------------
-- 3. Automatic revision snapshots
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.log_content_revision() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_entity text;
  v_changed text[] := '{}';
BEGIN
  v_entity := CASE TG_TABLE_NAME
    WHEN 'products' THEN 'product'
    WHEN 'categories' THEN 'category'
    WHEN 'offers' THEN 'offer'
    ELSE TG_TABLE_NAME
  END;

  IF TG_OP = 'INSERT' THEN
    v_changed := ARRAY['*'];
  ELSIF TG_OP = 'UPDATE' THEN
    SELECT array_agg(k) INTO v_changed
    FROM jsonb_each(to_jsonb(NEW))
    WHERE (to_jsonb(NEW) ->> k) IS DISTINCT FROM (to_jsonb(OLD) ->> k);

    -- Nothing actually changed — do not fill the log with noise.
    IF v_changed IS NULL THEN
      RETURN NEW;
    END IF;
  END IF;

  INSERT INTO public.content_revisions
    (entity, entity_id, action, snapshot, changed_fields, actor_label)
  VALUES
    (
      v_entity,
      COALESCE((to_jsonb(NEW) ->> 'id')::uuid, (to_jsonb(OLD) ->> 'id')::uuid),
      CASE TG_OP
        WHEN 'INSERT' THEN 'create'
        WHEN 'UPDATE' THEN 'update'
        ELSE 'delete'
      END,
      CASE TG_OP WHEN 'DELETE' THEN to_jsonb(OLD) ELSE to_jsonb(NEW) END,
      COALESCE(v_changed, '{}'),
      auth.uid()::text
    );

  RETURN CASE TG_OP WHEN 'DELETE' THEN OLD ELSE NEW END;
END;
$$;

DROP TRIGGER IF EXISTS trg_products_revision ON public.products;
CREATE TRIGGER trg_products_revision
  AFTER INSERT OR UPDATE OR DELETE ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.log_content_revision();

DROP TRIGGER IF EXISTS trg_categories_revision ON public.categories;
CREATE TRIGGER trg_categories_revision
  AFTER INSERT OR UPDATE OR DELETE ON public.categories
  FOR EACH ROW EXECUTE FUNCTION public.log_content_revision();

DROP TRIGGER IF EXISTS trg_offers_revision ON public.offers;
CREATE TRIGGER trg_offers_revision
  AFTER INSERT OR UPDATE OR DELETE ON public.offers
  FOR EACH ROW EXECUTE FUNCTION public.log_content_revision();

-- ---------------------------------------------------------------------
-- 4. Live domains
-- ---------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.site_domains (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  host text NOT NULL UNIQUE,
  is_primary boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  note text,
  last_checked_at timestamptz,
  last_status text,
  created_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.site_domains TO authenticated;
GRANT ALL ON public.site_domains TO service_role;
ALTER TABLE public.site_domains ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Admins manage site domains" ON public.site_domains;
CREATE POLICY "Admins manage site domains" ON public.site_domains
  FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access WHERE user_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.super_admins WHERE identifier = auth.uid()::text)
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access WHERE user_id = auth.uid())
    OR EXISTS (SELECT 1 FROM public.super_admins WHERE identifier = auth.uid()::text)
  );

-- Only one primary domain at a time.
CREATE OR REPLACE FUNCTION public.enforce_single_primary_domain() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.is_primary THEN
    UPDATE public.site_domains SET is_primary = false
    WHERE id <> NEW.id AND is_primary = true;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_single_primary_domain ON public.site_domains;
CREATE TRIGGER trg_single_primary_domain
  BEFORE INSERT OR UPDATE ON public.site_domains
  FOR EACH ROW EXECUTE FUNCTION public.enforce_single_primary_domain();