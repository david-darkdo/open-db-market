-- 0042_promotional_pricing_rings_and_auto_approval.sql
-- Zitro Market Master Specification:
-- 1. Promotional Subscription Pricing on plans
-- 2. Selectable Golden Metallic Promotion Rings on subscription cards
-- 3. Configurable Automatic Payment Approval in Command Center

-- ============================================================================
-- 1. EXTEND PLANS TABLE (Promotional Pricing & Metallic Rings)
-- ============================================================================

ALTER TABLE public.plans
  ADD COLUMN IF NOT EXISTS promo_amount_monthly numeric NULL,
  ADD COLUMN IF NOT EXISTS is_promo_active boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS promo_ring_key text NULL;

-- Ensure constraints for promo amount, active rules, and ring styles
ALTER TABLE public.plans DROP CONSTRAINT IF EXISTS plans_promo_amount_check;
ALTER TABLE public.plans ADD CONSTRAINT plans_promo_amount_check
  CHECK (
    promo_amount_monthly IS NULL OR (
      promo_amount_monthly >= 0 AND
      (promo_amount_monthly)::text <> ALL (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])
    )
  );

ALTER TABLE public.plans DROP CONSTRAINT IF EXISTS plans_promo_active_rules;
ALTER TABLE public.plans ADD CONSTRAINT plans_promo_active_rules
  CHECK (
    is_promo_active = false OR (
      promo_amount_monthly IS NOT NULL AND
      promo_amount_monthly < amount_monthly
    )
  );

ALTER TABLE public.plans DROP CONSTRAINT IF EXISTS plans_promo_ring_check;
ALTER TABLE public.plans ADD CONSTRAINT plans_promo_ring_check
  CHECK (
    promo_ring_key IS NULL OR promo_ring_key = ANY (ARRAY[
      'classic_gold'::text,
      'brushed_gold'::text,
      'champagne_gold'::text,
      'rose_gold'::text,
      'platinum'::text,
      'gold_dark'::text,
      'double_gold'::text,
      'engraved_gold'::text
    ])
  );

-- ============================================================================
-- 2. EXTEND PAYMENT_SUBMISSIONS TABLE (Audit & Auto-Approval Tracking)
-- ============================================================================

ALTER TABLE public.payment_submissions
  ADD COLUMN IF NOT EXISTS approval_source text NOT NULL DEFAULT 'manual',
  ADD COLUMN IF NOT EXISTS auto_approval_duration_seconds integer NULL,
  ADD COLUMN IF NOT EXISTS auto_approval_eligible_at timestamptz NULL;

ALTER TABLE public.payment_submissions DROP CONSTRAINT IF EXISTS payment_submissions_approval_source_check;
ALTER TABLE public.payment_submissions ADD CONSTRAINT payment_submissions_approval_source_check
  CHECK (approval_source IN ('manual', 'automatic'));

CREATE INDEX IF NOT EXISTS idx_payment_submissions_auto_approval
  ON public.payment_submissions (status, auto_approval_eligible_at)
  WHERE status IN ('processing', 'pending', 'awaiting_approval');

-- ============================================================================
-- 3. APP_SETTINGS SEED FOR AUTOMATIC PAYMENT APPROVAL
-- ============================================================================

INSERT INTO public.app_settings (key, value, description, updated_at)
VALUES (
  'payment_auto_approval',
  jsonb_build_object(
    'enabled', false,
    'duration_seconds', 70,
    'hours', 0,
    'minutes', 1,
    'seconds', 10,
    'updated_at', now()
  ),
  'Configurable server-side automatic payment approval duration and toggle',
  now()
)
ON CONFLICT (key) DO NOTHING;

-- Function: Get current auto approval configuration
CREATE OR REPLACE FUNCTION public.get_payment_auto_approval_config()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_val jsonb;
BEGIN
  SELECT value INTO v_val FROM public.app_settings WHERE key = 'payment_auto_approval';
  IF v_val IS NULL THEN
    v_val := jsonb_build_object(
      'enabled', false,
      'duration_seconds', 70,
      'hours', 0,
      'minutes', 1,
      'seconds', 10,
      'updated_at', now()
    );
  END IF;
  RETURN v_val;
END;
$$;

REVOKE ALL ON FUNCTION public.get_payment_auto_approval_config() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_payment_auto_approval_config() TO authenticated, service_role;

