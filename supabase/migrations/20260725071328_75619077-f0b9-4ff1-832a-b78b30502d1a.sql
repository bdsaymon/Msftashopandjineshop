
-- 1. Private schema for admin-check helpers (not exposed by PostgREST)
CREATE SCHEMA IF NOT EXISTS private;
GRANT USAGE ON SCHEMA private TO authenticated, service_role;

-- 2. Recreate helpers in `private`
CREATE OR REPLACE FUNCTION private.is_super_admin(_uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $fn$
  SELECT EXISTS (
    SELECT 1
    FROM auth.users u
    JOIN public.super_admins sa
      ON (sa.kind = 'email' AND lower(trim(u.email)) = lower(trim(sa.identifier)))
      OR (sa.kind = 'user_id' AND sa.identifier = u.id::text)
    WHERE u.id = _uid
      AND u.email_confirmed_at IS NOT NULL
  );
$fn$;

CREATE OR REPLACE FUNCTION private.has_role(_user_id uuid, _role public.app_role)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $fn$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles
    WHERE user_id = _user_id
      AND role = _role
  );
$fn$;

CREATE OR REPLACE FUNCTION private.ai_permission_allowed(_key text, _uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $fn$
  SELECT CASE
    WHEN private.is_super_admin(_uid) THEN true
    ELSE COALESCE((SELECT enabled FROM public.ai_permissions WHERE key = _key), false)
  END;
$fn$;

REVOKE ALL ON FUNCTION private.is_super_admin(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.has_role(uuid, public.app_role) FROM PUBLIC;
REVOKE ALL ON FUNCTION private.ai_permission_allowed(text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.is_super_admin(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.has_role(uuid, public.app_role) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION private.ai_permission_allowed(text, uuid) TO authenticated, service_role;

-- 3. Rewrite policies referencing the public-schema helpers so RLS calls the private copies

-- public.admin_login_attempts
DROP POLICY IF EXISTS "admin login attempts admin read" ON public.admin_login_attempts;
CREATE POLICY "admin login attempts admin read"
ON public.admin_login_attempts
FOR SELECT
USING (private.has_role(auth.uid(), 'admin'::public.app_role));

-- public.device_bans
DROP POLICY IF EXISTS "device bans admin read" ON public.device_bans;
CREATE POLICY "device bans admin read"
ON public.device_bans
FOR SELECT
USING (private.has_role(auth.uid(), 'admin'::public.app_role));

DROP POLICY IF EXISTS "device bans admin insert" ON public.device_bans;
CREATE POLICY "device bans admin insert"
ON public.device_bans
FOR INSERT
WITH CHECK (private.has_role(auth.uid(), 'admin'::public.app_role));

DROP POLICY IF EXISTS "device bans admin update" ON public.device_bans;
CREATE POLICY "device bans admin update"
ON public.device_bans
FOR UPDATE
USING (private.has_role(auth.uid(), 'admin'::public.app_role))
WITH CHECK (private.has_role(auth.uid(), 'admin'::public.app_role));

-- ai_workspace.chats
DROP POLICY IF EXISTS "own chats" ON ai_workspace.chats;
DROP POLICY IF EXISTS "chats own" ON ai_workspace.chats;
CREATE POLICY "chats own"
ON ai_workspace.chats
FOR ALL
USING (auth.uid() = user_id OR private.is_super_admin(auth.uid()))
WITH CHECK (auth.uid() = user_id OR private.is_super_admin(auth.uid()));

-- ai_workspace.messages
DROP POLICY IF EXISTS "own messages" ON ai_workspace.messages;
DROP POLICY IF EXISTS "messages own" ON ai_workspace.messages;
CREATE POLICY "messages own"
ON ai_workspace.messages
FOR ALL
USING (auth.uid() = user_id OR private.is_super_admin(auth.uid()))
WITH CHECK (auth.uid() = user_id OR private.is_super_admin(auth.uid()));

-- ai_workspace.files
DROP POLICY IF EXISTS "own files" ON ai_workspace.files;
DROP POLICY IF EXISTS "files own" ON ai_workspace.files;
CREATE POLICY "files own"
ON ai_workspace.files
FOR ALL
USING (auth.uid() = user_id OR private.is_super_admin(auth.uid()))
WITH CHECK (auth.uid() = user_id OR private.is_super_admin(auth.uid()));

-- ai_workspace.storage_cleanup_queue
DROP POLICY IF EXISTS "super admin sees queue" ON ai_workspace.storage_cleanup_queue;
CREATE POLICY "super admin sees queue"
ON ai_workspace.storage_cleanup_queue
FOR SELECT
USING (private.is_super_admin(auth.uid()));

-- storage.objects (ai-chat-uploads)
DROP POLICY IF EXISTS "ai-chat-uploads own read" ON storage.objects;
CREATE POLICY "ai-chat-uploads own read"
ON storage.objects
FOR SELECT
USING (
  bucket_id = 'ai-chat-uploads'
  AND ((auth.uid())::text = (storage.foldername(name))[1] OR private.is_super_admin(auth.uid()))
);

DROP POLICY IF EXISTS "ai-chat-uploads own delete" ON storage.objects;
CREATE POLICY "ai-chat-uploads own delete"
ON storage.objects
FOR DELETE
USING (
  bucket_id = 'ai-chat-uploads'
  AND ((auth.uid())::text = (storage.foldername(name))[1] OR private.is_super_admin(auth.uid()))
);

DROP POLICY IF EXISTS "ai-chat-uploads own update" ON storage.objects;
CREATE POLICY "ai-chat-uploads own update"
ON storage.objects
FOR UPDATE
USING (
  bucket_id = 'ai-chat-uploads'
  AND ((auth.uid())::text = (storage.foldername(name))[1] OR private.is_super_admin(auth.uid()))
);

-- 4. Update any function bodies that still call the public copies
CREATE OR REPLACE FUNCTION public.ai_permission_allowed(_key text, _uid uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public
AS $fn$
  SELECT private.ai_permission_allowed(_key, _uid);
$fn$;

-- 5. Drop public copies of has_role and is_super_admin; keep public.ai_permission_allowed
-- as a thin wrapper so any lingering references (types.ts, external callers) don't break,
-- but revoke API access from anon/authenticated so it isn't callable via PostgREST.
DROP FUNCTION IF EXISTS public.has_role(uuid, public.app_role);
DROP FUNCTION IF EXISTS public.is_super_admin(uuid);

REVOKE ALL ON FUNCTION public.ai_permission_allowed(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ai_permission_allowed(text, uuid) TO service_role;
