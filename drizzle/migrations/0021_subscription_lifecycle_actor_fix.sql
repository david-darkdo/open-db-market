-- Fix the lifecycle trigger: automated activation has no auth.uid(), while
-- subscription_history.actor_id is NOT NULL. Also avoid duplicate history and
-- duplicate notifications by letting this trigger be the single lifecycle writer.

CREATE OR REPLACE FUNCTION public.lifecycle_events()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  owner uuid;
  previous public.subscription_status;
  activation_actor uuid;
BEGIN
  SELECT owner_id INTO owner FROM public.sellers WHERE id = NEW.seller_id;

  IF TG_TABLE_NAME = 'verification_requests' THEN
    IF NEW.workflow_state IN ('approved', 'rejected', 'changes_requested') THEN
      INSERT INTO public.verification_history(
        request_id, seller_id, reviewer_id, decision, reason
      )
      VALUES (
        NEW.id, NEW.seller_id, auth.uid(), NEW.workflow_state, NEW.review_note
      );

      UPDATE public.sellers
      SET is_verified = (NEW.workflow_state = 'approved')
      WHERE id = NEW.seller_id;

      INSERT INTO public.notifications(
        user_id, type, title, body, entity_type, entity_id
      )
      VALUES (
        owner, 'verification', 'Verification ' || NEW.workflow_state,
        NEW.review_note, 'verification', NEW.id
      );
    END IF;

  ELSIF TG_TABLE_NAME = 'seller_subscriptions' THEN
    IF TG_OP = 'UPDATE' THEN
      previous := OLD.status;
    END IF;

    activation_actor := coalesce(
      auth.uid(),
      nullif(current_setting('app.subscription_activation_actor', true), '')::uuid,
      owner
    );

    INSERT INTO public.subscription_history(
      subscription_id, seller_id, actor_id, from_status, to_status, reason
    )
    VALUES (
      NEW.id, NEW.seller_id, activation_actor, previous, NEW.status, NEW.change_reason
    );

    INSERT INTO public.notifications(
      user_id, type, title, body, entity_type, entity_id
    )
    VALUES (
      owner,
      'subscription',
      CASE WHEN NEW.status = 'active'
        THEN 'Subscription Activated!'
        ELSE 'Subscription ' || NEW.status::text
      END,
      NEW.change_reason,
      'subscription',
      NEW.id
    );

  ELSE
    IF NEW.status IS DISTINCT FROM OLD.status AND public.is_admin() THEN
      INSERT INTO public.notifications(
        user_id, type, title, body, entity_type, entity_id
      )
      VALUES (
        owner, 'moderation', 'Publication status: ' || NEW.status::text,
        '', 'moderation', NEW.id
      );
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

-- Rebuild the activation function so it supplies an actor marker for lifecycle
-- audit rows and does not write duplicate history/notifications itself.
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
  v_actor uuid;
BEGIN
  IF auth.uid() IS NOT NULL THEN
    IF p_actor_id IS NULL
       OR p_actor_id IS DISTINCT FROM auth.uid()
       OR NOT public.is_admin() THEN
      RAISE EXCEPTION 'ADMIN_REQUIRED';
    END IF;
  ELSIF v_jwt_role IS DISTINCT FROM 'service_role'
        AND session_user NOT IN ('postgres', 'supabase_admin') THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_actor_id IS NOT NULL AND auth.uid() IS NULL AND v_jwt_role IS DISTINCT FROM 'service_role' THEN
    RAISE EXCEPTION 'INVALID_ACTIVATION_ACTOR';
  END IF;

  v_actor := coalesce(p_actor_id, auth.uid());
  PERFORM set_config('app.subscription_activation', 'true', true);
  PERFORM set_config('app.subscription_activation_actor', coalesce(v_actor::text, ''), true);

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

  INSERT INTO public.seller_subscriptions(
    seller_id, plan_id, status, starts_at, expires_at, change_reason
  )
  VALUES (
    v_seller.id, v_plan.id, 'active', v_starts_at, v_expires_at, p_reason
  )
  RETURNING id INTO v_new_sub_id;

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

  RETURN v_new_sub_id;
END;
$$;

REVOKE ALL ON FUNCTION public.activate_subscription_submission(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.activate_subscription_submission(uuid, uuid, text) TO authenticated, service_role;
