-- ============================================================
-- Zitro Market — Final Economy Activation (Parts 2 & 6)
-- Migration 0119:
--   1. Free Showroom & Public Visibility Entitlement Model:
--      - Free sellers get unlimited catalogue organization, but 1 initially
--        designated active public listing (oldest eligible published listing),
--        while remaining published items carry quota_paused_at IS NOT NULL
--        (dimmed in owner view, excluded from visitor showroom & recommendations).
--      - Indexed visibility columns on listings & services (visibility_tier,
--        visibility_multiplier, is_promoted, active_promotion_id, promotion_tier_step).
--      - Discovery scoring: Free = 0.10x, Protected = 0.50x, Paid = 1.00x,
--        Promoted = 1.25x..6.00x. Free items excluded from normal search by default,
--        eligible for 0.10x limited feed exposure and direct URLs.
--   2. Reversible Transition Infrastructure (Part 6):
--      - Keeps all 41 Keep Showroom Active sellers protected cleanly.
--      - Provides admin_preview_marketplace_transition(),
--        admin_apply_marketplace_transition(dry_run, reason), and
--        admin_rollback_marketplace_transition(run_id, reason).
--      - Does NOT bulk-mutate existing sellers during migration deployment.
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0118)
-- ============================================================

-- 1. Discovery & Free-Entitlement Tracking Columns
ALTER TABLE public.sellers
  ADD COLUMN IF NOT EXISTS visibility_mode text NOT NULL DEFAULT 'free'
    CHECK (visibility_mode IN ('legacy', 'free', 'protected', 'paid_active')),
  ADD COLUMN IF NOT EXISTS free_active_listing_id uuid REFERENCES public.listings(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS free_active_service_id uuid REFERENCES public.services(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS entitlement_transitioned_at timestamptz NULL;

-- Existing pre-0119 sellers stay 'legacy' (or 'protected' for keep_showroom_active = true)
-- until Owner explicitly applies transition; ALL brand-new sellers default to 'free'.
UPDATE public.sellers
SET visibility_mode = CASE
  WHEN keep_showroom_active = true THEN 'protected'
  ELSE 'legacy'
END
WHERE entitlement_transitioned_at IS NULL AND visibility_mode = 'free';

ALTER TABLE public.listings
  ADD COLUMN IF NOT EXISTS visibility_tier text NOT NULL DEFAULT 'free'
    CHECK (visibility_tier IN ('free', 'protected', 'paid_active', 'promoted')),
  ADD COLUMN IF NOT EXISTS visibility_multiplier numeric(8,4) NOT NULL DEFAULT 0.1000,
  ADD COLUMN IF NOT EXISTS is_promoted boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS active_promotion_id uuid NULL,
  ADD COLUMN IF NOT EXISTS promotion_tier_step integer NULL;

ALTER TABLE public.services
  ADD COLUMN IF NOT EXISTS visibility_tier text NOT NULL DEFAULT 'free'
    CHECK (visibility_tier IN ('free', 'protected', 'paid_active', 'promoted')),
  ADD COLUMN IF NOT EXISTS visibility_multiplier numeric(8,4) NOT NULL DEFAULT 0.1000,
  ADD COLUMN IF NOT EXISTS is_promoted boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS active_promotion_id uuid NULL,
  ADD COLUMN IF NOT EXISTS promotion_tier_step integer NULL;

-- Align pre-0119 existing listings/services to match their seller's pre-transition mode
-- so existing live marketplace inventory does not disappear from search before Owner applies transition.
UPDATE public.listings l
SET
  visibility_tier = CASE
    WHEN s.keep_showroom_active = true THEN 'protected'
    WHEN s.visibility_mode IN ('legacy', 'paid_active') AND l.quota_paused_at IS NULL THEN 'paid_active'
    ELSE 'free'
  END,
  visibility_multiplier = CASE
    WHEN s.keep_showroom_active = true THEN 0.5000
    WHEN s.visibility_mode IN ('legacy', 'paid_active') AND l.quota_paused_at IS NULL THEN 1.0000
    ELSE 0.1000
  END
FROM public.sellers s
WHERE s.id = l.seller_id
  AND s.visibility_mode IN ('protected', 'legacy', 'paid_active')
  AND l.is_promoted = false;

UPDATE public.services sv
SET
  visibility_tier = CASE
    WHEN s.keep_showroom_active = true THEN 'protected'
    WHEN s.visibility_mode IN ('legacy', 'paid_active') AND sv.quota_paused_at IS NULL THEN 'paid_active'
    ELSE 'free'
  END,
  visibility_multiplier = CASE
    WHEN s.keep_showroom_active = true THEN 0.5000
    WHEN s.visibility_mode IN ('legacy', 'paid_active') AND sv.quota_paused_at IS NULL THEN 1.0000
    ELSE 0.1000
  END
FROM public.sellers s
WHERE s.id = sv.seller_id
  AND s.visibility_mode IN ('protected', 'legacy', 'paid_active')
  AND sv.is_promoted = false;

CREATE INDEX IF NOT EXISTS idx_listings_discovery_visibility
  ON public.listings (status, quota_paused_at, visibility_tier, is_promoted, visibility_multiplier DESC)
  WHERE status = 'published';

CREATE INDEX IF NOT EXISTS idx_services_discovery_visibility
  ON public.services (status, quota_paused_at, visibility_tier, is_promoted, visibility_multiplier DESC)
  WHERE status = 'published';

-- Reversible transition snapshot ledger (Part 6.3)
CREATE TABLE IF NOT EXISTS public.entitlement_transition_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  initiated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  status text NOT NULL DEFAULT 'applied' CHECK (status IN ('applied', 'rolled_back')),
  reason text NOT NULL,
  preview_summary jsonb NOT NULL DEFAULT '{}'::jsonb,
  snapshot_sellers jsonb NOT NULL DEFAULT '[]'::jsonb,
  snapshot_listings jsonb NOT NULL DEFAULT '[]'::jsonb,
  snapshot_services jsonb NOT NULL DEFAULT '[]'::jsonb,
  applied_at timestamptz NOT NULL DEFAULT now(),
  rolled_back_at timestamptz NULL,
  rolled_back_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  rollback_reason text NULL
);

ALTER TABLE public.entitlement_transition_runs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Owner can view entitlement transition runs" ON public.entitlement_transition_runs;
CREATE POLICY "Owner can view entitlement transition runs"
  ON public.entitlement_transition_runs
  FOR SELECT
  USING (public.is_owner() OR public.is_support_reader());

-- Owner-configurable visibility multipliers & transition feature gate in app_settings
INSERT INTO public.app_settings (key, value)
VALUES (
  'discovery_visibility_weights',
  jsonb_build_object(
    'free_multiplier', 0.10,
    'protected_multiplier', 0.50,
    'paid_baseline', 1.00,
    'promoted_step_increment', 0.25,
    'exclude_free_from_search', true
  )
)
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.app_settings (key, value)
VALUES (
  'marketplace_entitlement_v2',
  jsonb_build_object(
    'enabled', false,
    'rolled_out_at', null,
    'last_transition_run_id', null
  )
)
ON CONFLICT (key) DO NOTHING;

-- Backfill visibility_tier on already-existing pre-0119 items cleanly (protected vs legacy)
UPDATE public.listings l
SET visibility_tier = CASE WHEN s.keep_showroom_active THEN 'protected' ELSE 'free' END,
    visibility_multiplier = CASE WHEN s.keep_showroom_active THEN 0.5000 ELSE 0.1000 END
FROM public.sellers s
WHERE s.id = l.seller_id;

UPDATE public.services sv
SET visibility_tier = CASE WHEN s.keep_showroom_active THEN 'protected' ELSE 'free' END,
    visibility_multiplier = CASE WHEN s.keep_showroom_active THEN 0.5000 ELSE 0.1000 END
FROM public.sellers s
WHERE s.id = sv.seller_id;

-- 2. Owner-configurable Discovery Visibility Multiplier RPC
CREATE OR REPLACE FUNCTION public.admin_set_discovery_visibility_weights(
  p_free_multiplier numeric,
  p_protected_multiplier numeric,
  p_paid_baseline numeric,
  p_promoted_step_increment numeric,
  p_exclude_free_from_search boolean,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_prev jsonb;
  v_next jsonb;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only platform owner can configure discovery multipliers';
  END IF;
  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;
  IF p_free_multiplier < 0.01 OR p_free_multiplier > 1.0 THEN
    RAISE EXCEPTION 'INVALID_FREE_MULTIPLIER';
  END IF;

  SELECT value INTO v_prev FROM public.app_settings WHERE key = 'discovery_visibility_weights';
  v_next := jsonb_build_object(
    'free_multiplier', round(p_free_multiplier, 4),
    'protected_multiplier', round(p_protected_multiplier, 4),
    'paid_baseline', round(p_paid_baseline, 4),
    'promoted_step_increment', round(p_promoted_step_increment, 4),
    'exclude_free_from_search', coalesce(p_exclude_free_from_search, true)
  );

  INSERT INTO public.app_settings (key, value)
  VALUES ('discovery_visibility_weights', v_next)
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  -- Sync baseline unpromoted items cleanly
  UPDATE public.listings
  SET visibility_multiplier = CASE
    WHEN is_promoted THEN round((p_paid_baseline + coalesce(promotion_tier_step, 1) * p_promoted_step_increment)::numeric, 4)
    WHEN visibility_tier = 'protected' THEN round(p_protected_multiplier::numeric, 4)
    WHEN visibility_tier = 'paid_active' THEN round(p_paid_baseline::numeric, 4)
    ELSE round(p_free_multiplier::numeric, 4)
  END
  WHERE status = 'published';

  UPDATE public.services
  SET visibility_multiplier = CASE
    WHEN is_promoted THEN round((p_paid_baseline + coalesce(promotion_tier_step, 1) * p_promoted_step_increment)::numeric, 4)
    WHEN visibility_tier = 'protected' THEN round(p_protected_multiplier::numeric, 4)
    WHEN visibility_tier = 'paid_active' THEN round(p_paid_baseline::numeric, 4)
    ELSE round(p_free_multiplier::numeric, 4)
  END
  WHERE status = 'published';

  IF v_actor IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (v_actor, 'set_discovery_visibility_weights', 'app_settings', 'discovery_visibility_weights', v_prev, v_next, v_reason);
  END IF;

  RETURN v_next;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_set_discovery_visibility_weights(numeric, numeric, numeric, numeric, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_set_discovery_visibility_weights(numeric, numeric, numeric, numeric, boolean, text) TO authenticated;

-- 3. Authoritative Visibility & Quota Reconciliation per Seller
--    - If seller.keep_showroom_active = true: retains existing continuity plan limit (quota_paused_at respected if > limit), never wiped!
--    - If seller.visibility_mode = 'free' (new sellers OR transitioned unprotected sellers):
--      * Exactly 1 deterministic initial active product (sellers.free_active_listing_id — oldest published unless manually replaced when missing/archived) has quota_paused_at IS NULL.
--      * Any actively Coin-promoted items (is_promoted = true) also have quota_paused_at IS NULL & visibility_tier = 'promoted'.
--      * All other published items keep status = 'published' with quota_paused_at IS NOT NULL & quota_pause_reason = 'free_visibility_entitlement' (owner-visible dimmed, visitor-hidden!).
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

    RETURN jsonb_build_object('ok', true, 'seller_id', p_seller_id, 'mode', 'seller_inactive', 'listings_paused', v_listings_paused, 'services_paused', v_services_paused);
  END IF;

  IF v_use_free_single THEN
    -- Preserve already designated published listing if still published; otherwise deterministically pick oldest eligible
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

    -- Same for service mode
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

    -- Active public items for a free seller = designated free item + any actively Coin-promoted items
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
        AND (quota_paused_at IS NOT NULL OR visibility_multiplier IS DISTINCT FROM CASE WHEN is_promoted THEN round((v_paid_mult + coalesce(promotion_tier_step, 1) * v_step_inc)::numeric, 4) ELSE v_free_mult END)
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
        AND (quota_paused_at IS NOT NULL OR visibility_multiplier IS DISTINCT FROM CASE WHEN is_promoted THEN round((v_paid_mult + coalesce(promotion_tier_step, 1) * v_step_inc)::numeric, 4) ELSE v_free_mult END)
      RETURNING id
    )
    SELECT (SELECT count(*) FROM paused_s), (SELECT count(*) FROM restored_s)
    INTO v_services_paused, v_services_restored;
  ELSE
    -- Protected existing sellers / Legacy sellers retain continuity plan quota; Coin-promoted items always stay active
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

-- Sync trigger whenever a listing or service changes publication state (INSERT / UPDATE / DELETE)
CREATE OR REPLACE FUNCTION public.trg_reconcile_seller_visibility_on_item_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller_id uuid;
BEGIN
  IF coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
     OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true' THEN
    RETURN coalesce(NEW, OLD);
  END IF;

  v_seller_id := coalesce(NEW.seller_id, OLD.seller_id);
  IF v_seller_id IS NOT NULL THEN
    PERFORM public.reconcile_seller_quota_states(v_seller_id);
  END IF;
  RETURN coalesce(NEW, OLD);
END;
$function$;

DROP TRIGGER IF EXISTS zzz_reconcile_listing_visibility ON public.listings;
CREATE TRIGGER zzz_reconcile_listing_visibility
  AFTER INSERT OR UPDATE OF status, is_promoted OR DELETE ON public.listings
  FOR EACH ROW EXECUTE FUNCTION public.trg_reconcile_seller_visibility_on_item_change();

DROP TRIGGER IF EXISTS zzz_reconcile_service_visibility ON public.services;
CREATE TRIGGER zzz_reconcile_service_visibility
  AFTER INSERT OR UPDATE OF status, is_promoted OR DELETE ON public.services
  FOR EACH ROW EXECUTE FUNCTION public.trg_reconcile_seller_visibility_on_item_change();

-- 4. Discovery & Search Scoring Integration
--    - Feed (get_discovery_feed_candidates_v2): includes free active item with visibility_multiplier (0.10x),
--      ranks promoted & paid items far higher so free items get low-frequency discovery without dominating.
--    - Product / Service Search (search_products_v2, search_services_v2, search_listings):
--      excludes free-visibility-tier items (`visibility_tier = 'free'`) from normal search by default!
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
  entity_type text, id uuid, slug text, title text, description text, amount numeric,
  currency_code text, price_unit text, is_starting_price boolean, city text, state text,
  location_country text, category_id uuid, category_name text, category_slug text,
  subcategory_id uuid, subcategory_name text, subcategory_slug text, seller_id uuid,
  seller_name text, seller_slug text, seller_verified boolean, seller_avatar_path text,
  seller_plan_name text, seller_plan_icon_key text, primary_path text, quality_score integer,
  published_at timestamp with time zone, last_discovery_refresh_at timestamp with time zone,
  distance_km numeric, location_precision text, location_tier integer, is_explicit_match boolean
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
BEGIN
  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country LIMIT 1;
  END IF;

  IF lower(coalesce(p_mode, 'product')) = 'service' THEN
    RETURN QUERY
    WITH svc_base AS (
      SELECT
        'service'::text AS entity_type,
        sv.id, sv.slug, sv.title, sv.description, sv.starting_price AS amount,
        coalesce(sv.currency_code, 'NGN') AS currency_code, sv.price_unit, true AS is_starting_price,
        coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), ''), item_city.name, st_city.name) AS eff_city,
        coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        sv.category_id, c.name AS category_name, c.slug AS category_slug,
        sv.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS seller_avatar_path,
        (SELECT pl.name FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id = ss.plan_id WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1) AS seller_plan_name,
        (SELECT pl.icon_key FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id = ss.plan_id WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1) AS seller_plan_icon_key,
        (SELECT ma.storage_path FROM public.service_media sm JOIN public.media_assets ma ON ma.id = sm.media_id WHERE sm.service_id = sv.id ORDER BY sm.position ASC LIMIT 1) AS primary_path,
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
      JOIN public.sellers s ON s.id = sv.seller_id
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = sv.category_id
      LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = sv.city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE sv.status = 'published'
        AND sv.quota_paused_at IS NULL
        AND s.status = 'active'
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    svc_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE WHEN v_target_city IS NOT NULL AND public.geo_city_matches_target(b.eff_city_id, b.eff_city, v_target_city) THEN 1
        ELSE public.compute_location_tier(v_target_city, v_target_state, v_target_country, p_viewer_lat, p_viewer_lng, v_target_continent, b.eff_city, b.eff_state, b.eff_country, b.eff_lat, b.eff_lng, b.loc_precision, b.item_continent)
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(p_country_code))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR public.geo_city_matches_target(b.eff_city_id, b.eff_city, p_city))
        )) AS exp_match
      FROM svc_base b
    )
    SELECT r.entity_type, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit, r.is_starting_price, r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug, r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified, r.seller_avatar_path, r.seller_plan_name, r.seller_plan_icon_key, r.primary_path, r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM svc_ranked r
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
    LIMIT least(greatest(coalesce(p_limit, 1500), 1), 3000);
  ELSE
    RETURN QUERY
    WITH prod_base AS (
      SELECT
        'product'::text AS entity_type,
        l.id, l.slug, l.title, l.description, l.amount,
        coalesce(l.currency_code, 'NGN') AS currency_code, l.price_unit, l.is_starting_price,
        coalesce(l.location_city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(l.city), ''), item_city.name, nullif(btrim(st.city), ''), st_city.name) AS eff_city,
        coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        l.category_id, c.name AS category_name, c.slug AS category_slug,
        l.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS seller_avatar_path,
        (SELECT pl.name FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id = ss.plan_id WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1) AS seller_plan_name,
        (SELECT pl.icon_key FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id = ss.plan_id WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1) AS seller_plan_icon_key,
        (SELECT ma.storage_path FROM public.listing_media lm JOIN public.media_assets ma ON ma.id = lm.media_id WHERE lm.listing_id = l.id ORDER BY (lm.role = 'primary') DESC, lm.position ASC LIMIT 1) AS primary_path,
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
      JOIN public.sellers s ON s.id = l.seller_id
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND s.status = 'active'
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    prod_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE WHEN v_target_city IS NOT NULL AND public.geo_city_matches_target(b.eff_city_id, b.eff_city, v_target_city) THEN 1
        ELSE public.compute_location_tier(v_target_city, v_target_state, v_target_country, p_viewer_lat, p_viewer_lng, v_target_continent, b.eff_city, b.eff_state, b.eff_country, b.eff_lat, b.eff_lng, b.loc_precision, b.item_continent)
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(p_country_code))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR public.geo_city_matches_target(b.eff_city_id, b.eff_city, p_city))
        )) AS exp_match
      FROM prod_base b
    )
    SELECT r.entity_type, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit, r.is_starting_price, r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug, r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified, r.seller_avatar_path, r.seller_plan_name, r.seller_plan_icon_key, r.primary_path, r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM prod_ranked r
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
    LIMIT least(greatest(coalesce(p_limit, 1500), 1), 3000);
  END IF;
