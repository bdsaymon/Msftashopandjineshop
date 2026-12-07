-- ============================================================================
-- MSFTA SHOP v9.3 — 2/6: product catalog completion
-- Date: 2026-12-07
--
-- Adds the normalized catalog layer the brief asks for WITHOUT touching the
-- shape the storefront already reads:
--
--   products.packages (jsonb array of {label, price})  ← still authoritative,
--                                                        still written by the
--                                                        admin product form
--   product_packages  (table)   ← normalized mirror, kept in sync by trigger
--   product_images    (table)   ← gallery; products.image stays the primary
--   product_variants  (table)   ← server / region / denomination variants
--   product_offers    (view)    ← normalized, RLS-aware view over offers
--
-- products/categories also get the missing commercial columns:
-- original (compare-at) price, region availability, server selection, SKU.
--
-- Safe to re-run: IF NOT EXISTS / CREATE OR REPLACE / ON CONFLICT. No drops.
-- ============================================================================

-- ------------------------------------------------------------- categories --
ALTER TABLE public.categories
  ADD COLUMN IF NOT EXISTS title       text,
  ADD COLUMN IF NOT EXISTS subtitle    text,
  ADD COLUMN IF NOT EXISTS description text,
  ADD COLUMN IF NOT EXISTS image_url   text,
  ADD COLUMN IF NOT EXISTS icon        text,
  ADD COLUMN IF NOT EXISTS sort_order  integer NOT NULL DEFAULT 0;

-- Derived flag (status is the single source of truth, so nothing can drift).
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'categories' AND column_name = 'is_active'
  ) THEN
    ALTER TABLE public.categories
      ADD COLUMN is_active boolean GENERATED ALWAYS AS (status = 'active') STORED;
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS categories_status_sort_idx
  ON public.categories (status, sort_order);

-- --------------------------------------------------------------- products --
ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS original_price    numeric(12,2),
  ADD COLUMN IF NOT EXISTS sku               text,
  ADD COLUMN IF NOT EXISTS region_code       text,
  ADD COLUMN IF NOT EXISTS available_regions text[] NOT NULL DEFAULT '{BD}',
  ADD COLUMN IF NOT EXISTS server_options    jsonb  NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS requires_server   boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS currency          text NOT NULL DEFAULT 'BDT';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'products' AND column_name = 'is_active'
  ) THEN
    ALTER TABLE public.products
      ADD COLUMN is_active boolean GENERATED ALWAYS AS (status = 'active') STORED;
  END IF;
END $$;

-- Legacy guard constraints (ignored if already present).
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_original_price_nonneg') THEN
    ALTER TABLE public.products
      ADD CONSTRAINT products_original_price_nonneg
      CHECK (original_price IS NULL OR original_price >= 0) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_currency_iso') THEN
    ALTER TABLE public.products
      ADD CONSTRAINT products_currency_iso
      CHECK (char_length(currency) = 3) NOT VALID;
  END IF;
END $$;

-- A full unique index (not partial) so `ON CONFLICT (slug)` works in every
-- seed/import script. products_slug_key from 20260715072225 is partial —
-- `INSERT ... ON CONFLICT (slug)` cannot infer it, which is why the
-- 20260818071400 catalog seed aborts with
-- "no unique or exclusion constraint matching the ON CONFLICT specification".
-- Wrapped so pre-existing duplicate slugs are reported, never deleted.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_index i
    JOIN pg_class c ON c.oid = i.indexrelid
    WHERE c.relname = 'products_slug_uidx'
  ) THEN
    BEGIN
      CREATE UNIQUE INDEX products_slug_uidx ON public.products (slug);
    EXCEPTION WHEN unique_violation THEN
      RAISE WARNING 'products has duplicate slugs — products_slug_uidx not created; dedupe before importing';
    END;
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS products_sku_uidx
  ON public.products (sku) WHERE sku IS NOT NULL;
CREATE INDEX IF NOT EXISTS products_active_created_idx
  ON public.products (status, created_at DESC);
