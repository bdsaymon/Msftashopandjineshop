-- ============================================================================
-- MSFTA SHOP v9.3 — legacy migration repairs
-- Date: 2026-12-07
--
-- Three earlier files abort part-way through, so the statements after the
-- failing line never ran. Those files are already recorded as applied, and
-- rewriting history would desync the migration table — so the missing objects
-- are created here instead.
--
--   1. 20260726094624 — `CREATE TRIGGER IF NOT EXISTS` is not valid
--      PostgreSQL. The file stops there, leaving digital_codes without its
--      updated_at trigger and without four indexes.
--   2. 20260813084831 — a developer self-test table (_topup_test) that was
--      never meant to ship. Dropped only when empty.
--   3. 20260821070539 — assumed rate_limit_hits.id was a bigserial; an earlier
--      migration already created it as uuid, so the sequence GRANT failed and
--      the RLS statement at the end was skipped.
--
-- Safe to re-run.
-- ============================================================================

-- 0. content revision trigger (blocks every product edit) --------------------
-- 20261011010000 writes `SELECT array_agg(k) FROM jsonb_each(to_jsonb(NEW))`.
-- jsonb_each() returns (key, value) — there is no `k` column — so the trigger
-- raises 'column "k" does not exist' on EVERY insert/update of products,
-- categories and offers. That makes the whole admin catalog read-only.
CREATE OR REPLACE FUNCTION public.log_content_revision()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_entity  text;
  v_changed text[] := '{}';
BEGIN
  v_entity := CASE TG_TABLE_NAME
    WHEN 'products'   THEN 'product'
    WHEN 'categories' THEN 'category'
    WHEN 'offers'     THEN 'offer'
    ELSE TG_TABLE_NAME
  END;

  IF TG_OP = 'INSERT' THEN
    v_changed := ARRAY['*'];
  ELSIF TG_OP = 'UPDATE' THEN
    SELECT array_agg(e.key) INTO v_changed
    FROM jsonb_each(to_jsonb(NEW)) AS e(key, value)
    WHERE (to_jsonb(NEW) ->> e.key) IS DISTINCT FROM (to_jsonb(OLD) ->> e.key);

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

-- 0b. decrement_product_stock -------------------------------------------------
-- Defined in 20261129000000 *after* its stock backfill UPDATE, which aborts on
-- the broken revision trigger above. On any project where that happened the
-- function is missing and the payment verifier cannot take stock. Identical
-- body to the canonical definition; safe to re-run.
CREATE OR REPLACE FUNCTION public.decrement_product_stock(
  p_product_slug text,
  p_reason text DEFAULT NULL,
  p_actor uuid DEFAULT NULL
)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_id    uuid;
  v_stock integer;
BEGIN
  UPDATE public.products
     SET stock = stock - 1
   WHERE slug = p_product_slug AND stock > 0
   RETURNING id, stock INTO v_id, v_stock;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.inventory_movements (product_id, change, reason, actor_id)
  VALUES (v_id, -1, COALESCE(NULLIF(btrim(p_reason), ''), 'Order fulfilled'), p_actor);

  RETURN v_stock;
END;
$$;

REVOKE ALL ON FUNCTION public.decrement_product_stock(text, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.decrement_product_stock(text, text, uuid) TO service_role;

-- 1. digital_codes -----------------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.digital_codes') IS NULL THEN
    RETURN;
  END IF;

  IF to_regprocedure('public.touch_updated_at()') IS NOT NULL THEN
    DROP TRIGGER IF EXISTS touch_digital_codes_updated_at ON public.digital_codes;
    CREATE TRIGGER touch_digital_codes_updated_at
      BEFORE UPDATE ON public.digital_codes
      FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_digital_codes_code      ON public.digital_codes (code);
CREATE INDEX IF NOT EXISTS idx_digital_codes_product   ON public.digital_codes (product_id);
CREATE INDEX IF NOT EXISTS idx_digital_codes_order     ON public.digital_codes (order_id);
CREATE INDEX IF NOT EXISTS idx_digital_codes_assigned  ON public.digital_codes (assigned_to);

-- 2. developer self-test table ----------------------------------------------
DO $$
DECLARE
  n integer;
BEGIN
  IF to_regclass('public._topup_test') IS NULL THEN
    RETURN;
  END IF;

  EXECUTE 'SELECT count(*) FROM public._topup_test' INTO n;
  IF n = 0 THEN
    DROP TABLE public._topup_test;
    RAISE NOTICE 'dropped empty developer test table public._topup_test';
  ELSE
    RAISE WARNING 'public._topup_test still holds % row(s) and was kept; it is a test artifact, not application data', n;
  END IF;
END $$;

-- 3. rate_limit_hits RLS ----------------------------------------------------
DO $$
BEGIN
  IF to_regclass('public.rate_limit_hits') IS NOT NULL THEN
    ALTER TABLE public.rate_limit_hits ENABLE ROW LEVEL SECURITY;
    REVOKE ALL ON public.rate_limit_hits FROM anon, authenticated;
    GRANT ALL ON public.rate_limit_hits TO service_role;
  END IF;
END $$;
