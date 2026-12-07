
-- ============ Performance Indexes ============
CREATE INDEX IF NOT EXISTS products_status_created_idx ON public.products (status, created_at DESC);
CREATE INDEX IF NOT EXISTS products_category_key_idx   ON public.products (category_key);
CREATE INDEX IF NOT EXISTS products_category_id_idx    ON public.products (category_id);

CREATE INDEX IF NOT EXISTS sliders_status_sort_idx     ON public.sliders (status, sort_order);

CREATE INDEX IF NOT EXISTS orders_user_created_idx     ON public.orders (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS orders_status_created_idx   ON public.orders (status, created_at DESC);
CREATE INDEX IF NOT EXISTS orders_product_slug_idx     ON public.orders (product_slug);

CREATE INDEX IF NOT EXISTS offers_status_idx           ON public.offers (status);
CREATE INDEX IF NOT EXISTS offers_product_idx          ON public.offers (product_id);
CREATE INDEX IF NOT EXISTS notices_status_idx          ON public.notices (status);
CREATE INDEX IF NOT EXISTS activity_log_user_idx       ON public.activity_log (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS admin_login_attempts_created_idx ON public.admin_login_attempts (created_at DESC);

ANALYZE public.products;
ANALYZE public.sliders;
ANALYZE public.orders;
ANALYZE public.offers;
ANALYZE public.notices;
ANALYZE public.activity_log;
ANALYZE public.admin_login_attempts;

-- ============ Scheduled Cleanup (pg_cron) ============
CREATE EXTENSION IF NOT EXISTS pg_cron;

DO $$
DECLARE j text;
BEGIN
  FOR j IN SELECT jobname FROM cron.job WHERE jobname IN (
    'cleanup_activity_log','cleanup_login_attempts','cleanup_permission_audit',
    'cleanup_expired_bans','cleanup_read_notifications','weekly_vacuum_analyze'
  ) LOOP
    PERFORM cron.unschedule(j);
  END LOOP;
END $$;

SELECT cron.schedule('cleanup_activity_log', '0 2 * * *', $$
  DELETE FROM public.activity_log WHERE created_at < now() - interval '30 days';
$$);

SELECT cron.schedule('cleanup_login_attempts', '10 2 * * *', $$
  DELETE FROM public.admin_login_attempts WHERE created_at < now() - interval '7 days';
$$);

SELECT cron.schedule('cleanup_permission_audit', '20 2 * * *', $$
  DELETE FROM public.ai_permission_audit WHERE created_at < now() - interval '90 days';
$$);

SELECT cron.schedule('cleanup_expired_bans', '30 2 * * *', $$
  DELETE FROM public.device_bans WHERE banned_until IS NOT NULL AND banned_until < now();
$$);

SELECT cron.schedule('cleanup_read_notifications', '40 2 * * *', $$
  DELETE FROM public.notifications
   WHERE read = true AND created_at < now() - interval '60 days';
$$);

SELECT cron.schedule('weekly_vacuum_analyze', '0 3 * * 0', $$
  VACUUM (ANALYZE) public.orders;
  VACUUM (ANALYZE) public.notifications;
  VACUUM (ANALYZE) public.activity_log;
  VACUUM (ANALYZE) public.admin_login_attempts;
  VACUUM (ANALYZE) public.ai_permission_audit;
$$);
