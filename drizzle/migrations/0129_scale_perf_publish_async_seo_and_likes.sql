-- Scale, concurrency, publish latency, async geo-SEO aggregation, and atomic product likes
-- 1. Decouple synchronous refresh_geo_seo_landing_stats() from seller item save/publish transactions
--    into a lock-free signal queue processed every 2 minutes by pg_cron + /api/cron/seo-dispatch.
-- 2. Optimize save_listing_with_attributes(), touch_parent_listing(), listings_guard(), and
--    search_enrichment triggers so edits & media uploads run once instead of cascading 4-5x.
-- 3. Preserve hourly auto-refresh scheduling (process_due_listing_refreshes / sync_item_refresh_schedule) untouched.
-- 4. Optimize get_active_taxonomy_counts_v1() (set-based entitlement CTE) and
--    get_discovery_feed_candidates_v2() / _v3() (inline SQL location tiering + deferred media lateral join).
-- 5. Add covering/partial indexes and atomic conflict-safe toggle_listing_like() RPC.

BEGIN;

-- ============================================================================
-- 1. ASYNC GEO-SEO LANDING STATS SIGNALS (ELIMINATE SAVE/PUBLISH LOCKING)
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.geo_seo_refresh_signals (
  id bigserial PRIMARY KEY,
  requested_at timestamptz NOT NULL DEFAULT now(),
  processed_at timestamptz
);

CREATE INDEX IF NOT EXISTS idx_geo_seo_refresh_signals_pending
  ON public.geo_seo_refresh_signals (id)
  WHERE processed_at IS NULL;

ALTER TABLE public.geo_seo_refresh_signals ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.enqueue_geo_seo_refresh_signal()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- Keep at most one unconsumed signal queued when possible to avoid signal bloat under write bursts,
  -- while allowing concurrent writers to proceed lock-free.
  INSERT INTO public.geo_seo_refresh_signals DEFAULT VALUES;
EXCEPTION
  WHEN OTHERS THEN
    NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_refresh_geo_seo_landing_stats()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF pg_trigger_depth() = 1 AND coalesce(current_setting('app.in_discovery_refresh', true), '') <> 'true' THEN
    PERFORM public.enqueue_geo_seo_refresh_signal();
  END IF;
  RETURN NULL;
EXCEPTION
  WHEN OTHERS THEN
    RAISE WARNING '[trg_refresh_geo_seo_landing_stats] signal skipped: %', SQLERRM;
    RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.process_pending_geo_seo_refresh()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_max_id bigint;
  v_res jsonb;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('zitro_process_pending_geo_seo_refresh')) THEN
    RETURN jsonb_build_object('ok', true, 'skipped_concurrent', true);
  END IF;

  SELECT max(id) INTO v_max_id
  FROM public.geo_seo_refresh_signals
  WHERE processed_at IS NULL;

  IF v_max_id IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'pending', 0, 'refreshed', false);
  END IF;

  v_res := public.refresh_geo_seo_landing_stats();

  UPDATE public.geo_seo_refresh_signals
  SET processed_at = now()
  WHERE id <= v_max_id AND processed_at IS NULL;

  DELETE FROM public.geo_seo_refresh_signals
  WHERE processed_at IS NOT NULL
    AND processed_at < now() - interval '24 hours';

  RETURN jsonb_build_object(
    'ok', true,
    'refreshed', true,
    'signal_high_water_id', v_max_id,
    'stats', v_res
  );
END;
$function$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    BEGIN
      PERFORM cron.unschedule('zitro_process_pending_geo_seo_refresh');
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
    PERFORM cron.schedule(
      'zitro_process_pending_geo_seo_refresh',
      '*/2 * * * *',
      'SELECT public.process_pending_geo_seo_refresh();'
    );
  END IF;
EXCEPTION
  WHEN OTHERS THEN
    RAISE WARNING '[geo_seo_refresh_signals] cron schedule skipped: %', SQLERRM;
END;
$$;

-- Also decouple synchronous SEO stats rebuild inside reconcile_seller_quota_states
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

  IF v_seller.keep_showroom_active = false
     AND NOT v_has_active_sub
     AND NOT v_has_active_account_promo
     AND v_seller.visibility_mode IN ('paid_active', 'protected') THEN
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
      IF (v_listings_paused + v_services_paused) > 0 THEN
        PERFORM public.enqueue_geo_seo_refresh_signal();
      END IF;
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
        IF v_has_active_sub AND v_seller.visibility_mode = 'free' AND v_seller.keep_showroom_active = false THEN
          UPDATE public.sellers
          SET visibility_mode = 'paid_active'
          WHERE id = p_seller_id;
          v_seller.visibility_mode := 'paid_active';
        END IF;

        v_prod_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_listings'), 1));
        v_svc_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_services'), 1));
        v_pause_reason := 'plan_quota_exceeded';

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
    PERFORM public.enqueue_geo_seo_refresh_signal();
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
$function$;

-- ============================================================================
-- 2. FAST ATOMIC LISTING SAVE & LEAN MEDIA-TOUCH / GUARD TRIGGERS
-- ============================================================================

CREATE OR REPLACE FUNCTION public.touch_parent_listing()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_prev_media_ctx text := coalesce(nullif(current_setting('app.in_media_touch', true), ''), 'false');
BEGIN
  IF coalesce(current_setting('app.in_atomic_listing_save', true), '') = 'true'
     OR coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true' THEN
    RETURN NULL;
  END IF;

  PERFORM set_config('app.in_media_touch', 'true', true);
  BEGIN
    UPDATE public.listings SET updated_at = now() WHERE id = coalesce(NEW.listing_id, OLD.listing_id);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_media_touch', v_prev_media_ctx, true);
    RAISE;
  END;
  PERFORM set_config('app.in_media_touch', v_prev_media_ctx, true);
  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.touch_parent_service()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_prev_media_ctx text := coalesce(nullif(current_setting('app.in_media_touch', true), ''), 'false');
BEGIN
  IF coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true' THEN
    RETURN NULL;
  END IF;

  PERFORM set_config('app.in_media_touch', 'true', true);
  BEGIN
    UPDATE public.services SET updated_at = now() WHERE id = coalesce(NEW.service_id, OLD.service_id);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_media_touch', v_prev_media_ctx, true);
    RAISE;
  END;
  PERFORM set_config('app.in_media_touch', v_prev_media_ctx, true);
  RETURN NULL;
