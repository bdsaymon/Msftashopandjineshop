-- Payment verification foundation

CREATE TABLE IF NOT EXISTS public.payment_api_keys (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  key_hash text NOT NULL UNIQUE,
  key_prefix text NOT NULL,
  label text NOT NULL,
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  last_used_at timestamptz,
  revoked_at timestamptz,
  status text NOT NULL DEFAULT 'active'
);
GRANT ALL ON public.payment_api_keys TO service_role;
GRANT SELECT ON public.payment_api_keys TO authenticated;
ALTER TABLE public.payment_api_keys ENABLE ROW LEVEL SECURITY;
CREATE POLICY "payment_api_keys_admin_read" ON public.payment_api_keys
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS public.payment_sms_inbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  trx_id text NOT NULL,
  trx_key text GENERATED ALWAYS AS (upper(regexp_replace(trx_id, '[^A-Za-z0-9]', '', 'g'))) STORED,
  amount numeric,
  sender_number text,
  payment_method text NOT NULL DEFAULT 'unknown',
  raw_sms_text text,
  received_at timestamptz NOT NULL DEFAULT now(),
  consumed_at timestamptz,
  matched_log_id uuid,
  api_key_id uuid REFERENCES public.payment_api_keys(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS payment_sms_inbox_trx_key_uidx ON public.payment_sms_inbox (trx_key);
GRANT ALL ON public.payment_sms_inbox TO service_role;
GRANT SELECT ON public.payment_sms_inbox TO authenticated;
ALTER TABLE public.payment_sms_inbox ENABLE ROW LEVEL SECURITY;
CREATE POLICY "payment_sms_inbox_admin_read" ON public.payment_sms_inbox
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

CREATE TABLE IF NOT EXISTS public.payment_verification_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  user_id uuid,
  customer_submitted_trx_id text,
  sms_trx_id text,
  trx_key text GENERATED ALWAYS AS (upper(regexp_replace(coalesce(customer_submitted_trx_id, ''), '[^A-Za-z0-9]', '', 'g'))) STORED,
  amount numeric,
  sms_amount numeric,
  sender_number text,
  payment_method text,
  raw_sms_text text,
  status text NOT NULL DEFAULT 'pending',
  attempt_no integer NOT NULL DEFAULT 1,
  note text,
  reviewed_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  verified_at timestamptz
);
CREATE UNIQUE INDEX IF NOT EXISTS payment_verification_verified_trx_uidx
  ON public.payment_verification_logs (trx_key)
  WHERE status = 'verified' AND trx_key <> '';
CREATE INDEX IF NOT EXISTS payment_verification_order_idx ON public.payment_verification_logs (order_id);
CREATE INDEX IF NOT EXISTS payment_verification_status_idx ON public.payment_verification_logs (status);

GRANT ALL ON public.payment_verification_logs TO service_role;
GRANT SELECT ON public.payment_verification_logs TO authenticated;
ALTER TABLE public.payment_verification_logs ENABLE ROW LEVEL SECURITY;
CREATE POLICY "payment_verification_own_read" ON public.payment_verification_logs
  FOR SELECT TO authenticated
  USING (user_id = auth.uid());
CREATE POLICY "payment_verification_admin_read" ON public.payment_verification_logs
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_access aa WHERE aa.user_id = auth.uid()));

ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS payment_status text NOT NULL DEFAULT 'unpaid';
ALTER TABLE public.orders ADD COLUMN IF NOT EXISTS verified_at timestamptz;