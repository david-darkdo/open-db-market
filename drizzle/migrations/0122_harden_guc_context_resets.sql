-- ============================================================
-- Zitro Market — Final Economy Activation (Hardening 0122)
-- Restore transaction-local security/trigger bypass GUCs cleanly
-- before returning (and on exceptions) so subsequent statements
-- in the same transaction always enforce triggers & guards.
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0121)
-- ============================================================

-- 1. reconcile_seller_quota_states: restore app.in_quota_reconciliation cleanly
CREATE OR REPLACE FUNCTION public.reconcile_seller_quota_states(p_seller_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller public.sellers%ROWTYPE;
  v_weights jsonb;
  v_free_mult numeric(8,4) := 0.1000;
  v_prot_mult numeric(8,4) := 0.5000;
  v_paid_mult numeric(8,4) := 1.0000;
  v_step_inc numeric(8,4) := 0.2500;
  v_prod_quota integer := 0;
  v_svc_quota integer := 0;
  v_listings_paused integer := 0;
  v_listings_restored integer := 0;
  v_services_paused integer := 0;
  v_services_restored integer := 0;
  v_pause_reason text;
  v_designated_listing uuid;
  v_designated_service uuid;
  v_use_free_single boolean := false;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
BEGIN
  IF p_seller_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'missing_seller_id');
  END IF;

  SELECT * INTO v_seller
  FROM public.sellers
  WHERE id = p_seller_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'seller_not_found');
  END IF;

  SELECT value INTO v_weights FROM public.app_settings WHERE key = 'discovery_visibility_weights';
  IF v_weights IS NOT NULL THEN
    v_free_mult := coalesce((v_weights->>'free_multiplier')::numeric, 0.1000);
    v_prot_mult := coalesce((v_weights->>'protected_multiplier')::numeric, 0.5000);
    v_paid_mult := coalesce((v_weights->>'paid_baseline')::numeric, 1.0000);
    v_step_inc := coalesce((v_weights->>'promoted_step_increment')::numeric, 0.2500);
  END IF;

  v_use_free_single := (v_seller.keep_showroom_active = false AND v_seller.visibility_mode = 'free');

  BEGIN
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);

    IF v_seller.status <> 'active' THEN
      UPDATE public.listings
      SET quota_paused_at = coalesce(quota_paused_at, now()),
          quota_pause_reason = 'seller_inactive'
      WHERE seller_id = p_seller_id AND status = 'published' AND quota_paused_at IS NULL;
      GET DIAGNOSTICS v_listings_paused = ROW_COUNT;

      UPDATE public.services
      SET quota_paused_at = coalesce(quota_paused_at, now()),
          quota_pause_reason = 'seller_inactive'
      WHERE seller_id = p_seller_id AND status = 'published' AND quota_paused_at IS NULL;
      GET DIAGNOSTICS v_services_paused = ROW_COUNT;

      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      RETURN jsonb_build_object('ok', true, 'seller_id', p_seller_id, 'mode', 'seller_inactive', 'listings_paused', v_listings_paused, 'services_paused', v_services_paused);
    END IF;

    IF v_use_free_single THEN
      SELECT l.id INTO v_designated_listing
      FROM public.listings l
      WHERE l.id = v_seller.free_active_listing_id
        AND l.seller_id = p_seller_id
        AND l.status = 'published'
      LIMIT 1;

      IF v_designated_listing IS NULL THEN
        SELECT l.id INTO v_designated_listing
        FROM public.listings l
        WHERE l.seller_id = p_seller_id
          AND l.status = 'published'
        ORDER BY coalesce(l.published_at, l.created_at) ASC, l.created_at ASC, l.id ASC
        LIMIT 1;

        UPDATE public.sellers
        SET free_active_listing_id = v_designated_listing
        WHERE id = p_seller_id AND free_active_listing_id IS DISTINCT FROM v_designated_listing;
      END IF;

      SELECT sv.id INTO v_designated_service
      FROM public.services sv
      WHERE sv.id = v_seller.free_active_service_id
        AND sv.seller_id = p_seller_id
        AND sv.status = 'published'
      LIMIT 1;

      IF v_designated_service IS NULL THEN
        SELECT sv.id INTO v_designated_service
        FROM public.services sv
        WHERE sv.seller_id = p_seller_id
          AND sv.status = 'published'
        ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.created_at ASC, sv.id ASC
        LIMIT 1;

        UPDATE public.sellers
        SET free_active_service_id = v_designated_service
        WHERE id = p_seller_id AND free_active_service_id IS DISTINCT FROM v_designated_service;
      END IF;

      WITH paused AS (
        UPDATE public.listings
        SET quota_paused_at = now(),
            quota_pause_reason = 'free_visibility_entitlement',
            visibility_tier = 'free',
            visibility_multiplier = v_free_mult
        WHERE seller_id = p_seller_id
          AND status = 'published'
          AND id IS DISTINCT FROM v_designated_listing
          AND is_promoted = false
          AND quota_paused_at IS NULL
        RETURNING id
      ),
      restored AS (
        UPDATE public.listings
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            visibility_tier = CASE WHEN is_promoted THEN 'promoted' ELSE 'free' END,
            visibility_multiplier = CASE
              WHEN is_promoted THEN round((v_paid_mult + coalesce(promotion_tier_step, 1) * v_step_inc)::numeric, 4)
              ELSE v_free_mult
            END
        WHERE seller_id = p_seller_id
          AND status = 'published'
          AND (id = v_designated_listing OR is_promoted = true)
          AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM CASE WHEN is_promoted THEN 'promoted' ELSE 'free' END)
        RETURNING id
      )
      SELECT (SELECT count(*) FROM paused), (SELECT count(*) FROM restored)
      INTO v_listings_paused, v_listings_restored;

      WITH paused_s AS (
        UPDATE public.services
        SET quota_paused_at = now(),
            quota_pause_reason = 'free_visibility_entitlement',
            visibility_tier = 'free',
            visibility_multiplier = v_free_mult
        WHERE seller_id = p_seller_id
          AND status = 'published'
          AND id IS DISTINCT FROM v_designated_service
          AND is_promoted = false
          AND quota_paused_at IS NULL
        RETURNING id
      ),
      restored_s AS (
        UPDATE public.services
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            visibility_tier = CASE WHEN is_promoted THEN 'promoted' ELSE 'free' END,
            visibility_multiplier = CASE
              WHEN is_promoted THEN round((v_paid_mult + coalesce(promotion_tier_step, 1) * v_step_inc)::numeric, 4)
              ELSE v_free_mult
            END
        WHERE seller_id = p_seller_id
          AND status = 'published'
          AND (id = v_designated_service OR is_promoted = true)
          AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM CASE WHEN is_promoted THEN 'promoted' ELSE 'free' END)
        RETURNING id
      )
      SELECT (SELECT count(*) FROM paused_s), (SELECT count(*) FROM restored_s)
      INTO v_services_paused, v_services_restored;
    ELSE
      v_prod_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_listings'), 1));
      v_svc_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_services'), 1));
      v_pause_reason := CASE WHEN v_seller.keep_showroom_active THEN 'plan_quota_exceeded' ELSE 'free_visibility_entitlement' END;

      WITH ranked AS (
        SELECT
          l.id,
          row_number() OVER (ORDER BY l.is_promoted DESC, coalesce(l.published_at, l.created_at) ASC, l.id ASC) AS rn
        FROM public.listings l
        WHERE l.seller_id = p_seller_id AND l.status = 'published'
      ),
      to_pause AS (
        UPDATE public.listings l
        SET quota_paused_at = now(),
            quota_pause_reason = v_pause_reason,
            visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'free' END,
            visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_free_mult END
        FROM ranked r
        WHERE l.id = r.id
          AND r.rn > v_prod_quota
          AND l.is_promoted = false
          AND l.quota_paused_at IS NULL
        RETURNING l.id
      ),
      to_restore AS (
        UPDATE public.listings l
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            visibility_tier = CASE
              WHEN l.is_promoted THEN 'promoted'
              WHEN v_seller.keep_showroom_active THEN 'protected'
              WHEN v_seller.visibility_mode IN ('legacy', 'paid_active') THEN 'paid_active'
              ELSE 'free'
            END,
            visibility_multiplier = CASE
              WHEN l.is_promoted THEN round((v_paid_mult + coalesce(l.promotion_tier_step, 1) * v_step_inc)::numeric, 4)
              WHEN v_seller.keep_showroom_active THEN v_prot_mult
              WHEN v_seller.visibility_mode IN ('legacy', 'paid_active') THEN v_paid_mult
              ELSE v_free_mult
            END
        FROM ranked r
        WHERE l.id = r.id
          AND (r.rn <= v_prod_quota OR l.is_promoted = true)
          AND l.quota_paused_at IS NOT NULL
        RETURNING l.id
      )
      SELECT (SELECT count(*) FROM to_pause), (SELECT count(*) FROM to_restore)
      INTO v_listings_paused, v_listings_restored;

      WITH ranked_s AS (
        SELECT
          sv.id,
          row_number() OVER (ORDER BY sv.is_promoted DESC, coalesce(sv.published_at, sv.created_at) ASC, sv.id ASC) AS rn
        FROM public.services sv
        WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
      ),
      to_pause_s AS (
        UPDATE public.services sv
        SET quota_paused_at = now(),
            quota_pause_reason = v_pause_reason,
            visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'free' END,
            visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_free_mult END
        FROM ranked_s r
        WHERE sv.id = r.id
          AND r.rn > v_svc_quota
          AND sv.is_promoted = false
          AND sv.quota_paused_at IS NULL
        RETURNING sv.id
      ),
      to_restore_s AS (
        UPDATE public.services sv
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            visibility_tier = CASE
              WHEN sv.is_promoted THEN 'promoted'
              WHEN v_seller.keep_showroom_active THEN 'protected'
              WHEN v_seller.visibility_mode IN ('legacy', 'paid_active') THEN 'paid_active'
              ELSE 'free'
            END,
            visibility_multiplier = CASE
              WHEN sv.is_promoted THEN round((v_paid_mult + coalesce(sv.promotion_tier_step, 1) * v_step_inc)::numeric, 4)
              WHEN v_seller.keep_showroom_active THEN v_prot_mult
              WHEN v_seller.visibility_mode IN ('legacy', 'paid_active') THEN v_paid_mult
              ELSE v_free_mult
            END
        FROM ranked_s r
        WHERE sv.id = r.id
          AND (r.rn <= v_svc_quota OR sv.is_promoted = true)
          AND sv.quota_paused_at IS NOT NULL
        RETURNING sv.id
      )
      SELECT (SELECT count(*) FROM to_pause_s), (SELECT count(*) FROM to_restore_s)
      INTO v_services_paused, v_services_restored;
    END IF;

    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    RAISE;
  END;

  IF (v_listings_paused + v_listings_restored + v_services_paused + v_services_restored) > 0 THEN
    BEGIN
      PERFORM public.refresh_geo_seo_landing_stats();
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING '[reconcile_seller_quota_states] geo_seo refresh skipped: %', SQLERRM;
    END;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'seller_id', p_seller_id,
    'free_single_mode', v_use_free_single,
    'designated_free_listing_id', v_designated_listing,
    'designated_free_service_id', v_designated_service,
    'listings_paused', v_listings_paused,
    'listings_restored', v_listings_restored,
    'services_paused', v_services_paused,
    'services_restored', v_services_restored
  );
