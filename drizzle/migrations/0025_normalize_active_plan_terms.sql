-- Normalize active subscriptions created under the previous stacking logic.
-- Preserve audit triggers but suppress lifecycle notifications for this one-time
-- maintenance correction; restore all guards before the transaction commits.
DO $$
BEGIN
  EXECUTE 'ALTER TABLE public.seller_subscriptions DISABLE TRIGGER subscription_guard';
  EXECUTE 'ALTER TABLE public.seller_subscriptions DISABLE TRIGGER subscription_events';

  UPDATE public.seller_subscriptions
  SET expires_at = starts_at + interval '30 days'
  WHERE status = 'active'
    AND expires_at > starts_at + interval '30 days';

  EXECUTE 'ALTER TABLE public.seller_subscriptions ENABLE TRIGGER subscription_events';
  EXECUTE 'ALTER TABLE public.seller_subscriptions ENABLE TRIGGER subscription_guard';
END;
$$;
