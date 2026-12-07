-- ============================================================================
-- MSFTA SHOP v9.3 — restore security helpers used by RLS policies
-- Date: 2026-10-05 (placed before 20261006090000, which calls them)
--
-- 20260725071328 deletes public.has_role() and public.is_super_admin() after
-- policies from 20260714–24 were written against them. Everything that runs
-- afterwards — including 20261006090000_admin_workspace_mcp.sql and
-- 20261130000000_payment_methods.sql — aborts on the first policy that calls
-- them, so those files stop half-way: tables exist, but their grants, policies,
-- helper functions and triggers never get created.
--
-- Restoring the two helpers here lets the rest of the chain apply normally.
-- Both are internal policy helpers (no anon access) and answer only about the
-- caller unless the caller is service_role, so they cannot be used to probe
-- other accounts over PostgREST.
--
-- The final v9.3 file (20261207140000) re-asserts these plus public.is_admin().
-- Safe to re-run.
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
