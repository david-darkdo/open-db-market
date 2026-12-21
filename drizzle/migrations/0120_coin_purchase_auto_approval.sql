-- ============================================================
-- Zitro Market — Final Economy Activation (Part 3)
-- Migration 0120:
--   Coin Purchase Automatic Approval Configuration, Timer Snapshots,
--   Trusted Bank Verification Prerequisite (Never credit unverified screenshots),
--   Idempotent Automated Processor & pg_cron Worker.
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0119)
-- ============================================================

-- 1. Independent Coin Payment Auto-Approval Setting (never shared with retired subscriptions)
INSERT INTO public.app_settings (key, value)
VALUES (
  'coin_payment_auto_approval',
  jsonb_build_object(
    'enabled', false,
    'hours', 0,
    'minutes', 5,
    'seconds', 0,
    'duration_seconds', 300,
    'updated_at', null,
    'updated_by', null
  )
)
ON CONFLICT (key) DO NOTHING;

-- 2. Snapshot & Bank-Settlement Verification Prerequisite Columns on coin_purchase_orders
ALTER TABLE public.coin_purchase_orders
  ADD COLUMN IF NOT EXISTS auto_approval_enabled_snapshot boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS auto_approval_duration_seconds integer NULL,
  ADD COLUMN IF NOT EXISTS auto_approval_started_at timestamptz NULL,
  ADD COLUMN IF NOT EXISTS auto_approval_eligible_at timestamptz NULL,
  ADD COLUMN IF NOT EXISTS approval_source text NOT NULL DEFAULT 'manual'
    CHECK (approval_source IN ('manual', 'automatic')),
  ADD COLUMN IF NOT EXISTS auto_approval_error text NULL,
  ADD COLUMN IF NOT EXISTS bank_verified boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS bank_verification_source text NULL,
  ADD COLUMN IF NOT EXISTS bank_verified_at timestamptz NULL,
  ADD COLUMN IF NOT EXISTS bank_verified_amount numeric(12, 2) NULL,
  ADD COLUMN IF NOT EXISTS bank_verified_currency text NULL,
  ADD COLUMN IF NOT EXISTS bank_verified_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_coin_purchase_orders_auto_approval
  ON public.coin_purchase_orders (status, approval_source, bank_verified, auto_approval_eligible_at)
  WHERE status IN ('proof_submitted', 'under_review', 'processing');

-- Backfill existing historical completed orders cleanly as bank_verified = true
UPDATE public.coin_purchase_orders
SET bank_verified = true,
    bank_verification_source = coalesce(bank_verification_source, 'historical_manual_review'),
    bank_verified_at = coalesce(bank_verified_at, verified_at, credited_at, updated_at),
    bank_verified_amount = coalesce(bank_verified_amount, verified_amount, price_amount),
    bank_verified_currency = coalesce(bank_verified_currency, verified_currency, currency_code),
    bank_verified_by = coalesce(bank_verified_by, verified_by)
WHERE status = 'completed' AND bank_verified = false;

-- 3. Config Get/Set RPCs (Owner-only write, reusing proven admin.payments.tsx semantics)
CREATE OR REPLACE FUNCTION public.get_coin_payment_auto_approval_config()
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(
    (SELECT value FROM public.app_settings WHERE key = 'coin_payment_auto_approval'),
    jsonb_build_object(
      'enabled', false,
      'hours', 0,
      'minutes', 5,
      'seconds', 0,
      'duration_seconds', 300,
      'updated_at', null
    )
  );
$function$;

REVOKE ALL ON FUNCTION public.get_coin_payment_auto_approval_config() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_coin_payment_auto_approval_config() TO authenticated;

