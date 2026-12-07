CREATE TABLE IF NOT EXISTS public.rate_limit_logs (
  id bigserial PRIMARY KEY,
  identifier text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT ON public.rate_limit_logs TO authenticated;
GRANT ALL ON public.rate_limit_logs TO service_role;
ALTER TABLE public.rate_limit_logs ENABLE ROW LEVEL SECURITY;
CREATE POLICY "Admins manage rate logs" ON public.rate_limit_logs FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));
CREATE INDEX IF NOT EXISTS idx_rate_limit_identifier ON public.rate_limit_logs (identifier, created_at DESC);