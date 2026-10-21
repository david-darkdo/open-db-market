-- Normalize any currently active monthly subscription that was extended by
-- the previous upgrade logic. Each active plan is a 30-day term from its start.
UPDATE public.seller_subscriptions
SET expires_at = starts_at + interval '30 days'
WHERE status = 'active'
  AND expires_at > starts_at + interval '30 days';
