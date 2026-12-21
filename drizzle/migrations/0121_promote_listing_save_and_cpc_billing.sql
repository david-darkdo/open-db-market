-- ============================================================
-- Zitro Market — Final Economy Activation (Part 4 & Part 5 Boundary)
-- Migration 0121:
--   1. Promote Listing persistence (listing_promotions table + lifecycle:
--      draft, saved, active, paused, exhausted, expired, terminated).
--   2. Save action (persists selected step + pricing snapshot WITHOUT deducting coins).
--   3. Activate / Pause actions (immediately updates listings.is_promoted,
--      listings.visibility_tier, visibility_multiplier, quota_paused_at,
--      and listing_refresh_schedules interval).
--   4. Pay-Per-Click billing engine (promotion_click_events + atomic FIFO
--      debit_coins ledger transaction + duplicate/bot/owner protection +
--      automatic budget exhaustion & return to free entitlement).
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0120)
-- ============================================================

CREATE TABLE IF NOT EXISTS public.listing_promotions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  item_kind text NOT NULL DEFAULT 'product' CHECK (item_kind IN ('product', 'service')),
  listing_id uuid NULL REFERENCES public.listings(id) ON DELETE CASCADE,
  service_id uuid NULL REFERENCES public.services(id) ON DELETE CASCADE,
  tier_id uuid NOT NULL REFERENCES public.coin_promotion_tiers(id),
  country_code text NOT NULL,
  tuner_step_order integer NOT NULL CHECK (tuner_step_order BETWEEN 1 AND 20),
  click_price_fiat numeric(12, 2) NOT NULL CHECK (click_price_fiat > 0),
  click_coin_cost integer NOT NULL CHECK (click_coin_cost > 0),
  refresh_interval_hours integer NOT NULL CHECK (refresh_interval_hours >= 1 AND refresh_interval_hours <= 720),
  tier_code text NOT NULL,
  tier_label text NOT NULL,
  ring_key text NOT NULL,
  banner_label text NOT NULL DEFAULT '',
  status text NOT NULL DEFAULT 'saved' CHECK (
    status IN ('draft', 'saved', 'active', 'paused', 'exhausted', 'expired', 'terminated')
  ),
  budget_coins integer NOT NULL DEFAULT 0 CHECK (budget_coins >= 0),
  spent_coins integer NOT NULL DEFAULT 0 CHECK (spent_coins >= 0),
  clicks_charged_count integer NOT NULL DEFAULT 0 CHECK (clicks_charged_count >= 0),
  pricing_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  activated_at timestamptz NULL,
  paused_at timestamptz NULL,
  exhausted_at timestamptz NULL,
  terminated_at timestamptz NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT listing_promotions_target_check CHECK (
    (item_kind = 'product' AND listing_id IS NOT NULL AND service_id IS NULL)
    OR (item_kind = 'service' AND service_id IS NOT NULL AND listing_id IS NULL)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_listing_promotions_open_product
  ON public.listing_promotions (listing_id)
  WHERE listing_id IS NOT NULL AND status IN ('draft', 'saved', 'active', 'paused');

CREATE UNIQUE INDEX IF NOT EXISTS uq_listing_promotions_open_service
  ON public.listing_promotions (service_id)
  WHERE service_id IS NOT NULL AND status IN ('draft', 'saved', 'active', 'paused');

CREATE INDEX IF NOT EXISTS idx_listing_promotions_seller
  ON public.listing_promotions (seller_id, status, updated_at DESC);

ALTER TABLE public.listing_promotions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Owner or seller can view own promotions" ON public.listing_promotions;
CREATE POLICY "Owner or seller can view own promotions"
  ON public.listing_promotions
  FOR SELECT
  USING (user_id = auth.uid() OR public.is_owner() OR public.is_support_reader());

-- Immutable Click Billing Event Table
CREATE TABLE IF NOT EXISTS public.promotion_click_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  promotion_id uuid NOT NULL REFERENCES public.listing_promotions(id) ON DELETE CASCADE,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  item_kind text NOT NULL DEFAULT 'product' CHECK (item_kind IN ('product', 'service')),
  listing_id uuid NULL REFERENCES public.listings(id) ON DELETE CASCADE,
  service_id uuid NULL REFERENCES public.services(id) ON DELETE CASCADE,
  actor_user_id uuid NULL REFERENCES public.profiles(id) ON DELETE SET NULL,
  session_id text NULL,
  click_kind text NOT NULL DEFAULT 'card_click',
  click_coin_cost integer NOT NULL DEFAULT 0,
  coins_charged integer NOT NULL DEFAULT 0,
  status text NOT NULL CHECK (
    status IN ('charged', 'deduped', 'owner_excluded', 'bot_filtered', 'insufficient_balance', 'budget_exhausted')
  ),
  coin_transaction_id uuid NULL REFERENCES public.coin_transactions(id) ON DELETE SET NULL,
  idempotency_key text NULL UNIQUE,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_promotion_click_dedupe
  ON public.promotion_click_events (promotion_id, session_id, status, created_at DESC)
  WHERE session_id IS NOT NULL;

ALTER TABLE public.promotion_click_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Seller or owner can view promotion click events" ON public.promotion_click_events;
CREATE POLICY "Seller or owner can view promotion click events"
  ON public.promotion_click_events
  FOR SELECT
  USING (
    public.owns_seller(seller_id)
    OR public.is_owner()
    OR public.is_support_reader()
  );

-- 1. Read seller promotions + listings for Wallet Promote Listing panel
CREATE OR REPLACE FUNCTION public.get_my_listing_promotions()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_seller public.sellers;
  v_promotions jsonb := '[]'::jsonb;
  v_items jsonb := '[]'::jsonb;
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id LIMIT 1;
  IF v_seller.id IS NULL THEN
    RETURN jsonb_build_object('has_seller', false, 'seller_id', null, 'items', '[]'::jsonb, 'promotions', '[]'::jsonb);
  END IF;

  IF v_seller.mode = 'service' THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', sv.id,
      'kind', 'service',
      'title', sv.title,
      'slug', sv.slug,
      'status', sv.status,
      'is_public_active', (sv.status = 'published' AND sv.quota_paused_at IS NULL),
      'is_promoted', sv.is_promoted,
      'promotion_tier_step', sv.promotion_tier_step
    ) ORDER BY (sv.quota_paused_at IS NULL) DESC, sv.created_at ASC), '[]'::jsonb)
    INTO v_items
    FROM public.services sv
    WHERE sv.seller_id = v_seller.id AND sv.status IN ('published', 'draft');
  ELSE
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', l.id,
      'kind', 'product',
      'title', l.title,
      'slug', l.slug,
      'status', l.status,
      'is_public_active', (l.status = 'published' AND l.quota_paused_at IS NULL),
      'is_promoted', l.is_promoted,
      'promotion_tier_step', l.promotion_tier_step
    ) ORDER BY (l.quota_paused_at IS NULL) DESC, l.created_at ASC), '[]'::jsonb)
    INTO v_items
    FROM public.listings l
    WHERE l.seller_id = v_seller.id AND l.status IN ('published', 'draft');
  END IF;

  SELECT coalesce(jsonb_agg(to_jsonb(lp) ORDER BY lp.updated_at DESC), '[]'::jsonb)
  INTO v_promotions
  FROM public.listing_promotions lp
  WHERE lp.seller_id = v_seller.id
    AND lp.status IN ('draft', 'saved', 'active', 'paused', 'exhausted');

  RETURN jsonb_build_object(
    'has_seller', true,
    'seller_id', v_seller.id,
    'mode', v_seller.mode,
    'items', v_items,
    'promotions', v_promotions
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_listing_promotions() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_listing_promotions() TO authenticated;

-- 2. Save Promote Listing Configuration (ZERO Coin deduction on Save!)
CREATE OR REPLACE FUNCTION public.save_listing_promotion_config(
  p_listing_id uuid,
  p_tuner_step_order integer,
  p_country_code text DEFAULT NULL,
  p_service_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_seller public.sellers;
  v_wallet public.wallets;
  v_tier public.coin_promotion_tiers;
  v_country text;
  v_item_kind text;
  v_item_seller_id uuid;
  v_existing public.listing_promotions;
  v_saved public.listing_promotions;
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  IF (p_listing_id IS NULL AND p_service_id IS NULL) OR (p_listing_id IS NOT NULL AND p_service_id IS NOT NULL) THEN
    RAISE EXCEPTION 'TARGET_LISTING_REQUIRED: Provide either a product listing ID or service ID';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id FOR UPDATE;
  IF v_seller.id IS NULL THEN
    RAISE EXCEPTION 'SELLER_REQUIRED: Create your showroom before saving a listing promotion';
  END IF;
  IF v_seller.status <> 'active' THEN
    RAISE EXCEPTION 'SELLER_SUSPENDED';
  END IF;

  PERFORM public.get_or_create_wallet(v_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_user_id;
  IF v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE: Wallet status is %', v_wallet.status;
  END IF;

  IF p_listing_id IS NOT NULL THEN
    v_item_kind := 'product';
    SELECT seller_id INTO v_item_seller_id FROM public.listings WHERE id = p_listing_id;
  ELSE
    v_item_kind := 'service';
    SELECT seller_id INTO v_item_seller_id FROM public.services WHERE id = p_service_id;
  END IF;

  IF v_item_seller_id IS NULL OR v_item_seller_id <> v_seller.id THEN
    RAISE EXCEPTION 'FORBIDDEN: Listing does not belong to your showroom';
  END IF;

  v_country := upper(nullif(btrim(coalesce(p_country_code, v_wallet.billing_country_code, v_seller.country_code, 'NG')), ''));

  SELECT * INTO v_tier
  FROM public.coin_promotion_tiers
  WHERE upper(country_code) = v_country
    AND tuner_step_order = p_tuner_step_order
    AND is_active = true
    AND effective_from <= now()
    AND (effective_to IS NULL OR effective_to > now())
  LIMIT 1;

  IF v_tier.id IS NULL OR v_tier.click_coin_cost IS NULL OR v_tier.refresh_interval_hours IS NULL THEN
    RAISE EXCEPTION 'PROMOTION_TIER_UNAVAILABLE: Step % is not configured or active for %', p_tuner_step_order, v_country;
  END IF;

  IF v_item_kind = 'product' THEN
    SELECT * INTO v_existing FROM public.listing_promotions
    WHERE listing_id = p_listing_id AND status IN ('draft', 'saved', 'active', 'paused')
    FOR UPDATE;
  ELSE
    SELECT * INTO v_existing FROM public.listing_promotions
    WHERE service_id = p_service_id AND status IN ('draft', 'saved', 'active', 'paused')
    FOR UPDATE;
  END IF;

  IF v_existing.id IS NOT NULL THEN
    UPDATE public.listing_promotions
    SET tier_id = v_tier.id,
        country_code = v_country,
        tuner_step_order = v_tier.tuner_step_order,
        click_price_fiat = v_tier.click_price_fiat,
        click_coin_cost = v_tier.click_coin_cost,
        refresh_interval_hours = v_tier.refresh_interval_hours,
        tier_code = v_tier.tier_code,
        tier_label = v_tier.tier_label,
        ring_key = v_tier.ring_key,
        banner_label = v_tier.banner_label,
        status = CASE WHEN v_existing.status = 'active' THEN 'active' ELSE 'saved' END,
        pricing_snapshot = to_jsonb(v_tier),
        updated_at = now()
    WHERE id = v_existing.id
    RETURNING * INTO v_saved;
  ELSE
    INSERT INTO public.listing_promotions (
      seller_id, user_id, item_kind, listing_id, service_id, tier_id, country_code,
      tuner_step_order, click_price_fiat, click_coin_cost, refresh_interval_hours,
      tier_code, tier_label, ring_key, banner_label, status, budget_coins, pricing_snapshot
    ) VALUES (
      v_seller.id, v_user_id, v_item_kind, p_listing_id, p_service_id, v_tier.id, v_country,
      v_tier.tuner_step_order, v_tier.click_price_fiat, v_tier.click_coin_cost, v_tier.refresh_interval_hours,
      v_tier.tier_code, v_tier.tier_label, v_tier.ring_key, v_tier.banner_label, 'saved', 0, to_jsonb(v_tier)
    )
    RETURNING * INTO v_saved;
  END IF;

  -- If already active, keep listing promotion tier metadata synced immediately
  IF v_saved.status = 'active' THEN
    IF v_item_kind = 'product' THEN
      UPDATE public.listings SET promotion_tier_step = v_saved.tuner_step_order WHERE id = p_listing_id;
      PERFORM public.reconcile_seller_quota_states(v_seller.id);
    ELSE
      UPDATE public.services SET promotion_tier_step = v_saved.tuner_step_order WHERE id = p_service_id;
      PERFORM public.reconcile_seller_quota_states(v_seller.id);
    END IF;
  END IF;

  RETURN jsonb_build_object('success', true, 'promotion', to_jsonb(v_saved), 'coins_deducted', 0);
END;
$function$;

REVOKE ALL ON FUNCTION public.save_listing_promotion_config(uuid, integer, text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_listing_promotion_config(uuid, integer, text, uuid) TO authenticated;

-- 3. Activate Promotion with Coin Budget -> Updates public visibility entitlement & refresh immediately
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

  PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);

  RETURN jsonb_build_object('success', true, 'promotion', to_jsonb(v_promo));
END;
$function$;

REVOKE ALL ON FUNCTION public.activate_listing_promotion(uuid, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.activate_listing_promotion(uuid, integer) TO authenticated;

-- 4. Pause Promotion -> Reverts listing cleanly to seller's free entitlement if excess
CREATE OR REPLACE FUNCTION public.pause_listing_promotion(p_promotion_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_promo public.listing_promotions;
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

  PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);
  RETURN jsonb_build_object('success', true, 'promotion', to_jsonb(v_promo));
END;
$function$;

REVOKE ALL ON FUNCTION public.pause_listing_promotion(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.pause_listing_promotion(uuid) TO authenticated;

-- 5. Qualifying Pay-Per-Click Billing Engine (Atomic, Idempotent, Bot & Owner Safe)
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
BEGIN
  IF p_listing_id IS NULL THEN
    RETURN jsonb_build_object('charged', false, 'status', 'no_listing');
  END IF;

  -- Check idempotency key first before touching any state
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

  -- 1. Bot protection
  IF coalesce(p_is_bot, false) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'bot_filtered', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'bot_filtered', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  -- 2. Owner self-click exclusion
  IF v_actor IS NOT NULL AND v_seller.owner_id = v_actor THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'owner_excluded', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'owner_excluded', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  -- 3. Session duplicate-click dedupe (30-minute window per session + promotion)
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

  -- 4. Budget exhaustion check
  IF v_promo.spent_coins + v_promo.click_coin_cost > v_promo.budget_coins THEN
    UPDATE public.listing_promotions
    SET status = 'exhausted', exhausted_at = now(), updated_at = now()
    WHERE id = v_promo.id;

    PERFORM set_config('app.in_quota_reconciliation', 'true', true);
    UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
    PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);

    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'budget_exhausted', v_idem
    ) RETURNING * INTO v_event;

    RETURN jsonb_build_object('charged', false, 'status', 'budget_exhausted', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  -- 5. Wallet spendability check & atomic FIFO debit + ledger double-entry
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_promo.user_id FOR UPDATE;
  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);
  IF v_wallet.id IS NULL OR v_wallet.status <> 'active' OR v_spendable < v_promo.click_coin_cost THEN
    UPDATE public.listing_promotions SET status = 'paused', paused_at = now(), updated_at = now() WHERE id = v_promo.id;
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);
    UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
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

  -- Use trusted backend GUC only within this validated click billing transaction to invoke debit_coins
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
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);
    UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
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

REVOKE ALL ON FUNCTION public.record_qualifying_promotion_click(uuid, text, text, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_qualifying_promotion_click(uuid, text, text, text, boolean) TO anon, authenticated;
