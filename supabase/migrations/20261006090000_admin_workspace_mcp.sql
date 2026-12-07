-- Admin operations, customer support, and configurable read-only MCP access.

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS low_stock_threshold integer NOT NULL DEFAULT 5
  CHECK (low_stock_threshold >= 0);

CREATE TABLE IF NOT EXISTS public.support_tickets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  subject text NOT NULL CHECK (char_length(subject) BETWEEN 1 AND 200),
  description text NOT NULL DEFAULT '',
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'in_progress', 'closed')),
  priority text NOT NULL DEFAULT 'normal' CHECK (priority IN ('low', 'normal', 'high', 'urgent')),
  assigned_to uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  last_reply_at timestamptz
);

CREATE TABLE IF NOT EXISTS public.support_ticket_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ticket_id uuid NOT NULL REFERENCES public.support_tickets(id) ON DELETE CASCADE,
  sender_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  sender_role text NOT NULL CHECK (sender_role IN ('customer', 'staff')),
  message text NOT NULL CHECK (char_length(message) BETWEEN 1 AND 10000),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.inventory_movements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  change integer NOT NULL CHECK (change <> 0),
  reason text NOT NULL,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.coupons (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE CHECK (code = upper(code)),
  description text NOT NULL DEFAULT '',
  discount_type text NOT NULL CHECK (discount_type IN ('percent', 'fixed')),
  discount_value numeric(12,2) NOT NULL CHECK (discount_value > 0),
  starts_at timestamptz,
  expires_at timestamptz,
  usage_limit integer CHECK (usage_limit IS NULL OR usage_limit > 0),
  usage_count integer NOT NULL DEFAULT 0 CHECK (usage_count >= 0),
  min_order_amount numeric(12,2) NOT NULL DEFAULT 0 CHECK (min_order_amount >= 0),
  is_active boolean NOT NULL DEFAULT true,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (discount_type <> 'percent' OR discount_value <= 100),
  CHECK (expires_at IS NULL OR starts_at IS NULL OR expires_at > starts_at)
);

CREATE TABLE IF NOT EXISTS public.coupon_redemptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  coupon_id uuid NOT NULL REFERENCES public.coupons(id) ON DELETE RESTRICT,
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  order_id uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  discount_amount numeric(12,2) NOT NULL CHECK (discount_amount >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (coupon_id, order_id)
);

CREATE TABLE IF NOT EXISTS public.wallet_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  transaction_type text NOT NULL CHECK (transaction_type IN ('topup', 'adjustment', 'refund', 'purchase')),
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  reason text NOT NULL,
  reference_id text,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.wallet_refunds (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  order_id uuid REFERENCES public.orders(id) ON DELETE SET NULL,
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  reason text NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
  requested_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  review_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  reviewed_at timestamptz
);

CREATE TABLE IF NOT EXISTS public.staff_permissions (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  page_key text NOT NULL,
  can_view boolean NOT NULL DEFAULT false,
  can_create boolean NOT NULL DEFAULT false,
  can_edit boolean NOT NULL DEFAULT false,
  can_delete boolean NOT NULL DEFAULT false,
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, page_key)
);

