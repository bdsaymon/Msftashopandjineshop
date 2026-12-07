CREATE TABLE public.admin_assistant_audit (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  actor_email text,
  tool_name text NOT NULL,
  summary text NOT NULL,
  args jsonb NOT NULL DEFAULT '{}'::jsonb,
  destructive boolean NOT NULL DEFAULT false,
  confirmed boolean NOT NULL DEFAULT false,
  success boolean NOT NULL DEFAULT false,
  verified boolean,
  verification jsonb,
  error text,
  created_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT ON public.admin_assistant_audit TO authenticated;
GRANT ALL ON public.admin_assistant_audit TO service_role;
ALTER TABLE public.admin_assistant_audit ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Approved admins can view assistant audit"
ON public.admin_assistant_audit FOR SELECT TO authenticated
USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

CREATE INDEX admin_assistant_audit_created_idx ON public.admin_assistant_audit (created_at DESC);

CREATE TABLE public.admin_mode_attempts (
  id bigserial PRIMARY KEY,
  actor_id uuid,
  identifier text NOT NULL,
  ok boolean NOT NULL DEFAULT false,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT ON public.admin_mode_attempts TO authenticated;
GRANT ALL ON public.admin_mode_attempts TO service_role;
ALTER TABLE public.admin_mode_attempts ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Approved admins can view admin mode attempts"
ON public.admin_mode_attempts FOR SELECT TO authenticated
USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

CREATE INDEX admin_mode_attempts_ident_idx ON public.admin_mode_attempts (identifier, created_at DESC);