-- =========================================================
-- v9.1 — Maintenance image uploads (Supabase Storage)
-- Date: 2026-12-05
--
-- Public bucket `maintenance-images` for the image shown on the
-- maintenance (System Update) page. v9 only allowed pasting an
-- image URL; the admin page can now upload a file, which lands
-- here and its public URL is saved into
-- maintenance_settings.image_url.
--
-- Security — same pattern as the `product-images` bucket
-- (20260715131824):
--   * SELECT is public (anon + authenticated): the maintenance
--     page is shown to every visitor while the shop is down, so
--     the image itself is public by nature. This bucket holds
--     ONLY maintenance banners — no private data lives here.
--   * INSERT / UPDATE / DELETE are service_role ONLY. Uploads go
--     through the server API route `/api/admin/maintenance-image`,
--     which verifies the caller is an approved admin
--     (authenticateAdminRequest: Supabase session + admin_access /
--     super_admins) and then uploads with the service-role client.
--     There is deliberately NO write policy for anon or
--     authenticated users, so a logged-in customer cannot write
--     into this bucket directly.
--
-- Limits mirror the server-side validation in the API route:
-- 5 MB max, images only (JPEG / PNG / WebP / GIF).
--
-- Safe to re-run (ON CONFLICT / DROP POLICY IF EXISTS).
-- Apply in Supabase: Dashboard → SQL Editor → paste & run, or
-- `supabase db push`.
-- =========================================================

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'maintenance-images',
  'maintenance-images',
  true,
  5242880,
  ARRAY['image/jpeg', 'image/png', 'image/webp', 'image/gif']
)
ON CONFLICT (id) DO NOTHING;

-- Public read: anyone may view a maintenance banner.
DROP POLICY IF EXISTS "maintenance-images public read" ON storage.objects;
CREATE POLICY "maintenance-images public read"
ON storage.objects FOR SELECT
TO anon, authenticated
USING (bucket_id = 'maintenance-images');

-- Writes: service_role only (via the admin API route). No policy
-- for anon/authenticated writes — direct browser uploads are
-- refused by RLS even for logged-in users.
DROP POLICY IF EXISTS "maintenance-images service write" ON storage.objects;
CREATE POLICY "maintenance-images service write"
ON storage.objects FOR INSERT
TO service_role
WITH CHECK (bucket_id = 'maintenance-images');

DROP POLICY IF EXISTS "maintenance-images service update" ON storage.objects;
CREATE POLICY "maintenance-images service update"
ON storage.objects FOR UPDATE
TO service_role
USING (bucket_id = 'maintenance-images');

DROP POLICY IF EXISTS "maintenance-images service delete" ON storage.objects;
CREATE POLICY "maintenance-images service delete"
ON storage.objects FOR DELETE
TO service_role
USING (bucket_id = 'maintenance-images');
