ALTER TABLE public.ai_api_keys
  ADD COLUMN IF NOT EXISTS base_url text;

COMMENT ON COLUMN public.ai_api_keys.base_url IS 'Optional OpenAI-compatible API base URL for custom providers such as Groq, xAI, or OpenRouter.';