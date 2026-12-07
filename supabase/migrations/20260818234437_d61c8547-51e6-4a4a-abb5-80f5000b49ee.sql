-- 1. Knowledge base: no longer public. Admins manage it; the assistant reads it server-side.
DROP POLICY IF EXISTS kb_public_read_active ON public.ai_knowledge_docs;
REVOKE SELECT ON public.ai_knowledge_docs FROM anon;
GRANT ALL ON public.ai_knowledge_docs TO service_role;

-- 2. app_config: public read excludes internal/operational keys (assistant prompt, ai/admin/telegram keys)
DROP POLICY IF EXISTS "Public can read public app config" ON public.app_config;
CREATE POLICY "Public can read public app config"
ON public.app_config
FOR SELECT
TO anon, authenticated
USING (
  is_public = true
  AND key NOT IN ('site_assistant_prompt')
  AND key NOT LIKE 'ai\_%'
  AND key NOT LIKE 'admin\_%'
  AND key NOT LIKE 'telegram\_%'
  AND key NOT LIKE '%\_prompt'
  AND key NOT LIKE '%\_secret%'
  AND key NOT LIKE '%\_token%'
  AND key NOT LIKE '%\_key%'
);
GRANT ALL ON public.app_config TO service_role;

-- 3. app_settings: only display-pricing keys are public; business logic values are admin-only
DROP POLICY IF EXISTS "Anyone can read app settings" ON public.app_settings;
CREATE POLICY "Public can read display pricing settings"
ON public.app_settings
FOR SELECT
TO anon, authenticated
USING (key IN ('price_adjustment_sar', 'instant_pay_extra_percent'));

CREATE POLICY "Admins can read all app settings"
ON public.app_settings
FOR SELECT
TO authenticated
USING (
  EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid())
  OR EXISTS (SELECT 1 FROM public.super_admins sa WHERE sa.identifier = lower(coalesce(auth.jwt() ->> 'email', '')))
);
GRANT ALL ON public.app_settings TO service_role;