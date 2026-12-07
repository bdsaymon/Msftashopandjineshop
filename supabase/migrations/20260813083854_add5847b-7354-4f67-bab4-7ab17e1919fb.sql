-- Pending wallet top-up requests (bKash/Nagad etc.) verified by admin-pasted SMS
CREATE TABLE IF NOT EXISTS public.wallet_topups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  order_id uuid,
  amount numeric NOT NULL CHECK (amount > 0),
  method text NOT NULL,
  sender text,
  trx_id text NOT NULL,
  trx_key text GENERATED ALWAYS AS (upper(regexp_replace(trx_id, '[^A-Za-z0-9]', '', 'g'))) STORED,
  status text NOT NULL DEFAULT 'pending',
  matched_sms text,
  approved_by uuid,
  approved_at timestamptz,
  note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS wallet_topups_trx_key_uniq ON public.wallet_topups (trx_key);
CREATE INDEX IF NOT EXISTS wallet_topups_status_idx ON public.wallet_topups (status, created_at DESC);

GRANT SELECT, INSERT ON public.wallet_topups TO authenticated;
GRANT ALL ON public.wallet_topups TO service_role;
ALTER TABLE public.wallet_topups ENABLE ROW LEVEL SECURITY;

CREATE POLICY "own topups readable" ON public.wallet_topups
  FOR SELECT TO authenticated USING (user_id = auth.uid());
CREATE POLICY "own topups insertable" ON public.wallet_topups
  FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid() AND status = 'pending');

CREATE TRIGGER trg_wallet_topups_touch BEFORE UPDATE ON public.wallet_topups
  FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();

-- Temporary admin-chat uploads: tracked so they can be purged 1 hour after upload
CREATE TABLE IF NOT EXISTS public.chat_uploads (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  bucket text NOT NULL DEFAULT 'ai-chat-uploads',
  path text NOT NULL,
  mime text,
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '1 hour')
);
CREATE INDEX IF NOT EXISTS chat_uploads_expires_idx ON public.chat_uploads (expires_at);

GRANT SELECT, INSERT ON public.chat_uploads TO authenticated;
GRANT ALL ON public.chat_uploads TO service_role;
ALTER TABLE public.chat_uploads ENABLE ROW LEVEL SECURITY;

CREATE POLICY "own uploads readable" ON public.chat_uploads
  FOR SELECT TO authenticated USING (user_id = auth.uid());
CREATE POLICY "own uploads insertable" ON public.chat_uploads
  FOR INSERT TO authenticated WITH CHECK (user_id = auth.uid());

-- Atomic, duplicate-safe wallet credit for an approved top-up request
CREATE OR REPLACE FUNCTION public.approve_wallet_topup(
  _topup_id uuid,
  _actor uuid,
  _sms text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  t public.wallet_topups%ROWTYPE;
  new_balance numeric;
BEGIN
  SELECT * INTO t FROM public.wallet_topups WHERE id = _topup_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'not_found');
  END IF;
  IF t.status <> 'pending' THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'already_processed', 'status', t.status,
                              'approved_at', t.approved_at);
  END IF;

  PERFORM set_config('app.allow_balance_write', '1', true);
  UPDATE public.profiles
     SET balance = COALESCE(balance, 0) + t.amount
   WHERE id = t.user_id
   RETURNING balance INTO new_balance;
  PERFORM set_config('app.allow_balance_write', '', true);

  UPDATE public.wallet_topups
     SET status = 'approved', approved_by = _actor, approved_at = now(), matched_sms = _sms
   WHERE id = _topup_id;

  IF t.order_id IS NOT NULL THEN
    UPDATE public.orders SET status = 'complete' WHERE id = t.order_id;
  END IF;

  INSERT INTO public.notifications (user_id, title, message, type, reference_id)
  VALUES (t.user_id, 'Wallet top-up approved',
          t.amount || ' has been added to your wallet balance.', 'wallet', t.id);

  RETURN jsonb_build_object('ok', true, 'topup_id', t.id, 'user_id', t.user_id,
                            'amount', t.amount, 'new_balance', new_balance,
                            'trx_id', t.trx_id);
END;
$$;

REVOKE ALL ON FUNCTION public.approve_wallet_topup(uuid, uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.approve_wallet_topup(uuid, uuid, text) TO service_role;