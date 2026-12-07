CREATE OR REPLACE FUNCTION public.admin_exec_sql(sql text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'ai_workspace', 'extensions'
AS $function$
DECLARE
  result jsonb;
  trimmed text;
  first_word text;
  stmt text;
  stmts text[];
  results jsonb := '[]'::jsonb;
BEGIN
  trimmed := lower(trim(sql));
  first_word := split_part(trimmed, ' ', 1);

  -- Single read → return rows directly (backwards compatible)
  IF first_word IN ('select','with','show','explain','values','table') THEN
    EXECUTE 'SELECT COALESCE(jsonb_agg(t), ''[]''::jsonb) FROM (' || sql || ') t'
      INTO result;
    RETURN jsonb_build_object('rows', result);
  END IF;

  -- Multi-statement writes: split on ; (naive but works for AI-generated bulk updates)
  stmts := ARRAY(
    SELECT s FROM unnest(string_to_array(sql, ';')) s
    WHERE length(trim(s)) > 0
  );

  IF array_length(stmts, 1) IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'command', 'noop');
  END IF;

  FOREACH stmt IN ARRAY stmts LOOP
    EXECUTE stmt;
    results := results || jsonb_build_array(jsonb_build_object('ok', true, 'stmt', left(trim(stmt), 200)));
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'count', array_length(stmts, 1), 'results', results);

EXCEPTION WHEN OTHERS THEN
  RETURN jsonb_build_object('error', SQLERRM, 'sqlstate', SQLSTATE);
END;
$function$;