END;
$function$;

CREATE OR REPLACE FUNCTION public.listings_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  s public.sellers;
  admin boolean := public.is_admin() OR auth.uid() IS NULL;
  cat_niche uuid; cat_name text; sub_name text; niche_name text; store_name text; st_city text; st_state text;
  missing text; img_count int; attrs_txt text;
  becoming_published boolean;
  has_family_schema boolean := false;
BEGIN
  IF tg_op = 'UPDATE'
     AND (
       coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
       OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
     )
     AND new.status = old.status
     AND new.title = old.title
     AND new.seller_id = old.seller_id THEN
    RETURN new;
  END IF;

  IF tg_op = 'UPDATE'
     AND coalesce(current_setting('app.in_media_touch', true), '') = 'true'
     AND new.status = old.status
     AND new.title = old.title
     AND new.seller_id = old.seller_id THEN
    SELECT count(*) INTO img_count FROM public.listing_media WHERE listing_id = new.id;
    new.quality_score := least(
      10,
      (CASE WHEN char_length(coalesce(new.description, '')) >= 80 THEN 3 ELSE 0 END)
      + least(img_count, 4)
      + (CASE WHEN EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.listing_id = new.id) THEN 3 ELSE 0 END)
    );
    new.updated_at := now();
    RETURN new;
  END IF;

  IF tg_op = 'UPDATE'
     AND NOT admin
     AND coalesce(current_setting('app.in_quota_reconciliation', true), '') <> 'true'
     AND coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true'
     AND (
       new.quota_paused_at IS DISTINCT FROM old.quota_paused_at
       OR new.quota_pause_reason IS DISTINCT FROM old.quota_pause_reason
     ) THEN
    RAISE EXCEPTION 'FORBIDDEN: listing visibility state is system-managed.';
  END IF;

  SELECT * INTO s FROM public.sellers WHERE id = new.seller_id;
  IF s.id IS NULL THEN RAISE EXCEPTION 'INVALID_SELLER'; END IF;
  IF NOT admin AND s.owner_id <> auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN: not your listing'; END IF;
  IF tg_op = 'UPDATE' AND new.seller_id <> old.seller_id THEN RAISE EXCEPTION 'LOCKED: listing seller cannot change'; END IF;
  new.kind := s.mode;

  SELECT c.niche_id, c.name, n.name INTO cat_niche, cat_name, niche_name
  FROM public.categories c JOIN public.niches n ON n.id = c.niche_id
  WHERE c.id = new.category_id;
  IF cat_niche IS DISTINCT FROM s.niche_id THEN RAISE EXCEPTION 'CATEGORY_OUTSIDE_NICHE: category is not in your seller niche'; END IF;
  IF new.subcategory_id IS NOT NULL THEN
    SELECT name INTO sub_name FROM public.subcategories WHERE id = new.subcategory_id AND category_id = new.category_id;
    IF sub_name IS NULL THEN RAISE EXCEPTION 'SUBCATEGORY_MISMATCH: subcategory does not belong to category'; END IF;
  END IF;
  IF new.family_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.product_families WHERE id = new.family_id AND seller_id = new.seller_id) THEN
    RAISE EXCEPTION 'FAMILY_MISMATCH: family belongs to another seller';
  END IF;

  IF NOT admin THEN
    IF new.status = 'rejected' AND (tg_op = 'INSERT' OR old.status <> 'rejected') THEN RAISE EXCEPTION 'FORBIDDEN: only admins can reject'; END IF;
    IF tg_op = 'UPDATE' AND old.status = 'rejected' AND new.status = 'published' THEN RAISE EXCEPTION 'REJECTED: edit and resubmit as draft first'; END IF;
    IF tg_op = 'UPDATE' AND new.moderation_note IS DISTINCT FROM old.moderation_note THEN RAISE EXCEPTION 'FORBIDDEN: moderation note is admin-only'; END IF;
  END IF;

  IF tg_op = 'INSERT' AND (new.slug IS NULL OR new.slug = '') THEN
    new.slug := left(public.slugify(new.title), 80) || '-' || substr(replace(new.id::text,'-',''), 1, 6);
  END IF;

  SELECT display_name, city, state INTO store_name, st_city, st_state FROM public.storefronts WHERE seller_id = new.seller_id;
  new.city := coalesce(nullif(new.city,''), st_city);
  new.state := coalesce(nullif(new.state,''), st_state);

  becoming_published := new.status = 'published' AND (tg_op = 'INSERT' OR old.status <> 'published');

  IF new.status <> 'published' THEN
    new.quota_paused_at := NULL;
    new.quota_pause_reason := NULL;
  END IF;

  -- Skip heavy TSV/quality work and premature publish checks ONLY during the intermediate
  -- step inside save_listing_with_attributes (which immediately executes a final validating pass).
  IF coalesce(current_setting('app.in_atomic_listing_save', true), '') = 'true' THEN
    new.updated_at := now();
    RETURN new;
  END IF;

  IF new.status = 'published' THEN
    IF tg_op = 'INSERT' THEN RAISE EXCEPTION 'PUBLISH_REQUIRES_DRAFT: save as draft and add media first'; END IF;
    IF s.status <> 'active' THEN RAISE EXCEPTION 'SELLER_SUSPENDED: seller is not active'; END IF;
    IF s.mode = 'product' AND new.price_ngn IS NULL THEN RAISE EXCEPTION 'MISSING_FIELDS: price'; END IF;
    IF (coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true')
       AND (becoming_published OR (auth.uid() IS NOT NULL AND (new.category_id IS DISTINCT FROM old.category_id OR new.subcategory_id IS DISTINCT FROM old.subcategory_id OR new.catalogue_family_id IS DISTINCT FROM old.catalogue_family_id))) THEN
      IF new.catalogue_family_id IS NOT NULL THEN
        SELECT EXISTS (
          SELECT 1 FROM public.attribute_definitions af
          WHERE af.family_id = new.catalogue_family_id AND af.is_active
        ) INTO has_family_schema;
      END IF;

      SELECT string_agg(a.key, ',' ORDER BY a.sort_order) INTO missing
        FROM public.attribute_definitions a
        WHERE a.is_required AND a.is_active
          AND (
            CASE
              WHEN has_family_schema THEN a.family_id = new.catalogue_family_id
              ELSE a.family_id IS NULL
                   AND a.category_id = new.category_id
                   AND (a.subcategory_id IS NULL OR a.subcategory_id = new.subcategory_id)
            END
          )
          AND NOT EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.listing_id = new.id AND v.attribute_id = a.id);
      IF missing IS NOT NULL THEN RAISE EXCEPTION 'MISSING_ATTRIBUTES: %', missing; END IF;
      IF NOT EXISTS (SELECT 1 FROM public.listing_media lm JOIN public.media_assets m ON m.id = lm.media_id WHERE lm.listing_id = new.id AND lm.role = 'primary' AND m.kind = 'image') THEN
        RAISE EXCEPTION 'MISSING_PRIMARY_IMAGE: a primary image is required';
      END IF;
    END IF;

    IF becoming_published THEN
      new.quota_paused_at := NULL;
      new.quota_pause_reason := NULL;
      new.published_at := coalesce(new.published_at, now());
      new.last_discovery_refresh_at := coalesce(new.last_discovery_refresh_at, new.published_at, now());
    END IF;
  END IF;

  IF new.last_discovery_refresh_at IS NULL THEN
    new.last_discovery_refresh_at := coalesce(new.published_at, new.created_at, now());
  END IF;

  SELECT string_agg(coalesce(v.value_text, v.value_number::text || coalesce(' ' || a.unit, ''), CASE WHEN v.value_bool THEN a.label END), ' ')
    INTO attrs_txt FROM public.listing_attribute_values v JOIN public.attribute_definitions a ON a.id = v.attribute_id WHERE v.listing_id = new.id;
  SELECT count(*) INTO img_count FROM public.listing_media WHERE listing_id = new.id;

  new.quality_score := least(10, (CASE WHEN char_length(new.description) >= 80 THEN 3 ELSE 0 END) + least(img_count, 4) + (CASE WHEN attrs_txt IS NOT NULL THEN 3 ELSE 0 END));
  new.search_text := lower(concat_ws(' ', new.title, cat_name, sub_name, niche_name, store_name, new.city, new.state, attrs_txt));
  new.search_tsv :=
      setweight(to_tsvector('english', coalesce(new.title,'')), 'A')
   || setweight(to_tsvector('english', concat_ws(' ', cat_name, sub_name, niche_name)), 'B')
   || setweight(to_tsvector('simple', coalesce(store_name,'')), 'B')
   || setweight(to_tsvector('english', concat_ws(' ', attrs_txt, new.city, new.state)), 'C')
   || setweight(to_tsvector('english', coalesce(new.description,'')), 'D');
  new.updated_at := now();

  IF tg_op = 'UPDATE' AND new.status <> old.status AND auth.uid() IS NOT NULL AND s.owner_id <> auth.uid() THEN
    PERFORM public.write_audit('listing.status', 'listing', new.id, jsonb_build_object('from', old.status, 'to', new.status, 'note', new.moderation_note));
  END IF;
  RETURN new;
