ALTER TABLE public.ai_api_keys
  ADD COLUMN IF NOT EXISTS priority integer NOT NULL DEFAULT 100,
  ADD COLUMN IF NOT EXISTS chain_status text NOT NULL DEFAULT 'unknown',
  ADD COLUMN IF NOT EXISTS cooldown_until timestamptz,
  ADD COLUMN IF NOT EXISTS last_ok_at timestamptz,
  ADD COLUMN IF NOT EXISTS last_ok_model text;

-- Keys already verified and active start in the pool as usable.
UPDATE public.ai_api_keys SET chain_status = 'ok' WHERE is_active = true AND (last_error IS NULL OR last_error LIKE '⚠%') AND chain_status = 'unknown';

CREATE INDEX IF NOT EXISTS ai_api_keys_chain_idx ON public.ai_api_keys (is_active, priority, last_ok_at DESC);