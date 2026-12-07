ALTER TABLE public.payment_gateways
  ADD COLUMN IF NOT EXISTS logo_url text,
  ADD COLUMN IF NOT EXISTS account_value text,
  ADD COLUMN IF NOT EXISTS instructions text,
  ADD COLUMN IF NOT EXISTS network text;

COMMENT ON COLUMN public.payment_gateways.logo_url IS 'Public logo URL shown in admin and checkout.';
COMMENT ON COLUMN public.payment_gateways.account_value IS 'Receiver phone number, bank IBAN/account, Binance UID, Bybit UID, or crypto wallet address.';
COMMENT ON COLUMN public.payment_gateways.network IS 'Payment network, e.g. STC, Bank, TRC20, BEP20.';
COMMENT ON COLUMN public.payment_gateways.instructions IS 'Customer-facing payment instructions.';