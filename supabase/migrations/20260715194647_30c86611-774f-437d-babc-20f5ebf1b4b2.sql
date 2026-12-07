CREATE OR REPLACE FUNCTION public.admin_exec_sql(sql text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO public, ai_workspace, extensions, pg_catalog
AS $$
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

  IF first_word IN ('select','with','show','explain','values','table') THEN
    EXECUTE 'SELECT COALESCE(jsonb_agg(t), ''[]''::jsonb) FROM (' || sql || ') t'
      INTO result;
    RETURN jsonb_build_object('rows', COALESCE(result, '[]'::jsonb));
  END IF;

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
$$;

REVOKE ALL ON FUNCTION public.admin_exec_sql(text) FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_exec_sql(text) TO service_role;

GRANT USAGE ON SCHEMA ai_workspace TO authenticated, service_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_workspace.chats TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_workspace.messages TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_workspace.files TO authenticated;
GRANT ALL ON ALL TABLES IN SCHEMA ai_workspace TO service_role;

ALTER TABLE ai_workspace.messages
  ADD COLUMN IF NOT EXISTS ui_id text,
  ADD COLUMN IF NOT EXISTS ui_message jsonb;

UPDATE ai_workspace.messages
SET ui_id = COALESCE(ui_id, id::text),
    ui_message = COALESCE(ui_message, jsonb_build_object(
      'id', id::text,
      'role', role,
      'parts', jsonb_build_array(jsonb_build_object('type', 'text', 'text', COALESCE(content, '')))
    ))
WHERE ui_id IS NULL OR ui_message IS NULL;

CREATE UNIQUE INDEX IF NOT EXISTS messages_chat_ui_id_idx ON ai_workspace.messages(chat_id, ui_id);