CREATE TABLE IF NOT EXISTS public.content_pages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug text NOT NULL UNIQUE,
  title text NOT NULL,
  summary text NOT NULL DEFAULT '',
  body text NOT NULL DEFAULT '',
  content_type text NOT NULL DEFAULT 'page' CHECK (content_type IN ('page', 'faq', 'policy', 'blog')),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'published', 'archived')),
  published_at timestamptz,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.mcp_server_settings (
  id text PRIMARY KEY DEFAULT 'default' CHECK (id = 'default'),
  enabled boolean NOT NULL DEFAULT true,
  allowed_tools text[] NOT NULL DEFAULT '{}',
  data_scopes text[] NOT NULL DEFAULT '{}',
  custom_instructions text NOT NULL DEFAULT '',
  include_customer_email boolean NOT NULL DEFAULT false,
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.mcp_client_access (
  client_id text PRIMARY KEY CHECK (char_length(client_id) BETWEEN 1 AND 200),
  client_name text NOT NULL CHECK (char_length(client_name) BETWEEN 1 AND 120),
  allowed_tools text[] NOT NULL DEFAULT '{}',
  allowed_scopes text[] NOT NULL DEFAULT '{}',
  enabled boolean NOT NULL DEFAULT false,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.mcp_server_settings (id) VALUES ('default') ON CONFLICT (id) DO NOTHING;

CREATE INDEX IF NOT EXISTS support_tickets_status_created_idx ON public.support_tickets(status, created_at DESC);
CREATE INDEX IF NOT EXISTS support_ticket_messages_ticket_created_idx ON public.support_ticket_messages(ticket_id, created_at);
CREATE INDEX IF NOT EXISTS inventory_movements_product_created_idx ON public.inventory_movements(product_id, created_at DESC);
CREATE INDEX IF NOT EXISTS coupons_active_expires_idx ON public.coupons(is_active, expires_at);
CREATE INDEX IF NOT EXISTS wallet_transactions_user_created_idx ON public.wallet_transactions(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS wallet_refunds_status_created_idx ON public.wallet_refunds(status, created_at DESC);

ALTER TABLE public.support_tickets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.support_ticket_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coupons ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coupon_redemptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.wallet_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.wallet_refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.staff_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.content_pages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mcp_server_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.mcp_client_access ENABLE ROW LEVEL SECURITY;

CREATE POLICY "ticket owner or admin reads tickets" ON public.support_tickets FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()));
CREATE POLICY "customers create own tickets" ON public.support_tickets FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid());
CREATE POLICY "admin manages support tickets" ON public.support_tickets FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()))
  WITH CHECK (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()));

CREATE POLICY "ticket owner or admin reads messages" ON public.support_ticket_messages FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.support_tickets t WHERE t.id = ticket_id AND
    (t.user_id = auth.uid() OR public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()))));
CREATE POLICY "customer replies to own open tickets" ON public.support_ticket_messages FOR INSERT TO authenticated
  WITH CHECK (sender_id = auth.uid() AND sender_role = 'customer' AND EXISTS (
    SELECT 1 FROM public.support_tickets t WHERE t.id = ticket_id AND t.user_id = auth.uid() AND t.status <> 'closed'));
CREATE POLICY "admin manages ticket messages" ON public.support_ticket_messages FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()))
  WITH CHECK (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()));

CREATE POLICY "admin manages inventory movements" ON public.inventory_movements FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()))
  WITH CHECK (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()));
CREATE POLICY "admin manages coupons" ON public.coupons FOR ALL TO authenticated
  USING (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()))
  WITH CHECK (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()));
CREATE POLICY "admin reads coupon redemptions" ON public.coupon_redemptions FOR SELECT TO authenticated
  USING (public.has_role(auth.uid(), 'admin') OR public.is_super_admin(auth.uid()));
CREATE POLICY "customer reads own coupon redemptions" ON public.coupon_redemptions FOR SELECT TO authenticated
  USING (user_id = auth.uid());
CREATE POLICY "admin manages coupon redemptions" ON public.coupon_redemptions FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid())) WITH CHECK (public.is_super_admin(auth.uid()));

CREATE POLICY "user reads own wallet transactions" ON public.wallet_transactions FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_super_admin(auth.uid()));
CREATE POLICY "super admin manages wallet transactions" ON public.wallet_transactions FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid())) WITH CHECK (public.is_super_admin(auth.uid()));
CREATE POLICY "user reads own refund requests" ON public.wallet_refunds FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_super_admin(auth.uid()));
CREATE POLICY "user requests own refund" ON public.wallet_refunds FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid() AND status = 'pending');
CREATE POLICY "super admin manages refunds" ON public.wallet_refunds FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid())) WITH CHECK (public.is_super_admin(auth.uid()));

CREATE POLICY "super admin manages staff permissions" ON public.staff_permissions FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid())) WITH CHECK (public.is_super_admin(auth.uid()));
CREATE POLICY "admin reads published content" ON public.content_pages FOR SELECT TO anon, authenticated
  USING (status = 'published');
