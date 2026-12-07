
-- Sliders table
CREATE TABLE IF NOT EXISTS public.sliders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  image_url TEXT,
  link TEXT DEFAULT '#',
  sort_order INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'active',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT ON public.sliders TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sliders TO authenticated;
GRANT ALL ON public.sliders TO service_role;
ALTER TABLE public.sliders ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Anyone read sliders" ON public.sliders FOR SELECT USING (true);
CREATE POLICY "Admin writes sliders" ON public.sliders FOR ALL
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));
CREATE TRIGGER trg_sliders_updated_at BEFORE UPDATE ON public.sliders FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- Notices table
CREATE TABLE IF NOT EXISTS public.notices (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  title TEXT NOT NULL,
  body TEXT,
  priority TEXT NOT NULL DEFAULT 'medium',
  status TEXT NOT NULL DEFAULT 'active',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
GRANT SELECT ON public.notices TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.notices TO authenticated;
GRANT ALL ON public.notices TO service_role;
ALTER TABLE public.notices ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Anyone read notices" ON public.notices FOR SELECT USING (true);
CREATE POLICY "Admin writes notices" ON public.notices FOR ALL
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));
CREATE TRIGGER trg_notices_updated_at BEFORE UPDATE ON public.notices FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- Banned flag on profiles for user management
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS banned BOOLEAN NOT NULL DEFAULT false;

-- Allow admin to insert/delete orders (already can read/update)
CREATE POLICY "Admin inserts orders" ON public.orders FOR INSERT
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));
CREATE POLICY "Admin deletes orders" ON public.orders FOR DELETE
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));
