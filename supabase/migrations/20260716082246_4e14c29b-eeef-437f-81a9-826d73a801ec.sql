ALTER TABLE public.ai_api_keys
  ADD COLUMN IF NOT EXISTS discovered_models jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS active_model text,
  ADD COLUMN IF NOT EXISTS last_error text,
  ADD COLUMN IF NOT EXISTS last_checked_at timestamptz;