-- =========================================================
-- v9.3 — Live Chat ↔ Telegram bridge
-- Date: 2026-12-05
--
-- Visitor (website widget, human mode) ⇄ admin (Telegram bot).
-- Single-tenant shop: no tenant columns, schema kept simple.
--
-- Tables:
--   live_chat_conversations  — one row per visitor chat thread.
--   live_chat_messages       — visitor/admin messages in a thread.
--   live_chat_pairing_codes  — one-time /start <code> codes (sha256
--                              hash only — the plain code is never stored).
--   live_chat_admin_link     — single row (id = 1): the Telegram chat id
--                              linked by pairing. Fallback only — env
--                              TELEGRAM_ADMIN_CHAT_ID always wins when set.
--
-- Access model (deliberate):
--   RLS is ON on all four tables with NO policies for anon /
--   authenticated, so no browser client can read or write them
--   directly. Every read/write goes through the service-role client
--   inside server code only:
--     visitor  → POST/GET /api/public/live-chat (server checks that
--               the conversation's guest_session_id matches the
--               caller's guest id before returning/inserting)
--     admin    → Telegram webhook (server checks the admin chat id)
--               + admin server functions (admin-only, for pairing)
--   That is also why the widget polls the API route every 3s instead
--   of a Supabase realtime subscription: realtime would need anon
--   read grants on the messages table.
--
-- Safe to re-run (IF NOT EXISTS / DROP POLICY IF EXISTS).
-- Apply in Supabase: Dashboard → SQL Editor → paste & run, or
-- `supabase db push`.
-- =========================================================

CREATE TABLE IF NOT EXISTS public.live_chat_conversations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  guest_session_id text NOT NULL,
  user_id uuid NULL,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'closed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  last_admin_reply_at timestamptz NULL
);
CREATE INDEX IF NOT EXISTS live_chat_conversations_guest_idx
  ON public.live_chat_conversations (guest_session_id, updated_at DESC);
CREATE INDEX IF NOT EXISTS live_chat_conversations_status_idx
  ON public.live_chat_conversations (status, updated_at DESC);

CREATE TABLE IF NOT EXISTS public.live_chat_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  conversation_id uuid NOT NULL REFERENCES public.live_chat_conversations (id) ON DELETE CASCADE,
  sender text NOT NULL CHECK (sender IN ('visitor', 'admin')),
  text text NOT NULL CHECK (char_length(text) >= 1 AND char_length(text) <= 2000),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS live_chat_messages_conversation_idx
  ON public.live_chat_messages (conversation_id, created_at ASC);

CREATE TABLE IF NOT EXISTS public.live_chat_pairing_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code_hash text NOT NULL UNIQUE,
  expires_at timestamptz NOT NULL,
  used_at timestamptz NULL,
  created_by uuid NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS live_chat_pairing_codes_expires_idx
  ON public.live_chat_pairing_codes (expires_at);

CREATE TABLE IF NOT EXISTS public.live_chat_admin_link (
  id integer PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  telegram_chat_id text NOT NULL,
  linked_via text NOT NULL DEFAULT 'pairing',
  linked_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- RLS on, no policies: deny-by-default for anon/authenticated.
-- Service role bypasses RLS; server code is the only reader/writer.
ALTER TABLE public.live_chat_conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_pairing_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.live_chat_admin_link ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.live_chat_conversations FROM anon, authenticated;
REVOKE ALL ON public.live_chat_messages FROM anon, authenticated;
REVOKE ALL ON public.live_chat_pairing_codes FROM anon, authenticated;
REVOKE ALL ON public.live_chat_admin_link FROM anon, authenticated;
GRANT ALL ON public.live_chat_conversations TO service_role;
GRANT ALL ON public.live_chat_messages TO service_role;
GRANT ALL ON public.live_chat_pairing_codes TO service_role;
GRANT ALL ON public.live_chat_admin_link TO service_role;
