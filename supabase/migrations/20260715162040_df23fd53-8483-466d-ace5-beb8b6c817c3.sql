GRANT USAGE ON SCHEMA ai_workspace TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_workspace.chats TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_workspace.messages TO authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON ai_workspace.files TO authenticated;
GRANT ALL ON ALL TABLES IN SCHEMA ai_workspace TO service_role;

ALTER TABLE ai_workspace.messages
  ADD COLUMN IF NOT EXISTS ui_id text,
  ADD COLUMN IF NOT EXISTS ui_message jsonb NOT NULL DEFAULT '{}'::jsonb;

UPDATE ai_workspace.messages
SET ui_id = id::text
WHERE ui_id IS NULL;

ALTER TABLE ai_workspace.messages
  ALTER COLUMN ui_id SET NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS messages_chat_ui_id_key
  ON ai_workspace.messages(chat_id, ui_id);