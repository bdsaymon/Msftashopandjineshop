
CREATE OR REPLACE FUNCTION public.normalize_package_prices(packages jsonb)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  pkg       jsonb;
  result    jsonb := '[]'::jsonb;
  price     numeric;
  prev      numeric := 0;
  seen      numeric[] := ARRAY[]::numeric[];
BEGIN
  IF packages IS NULL OR jsonb_typeof(packages) <> 'array' THEN
    RETURN packages;
  END IF;

  FOR pkg IN SELECT * FROM jsonb_array_elements(packages)
  LOOP
    price := round((COALESCE((pkg->>'price')::numeric, 0))::numeric, 2);
    WHILE price = ANY(seen) OR price <= prev LOOP
      price := round((price + 0.5)::numeric, 2);
    END LOOP;
    seen := array_append(seen, price);
    prev := price;
    result := result || jsonb_build_array(jsonb_set(pkg, '{price}', to_jsonb(price)));
  END LOOP;

  RETURN result;
END;
$$;

GRANT EXECUTE ON FUNCTION public.normalize_package_prices(jsonb) TO anon, authenticated, service_role;
