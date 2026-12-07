-- Create product-images storage bucket for local image hosting
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('product-images', 'product-images', true, 5242880, ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT (id) DO NOTHING;

-- Allow anonymous users to read product images
INSERT INTO storage.policy (id, bucket_name, name, definition)
VALUES (
  'product-images-public-read',
  'product-images',
  'Public read access for product images',
  '(bucket_id = ''product-images'' AND auth.role() = ''anon'') OR (bucket_id = ''product-images'' AND auth.uid() IS NOT NULL)'::boolean
)
ON CONFLICT (id) DO UPDATE SET definition = EXCLUDED.definition;