CREATE OR REPLACE FUNCTION public.set_coin_payment_auto_approval_config(
  p_enabled boolean,
  p_duration_seconds integer DEFAULT NULL,
  p_hours integer DEFAULT NULL,
  p_minutes integer DEFAULT NULL,
  p_seconds integer DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_total_seconds integer;
  v_hours integer;
  v_minutes integer;
  v_seconds integer;
  v_prev jsonb;
  v_next jsonb;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only platform owner can configure Coin payment auto-approval';
  END IF;

  IF p_duration_seconds IS NOT NULL THEN
    v_total_seconds := p_duration_seconds;
  ELSE
    v_hours := coalesce(p_hours, 0);
    v_minutes := coalesce(p_minutes, 0);
    v_seconds := coalesce(p_seconds, 0);
    v_total_seconds := (v_hours * 3600) + (v_minutes * 60) + v_seconds;
  END IF;

  IF v_total_seconds IS NULL OR v_total_seconds < 1 OR v_total_seconds > 604800 THEN
    RAISE EXCEPTION 'INVALID_DURATION: Duration must be between 1 second and 7 days (604800 seconds)';
  END IF;

  v_hours := floor(v_total_seconds / 3600)::int;
  v_minutes := floor((v_total_seconds % 3600) / 60)::int;
  v_seconds := (v_total_seconds % 60)::int;

  SELECT value INTO v_prev FROM public.app_settings WHERE key = 'coin_payment_auto_approval';

  v_next := jsonb_build_object(
    'enabled', coalesce(p_enabled, false),
    'hours', v_hours,
    'minutes', v_minutes,
    'seconds', v_seconds,
    'duration_seconds', v_total_seconds,
    'updated_at', now(),
    'updated_by', v_actor
  );

  INSERT INTO public.app_settings (key, value)
  VALUES ('coin_payment_auto_approval', v_next)
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  IF v_actor IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (
      v_actor,
      'set_coin_payment_auto_approval',
      'app_settings',
      'coin_payment_auto_approval',
      v_prev,
      v_next,
      CASE WHEN coalesce(p_enabled, false) THEN 'Enabled Coin auto-approval (' || v_total_seconds || 's)' ELSE 'Disabled Coin auto-approval (Manual only)' END
    );
  END IF;

  RETURN v_next;
END;
$function$;

REVOKE ALL ON FUNCTION public.set_coin_payment_auto_approval_config(boolean, integer, integer, integer, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_coin_payment_auto_approval_config(boolean, integer, integer, integer, integer) TO authenticated;

-- 4. Update submit_coin_purchase_proof to snapshot coin_payment_auto_approval timer settings
--    when a customer submits receipt proof (NEVER mutating existing snapshots retroactively,
--    and keeping bank_verified = false so unverified screenshots are NEVER auto-credited).
CREATE OR REPLACE FUNCTION public.submit_coin_purchase_proof(
  p_order_id uuid,
  p_proof_media_id uuid,
  p_customer_narration text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_media public.media_assets;
  v_rejected_7d int := 0;
  v_staff RECORD;
  v_cfg jsonb;
  v_auto_on boolean := false;
  v_duration int := 300;
  v_now timestamptz := now();
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.user_id <> v_user_id THEN
    RAISE EXCEPTION 'ACCESS_DENIED: You cannot submit payment proof for another user''s order';
  END IF;

  IF v_order.status <> 'pending' THEN
    RAISE EXCEPTION 'ORDER_NOT_PENDING: Cannot submit proof for order in % status', v_order.status;
  END IF;

  IF v_order.rate_locked_until IS NOT NULL AND v_order.rate_locked_until < v_now THEN
    UPDATE public.coin_purchase_orders SET status = 'expired', updated_at = v_now WHERE id = v_order.id;
    RAISE EXCEPTION 'ORDER_EXPIRED: Your 24-hour rate lock expired before proof upload. Please create a fresh order.';
  END IF;

  SELECT count(*) INTO v_rejected_7d
  FROM public.coin_purchase_orders
  WHERE user_id = v_user_id
    AND status = 'rejected'
    AND coalesce(rejected_at, updated_at, created_at) >= v_now - interval '7 days';

  IF v_rejected_7d >= 3 THEN
    RAISE EXCEPTION 'PURCHASE_HOLD: Too many rejected payment proofs in the past 7 days. Manual compliance review required.';
  END IF;

  SELECT * INTO v_media FROM public.media_assets WHERE id = p_proof_media_id;
  IF v_media.id IS NULL THEN
    RAISE EXCEPTION 'MEDIA_ASSET_NOT_FOUND: The uploaded receipt image could not be verified';
  END IF;

  IF v_media.owner_user_id IS DISTINCT FROM v_user_id
     AND NOT (v_media.seller_id IS NOT NULL AND public.owns_seller(v_media.seller_id)) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Receipt image does not belong to your account';
  END IF;

  v_cfg := public.get_coin_payment_auto_approval_config();
  v_auto_on := coalesce((v_cfg->>'enabled')::boolean, false);
  v_duration := greatest(1, coalesce((v_cfg->>'duration_seconds')::int, 300));

  UPDATE public.coin_purchase_orders
  SET proof_media_id = p_proof_media_id,
      status = 'proof_submitted',
      proof_submitted_at = v_now,
      verification_notes = nullif(btrim(coalesce(p_customer_narration, '')), ''),
      auto_approval_enabled_snapshot = v_auto_on,
      auto_approval_duration_seconds = CASE WHEN v_auto_on THEN v_duration ELSE NULL END,
      auto_approval_started_at = CASE WHEN v_auto_on THEN v_now ELSE NULL END,
      auto_approval_eligible_at = CASE WHEN v_auto_on THEN (v_now + make_interval(secs => v_duration)) ELSE NULL END,
      approval_source = CASE WHEN v_auto_on THEN 'automatic' ELSE 'manual' END,
      bank_verified = false,
      metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'customer_narration', nullif(btrim(coalesce(p_customer_narration, '')), ''),
        'proof_submitted_at', v_now,
        'auto_approval_enabled_snapshot', v_auto_on,
        'auto_approval_duration_seconds', CASE WHEN v_auto_on THEN v_duration ELSE NULL END
      ),
      updated_at = v_now
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  -- Customer-facing processing notification
  PERFORM public.emit_user_notification(
    v_user_id,
    'coin_purchase_processing',
    'zitro',
    'Payment checkout in progress: ' || v_order.payment_reference,
    'We received your payment receipt for ' || v_order.total_coins::text || ' Zitro Coins (' || v_order.currency_code || ' ' || round(v_order.price_amount, 2)::text || '). Your payment is now processing and coins will be credited once verified.',
    v_user_id,
    'coin_purchase_order',
    v_order.id,
    NULL, NULL, NULL,
    '/activity?section=orders',
    true,
    jsonb_build_object('order_id', v_order.id, 'payment_reference', v_order.payment_reference, 'total_coins', v_order.total_coins, 'price_amount', v_order.price_amount, 'currency_code', v_order.currency_code, 'status', v_order.status),
    'notif_proof_cust_' || v_order.id::text
  );

  -- Staff payment reviewer queue notification
  FOR v_staff IN
    SELECT DISTINCT g.user_id FROM public.staff_role_grants g
    WHERE g.is_active = true AND g.role IN ('owner', 'payment_reviewer')
  LOOP
    PERFORM public.emit_user_notification(
      v_staff.user_id,
      'coin_purchase_proof_submitted',
      'zitro',
      'Coin payment proof submitted: ' || v_order.payment_reference,
      'Order ' || v_order.payment_reference || ' (' || v_order.total_coins::text || ' coins · ' || v_order.currency_code || ' ' || round(v_order.price_amount, 2)::text || ') is ready for bank verification.',
      v_user_id,
      'coin_purchase_order',
      v_order.id,
      NULL, NULL, NULL,
      '/admin/coins?tab=orders',
      false,
      jsonb_build_object('order_id', v_order.id, 'payment_reference', v_order.payment_reference, 'total_coins', v_order.total_coins, 'price_amount', v_order.price_amount, 'currency_code', v_order.currency_code),
      'notif_proof_sub_' || v_order.id::text || '_' || v_staff.user_id::text
    );
  END LOOP;

  RETURN jsonb_build_object(
    'success', true,
    'order_id', v_order.id,
    'status', v_order.status,
    'payment_reference', v_order.payment_reference,
    'approval_source', v_order.approval_source,
    'auto_approval_eligible_at', v_order.auto_approval_eligible_at
  );
END;
$function$;

-- 5. Trusted Bank Settlement Verification Event RPC
--    Must be satisfied before automatic approval can EVER credit coins.
--    An unverified uploaded screenshot has bank_verified = false and CANNOT be auto-credited.
CREATE OR REPLACE FUNCTION public.mark_coin_order_bank_verified(
  p_order_id uuid,
  p_verified_amount numeric,
  p_verified_currency text,
  p_bank_settlement_reference text,
  p_verification_source text DEFAULT 'payment_reviewer_verified',
  p_notes text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_clean_ref text := nullif(btrim(coalesce(p_bank_settlement_reference, '')), '');
  v_clean_src text := coalesce(nullif(btrim(coalesce(p_verification_source, '')), ''), 'payment_reviewer_verified');
BEGIN
  IF NOT public._is_trusted_backend() AND NOT public.is_payment_reviewer() THEN
    RAISE EXCEPTION 'FORBIDDEN: Only an authorized payment reviewer, owner, or trusted bank service can confirm bank settlement';
  END IF;
  IF p_verified_amount IS NULL OR p_verified_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_VERIFIED_AMOUNT';
  END IF;
  IF v_clean_ref IS NULL OR char_length(v_clean_ref) < 3 THEN
    RAISE EXCEPTION 'BANK_SETTLEMENT_REFERENCE_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;
  IF v_order.status = 'completed' THEN
    RETURN jsonb_build_object('success', true, 'already_completed', true, 'order_id', v_order.id);
  END IF;
  IF v_order.status NOT IN ('proof_submitted', 'under_review', 'processing') THEN
    RAISE EXCEPTION 'ORDER_NOT_ELIGIBLE_FOR_BANK_VERIFICATION: Status is %', v_order.status;
  END IF;

  UPDATE public.coin_purchase_orders
  SET bank_verified = true,
      bank_verification_source = v_clean_src,
      bank_verified_at = now(),
      bank_verified_amount = p_verified_amount,
      bank_verified_currency = upper(coalesce(nullif(btrim(p_verified_currency), ''), v_order.currency_code)),
      bank_verified_by = v_actor,
      bank_settlement_reference = coalesce(bank_settlement_reference, v_clean_ref),
      verified_amount = coalesce(verified_amount, p_verified_amount),
      verified_currency = coalesce(verified_currency, upper(coalesce(nullif(btrim(p_verified_currency), ''), v_order.currency_code))),
      status = CASE WHEN status = 'proof_submitted' THEN 'processing' ELSE status END,
      auto_approval_error = NULL,
      updated_at = now()
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  IF v_actor IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (
      v_actor,
      'mark_coin_order_bank_verified',
      'coin_purchase_orders',
      v_order.id::text,
      jsonb_build_object('bank_verified', false),
      jsonb_build_object('bank_verified', true, 'bank_verified_amount', p_verified_amount, 'bank_settlement_reference', v_clean_ref, 'source', v_clean_src),
      coalesce(nullif(btrim(p_notes), ''), 'Bank settlement confirmed')
    );
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'order_id', v_order.id,
    'bank_verified', true,
    'auto_approval_eligible_at', v_order.auto_approval_eligible_at,
    'approval_source', v_order.approval_source
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.mark_coin_order_bank_verified(uuid, numeric, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.mark_coin_order_bank_verified(uuid, numeric, text, text, text, text) TO authenticated;

-- 6. Extend verify_and_credit_purchase_order to support trusted system auto-approval
--    (recording approval_source = 'automatic', setting bank_verified = true when manually reviewed,
--     and still enforcing independent 2nd review for large >= ₦100,000 NGN orders).
CREATE OR REPLACE FUNCTION public.verify_and_credit_purchase_order(
  p_order_id uuid,
  p_verified_amount numeric,
  p_verified_currency text,
  p_bank_settlement_reference text,
  p_verification_notes text DEFAULT NULL,
  p_is_system boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_tx public.coin_transactions;
  v_rate numeric(14, 4);
  v_calculated_coins bigint;
  v_uncredited_remainder numeric(12, 2);
  v_coin_diff bigint;
  v_discrepancy_flagged boolean := false;
  v_requires_second boolean := false;
  v_clean_bank_ref text := nullif(btrim(coalesce(p_bank_settlement_reference, '')), '');
  v_clean_notes text := coalesce(nullif(btrim(coalesce(p_verification_notes, '')), ''), 'Verified against bank settlement');
  v_reviewer_rec RECORD;
  v_system_mode boolean := coalesce(p_is_system, false)
    AND (public._is_trusted_backend() OR coalesce(current_setting('app.coin_auto_approval', true), '') = 'true');
  v_audit_actor uuid;
BEGIN
  IF NOT v_system_mode AND NOT public._is_trusted_backend() AND NOT public.is_payment_reviewer() THEN
    RAISE EXCEPTION 'FORBIDDEN: Authorized payment reviewer or owner required';
  END IF;

  IF p_verified_amount IS NULL OR p_verified_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_VERIFIED_AMOUNT';
  END IF;

  IF v_clean_bank_ref IS NULL OR char_length(v_clean_bank_ref) < 3 THEN
    RAISE EXCEPTION 'BANK_SETTLEMENT_REFERENCE_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  -- Idempotency guarantee: never credit the same order twice
  IF v_order.status = 'completed' THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_completed', true,
      'status', 'completed',
      'order_id', v_order.id,
      'total_coins', coalesce(v_order.calculated_coins, v_order.total_coins)
    );
  END IF;

  IF v_order.status NOT IN ('proof_submitted', 'under_review', 'processing') THEN
    RAISE EXCEPTION 'ORDER_NOT_READY_FOR_VERIFICATION: Order status is %', v_order.status;
  END IF;

  -- Safety check: automated approval CANNOT run unless bank settlement has been independently verified!
  IF v_system_mode AND NOT coalesce(v_order.bank_verified, false) THEN
    RAISE EXCEPTION 'BANK_SETTLEMENT_NOT_VERIFIED: Automatic approval refuses unverified receipts';
  END IF;

  IF v_order.claimed_by IS NOT NULL AND NOT v_system_mode AND v_order.claimed_by <> v_actor AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'ORDER_CLAIMED_BY_OTHER_REVIEWER';
  END IF;

  v_rate := coalesce(v_order.locked_rate_per_coin, 50.0);
  IF v_rate <= 0 THEN
    RAISE EXCEPTION 'INVALID_LOCKED_RATE';
  END IF;

  v_calculated_coins := floor(p_verified_amount / v_rate)::bigint;
  IF v_calculated_coins < 1 THEN
    RAISE EXCEPTION 'INSUFFICIENT_VERIFIED_AMOUNT: Actual verified payment does not support at least 1 coin';
  END IF;

  v_uncredited_remainder := round((p_verified_amount - (v_calculated_coins * v_rate))::numeric, 2);
  v_coin_diff := v_calculated_coins - v_order.total_coins;
  v_discrepancy_flagged := abs(v_coin_diff) > 20;
  v_requires_second := upper(v_order.currency_code) = 'NGN' AND (v_order.price_amount >= 100000 OR p_verified_amount >= 100000);

  v_audit_actor := coalesce(
    v_actor,
    v_order.bank_verified_by,
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1)
  );

  -- Large NGN orders >= 100,000 always require independent second review (never auto-credited single-step)
  IF v_requires_second THEN
    IF v_system_mode THEN
      RAISE EXCEPTION 'SECOND_REVIEW_REQUIRED: Large payments >= NGN 100,000 cannot be auto-credited without independent second review';
    END IF;

    UPDATE public.coin_purchase_orders
    SET status = 'awaiting_second_review',
        requires_second_review = true,
        first_reviewed_by = v_actor,
        first_reviewed_at = now(),
        first_review_notes = v_clean_notes,
        bank_verified = true,
        bank_verification_source = coalesce(bank_verification_source, 'payment_reviewer_verified'),
        bank_verified_at = coalesce(bank_verified_at, now()),
        bank_verified_amount = coalesce(bank_verified_amount, p_verified_amount),
        bank_verified_currency = coalesce(bank_verified_currency, upper(p_verified_currency)),
        bank_verified_by = coalesce(bank_verified_by, v_actor),
        bank_settlement_reference = v_clean_bank_ref,
        verified_amount = p_verified_amount,
        verified_currency = upper(p_verified_currency),
        calculated_coins = v_calculated_coins,
        uncredited_fiat_remainder = v_uncredited_remainder,
        discrepancy_coins = v_coin_diff,
        discrepancy_review_required = v_discrepancy_flagged,
        discrepancy_status = CASE WHEN v_discrepancy_flagged THEN 'flagged' ELSE 'none' END,
        updated_at = now()
    WHERE id = v_order.id;

    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_actor,
      'first_review_coin_purchase',
      'coin_purchase_orders',
      v_order.id::text,
      jsonb_build_object('status', v_order.status),
      jsonb_build_object('status', 'awaiting_second_review', 'verified_amount', p_verified_amount, 'calculated_coins', v_calculated_coins, 'discrepancy_coins', v_coin_diff),
      v_clean_notes
    );

    FOR v_reviewer_rec IN
      SELECT DISTINCT g.user_id FROM public.staff_role_grants g
      WHERE g.is_active = true AND g.role IN ('owner', 'payment_reviewer') AND g.user_id <> v_actor
    LOOP
      PERFORM public.emit_user_notification(
        v_reviewer_rec.user_id, 'coin_second_review_required', 'zitro',
        'Second review required: ' || v_order.payment_reference,
        'Large coin order (' || v_order.currency_code || ' ' || round(p_verified_amount, 2)::text || ') passed first review and needs independent second confirmation.',
        v_actor, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/admin/coins?tab=orders', false,
        jsonb_build_object('order_id', v_order.id), 'notif_2nd_rev_' || v_order.id::text || '_' || v_reviewer_rec.user_id::text
      );
    END LOOP;

    RETURN jsonb_build_object(
      'success', true,
      'status', 'awaiting_second_review',
      'requires_second_review', true,
      'order_id', v_order.id,
      'calculated_coins', v_calculated_coins,
      'uncredited_fiat_remainder', v_uncredited_remainder,
      'discrepancy_coins', v_coin_diff,
      'discrepancy_review_required', v_discrepancy_flagged,
      'message', 'First verification recorded. An independent second reviewer must confirm before coins are credited.'
    );
  END IF;

  -- Also hold auto-approval if verified amount causes >20 coin discrepancy
  IF v_system_mode AND v_discrepancy_flagged THEN
    RAISE EXCEPTION 'DISCREPANCY_REVIEW_REQUIRED: Automatic approval paused due to >20 coin discrepancy';
  END IF;

  PERFORM set_config('app.trusted_payment_service', 'true', true);

  v_tx := public.credit_coins(
    v_order.user_id,
    v_calculated_coins,
    'purchase',
    'credit_order_' || v_order.id::text,
    'Coin Purchase Order: ' || v_order.payment_reference,
    jsonb_build_object(
      'origin_type', 'purchased',
      'country_code', coalesce(v_order.country_code, 'NG'),
      'order_id', v_order.id,
      'package_id', v_order.package_id,
      'bank_settlement_reference', v_clean_bank_ref,
      'expected_amount', v_order.price_amount,
      'verified_amount', p_verified_amount,
      'verified_currency', upper(p_verified_currency),
      'expected_coins', v_order.total_coins,
      'calculated_coins', v_calculated_coins,
      'uncredited_fiat_remainder', v_uncredited_remainder,
      'discrepancy_coins', v_coin_diff,
      'discrepancy_review_required', v_discrepancy_flagged,
      'approval_source', CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END,
      'verified_by', CASE WHEN v_system_mode THEN NULL ELSE v_actor END,
      'verification_notes', v_clean_notes
    ),
    'platform_purchase'
  );

  UPDATE public.coin_purchase_orders
  SET status = 'completed',
      approval_source = CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END,
      claimed_by = CASE WHEN v_system_mode THEN claimed_by ELSE coalesce(claimed_by, v_actor) END,
      claimed_at = CASE WHEN v_system_mode THEN claimed_at ELSE coalesce(claimed_at, now()) END,
      verified_at = now(),
      verified_by = CASE WHEN v_system_mode THEN NULL ELSE v_actor END,
      credited_at = now(),
      credit_transaction_id = v_tx.id,
      transaction_id = v_tx.id,
      bank_verified = true,
      bank_verification_source = coalesce(bank_verification_source, CASE WHEN v_system_mode THEN 'automated_verified_settlement' ELSE 'payment_reviewer_verified' END),
      bank_verified_at = coalesce(bank_verified_at, now()),
      bank_verified_amount = coalesce(bank_verified_amount, p_verified_amount),
      bank_verified_currency = coalesce(bank_verified_currency, upper(p_verified_currency)),
      bank_verified_by = coalesce(bank_verified_by, v_actor),
      bank_settlement_reference = v_clean_bank_ref,
      verified_amount = p_verified_amount,
      verified_currency = upper(p_verified_currency),
      calculated_coins = v_calculated_coins,
      uncredited_fiat_remainder = v_uncredited_remainder,
      discrepancy_coins = v_coin_diff,
      discrepancy_review_required = v_discrepancy_flagged,
      discrepancy_status = CASE WHEN v_discrepancy_flagged THEN 'flagged' ELSE 'none' END,
      verification_notes = v_clean_notes,
      auto_approval_error = NULL,
      updated_at = now()
  WHERE id = v_order.id;

  IF v_audit_actor IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_audit_actor,
      CASE WHEN v_system_mode THEN 'auto_approve_coin_purchase' ELSE 'verify_coin_purchase' END,
      'coin_purchase_orders',
      v_order.id::text,
      jsonb_build_object('status', v_order.status, 'expected_amount', v_order.price_amount, 'expected_coins', v_order.total_coins),
      jsonb_build_object('status', 'completed', 'approval_source', CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END, 'credit_tx_id', v_tx.id, 'verified_amount', p_verified_amount, 'calculated_coins', v_calculated_coins),
      v_clean_notes
    );
  END IF;

  PERFORM public.emit_user_notification(
    v_order.user_id, 'coin_purchase_credited', 'zitro',
    v_calculated_coins::text || ' Zitro Coins credited',
    'Payment confirmed for order ' || v_order.payment_reference || '. Your wallet has been credited with ' || v_calculated_coins::text || ' purchased coins.',
    NULL, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/wallet', false,
    jsonb_build_object('order_id', v_order.id, 'coins', v_calculated_coins, 'approval_source', CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END),
    'notif_order_credited_' || v_order.id::text
  );

  RETURN jsonb_build_object(
    'success', true,
    'status', 'completed',
    'approval_source', CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END,
    'order_id', v_order.id,
    'total_coins', v_calculated_coins,
    'uncredited_fiat_remainder', v_uncredited_remainder,
    'discrepancy_coins', v_coin_diff,
    'discrepancy_review_required', v_discrepancy_flagged,
    'transaction_id', v_tx.id
  );
END;
$function$;

-- Drop redundant 5-arg overload if present so single 6-arg signature resolves cleanly
DROP FUNCTION IF EXISTS public.verify_and_credit_purchase_order(uuid, numeric, text, text, text);

REVOKE ALL ON FUNCTION public.verify_and_credit_purchase_order(uuid, numeric, text, text, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.verify_and_credit_purchase_order(uuid, numeric, text, text, text, boolean) TO authenticated;

-- 7. Automated Coin Approval Processor (Service-role / cron only; NEVER credits unverified receipts!)
CREATE OR REPLACE FUNCTION public.process_due_coin_auto_approvals(p_batch_size integer DEFAULT 50)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg jsonb;
  v_rec RECORD;
  v_processed int := 0;
  v_errors int := 0;
  v_unverified_due int := 0;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public._is_trusted_backend() THEN
    RAISE EXCEPTION 'SERVICE_ROLE_REQUIRED';
  END IF;

  v_cfg := public.get_coin_payment_auto_approval_config();
  IF NOT coalesce((v_cfg->>'enabled')::boolean, false) THEN
    RETURN jsonb_build_object('enabled', false, 'processed', 0, 'errors', 0, 'unverified_waiting', 0);
  END IF;

  -- Record visible diagnostic note for expired timers that still lack trusted bank settlement verification
  UPDATE public.coin_purchase_orders
  SET auto_approval_error = 'Awaiting verified bank settlement before automatic approval can release coins',
      updated_at = now()
  WHERE status IN ('proof_submitted', 'under_review', 'processing')
    AND approval_source = 'automatic'
    AND bank_verified = false
    AND auto_approval_eligible_at IS NOT NULL
    AND auto_approval_eligible_at <= now()
    AND auto_approval_error IS DISTINCT FROM 'Awaiting verified bank settlement before automatic approval can release coins';
  GET DIAGNOSTICS v_unverified_due = ROW_COUNT;

  PERFORM set_config('app.coin_auto_approval', 'true', true);

  FOR v_rec IN
    SELECT *
    FROM public.coin_purchase_orders
    WHERE status IN ('proof_submitted', 'under_review', 'processing')
      AND approval_source = 'automatic'
      AND bank_verified = true
      AND auto_approval_eligible_at IS NOT NULL
      AND auto_approval_eligible_at <= now()
    ORDER BY auto_approval_eligible_at ASC
    LIMIT least(greatest(coalesce(p_batch_size, 50), 1), 200)
    FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      PERFORM public.verify_and_credit_purchase_order(
        v_rec.id,
        coalesce(v_rec.bank_verified_amount, v_rec.verified_amount, v_rec.price_amount),
        coalesce(v_rec.bank_verified_currency, v_rec.verified_currency, v_rec.currency_code),
        coalesce(v_rec.bank_settlement_reference, 'AUTO-SETTLED-' || v_rec.payment_reference),
        'Automatic system approval after verified bank settlement & timer completion',
        true
      );
      v_processed := v_processed + 1;
    EXCEPTION WHEN OTHERS THEN
      v_errors := v_errors + 1;
      UPDATE public.coin_purchase_orders
      SET auto_approval_error = SQLERRM,
          updated_at = now()
      WHERE id = v_rec.id;
    END;
  END LOOP;

  RETURN jsonb_build_object(
    'enabled', true,
    'processed', v_processed,
    'errors', v_errors,
    'unverified_waiting', v_unverified_due
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.process_due_coin_auto_approvals(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.process_due_coin_auto_approvals(integer) TO service_role;

DO $$
BEGIN
  PERFORM cron.unschedule('zitro-coin-auto-approval-worker');
EXCEPTION WHEN OTHERS THEN
  NULL;
END $$;

SELECT cron.schedule(
  'zitro-coin-auto-approval-worker',
  '* * * * *',
  'SELECT public.process_due_coin_auto_approvals(50);'
);
