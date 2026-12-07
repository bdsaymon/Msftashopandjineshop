UPDATE public.ai_api_keys SET use_for_site = true
WHERE id = (SELECT id FROM public.ai_api_keys WHERE is_active ORDER BY created_at DESC LIMIT 1)
AND NOT EXISTS (SELECT 1 FROM public.ai_api_keys WHERE use_for_site);