CREATE INDEX IF NOT EXISTS products_region_idx
  ON public.products USING gin (available_regions);

-- -------------------------------------------------------- product_packages --
CREATE TABLE IF NOT EXISTS public.product_packages (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id     uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  label          text NOT NULL CHECK (char_length(label) BETWEEN 1 AND 200),
  price          numeric(12,2) NOT NULL DEFAULT 0 CHECK (price >= 0),
  original_price numeric(12,2) CHECK (original_price IS NULL OR original_price >= 0),
  currency       text NOT NULL DEFAULT 'BDT',
  stock          integer,
  is_active      boolean NOT NULL DEFAULT true,
  sort_order     integer NOT NULL DEFAULT 0,
  metadata       jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (product_id, label)
);

CREATE INDEX IF NOT EXISTS product_packages_product_idx
  ON public.product_packages (product_id, sort_order);
CREATE INDEX IF NOT EXISTS product_packages_active_idx
  ON public.product_packages (product_id, is_active);

DROP TRIGGER IF EXISTS trg_product_packages_touch ON public.product_packages;
CREATE TRIGGER trg_product_packages_touch
  BEFORE UPDATE ON public.product_packages
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- Mirror products.packages (jsonb) into product_packages.
CREATE OR REPLACE FUNCTION public.sync_product_packages()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  pkg jsonb;
  idx integer := 0;
BEGIN
  IF NEW.packages IS NULL OR jsonb_typeof(NEW.packages) <> 'array' THEN
    RETURN NEW;
  END IF;

  FOR pkg IN SELECT * FROM jsonb_array_elements(NEW.packages) LOOP
    idx := idx + 1;
    IF COALESCE(pkg ->> 'label', '') = '' THEN
      CONTINUE;
    END IF;

    INSERT INTO public.product_packages
      (product_id, label, price, original_price, sort_order, is_active)
    VALUES (
      NEW.id,
      pkg ->> 'label',
      GREATEST(COALESCE(NULLIF(pkg ->> 'price', '')::numeric, 0), 0),
      NULLIF(pkg ->> 'originalPrice', '')::numeric,
      COALESCE(NULLIF(pkg ->> 'sortOrder', '')::integer, idx),
      COALESCE((pkg ->> 'isActive')::boolean, true)
    )
    ON CONFLICT (product_id, label) DO UPDATE
      SET price          = EXCLUDED.price,
          original_price = COALESCE(EXCLUDED.original_price, public.product_packages.original_price),
          sort_order     = EXCLUDED.sort_order,
          updated_at     = now();
  END LOOP;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_product_packages ON public.products;
CREATE TRIGGER trg_sync_product_packages
  AFTER INSERT OR UPDATE OF packages ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.sync_product_packages();

-- Backfill existing rows (idempotent).
DO $$
DECLARE
  p record;
BEGIN
  FOR p IN SELECT id, packages FROM public.products
           WHERE packages IS NOT NULL AND jsonb_typeof(packages) = 'array'
  LOOP
    INSERT INTO public.product_packages (product_id, label, price, sort_order)
    SELECT p.id,
           e ->> 'label',
           GREATEST(COALESCE(NULLIF(e ->> 'price', '')::numeric, 0), 0),
           COALESCE(NULLIF(e ->> 'sortOrder', '')::integer, ORDINALITY::integer)
    FROM jsonb_array_elements(p.packages) WITH ORDINALITY AS t(e, ORDINALITY)
    WHERE COALESCE(e ->> 'label', '') <> ''
    ON CONFLICT (product_id, label) DO UPDATE
      SET price = EXCLUDED.price, updated_at = now();
  END LOOP;
END $$;

ALTER TABLE public.product_packages ENABLE ROW LEVEL SECURITY;

-- ----------------------------------------------------------- product_images --
CREATE TABLE IF NOT EXISTS public.product_images (
  id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id   uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  url          text NOT NULL CHECK (char_length(url) BETWEEN 1 AND 1000),
  alt          text,
  storage_path text,
  sort_order   integer NOT NULL DEFAULT 0,
  is_primary   boolean NOT NULL DEFAULT false,
  created_at   timestamptz NOT NULL DEFAULT now(),
  UNIQUE (product_id, url)
);

