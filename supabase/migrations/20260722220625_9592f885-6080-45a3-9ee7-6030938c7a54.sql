DROP POLICY IF EXISTS "attempts read own device" ON public.admin_login_attempts;
DROP POLICY IF EXISTS "attempts insert public" ON public.admin_login_attempts;

CREATE POLICY "admin login attempts admin read"
ON public.admin_login_attempts FOR SELECT
TO authenticated
USING (public.has_role(auth.uid(), 'admin'));

CREATE POLICY "admin login attempts service insert"
ON public.admin_login_attempts FOR INSERT
TO authenticated, anon
WITH CHECK (true);

DROP POLICY IF EXISTS "bans insert public" ON public.device_bans;
DROP POLICY IF EXISTS "bans update public" ON public.device_bans;
DROP POLICY IF EXISTS "bans read public" ON public.device_bans;

CREATE POLICY "device bans read public"
ON public.device_bans FOR SELECT
TO authenticated, anon
USING (true);

CREATE POLICY "device bans admin insert"
ON public.device_bans FOR INSERT
TO authenticated
WITH CHECK (public.has_role(auth.uid(), 'admin'));

CREATE POLICY "device bans admin update"
ON public.device_bans FOR UPDATE
TO authenticated
USING (public.has_role(auth.uid(), 'admin'))
WITH CHECK (public.has_role(auth.uid(), 'admin'));