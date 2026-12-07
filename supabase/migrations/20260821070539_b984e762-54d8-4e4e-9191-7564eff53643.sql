CREATE TABLE IF NOT EXISTS public.rate_limit_hits (
  id bigserial PRIMARY KEY,
  user_id uuid,
  key_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS rate_limit_hits_user_idx ON public.rate_limit_hits (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS rate_limit_hits_key_idx ON public.rate_limit_hits (key_id, created_at DESC);
GRANT ALL ON public.rate_limit_hits TO service_role;
GRANT USAGE, SELECT ON SEQUENCE public.rate_limit_hits_id_seq TO service_role;
ALTER TABLE public.rate_limit_hits ENABLE ROW LEVEL SECURITY;