CREATE INDEX IF NOT EXISTS product_images_product_idx
  ON public.product_images (product_id, sort_order);
-- At most one primary image per product.
CREATE UNIQUE INDEX IF NOT EXISTS product_images_one_primary_idx
  ON public.product_images (product_id) WHERE is_primary;

CREATE OR REPLACE FUNCTION public.sync_product_primary_image()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF COALESCE(btrim(NEW.image), '') = '' THEN
    RETURN NEW;
  END IF;

  UPDATE public.product_images
     SET is_primary = false
   WHERE product_id = NEW.id AND is_primary AND url <> NEW.image;

  INSERT INTO public.product_images (product_id, url, alt, sort_order, is_primary)
  VALUES (NEW.id, NEW.image, NEW.name, 0, true)
  ON CONFLICT (product_id, url) DO UPDATE
    SET is_primary = true, alt = COALESCE(public.product_images.alt, EXCLUDED.alt);

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_product_primary_image ON public.products;
CREATE TRIGGER trg_sync_product_primary_image
  AFTER INSERT OR UPDATE OF image ON public.products
  FOR EACH ROW EXECUTE FUNCTION public.sync_product_primary_image();

-- Backfill the current primary image of every product.
INSERT INTO public.product_images (product_id, url, alt, sort_order, is_primary)
SELECT p.id, p.image, p.name, 0, true
FROM public.products p
WHERE COALESCE(btrim(p.image), '') <> ''
ON CONFLICT (product_id, url) DO UPDATE
  SET is_primary = true;

ALTER TABLE public.product_images ENABLE ROW LEVEL SECURITY;

-- --------------------------------------------------------- product_variants --
-- Optional finer-grained variations (server, region, denomination). The
-- storefront does not need this table to work; it exists so admins can model
-- per-server pricing without duplicating whole products.
CREATE TABLE IF NOT EXISTS public.product_variants (
  id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id     uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  package_id     uuid REFERENCES public.product_packages(id) ON DELETE CASCADE,
  name           text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  variant_type   text NOT NULL DEFAULT 'server'
                 CHECK (variant_type IN ('server', 'region', 'denomination', 'other')),
  value          text NOT NULL DEFAULT '',
  region_code    text,
  price_delta    numeric(12,2) NOT NULL DEFAULT 0,
  is_active      boolean NOT NULL DEFAULT true,
  sort_order     integer NOT NULL DEFAULT 0,
  metadata       jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at     timestamptz NOT NULL DEFAULT now(),
  updated_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (product_id, package_id, name, value)
);

CREATE INDEX IF NOT EXISTS product_variants_product_idx
  ON public.product_variants (product_id);

DROP TRIGGER IF EXISTS trg_product_variants_touch ON public.product_variants;
CREATE TRIGGER trg_product_variants_touch
  BEFORE UPDATE ON public.product_variants
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

ALTER TABLE public.product_variants ENABLE ROW LEVEL SECURITY;

-- ---------------------------------------------------------------- offers ---
ALTER TABLE public.offers
  ADD COLUMN IF NOT EXISTS discount_percent numeric(5,2),
  ADD COLUMN IF NOT EXISTS original_price   numeric(12,2),
  ADD COLUMN IF NOT EXISTS offer_price      numeric(12,2),
  ADD COLUMN IF NOT EXISTS starts_at        timestamptz,
  ADD COLUMN IF NOT EXISTS ends_at          timestamptz,
  ADD COLUMN IF NOT EXISTS is_active        boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS banner_url       text,
  ADD COLUMN IF NOT EXISTS coupon_code      text,
  ADD COLUMN IF NOT EXISTS sort_order       integer NOT NULL DEFAULT 0;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'offers_discount_percent_range') THEN
    ALTER TABLE public.offers
      ADD CONSTRAINT offers_discount_percent_range
      CHECK (discount_percent IS NULL OR (discount_percent >= 0 AND discount_percent <= 100)) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'offers_window_valid') THEN
    ALTER TABLE public.offers
      ADD CONSTRAINT offers_window_valid
      CHECK (starts_at IS NULL OR ends_at IS NULL OR ends_at > starts_at) NOT VALID;
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS offers_active_window_idx
  ON public.offers (status, ends_at);
