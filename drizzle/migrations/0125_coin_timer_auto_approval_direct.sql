-- ============================================================
-- Zitro Market — Direct Timer-Based Coin Auto-Approval
-- Migration 0125 (Baseline: 0124):
--   When Coin Payment Auto-Approval is ON and duration is configured,
--   any coin payment submitted under that window is approved and credited
--   automatically once auto_approval_eligible_at elapses (without waiting
--   for manual Mark Bank Verified or external bank webhook settlement).
--   When Coin Payment Auto-Approval is OFF, all incoming payments require
--   manual admin approval.
--   Manual verification paths & manual dual-review (>= NGN 100,000) and
--   optional webhook endpoints remain safely preserved for future use.
-- ============================================================

CREATE OR REPLACE FUNCTION public.verify_and_credit_purchase_order(
  p_order_id uuid,
  p_verified_amount numeric,
  p_verified_currency text,
  p_bank_settlement_reference text,
  p_verification_notes text DEFAULT NULL::text,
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
  v_clean_curr text;
  v_reviewer_rec RECORD;
  v_system_mode boolean := coalesce(p_is_system, false)
    AND (public._is_trusted_backend() OR coalesce(current_setting('app.coin_auto_approval', true), '') = 'true');
  v_audit_actor uuid;
  v_prev_pay_ctx text := coalesce(nullif(current_setting('app.trusted_payment_service', true), ''), 'false');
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

  v_clean_curr := upper(coalesce(nullif(btrim(coalesce(p_verified_currency, '')), ''), v_order.currency_code));
  IF v_clean_curr <> upper(v_order.currency_code) THEN
    RAISE EXCEPTION 'CURRENCY_MISMATCH: Verified currency (%) does not match order currency (%)', v_clean_curr, v_order.currency_code;
  END IF;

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

  IF EXISTS (
    SELECT 1 FROM public.coin_purchase_orders o
    WHERE o.id <> v_order.id
      AND o.status = 'completed'
      AND lower(btrim(coalesce(o.bank_settlement_reference, ''))) = lower(btrim(v_clean_bank_ref))
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE: Bank settlement reference % is already settled on another order', v_clean_bank_ref;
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
  v_requires_second := NOT v_system_mode AND upper(v_order.currency_code) = 'NGN' AND (v_order.price_amount >= 100000 OR p_verified_amount >= 100000);

  v_audit_actor := coalesce(
    v_actor,
    v_order.bank_verified_by,
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1)
  );

  IF v_requires_second THEN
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
        bank_verified_currency = coalesce(bank_verified_currency, v_clean_curr),
        bank_verified_by = coalesce(bank_verified_by, v_actor),
        bank_settlement_reference = v_clean_bank_ref,
        verified_amount = p_verified_amount,
        verified_currency = v_clean_curr,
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

  BEGIN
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
        'verified_currency', v_clean_curr,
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
    PERFORM set_config('app.trusted_payment_service', v_prev_pay_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.trusted_payment_service', v_prev_pay_ctx, true);
    RAISE;
  END;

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
      bank_verified = CASE WHEN v_system_mode THEN coalesce(bank_verified, false) ELSE true END,
      bank_verification_source = coalesce(bank_verification_source, CASE WHEN v_system_mode THEN 'auto_approval_timer' ELSE 'payment_reviewer_verified' END),
      bank_verified_at = CASE WHEN v_system_mode THEN bank_verified_at ELSE coalesce(bank_verified_at, now()) END,
      bank_verified_amount = coalesce(bank_verified_amount, p_verified_amount),
      bank_verified_currency = coalesce(bank_verified_currency, v_clean_curr),
      bank_verified_by = CASE WHEN v_system_mode THEN bank_verified_by ELSE coalesce(bank_verified_by, v_actor) END,
      bank_settlement_reference = v_clean_bank_ref,
      verified_amount = p_verified_amount,
      verified_currency = v_clean_curr,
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
  v_prev_auto_ctx text := coalesce(nullif(current_setting('app.coin_auto_approval', true), ''), 'false');
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public._is_trusted_backend() THEN
    RAISE EXCEPTION 'SERVICE_ROLE_REQUIRED';
  END IF;

  v_cfg := public.get_coin_payment_auto_approval_config();
  IF NOT coalesce((v_cfg->>'enabled')::boolean, false) THEN
    RETURN jsonb_build_object('enabled', false, 'processed', 0, 'errors', 0);
  END IF;

  BEGIN
    PERFORM set_config('app.coin_auto_approval', 'true', true);

    FOR v_rec IN
      SELECT *
      FROM public.coin_purchase_orders
      WHERE status IN ('proof_submitted', 'under_review', 'processing')
        AND approval_source = 'automatic'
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
          coalesce(v_rec.bank_settlement_reference, 'AUTO-TIMER-' || v_rec.payment_reference),
          'Automatically approved by system timer after ' || coalesce(v_rec.auto_approval_duration_seconds::text || 's', 'configured duration'),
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

    PERFORM set_config('app.coin_auto_approval', v_prev_auto_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.coin_auto_approval', v_prev_auto_ctx, true);
    RAISE;
  END;

  RETURN jsonb_build_object(
    'enabled', true,
    'processed', v_processed,
    'errors', v_errors
  );
END;
$function$;

UPDATE public.coin_purchase_orders
SET auto_approval_error = NULL
WHERE status IN ('proof_submitted', 'under_review', 'processing')
  AND approval_source = 'automatic'
  AND auto_approval_error LIKE 'Awaiting verified bank settlement%';
