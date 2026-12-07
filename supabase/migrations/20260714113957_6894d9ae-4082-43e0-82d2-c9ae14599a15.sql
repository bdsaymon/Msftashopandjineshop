
-- Backfill admin_access from super_admins for existing confirmed users
INSERT INTO public.admin_access (user_id, email)
SELECT u.id, u.email
FROM auth.users u
JOIN public.super_admins sa
  ON (sa.kind='email' AND lower(trim(u.email)) = lower(trim(sa.identifier)))
  OR (sa.kind='user_id' AND sa.identifier = u.id::text)
WHERE u.email_confirmed_at IS NOT NULL
ON CONFLICT (user_id) DO UPDATE SET email = EXCLUDED.email;

-- Trigger to auto-add on signup if in super_admins list
CREATE OR REPLACE FUNCTION public.sync_admin_access_on_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.super_admins sa
    WHERE (sa.kind='email' AND lower(trim(NEW.email)) = lower(trim(sa.identifier)))
       OR (sa.kind='user_id' AND sa.identifier = NEW.id::text)
  ) THEN
    INSERT INTO public.admin_access (user_id, email)
    VALUES (NEW.id, NEW.email)
    ON CONFLICT (user_id) DO UPDATE SET email = EXCLUDED.email;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS sync_admin_access_after_user_insert ON auth.users;
CREATE TRIGGER sync_admin_access_after_user_insert
AFTER INSERT OR UPDATE OF email, email_confirmed_at ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.sync_admin_access_on_user();
