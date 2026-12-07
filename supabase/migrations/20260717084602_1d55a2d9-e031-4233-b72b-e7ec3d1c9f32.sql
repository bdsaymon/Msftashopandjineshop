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
    'Thank you! Your order has been placed ✅',
    'You ordered ' || NEW.product_name || ' (' || NEW.package_label || '). Please allow up to 3 days for delivery.',
    'order',
    NEW.id
  );
  RETURN NEW;
END;
$$;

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
        WHEN 'processing' THEN 'Order processing started ⚙️'
        WHEN 'complete'   THEN 'Order completed 🎉'
        WHEN 'cancelled'  THEN 'Order cancelled ❌'
        ELSE 'Order status updated'
      END,
      NEW.product_name || ' — ' || NEW.package_label,
      'order',
      NEW.id
    );
  END IF;
  RETURN NEW;
END;
$$;