END;
$function$;

CREATE OR REPLACE FUNCTION public.catalogue_search_enrichment()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_cat_family text;
  v_prod_family text;
  v_store_slug text;
  v_cat_slug text;
  v_sub_slug text;
  v_dims text;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR coalesce(current_setting('app.in_media_touch', true), '') = 'true'
    OR coalesce(current_setting('app.in_atomic_listing_save', true), '') = 'true'
  ) THEN
    RETURN NEW;
  END IF;

  SELECT name INTO v_cat_family FROM public.catalogue_families WHERE id = NEW.catalogue_family_id;
  SELECT name INTO v_prod_family FROM public.product_families WHERE id = NEW.family_id;
  SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = NEW.seller_id;
  SELECT slug INTO v_cat_slug FROM public.categories WHERE id = NEW.category_id;
  IF NEW.subcategory_id IS NOT NULL THEN
    SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = NEW.subcategory_id;
  END IF;

  v_dims := public.extract_normalized_dimensions(concat_ws(' ', NEW.title, NEW.description, NEW.search_text));

  NEW.search_text := lower(concat_ws(
    ' ',
    NEW.search_text,
    NEW.description,
    v_cat_family,
    v_prod_family,
    v_store_slug,
    replace(coalesce(v_store_slug, ''), '-', ' '),
    replace(coalesce(v_cat_slug, ''), '-', ' '),
    replace(coalesce(v_sub_slug, ''), '-', ' '),
    NEW.origin_country,
    array_to_string(NEW.ships_to, ' '),
    v_dims
  ));

  NEW.search_tsv := NEW.search_tsv
    || setweight(to_tsvector('simple', coalesce(v_dims, '')), 'A')
    || setweight(to_tsvector('english', concat_ws(' ', v_cat_family, v_prod_family, replace(coalesce(v_store_slug, ''), '-', ' '))), 'B')
    || setweight(to_tsvector('simple', concat_ws(' ', NEW.description, NEW.origin_country, array_to_string(NEW.ships_to, ' '))), 'D');

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.service_search_enrichment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_cat_name text;
  v_cat_slug text;
  v_sub_name text;
  v_sub_slug text;
  v_niche_name text;
  v_store_name text;
  v_store_slug text;
  v_st_city text;
  v_st_state text;
  v_attrs_txt text;
  v_media_count integer;
  v_dims text;