-- Function: Set auto approval configuration (Admin only)
CREATE OR REPLACE FUNCTION public.set_payment_auto_approval_config(
  p_enabled boolean,
  p_duration_seconds integer,
  p_hours integer DEFAULT 0,
  p_minutes integer DEFAULT 0,
  p_seconds integer DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_res jsonb;
  v_actor uuid;
  v_total_sec integer;
BEGIN
  IF NOT (public.is_admin() OR auth.role() = 'service_role') THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  v_total_sec := coalesce(p_duration_seconds, (p_hours * 3600 + p_minutes * 60 + p_seconds));
  IF v_total_sec <= 0 THEN
    RAISE EXCEPTION 'DURATION_MUST_BE_POSITIVE';
  END IF;
  IF v_total_sec > 86400 * 7 THEN
    RAISE EXCEPTION 'DURATION_EXCEEDS_MAXIMUM_7_DAYS';
  END IF;

  v_actor := auth.uid();
  v_res := jsonb_build_object(
    'enabled', coalesce(p_enabled, false),
    'duration_seconds', v_total_sec,
    'hours', coalesce(p_hours, floor(v_total_sec / 3600)::integer),
    'minutes', coalesce(p_minutes, floor((v_total_sec % 3600) / 60)::integer),
    'seconds', coalesce(p_seconds, (v_total_sec % 60)::integer),
    'updated_at', now(),
    'updated_by', v_actor
  );

  INSERT INTO public.app_settings (key, value, description, updated_at, updated_by)
  VALUES (
    'payment_auto_approval',
    v_res,
    'Configurable server-side automatic payment approval duration and toggle',
    now(),
    v_actor
  )
  ON CONFLICT (key) DO UPDATE
    SET value = v_res,
        updated_at = now(),
        updated_by = v_actor;

  RETURN v_res;
END;
$$;

REVOKE ALL ON FUNCTION public.set_payment_auto_approval_config(boolean, integer, integer, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_payment_auto_approval_config(boolean, integer, integer, integer, integer) TO authenticated, service_role;

-- ============================================================================
-- 4. ATOMIC PAYMENT ACTIVATION ENGINE (Supports Manual Admin & System Auto)
-- ============================================================================

DROP FUNCTION IF EXISTS public.activate_subscription_submission(uuid, uuid, text);

CREATE OR REPLACE FUNCTION public.activate_subscription_submission(
  p_submission_id uuid,
  p_actor_id uuid DEFAULT NULL::uuid,
  p_reason text DEFAULT 'Manual bank transfer verified'::text,
  p_is_system boolean DEFAULT false
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_sub public.payment_submissions;
  v_plan public.plans;
  v_seller public.sellers;
  v_new_sub_id uuid;
  v_starts_at timestamptz := now();
  v_expires_at timestamptz := now() + interval '30 days';
  v_current_expiry timestamptz;
  v_actor uuid := NULL;
  v_approval_source text := 'manual';
BEGIN
  IF p_is_system THEN
    -- Verify system execution context
    IF current_setting('app.system_auto_approval', true) IS DISTINCT FROM 'true'
       AND auth.role() IS DISTINCT FROM 'service_role'
       AND session_user NOT IN ('postgres', 'supabase_admin') THEN
      RAISE EXCEPTION 'SYSTEM_OR_ADMIN_REQUIRED';
    END IF;
    v_actor := NULL;
    v_approval_source := 'automatic';
  ELSE
    -- End-user manual admin verification
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
      RAISE EXCEPTION 'ADMIN_REQUIRED';
    END IF;
    IF p_actor_id IS NULL OR p_actor_id IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'ADMIN_REQUIRED';
    END IF;
    v_actor := auth.uid();
    v_approval_source := 'manual';
  END IF;

  PERFORM set_config('app.subscription_activation', 'true', true);
  IF v_actor IS NOT NULL THEN
    PERFORM set_config('app.subscription_activation_actor', v_actor::text, true);
  END IF;

  SELECT * INTO v_sub
  FROM public.payment_submissions
  WHERE id = p_submission_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'SUBMISSION_NOT_FOUND';
  END IF;

  -- Idempotency check: already active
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
      approval_source = v_approval_source,
      review_note = p_reason,
      processing_completed_at = coalesce(processing_completed_at, now()),
      updated_at = now()
  WHERE id = p_submission_id;

  UPDATE public.sellers
  SET plan_id = v_plan.id, updated_at = now()
  WHERE id = v_seller.id;

  RETURN v_new_sub_id;
END;
$$;

REVOKE ALL ON FUNCTION public.activate_subscription_submission(uuid, uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.activate_subscription_submission(uuid, uuid, text, boolean) TO authenticated, service_role;

-- Backward compatibility wrapper for callers passing 3 parameters
CREATE OR REPLACE FUNCTION public.activate_subscription_submission(
  p_submission_id uuid,
  p_actor_id uuid,
  p_reason text
) RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  RETURN public.activate_subscription_submission(p_submission_id, p_actor_id, p_reason, false);
END;
$$;

REVOKE ALL ON FUNCTION public.activate_subscription_submission(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.activate_subscription_submission(uuid, uuid, text) TO authenticated, service_role;

-- ============================================================================
-- 5. PROCESS DUE AUTOMATIC PAYMENT APPROVALS (Concurrency-Safe Batch Worker)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.process_due_payment_auto_approvals(p_batch_size integer DEFAULT 50)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cfg jsonb;
  v_enabled boolean;
  v_rec RECORD;
  v_activated_count integer := 0;
  v_reason text;
BEGIN
  -- Read current configuration
  v_cfg := public.get_payment_auto_approval_config();
  v_enabled := coalesce((v_cfg->>'enabled')::boolean, false);

  -- If disabled, do not process automatic approvals
  IF NOT v_enabled THEN
    RETURN 0;
  END IF;

  -- Set system activation marker
  PERFORM set_config('app.system_auto_approval', 'true', true);

  FOR v_rec IN
    SELECT id, reference, auto_approval_duration_seconds
    FROM public.payment_submissions
    WHERE status IN ('processing', 'pending', 'awaiting_approval')
      AND auto_approval_eligible_at IS NOT NULL
      AND auto_approval_eligible_at <= now()
      AND approval_source = 'automatic'
    ORDER BY auto_approval_eligible_at ASC
    LIMIT least(greatest(coalesce(p_batch_size, 50), 1), 200)
    FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      v_reason := 'Automatically approved by system after ' ||
                  coalesce(v_rec.auto_approval_duration_seconds::text || 's', 'configured duration');

      PERFORM public.activate_subscription_submission(
        v_rec.id,
        NULL::uuid,
        v_reason,
        true
      );
      v_activated_count := v_activated_count + 1;
    EXCEPTION WHEN OTHERS THEN
      -- Record failure on submission note without throwing, so other submissions proceed
      UPDATE public.payment_submissions
      SET review_note = 'Auto-approval attempt failed: ' || SQLERRM,
          updated_at = now()
      WHERE id = v_rec.id;
    END;
  END LOOP;

  RETURN v_activated_count;
END;
$$;

REVOKE ALL ON FUNCTION public.process_due_payment_auto_approvals(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_due_payment_auto_approvals(integer) TO authenticated, service_role;

-- Backward compatibility wrapper for check_and_activate_due_submissions
CREATE OR REPLACE FUNCTION public.check_and_activate_due_submissions(p_seller_id uuid DEFAULT NULL)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cnt integer := 0;
BEGIN
  -- 1. Run due automatic approvals
  v_cnt := public.process_due_payment_auto_approvals(50);

  -- 2. Transition any manual-processing countdown submissions to awaiting_approval
  UPDATE public.payment_submissions
  SET status = 'awaiting_approval',
      processing_completed_at = coalesce(processing_completed_at, now()),
      updated_at = now()
  WHERE status = 'processing'
    AND auto_activate_at IS NOT NULL
    AND auto_activate_at <= now()
    AND (p_seller_id IS NULL OR seller_id = p_seller_id)
    AND approval_source = 'manual';

  RETURN v_cnt;
END;
$$;

REVOKE ALL ON FUNCTION public.check_and_activate_due_submissions(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.check_and_activate_due_submissions(uuid) TO authenticated, service_role;

-- ============================================================================
-- 6. HIGH-PRECISION RUNNER FOR PG_CRON (Sub-minute 5-second interval loop)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.run_payment_auto_approval_worker()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cfg jsonb;
  v_enabled boolean;
  v_iter integer;
BEGIN
  -- Check if enabled before entering loop
  v_cfg := public.get_payment_auto_approval_config();
  v_enabled := coalesce((v_cfg->>'enabled')::boolean, false);

  IF NOT v_enabled THEN
    RETURN;
  END IF;

  -- High-precision sub-minute loop: 11 iterations x 5 seconds = 55 seconds
  FOR v_iter IN 1..11 LOOP
    PERFORM public.process_due_payment_auto_approvals(50);

    -- Check if config was turned off mid-loop
    v_cfg := public.get_payment_auto_approval_config();
    IF coalesce((v_cfg->>'enabled')::boolean, false) IS NOT TRUE THEN
      EXIT;
    END IF;

    PERFORM pg_sleep(5);
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION public.run_payment_auto_approval_worker() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.run_payment_auto_approval_worker() TO authenticated, service_role;

-- Register or update pg_cron job for automatic approval worker
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    -- Remove any old job if present
    PERFORM cron.unschedule(jobid) FROM cron.job WHERE jobname = 'zitro-payment-auto-approval-worker';

    -- Schedule to run every minute (the worker internally loops with 5s precision)
    PERFORM cron.schedule(
      'zitro-payment-auto-approval-worker',
      '* * * * *',
      'SELECT public.run_payment_auto_approval_worker();'
    );
  END IF;
EXCEPTION WHEN OTHERS THEN
  NULL;
END $$;