END;
$function$;

-- 2. admin_rollback_marketplace_transition: restore app.in_quota_reconciliation
CREATE OR REPLACE FUNCTION public.admin_rollback_marketplace_transition(
  p_run_id uuid DEFAULT NULL,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_resolved uuid;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_run public.entitlement_transition_runs;
  v_elem jsonb;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only platform owner can rollback entitlement transition';
  END IF;
  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  SELECT * INTO v_run
  FROM public.entitlement_transition_runs
  WHERE (p_run_id IS NULL OR id = p_run_id)
    AND status = 'applied'
  ORDER BY applied_at DESC
  LIMIT 1
  FOR UPDATE;

  IF v_run.id IS NULL THEN
    RAISE EXCEPTION 'NO_APPLIED_TRANSITION_RUN_FOUND';
  END IF;

  v_actor_resolved := coalesce(
    v_actor,
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1),
    (SELECT user_id FROM public.user_roles WHERE role = 'admin' LIMIT 1)
  );

  BEGIN
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);

    FOR v_elem IN SELECT value FROM jsonb_array_elements(v_run.snapshot_sellers) LOOP
      UPDATE public.sellers
      SET visibility_mode = v_elem->>'visibility_mode',
          free_active_listing_id = nullif(v_elem->>'free_active_listing_id', '')::uuid,
          free_active_service_id = nullif(v_elem->>'free_active_service_id', '')::uuid,
          entitlement_transitioned_at = nullif(v_elem->>'entitlement_transitioned_at', '')::timestamptz
      WHERE id = (v_elem->>'id')::uuid;
    END LOOP;

    FOR v_elem IN SELECT value FROM jsonb_array_elements(v_run.snapshot_listings) LOOP
      UPDATE public.listings
      SET quota_paused_at = nullif(v_elem->>'quota_paused_at', '')::timestamptz,
          quota_pause_reason = v_elem->>'quota_pause_reason',
          visibility_tier = coalesce(v_elem->>'visibility_tier', visibility_tier),
          visibility_multiplier = coalesce((v_elem->>'visibility_multiplier')::numeric, visibility_multiplier)
      WHERE id = (v_elem->>'id')::uuid;
    END LOOP;

    FOR v_elem IN SELECT value FROM jsonb_array_elements(v_run.snapshot_services) LOOP
      UPDATE public.services
      SET quota_paused_at = nullif(v_elem->>'quota_paused_at', '')::timestamptz,
          quota_pause_reason = v_elem->>'quota_pause_reason',
          visibility_tier = coalesce(v_elem->>'visibility_tier', visibility_tier),
          visibility_multiplier = coalesce((v_elem->>'visibility_multiplier')::numeric, visibility_multiplier)
      WHERE id = (v_elem->>'id')::uuid;
    END LOOP;

    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    RAISE;
  END;

  UPDATE public.entitlement_transition_runs
  SET status = 'rolled_back',
      rolled_back_at = now(),
      rolled_back_by = v_actor_resolved,
      rollback_reason = v_reason
  WHERE id = v_run.id;

  INSERT INTO public.app_settings (key, value)
  VALUES ('marketplace_entitlement_v2', jsonb_build_object('enabled', false, 'rolled_back_at', now(), 'last_transition_run_id', v_run.id))
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  IF v_actor_resolved IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (v_actor_resolved, 'rollback_marketplace_entitlement_transition', 'entitlement_transition_runs', v_run.id::text, v_run.preview_summary, jsonb_build_object('status', 'rolled_back'), v_reason);
  END IF;

  RETURN jsonb_build_object('rolled_back', true, 'run_id', v_run.id);
