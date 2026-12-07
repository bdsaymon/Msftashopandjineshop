CREATE TABLE IF NOT EXISTS public.rate_limit_hits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid,
  key_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS rate_limit_hits_user_idx ON public.rate_limit_hits (user_id, created_at);
CREATE INDEX IF NOT EXISTS rate_limit_hits_key_idx ON public.rate_limit_hits (key_id, created_at);
GRANT ALL ON public.rate_limit_hits TO service_role;
