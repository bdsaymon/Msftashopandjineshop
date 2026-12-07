CREATE SCHEMA IF NOT EXISTS setup;
CREATE OR REPLACE FUNCTION setup.exec_sql(sql text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
AS $fn$
BEGIN
  EXECUTE sql;
END;
$fn$;
REVOKE ALL ON SCHEMA setup FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION setup.exec_sql(text) FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA setup TO sandbox_exec;
GRANT EXECUTE ON FUNCTION setup.exec_sql(text) TO sandbox_exec;