-- ============================================================================
-- MSFTA SHOP v9.3 — products.slug: full unique index
-- Date: 2026-08-18 (inserted before 20260818071400_a4_catalog_seed.sql)
--
-- `products_slug_key` (20260715072225) is a PARTIAL unique index
-- (WHERE slug IS NOT NULL). PostgreSQL cannot infer a partial index from a
-- plain `ON CONFLICT (slug)` clause, so every seed written that way aborts:
--
--   ERROR: there is no unique or exclusion constraint matching the
--          ON CONFLICT specification
--
-- That is exactly what happens to 20260818071400_a4_catalog_seed.sql and to
-- any import script using the simple form. This adds the equivalent full
-- unique index so both `ON CONFLICT (slug)` and the partial form resolve.
--
-- Nothing is deleted: duplicate slugs only produce a warning and are left for
-- a human to reconcile (the v93 importer checks for them before inserting).
-- Safe to re-run.
-- ============================================================================

DO $$
BEGIN
  IF to_regclass('public.products') IS NULL THEN
    RETURN;
  END IF;

  IF EXISTS (
    SELECT 1 FROM pg_index i
    JOIN pg_class c ON c.oid = i.indexrelid
    WHERE c.relname = 'products_slug_uidx'
  ) THEN
    RETURN;
  END IF;

  BEGIN
    CREATE UNIQUE INDEX products_slug_uidx ON public.products (slug);
  EXCEPTION
    WHEN unique_violation THEN
      RAISE WARNING 'products has duplicate slugs — products_slug_uidx skipped; dedupe before importing';
    WHEN undefined_column THEN
      RAISE WARNING 'products.slug does not exist yet — products_slug_uidx skipped';
  END;
END $$;
