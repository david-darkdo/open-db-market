-- 0126: Restore free single-product entitlement after paid eligibility ends.
-- Reuses the deployed reconciliation function and preserves all existing
-- subscription, account-wide promotion, wallet, campaign and ownership logic.
-- Only corrects stale paid_active seller mode after no qualifying entitlement.
CREATE OR REPLACE FUNCTION public.reconcile_seller_quota_states(p_seller_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller public.sellers%ROWTYPE;
  v_acct_promo public.seller_account_promotions%ROWTYPE;
  v_wallet public.wallets%ROWTYPE;
  v_spendable bigint := 0;
  v_has_active_account_promo boolean := false;
  v_has_active_sub boolean := false;
  v_weights jsonb;
  v_free_mult numeric(8,4) := 0.1000;
  v_prot_mult numeric(8,4) := 0.5000;
  v_paid_mult numeric(8,4) := 1.0000;
  v_step_inc numeric(8,4) := 0.2500;
  v_promo_mult numeric(8,4);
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

  SELECT EXISTS (
    SELECT 1
    FROM public.seller_subscriptions ss
    WHERE ss.seller_id = p_seller_id
      AND ss.status = 'active'
      AND ss.starts_at <= now()
      AND ss.expires_at > now()
  ) INTO v_has_active_sub;

  SELECT * INTO v_acct_promo
  FROM public.seller_account_promotions
  WHERE seller_id = p_seller_id
  FOR UPDATE;

  IF v_acct_promo.id IS NOT NULL AND v_acct_promo.status = 'active' THEN
    SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_acct_promo.user_id;
    v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);
    IF v_seller.status = 'active'
       AND v_wallet.id IS NOT NULL
       AND v_wallet.status = 'active'
       AND v_spendable >= v_acct_promo.click_coin_cost THEN
      v_has_active_account_promo := true;
    ELSE
      UPDATE public.seller_account_promotions
      SET status = 'paused',
          pause_reason = CASE WHEN v_seller.status <> 'active' THEN 'seller_inactive' ELSE 'insufficient_balance' END,
          paused_at = now(),
          updated_at = now()
      WHERE id = v_acct_promo.id
      RETURNING * INTO v_acct_promo;
      v_has_active_account_promo := false;
    END IF;
  END IF;

  -- A seller moved to paid_active by a qualifying subscription must return to
  -- the free entitlement when that subscription and any account-wide promotion
  -- are no longer eligible. Without this transition, stale paid_active mode
  -- leaves the old plan quota in effect after expiry.
  IF v_seller.keep_showroom_active = false
     AND NOT v_has_active_sub
     AND NOT v_has_active_account_promo
     AND v_seller.visibility_mode = 'paid_active' THEN
    UPDATE public.sellers
    SET visibility_mode = 'free'
    WHERE id = p_seller_id
      AND visibility_mode = 'paid_active';
    v_seller.visibility_mode := 'free';
  END IF;

  v_use_free_single := (
    v_seller.keep_showroom_active = false
    AND NOT v_has_active_sub
    AND v_seller.visibility_mode = 'free'
    AND NOT v_has_active_account_promo
  );

  BEGIN
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);

    IF v_seller.status <> 'active' THEN
      UPDATE public.listings
      SET quota_paused_at = coalesce(quota_paused_at, now()),
          quota_pause_reason = 'seller_inactive',
          is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id AND status = 'published' AND (quota_paused_at IS NULL OR is_promoted = true);
      GET DIAGNOSTICS v_listings_paused = ROW_COUNT;

      UPDATE public.services
      SET quota_paused_at = coalesce(quota_paused_at, now()),
          quota_pause_reason = 'seller_inactive',
          is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id AND status = 'published' AND (quota_paused_at IS NULL OR is_promoted = true);
      GET DIAGNOSTICS v_services_paused = ROW_COUNT;

      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      RETURN jsonb_build_object('ok', true, 'seller_id', p_seller_id, 'mode', 'seller_inactive', 'listings_paused', v_listings_paused, 'services_paused', v_services_paused);
    END IF;

    IF v_has_active_account_promo THEN
      v_promo_mult := round((v_paid_mult + v_acct_promo.tuner_step_order * v_step_inc)::numeric, 4);

      WITH promoted_l AS (
        UPDATE public.listings
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            is_promoted = true,
            active_promotion_id = v_acct_promo.id,
            promotion_tier_step = v_acct_promo.tuner_step_order,
            visibility_tier = 'promoted',
            visibility_multiplier = v_promo_mult
        WHERE seller_id = p_seller_id
          AND status = 'published'
          AND (
            quota_paused_at IS NOT NULL
            OR is_promoted = false
            OR active_promotion_id IS DISTINCT FROM v_acct_promo.id
            OR promotion_tier_step IS DISTINCT FROM v_acct_promo.tuner_step_order
            OR visibility_tier IS DISTINCT FROM 'promoted'
            OR visibility_multiplier IS DISTINCT FROM v_promo_mult
          )
        RETURNING id
      )
      SELECT count(*) INTO v_listings_restored FROM promoted_l;

      WITH promoted_s AS (
        UPDATE public.services
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            is_promoted = true,
            active_promotion_id = v_acct_promo.id,
            promotion_tier_step = v_acct_promo.tuner_step_order,
            visibility_tier = 'promoted',
            visibility_multiplier = v_promo_mult
        WHERE seller_id = p_seller_id
          AND status = 'published'
          AND (
            quota_paused_at IS NOT NULL
            OR is_promoted = false
            OR active_promotion_id IS DISTINCT FROM v_acct_promo.id
            OR promotion_tier_step IS DISTINCT FROM v_acct_promo.tuner_step_order
            OR visibility_tier IS DISTINCT FROM 'promoted'
            OR visibility_multiplier IS DISTINCT FROM v_promo_mult
          )
        RETURNING id
      )
      SELECT count(*) INTO v_services_restored FROM promoted_s;

      -- Keep refresh schedules synced with account-wide promotion refresh interval
      INSERT INTO public.listing_refresh_schedules (
        item_kind, listing_id, seller_id, interval_hours, last_refresh_at, next_refresh_at, refresh_status, pause_reason
      )
      SELECT
        'product'::public.seller_mode,
        l.id,
        l.seller_id,
        v_acct_promo.refresh_interval_hours,
        coalesce(l.last_discovery_refresh_at, l.published_at, now()),
        now() + make_interval(hours => v_acct_promo.refresh_interval_hours),
        'active',
        NULL
      FROM public.listings l
      WHERE l.seller_id = p_seller_id AND l.status = 'published'
      ON CONFLICT (listing_id) DO UPDATE
      SET interval_hours = EXCLUDED.interval_hours,
          next_refresh_at = now() + make_interval(hours => EXCLUDED.interval_hours),
          refresh_status = 'active',
          pause_reason = NULL,
          updated_at = now();

      INSERT INTO public.listing_refresh_schedules (
        item_kind, service_id, seller_id, interval_hours, last_refresh_at, next_refresh_at, refresh_status, pause_reason
      )
      SELECT
        'service'::public.seller_mode,
        sv.id,
        sv.seller_id,
        v_acct_promo.refresh_interval_hours,
        coalesce(sv.last_discovery_refresh_at, sv.published_at, now()),
        now() + make_interval(hours => v_acct_promo.refresh_interval_hours),
        'active',
        NULL
      FROM public.services sv
      WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
      ON CONFLICT (service_id) DO UPDATE
      SET interval_hours = EXCLUDED.interval_hours,
          next_refresh_at = now() + make_interval(hours => EXCLUDED.interval_hours),
          refresh_status = 'active',
          pause_reason = NULL,
          updated_at = now();

    ELSE
      -- Clear any active promotion metadata cleanly when account promotion is paused/inactive
      UPDATE public.listings
      SET is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id
        AND (is_promoted = true OR active_promotion_id IS NOT NULL OR promotion_tier_step IS NOT NULL);

      UPDATE public.services
      SET is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id
        AND (is_promoted = true OR active_promotion_id IS NOT NULL OR promotion_tier_step IS NOT NULL);

      IF NOT v_has_active_sub AND v_seller.keep_showroom_active = false THEN
        UPDATE public.listing_refresh_schedules
        SET refresh_status = 'paused',
            pause_reason = 'promotion_inactive',
            updated_at = now()
        WHERE seller_id = p_seller_id AND refresh_status = 'active';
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
          SET quota_paused_at = coalesce(quota_paused_at, now()),
              quota_pause_reason = 'free_visibility_entitlement',
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND id IS DISTINCT FROM v_designated_listing
            AND (quota_paused_at IS NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        ),
        restored AS (
          UPDATE public.listings
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND id = v_designated_listing
            AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        )
        SELECT (SELECT count(*) FROM paused), (SELECT count(*) FROM restored)
        INTO v_listings_paused, v_listings_restored;

        WITH paused_s AS (
          UPDATE public.services
          SET quota_paused_at = coalesce(quota_paused_at, now()),
              quota_pause_reason = 'free_visibility_entitlement',
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND id IS DISTINCT FROM v_designated_service
            AND (quota_paused_at IS NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        ),
        restored_s AS (
          UPDATE public.services
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND id = v_designated_service
            AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        )
        SELECT (SELECT count(*) FROM paused_s), (SELECT count(*) FROM restored_s)
        INTO v_services_paused, v_services_restored;
      ELSE
        -- Protected / active subscription / pre-transition legacy continuity preservation
        IF v_has_active_sub AND v_seller.visibility_mode = 'free' AND v_seller.keep_showroom_active = false THEN
          UPDATE public.sellers
          SET visibility_mode = 'paid_active'
          WHERE id = p_seller_id;
          v_seller.visibility_mode := 'paid_active';
        END IF;

        v_prod_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_listings'), 1));
        v_svc_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_services'), 1));
        v_pause_reason := CASE WHEN v_seller.keep_showroom_active THEN 'plan_quota_exceeded' ELSE 'plan_quota_exceeded' END;

        WITH ranked AS (
          SELECT
            l.id,
            row_number() OVER (ORDER BY coalesce(l.published_at, l.created_at) ASC, l.id ASC) AS rn
          FROM public.listings l
          WHERE l.seller_id = p_seller_id AND l.status = 'published'
        ),
        to_pause AS (
          UPDATE public.listings l
          SET quota_paused_at = coalesce(l.quota_paused_at, now()),
              quota_pause_reason = v_pause_reason,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked r
          WHERE l.id = r.id
            AND r.rn > v_prod_quota
            AND l.quota_paused_at IS NULL
          RETURNING l.id
        ),
        to_restore AS (
          UPDATE public.listings l
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked r
          WHERE l.id = r.id
            AND r.rn <= v_prod_quota
            AND (
              l.quota_paused_at IS NOT NULL
              OR l.visibility_tier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END
              OR l.visibility_multiplier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
            )
          RETURNING l.id
        )
        SELECT (SELECT count(*) FROM to_pause), (SELECT count(*) FROM to_restore)
        INTO v_listings_paused, v_listings_restored;

        WITH ranked_s AS (
          SELECT
            sv.id,
            row_number() OVER (ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.id ASC) AS rn
          FROM public.services sv
          WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
        ),
        to_pause_s AS (
          UPDATE public.services sv
          SET quota_paused_at = coalesce(sv.quota_paused_at, now()),
              quota_pause_reason = v_pause_reason,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked_s r
          WHERE sv.id = r.id
            AND r.rn > v_svc_quota
            AND sv.quota_paused_at IS NULL
          RETURNING sv.id
        ),
        to_restore_s AS (
          UPDATE public.services sv
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked_s r
          WHERE sv.id = r.id
            AND r.rn <= v_svc_quota
            AND (
              sv.quota_paused_at IS NOT NULL
              OR sv.visibility_tier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END
              OR sv.visibility_multiplier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
            )
          RETURNING sv.id
        )
        SELECT (SELECT count(*) FROM to_pause_s), (SELECT count(*) FROM to_restore_s)
        INTO v_services_paused, v_services_restored;
      END IF;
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
    'account_promotion_active', v_has_active_account_promo,
    'free_single_mode', v_use_free_single,
    'designated_free_listing_id', v_designated_listing,
    'designated_free_service_id', v_designated_service,
    'listings_paused', v_listings_paused,
    'listings_restored', v_listings_restored,
    'services_paused', v_services_paused,
    'services_restored', v_services_restored
  );
END;
$function$

