
CREATE TABLE public.notifications (
  id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
  user_id UUID NOT NULL,
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  type TEXT NOT NULL DEFAULT 'order',
  reference_id UUID,
  read BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

GRANT SELECT, INSERT, UPDATE, DELETE ON public.notifications TO authenticated;
GRANT ALL ON public.notifications TO service_role;

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

CREATE POLICY "own notifications read" ON public.notifications
  FOR SELECT USING (auth.uid() = user_id);
CREATE POLICY "own notifications update" ON public.notifications
  FOR UPDATE USING (auth.uid() = user_id);
CREATE POLICY "own notifications insert" ON public.notifications
  FOR INSERT WITH CHECK (auth.uid() = user_id);

CREATE INDEX notifications_user_created_idx ON public.notifications (user_id, created_at DESC);

ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;
ALTER TABLE public.notifications REPLICA IDENTITY FULL;

-- Trigger: create notification when order is inserted
CREATE OR REPLACE FUNCTION public.notify_on_order_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.notifications (user_id, title, message, type, reference_id)
  VALUES (
    NEW.user_id,
    'ধন্যবাদ! অর্ডার জমা হয়েছে ✅',
    'আপনি ' || NEW.product_name || ' (' || NEW.package_label || ') অর্ডার করেছেন। অনুগ্রহ করে ৩ দিন অপেক্ষা করুন।',
    'order',
    NEW.id
  );
  RETURN NEW;
END;
$$;

CREATE TRIGGER trg_notify_order_insert
AFTER INSERT ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.notify_on_order_insert();

-- Trigger: create notification when order status changes
CREATE OR REPLACE FUNCTION public.notify_on_order_status_change()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.notifications (user_id, title, message, type, reference_id)
    VALUES (
      NEW.user_id,
      CASE NEW.status
        WHEN 'processing' THEN 'অর্ডার প্রসেসিং শুরু হয়েছে ⚙️'
        WHEN 'complete' THEN 'অর্ডার সম্পন্ন হয়েছে 🎉'
        WHEN 'cancelled' THEN 'অর্ডার বাতিল হয়েছে ❌'
        ELSE 'অর্ডার স্ট্যাটাস আপডেট হয়েছে'
      END,
      NEW.product_name || ' — ' || NEW.package_label,
      'order',
      NEW.id
    );
  END IF;
  RETURN NEW;
END;
$$;

-- Allow status updates via admin (need to allow UPDATE on orders for service_role at least)
-- (orders table currently denies UPDATE from clients; service_role bypasses RLS)
CREATE TRIGGER trg_notify_order_status_change
AFTER UPDATE ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.notify_on_order_status_change();
