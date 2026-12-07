-- ============================================================================
-- MSFTA SHOP v9.3 — 4/6: Storage buckets and access rules
-- Date: 2026-12-07
--
--   product-images        public read, admin write   (5 MB)
--   category-images       public read, admin write   (2 MB)
--   promotional-banners   public read, admin write   (5 MB)
--   user-uploads          PRIVATE, per-user folder    (10 MB)
--
-- Read access on the public buckets is what makes the stored URLs in
-- products.image / product_images.url / categories.image_url work. Nothing
-- in user-uploads is publicly readable.
--
-- Safe to re-run. Existing buckets keep their files; only settings are
-- reconciled (ON CONFLICT DO UPDATE never deletes objects).
-- ============================================================================

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  ('product-images', 'product-images', true, 5242880,
   ARRAY['image/jpeg','image/jpg','image/png','image/webp','image/avif','image/gif']),
  ('category-images', 'category-images', true, 2097152,
   ARRAY['image/jpeg','image/jpg','image/png','image/webp','image/avif']),
  ('promotional-banners', 'promotional-banners', true, 5242880,
   ARRAY['image/jpeg','image/jpg','image/png','image/webp','image/avif','image/gif']),
  ('user-uploads', 'user-uploads', false, 10485760,
   ARRAY['image/jpeg','image/jpg','image/png','image/webp','image/avif','image/gif',
         'application/pdf'])
ON CONFLICT (id) DO UPDATE
  SET public             = EXCLUDED.public,
      file_size_limit    = EXCLUDED.file_size_limit,
      allowed_mime_types = EXCLUDED.allowed_mime_types,
      updated_at         = now();

-- ------------------------------------------------------------- public read --
DROP POLICY IF EXISTS "v93 public read catalog images" ON storage.objects;
CREATE POLICY "v93 public read catalog images"
  ON storage.objects FOR SELECT
  TO anon, authenticated
  USING (bucket_id IN ('product-images', 'category-images', 'promotional-banners'));

-- --------------------------------------------------------- admin can write --
DROP POLICY IF EXISTS "v93 admin write catalog images" ON storage.objects;
CREATE POLICY "v93 admin write catalog images"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id IN ('product-images', 'category-images', 'promotional-banners')
    AND public.is_admin(auth.uid())
    AND lower(storage.extension(name)) IN ('jpg', 'jpeg', 'png', 'webp', 'avif', 'gif')
  );

DROP POLICY IF EXISTS "v93 admin update catalog images" ON storage.objects;
CREATE POLICY "v93 admin update catalog images"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (bucket_id IN ('product-images', 'category-images', 'promotional-banners')
         AND public.is_admin(auth.uid()))
  WITH CHECK (bucket_id IN ('product-images', 'category-images', 'promotional-banners')
              AND public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "v93 admin delete catalog images" ON storage.objects;
CREATE POLICY "v93 admin delete catalog images"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (bucket_id IN ('product-images', 'category-images', 'promotional-banners')
         AND public.is_admin(auth.uid()));

-- ------------------------------------------------------------- user-uploads --
-- Private bucket: a user only ever sees/writes their own folder, named after
-- their auth uid. Admins may read for support purposes.
DROP POLICY IF EXISTS "v93 users read own uploads" ON storage.objects;
CREATE POLICY "v93 users read own uploads"
  ON storage.objects FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'user-uploads'
    AND (auth.uid()::text = (storage.foldername(name))[1] OR public.is_admin(auth.uid()))
  );

DROP POLICY IF EXISTS "v93 users write own uploads" ON storage.objects;
CREATE POLICY "v93 users write own uploads"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'user-uploads'
    AND auth.uid()::text = (storage.foldername(name))[1]
    AND lower(storage.extension(name)) IN ('jpg', 'jpeg', 'png', 'webp', 'avif', 'gif', 'pdf')
  );

DROP POLICY IF EXISTS "v93 users update own uploads" ON storage.objects;
CREATE POLICY "v93 users update own uploads"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (bucket_id = 'user-uploads' AND auth.uid()::text = (storage.foldername(name))[1])
  WITH CHECK (bucket_id = 'user-uploads' AND auth.uid()::text = (storage.foldername(name))[1]);

DROP POLICY IF EXISTS "v93 users delete own uploads" ON storage.objects;
CREATE POLICY "v93 users delete own uploads"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (bucket_id = 'user-uploads' AND auth.uid()::text = (storage.foldername(name))[1]);