END;
$function$;

-- Update search_products_v2 so free-tier unpromoted listings are excluded from normal product search
-- and promoted items receive multiplier priority boost
CREATE OR REPLACE FUNCTION public.search_products_v2(
  p_query text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_min_price numeric DEFAULT NULL::numeric,
  p_max_price numeric DEFAULT NULL::numeric,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_user_lat numeric DEFAULT NULL::numeric,
  p_user_lng numeric DEFAULT NULL::numeric,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0,
  p_viewer_city text DEFAULT NULL::text,
  p_viewer_state text DEFAULT NULL::text,
  p_viewer_country_code text DEFAULT NULL::text,
  p_expand_global boolean DEFAULT true
)
RETURNS TABLE(
  id uuid, slug text, title text, amount numeric, currency_code text, price_unit text,
  is_starting_price boolean, city text, state text, location_country text,
  category_name text, category_slug text, subcategory_name text, subcategory_slug text,
  seller_name text, seller_slug text, seller_verified boolean, primary_path text,
  score real, match_reason text, distance_km numeric, location_precision text,
  total_count bigint, location_tier integer, is_expanded_scope boolean
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  expanded_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
  dims_q text;
  tok_arr text[];
  tok_count int := 0;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
  v_exclude_free boolean := true;
BEGIN
  SELECT coalesce((value->>'exclude_free_from_search')::boolean, true)
  INTO v_exclude_free
  FROM public.app_settings WHERE key = 'discovery_visibility_weights';

  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country;
  END IF;

  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;

    dims_q := public.extract_normalized_dimensions(cleaned_q);
    expanded_q := public.expand_search_query(cleaned_q);

    BEGIN
      strict_tsq := to_tsquery('english', string_agg(quote_literal(w) || ':*', ' & '))
      FROM unnest(regexp_split_to_array(cleaned_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := NULL;
    END;

    BEGIN
      expanded_tsq := to_tsquery('english', string_agg(quote_literal(w) || ':*', ' | '))
      FROM unnest(regexp_split_to_array(expanded_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      expanded_tsq := NULL;
    END;

    SELECT array_agg(w) INTO tok_arr
    FROM unnest(regexp_split_to_array(cleaned_q, '\s+')) AS w
    WHERE char_length(w) >= 2;
    tok_count := coalesce(array_length(tok_arr, 1), 0);
  END IF;

  RETURN QUERY
  WITH base AS (
    SELECT
      l.id, l.slug, l.title, l.amount, l.currency_code, l.price_unit, l.is_starting_price,
      coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) AS eff_city,
      coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
      coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
      c.name AS category_name, c.slug AS category_slug,
      sub.name AS subcategory_name, sub.slug AS subcategory_slug,
      st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
      (
        SELECT ma.storage_path FROM public.listing_media lm JOIN public.media_assets ma ON ma.id = lm.media_id
        WHERE lm.listing_id = l.id ORDER BY (lm.role = 'primary') DESC, lm.position ASC LIMIT 1
      ) AS primary_path,
      l.quality_score,
      coalesce(l.last_discovery_refresh_at, l.published_at, l.created_at) AS effective_refresh_at,
      l.published_at,
      coalesce(l.latitude, item_city.latitude, st.latitude, st_city.latitude) AS effective_lat,
      coalesce(l.longitude, item_city.longitude, st.longitude, st_city.longitude) AS effective_lng,
      CASE
        WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      l.search_text,
      l.search_tsv,
      l.is_promoted,
      coalesce(l.visibility_multiplier, 0.1000) AS visibility_multiplier,
      CASE
        WHEN tok_count > 0 THEN
          (SELECT count(*)::real / tok_count::real FROM unnest(tok_arr) AS tk WHERE position(tk IN l.search_text) > 0)
        ELSE 1.0
      END AS token_coverage,
      CASE
        WHEN nq IS NOT NULL THEN extensions.word_similarity(cleaned_q, l.search_text)
        ELSE 0.0
      END AS trgm_sim
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
    LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
    LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND s.status = 'active'
      -- Free-plan unpromoted items are excluded from normal product search by default
      AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
      AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
      AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
      AND (p_min_price IS NULL OR l.amount >= p_min_price)
      AND (p_max_price IS NULL OR l.amount <= p_max_price)
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
        OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
        OR cleaned_q <% l.search_text
        OR EXISTS (
          SELECT 1 FROM unnest(tok_arr) AS tk
          WHERE position(tk IN l.search_text) > 0
             OR (char_length(tk) >= 4 AND extensions.word_similarity(tk, l.search_text) >= 0.58)
        )
      )
  ),
  with_loc AS (
    SELECT
      b.*,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND b.effective_lat IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0,
            power(sin(radians(b.effective_lat - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(b.effective_lat)) *
            power(sin(radians(b.effective_lng - p_user_lng) / 2.0), 2)
          ))))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      public.compute_location_tier(
        v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent,
        b.eff_city, b.eff_state, b.eff_country, b.effective_lat, b.effective_lng, b.loc_precision, b.item_continent
      ) AS loc_tier,
      (
        NOT v_has_explicit
        OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(btrim(p_country_code)))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(b.eff_city, '')) = lower(btrim(p_city)))
        )
      ) AS explicit_loc_ok
    FROM base b
    WHERE nq IS NULL
       OR b.token_coverage >= (CASE WHEN tok_count >= 2 THEN 0.5 ELSE 0.34 END)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.trgm_sim >= 0.40
  ),
  has_exact AS (
    SELECT EXISTS(SELECT 1 FROM with_loc w WHERE w.explicit_loc_ok) AS any_exact
  ),
  scored AS (
    SELECT
      w.*,
      (NOT w.explicit_loc_ok) AS expanded_flag,
      (
        (
          CASE
            WHEN nq IS NULL THEN
              (w.quality_score * 0.35) +
              (4.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
            ELSE
              (CASE WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
              (CASE WHEN position(cleaned_q IN lower(w.title)) > 0 THEN 18.0 ELSE 0.0 END) +
              (CASE WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN w.search_text) > 0 THEN 24.0 ELSE 0.0 END) +
              (CASE WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN ts_rank_cd(w.search_tsv, strict_tsq) * 22.0 + 14.0 ELSE 0.0 END) +
              (CASE WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN ts_rank_cd(w.search_tsv, expanded_tsq) * 10.0 + 6.0 ELSE 0.0 END) +
              (w.token_coverage * 20.0) +
              (w.trgm_sim * 12.0) +
              (w.quality_score * 0.25) +
              (2.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
          END +
          (CASE WHEN w.seller_verified THEN 0.5 ELSE 0.0 END) +
          (CASE w.loc_tier
            WHEN 1 THEN 22.0
            WHEN 2 THEN 16.0
            WHEN 3 THEN 12.0
            WHEN 4 THEN 8.0
            WHEN 5 THEN 3.0
            ELSE 0.0
          END) +
          (CASE WHEN w.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (w.calc_distance_km / 15.0))) ELSE 0.0 END)
        ) * greatest(0.10, coalesce(w.visibility_multiplier, 0.10))
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN w.search_text) > 0 THEN 'exact_specs'
        WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 'exact_title'
        WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN 'exact_phrase'
        WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN 'synonym'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE
      (NOT v_has_explicit)
      OR w.explicit_loc_ok
      OR (p_expand_global AND NOT he.any_exact)
  )
  SELECT
    x.id, x.slug, x.title, x.amount, x.currency_code, x.price_unit, x.is_starting_price,
    x.eff_city, x.eff_state, x.eff_country,
    x.category_name, x.category_slug, x.subcategory_name, x.subcategory_slug,
    x.seller_name, x.seller_slug, x.seller_verified, x.primary_path,
    x.sc, x.reason, x.calc_distance_km, x.loc_precision,
    count(*) OVER () AS total_count,
    x.loc_tier,
    x.expanded_flag
  FROM scored x
  ORDER BY x.expanded_flag ASC, x.is_promoted DESC, x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$function$;