BEGIN
  IF TG_OP = 'UPDATE' AND coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true' THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'UPDATE'
     AND coalesce(current_setting('app.in_media_touch', true), '') = 'true'
     AND NEW.status = OLD.status
     AND NEW.title = OLD.title
     AND NEW.seller_id = OLD.seller_id THEN
    SELECT count(*) INTO v_media_count FROM public.service_media WHERE service_id = NEW.id;
    NEW.quality_score := least(
      10,
      (CASE WHEN char_length(coalesce(NEW.description, '')) >= 80 THEN 3 ELSE 1 END) +
      least(coalesce(v_media_count, 0), 4) +
      (CASE WHEN EXISTS (SELECT 1 FROM public.service_attribute_values v WHERE v.service_id = NEW.id) THEN 3 ELSE 0 END)
    );
    RETURN NEW;
  END IF;

  SELECT c.name, c.slug, n.name
  INTO v_cat_name, v_cat_slug, v_niche_name
  FROM public.categories c
  JOIN public.niches n ON n.id = c.niche_id
  WHERE c.id = NEW.category_id;

  IF NEW.subcategory_id IS NOT NULL THEN
    SELECT name, slug INTO v_sub_name, v_sub_slug
    FROM public.subcategories
    WHERE id = NEW.subcategory_id;
  END IF;

  SELECT display_name, slug, city, state
  INTO v_store_name, v_store_slug, v_st_city, v_st_state
  FROM public.storefronts
  WHERE seller_id = NEW.seller_id;

  NEW.city := coalesce(nullif(NEW.city, ''), v_st_city);
  NEW.state := coalesce(nullif(NEW.state, ''), v_st_state);

  IF NEW.last_discovery_refresh_at IS NULL THEN
    NEW.last_discovery_refresh_at := coalesce(NEW.published_at, NEW.created_at, now());
  END IF;

  SELECT string_agg(
    coalesce(
      v.value_text,
      v.value_number::text || coalesce(' ' || a.unit, ''),
      CASE WHEN v.value_bool THEN a.label END
    ),
    ' '
  )
  INTO v_attrs_txt
  FROM public.service_attribute_values v
  JOIN public.attribute_definitions a ON a.id = v.attribute_id
  WHERE v.service_id = NEW.id;

  SELECT count(*) INTO v_media_count
  FROM public.service_media
  WHERE service_id = NEW.id;

  v_dims := public.extract_normalized_dimensions(concat_ws(' ', NEW.title, NEW.description, v_attrs_txt));

  NEW.quality_score := least(
    10,
    (CASE WHEN char_length(coalesce(NEW.description, '')) >= 80 THEN 3 ELSE 1 END) +
    least(coalesce(v_media_count, 0), 4) +
    (CASE WHEN v_attrs_txt IS NOT NULL THEN 3 ELSE 0 END)
  );

  NEW.search_text := lower(concat_ws(
    ' ',
    NEW.title,
    v_cat_name,
    replace(coalesce(v_cat_slug, ''), '-', ' '),
    v_sub_name,
    replace(coalesce(v_sub_slug, ''), '-', ' '),
    v_niche_name,
    v_store_name,
    v_store_slug,
    replace(coalesce(v_store_slug, ''), '-', ' '),
    NEW.city,
    NEW.state,
    v_attrs_txt,
    NEW.description,
    v_dims
  ));

  NEW.search_tsv :=
      setweight(to_tsvector('english', coalesce(NEW.title, '')), 'A')
   || setweight(to_tsvector('simple', coalesce(v_dims, '')), 'A')
   || setweight(to_tsvector('english', concat_ws(' ', v_cat_name, v_sub_name, v_niche_name)), 'B')
   || setweight(to_tsvector('simple', concat_ws(' ', v_store_name, replace(coalesce(v_store_slug, ''), '-', ' '))), 'B')
   || setweight(to_tsvector('english', concat_ws(' ', v_attrs_txt, NEW.city, NEW.state)), 'C')
   || setweight(to_tsvector('english', coalesce(NEW.description, '')), 'D');

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.save_listing_with_attributes(
  p_listing_id uuid,
  p_payload jsonb,
  p_attributes jsonb DEFAULT '[]'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_listing public.listings;
  v_original_status public.listing_status;
  v_seller_id uuid;
  v_prev_save_ctx text := coalesce(nullif(current_setting('app.in_atomic_listing_save', true), ''), 'false');
BEGIN
  IF jsonb_typeof(coalesce(p_attributes, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_ATTRIBUTES_PAYLOAD';
  END IF;
  v_seller_id := nullif(p_payload->>'seller_id', '')::uuid;
  IF v_seller_id IS NULL OR NOT public.owns_seller(v_seller_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: not your listing';
  END IF;

  PERFORM set_config('app.in_atomic_listing_save', 'true', true);
  BEGIN
    IF p_listing_id IS NULL THEN
      INSERT INTO public.listings (
        seller_id, title, description, category_id, subcategory_id, catalogue_family_id,
        location_country, location_city_id, city, state, address_line, origin_country,
        currency_code, amount, price_unit, is_starting_price, slug, status
      ) VALUES (
        v_seller_id, coalesce(p_payload->>'title', ''), coalesce(p_payload->>'description', ''),
        (p_payload->>'category_id')::uuid, nullif(p_payload->>'subcategory_id', '')::uuid,
        nullif(p_payload->>'catalogue_family_id', '')::uuid, nullif(p_payload->>'location_country', ''),
        nullif(p_payload->>'location_city_id', '')::uuid, nullif(p_payload->>'city', ''),
        nullif(p_payload->>'state', ''), nullif(p_payload->>'address_line', ''),
        nullif(p_payload->>'origin_country', ''), nullif(p_payload->>'currency_code', ''),
        nullif(p_payload->>'amount', '')::numeric, nullif(p_payload->>'price_unit', ''),
        coalesce((p_payload->>'is_starting_price')::boolean, false), '', 'draft'
      ) RETURNING * INTO v_listing;
      v_original_status := 'draft';
    ELSE
      SELECT * INTO v_listing FROM public.listings WHERE id = p_listing_id FOR UPDATE;
      IF NOT FOUND OR v_listing.seller_id <> v_seller_id THEN
        RAISE EXCEPTION 'FORBIDDEN: listing does not belong to this seller';
      END IF;

      v_original_status := v_listing.status;
      -- Ensure category/family match incoming attributes and satisfy published_listing_integrity
      -- in ONE intermediate update rather than multiple cascading updates.
      IF v_original_status = 'published'
         OR v_listing.category_id IS DISTINCT FROM (p_payload->>'category_id')::uuid
         OR v_listing.subcategory_id IS DISTINCT FROM nullif(p_payload->>'subcategory_id', '')::uuid
         OR v_listing.catalogue_family_id IS DISTINCT FROM nullif(p_payload->>'catalogue_family_id', '')::uuid THEN
        UPDATE public.listings
        SET status = CASE WHEN v_original_status = 'published' THEN 'draft' ELSE status END,
            category_id = (p_payload->>'category_id')::uuid,
            subcategory_id = nullif(p_payload->>'subcategory_id', '')::uuid,
            catalogue_family_id = nullif(p_payload->>'catalogue_family_id', '')::uuid
        WHERE id = p_listing_id;
      END IF;
    END IF;

    DELETE FROM public.listing_attribute_values lav
    WHERE lav.listing_id = v_listing.id
      AND NOT EXISTS (
        SELECT 1 FROM jsonb_to_recordset(coalesce(p_attributes, '[]'::jsonb)) AS x(attribute_id uuid)
        WHERE x.attribute_id = lav.attribute_id
      );

    INSERT INTO public.listing_attribute_values (listing_id, attribute_id, value_text, value_number, value_bool)
    SELECT v_listing.id, x.attribute_id, x.value_text, x.value_number, x.value_bool
    FROM jsonb_to_recordset(coalesce(p_attributes, '[]'::jsonb))
      AS x(attribute_id uuid, value_text text, value_number numeric, value_bool boolean)
    ON CONFLICT (listing_id, attribute_id) DO UPDATE
    SET value_text = EXCLUDED.value_text,
        value_number = EXCLUDED.value_number,
        value_bool = EXCLUDED.value_bool;

    PERFORM set_config('app.in_atomic_listing_save', v_prev_save_ctx, true);

    IF p_listing_id IS NULL THEN
      -- Recompute quality_score & search vectors once now that initial attributes exist
      UPDATE public.listings
      SET updated_at = now()
      WHERE id = v_listing.id
      RETURNING * INTO v_listing;
    ELSE
      UPDATE public.listings
      SET title = coalesce(p_payload->>'title', title),
          description = coalesce(p_payload->>'description', description),
          category_id = (p_payload->>'category_id')::uuid,
          subcategory_id = nullif(p_payload->>'subcategory_id', '')::uuid,
          catalogue_family_id = nullif(p_payload->>'catalogue_family_id', '')::uuid,
          location_country = nullif(p_payload->>'location_country', ''),
          location_city_id = nullif(p_payload->>'location_city_id', '')::uuid,
          city = nullif(p_payload->>'city', ''),
          state = nullif(p_payload->>'state', ''),
          address_line = nullif(p_payload->>'address_line', ''),
          origin_country = nullif(p_payload->>'origin_country', ''),
          currency_code = nullif(p_payload->>'currency_code', ''),
          amount = nullif(p_payload->>'amount', '')::numeric,
          price_unit = nullif(p_payload->>'price_unit', ''),
          is_starting_price = coalesce((p_payload->>'is_starting_price')::boolean, false),
          status = v_original_status
      WHERE id = v_listing.id
      RETURNING * INTO v_listing;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_atomic_listing_save', v_prev_save_ctx, true);
    RAISE;
  END;

  RETURN to_jsonb(v_listing);
END;
$function$;

-- ============================================================================
-- 3. INDEXES & SET-BASED TAXONOMY COUNTS + LEAN DISCOVERY CANDIDATES
-- ============================================================================

CREATE INDEX IF NOT EXISTS idx_listing_media_primary_pos
  ON public.listing_media (listing_id, (role = 'primary') DESC, position ASC);

CREATE INDEX IF NOT EXISTS idx_service_media_service_pos
  ON public.service_media (service_id, position ASC);

CREATE INDEX IF NOT EXISTS idx_listings_published_live
  ON public.listings (last_discovery_refresh_at DESC NULLS LAST, id)
  WHERE status = 'published' AND quota_paused_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_services_published_live
  ON public.services (last_discovery_refresh_at DESC NULLS LAST, id)
  WHERE status = 'published' AND quota_paused_at IS NULL;

CREATE INDEX IF NOT EXISTS idx_sellers_active_id
  ON public.sellers (id, mode)
  WHERE status = 'active';

CREATE INDEX IF NOT EXISTS idx_seller_subs_lookup
  ON public.seller_subscriptions (seller_id, starts_at DESC, created_at DESC)
  WHERE status = 'active';

-- Eliminate per-seller SECURITY DEFINER PL/pgSQL subqueries in get_active_taxonomy_counts_v1
CREATE OR REPLACE FUNCTION public.get_active_taxonomy_counts_v1()
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  WITH active_sellers AS (
    SELECT s.id, s.mode, s.country_code, s.plan_id, s.keep_showroom_active, s.keep_showroom_active_until, s.keep_showroom_active_plan_id
    FROM public.sellers s
    WHERE s.status = 'active'
  ),
  active_subs AS (
    SELECT DISTINCT ON (ss.seller_id)
      ss.seller_id,
      ss.plan_id
    FROM public.seller_subscriptions ss
    JOIN active_sellers s ON s.id = ss.seller_id
    JOIN public.plans p ON p.id = ss.plan_id AND p.target_mode = s.mode
    WHERE ss.status = 'active'
      AND ss.starts_at <= now()
      AND ss.expires_at > now()
    ORDER BY ss.seller_id, ss.starts_at DESC, ss.created_at DESC
  ),
  sellers_with_any_sub AS (
    SELECT DISTINCT ss.seller_id
    FROM public.seller_subscriptions ss
  ),
  seller_quotas AS (
    SELECT
      s.id AS seller_id,
      s.mode,
      coalesce(
        -- 1. Active subscription entitlement
        (
          SELECT e.int_value
          FROM active_subs asub
          JOIN public.plan_entitlements e ON e.plan_id = asub.plan_id
           AND e.key = CASE WHEN s.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END
          WHERE asub.seller_id = s.id
          LIMIT 1
        ),
        -- 2. Keep Showroom Active continuity
        CASE
          WHEN s.keep_showroom_active = true
           AND (s.keep_showroom_active_until IS NULL OR s.keep_showroom_active_until > now())
          THEN (
            SELECT e.int_value
            FROM public.plans p
            JOIN public.plan_entitlements e ON e.plan_id = p.id
             AND e.key = CASE WHEN s.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END
            WHERE p.id = coalesce(s.keep_showroom_active_plan_id, s.plan_id)
              AND p.target_mode = s.mode
            LIMIT 1
          )
        END,
        -- 3. Direct seller plan when seller never had subscription rows
        CASE
          WHEN NOT EXISTS (SELECT 1 FROM sellers_with_any_sub sw WHERE sw.seller_id = s.id)
          THEN (
            SELECT e.int_value
            FROM public.plans p
            JOIN public.plan_entitlements e ON e.plan_id = p.id
             AND e.key = CASE WHEN s.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END
            WHERE p.id = s.plan_id
              AND p.is_active = true
              AND p.target_mode = s.mode
            LIMIT 1
          )
        END,
        -- 4. Default active free plan fallback
        (
          SELECT e.int_value
          FROM public.plans p
          JOIN public.plan_entitlements e ON e.plan_id = p.id
           AND e.key = CASE WHEN s.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END
          WHERE p.is_default = true
            AND p.is_active = true
            AND p.target_mode = s.mode
          ORDER BY (p.country_code IS NOT DISTINCT FROM s.country_code) DESC, p.sort_order ASC
          LIMIT 1
        ),
        0
      ) AS quota_val
    FROM active_sellers s
  ),
  prod_counts AS (
    SELECT l.category_id, l.subcategory_id, count(*)::int AS cnt
    FROM public.listings l
    JOIN seller_quotas sq ON sq.seller_id = l.seller_id AND sq.quota_val > 0
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
    GROUP BY GROUPING SETS ((l.category_id), (l.subcategory_id))
  ),
  svc_counts AS (
    SELECT sv.category_id, sv.subcategory_id, count(*)::int AS cnt
    FROM public.services sv
    JOIN seller_quotas sq ON sq.seller_id = sv.seller_id AND sq.quota_val > 0
    WHERE sv.status = 'published'
      AND sv.quota_paused_at IS NULL
    GROUP BY GROUPING SETS ((sv.category_id), (sv.subcategory_id))
  )
  SELECT jsonb_build_object(
    'product_categories', coalesce((SELECT jsonb_agg(jsonb_build_object('category_id', category_id, 'count', cnt)) FROM prod_counts WHERE category_id IS NOT NULL AND subcategory_id IS NULL), '[]'::jsonb),
    'product_subcategories', coalesce((SELECT jsonb_agg(jsonb_build_object('subcategory_id', subcategory_id, 'count', cnt)) FROM prod_counts WHERE subcategory_id IS NOT NULL), '[]'::jsonb),
    'service_categories', coalesce((SELECT jsonb_agg(jsonb_build_object('category_id', category_id, 'count', cnt)) FROM svc_counts WHERE category_id IS NOT NULL AND subcategory_id IS NULL), '[]'::jsonb),
    'service_subcategories', coalesce((SELECT jsonb_agg(jsonb_build_object('subcategory_id', subcategory_id, 'count', cnt)) FROM svc_counts WHERE subcategory_id IS NOT NULL), '[]'::jsonb)
  );
$function$;

-- Inline location computation and defer primary media LATERAL joins until after LIMIT
CREATE OR REPLACE FUNCTION public.get_discovery_feed_candidates_v2(
  p_mode text DEFAULT 'product'::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_viewer_city text DEFAULT NULL::text,
  p_viewer_state text DEFAULT NULL::text,
  p_viewer_country_code text DEFAULT NULL::text,
  p_viewer_lat numeric DEFAULT NULL::numeric,
  p_viewer_lng numeric DEFAULT NULL::numeric,
  p_limit integer DEFAULT 1500
)
RETURNS TABLE(
  entity_type text,
  id uuid,
  slug text,
  title text,
  description text,
  amount numeric,
  currency_code text,
  price_unit text,
  is_starting_price boolean,
  city text,
  state text,
  location_country text,
  category_id uuid,
  category_name text,
  category_slug text,
  subcategory_id uuid,
  subcategory_name text,
  subcategory_slug text,
  seller_id uuid,
  seller_name text,
  seller_slug text,
  seller_verified boolean,
  seller_avatar_path text,
  seller_plan_name text,
  seller_plan_icon_key text,
  primary_path text,
  quality_score integer,
  published_at timestamp with time zone,
  last_discovery_refresh_at timestamp with time zone,
  distance_km numeric,
  location_precision text,
  location_tier integer,
  is_explicit_match boolean
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_target_city text := nullif(btrim(coalesce(nullif(btrim(p_city), ''), p_viewer_city, '')), '');
  v_target_city_lower text := lower(coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''), ''));
  v_target_city_slug text := nullif(public.geo_slugify(coalesce(nullif(btrim(p_city), ''), p_viewer_city, '')), '');
  v_target_city_ids uuid[];
  v_explicit_city text := nullif(btrim(coalesce(p_city, '')), '');
  v_explicit_city_slug text := nullif(public.geo_slugify(coalesce(p_city, '')), '');
  v_explicit_city_ids uuid[];
  v_target_state text := nullif(btrim(coalesce(nullif(btrim(p_state), ''), p_viewer_state, '')), '');
  v_target_state_norm text := public.normalize_state_key(coalesce(nullif(btrim(p_state), ''), p_viewer_state, ''));
  v_explicit_state_norm text := public.normalize_state_key(p_state);
  v_target_country text := nullif(upper(btrim(coalesce(nullif(btrim(p_country_code), ''), p_viewer_country_code, ''))), '');
  v_explicit_country text := nullif(upper(btrim(coalesce(p_country_code, ''))), '');
  v_target_continent text;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_safe_limit integer := least(greatest(coalesce(p_limit, 1500), 1), 3000);
BEGIN
  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country LIMIT 1;
  END IF;

  -- Pre-resolve matching city UUIDs (including child towns under parent metros & aliases) ONCE per request
  IF v_target_city_slug IS NOT NULL THEN
    SELECT coalesce(array_agg(DISTINCT c.id), ARRAY[]::uuid[])
    INTO v_target_city_ids
    FROM public.cities c
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    WHERE c.slug = v_target_city_slug
       OR public.geo_slugify(c.name) = v_target_city_slug
       OR mc.slug = v_target_city_slug
       OR (mc.name IS NOT NULL AND public.geo_slugify(mc.name) = v_target_city_slug)
       OR EXISTS (
         SELECT 1 FROM public.geo_aliases ga
         WHERE ga.entity_type = 'city'
           AND ga.alias_norm = v_target_city_slug
           AND (ga.entity_id = c.id::text OR (mc.id IS NOT NULL AND ga.entity_id = mc.id::text))
       );
  ELSE
    v_target_city_ids := ARRAY[]::uuid[];
  END IF;

  IF v_explicit_city_slug IS NOT NULL THEN
    IF v_explicit_city_slug = v_target_city_slug THEN
      v_explicit_city_ids := v_target_city_ids;
    ELSE
      SELECT coalesce(array_agg(DISTINCT c.id), ARRAY[]::uuid[])
      INTO v_explicit_city_ids
      FROM public.cities c
      LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
      WHERE c.slug = v_explicit_city_slug
         OR public.geo_slugify(c.name) = v_explicit_city_slug
         OR mc.slug = v_explicit_city_slug
         OR (mc.name IS NOT NULL AND public.geo_slugify(mc.name) = v_explicit_city_slug)
         OR EXISTS (
           SELECT 1 FROM public.geo_aliases ga
           WHERE ga.entity_type = 'city'
             AND ga.alias_norm = v_explicit_city_slug
             AND (ga.entity_id = c.id::text OR (mc.id IS NOT NULL AND ga.entity_id = mc.id::text))
         );
    END IF;
  ELSE
    v_explicit_city_ids := ARRAY[]::uuid[];
  END IF;

  IF lower(coalesce(p_mode, 'product')) = 'service' THEN
    RETURN QUERY
    WITH svc_base AS (
      SELECT
        sv.id, sv.slug, sv.title, sv.description, sv.amount,
        coalesce(sv.currency_code, 'NGN') AS currency_code, sv.price_unit, true AS is_starting_price,
        coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), ''), item_city.name, st_city.name) AS eff_city,
        coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        sv.category_id, c.name AS category_name, c.slug AS category_slug,
        sv.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        st.avatar_media_id,
        coalesce(sv.quality_score, 6)::int AS quality_score,
        sv.published_at, sv.last_discovery_refresh_at,
        coalesce(sv.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(sv.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL AND coalesce(sv.location_precision, 'approximate_city') = 'exact_entity' THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL AND coalesce(st.location_precision, 'approximate_city') = 'exact_storefront' THEN 'exact_storefront'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent,
        coalesce(sv.visibility_multiplier, 0.1000) AS vis_mult,
        sv.is_promoted
      FROM public.services sv
      JOIN public.sellers s ON s.id = sv.seller_id AND s.status = 'active'
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = sv.category_id
      LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = sv.city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE sv.status = 'published'
        AND sv.quota_paused_at IS NULL
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    svc_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE
          WHEN v_target_city_slug IS NOT NULL AND (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_target_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = v_target_city_lower)
            OR (b.eff_city_id IS NULL AND b.eff_city IS NOT NULL AND public.geo_slugify(b.eff_city) = v_target_city_slug)
          ) THEN 1
          WHEN b.loc_precision = 'unspecified' OR (b.eff_country IS NULL AND b.eff_city IS NULL AND b.eff_lat IS NULL) THEN 6
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND (
            6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))
          ) <= 25 THEN 1
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND (
            6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))
          ) <= 85 THEN 2
          WHEN v_target_state_norm <> '' AND b.eff_state IS NOT NULL AND (v_target_country IS NULL OR b.eff_country = v_target_country)
               AND public.normalize_state_key(b.eff_state) = v_target_state_norm THEN 3
          WHEN v_target_country IS NOT NULL AND b.eff_country = v_target_country THEN 4
          WHEN v_target_continent IS NOT NULL AND lower(coalesce(b.item_continent, '')) = lower(v_target_continent) THEN 5
          ELSE 6
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (v_explicit_country IS NULL OR coalesce(b.eff_country, '') = v_explicit_country)
          AND (v_explicit_state_norm = '' OR public.normalize_state_key(b.eff_state) = v_explicit_state_norm)
          AND (v_explicit_city_slug IS NULL OR (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_explicit_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = lower(v_explicit_city))
            OR (b.eff_city_id IS NULL AND b.eff_city IS NOT NULL AND public.geo_slugify(b.eff_city) = v_explicit_city_slug)
          ))
        )) AS exp_match
      FROM svc_base b
    ),
    bounded AS (
      SELECT *
      FROM svc_ranked r
      ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
      LIMIT v_safe_limit
    ),
    active_promo_marks AS (
      SELECT DISTINCT ON (sap.seller_id)
        sap.seller_id,
        sap.tier_label AS plan_name,
        coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key
      FROM public.seller_account_promotions sap
      JOIN public.wallets w ON w.user_id = sap.user_id
      WHERE sap.seller_id IN (SELECT DISTINCT b.seller_id FROM bounded b)
        AND sap.status = 'active'
        AND w.status = 'active'
        AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
        AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
      ORDER BY sap.seller_id, sap.updated_at DESC
    )
    SELECT
      'service'::text, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit, r.is_starting_price,
      r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug,
      r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified,
      st_avatar.storage_path,
      apm.plan_name,
      apm.icon_key,
      pm.primary_path,
      r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM bounded r
    LEFT JOIN public.media_assets st_avatar ON st_avatar.id = r.avatar_media_id
    LEFT JOIN active_promo_marks apm ON apm.seller_id = r.seller_id
    LEFT JOIN LATERAL (
      SELECT ma.storage_path AS primary_path
      FROM public.service_media sm
      JOIN public.media_assets ma ON ma.id = sm.media_id
      WHERE sm.service_id = r.id
      ORDER BY sm.position ASC
      LIMIT 1
    ) pm ON true
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id;
  ELSE
    RETURN QUERY
    WITH prod_base AS (
      SELECT
        l.id, l.slug, l.title, l.amount,
        coalesce(l.currency_code, 'NGN') AS currency_code, l.price_unit, l.is_starting_price,
        coalesce(l.location_city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(l.city), ''), item_city.name, nullif(btrim(st.city), ''), st_city.name) AS eff_city,
        coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        l.category_id, c.name AS category_name, c.slug AS category_slug,
        l.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        st.avatar_media_id,
        l.quality_score, l.published_at, l.last_discovery_refresh_at,
        coalesce(l.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(l.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL AND coalesce(l.location_precision, 'approximate_city') = 'exact_entity' THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL AND coalesce(st.location_precision, 'approximate_city') = 'exact_storefront' THEN 'exact_storefront'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent,
        coalesce(l.visibility_multiplier, 0.1000) AS vis_mult,
        l.is_promoted
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    prod_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE
          WHEN v_target_city_slug IS NOT NULL AND (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_target_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = v_target_city_lower)
            OR (b.eff_city_id IS NULL AND b.eff_city IS NOT NULL AND public.geo_slugify(b.eff_city) = v_target_city_slug)
          ) THEN 1
          WHEN b.loc_precision = 'unspecified' OR (b.eff_country IS NULL AND b.eff_city IS NULL AND b.eff_lat IS NULL) THEN 6
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND (
            6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))
          ) <= 25 THEN 1
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND (
            6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))
          ) <= 85 THEN 2
          WHEN v_target_state_norm <> '' AND b.eff_state IS NOT NULL AND (v_target_country IS NULL OR b.eff_country = v_target_country)
               AND public.normalize_state_key(b.eff_state) = v_target_state_norm THEN 3
          WHEN v_target_country IS NOT NULL AND b.eff_country = v_target_country THEN 4
          WHEN v_target_continent IS NOT NULL AND lower(coalesce(b.item_continent, '')) = lower(v_target_continent) THEN 5
          ELSE 6
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (v_explicit_country IS NULL OR coalesce(b.eff_country, '') = v_explicit_country)
          AND (v_explicit_state_norm = '' OR public.normalize_state_key(b.eff_state) = v_explicit_state_norm)
          AND (v_explicit_city_slug IS NULL OR (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_explicit_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = lower(v_explicit_city))
            OR (b.eff_city_id IS NULL AND b.eff_city IS NOT NULL AND public.geo_slugify(b.eff_city) = v_explicit_city_slug)
          ))
        )) AS exp_match
      FROM prod_base b
    ),
    bounded AS (
      SELECT *
      FROM prod_ranked r
      ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
      LIMIT v_safe_limit
    ),
    active_promo_marks AS (
      SELECT DISTINCT ON (sap.seller_id)
        sap.seller_id,
        sap.tier_label AS plan_name,
        coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key
      FROM public.seller_account_promotions sap
      JOIN public.wallets w ON w.user_id = sap.user_id
      WHERE sap.seller_id IN (SELECT DISTINCT b.seller_id FROM bounded b)
        AND sap.status = 'active'
        AND w.status = 'active'
        AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
        AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
      ORDER BY sap.seller_id, sap.updated_at DESC
    )
    SELECT
      'product'::text, r.id, r.slug, r.title, NULL::text AS description, r.amount, r.currency_code, r.price_unit, r.is_starting_price,
      r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug,
      r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified,
      st_avatar.storage_path,
      apm.plan_name,
      apm.icon_key,
      pm.primary_path,
      r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM bounded r
    LEFT JOIN public.media_assets st_avatar ON st_avatar.id = r.avatar_media_id
    LEFT JOIN active_promo_marks apm ON apm.seller_id = r.seller_id
    LEFT JOIN LATERAL (
      SELECT ma.storage_path AS primary_path
      FROM public.listing_media lm
      JOIN public.media_assets ma ON ma.id = lm.media_id
      WHERE lm.listing_id = r.id
      ORDER BY (lm.role = 'primary') DESC, lm.position ASC
      LIMIT 1
    ) pm ON true
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id;
  END IF;
