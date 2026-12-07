DO $$
DECLARE t record;
BEGIN
  FOR t IN
    SELECT c.relname AS tbl
      FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
     WHERE c.relkind = 'r' AND n.nspname = 'public'
  LOOP
    EXECUTE format('GRANT ALL ON public.%I TO service_role', t.tbl);

    IF EXISTS (
      SELECT 1 FROM pg_policies p
       WHERE p.schemaname = 'public' AND p.tablename = t.tbl
         AND 'authenticated' = ANY (p.roles)
    ) AND NOT EXISTS (
      SELECT 1 FROM information_schema.role_table_grants g
       WHERE g.grantee = 'authenticated' AND g.table_schema = 'public' AND g.table_name = t.tbl
         AND g.privilege_type IN ('SELECT','INSERT','UPDATE','DELETE')
    ) THEN
      EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO authenticated', t.tbl);
    END IF;

    IF EXISTS (
      SELECT 1 FROM pg_policies p
       WHERE p.schemaname = 'public' AND p.tablename = t.tbl
         AND p.cmd IN ('SELECT','ALL') AND 'anon' = ANY (p.roles)
    ) AND NOT EXISTS (
      SELECT 1 FROM information_schema.role_table_grants g
       WHERE g.grantee = 'anon' AND g.table_schema = 'public' AND g.table_name = t.tbl
         AND g.privilege_type = 'SELECT'
    ) THEN
      EXECUTE format('GRANT SELECT ON public.%I TO anon', t.tbl);
    END IF;
  END LOOP;
END $$;