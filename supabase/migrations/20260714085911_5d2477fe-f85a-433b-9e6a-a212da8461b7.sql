REVOKE EXECUTE ON FUNCTION public.prevent_non_super_admin_elevated_role() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.prevent_non_super_admin_elevated_role() TO service_role;