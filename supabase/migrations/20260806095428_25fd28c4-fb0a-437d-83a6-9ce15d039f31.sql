REVOKE ALL ON FUNCTION public.partner_wallet_debit(uuid, numeric, text) FROM anon, authenticated, PUBLIC;
GRANT EXECUTE ON FUNCTION public.partner_wallet_debit(uuid, numeric, text) TO service_role;