CREATE INDEX IF NOT EXISTS offers_product_idx
  ON public.offers (product_id);

-- Keeps status, is_active and the parsed percent consistent. An offer whose
-- window has closed can never stay active, whatever wrote the row.
CREATE OR REPLACE FUNCTION public.sync_offer_state()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  parsed numeric;
BEGIN
  IF NEW.status IS NULL THEN
    NEW.status := 'active';
  END IF;

  -- "25%" / "25 %" / "25" in `discount` → discount_percent (when still null).
  IF NEW.discount_percent IS NULL AND COALESCE(NEW.discount, '') <> '' THEN
    BEGIN
      parsed := NULLIF(regexp_replace(NEW.discount, '[^0-9.]+', '', 'g'), '')::numeric;
      IF parsed IS NOT NULL AND parsed > 0 AND parsed <= 100
         AND (NEW.discount LIKE '%\%%' OR lower(COALESCE(NEW.type, '')) = 'percent') THEN
        NEW.discount_percent := parsed;
      END IF;
    EXCEPTION WHEN others THEN
      NULL; -- free-text discounts (e.g. "+25 Diamonds") stay unparsed
    END;
  END IF;

  IF NEW.ends_at IS NOT NULL AND NEW.ends_at <= now() THEN
    NEW.status := 'inactive';
  END IF;

  NEW.is_active := (NEW.status = 'active')
    AND (NEW.starts_at IS NULL OR NEW.starts_at <= now())
    AND (NEW.ends_at IS NULL OR NEW.ends_at > now());

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_offer_state ON public.offers;
CREATE TRIGGER trg_sync_offer_state
  BEFORE INSERT OR UPDATE ON public.offers
  FOR EACH ROW EXECUTE FUNCTION public.sync_offer_state();

DROP TRIGGER IF EXISTS trg_offers_touch ON public.offers;
CREATE TRIGGER trg_offers_touch
  BEFORE UPDATE ON public.offers
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- Manual / scheduled sweep — callable safely at any time.
CREATE OR REPLACE FUNCTION public.expire_stale_offers()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  changed integer;
BEGIN
  UPDATE public.offers
     SET status = 'inactive',
         is_active = false
   WHERE ends_at IS NOT NULL
     AND ends_at <= now()
     AND (status = 'active' OR is_active);
  GET DIAGNOSTICS changed = ROW_COUNT;
  RETURN changed;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_stale_offers() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.expire_stale_offers() TO authenticated, service_role;

-- Normalized, RLS-aware read model (never a duplicate table).
CREATE OR REPLACE VIEW public.product_offers AS
SELECT
  o.id,
  o.product_id,
  p.slug                AS product_slug,
  p.name                AS product_name,
  o.title,
  o.type,
  o.status,
  o.is_active,
  o.discount_percent,
  o.original_price,
  o.offer_price,
  o.starts_at,
  o.ends_at,
  o.banner_url,
  o.coupon_code,
  o.sort_order,
  o.created_at,
  o.updated_at
FROM public.offers o
LEFT JOIN public.products p ON p.id = o.product_id;

-- PG15+: evaluate the view with the caller's privileges so offers RLS applies.
DO $$
BEGIN
  IF current_setting('server_version_num')::int >= 150000 THEN
    EXECUTE 'ALTER VIEW public.product_offers SET (security_invoker = on)';
  END IF;
END $$;

GRANT SELECT ON public.product_offers TO anon, authenticated;

-- Apply the expiry rule to existing rows exactly once.
SELECT public.expire_stale_offers();
