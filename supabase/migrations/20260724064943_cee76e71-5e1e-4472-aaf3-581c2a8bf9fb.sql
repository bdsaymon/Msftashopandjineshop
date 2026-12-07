
-- Revoke EXECUTE from PUBLIC/anon/authenticated on SECURITY DEFINER functions that
-- should only be invoked by triggers or the service role.
DO $$
DECLARE
  fn text;
  fns text[] := ARRAY[
    'prevent_non_super_admin_elevated_role()',
    'notify_on_order_insert()',
    'sync_admin_access_on_user()',
    'reward_referral_on_first_order()',
    'notify_on_order_status_change()',
    'handle_new_user()',
    'guard_profile_sensitive_columns()',
    'ai_get_chat_messages(uuid,uuid)',
    'admin_exec_sql(text)',
    'enforce_order_price_and_debit()',
    'ai_save_chat_messages(uuid,uuid,text,text,text,jsonb)',
    'check_device_ban(text)',
    'record_admin_attempt(text,text,boolean)'
  ];
BEGIN
  FOREACH fn IN ARRAY fns LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION public.%s FROM PUBLIC, anon, authenticated', fn);
    EXECUTE format('GRANT EXECUTE ON FUNCTION public.%s TO service_role', fn);
  END LOOP;
END $$;

-- Keep RLS-referenced helpers callable by authenticated; revoke from anon/PUBLIC.
REVOKE ALL ON FUNCTION public.has_role(uuid, public.app_role) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_super_admin(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.ai_permission_allowed(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_role(uuid, public.app_role) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_super_admin(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.ai_permission_allowed(text, uuid) TO authenticated, service_role;

-- Remove permissive WITH CHECK (true) INSERT policies on admin_login_attempts.
-- Inserts happen through record_admin_attempt (SECURITY DEFINER) as service_role.
DROP POLICY IF EXISTS "attempts insert anyone" ON public.admin_login_attempts;
DROP POLICY IF EXISTS "admin login attempts service insert" ON public.admin_login_attempts;

-- Tighten device_bans public read: no direct client reads; go through check_device_ban.
DROP POLICY IF EXISTS "device bans read public" ON public.device_bans;
CREATE POLICY "device bans admin read"
  ON public.device_bans FOR SELECT
  TO authenticated
  USING (public.has_role(auth.uid(), 'admin'::public.app_role));
