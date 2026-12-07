-- ============================================================================
-- MSFTA SHOP v9.3 — 6/6: self-verification
-- Date: 2026-12-07
--
-- public.v93_verify() returns one row per check (check, status, detail).
-- status is PASS / FAIL / INFO. It is read-only, SECURITY DEFINER, and never
-- prints a credential: only object names and counts.
--
-- Run after applying the migration set:
--   SELECT * FROM public.v93_verify() ORDER BY status DESC, check;
-- ============================================================================

CREATE OR REPLACE FUNCTION public.v93_verify()
RETURNS TABLE (check_name text, status text, detail text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  required text[] := ARRAY[
    'profiles','products','categories','product_variants','product_packages',
    'product_images','offers','coupons','orders','order_items',
    'payment_methods','payment_gateways','wallet_topups','wallet_refunds',
    'inventory_movements','user_roles','admin_access','app_config'
  ];
  t          text;
  n          integer;
  fns        text[] := ARRAY[
    'has_role','is_admin','is_current_user_admin','is_super_admin',
    'touch_updated_at','validate_coupon','coupon_is_valid','create_user_order',
    'decrement_product_stock','sync_product_packages','sync_product_primary_image',
    'sync_offer_state','sync_coupon_state','expire_stale_offers',
    'expire_stale_coupons','finalize_order_row','force_orders_initial_state'
  ];
  f          text;
  buckets    text[] := ARRAY['product-images','category-images','promotional-banners','user-uploads'];
  b          text;
BEGIN
  -- 1. tables -------------------------------------------------------------
  FOREACH t IN ARRAY required LOOP
    check_name := 'table:' || t;
    IF to_regclass('public.' || t) IS NULL THEN
      status := 'FAIL'; detail := 'missing';
    ELSE
      status := 'PASS'; detail := 'exists';
    END IF;
    RETURN NEXT;
  END LOOP;

  -- 2. RLS enabled --------------------------------------------------------
  FOREACH t IN ARRAY required LOOP
    CONTINUE WHEN to_regclass('public.' || t) IS NULL;
    check_name := 'rls:' || t;
    SELECT c.relrowsecurity::int INTO n FROM pg_class c
      JOIN pg_namespace ns ON ns.oid = c.relnamespace
     WHERE ns.nspname = 'public' AND c.relname = t;
    IF COALESCE(n, 0) = 1 THEN
      status := 'PASS'; detail := 'enabled';
    ELSE
      status := 'FAIL'; detail := 'disabled';
    END IF;
    RETURN NEXT;
  END LOOP;

  -- 3. policies present ---------------------------------------------------
  FOREACH t IN ARRAY required LOOP
    CONTINUE WHEN to_regclass('public.' || t) IS NULL;
    SELECT count(*) INTO n FROM pg_policies WHERE schemaname = 'public' AND tablename = t;
    check_name := 'policies:' || t;
    IF n = 0 THEN
      status := 'FAIL'; detail := '0 policies (deny-all)';
    ELSE
      status := 'PASS'; detail := n || ' policies';
    END IF;
    RETURN NEXT;
  END LOOP;

  -- 4. functions ----------------------------------------------------------
  FOREACH f IN ARRAY fns LOOP
    check_name := 'function:' || f;
    SELECT count(*) INTO n FROM pg_proc p JOIN pg_namespace ns ON ns.oid = p.pronamespace
     WHERE ns.nspname = 'public' AND p.proname = f;
    IF n = 0 THEN
      status := 'FAIL'; detail := 'missing';
    ELSE
      status := 'PASS'; detail := n || ' signature(s)';
    END IF;
    RETURN NEXT;
  END LOOP;

  -- 5. storage buckets ----------------------------------------------------
  IF to_regclass('storage.buckets') IS NOT NULL THEN
    FOREACH b IN ARRAY buckets LOOP
      check_name := 'bucket:' || b;
      SELECT count(*) INTO n FROM storage.buckets WHERE id = b;
      IF n = 0 THEN
        status := 'FAIL'; detail := 'missing';
      ELSE
        SELECT count(*) INTO n FROM storage.buckets WHERE id = b AND public;
        status := 'PASS';
        detail := CASE WHEN b = 'user-uploads'
                       THEN 'private (expected)'
                       ELSE 'exists' END;
        IF b <> 'user-uploads' AND n = 0 THEN
          status := 'FAIL'; detail := 'exists but not public';
        END IF;
      END IF;
      RETURN NEXT;
    END LOOP;
  ELSE
    check_name := 'bucket:storage schema'; status := 'FAIL'; detail := 'storage.buckets not readable'; RETURN NEXT;
  END IF;

  -- 6. integrity ----------------------------------------------------------
  check_name := 'data:duplicate product slugs';
  SELECT count(*) INTO n FROM (
    SELECT p.slug FROM public.products p WHERE p.slug IS NOT NULL GROUP BY p.slug HAVING count(*) > 1
  ) d;
  status := CASE WHEN n = 0 THEN 'PASS' ELSE 'FAIL' END;
  detail := n || ' duplicated slug(s)';
  RETURN NEXT;

  check_name := 'data:expired offers still active';
  SELECT count(*) INTO n FROM public.offers o
   WHERE o.ends_at IS NOT NULL AND o.ends_at <= now() AND o.status = 'active';
  status := CASE WHEN n = 0 THEN 'PASS' ELSE 'FAIL' END;
  detail := n || ' row(s)';
  RETURN NEXT;

  check_name := 'data:expired coupons still active';
  SELECT count(*) INTO n FROM public.coupons c
   WHERE c.expires_at IS NOT NULL AND c.expires_at <= now() AND c.is_active;
  status := CASE WHEN n = 0 THEN 'PASS' ELSE 'FAIL' END;
  detail := n || ' row(s)';
  RETURN NEXT;

  check_name := 'data:orders without line items';
  SELECT count(*) INTO n FROM public.orders o
   WHERE NOT EXISTS (SELECT 1 FROM public.order_items i WHERE i.order_id = o.id);
  status := CASE WHEN n = 0 THEN 'PASS' ELSE 'INFO' END;
  detail := n || ' order(s) (new orders are covered by trigger)';
  RETURN NEXT;

  check_name := 'data:orders verified but no verified_at';
  SELECT count(*) INTO n FROM public.orders o
   WHERE o.payment_status = 'verified' AND o.verified_at IS NULL;
  status := CASE WHEN n = 0 THEN 'PASS' ELSE 'INFO' END;
  detail := n || ' historical order(s)';
  RETURN NEXT;

  check_name := 'data:packages mirrored';
  SELECT count(*) INTO n FROM public.products p
   WHERE p.packages IS NOT NULL AND jsonb_typeof(p.packages) = 'array'
     AND jsonb_array_length(p.packages) > 0
     AND NOT EXISTS (SELECT 1 FROM public.product_packages pk WHERE pk.product_id = p.id);
  status := CASE WHEN n = 0 THEN 'PASS' ELSE 'FAIL' END;
  detail := n || ' product(s) with un-mirrored packages';
  RETURN NEXT;

  check_name := 'data:packages total';
  SELECT count(*) INTO n FROM public.product_packages;
  status := 'INFO'; detail := n || ' package row(s)';
  RETURN NEXT;

  check_name := 'data:active products';
  SELECT count(*) INTO n FROM public.products p WHERE p.status = 'active';
  status := 'INFO'; detail := n || ' active product(s)';
  RETURN NEXT;

  check_name := 'data:active categories';
  SELECT count(*) INTO n FROM public.categories c WHERE c.status = 'active';
  status := 'INFO'; detail := n || ' active categor(ies)';
  RETURN NEXT;

  check_name := 'data:live offers';
  SELECT count(*) INTO n FROM public.offers o WHERE o.is_active AND o.status = 'active';
  status := 'INFO'; detail := n || ' live offer(s)';
  RETURN NEXT;

  -- 7. security spot checks ----------------------------------------------
  check_name := 'security:anon read policies on financial tables';
  SELECT count(*) INTO n FROM pg_policies
   WHERE schemaname = 'public' AND roles::text LIKE '%anon%'
     AND tablename IN ('orders','order_items','coupons','coupon_redemptions',
                       'wallet_topups','wallet_refunds','wallet_transactions',
                       'payment_verification_logs','admin_access','user_roles',
                       'inventory_movements');
  status := CASE WHEN n = 0 THEN 'PASS' ELSE 'FAIL' END;
  detail := n || ' anon-facing polic(ies) on financial tables';
  RETURN NEXT;

  check_name := 'security:self role change blocked';
  SELECT count(*) INTO n FROM pg_trigger
   WHERE tgname = 'trg_prevent_self_role_change' AND NOT tgisinternal;
  status := CASE WHEN n = 1 THEN 'PASS' ELSE 'FAIL' END;
  detail := 'trigger present: ' || n;
  RETURN NEXT;

  check_name := 'security:order initial state forced';
  SELECT count(*) INTO n FROM pg_proc pr JOIN pg_namespace ns ON ns.oid = pr.pronamespace
   WHERE ns.nspname = 'public' AND pr.proname = 'force_orders_initial_state'
     AND pr.prosrc LIKE '%NEW.status         := ''pending''%';
  status := CASE WHEN n = 1 THEN 'PASS' ELSE 'FAIL' END;
  detail := CASE WHEN n = 1 THEN 'strict version installed'
                 ELSE 'old coalesce() version still active' END;
  RETURN NEXT;
END;
$$;

REVOKE ALL ON FUNCTION public.v93_verify() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.v93_verify() TO authenticated, service_role;
