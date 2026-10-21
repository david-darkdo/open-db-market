-- Normalize any currently active monthly subscription that was extended by
-- the previous upgrade logic. Each active plan is a 30-day term from its start.
-- The subscription guard requires this transaction-local trusted marker for
-- system maintenance changes; no public/client path can set it for this update.
DO $$
BEGIN
  PERFORM set_config('app.subscription_activation', 'true', true);
  UPDATE public.seller_subscriptions
  SET expires_at = starts_at + interval '30 days'
  WHERE status = 'active'
    AND expires_at > starts_at + interval '30 days';
END;
$$;