END;
$function$;

-- 3. verify_and_credit_purchase_order: restore app.trusted_payment_service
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

  IF v_system_mode AND v_discrepancy_flagged THEN
    RAISE EXCEPTION 'DISCREPANCY_REVIEW_REQUIRED: Automatic approval paused due to >20 coin discrepancy';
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

-- 4. process_due_coin_auto_approvals: restore app.coin_auto_approval cleanly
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
  v_prev_auto_ctx text := coalesce(nullif(current_setting('app.coin_auto_approval', true), ''), 'false');
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public._is_trusted_backend() THEN
    RAISE EXCEPTION 'SERVICE_ROLE_REQUIRED';
  END IF;

  v_cfg := public.get_coin_payment_auto_approval_config();
  IF NOT coalesce((v_cfg->>'enabled')::boolean, false) THEN
    RETURN jsonb_build_object('enabled', false, 'processed', 0, 'errors', 0, 'unverified_waiting', 0);
  END IF;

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

  BEGIN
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

    PERFORM set_config('app.coin_auto_approval', v_prev_auto_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.coin_auto_approval', v_prev_auto_ctx, true);
    RAISE;
  END;

  RETURN jsonb_build_object(
    'enabled', true,
    'processed', v_processed,
    'errors', v_errors,
    'unverified_waiting', v_unverified_due
  );
END;
$function$;

-- 5. activate_listing_promotion: restore app.in_quota_reconciliation cleanly
CREATE OR REPLACE FUNCTION public.activate_listing_promotion(
  p_promotion_id uuid,
  p_budget_coins integer
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_promo public.listing_promotions;
  v_wallet public.wallets;
  v_spendable bigint;
  v_weights jsonb;
  v_paid_base numeric(8,4) := 1.0000;
  v_step_inc numeric(8,4) := 0.2500;
  v_boost numeric(8,4);
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_promo FROM public.listing_promotions WHERE id = p_promotion_id FOR UPDATE;
  IF v_promo.id IS NULL THEN
    RAISE EXCEPTION 'PROMOTION_NOT_FOUND';
  END IF;
  IF v_promo.user_id <> v_user_id AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  IF p_budget_coins IS NULL OR p_budget_coins < v_promo.click_coin_cost THEN
    RAISE EXCEPTION 'BUDGET_TOO_LOW: Budget must cover at least 1 click (% coins)', v_promo.click_coin_cost;
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_promo.user_id FOR UPDATE;
  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);
  IF v_wallet.id IS NULL OR v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE';
  END IF;
  IF v_spendable < p_budget_coins THEN
    RAISE EXCEPTION 'INSUFFICIENT_COINS: Available % coins, requested budget % coins', v_spendable, p_budget_coins;
  END IF;

  SELECT value INTO v_weights FROM public.app_settings WHERE key = 'discovery_visibility_weights';
  IF v_weights IS NOT NULL THEN
    v_paid_base := coalesce((v_weights->>'paid_baseline')::numeric, 1.0000);
    v_step_inc := coalesce((v_weights->>'promoted_step_increment')::numeric, 0.2500);
  END IF;
  v_boost := round((v_paid_base + v_promo.tuner_step_order * v_step_inc)::numeric, 4);

  UPDATE public.listing_promotions
  SET status = 'active',
      budget_coins = p_budget_coins,
      spent_coins = 0,
      activated_at = coalesce(activated_at, now()),
      paused_at = NULL,
      exhausted_at = NULL,
      updated_at = now()
  WHERE id = v_promo.id
  RETURNING * INTO v_promo;

  BEGIN
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);
    IF v_promo.item_kind = 'product' THEN
      UPDATE public.listings
      SET is_promoted = true,
          active_promotion_id = v_promo.id,
          promotion_tier_step = v_promo.tuner_step_order,
          visibility_tier = 'promoted',
          visibility_multiplier = v_boost,
          quota_paused_at = NULL,
          quota_pause_reason = NULL,
          last_discovery_refresh_at = now()
      WHERE id = v_promo.listing_id AND status = 'published';

      UPDATE public.listing_refresh_schedules
      SET interval_hours = v_promo.refresh_interval_hours,
          next_refresh_at = now() + make_interval(hours => v_promo.refresh_interval_hours),
          refresh_status = 'active',
          pause_reason = NULL,
          updated_at = now()
      WHERE listing_id = v_promo.listing_id;
    ELSE
      UPDATE public.services
      SET is_promoted = true,
          active_promotion_id = v_promo.id,
          promotion_tier_step = v_promo.tuner_step_order,
          visibility_tier = 'promoted',
          visibility_multiplier = v_boost,
          quota_paused_at = NULL,
          quota_pause_reason = NULL,
          last_discovery_refresh_at = now()
      WHERE id = v_promo.service_id AND status = 'published';
    END IF;
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    RAISE;
  END;

  PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);

  RETURN jsonb_build_object('success', true, 'promotion', to_jsonb(v_promo));
