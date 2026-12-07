-- =========================================================
-- Product image storage hardening
-- Ensures authenticated admins can upload/repair product images
-- and provides a check_missing_product_images() RPC.
-- =========================================================

-- Ensure the product-images bucket exists with generous limits
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'product-images',
  'product-images',
  true,
  10485760,
  ARRAY['image/jpeg', 'image/png', 'image/webp']
) ON CONFLICT (id) DO UPDATE SET
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- Public read policy: anyone can read product images (bucket is public)
INSERT INTO storage.policy (id, bucket_name, name, definition)
VALUES (
  'product-images-public-read',
  'product-images',
  'Public read access for product images',
  '(bucket_id = ''product-images'' AND auth.role() = ''anon'') OR (bucket_id = ''product-images'' AND auth.uid() IS NOT NULL)'::boolean
)
ON CONFLICT (id) DO UPDATE SET definition = EXCLUDED.definition;

-- Authenticated upload policy: admin users can upload/update/delete product images
INSERT INTO storage.policy (id, bucket_name, name, definition)
VALUES (
  'product-images-admin-upload',
  'product-images',
  'Admin upload for product images',
  '(bucket_id = ''product-images'' AND auth.uid() IS NOT NULL AND EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()))'::boolean
)
ON CONFLICT (id) DO UPDATE SET definition = EXCLUDED.definition;

-- Helper function: returns rows of products with missing or NULL image URLs
CREATE OR REPLACE FUNCTION public.check_missing_product_images()
RETURNS TABLE (product_id uuid, slug text, missing_image boolean)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    p.id AS product_id,
    p.slug AS slug,
    (p.image IS NULL OR trim(coalesce(p.image, '')) = '') AS missing_image
  FROM public.products p
  WHERE p.image IS NULL OR trim(coalesce(p.image, '')) = '';
$$;

REVOKE EXECUTE ON FUNCTION public.check_missing_product_images() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_missing_product_images() TO authenticated, service_role;
