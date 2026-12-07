ALTER TABLE public.ai_api_keys ADD COLUMN IF NOT EXISTS use_for_site boolean NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS public.ai_knowledge_docs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL,
  file_name text,
  mime_type text,
  content text NOT NULL DEFAULT '',
  char_count integer NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT ON public.ai_knowledge_docs TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.ai_knowledge_docs TO authenticated;
GRANT ALL ON public.ai_knowledge_docs TO service_role;

ALTER TABLE public.ai_knowledge_docs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "kb_public_read_active" ON public.ai_knowledge_docs;
CREATE POLICY "kb_public_read_active" ON public.ai_knowledge_docs
  FOR SELECT TO anon, authenticated USING (is_active = true);

DROP POLICY IF EXISTS "kb_admin_manage" ON public.ai_knowledge_docs;
CREATE POLICY "kb_admin_manage" ON public.ai_knowledge_docs
  FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access a WHERE a.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_access a WHERE a.user_id = auth.uid()));

INSERT INTO public.app_config (key, value, is_public)
VALUES ('site_assistant_prompt', jsonb_build_object('value', ''), true)
ON CONFLICT (key) DO NOTHING;