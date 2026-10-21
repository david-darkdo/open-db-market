-- Allow the trusted subscription activation transaction to pass the ordinary
-- administrator-only subscription trigger. The activation RPC performs its own
-- caller validation before setting this transaction-local marker.
CREATE OR REPLACE FUNCTION public.subscription_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF current_setting('app.subscription_activation', true) IS DISTINCT FROM 'true' THEN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
      RAISE EXCEPTION 'ADMIN_REQUIRED';
    END IF;
  END IF;

  PERFORM 1 FROM public.sellers WHERE id = NEW.seller_id FOR UPDATE;

  IF btrim(coalesce(NEW.change_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  IF NEW.expires_at IS NULL OR NEW.expires_at <= NEW.starts_at THEN
    RAISE EXCEPTION 'INVALID_SUBSCRIPTION_PERIOD';
  END IF;

  IF TG_OP = 'INSERT' THEN
    IF NEW.status <> 'active' OR NOT EXISTS (
      SELECT 1 FROM public.plans WHERE id = NEW.plan_id AND is_active
    ) THEN
      RAISE EXCEPTION 'INVALID_SUBSCRIPTION';
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.seller_subscriptions
      WHERE seller_id = NEW.seller_id
        AND status = 'active'
        AND starts_at < NEW.expires_at
        AND expires_at > NEW.starts_at
    ) THEN
      RAISE EXCEPTION 'OVERLAPPING_SUBSCRIPTION';
    END IF;

    NEW.created_at := now();
    NEW.ended_at := NULL;
  ELSE
    IF NEW.id <> OLD.id
       OR NEW.seller_id <> OLD.seller_id
       OR NEW.plan_id <> OLD.plan_id
       OR NEW.starts_at <> OLD.starts_at
       OR NEW.expires_at IS DISTINCT FROM OLD.expires_at
       OR NEW.created_at <> OLD.created_at THEN
      RAISE EXCEPTION 'SUBSCRIPTION_IMMUTABLE';
    END IF;

    IF OLD.status <> 'active' OR NEW.status NOT IN ('cancelled', 'expired') THEN
      RAISE EXCEPTION 'INVALID_SUBSCRIPTION_TRANSITION';
    END IF;

    IF NEW.status = 'expired' AND NEW.expires_at > now() THEN
      RAISE EXCEPTION 'SUBSCRIPTION_NOT_EXPIRED';
    END IF;

    NEW.ended_at := now();
  END IF;

  RETURN NEW;
END;
$$;

-- Recreate activation with a strict trust boundary and a transaction-local
-- marker understood only by subscription_guard().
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
  v_jwt_role text := auth.role();
BEGIN
  -- End-user calls require an authenticated administrator.
  IF auth.uid() IS NOT NULL THEN
    IF p_actor_id IS NULL
       OR p_actor_id IS DISTINCT FROM auth.uid()
       OR NOT public.is_admin() THEN
      RAISE EXCEPTION 'ADMIN_REQUIRED';
    END IF;
  -- Server-side service-role calls and pg_cron (database session) are trusted
  -- execution paths. The service function checks admin before calling this RPC.
  ELSIF v_jwt_role IS DISTINCT FROM 'service_role'
        AND session_user NOT IN ('postgres', 'supabase_admin') THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_actor_id IS NOT NULL AND auth.uid() IS NULL AND v_jwt_role IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'INVALID_ACTIVATION_ACTOR';
  END IF;

  -- This setting is transaction-local and is set only after the caller check.
  PERFORM set_config('app.subscription_activation', 'true', true);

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
  WHERE seller_id = v_seller.id AND status = 'active';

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
