-- Repair subscription activation and run due activations independently of page visits.
-- The previous activation function wrote a non-existent notifications.payload column
-- and omitted notifications.type, which is NOT NULL. That made both manual and
-- automatic activation fail during the final notification insert and roll back.

CREATE OR REPLACE FUNCTION public.activate_subscription_submission(
  p_submission_id uuid,
  p_actor_id uuid DEFAULT NULL,
  p_reason text DEFAULT 'Manual bank transfer verified'
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_sub public.payment_submissions;
  v_plan public.plans;
  v_seller public.sellers;
  v_new_sub_id uuid;
  v_starts_at timestamptz := now();
  v_expires_at timestamptz := now() + interval '30 days';
  v_current_expiry timestamptz;
BEGIN
  -- Browser/user initiated activation must come from a real administrator.
  -- Scheduled activation runs without an end-user JWT and must not supply an actor.
  IF auth.uid() IS NOT NULL THEN
    IF p_actor_id IS NULL
       OR p_actor_id IS DISTINCT FROM auth.uid()
       OR NOT public.is_admin() THEN
      RAISE EXCEPTION 'ADMIN_REQUIRED';
    END IF;
  ELSIF p_actor_id IS NOT NULL THEN
    RAISE EXCEPTION 'INVALID_ACTIVATION_ACTOR';
  END IF;

  SELECT * INTO v_sub
  FROM public.payment_submissions
  WHERE id = p_submission_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'SUBMISSION_NOT_FOUND';
  END IF;

  IF v_sub.status = 'active' AND v_sub.subscription_id IS NOT NULL THEN
    RETURN v_sub.subscription_id;
  END IF;

  IF v_sub.status NOT IN ('processing', 'pending') THEN
    RAISE EXCEPTION 'SUBMISSION_NOT_ACTIVATABLE: %', v_sub.status;
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = v_sub.seller_id;
  IF NOT FOUND OR v_seller.status <> 'active' THEN
    RAISE EXCEPTION 'SELLER_NOT_ACTIVE';
  END IF;

  SELECT * INTO v_plan FROM public.plans WHERE id = v_sub.plan_id;
  IF NOT FOUND OR NOT v_plan.is_active THEN
    RAISE EXCEPTION 'PLAN_NOT_ACTIVE';
  END IF;

  IF v_plan.target_mode <> v_seller.mode THEN
    RAISE EXCEPTION 'PLAN_MODE_MISMATCH: plan is % but seller is %', v_plan.target_mode, v_seller.mode;
  END IF;

  SELECT expires_at INTO v_current_expiry
  FROM public.seller_subscriptions
  WHERE seller_id = v_seller.id
    AND status = 'active'
    AND expires_at > now()
  ORDER BY expires_at DESC
  LIMIT 1;

  IF v_current_expiry IS NOT NULL AND v_current_expiry > now() THEN
    v_expires_at := v_current_expiry + interval '30 days';
  END IF;

  UPDATE public.seller_subscriptions
  SET status = 'cancelled',
      change_reason = 'Upgraded/Renewed via submission ' || v_sub.reference,
      ended_at = now()
  WHERE seller_id = v_seller.id
    AND status = 'active';

  INSERT INTO public.seller_subscriptions (
    seller_id, plan_id, status, starts_at, expires_at, change_reason
  )
  VALUES (
    v_seller.id, v_plan.id, 'active', v_starts_at, v_expires_at, p_reason
  )
  RETURNING id INTO v_new_sub_id;

  INSERT INTO public.subscription_history (
    subscription_id, seller_id, actor_id, from_status, to_status, reason
  )
  VALUES (
    v_new_sub_id, v_seller.id, coalesce(p_actor_id, v_seller.owner_id),
    NULL, 'active', p_reason
  );

  UPDATE public.payment_submissions
  SET status = 'active',
      activated_at = now(),
      subscription_id = v_new_sub_id,
      reviewed_by = p_actor_id,
      review_note = p_reason,
      updated_at = now()
  WHERE id = p_submission_id;

  UPDATE public.sellers
  SET plan_id = v_plan.id, updated_at = now()
  WHERE id = v_seller.id;

  -- Match the actual notifications schema: type/title/body/entity fields.
  -- There is no payload column; type is mandatory.
  INSERT INTO public.notifications (
    user_id, type, title, body, entity_type, entity_id
  )
  VALUES (
    v_seller.owner_id,
    'subscription_activated',
    'Subscription Activated!',
    'Your ' || v_plan.name || ' subscription is now active until ' ||
      to_char(v_expires_at, 'Mon DD, YYYY') || '.',
    'subscription',
    v_new_sub_id
  );

  RETURN v_new_sub_id;
END;
$$;

REVOKE ALL ON FUNCTION public.activate_subscription_submission(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.activate_subscription_submission(uuid, uuid, text) TO authenticated, service_role;

-- This worker is invoked by pg_cron, not by arbitrary signed-in clients.
CREATE OR REPLACE FUNCTION public.check_and_activate_due_submissions(p_seller_id uuid DEFAULT NULL)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  rec RECORD;
  cnt integer := 0;
BEGIN
  FOR rec IN
    SELECT id
    FROM public.payment_submissions
    WHERE status = 'processing'
      AND auto_activate_at <= now()
      AND (p_seller_id IS NULL OR seller_id = p_seller_id)
    ORDER BY auto_activate_at ASC
    FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      PERFORM public.activate_subscription_submission(
        rec.id, NULL, 'Automatic 2-minute processing activation'
      );
      cnt := cnt + 1;
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING 'OpenMarket auto-activation failed for submission %: %', rec.id, SQLERRM;
    END;
  END LOOP;
  RETURN cnt;
END;
$$;

REVOKE ALL ON FUNCTION public.check_and_activate_due_submissions(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.check_and_activate_due_submissions(uuid) TO service_role;

-- Supabase supports pg_cron. Run the worker every minute so submissions are
-- activated automatically even if the seller closes the app after submitting.
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;

DO $$
DECLARE
  existing_job_id bigint;
BEGIN
  SELECT jobid INTO existing_job_id
  FROM cron.job
  WHERE jobname = 'openmarket-auto-activate-subscriptions'
  LIMIT 1;

  IF existing_job_id IS NOT NULL THEN
    PERFORM cron.unschedule(existing_job_id);
  END IF;

  PERFORM cron.schedule(
    'openmarket-auto-activate-subscriptions',
    '* * * * *',
    'SELECT public.check_and_activate_due_submissions(NULL);'
  );
END;
$$;
