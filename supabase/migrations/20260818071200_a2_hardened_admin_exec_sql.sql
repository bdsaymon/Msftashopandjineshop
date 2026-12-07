-- =========================================================
-- Harden admin_exec_sql: read-only enforcement at the DB level
-- Rejects any statement that does not start with SELECT or WITH.
-- Blocks stacked-query injection via semicolons.
-- Forces PostgreSQL transaction_read_only so embedded writes
-- inside a WITH ... CTE or subquery are rejected by the engine.
-- Only service_role can invoke this function.
-- =========================================================

CREATE OR REPLACE FUNCTION public.admin_exec_sql(sql text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public
AS $$
DECLARE
  result jsonb;
  trimmed text;
BEGIN
  trimmed := lower(trim(sql));

  IF trimmed NOT LIKE 'select%' AND trimmed NOT LIKE 'with%' THEN
    RETURN jsonb_build_object(
      'error', 'Only read-only SELECT/WITH statements are allowed; DDL, DML, and data-modification statements are rejected',
      'rejected', true
    );
  END IF;

  IF position(';' in rtrim(sql, ';')) > 0 THEN
    RETURN jsonb_build_object(
      'error', 'Multiple statements are not allowed',
      'rejected', true
    );
  END IF;

  SET LOCAL transaction_read_only = on;

  EXECUTE 'SELECT COALESCE(jsonb_agg(t), ''[]''::jsonb) FROM (' || sql || ') t'
    INTO result;

  RETURN jsonb_build_object('rows', COALESCE(result, '[]'::jsonb));
EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('error', SQLERRM, 'sqlstate', SQLSTATE);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_exec_sql(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_exec_sql(text) TO service_role;
