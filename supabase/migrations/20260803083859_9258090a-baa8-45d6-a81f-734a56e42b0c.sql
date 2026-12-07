ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS input_fields jsonb NOT NULL DEFAULT '[]'::jsonb;