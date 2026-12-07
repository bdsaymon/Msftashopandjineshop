-- ============================================================================
-- MSFTA SHOP v9.3 — 1/6: security helpers (repair)
-- Date: 2026-12-07
--
-- Why this file exists
--   migration 20260725071328 DROPs public.has_role(uuid, public.app_role),
--   but later migrations (20261006090000, 20261130000000, ...) still create
--   policies that call it. On a project where those later files ran, every
--   statement after the first such policy was skipped, so their tables ended
--   up with RLS enabled and NO policies (deny-all) and no grants.
--
--   This file restores has_role (the app never calls it as an RPC, but RLS
--   policies do) and adds one authoritative admin predicate, public.is_admin(),
--   that understands every admin model this repo has used:
--     * admin_access (current source of truth — see admin-guard.server.ts)
--     * user_roles.role in ('admin','moderator') (legacy)
--     * super_admins.identifier (legacy single-admin gate: uuid or email)
--
-- Safe to re-run: CREATE OR REPLACE / DROP ... IF EXISTS only. No table or
-- data is dropped.
-- ============================================================================

-- ---------------------------------------------------------------- has_role --
-- 20260725071328 deleted public.has_role AFTER policies from 20260714–24 were
-- written against it. Those policies still reference it, so every SELECT on
-- the affected tables raises "function public.has_role(uuid, app_role) does
-- not exist". Restored here as an internal policy helper.
--
-- Anti-enumeration guard: unless the caller is service_role, the function
-- answers only about the caller themselves. A signed-in customer can still
-- evaluate their own policies, but cannot probe other accounts over RPC.
CREATE OR REPLACE FUNCTION public.has_role(_user_id uuid, _role public.app_role)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  caller      uuid := auth.uid();
  caller_role text := coalesce(auth.role(), '');
BEGIN
  IF _user_id IS NULL OR _role IS NULL THEN
    RETURN false;
  END IF;

  IF caller_role <> 'service_role' AND caller IS NOT NULL AND _user_id <> caller THEN
    RETURN false;
  END IF;

  IF to_regprocedure('private.has_role(uuid, public.app_role)') IS NOT NULL THEN
    RETURN private.has_role(_user_id, _role);
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.user_roles
    WHERE user_id = _user_id AND role = _role
  );
END;
$$;

REVOKE ALL ON FUNCTION public.has_role(uuid, public.app_role) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.has_role(uuid, public.app_role) TO authenticated, service_role;

-- ------------------------------------------------------------ is_super_admin --
-- Dropped by the same 20260725071328 migration, but still called by dozens of
-- policies (profiles, orders, app_config, admin_access, storage.objects, ...).
-- Restored with the identical self-only guard.
CREATE OR REPLACE FUNCTION public.is_super_admin(_uid uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  caller      uuid := auth.uid();
  caller_role text := coalesce(auth.role(), '');
BEGIN
  IF _uid IS NULL THEN
    RETURN false;
  END IF;

  IF caller_role <> 'service_role' AND caller IS NOT NULL AND _uid <> caller THEN
    RETURN false;
  END IF;

  IF to_regprocedure('private.is_super_admin(uuid)') IS NOT NULL THEN
    RETURN private.is_super_admin(_uid);
  END IF;

  RETURN EXISTS (
    SELECT 1 FROM public.super_admins s
    WHERE s.identifier = _uid::text
       OR lower(s.identifier) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
END;
$$;

REVOKE ALL ON FUNCTION public.is_super_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_super_admin(uuid) TO authenticated, service_role;

-- ---------------------------------------------------------------- is_admin --
-- Single predicate used by every policy added in this migration set.
-- Returns false (never raises) for anonymous / unknown users.
CREATE OR REPLACE FUNCTION public.is_admin(_uid uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  _email text := lower(coalesce(auth.jwt() ->> 'email', ''));
BEGIN
  IF _uid IS NULL THEN
    RETURN false;
  END IF;

  -- 1. admin_access — the source of truth used by admin-guard.server.ts
  IF to_regclass('public.admin_access') IS NOT NULL THEN
    IF EXISTS (SELECT 1 FROM public.admin_access a WHERE a.user_id = _uid) THEN
      RETURN true;
    END IF;
  END IF;

  -- 2. user_roles — legacy admin/moderator rows
  IF to_regclass('public.user_roles') IS NOT NULL THEN
    IF EXISTS (
      SELECT 1 FROM public.user_roles r
      WHERE r.user_id = _uid
        AND r.role IN ('admin'::public.app_role, 'moderator'::public.app_role)
    ) THEN
      RETURN true;
    END IF;
  END IF;

  -- 3. super_admins — legacy single-admin gate (identifier is a uuid or email)
  IF to_regclass('public.super_admins') IS NOT NULL THEN
    IF EXISTS (
      SELECT 1 FROM public.super_admins s
      WHERE s.identifier = _uid::text
         OR (_email <> '' AND lower(s.identifier) = _email)
    ) THEN
      RETURN true;
    END IF;
  END IF;

  RETURN false;
END;
$$;

REVOKE ALL ON FUNCTION public.is_admin(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_admin(uuid) TO authenticated, service_role;

-- Convenience wrapper for policies and client-side feature flags.
CREATE OR REPLACE FUNCTION public.is_current_user_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT public.is_admin(auth.uid());
$$;

REVOKE ALL ON FUNCTION public.is_current_user_admin() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_current_user_admin() TO authenticated, service_role;

-- ------------------------------------------------------------- updated_at --
-- Guard against a missing/different touch_updated_at implementation:
-- policies/triggers added later assume this exact signature.
CREATE OR REPLACE FUNCTION public.touch_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- ------------------------------------------------- role self-modification --
-- Nobody may write their own row in user_roles unless they are the
-- super-admin. Admin actions on *other* users are still allowed (the admin
-- panel writes those with the signed-in admin's JWT), and service_role
-- (auth.uid() = null, used by server functions) is unaffected.
CREATE OR REPLACE FUNCTION public.prevent_self_role_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  _uid uuid := auth.uid();
BEGIN
  IF _uid IS NULL THEN
    RETURN COALESCE(NEW, OLD);
  END IF;

  IF NOT public.is_super_admin(_uid) THEN
    IF (TG_OP IN ('UPDATE', 'DELETE') AND OLD.user_id = _uid)
       OR (TG_OP IN ('INSERT', 'UPDATE') AND NEW.user_id = _uid) THEN
      RAISE EXCEPTION 'A user may not change their own roles'
        USING ERRCODE = 'check_violation';
    END IF;
  END IF;

  RETURN COALESCE(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_self_role_change ON public.user_roles;
CREATE TRIGGER trg_prevent_self_role_change
  BEFORE INSERT OR UPDATE OR DELETE ON public.user_roles
  FOR EACH ROW EXECUTE FUNCTION public.prevent_self_role_change();