-- 5. Part 6 — Legacy Classification, Read-Only Transition Preview, Controlled Apply & Rollback
CREATE OR REPLACE FUNCTION public.admin_preview_marketplace_transition()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_summary jsonb;
  v_sellers jsonb;
  v_config jsonb;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() AND NOT public.is_support_reader() THEN
    RAISE EXCEPTION 'OWNER_OR_SUPPORT_REQUIRED';
  END IF;

  SELECT value INTO v_config FROM public.app_settings WHERE key = 'marketplace_entitlement_v2';

  WITH seller_stats AS (
    SELECT
      s.id AS seller_id,
      st.display_name AS storefront_name,
      st.slug AS storefront_slug,
      s.mode::text AS mode,
      s.status::text AS status,
      s.keep_showroom_active,
      s.visibility_mode,
      s.free_active_listing_id,
      s.free_active_service_id,
      (SELECT count(*)::int FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published') AS published_products,
      (SELECT count(*)::int FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'published') AS published_services,
      (SELECT count(*)::int FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'draft') AS draft_products,
      (SELECT count(*)::int FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'draft') AS draft_services,
      (SELECT l.id FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published' ORDER BY coalesce(l.published_at, l.created_at) ASC, l.created_at ASC, l.id ASC LIMIT 1) AS oldest_listing_id,
      (SELECT l.title FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published' ORDER BY coalesce(l.published_at, l.created_at) ASC, l.created_at ASC, l.id ASC LIMIT 1) AS oldest_listing_title,
      (SELECT sv.id FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'published' ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.created_at ASC, sv.id ASC LIMIT 1) AS oldest_service_id,
      (SELECT sv.title FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'published' ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.created_at ASC, sv.id ASC LIMIT 1) AS oldest_service_title
    FROM public.sellers s
    LEFT JOIN public.storefronts st ON st.seller_id = s.id
  ),
  classified AS (
    SELECT
      ss.*,
      CASE
        WHEN ss.keep_showroom_active THEN 'protected_existing_seller'
        WHEN ss.mode = 'service' AND ss.published_services = 0 THEN 'seller_with_no_inventory'
        WHEN ss.mode = 'product' AND ss.published_products = 0 THEN 'seller_with_no_inventory'
        WHEN ss.mode = 'service' AND ss.published_services > 1 THEN 'service_seller_multi_published'
        WHEN ss.mode = 'service' THEN 'service_seller'
        WHEN ss.published_products > 1 THEN 'seller_with_multiple_published_products'
        ELSE 'normal_seller'
      END AS classification,
      CASE
        WHEN ss.keep_showroom_active THEN 'keep_showroom_active_continuity_preserved'
        WHEN (ss.mode = 'product' AND ss.published_products > 0) OR (ss.mode = 'service' AND ss.published_services > 0)
          THEN 'oldest_eligible_published_listing_preserved_free_1_active'
        ELSE 'no_published_inventory_free_tier'
      END AS proposed_selection_reason
    FROM seller_stats ss
  )
  SELECT
    jsonb_build_object(
      'total_sellers', count(*)::int,
      'protected_sellers', count(*) FILTER (WHERE keep_showroom_active = true)::int,
      'unprotected_sellers', count(*) FILTER (WHERE keep_showroom_active = false)::int,
      'product_sellers', count(*) FILTER (WHERE mode = 'product')::int,
      'service_sellers', count(*) FILTER (WHERE mode = 'service')::int,
      'sellers_with_no_inventory', count(*) FILTER (WHERE published_products = 0 AND published_services = 0)::int,
      'sellers_with_multiple_published_products', count(*) FILTER (WHERE published_products > 1)::int,
      'sellers_with_multiple_published_services', count(*) FILTER (WHERE published_services > 1)::int,
      'unprotected_sellers_to_trim_to_one', count(*) FILTER (WHERE keep_showroom_active = false AND (published_products > 1 OR published_services > 1))::int
    ),
    coalesce(jsonb_agg(jsonb_build_object(
      'seller_id', seller_id,
      'storefront_name', storefront_name,
      'storefront_slug', storefront_slug,
      'mode', mode,
      'keep_showroom_active', keep_showroom_active,
      'visibility_mode', visibility_mode,
      'classification', classification,
      'published_products', published_products,
      'published_services', published_services,
      'proposed_active_item_id', CASE WHEN mode = 'service' THEN coalesce(free_active_service_id, oldest_service_id) ELSE coalesce(free_active_listing_id, oldest_listing_id) END,
      'proposed_active_item_title', CASE WHEN mode = 'service' THEN oldest_service_title ELSE oldest_listing_title END,
      'proposed_selection_reason', proposed_selection_reason
    ) ORDER BY keep_showroom_active DESC, published_products DESC, published_services DESC), '[]'::jsonb)
  INTO v_summary, v_sellers
  FROM classified;

  RETURN jsonb_build_object(
    'transition_config', v_config,
    'summary', v_summary,
    'sellers', v_sellers
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_preview_marketplace_transition() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_preview_marketplace_transition() TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_apply_marketplace_transition(
  p_dry_run boolean DEFAULT true,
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
  v_preview jsonb;
  v_run_id uuid;
  v_snap_sellers jsonb;
  v_snap_listings jsonb;
  v_snap_services jsonb;
  v_rec RECORD;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only platform owner can apply entitlement transition';
  END IF;
  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Provide an audit reason (>= 5 chars)';
  END IF;

  v_preview := public.admin_preview_marketplace_transition();
  IF coalesce(p_dry_run, true) THEN
    RETURN jsonb_build_object(
      'dry_run', true,
      'applied', false,
      'preview', v_preview
    );
  END IF;

  v_actor_resolved := coalesce(
    v_actor,
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1),
    (SELECT user_id FROM public.user_roles WHERE role = 'admin' LIMIT 1)
  );

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'keep_showroom_active', keep_showroom_active, 'visibility_mode', visibility_mode,
    'free_active_listing_id', free_active_listing_id, 'free_active_service_id', free_active_service_id,
    'entitlement_transitioned_at', entitlement_transitioned_at
  )), '[]'::jsonb) INTO v_snap_sellers FROM public.sellers;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'quota_paused_at', quota_paused_at, 'quota_pause_reason', quota_pause_reason,
    'visibility_tier', visibility_tier, 'visibility_multiplier', visibility_multiplier
  )), '[]'::jsonb) INTO v_snap_listings FROM public.listings WHERE status = 'published';

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'quota_paused_at', quota_paused_at, 'quota_pause_reason', quota_pause_reason,
    'visibility_tier', visibility_tier, 'visibility_multiplier', visibility_multiplier
  )), '[]'::jsonb) INTO v_snap_services FROM public.services WHERE status = 'published';

  INSERT INTO public.entitlement_transition_runs (
    initiated_by, status, reason, preview_summary, snapshot_sellers, snapshot_listings, snapshot_services
  ) VALUES (
    v_actor_resolved, 'applied', v_reason, v_preview->'summary', v_snap_sellers, v_snap_listings, v_snap_services
  ) RETURNING id INTO v_run_id;

  -- Preserve Keep Showroom Active sellers cleanly; transition unprotected sellers to deterministic free 1-active entitlement
  UPDATE public.sellers
  SET visibility_mode = CASE WHEN keep_showroom_active THEN 'protected' ELSE 'free' END,
      entitlement_transitioned_at = coalesce(entitlement_transitioned_at, now())
  WHERE keep_showroom_active = false OR visibility_mode = 'legacy';

  FOR v_rec IN SELECT id FROM public.sellers ORDER BY created_at ASC LOOP
    PERFORM public.reconcile_seller_quota_states(v_rec.id);
  END LOOP;

  INSERT INTO public.app_settings (key, value)
  VALUES (
    'marketplace_entitlement_v2',
    jsonb_build_object('enabled', true, 'rolled_out_at', now(), 'last_transition_run_id', v_run_id)
  )
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  IF v_actor_resolved IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (v_actor_resolved, 'apply_marketplace_entitlement_transition', 'entitlement_transition_runs', v_run_id::text, NULL, v_preview->'summary', v_reason);
  END IF;

  RETURN jsonb_build_object(
    'dry_run', false,
    'applied', true,
    'run_id', v_run_id,
    'summary', v_preview->'summary'
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_apply_marketplace_transition(boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_apply_marketplace_transition(boolean, text) TO authenticated;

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

REVOKE ALL ON FUNCTION public.admin_rollback_marketplace_transition(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_rollback_marketplace_transition(uuid, text) TO authenticated;

-- 6. Compatibility Search Functions: search_listings & search_services_v2
--    Exclude quota_paused_at IS NOT NULL and free unpromoted items when exclude_free_from_search = true,
--    and apply visibility_multiplier + is_promoted precedence.
CREATE OR REPLACE FUNCTION public.search_listings(
  q text DEFAULT NULL::text,
  p_niche text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_min numeric DEFAULT NULL::numeric,
  p_max numeric DEFAULT NULL::numeric,
  p_kind seller_mode DEFAULT NULL::seller_mode,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  listing_id uuid, slug text, title text, price_ngn numeric, price_unit text, is_starting_price boolean,
  city text, state text, category_name text, subcategory_name text, seller_name text, seller_slug text,
  seller_verified boolean, primary_path text, score real, match_reason text, total_count bigint
)
LANGUAGE plpgsql
STABLE
SET search_path TO 'public', 'extensions'
SET "pg_trgm.word_similarity_threshold" TO '0.38'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  dims_q text;
  expanded_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
  any_tok_tsq tsquery;
  tok_arr text[];
  tok_count integer := 0;
  v_exclude_free boolean := true;
BEGIN
  SELECT coalesce((value->>'exclude_free_from_search')::boolean, true)
  INTO v_exclude_free
  FROM public.app_settings WHERE key = 'discovery_visibility_weights';

  nq := nullif(lower(btrim(regexp_replace(coalesce(extensions.unaccent(q), coalesce(q, '')), '\s+', ' ', 'g'))), '');

  IF nq IS NOT NULL THEN
    dims_q := public.extract_normalized_dimensions(nq);
    cleaned_q := regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|the|a|an)\M', ' ', 'gi');
    cleaned_q := btrim(regexp_replace(cleaned_q, '\s+', ' ', 'g'));
    IF cleaned_q = '' THEN
      cleaned_q := nq;
    END IF;

    expanded_q := public.expand_search_query(cleaned_q);

    SELECT array_agg(DISTINCT t)
    INTO tok_arr
    FROM unnest(regexp_split_to_array(regexp_replace(concat_ws(' ', cleaned_q, dims_q), '[^a-z0-9]+', ' ', 'g'), '\s+')) AS t
    WHERE char_length(t) >= 2
      AND t NOT IN ('cm', 'mm', 'by');

    tok_count := coalesce(array_length(tok_arr, 1), 0);

    BEGIN
      strict_tsq := websearch_to_tsquery('english', concat_ws(' ', cleaned_q, dims_q));
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := plainto_tsquery('english', cleaned_q);
    END;

    BEGIN
      SELECT to_tsquery(
        'english',
        string_agg(regexp_replace(w, '[^a-z0-9]', '', 'g') || ':*', ' | ')
      )
      INTO expanded_tsq
      FROM unnest(regexp_split_to_array(expanded_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      expanded_tsq := strict_tsq;
    END;

    IF tok_count > 0 THEN
      BEGIN
        SELECT to_tsquery('simple', string_agg(t || ':*', ' | '))
        INTO any_tok_tsq
        FROM unnest(tok_arr) AS t;
      EXCEPTION WHEN OTHERS THEN
        any_tok_tsq := NULL;
      END;
    END IF;
  END IF;

  RETURN QUERY
  WITH base AS (
    SELECT
      l.id AS listing_id,
      l.slug,
      l.title,
      l.price_ngn,
      l.price_unit,
      l.is_starting_price,
      l.city,
      l.state,
      c.name AS category_name,
      sc.name AS subcategory_name,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        SELECT m.storage_path
        FROM public.listing_media lm
        JOIN public.media_assets m ON m.id = lm.media_id
        WHERE lm.listing_id = l.id AND lm.role = 'primary'
        ORDER BY lm.position ASC LIMIT 1
      ) AS primary_path,
      l.quality_score,
      l.search_text,
      l.search_tsv,
      l.published_at,
      coalesce(l.last_discovery_refresh_at, l.published_at, l.created_at) AS effective_refresh_at,
      l.is_promoted,
      coalesce(l.visibility_multiplier, 0.1000) AS visibility_multiplier,
      CASE
        WHEN nq IS NULL THEN 1.0
        WHEN strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq THEN 1.0
        WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0 THEN 1.0
        WHEN tok_count > 0 THEN (
          SELECT count(*)::real / tok_count::real
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN l.search_text) > 0
             OR (char_length(tk) >= 4 AND extensions.word_similarity(tk, l.search_text) >= 0.62)
        )
        ELSE 0.0
      END AS token_coverage,
      CASE
        WHEN nq IS NULL THEN 0.0
        ELSE greatest(
          extensions.word_similarity(cleaned_q, lower(l.title)),
          extensions.word_similarity(cleaned_q, l.search_text),
          CASE WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0 THEN 0.95 ELSE 0.0 END
        )
      END AS trgm_sim
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    JOIN public.niches n ON n.id = c.niche_id
    LEFT JOIN public.subcategories sc ON sc.id = l.subcategory_id
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
      AND (p_kind IS NULL OR l.kind = p_kind)
      AND (p_niche IS NULL OR n.slug = p_niche)
      AND (p_category IS NULL OR c.slug = p_category)
      AND (p_subcategory IS NULL OR sc.slug = p_subcategory)
      AND (p_state IS NULL OR lower(l.state) = lower(p_state))
      AND (p_city IS NULL OR lower(l.city) = lower(p_city))
      AND (p_min IS NULL OR l.price_ngn >= p_min)
      AND (p_max IS NULL OR l.price_ngn <= p_max)
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
        OR (any_tok_tsq IS NOT NULL AND l.search_tsv @@ any_tok_tsq)
        OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
        OR cleaned_q <% l.search_text
        OR EXISTS (
          SELECT 1
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN l.search_text) > 0
             OR (char_length(tk) >= 4 AND extensions.word_similarity(tk, l.search_text) >= 0.58)
        )
      )
  ),
  scored AS (
    SELECT
      b.*,
      (
        (
          CASE
            WHEN nq IS NULL THEN
              (b.quality_score * 0.35) +
              (4.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - b.effective_refresh_at)) / 43200.0)))
            ELSE
              (CASE WHEN lower(b.title) = nq OR lower(b.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
              (CASE WHEN position(cleaned_q IN lower(b.title)) > 0 THEN 18.0 ELSE 0.0 END) +
              (CASE WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN b.search_text) > 0 THEN 24.0 ELSE 0.0 END) +
              (CASE WHEN strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq THEN ts_rank_cd(b.search_tsv, strict_tsq) * 22.0 + 14.0 ELSE 0.0 END) +
              (CASE WHEN expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq THEN ts_rank_cd(b.search_tsv, expanded_tsq) * 10.0 + 6.0 ELSE 0.0 END) +
              (b.token_coverage * 20.0) +
              (b.trgm_sim * 12.0) +
              (b.quality_score * 0.25) +
              (2.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - b.effective_refresh_at)) / 43200.0)))
          END +
          (CASE WHEN b.seller_verified THEN 0.5 ELSE 0.0 END)
        ) * greatest(0.10, coalesce(b.visibility_multiplier, 0.10))
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN b.search_text) > 0 THEN 'exact'
        WHEN strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq THEN 'exact'
        WHEN b.token_coverage >= 0.99 THEN 'exact'
        WHEN expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq THEN 'synonym'
        ELSE 'fuzzy'
      END AS reason
    FROM base b
    WHERE nq IS NULL
       OR b.token_coverage >= (CASE WHEN tok_count >= 2 THEN 0.5 ELSE 0.34 END)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.trgm_sim >= 0.42
  )
  SELECT
    x.listing_id,
    x.slug,
    x.title,
    x.price_ngn,
    x.price_unit,
    x.is_starting_price,
    x.city,
    x.state,
    x.category_name,
    x.subcategory_name,
    x.seller_name,
    x.seller_slug,
    x.seller_verified,
    x.primary_path,
    x.sc,
    x.reason,
    count(*) OVER () AS total_count
  FROM scored x
  ORDER BY x.is_promoted DESC, x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.listing_id
  LIMIT least(greatest(p_limit, 1), 120)
  OFFSET greatest(p_offset, 0);
