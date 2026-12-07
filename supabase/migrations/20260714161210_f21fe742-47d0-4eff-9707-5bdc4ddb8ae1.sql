-- Fix AI-managed settings storage so text/boolean/json updates do not fail.

CREATE TABLE IF NOT EXISTS public.app_config (
  key text PRIMARY KEY,
  value jsonb NOT NULL DEFAULT '{}'::jsonb,
  is_public boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT ON public.app_config TO anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.app_config TO authenticated;
GRANT ALL ON public.app_config TO service_role;

ALTER TABLE public.app_config ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Public can read public app config" ON public.app_config;
CREATE POLICY "Public can read public app config"
  ON public.app_config FOR SELECT TO anon, authenticated
  USING (is_public = true);

DROP POLICY IF EXISTS "Single admin manages app config" ON public.app_config;
CREATE POLICY "Single admin manages app config"
  ON public.app_config FOR ALL TO authenticated
  USING (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
  )
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
    OR lower(coalesce(auth.jwt() ->> 'email', '')) = 'msftashop@gmail.com'
  );

DROP TRIGGER IF EXISTS trg_app_config_touch ON public.app_config;
CREATE TRIGGER trg_app_config_touch
  BEFORE UPDATE ON public.app_config
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- Seed the specific order-protection setting the admin tried to apply through AI.
INSERT INTO public.app_config (key, value, is_public) VALUES
  ('payment_required_for_order', '{"value": true}'::jsonb, true),
  ('order_notice', '{"value": "সতর্কতা: টাকা পরিশোধ করা ছাড়া কোনো অর্ডার গ্রহণ করা হবে না। পেমেন্ট সম্পন্ন করে ট্রানজেকশন আইডি দিন।"}'::jsonb, true)
ON CONFLICT (key) DO UPDATE SET
  value = EXCLUDED.value,
  is_public = EXCLUDED.is_public,
  updated_at = now();

-- Make the AI permission for configuration updates active for non-super-admin fallback paths.
UPDATE public.ai_permissions
SET enabled = true, updated_at = now()
WHERE key = 'ai.modify_config';