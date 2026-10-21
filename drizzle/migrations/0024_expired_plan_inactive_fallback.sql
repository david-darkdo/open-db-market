-- Free/default entitlements apply only before a seller has ever purchased a
-- subscription. Once a paid term expires, do not silently fall back to the
-- free tier: the seller becomes inactive until a new plan is activated.
CREATE OR REPLACE FUNCTION public.seller_entitlement(_seller uuid, _key text)
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $function$
  SELECT CASE
    WHEN NOT EXISTS (
      SELECT 1 FROM public.sellers WHERE id = _seller AND status = 'active'
    ) THEN 0
    ELSE coalesce(
      (
        SELECT e.int_value
        FROM public.seller_subscriptions ss
        JOIN public.sellers s ON s.id = ss.seller_id
        JOIN public.plans p ON p.id = ss.plan_id AND p.is_active AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE ss.seller_id = _seller
          AND ss.status = 'active'
          AND ss.starts_at <= now()
          AND ss.expires_at > now()
        ORDER BY ss.starts_at DESC, ss.created_at DESC
        LIMIT 1
      ),
      (
        SELECT e.int_value
        FROM public.sellers s
        JOIN public.plans p ON p.id = s.plan_id AND p.is_active AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE s.id = _seller
          AND NOT EXISTS (SELECT 1 FROM public.seller_subscriptions ss WHERE ss.seller_id = _seller)
      ),
      (
        SELECT e.int_value
        FROM public.sellers s
        JOIN public.plans p ON p.is_default AND p.is_active AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE s.id = _seller
          AND NOT EXISTS (SELECT 1 FROM public.seller_subscriptions ss WHERE ss.seller_id = _seller)
      ),
      0
    )
  END;
$function$;

-- Keep subscription status truthful after its 30-day term ends.
CREATE OR REPLACE FUNCTION public.expire_due_seller_subscriptions()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count integer;
BEGIN
  UPDATE public.seller_subscriptions
  SET status = 'expired',
      ended_at = now(),
      change_reason = 'Subscription term expired automatically'
  WHERE status = 'active'
    AND expires_at <= now();
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.expire_due_seller_subscriptions() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.expire_due_seller_subscriptions() TO service_role;

CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
DO $$
DECLARE v_job bigint;
BEGIN
  SELECT jobid INTO v_job FROM cron.job WHERE jobname = 'openmarket-expire-subscriptions' LIMIT 1;
  IF v_job IS NOT NULL THEN PERFORM cron.unschedule(v_job); END IF;
  PERFORM cron.schedule(
    'openmarket-expire-subscriptions',
    '* * * * *',
    'SELECT public.expire_due_seller_subscriptions();'
  );
END;
$$;
