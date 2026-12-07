-- ============================================================================
-- MSFTA SHOP v9.3 — fix log_content_revision() (blocks all catalog writes)
-- Date: 2026-11-28 (placed before 20261129000000, which UPDATEs products)
--
-- The 20261011010000 version does:
--     SELECT array_agg(k) FROM jsonb_each(to_jsonb(NEW)) WHERE ... ->> k ...
-- jsonb_each() returns (key, value); there is no `k` column, so the trigger
-- raises 'column "k" does not exist' on EVERY insert/update/delete of
-- products, categories and offers. Consequences:
--   * admins cannot edit the catalog at all;
--   * 20261129000000 aborts on its stock backfill UPDATE, so
--     decrement_product_stock() and the 6-arg create_user_order() are never
--     created on a fresh project.
--
-- Safe to re-run.
-- ============================================================================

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