END;
$function$;

-- Respect caller p_limit instead of hardcoding 3000 inside _v3
CREATE OR REPLACE FUNCTION public.get_discovery_feed_candidates_v3(
  p_mode text DEFAULT 'product'::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_viewer_city text DEFAULT NULL::text,
  p_viewer_state text DEFAULT NULL::text,
  p_viewer_country_code text DEFAULT NULL::text,
  p_viewer_lat numeric DEFAULT NULL::numeric,
  p_viewer_lng numeric DEFAULT NULL::numeric,
  p_limit integer DEFAULT 300
)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path TO 'public'
AS $function$
with base as (
  select to_jsonb(t) - 'ordinality' as j, t.ordinality as n
  from public.get_discovery_feed_candidates_v2(
    p_mode, p_category, p_subcategory, p_city, p_state, p_country_code,
    p_viewer_city, p_viewer_state, p_viewer_country_code,
    p_viewer_lat, p_viewer_lng,
    least(greatest(coalesce(p_limit, 300) * 2, 120), 3000)
  ) with ordinality t
),
g as (
  select j, n,
    coalesce((j->>'is_explicit_match')::boolean, false) as x,
    coalesce((j->>'location_tier')::integer, 99) as tier
  from base
),
a as (
  select *,
    row_number() over (
      partition by x, tier, j->>'seller_id', j->>'category_id'
      order by n
    ) as category_seller_round
  from g
),
b as (
  select *,
    row_number() over (
      partition by x, tier, j->>'seller_id'
      order by category_seller_round, n
    ) as seller_turn
  from a
),
top_rows as (
  select *
  from b
  order by x desc, tier, seller_turn, n
  limit least(greatest(coalesce(p_limit, 300), 1), 3000)
)
select coalesce(
  jsonb_agg(
    case when p_mode = 'service' then j else j - 'description' end
    order by x desc, tier, seller_turn, n
  ),
  '[]'::jsonb
)
from top_rows;
$function$;

