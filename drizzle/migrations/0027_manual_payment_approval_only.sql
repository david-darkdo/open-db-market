-- ===== 0027_manual_payment_approval_only.sql =====
-- Permanent disablement of automatic entitlement activation.
-- All paid plans require explicit manual review and approval by an authorized administrator.

-- 1. Ensure 'awaiting_approval' status exists on payment_submission_status
DO $$ BEGIN
  ALTER TYPE public.payment_submission_status ADD VALUE IF NOT EXISTS 'awaiting_approval';
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- 2. Add processing_completed_at timestamp to payment_submissions
ALTER TABLE public.payment_submissions ADD COLUMN IF NOT EXISTS processing_completed_at timestamptz;

-- 3. Replace check_and_activate_due_submissions so it NEVER activates entitlements automatically.
-- It only transitions submissions that have concluded their 2-minute countdown from 'processing' to 'awaiting_approval'.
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
    UPDATE public.payment_submissions
    SET status = 'awaiting_approval',
        processing_completed_at = coalesce(processing_completed_at, now()),
        updated_at = now()
    WHERE id = rec.id;
    cnt := cnt + 1;
  END LOOP;
  RETURN cnt;
END;
$$;

REVOKE ALL ON FUNCTION public.check_and_activate_due_submissions(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_and_activate_due_submissions(uuid) TO authenticated, service_role;

-- 4. Unschedule any existing pg_cron automatic activation job
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'openmarket-auto-activate-subscriptions';
  END IF;
EXCEPTION WHEN OTHERS THEN NULL;
END $$;

-- 5. Rebuild activate_subscription_submission to strictly require administrator verification.
-- Normal users cannot approve submissions.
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
  v_actor uuid;
BEGIN
  -- Strict requirement: Must be a verified administrator
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_actor_id IS NULL OR p_actor_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  v_actor := auth.uid();
  PERFORM set_config('app.subscription_activation', 'true', true);
  PERFORM set_config('app.subscription_activation_actor', v_actor::text, true);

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

  IF v_sub.status NOT IN ('awaiting_approval', 'processing', 'pending') THEN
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

  UPDATE public.payment_submissions
  SET status = 'active',
      activated_at = now(),
      subscription_id = v_new_sub_id,
      reviewed_by = v_actor,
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