CREATE POLICY "super admin manages content pages" ON public.content_pages FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid())) WITH CHECK (public.is_super_admin(auth.uid()));
CREATE POLICY "super admin manages MCP settings" ON public.mcp_server_settings FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid())) WITH CHECK (public.is_super_admin(auth.uid()));
CREATE POLICY "super admin manages MCP client access" ON public.mcp_client_access FOR ALL TO authenticated
  USING (public.is_super_admin(auth.uid())) WITH CHECK (public.is_super_admin(auth.uid()));

GRANT SELECT, INSERT ON public.support_tickets TO authenticated;
GRANT SELECT, INSERT ON public.support_ticket_messages TO authenticated;
GRANT ALL ON public.inventory_movements, public.coupons, public.coupon_redemptions,
  public.wallet_transactions, public.wallet_refunds, public.staff_permissions,
  public.content_pages, public.mcp_server_settings TO authenticated;
GRANT ALL ON public.mcp_client_access TO authenticated;

-- All privileged money/stock writes are performed transactionally in the database.
CREATE OR REPLACE FUNCTION public.adjust_admin_inventory_stock(_product_id uuid, _change integer, _reason text)
RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE new_stock integer;
BEGIN
  IF NOT public.is_super_admin(auth.uid()) THEN RAISE EXCEPTION 'super-admin access required'; END IF;
  IF _change = 0 OR abs(_change) > 100000 OR char_length(trim(_reason)) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'invalid stock adjustment';
  END IF;
  UPDATE public.products SET stock = stock + _change WHERE id = _product_id AND stock + _change >= 0 RETURNING stock INTO new_stock;
  IF NOT FOUND THEN RAISE EXCEPTION 'product not found or stock cannot be negative'; END IF;
  INSERT INTO public.inventory_movements(product_id, change, reason, actor_id)
    VALUES (_product_id, _change, trim(_reason), auth.uid());
  RETURN new_stock;
END; $$;
REVOKE ALL ON FUNCTION public.adjust_admin_inventory_stock(uuid, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adjust_admin_inventory_stock(uuid, integer, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_adjust_wallet_balance(_user_id uuid, _amount numeric, _reason text, _actor uuid)
RETURNS numeric LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE new_balance numeric;
BEGIN
  IF NOT public.is_super_admin(_actor) THEN RAISE EXCEPTION 'super-admin access required'; END IF;
  IF _amount = 0 OR abs(_amount) > 1000000 OR char_length(trim(_reason)) NOT BETWEEN 1 AND 500 THEN
    RAISE EXCEPTION 'invalid wallet adjustment';
  END IF;
  PERFORM 1 FROM public.profiles WHERE id = _user_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'user not found'; END IF;
  PERFORM set_config('app.allow_balance_write', '1', true);
  UPDATE public.profiles SET balance = COALESCE(balance, 0) + _amount
    WHERE id = _user_id AND COALESCE(balance, 0) + _amount >= 0 RETURNING balance INTO new_balance;
  PERFORM set_config('app.allow_balance_write', '', true);
  IF NOT FOUND THEN RAISE EXCEPTION 'wallet balance cannot be negative'; END IF;
  INSERT INTO public.wallet_transactions(user_id, transaction_type, amount, reason, actor_id)
    VALUES (_user_id, 'adjustment', _amount, trim(_reason), _actor);
  INSERT INTO public.notifications(user_id, title, message, type, reference_id)
    VALUES (_user_id, 'Wallet balance updated', trim(_reason), 'wallet', _user_id::text);
  RETURN new_balance;
END; $$;
REVOKE ALL ON FUNCTION public.admin_adjust_wallet_balance(uuid, numeric, text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_adjust_wallet_balance(uuid, numeric, text, uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.log_approved_wallet_topup_transaction()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF OLD.status = 'pending' AND NEW.status = 'approved' THEN
    INSERT INTO public.wallet_transactions(user_id, transaction_type, amount, reason, reference_id, actor_id)
      VALUES (NEW.user_id, 'topup', NEW.amount, 'Approved wallet top-up', NEW.id::text, NEW.approved_by);
  END IF;
  RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS trg_log_approved_wallet_topup ON public.wallet_topups;
CREATE TRIGGER trg_log_approved_wallet_topup AFTER UPDATE OF status ON public.wallet_topups
  FOR EACH ROW EXECUTE FUNCTION public.log_approved_wallet_topup_transaction();
