-- 1) digital_codes: ensure table exists with proper columns, then enable RLS with owner + admin policies
CREATE TABLE IF NOT EXISTS public.digital_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  type text NOT NULL DEFAULT 'product',
  product_id uuid REFERENCES public.products(id) ON DELETE CASCADE,
  order_id uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  assigned_to uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  used_count integer NOT NULL DEFAULT 0,
  usage_limit integer,
  expires text,
  status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.digital_codes TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.digital_codes TO authenticated;
GRANT ALL ON public.digital_codes TO service_role;
REVOKE ALL ON public.digital_codes FROM anon;

ALTER TABLE public.digital_codes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "own digital codes read" ON public.digital_codes;
CREATE POLICY "own digital codes read" ON public.digital_codes
FOR SELECT TO authenticated
USING (
  assigned_to = auth.uid()
  OR EXISTS (SELECT 1 FROM public.orders o WHERE o.id = digital_codes.order_id AND o.user_id = auth.uid())
);

DROP POLICY IF EXISTS "admin reads digital codes" ON public.digital_codes;
CREATE POLICY "admin reads digital codes" ON public.digital_codes
FOR SELECT TO authenticated
USING (
  EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
  OR lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
);

DROP POLICY IF EXISTS "admin inserts digital codes" ON public.digital_codes;
CREATE POLICY "admin inserts digital codes" ON public.digital_codes
FOR INSERT TO authenticated
WITH CHECK (
  EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
  OR lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
);

DROP POLICY IF EXISTS "admin updates digital codes" ON public.digital_codes;
CREATE POLICY "admin updates digital codes" ON public.digital_codes
FOR UPDATE TO authenticated
USING (
  EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
  OR lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
)
WITH CHECK (
  EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
  OR lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
);

DROP POLICY IF EXISTS "admin deletes digital codes" ON public.digital_codes;
CREATE POLICY "admin deletes digital codes" ON public.digital_codes
FOR DELETE TO authenticated
USING (
  EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
  OR lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
);

-- NOTE (v9.3): PostgreSQL has no CREATE TRIGGER IF NOT EXISTS; the original
-- line was a syntax error that aborted this file. DROP + CREATE is idempotent.
DROP TRIGGER IF EXISTS touch_digital_codes_updated_at ON public.digital_codes;
CREATE TRIGGER touch_digital_codes_updated_at BEFORE UPDATE ON public.digital_codes
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
CREATE INDEX IF NOT EXISTS idx_digital_codes_code ON public.digital_codes (code);
CREATE INDEX IF NOT EXISTS idx_digital_codes_product ON public.digital_codes (product_id);
CREATE INDEX IF NOT EXISTS idx_digital_codes_order ON public.digital_codes (order_id);
CREATE INDEX IF NOT EXISTS idx_digital_codes_assigned ON public.digital_codes (assigned_to);

-- 2) orders: align admin insert/delete with the standard admin check, authenticated only
DROP POLICY IF EXISTS "Admin deletes orders" ON public.orders;
CREATE POLICY "Admin deletes orders" ON public.orders
FOR DELETE TO authenticated
USING (
  EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
  OR lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
);

DROP POLICY IF EXISTS "Admin inserts orders" ON public.orders;
CREATE POLICY "Admin inserts orders" ON public.orders
FOR INSERT TO authenticated
WITH CHECK (
  EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
  OR lower(COALESCE(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
);

-- 3) restrict own-row order/profile policies to authenticated (blocks anon incl. realtime)
DROP POLICY IF EXISTS "own orders read" ON public.orders;
CREATE POLICY "own orders read" ON public.orders
FOR SELECT TO authenticated
USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "own orders insert" ON public.orders;
CREATE POLICY "own orders insert" ON public.orders
FOR INSERT TO authenticated
WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "own profile read" ON public.profiles;
CREATE POLICY "own profile read" ON public.profiles
FOR SELECT TO authenticated
USING (auth.uid() = id);

DROP POLICY IF EXISTS "own profile insert" ON public.profiles;
CREATE POLICY "own profile insert" ON public.profiles
FOR INSERT TO authenticated
WITH CHECK (auth.uid() = id);

REVOKE ALL ON public.profiles FROM anon;
REVOKE ALL ON public.orders FROM anon;