END $function$;

CREATE OR REPLACE FUNCTION public.search_services_v2(
  p_query text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_user_lat numeric DEFAULT NULL::numeric,
  p_user_lng numeric DEFAULT NULL::numeric,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0,
  p_viewer_city text DEFAULT NULL::text,
  p_viewer_state text DEFAULT NULL::text,
  p_viewer_country_code text DEFAULT NULL::text,
  p_expand_global boolean DEFAULT true
)
RETURNS TABLE(
  id uuid, slug text, title text, description text, amount numeric, currency_code text,
  price_unit text, is_starting_price boolean, city text, state text, country_code text,
  category_name text, category_slug text, seller_name text, seller_slug text,
  seller_verified boolean, media_path text, score real, match_reason text,
  distance_km numeric, location_precision text, total_count bigint,
  location_tier integer, is_expanded_scope boolean
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  expanded_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
  v_exclude_free boolean := true;
BEGIN
  SELECT coalesce((value->>'exclude_free_from_search')::boolean, true)
  INTO v_exclude_free
  FROM public.app_settings WHERE key = 'discovery_visibility_weights';

  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country;
  END IF;

  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;
    expanded_q := public.expand_search_query(cleaned_q);

    BEGIN
      strict_tsq := to_tsquery('english', string_agg(quote_literal(w) || ':*', ' & '))
      FROM unnest(regexp_split_to_array(cleaned_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := NULL;
    END;

    BEGIN
      expanded_tsq := to_tsquery('english', string_agg(quote_literal(w) || ':*', ' | '))
      FROM unnest(regexp_split_to_array(expanded_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      expanded_tsq := NULL;
    END;
  END IF;

  RETURN QUERY
  WITH base AS (
    SELECT
      sv.id,
      sv.slug,
      sv.title,
      sv.description,
      sv.amount,
      sv.currency_code,
      sv.price_unit,
      sv.is_starting_price,
      coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
      coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), '')) AS eff_city,
      coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
      coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
      c.name AS category_name,
      c.slug AS category_slug,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        SELECT ma.storage_path
        FROM public.service_media sm
        JOIN public.media_assets ma ON ma.id = sm.media_id
        WHERE sm.service_id = sv.id
        ORDER BY sm.position ASC LIMIT 1
      ) AS media_path,
      sv.quality_score,
      coalesce(sv.last_discovery_refresh_at, sv.published_at, sv.created_at) AS effective_refresh_at,
      sv.published_at,
      coalesce(sv.latitude, st.latitude, city_ref.latitude) AS effective_lat,
      coalesce(sv.longitude, st.longitude, city_ref.longitude) AS effective_lng,
      CASE
        WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      sv.search_text,
      sv.search_tsv,
      sv.is_promoted,
      coalesce(sv.visibility_multiplier, 0.1000) AS visibility_multiplier,
      CASE WHEN nq IS NOT NULL THEN extensions.word_similarity(cleaned_q, sv.search_text) ELSE 0.0 END AS trgm_sim
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = sv.category_id
    LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(sv.city_id, st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
    WHERE sv.status = 'published'
      AND sv.quota_paused_at IS NULL
      AND s.status = 'active'
      AND (NOT v_exclude_free OR sv.visibility_tier <> 'free' OR sv.is_promoted = true)
      AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
      AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND sv.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND sv.search_tsv @@ expanded_tsq)
        OR cleaned_q <% sv.search_text
        OR extensions.word_similarity(cleaned_q, lower(sv.title)) >= 0.45
      )
  ),
  with_loc AS (
    SELECT
      b.*,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND b.effective_lat IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0,
            power(sin(radians(b.effective_lat - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(b.effective_lat)) *
            power(sin(radians(b.effective_lng - p_user_lng) / 2.0), 2)
          ))))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      public.compute_location_tier(
        v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent,
        b.eff_city, b.eff_state, b.eff_country, b.effective_lat, b.effective_lng, b.loc_precision, b.item_continent
      ) AS loc_tier,
      (
        NOT v_has_explicit
        OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(btrim(p_country_code)))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR public.geo_city_matches_target(b.eff_city_id, b.eff_city, p_city))
        )
      ) AS explicit_loc_ok
    FROM base b
    WHERE nq IS NULL
       OR (strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.trgm_sim >= 0.38
  ),
  has_exact AS (
    SELECT EXISTS(SELECT 1 FROM with_loc w WHERE w.explicit_loc_ok) AS any_exact
  ),
  scored AS (
    SELECT
      w.*,
      (NOT w.explicit_loc_ok) AS expanded_flag,
      (
        (
          CASE
            WHEN nq IS NULL THEN
              (w.quality_score * 0.35) +
              (4.0 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
            ELSE
              (CASE WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
              (CASE WHEN position(cleaned_q IN lower(w.title)) > 0 THEN 18.0 ELSE 0.0 END) +
              (CASE WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN ts_rank_cd(w.search_tsv, strict_tsq) * 22.0 + 12.0 ELSE 0.0 END) +
              (CASE WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN ts_rank_cd(w.search_tsv, expanded_tsq) * 10.0 + 5.0 ELSE 0.0 END) +
              (w.trgm_sim * 16.0) +
              (w.quality_score * 0.25)
          END +
          (CASE WHEN w.seller_verified THEN 0.5 ELSE 0.0 END) +
          (CASE w.loc_tier WHEN 1 THEN 22.0 WHEN 2 THEN 16.0 WHEN 3 THEN 12.0 WHEN 4 THEN 8.0 WHEN 5 THEN 3.0 ELSE 0.0 END) +
          (CASE WHEN w.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (w.calc_distance_km / 15.0))) ELSE 0.0 END)
        ) * greatest(0.10, coalesce(w.visibility_multiplier, 0.10))
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 'exact_title'
        WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN 'exact_phrase'
        WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN 'synonym'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE (NOT v_has_explicit) OR w.explicit_loc_ok OR (p_expand_global AND NOT he.any_exact)
  )
  SELECT
    x.id, x.slug, x.title, x.description, x.amount, x.currency_code, x.price_unit, x.is_starting_price,
    x.eff_city, x.eff_state, x.eff_country, x.category_name, x.category_slug,
    x.seller_name, x.seller_slug, x.seller_verified, x.media_path,
    x.sc, x.reason, x.calc_distance_km, x.loc_precision,
    count(*) OVER () AS total_count,
    x.loc_tier, x.expanded_flag
  FROM scored x
  ORDER BY x.expanded_flag ASC, x.is_promoted DESC, x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$function$;