END;
$function$;

-- 6. pause_listing_promotion: restore app.in_quota_reconciliation cleanly
CREATE OR REPLACE FUNCTION public.pause_listing_promotion(p_promotion_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_promo public.listing_promotions;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_promo FROM public.listing_promotions WHERE id = p_promotion_id FOR UPDATE;
  IF v_promo.id IS NULL THEN
    RAISE EXCEPTION 'PROMOTION_NOT_FOUND';
  END IF;
  IF v_promo.user_id <> v_user_id AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  UPDATE public.listing_promotions
  SET status = 'paused',
      paused_at = now(),
      updated_at = now()
  WHERE id = v_promo.id
  RETURNING * INTO v_promo;

  BEGIN
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);
    IF v_promo.item_kind = 'product' THEN
      UPDATE public.listings
      SET is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE id = v_promo.listing_id;
    ELSE
      UPDATE public.services
      SET is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE id = v_promo.service_id;
    END IF;
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    RAISE;
  END;

  PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);
  RETURN jsonb_build_object('success', true, 'promotion', to_jsonb(v_promo));
END;
$function$;

-- 7. record_qualifying_promotion_click: restore app.in_quota_reconciliation & app.trusted_payment_service cleanly
CREATE OR REPLACE FUNCTION public.record_qualifying_promotion_click(
  p_listing_id uuid,
  p_session_id text,
  p_click_kind text DEFAULT 'card_click',
  p_idempotency_key text DEFAULT NULL,
  p_is_bot boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_promo public.listing_promotions;
  v_seller public.sellers;
  v_wallet public.wallets;
  v_tx public.coin_transactions;
  v_event public.promotion_click_events;
  v_clean_session text := nullif(btrim(coalesce(p_session_id, '')), '');
  v_idem text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_spendable bigint;
  v_next_spent integer;
  v_exhausted boolean := false;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
  v_prev_pay_ctx text := coalesce(nullif(current_setting('app.trusted_payment_service', true), ''), 'false');
BEGIN
  IF p_listing_id IS NULL THEN
    RETURN jsonb_build_object('charged', false, 'status', 'no_listing');
  END IF;

  IF v_idem IS NOT NULL THEN
    SELECT * INTO v_event FROM public.promotion_click_events WHERE idempotency_key = v_idem;
    IF v_event.id IS NOT NULL THEN
      RETURN jsonb_build_object(
        'charged', (v_event.status = 'charged'),
        'status', 'deduped',
        'coins_charged', v_event.coins_charged,
        'event_id', v_event.id,
        'idempotent_replay', true
      );
    END IF;
  END IF;

  SELECT * INTO v_promo
  FROM public.listing_promotions
  WHERE listing_id = p_listing_id AND status = 'active'
  ORDER BY updated_at DESC
  LIMIT 1
  FOR UPDATE;

  IF v_promo.id IS NULL THEN
    RETURN jsonb_build_object('charged', false, 'status', 'no_active_promotion');
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = v_promo.seller_id;

  IF coalesce(p_is_bot, false) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'bot_filtered', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'bot_filtered', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_actor IS NOT NULL AND v_seller.owner_id = v_actor THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'owner_excluded', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'owner_excluded', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_clean_session IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.promotion_click_events e
    WHERE e.promotion_id = v_promo.id
      AND e.session_id = v_clean_session
      AND e.status = 'charged'
      AND e.created_at >= now() - interval '30 minutes'
  ) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'deduped', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'deduped', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_promo.spent_coins + v_promo.click_coin_cost > v_promo.budget_coins THEN
    UPDATE public.listing_promotions
    SET status = 'exhausted', exhausted_at = now(), updated_at = now()
    WHERE id = v_promo.id;

    BEGIN
      PERFORM set_config('app.in_quota_reconciliation', 'true', true);
      UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      RAISE;
    END;
    PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);

    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'budget_exhausted', v_idem
    ) RETURNING * INTO v_event;

    RETURN jsonb_build_object('charged', false, 'status', 'budget_exhausted', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_promo.user_id FOR UPDATE;
  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);
  IF v_wallet.id IS NULL OR v_wallet.status <> 'active' OR v_spendable < v_promo.click_coin_cost THEN
    UPDATE public.listing_promotions SET status = 'paused', paused_at = now(), updated_at = now() WHERE id = v_promo.id;

    BEGIN
      PERFORM set_config('app.in_quota_reconciliation', 'true', true);
      UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      RAISE;
    END;
    PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);

    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'insufficient_balance', v_idem
    ) RETURNING * INTO v_event;

    RETURN jsonb_build_object('charged', false, 'status', 'insufficient_balance', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_idem IS NULL THEN
    v_idem := 'promo_clk_' || v_promo.id::text || '_' || coalesce(v_clean_session, gen_random_uuid()::text) || '_' || floor(extract(epoch FROM now()))::text;
  END IF;

  BEGIN
    PERFORM set_config('app.trusted_payment_service', 'true', true);
    v_tx := public.debit_coins(
      v_promo.user_id,
      v_promo.click_coin_cost,
      'promotion_spend',
      v_idem,
      'Listing Promotion Click: Step ' || v_promo.tuner_step_order::text,
      jsonb_build_object(
        'promotion_id', v_promo.id,
        'listing_id', p_listing_id,
        'tier_code', v_promo.tier_code,
        'click_kind', coalesce(p_click_kind, 'card_click'),
        'session_id', v_clean_session
      ),
      'system_revenue'
    );
    PERFORM set_config('app.trusted_payment_service', v_prev_pay_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.trusted_payment_service', v_prev_pay_ctx, true);
    RAISE;
  END;

  v_next_spent := v_promo.spent_coins + v_promo.click_coin_cost;
  v_exhausted := (v_next_spent + v_promo.click_coin_cost > v_promo.budget_coins);

  UPDATE public.listing_promotions
  SET spent_coins = v_next_spent,
      clicks_charged_count = clicks_charged_count + 1,
      status = CASE WHEN v_exhausted THEN 'exhausted' ELSE 'active' END,
      exhausted_at = CASE WHEN v_exhausted THEN now() ELSE NULL END,
      updated_at = now()
  WHERE id = v_promo.id;

  IF v_exhausted THEN
    BEGIN
      PERFORM set_config('app.in_quota_reconciliation', 'true', true);
      UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      RAISE;
    END;
    PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);
  END IF;

  INSERT INTO public.promotion_click_events (
    promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, coin_transaction_id, idempotency_key
  ) VALUES (
    v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, v_promo.click_coin_cost, 'charged', v_tx.id, v_idem
  ) RETURNING * INTO v_event;

  RETURN jsonb_build_object(
    'charged', true,
    'status', 'charged',
    'coins_charged', v_promo.click_coin_cost,
    'transaction_id', v_tx.id,
    'event_id', v_event.id,
    'remaining_budget', greatest(0, v_promo.budget_coins - v_next_spent),
    'promotion_exhausted', v_exhausted
  );
END;
$function$;
