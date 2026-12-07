CREATE OR REPLACE FUNCTION public.ai_get_chat_messages(p_chat_id uuid, p_user_id uuid)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path TO ai_workspace, public, pg_catalog
AS $$
  SELECT COALESCE(jsonb_agg(m.ui_message ORDER BY m.created_at), '[]'::jsonb)
  FROM ai_workspace.messages m
  WHERE m.chat_id = p_chat_id
    AND m.user_id = p_user_id
    AND jsonb_typeof(m.ui_message) = 'object'
    AND m.ui_message ? 'role'
    AND m.ui_message ? 'parts';
$$;

CREATE OR REPLACE FUNCTION public.ai_save_chat_messages(
  p_chat_id uuid,
  p_user_id uuid,
  p_title text,
  p_provider text,
  p_model text,
  p_messages jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ai_workspace, public, pg_catalog
AS $$
DECLARE
  item jsonb;
  part jsonb;
  v_id text;
  v_role text;
  v_content text;
  saved_count integer := 0;
BEGIN
  INSERT INTO ai_workspace.chats (id, user_id, title, provider, model, updated_at)
  VALUES (p_chat_id, p_user_id, COALESCE(p_title, 'Admin AI Chat'), p_provider, p_model, now())
  ON CONFLICT (id) DO UPDATE SET
    title = EXCLUDED.title,
    provider = EXCLUDED.provider,
    model = EXCLUDED.model,
    updated_at = now();

  FOR item IN SELECT value FROM jsonb_array_elements(COALESCE(p_messages, '[]'::jsonb))
  LOOP
    v_id := COALESCE(item->>'id', gen_random_uuid()::text);
    v_role := item->>'role';
    v_content := '';

    IF v_role IS NULL OR NOT (item ? 'parts') THEN
      CONTINUE;
    END IF;

    FOR part IN SELECT value FROM jsonb_array_elements(COALESCE(item->'parts', '[]'::jsonb))
    LOOP
      IF part->>'type' = 'text' THEN
        v_content := CONCAT_WS(E'\n', NULLIF(v_content, ''), part->>'text');
      END IF;
    END LOOP;

    INSERT INTO ai_workspace.messages (chat_id, user_id, ui_id, role, content, ui_message, provider, model)
    VALUES (p_chat_id, p_user_id, v_id, v_role, NULLIF(v_content, ''), item, p_provider, p_model)
    ON CONFLICT (chat_id, ui_id) DO UPDATE SET
      role = EXCLUDED.role,
      content = EXCLUDED.content,
      ui_message = EXCLUDED.ui_message,
      provider = EXCLUDED.provider,
      model = EXCLUDED.model;

    saved_count := saved_count + 1;
  END LOOP;

  RETURN jsonb_build_object('ok', true, 'count', saved_count);
END;
$$;

REVOKE ALL ON FUNCTION public.ai_get_chat_messages(uuid, uuid) FROM public, anon, authenticated;
REVOKE ALL ON FUNCTION public.ai_save_chat_messages(uuid, uuid, text, text, text, jsonb) FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ai_get_chat_messages(uuid, uuid) TO service_role;
GRANT EXECUTE ON FUNCTION public.ai_save_chat_messages(uuid, uuid, text, text, text, jsonb) TO service_role;