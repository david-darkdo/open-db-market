-- ============================================================
-- Zitro Market — Complete Promote Listing Tuner (Spec Addendum)
-- Migration 0116:
--   1. Support ring_key = 'none' for Entry Promotion (₦50–₦250: no banner or icon)
--   2. Enforce unique open tuner step per country (uq_coin_promotion_tiers_open_step)
--   3. Harden get_promotion_tuner_config to return ordered 1..20 effective tiers
--   4. Add atomic, idempotent, owner-only admin_configure_promotion_tuner_tiers RPC
--      while preserving strict OWNER_REQUIRED security on admin_upsert_coin_promotion_tier
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0115)
-- ============================================================

-- 1. Allow 'none' ring_key so Entry Promotion tiers (₦50–₦250) can explicitly carry no banner or icon
DO $$
DECLARE
  v_con_name text;
BEGIN
  FOR v_con_name IN
    SELECT c.conname
    FROM pg_constraint c
    JOIN pg_class t ON t.oid = c.conrelid
    JOIN pg_namespace n ON n.oid = t.relnamespace
    WHERE n.nspname = 'public'
      AND t.relname = 'coin_promotion_tiers'
      AND c.contype = 'c'
      AND pg_get_constraintdef(c.oid) ILIKE '%ring_key%'
  LOOP
    EXECUTE format('ALTER TABLE public.coin_promotion_tiers DROP CONSTRAINT %I', v_con_name);
  END LOOP;
END $$;

ALTER TABLE public.coin_promotion_tiers
  ADD CONSTRAINT coin_promotion_tiers_ring_key_check
  CHECK (ring_key IN (
    'none',
    'classic_gold', 'brushed_gold', 'champagne_gold', 'rose_gold',
    'platinum', 'gold_dark', 'double_gold', 'engraved_gold'
  ));

-- 2. Prevent duplicate open rows for the same country & tuner step order
CREATE UNIQUE INDEX IF NOT EXISTS uq_coin_promotion_tiers_open_step
  ON public.coin_promotion_tiers (upper(country_code), tuner_step_order)
  WHERE effective_to IS NULL;

