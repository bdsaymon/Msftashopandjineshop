-- =========================================================
-- v3 — Add Money: payment_methods table
-- Date: 2026-11-30
--
-- The admin "টাকা যোগ করুন / Add Money" section manages the
-- top-up methods customers send money to (bKash, Nagad, Rocket,
-- bank, USDT, ...) and lets an admin credit a user's wallet
-- manually. Methods live here; the credit itself goes through
-- the existing adjustAdminWalletBalance server function
-- (admin_adjust_wallet_balance RPC) — never a browser-side
-- balance write.
--
-- Safe to re-run (IF NOT EXISTS / DROP POLICY IF EXISTS).
-- Apply in Supabase: Dashboard → SQL Editor → paste & run, or
-- `supabase db push`.
-- =========================================================

CREATE TABLE IF NOT EXISTS public.payment_methods (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL,
  account_number text NOT NULL DEFAULT '',
  account_type text NOT NULL DEFAULT 'Personal'
    CHECK (account_type IN ('Personal', 'Agent', 'Bank', 'Crypto')),
  description text NOT NULL DEFAULT '',
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.payment_methods ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "admin manages payment methods" ON public.payment_methods;
CREATE POLICY "admin manages payment methods" ON public.payment_methods FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()))
  WITH CHECK (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()));

DROP POLICY IF EXISTS "users read active payment methods" ON public.payment_methods;
CREATE POLICY "users read active payment methods" ON public.payment_methods FOR SELECT TO authenticated
  USING (is_active = true);

GRANT ALL ON public.payment_methods TO authenticated;
GRANT ALL ON public.payment_methods TO service_role;
