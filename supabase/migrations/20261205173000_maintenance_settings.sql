-- =========================================================
-- v9 — Maintenance mode (System Update) settings
-- Date: 2026-12-05
--
-- A dedicated single-row table (not app_config): ends_at needs a
-- real timestamptz, and the gate reads this row on every SSR
-- document request, so typed columns beat app_config's JSON
-- string values. One row only (id = 1, CHECK-enforced).
--
-- NOTE: app_config already has a legacy `maintenance_mode` key
-- (Admin → Settings → System). Nothing ever read it — no gate,
-- no page — so it is a dead toggle. This table is the source of
-- truth now; the old key is left untouched (settings.tsx belongs
-- to another workstream) and should be removed in a follow-up.
--
-- Safe to re-run (IF NOT EXISTS / DROP POLICY IF EXISTS).
-- Apply in Supabase: Dashboard → SQL Editor → paste & run, or
-- `supabase db push`.
-- =========================================================

CREATE TABLE IF NOT EXISTS public.maintenance_settings (
  id integer PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  enabled boolean NOT NULL DEFAULT false,
  image_url text NOT NULL DEFAULT '',
  ends_at timestamptz NULL,
  note text NOT NULL DEFAULT '',
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid NULL
);

ALTER TABLE public.maintenance_settings ENABLE ROW LEVEL SECURITY;

-- The maintenance page content is public by nature (any visitor
-- sees the image / countdown / note while the shop is down), so
-- anyone may read the single row. Writes go only through the
-- service-role client inside the admin server function
-- (saveMaintenanceSettings) — no write policy for anon/authenticated.
DROP POLICY IF EXISTS "anyone reads maintenance settings" ON public.maintenance_settings;
CREATE POLICY "anyone reads maintenance settings" ON public.maintenance_settings
  FOR SELECT USING (true);

GRANT SELECT ON public.maintenance_settings TO anon;
GRANT SELECT ON public.maintenance_settings TO authenticated;
GRANT ALL ON public.maintenance_settings TO service_role;

-- Seed the single row (disabled) so the gate always finds one row.
INSERT INTO public.maintenance_settings (id, enabled, image_url, ends_at, note)
VALUES (1, false, '', NULL, '')
ON CONFLICT (id) DO NOTHING;