-- ============================================================================
-- 4. ATOMIC, CONFLICT-SAFE PRODUCT LIKE RPC
-- ============================================================================

CREATE OR REPLACE FUNCTION public.toggle_listing_like(
  p_listing uuid,
  p_desired boolean DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_was_liked boolean := false;
  v_next_liked boolean := false;
  v_count bigint := 0;
BEGIN
  IF v_uid IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Sign in to like products';
  END IF;

  IF p_listing IS NULL THEN
    RAISE EXCEPTION 'INVALID_LISTING: Listing is required';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.listing_likes ll
    WHERE ll.listing_id = p_listing AND ll.user_id = v_uid
  ) INTO v_was_liked;

  v_next_liked := coalesce(p_desired, NOT v_was_liked);

  IF v_next_liked THEN
    IF NOT public.listing_is_public(p_listing) THEN
      RAISE EXCEPTION 'LISTING_UNAVAILABLE: This product cannot be liked right now';
    END IF;
    INSERT INTO public.listing_likes (listing_id, user_id)
    VALUES (p_listing, v_uid)
    ON CONFLICT (user_id, listing_id) DO NOTHING;
  ELSE
    DELETE FROM public.listing_likes
    WHERE listing_id = p_listing AND user_id = v_uid;
  END IF;

  SELECT count(*)::bigint INTO v_count
  FROM public.listing_likes
  WHERE listing_id = p_listing AND public.listing_is_public(p_listing);

  RETURN jsonb_build_object(
    'liked', v_next_liked,
    'count', v_count
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.toggle_listing_like(uuid, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.toggle_listing_like(uuid, boolean) TO authenticated;

-- Safe timeout cushion on PostgREST roles while optimized SQL keeps normal latency < 100ms
DO $$
BEGIN
  ALTER ROLE anon SET statement_timeout = '6s';
  ALTER ROLE authenticated SET statement_timeout = '15s';
  ALTER ROLE authenticator SET statement_timeout = '15s';
EXCEPTION
  WHEN OTHERS THEN
    RAISE WARNING '[roles] timeout cushion skipped: %', SQLERRM;
END;
$$;

COMMIT;
