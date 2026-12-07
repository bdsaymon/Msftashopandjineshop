CREATE TABLE public.app_settings (
  key text PRIMARY KEY,
  value numeric NOT NULL DEFAULT 0,
  updated_at timestamp with time zone NOT NULL DEFAULT now()
);

GRANT SELECT ON public.app_settings TO anon, authenticated;
GRANT ALL ON public.app_settings TO service_role;

ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Anyone can read app settings"
  ON public.app_settings FOR SELECT
  USING (true);

INSERT INTO public.app_settings (key, value) VALUES ('price_adjustment_sar', 0)
  ON CONFLICT (key) DO NOTHING;