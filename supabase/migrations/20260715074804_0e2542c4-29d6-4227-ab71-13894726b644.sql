
CREATE SCHEMA IF NOT EXISTS ai_workspace;
GRANT USAGE ON SCHEMA ai_workspace TO authenticated, service_role;

-- chats
CREATE TABLE ai_workspace.chats (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  title text,
  provider text,
  model text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_workspace.chats TO authenticated;
GRANT ALL ON ai_workspace.chats TO service_role;
ALTER TABLE ai_workspace.chats ENABLE ROW LEVEL SECURITY;
CREATE POLICY "own chats" ON ai_workspace.chats FOR ALL TO authenticated
  USING (auth.uid() = user_id OR public.is_super_admin(auth.uid()))
  WITH CHECK (auth.uid() = user_id OR public.is_super_admin(auth.uid()));
CREATE INDEX idx_ws_chats_user ON ai_workspace.chats(user_id, created_at DESC);

-- files
CREATE TABLE ai_workspace.files (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  chat_id uuid NOT NULL REFERENCES ai_workspace.chats(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  storage_path text NOT NULL,
  file_type text NOT NULL,
  original_name text,
  size_bytes bigint,
  status text NOT NULL DEFAULT 'pending',
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_workspace.files TO authenticated;
GRANT ALL ON ai_workspace.files TO service_role;
ALTER TABLE ai_workspace.files ENABLE ROW LEVEL SECURITY;
CREATE POLICY "own files" ON ai_workspace.files FOR ALL TO authenticated
  USING (auth.uid() = user_id OR public.is_super_admin(auth.uid()))
  WITH CHECK (auth.uid() = user_id OR public.is_super_admin(auth.uid()));
CREATE INDEX idx_ws_files_chat ON ai_workspace.files(chat_id);
CREATE INDEX idx_ws_files_status ON ai_workspace.files(status);

-- messages
CREATE TABLE ai_workspace.messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  chat_id uuid NOT NULL REFERENCES ai_workspace.chats(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  role text NOT NULL,
  content text,
  file_ids uuid[] NOT NULL DEFAULT ARRAY[]::uuid[],
  provider text,
  model text,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_workspace.messages TO authenticated;
GRANT ALL ON ai_workspace.messages TO service_role;
ALTER TABLE ai_workspace.messages ENABLE ROW LEVEL SECURITY;
CREATE POLICY "own messages" ON ai_workspace.messages FOR ALL TO authenticated
  USING (auth.uid() = user_id OR public.is_super_admin(auth.uid()))
  WITH CHECK (auth.uid() = user_id OR public.is_super_admin(auth.uid()));
CREATE INDEX idx_ws_messages_chat ON ai_workspace.messages(chat_id, created_at);

-- storage cleanup queue
CREATE TABLE ai_workspace.storage_cleanup_queue (
  id bigserial PRIMARY KEY,
  chat_id uuid NOT NULL,
  user_id uuid,
  requested_at timestamptz NOT NULL DEFAULT now(),
  processed boolean NOT NULL DEFAULT false,
  processed_at timestamptz
);
GRANT SELECT ON ai_workspace.storage_cleanup_queue TO authenticated;
GRANT ALL ON ai_workspace.storage_cleanup_queue TO service_role;
ALTER TABLE ai_workspace.storage_cleanup_queue ENABLE ROW LEVEL SECURITY;
CREATE POLICY "super admin sees queue" ON ai_workspace.storage_cleanup_queue FOR SELECT TO authenticated
  USING (public.is_super_admin(auth.uid()));

-- trigger: enqueue storage cleanup on chat delete
CREATE OR REPLACE FUNCTION ai_workspace.notify_chat_deleted()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ai_workspace, public
AS $$
BEGIN
  INSERT INTO ai_workspace.storage_cleanup_queue(chat_id, user_id, requested_at)
  VALUES (OLD.id, OLD.user_id, now());
  RETURN OLD;
END;
$$;

CREATE TRIGGER trg_ws_chat_delete
BEFORE DELETE ON ai_workspace.chats
FOR EACH ROW EXECUTE FUNCTION ai_workspace.notify_chat_deleted();

-- touch updated_at on chats
CREATE TRIGGER trg_ws_chats_touch
BEFORE UPDATE ON ai_workspace.chats
FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
