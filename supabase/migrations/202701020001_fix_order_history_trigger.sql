-- MORYA AGENCY PRO: remove legacy order-created triggers that write
-- to the obsolete order_status_history(status, changed_by) columns.
-- Current schema uses previous_status, new_status, actor_id and note.
DROP TRIGGER IF EXISTS order_created_log ON public.orders;
DROP TRIGGER IF EXISTS order_created_log_trigger ON public.orders;
DROP TRIGGER IF EXISTS morya_order_created_history ON public.orders;

CREATE OR REPLACE FUNCTION public.morya_log_order_created()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.order_status_history
    (order_id, previous_status, new_status, actor_id, note)
  VALUES
    (NEW.id, NULL, NEW.status, NEW.user_id, 'Order created');
  RETURN NEW;
END;
$$;

CREATE TRIGGER morya_order_created_history
AFTER INSERT ON public.orders
FOR EACH ROW
EXECUTE FUNCTION public.morya_log_order_created();

NOTIFY pgrst, 'reload schema';