-- 3. Harden read RPC so active effective tiers return cleanly ordered 1..N without duplicates
CREATE OR REPLACE FUNCTION public.get_promotion_tuner_config(p_country_code text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_wallet public.wallets;
  v_seller public.sellers;
  v_country text := upper(nullif(btrim(coalesce(p_country_code, '')), ''));
  v_rate public.coin_currency_rates;
  v_tiers jsonb := '[]'::jsonb;
  v_active_count int := 0;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  IF v_country IS NULL THEN
    SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_user_id;
    SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id;
    v_country := upper(nullif(btrim(coalesce(v_seller.country_code, v_wallet.billing_country_code)), ''));
  END IF;

  IF v_country IS NULL THEN
    RETURN jsonb_build_object(
      'country_code', null,
      'promotions_enabled', false,
      'requires_country_confirmation', true,
      'configured_active_count', 0,
      'tiers', '[]'::jsonb
    );
  END IF;

  SELECT * INTO v_rate
  FROM public.coin_currency_rates
  WHERE upper(country_code) = v_country
    AND is_active = true
    AND effective_from <= now()
    AND (effective_to IS NULL OR effective_to > now())
  LIMIT 1;

  WITH effective_rows AS (
    SELECT DISTINCT ON (t.tuner_step_order)
      t.*
    FROM public.coin_promotion_tiers t
    WHERE upper(t.country_code) = v_country
      AND t.effective_from <= now()
      AND (t.effective_to IS NULL OR t.effective_to > now())
    ORDER BY t.tuner_step_order ASC, t.is_active DESC, t.effective_from DESC, t.created_at DESC
  )
  SELECT
    coalesce(jsonb_agg(jsonb_build_object(
      'id', er.id,
      'country_code', er.country_code,
      'tuner_step_order', er.tuner_step_order,
      'click_price_fiat', er.click_price_fiat,
      'click_coin_cost', CASE WHEN er.is_active THEN er.click_coin_cost ELSE NULL END,
      'refresh_interval_hours', CASE
        WHEN er.is_active THEN er.refresh_interval_hours
        WHEN er.tuner_step_order = 1 THEN 48
        WHEN er.click_price_fiat = 1000 THEN 1
        ELSE NULL
      END,
      'tier_code', er.tier_code,
      'tier_label', er.tier_label,
      'ring_key', er.ring_key,
      'banner_label', er.banner_label,
      'is_active', (er.is_active AND er.effective_from <= now() AND (er.effective_to IS NULL OR er.effective_to > now()))
    ) ORDER BY er.tuner_step_order ASC, er.click_price_fiat ASC), '[]'::jsonb),
    count(*) FILTER (WHERE er.is_active AND er.effective_from <= now() AND (er.effective_to IS NULL OR er.effective_to > now()))
  INTO v_tiers, v_active_count
  FROM effective_rows er;

  RETURN jsonb_build_object(
    'country_code', v_country,
    'currency_code', v_rate.currency_code,
    'currency_symbol', v_rate.currency_symbol,
    'price_per_coin', v_rate.price_per_coin,
    'promotions_enabled', coalesce(v_rate.promotions_enabled, false),
    'requires_country_confirmation', false,
    'configured_active_count', v_active_count,
    'tiers', v_tiers
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_promotion_tuner_config(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_promotion_tuner_config(text) TO authenticated;

-- 4. Preserve strict OWNER_REQUIRED check on single-tier upsert & handle step/price deduplication safely
CREATE OR REPLACE FUNCTION public.admin_upsert_coin_promotion_tier(
  p_country_code text,
  p_click_price_fiat numeric,
  p_tuner_step_order integer,
  p_click_coin_cost integer,
  p_refresh_interval_hours integer,
  p_tier_code text,
  p_tier_label text,
  p_ring_key text,
  p_banner_label text,
  p_is_active boolean,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner_id uuid := auth.uid();
  v_actor_id uuid;
  v_country text := upper(nullif(btrim(coalesce(p_country_code, '')), ''));
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_prev public.coin_promotion_tiers;
  v_new public.coin_promotion_tiers;
  v_banner text;
  v_tier_code text;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can configure listing promotion tiers';
  END IF;
  IF v_country IS NULL THEN
    RAISE EXCEPTION 'COUNTRY_CODE_REQUIRED';
  END IF;
  IF p_click_price_fiat IS NULL OR p_click_price_fiat <= 0 THEN
    RAISE EXCEPTION 'INVALID_CLICK_PRICE_FIAT';
  END IF;
  IF coalesce(p_is_active, false) AND (p_click_coin_cost IS NULL OR p_click_coin_cost <= 0 OR p_refresh_interval_hours IS NULL OR p_refresh_interval_hours < 1) THEN
    RAISE EXCEPTION 'TIER_CONFIGURATION_INCOMPLETE: Active tiers require both a positive click_coin_cost and refresh_interval_hours';
  END IF;
  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  v_actor_id := coalesce(
    v_owner_id,
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1),
    (SELECT user_id FROM public.user_roles WHERE role = 'admin' LIMIT 1)
  );

  SELECT * INTO v_prev
  FROM public.coin_promotion_tiers
  WHERE upper(country_code) = v_country
    AND effective_to IS NULL
    AND (click_price_fiat = p_click_price_fiat OR (p_tuner_step_order IS NOT NULL AND tuner_step_order = p_tuner_step_order))
  ORDER BY (click_price_fiat = p_click_price_fiat) DESC, created_at DESC
  LIMIT 1
  FOR UPDATE;

  -- Close any open row(s) colliding on click_price_fiat or tuner_step_order for this country
  UPDATE public.coin_promotion_tiers
  SET is_active = false,
      effective_to = now(),
      updated_by = v_actor_id,
      updated_at = now()
  WHERE upper(country_code) = v_country
    AND effective_to IS NULL
    AND (click_price_fiat = p_click_price_fiat OR (p_tuner_step_order IS NOT NULL AND tuner_step_order = p_tuner_step_order));

  v_tier_code := coalesce(nullif(btrim(p_tier_code), ''), v_prev.tier_code, 'entry_promotion');
  v_banner := CASE
    WHEN p_banner_label IS NOT NULL THEN btrim(p_banner_label)
    ELSE coalesce(v_prev.banner_label, '')
  END;

  INSERT INTO public.coin_promotion_tiers (
    country_code, tuner_step_order, click_price_fiat, click_coin_cost, refresh_interval_hours,
    tier_code, tier_label, ring_key, banner_label, is_active, effective_from, effective_to, updated_by
  ) VALUES (
    v_country,
    coalesce(p_tuner_step_order, v_prev.tuner_step_order, 1),
    p_click_price_fiat,
    p_click_coin_cost,
    p_refresh_interval_hours,
    v_tier_code,
    coalesce(nullif(btrim(p_tier_label), ''), v_prev.tier_label, 'Entry Promotion'),
    coalesce(nullif(btrim(p_ring_key), ''), v_prev.ring_key, 'none'),
    v_banner,
    coalesce(p_is_active, false),
    now(),
    NULL,
    v_actor_id
  )
  RETURNING * INTO v_new;

  IF v_actor_id IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_actor_id,
      'upsert_coin_promotion_tier',
      'coin_promotion_tiers',
      v_new.id::text,
      to_jsonb(v_prev),
      to_jsonb(v_new),
      v_reason
    );
  END IF;

  RETURN to_jsonb(v_new);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_upsert_coin_promotion_tier(text, numeric, integer, integer, integer, text, text, text, text, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_upsert_coin_promotion_tier(text, numeric, integer, integer, integer, text, text, text, text, boolean, text) TO authenticated;

-- 5. Atomic, repeatable, owner-only bulk 20-step configuration RPC
CREATE OR REPLACE FUNCTION public.admin_configure_promotion_tuner_tiers(
  p_country_code text,
  p_tiers jsonb,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner_id uuid := auth.uid();
  v_actor_id uuid;
  v_country text := upper(nullif(btrim(coalesce(p_country_code, '')), ''));
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_item jsonb;
  v_step int;
  v_fiat numeric(12, 2);
  v_coins int;
  v_refresh int;
  v_tier_code text;
  v_tier_label text;
  v_ring_key text;
  v_banner_label text;
  v_is_active boolean;
  v_steps_seen int[] := ARRAY[]::int[];
  v_fiats_seen numeric[] := ARRAY[]::numeric[];
  v_existing public.coin_promotion_tiers;
  v_new public.coin_promotion_tiers;
  v_updated_count int := 0;
  v_unchanged_count int := 0;
  v_changes jsonb := '[]'::jsonb;
  v_result_tiers jsonb := '[]'::jsonb;
BEGIN
  -- Owner-only authorization (never bypassed)
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can configure listing promotion tiers';
  END IF;

  IF v_country IS NULL THEN
    RAISE EXCEPTION 'COUNTRY_CODE_REQUIRED';
  END IF;

  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Provide an audit reason of at least 5 characters';
  END IF;

  IF p_tiers IS NULL OR jsonb_typeof(p_tiers) <> 'array' OR jsonb_array_length(p_tiers) <> 20 THEN
    RAISE EXCEPTION 'INVALID_TIER_BATCH: Promotion tuner requires an array of exactly 20 step configurations';
  END IF;

  -- Pass 1: Validate all 20 records strictly BEFORE writing anything (all-or-nothing atomicity)
  FOR v_item IN SELECT value FROM jsonb_array_elements(p_tiers)
  LOOP
    v_step := (v_item->>'tuner_step_order')::int;
    v_fiat := (v_item->>'click_price_fiat')::numeric(12, 2);
    v_coins := NULLIF(btrim(coalesce(v_item->>'click_coin_cost', '')), '')::int;
    v_refresh := NULLIF(btrim(coalesce(v_item->>'refresh_interval_hours', '')), '')::int;
    v_tier_code := nullif(btrim(coalesce(v_item->>'tier_code', '')), '');
    v_tier_label := nullif(btrim(coalesce(v_item->>'tier_label', '')), '');
    v_ring_key := coalesce(nullif(btrim(coalesce(v_item->>'ring_key', '')), ''), 'none');
    v_banner_label := btrim(coalesce(v_item->>'banner_label', ''));
    v_is_active := coalesce((v_item->>'is_active')::boolean, true);

    IF v_step IS NULL OR v_step < 1 OR v_step > 20 THEN
      RAISE EXCEPTION 'INVALID_TUNER_STEP_ORDER: Step order must be between 1 and 20';
    END IF;
    IF v_step = ANY(v_steps_seen) THEN
      RAISE EXCEPTION 'DUPLICATE_TUNER_STEP_ORDER: Duplicate step %', v_step;
    END IF;
    v_steps_seen := array_append(v_steps_seen, v_step);

    IF v_fiat IS NULL OR v_fiat <= 0 THEN
      RAISE EXCEPTION 'INVALID_CLICK_PRICE_FIAT: Step % must have positive fiat price', v_step;
    END IF;
    IF v_fiat = ANY(v_fiats_seen) THEN
      RAISE EXCEPTION 'DUPLICATE_CLICK_PRICE_FIAT: Duplicate fiat price %', v_fiat;
    END IF;
    v_fiats_seen := array_append(v_fiats_seen, v_fiat);

    IF v_is_active AND (v_coins IS NULL OR v_coins <= 0 OR v_refresh IS NULL OR v_refresh < 1 OR v_refresh > 720) THEN
      RAISE EXCEPTION 'TIER_CONFIGURATION_INCOMPLETE: Active step % requires positive click_coin_cost and refresh_interval_hours (1..720)', v_step;
    END IF;

    IF v_tier_code IS NULL OR v_tier_label IS NULL THEN
      RAISE EXCEPTION 'TIER_METADATA_REQUIRED: Step % requires tier_code and tier_label', v_step;
    END IF;

    IF v_ring_key NOT IN ('none', 'classic_gold', 'brushed_gold', 'champagne_gold', 'rose_gold', 'platinum', 'gold_dark', 'double_gold', 'engraved_gold') THEN
      RAISE EXCEPTION 'INVALID_RING_KEY: Invalid ring_key % on step %', v_ring_key, v_step;
    END IF;
  END LOOP;

  FOR v_step IN 1..20 LOOP
    IF NOT (v_step = ANY(v_steps_seen)) THEN
      RAISE EXCEPTION 'MISSING_TUNER_STEP_ORDER: Step % is missing from batch', v_step;
    END IF;
  END LOOP;

  v_actor_id := coalesce(
    v_owner_id,
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1),
    (SELECT user_id FROM public.user_roles WHERE role = 'admin' LIMIT 1)
  );

  -- Pass 2: Idempotently update only changed steps inside this single transaction
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(p_tiers)
    ORDER BY (value->>'tuner_step_order')::int ASC
  LOOP
    v_step := (v_item->>'tuner_step_order')::int;
    v_fiat := (v_item->>'click_price_fiat')::numeric(12, 2);
    v_coins := NULLIF(btrim(coalesce(v_item->>'click_coin_cost', '')), '')::int;
    v_refresh := NULLIF(btrim(coalesce(v_item->>'refresh_interval_hours', '')), '')::int;
    v_tier_code := btrim(v_item->>'tier_code');
    v_tier_label := btrim(v_item->>'tier_label');
    v_ring_key := coalesce(nullif(btrim(coalesce(v_item->>'ring_key', '')), ''), 'none');
    v_banner_label := btrim(coalesce(v_item->>'banner_label', ''));
    v_is_active := coalesce((v_item->>'is_active')::boolean, true);

    SELECT * INTO v_existing
    FROM public.coin_promotion_tiers
    WHERE upper(country_code) = v_country
      AND tuner_step_order = v_step
      AND effective_to IS NULL
    LIMIT 1
    FOR UPDATE;

    IF v_existing.id IS NOT NULL
      AND v_existing.click_price_fiat = v_fiat
      AND v_existing.click_coin_cost IS NOT DISTINCT FROM v_coins
      AND v_existing.refresh_interval_hours IS NOT DISTINCT FROM v_refresh
      AND v_existing.tier_code = v_tier_code
      AND v_existing.tier_label = v_tier_label
      AND v_existing.ring_key = v_ring_key
      AND v_existing.banner_label = v_banner_label
      AND v_existing.is_active = v_is_active
    THEN
      v_unchanged_count := v_unchanged_count + 1;
      v_result_tiers := v_result_tiers || jsonb_build_array(to_jsonb(v_existing));
    ELSE
      UPDATE public.coin_promotion_tiers
      SET is_active = false,
          effective_to = now(),
          updated_by = v_actor_id,
          updated_at = now()
      WHERE upper(country_code) = v_country
        AND effective_to IS NULL
        AND (tuner_step_order = v_step OR click_price_fiat = v_fiat);

      INSERT INTO public.coin_promotion_tiers (
        country_code, tuner_step_order, click_price_fiat, click_coin_cost, refresh_interval_hours,
        tier_code, tier_label, ring_key, banner_label, is_active, effective_from, effective_to, updated_by
      ) VALUES (
        v_country, v_step, v_fiat, v_coins, v_refresh,
        v_tier_code, v_tier_label, v_ring_key, v_banner_label, v_is_active, now(), NULL, v_actor_id
      )
      RETURNING * INTO v_new;

      v_updated_count := v_updated_count + 1;
      v_changes := v_changes || jsonb_build_array(jsonb_build_object(
        'step', v_step,
        'previous_id', v_existing.id,
        'new_id', v_new.id
      ));
      v_result_tiers := v_result_tiers || jsonb_build_array(to_jsonb(v_new));
    END IF;
  END LOOP;

  IF v_actor_id IS NOT NULL AND v_updated_count > 0 THEN
    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_actor_id,
      'configure_promotion_tuner_tiers',
      'coin_promotion_tiers',
      v_country || ':1..20',
      jsonb_build_object('country_code', v_country, 'updated_count', v_updated_count, 'changes', v_changes),
      jsonb_build_object('country_code', v_country, 'total_steps', 20, 'active_count', 20),
      v_reason
    );
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'country_code', v_country,
    'total_steps', 20,
    'updated_count', v_updated_count,
    'unchanged_count', v_unchanged_count,
    'tiers', v_result_tiers
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_configure_promotion_tuner_tiers(text, jsonb, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_configure_promotion_tuner_tiers(text, jsonb, text) TO authenticated;
