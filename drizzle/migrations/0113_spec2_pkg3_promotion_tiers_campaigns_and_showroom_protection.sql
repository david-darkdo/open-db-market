-- ============================================================
-- Zitro Market — Spec 2 Package 3
-- Migration 0113: Promotion Tiers (₦50-₦1,000), Campaign Rules & Quotes,
-- Existing Customer Protection (Keep Showroom Active), Notification URL Cleanup
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0112)
-- ============================================================

-- 1. Country-aware Listing Promotion Tuner Tiers (₦50 to ₦1,000 in ₦50 steps = 20 steps for NG)
-- Unapproved click coin costs & intermediate intervals remain NULL / is_active = false until Owner activation.
CREATE TABLE IF NOT EXISTS public.coin_promotion_tiers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country_code text NOT NULL REFERENCES public.countries(code),
  tuner_step_order integer NOT NULL CHECK (tuner_step_order >= 1),
  click_price_fiat numeric(12, 2) NOT NULL CHECK (click_price_fiat > 0),
  click_coin_cost integer CHECK (click_coin_cost IS NULL OR click_coin_cost > 0),
  refresh_interval_hours integer CHECK (refresh_interval_hours IS NULL OR (refresh_interval_hours >= 1 AND refresh_interval_hours <= 720)),
  tier_code text NOT NULL,
  tier_label text NOT NULL,
  ring_key text NOT NULL CHECK (ring_key IN (
    'classic_gold', 'brushed_gold', 'champagne_gold', 'rose_gold',
    'platinum', 'gold_dark', 'double_gold', 'engraved_gold'
  )),
  banner_label text NOT NULL DEFAULT 'Promoted Listing',
  is_active boolean NOT NULL DEFAULT false,
  effective_from timestamptz NOT NULL DEFAULT now(),
  effective_to timestamptz,
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_promotion_tiers_active_requires_config CHECK (
    is_active = false OR (click_coin_cost IS NOT NULL AND refresh_interval_hours IS NOT NULL)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_coin_promotion_tiers_open
  ON public.coin_promotion_tiers (country_code, click_price_fiat)
  WHERE effective_to IS NULL;

CREATE INDEX IF NOT EXISTS idx_coin_promotion_tiers_lookup
  ON public.coin_promotion_tiers (country_code, is_active, tuner_step_order)
  WHERE effective_to IS NULL;

ALTER TABLE public.coin_promotion_tiers ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Anyone can view active effective promotion tiers" ON public.coin_promotion_tiers;
CREATE POLICY "Anyone can view active effective promotion tiers"
  ON public.coin_promotion_tiers
  FOR SELECT
  USING (
    (
      is_active = true
      AND effective_from <= now()
      AND (effective_to IS NULL OR effective_to > now())
    )
    OR public.is_owner()
    OR public.is_support_reader()
  );

DROP POLICY IF EXISTS "Owner can manage promotion tiers" ON public.coin_promotion_tiers;
CREATE POLICY "Owner can manage promotion tiers"
  ON public.coin_promotion_tiers
  FOR ALL
  USING (public.is_owner())
  WITH CHECK (public.is_owner());

-- Seed 20 Nigeria promotion tuner steps (₦50..₦1,000 in ₦50 steps, including ₦850 & ₦900)
-- Locked endpoints: ₦50 = 48h, ₦1,000 = 1h. Intermediate intervals & coin click costs await Owner activation.
INSERT INTO public.coin_promotion_tiers (
  country_code, tuner_step_order, click_price_fiat, click_coin_cost, refresh_interval_hours,
  tier_code, tier_label, ring_key, banner_label, is_active
)
SELECT
  'NG',
  s.step_num,
  (s.step_num * 50)::numeric(12, 2),
  NULL::integer,
  CASE
    WHEN s.step_num = 1 THEN 48
    WHEN s.step_num = 20 THEN 1
    ELSE NULL::integer
  END,
  CASE
    WHEN s.step_num <= 5 THEN 'classic_gold_boost'
    WHEN s.step_num <= 10 THEN 'engraved_gold_priority'
    WHEN s.step_num <= 15 THEN 'rose_gold_featured'
    ELSE 'imperial_gold_spotlight'
  END,
  CASE
    WHEN s.step_num <= 5 THEN 'Classic Boost'
    WHEN s.step_num <= 10 THEN 'Engraved Priority'
    WHEN s.step_num <= 15 THEN 'Rose Gold Featured'
    ELSE 'Imperial Spotlight'
  END,
  CASE
    WHEN s.step_num <= 5 THEN 'classic_gold'
    WHEN s.step_num <= 10 THEN 'engraved_gold'
    WHEN s.step_num <= 15 THEN 'rose_gold'
    ELSE 'gold_dark'
  END,
  CASE
    WHEN s.step_num <= 5 THEN 'Promoted Listing'
    WHEN s.step_num <= 10 THEN 'Priority Discovery'
    WHEN s.step_num <= 15 THEN 'Featured Placement'
    ELSE 'Top Discovery Spotlight'
  END,
  false
FROM generate_series(1, 20) AS s(step_num)
ON CONFLICT DO NOTHING;

-- Authenticated read RPC for the Wallet Listing Promotion Tuner UI:
-- Returns the visual step scale without fabricating unapproved coin costs or intermediate intervals.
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

  SELECT
    coalesce(jsonb_agg(jsonb_build_object(
      'id', t.id,
      'country_code', t.country_code,
      'tuner_step_order', t.tuner_step_order,
      'click_price_fiat', t.click_price_fiat,
      'click_coin_cost', CASE WHEN t.is_active THEN t.click_coin_cost ELSE NULL END,
      'refresh_interval_hours', CASE
        WHEN t.is_active THEN t.refresh_interval_hours
        WHEN t.tuner_step_order = 1 THEN 48
        WHEN t.click_price_fiat = 1000 THEN 1
        ELSE NULL
      END,
      'tier_code', t.tier_code,
      'tier_label', t.tier_label,
      'ring_key', t.ring_key,
      'banner_label', t.banner_label,
      'is_active', (t.is_active AND t.effective_from <= now() AND (t.effective_to IS NULL OR t.effective_to > now()))
    ) ORDER BY t.tuner_step_order ASC, t.click_price_fiat ASC), '[]'::jsonb),
    count(*) FILTER (WHERE t.is_active AND t.effective_from <= now() AND (t.effective_to IS NULL OR t.effective_to > now()))
  INTO v_tiers, v_active_count
  FROM public.coin_promotion_tiers t
  WHERE upper(t.country_code) = v_country
    AND t.effective_to IS NULL;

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
  v_country text := upper(nullif(btrim(coalesce(p_country_code, '')), ''));
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_prev public.coin_promotion_tiers;
  v_new public.coin_promotion_tiers;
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

  SELECT * INTO v_prev
  FROM public.coin_promotion_tiers
  WHERE upper(country_code) = v_country
    AND click_price_fiat = p_click_price_fiat
    AND effective_to IS NULL
  LIMIT 1
  FOR UPDATE;

  IF v_prev.id IS NOT NULL THEN
    UPDATE public.coin_promotion_tiers
    SET is_active = false,
        effective_to = now(),
        updated_by = v_owner_id,
        updated_at = now()
    WHERE id = v_prev.id;
  END IF;

  INSERT INTO public.coin_promotion_tiers (
    country_code, tuner_step_order, click_price_fiat, click_coin_cost, refresh_interval_hours,
    tier_code, tier_label, ring_key, banner_label, is_active, effective_from, effective_to, updated_by
  ) VALUES (
    v_country,
    coalesce(p_tuner_step_order, v_prev.tuner_step_order, 1),
    p_click_price_fiat,
    p_click_coin_cost,
    p_refresh_interval_hours,
    coalesce(nullif(btrim(p_tier_code), ''), v_prev.tier_code, 'classic_gold_boost'),
    coalesce(nullif(btrim(p_tier_label), ''), v_prev.tier_label, 'Promoted Tier'),
    coalesce(nullif(btrim(p_ring_key), ''), v_prev.ring_key, 'classic_gold'),
    coalesce(nullif(btrim(p_banner_label), ''), v_prev.banner_label, 'Promoted Listing'),
    coalesce(p_is_active, false),
    now(),
    NULL,
    v_owner_id
  )
  RETURNING * INTO v_new;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_owner_id, (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role='owner' AND g.is_active=true LIMIT 1), (SELECT user_id FROM public.user_roles WHERE role='admin' LIMIT 1)),
    'upsert_coin_promotion_tier',
    'coin_promotion_tiers',
    v_new.id::text,
    to_jsonb(v_prev),
    to_jsonb(v_new),
    v_reason
  );

  RETURN to_jsonb(v_new);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_upsert_coin_promotion_tier(text, numeric, integer, integer, integer, text, text, text, text, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_upsert_coin_promotion_tier(text, numeric, integer, integer, integer, text, text, text, text, boolean, text) TO authenticated;

-- 2. Campaign Studio Rules, Server-Generated Quotes, and Gated Campaign Tables
CREATE TABLE IF NOT EXISTS public.coin_campaign_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country_code text NOT NULL REFERENCES public.countries(code),
  objective text NOT NULL CHECK (objective IN ('showroom_promotion', 'product_card_promotion')),
  geo_scope_level text NOT NULL CHECK (geo_scope_level IN ('locality', 'city', 'region', 'country')),
  min_starting_coins_base integer CHECK (min_starting_coins_base IS NULL OR min_starting_coins_base > 0),
  per_product_coins_increment integer NOT NULL DEFAULT 0 CHECK (per_product_coins_increment >= 0),
  max_products_allowed integer NOT NULL DEFAULT 25 CHECK (max_products_allowed >= 1 AND max_products_allowed <= 200),
  click_coin_cost integer CHECK (click_coin_cost IS NULL OR click_coin_cost > 0),
  quote_ttl_minutes integer NOT NULL DEFAULT 30 CHECK (quote_ttl_minutes >= 5 AND quote_ttl_minutes <= 1440),
  is_active boolean NOT NULL DEFAULT false,
  effective_from timestamptz NOT NULL DEFAULT now(),
  effective_to timestamptz,
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_campaign_rules_active_requires_values CHECK (
    is_active = false OR (min_starting_coins_base IS NOT NULL AND click_coin_cost IS NOT NULL)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_coin_campaign_rules_open
  ON public.coin_campaign_rules (country_code, objective, geo_scope_level)
  WHERE effective_to IS NULL;

ALTER TABLE public.coin_campaign_rules ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Anyone can view active effective campaign rules" ON public.coin_campaign_rules;
CREATE POLICY "Anyone can view active effective campaign rules"
  ON public.coin_campaign_rules
  FOR SELECT
  USING (
    (
      is_active = true
      AND effective_from <= now()
      AND (effective_to IS NULL OR effective_to > now())
    )
    OR public.is_owner()
    OR public.is_support_reader()
  );

DROP POLICY IF EXISTS "Owner can manage campaign rules" ON public.coin_campaign_rules;
CREATE POLICY "Owner can manage campaign rules"
  ON public.coin_campaign_rules
  FOR ALL
  USING (public.is_owner())
  WITH CHECK (public.is_owner());

-- Seed unactivated Nigeria campaign rules (both objectives across all 4 geo scopes; zero fabricated multipliers)
INSERT INTO public.coin_campaign_rules (
  country_code, objective, geo_scope_level,
  min_starting_coins_base, per_product_coins_increment, max_products_allowed, click_coin_cost, is_active
)
SELECT 'NG', obj.objective, sc.geo_scope_level, NULL::integer, 0, 25, NULL::integer, false
FROM (VALUES ('showroom_promotion'), ('product_card_promotion')) AS obj(objective)
CROSS JOIN (VALUES ('locality'), ('city'), ('region'), ('country')) AS sc(geo_scope_level)
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION public.admin_upsert_coin_campaign_rule(
  p_country_code text,
  p_objective text,
  p_geo_scope_level text,
  p_min_starting_coins_base integer,
  p_per_product_coins_increment integer,
  p_max_products_allowed integer,
  p_click_coin_cost integer,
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
  v_country text := upper(nullif(btrim(coalesce(p_country_code, '')), ''));
  v_obj text := lower(nullif(btrim(coalesce(p_objective, '')), ''));
  v_scope text := lower(nullif(btrim(coalesce(p_geo_scope_level, '')), ''));
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_prev public.coin_campaign_rules;
  v_new public.coin_campaign_rules;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can configure campaign rules';
  END IF;
  IF v_country IS NULL THEN
    RAISE EXCEPTION 'COUNTRY_CODE_REQUIRED';
  END IF;
  IF v_obj NOT IN ('showroom_promotion', 'product_card_promotion') THEN
    RAISE EXCEPTION 'INVALID_CAMPAIGN_OBJECTIVE';
  END IF;
  IF v_scope NOT IN ('locality', 'city', 'region', 'country') THEN
    RAISE EXCEPTION 'INVALID_GEO_SCOPE_LEVEL';
  END IF;
  IF coalesce(p_is_active, false) AND (p_min_starting_coins_base IS NULL OR p_min_starting_coins_base <= 0 OR p_click_coin_cost IS NULL OR p_click_coin_cost <= 0) THEN
    RAISE EXCEPTION 'CAMPAIGN_RULE_INCOMPLETE: Active campaign rules require positive min_starting_coins_base and click_coin_cost';
  END IF;
  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  SELECT * INTO v_prev
  FROM public.coin_campaign_rules
  WHERE upper(country_code) = v_country
    AND objective = v_obj
    AND geo_scope_level = v_scope
    AND effective_to IS NULL
  LIMIT 1
  FOR UPDATE;

  IF v_prev.id IS NOT NULL THEN
    UPDATE public.coin_campaign_rules
    SET is_active = false,
        effective_to = now(),
        updated_by = v_owner_id,
        updated_at = now()
    WHERE id = v_prev.id;
  END IF;

  INSERT INTO public.coin_campaign_rules (
    country_code, objective, geo_scope_level,
    min_starting_coins_base, per_product_coins_increment, max_products_allowed, click_coin_cost,
    is_active, effective_from, effective_to, updated_by
  ) VALUES (
    v_country, v_obj, v_scope,
    p_min_starting_coins_base,
    greatest(0, coalesce(p_per_product_coins_increment, 0)),
    greatest(1, least(200, coalesce(p_max_products_allowed, 25))),
    p_click_coin_cost,
    coalesce(p_is_active, false),
    now(), NULL, v_owner_id
  )
  RETURNING * INTO v_new;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_owner_id, (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role='owner' AND g.is_active=true LIMIT 1), (SELECT user_id FROM public.user_roles WHERE role='admin' LIMIT 1)),
    'upsert_coin_campaign_rule',
    'coin_campaign_rules',
    v_new.id::text,
    to_jsonb(v_prev),
    to_jsonb(v_new),
    v_reason
  );

  RETURN to_jsonb(v_new);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_upsert_coin_campaign_rule(text, text, text, integer, integer, integer, integer, boolean, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_upsert_coin_campaign_rule(text, text, text, integer, integer, integer, integer, boolean, text) TO authenticated;

CREATE TABLE IF NOT EXISTS public.coin_campaign_quotes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  wallet_id uuid NOT NULL REFERENCES public.wallets(id) ON DELETE CASCADE,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  rule_id uuid NOT NULL REFERENCES public.coin_campaign_rules(id) ON DELETE RESTRICT,
  country_code text NOT NULL REFERENCES public.countries(code),
  objective text NOT NULL CHECK (objective IN ('showroom_promotion', 'product_card_promotion')),
  geo_scope_level text NOT NULL CHECK (geo_scope_level IN ('locality', 'city', 'region', 'country')),
  target_country_code text NOT NULL REFERENCES public.countries(code),
  target_region_id uuid REFERENCES public.regions(id),
  target_city_id uuid REFERENCES public.cities(id),
  target_locality_id uuid REFERENCES public.geo_localities(id),
  target_category_id uuid NOT NULL REFERENCES public.categories(id),
  product_quantity integer NOT NULL CHECK (product_quantity >= 1),
  selected_listing_ids uuid[] NOT NULL,
  required_starting_coins integer NOT NULL CHECK (required_starting_coins > 0),
  estimated_click_coin_cost integer NOT NULL CHECK (estimated_click_coin_cost > 0),
  pricing_snapshot jsonb NOT NULL,
  quote_hash text NOT NULL,
  status text NOT NULL DEFAULT 'quoted' CHECK (status IN ('quoted', 'launched', 'expired', 'cancelled')),
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_coin_campaign_quotes_user ON public.coin_campaign_quotes (user_id, created_at DESC);

ALTER TABLE public.coin_campaign_quotes ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view their own campaign quotes" ON public.coin_campaign_quotes;
CREATE POLICY "Users can view their own campaign quotes"
  ON public.coin_campaign_quotes
  FOR SELECT
  USING (user_id = auth.uid() OR public.is_owner() OR public.is_support_reader());

CREATE TABLE IF NOT EXISTS public.coin_campaigns (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  wallet_id uuid NOT NULL REFERENCES public.wallets(id) ON DELETE CASCADE,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  quote_id uuid NOT NULL UNIQUE REFERENCES public.coin_campaign_quotes(id) ON DELETE RESTRICT,
  title text,
  objective text NOT NULL CHECK (objective IN ('showroom_promotion', 'product_card_promotion')),
  country_code text NOT NULL REFERENCES public.countries(code),
  geo_scope_level text NOT NULL CHECK (geo_scope_level IN ('locality', 'city', 'region', 'country')),
  target_country_code text NOT NULL REFERENCES public.countries(code),
  target_region_id uuid REFERENCES public.regions(id),
  target_city_id uuid REFERENCES public.cities(id),
  target_locality_id uuid REFERENCES public.geo_localities(id),
  target_category_id uuid NOT NULL REFERENCES public.categories(id),
  product_quantity integer NOT NULL CHECK (product_quantity >= 1),
  budget_coins integer NOT NULL CHECK (budget_coins > 0),
  required_starting_coins integer NOT NULL CHECK (required_starting_coins > 0),
  remaining_budget_coins integer NOT NULL CHECK (remaining_budget_coins >= 0),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'active', 'paused', 'completed', 'cancelled')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.coin_campaign_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  campaign_id uuid NOT NULL REFERENCES public.coin_campaigns(id) ON DELETE CASCADE,
  listing_id uuid NOT NULL REFERENCES public.listings(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (campaign_id, listing_id)
);

ALTER TABLE public.coin_campaigns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_campaign_items ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own coin campaigns" ON public.coin_campaigns;
CREATE POLICY "Users can view own coin campaigns"
  ON public.coin_campaigns
  FOR SELECT
  USING (user_id = auth.uid() OR public.is_owner() OR public.is_support_reader());

DROP POLICY IF EXISTS "Users can view own coin campaign items" ON public.coin_campaign_items;
CREATE POLICY "Users can view own coin campaign items"
  ON public.coin_campaign_items
  FOR SELECT
  USING (
    EXISTS (
      SELECT 1 FROM public.coin_campaigns c
      WHERE c.id = coin_campaign_items.campaign_id
        AND (c.user_id = auth.uid() OR public.is_owner() OR public.is_support_reader())
    )
  );

-- Server-side Campaign Quote Engine: validates geo taxonomy, category, owned product quantity/IDs,
-- and refuses to fabricate quotes when Owner has not activated matching campaign rules.
CREATE OR REPLACE FUNCTION public.create_campaign_quote(
  p_objective text,
  p_target_country_code text,
  p_target_region_id uuid DEFAULT NULL,
  p_target_city_id uuid DEFAULT NULL,
  p_target_locality_id uuid DEFAULT NULL,
  p_target_category_id uuid DEFAULT NULL,
  p_product_quantity integer DEFAULT 1,
  p_selected_listing_ids uuid[] DEFAULT ARRAY[]::uuid[]
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_wallet public.wallets;
  v_seller public.sellers;
  v_billing_country text;
  v_rate public.coin_currency_rates;
  v_obj text := lower(nullif(btrim(coalesce(p_objective, '')), ''));
  v_target_country text := upper(nullif(btrim(coalesce(p_target_country_code, '')), ''));
  v_scope text;
  v_rule public.coin_campaign_rules;
  v_valid_count int := 0;
  v_unique_ids uuid[];
  v_required_coins integer;
  v_quote public.coin_campaign_quotes;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED: Sign in to create a campaign quote';
  END IF;

  IF v_obj NOT IN ('showroom_promotion', 'product_card_promotion') THEN
    RAISE EXCEPTION 'INVALID_CAMPAIGN_OBJECTIVE: Select Showroom Promotion or Product Card Promotion';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id AND status = 'active';
  IF v_seller.id IS NULL THEN
    RAISE EXCEPTION 'ACTIVE_SELLER_REQUIRED: An active seller showroom is required to run campaigns';
  END IF;

  PERFORM public.get_or_create_wallet(v_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_user_id;
  v_billing_country := upper(nullif(btrim(coalesce(v_seller.country_code, v_wallet.billing_country_code)), ''));

  IF v_billing_country IS NULL THEN
    RAISE EXCEPTION 'BILLING_COUNTRY_CONFIRMATION_REQUIRED';
  END IF;

  SELECT * INTO v_rate
  FROM public.coin_currency_rates
  WHERE upper(country_code) = v_billing_country
    AND is_active = true
    AND effective_from <= now()
    AND (effective_to IS NULL OR effective_to > now())
  LIMIT 1;

  IF v_rate.id IS NULL OR NOT v_rate.promotions_enabled THEN
    RAISE EXCEPTION 'PROMOTIONS_NOT_ENABLED_IN_COUNTRY: Campaign promotions are not currently enabled in %', v_billing_country;
  END IF;

  -- Validate geography hierarchy strictly
  IF v_target_country IS NULL OR NOT EXISTS (SELECT 1 FROM public.countries WHERE upper(code) = v_target_country AND is_active = true) THEN
    RAISE EXCEPTION 'INVALID_TARGET_COUNTRY: Select an active target country';
  END IF;

  IF p_target_locality_id IS NOT NULL THEN
    IF p_target_city_id IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.geo_localities
      WHERE id = p_target_locality_id AND city_id = p_target_city_id AND is_active = true
    ) THEN
      RAISE EXCEPTION 'INVALID_TARGET_LOCALITY: Selected locality does not match the selected city';
    END IF;
    v_scope := 'locality';
  ELSIF p_target_city_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.cities c
      WHERE c.id = p_target_city_id
        AND upper(c.country_code) = v_target_country
        AND c.is_active = true
        AND (p_target_region_id IS NULL OR c.region_id = p_target_region_id)
    ) THEN
      RAISE EXCEPTION 'INVALID_TARGET_CITY: Selected city does not belong to the chosen country/state';
    END IF;
    v_scope := 'city';
  ELSIF p_target_region_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.regions r
      WHERE r.id = p_target_region_id AND upper(r.country_code) = v_target_country AND r.is_active = true
    ) THEN
      RAISE EXCEPTION 'INVALID_TARGET_REGION: Selected state/region does not belong to the chosen country';
    END IF;
    v_scope := 'region';
  ELSE
    v_scope := 'country';
  END IF;

  IF p_target_category_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.categories WHERE id = p_target_category_id AND is_active = true
  ) THEN
    RAISE EXCEPTION 'CATEGORY_REQUIRED: Select one active target category';
  END IF;

  IF p_product_quantity IS NULL OR p_product_quantity < 1 THEN
    RAISE EXCEPTION 'INVALID_PRODUCT_QUANTITY: Select at least 1 product';
  END IF;

  SELECT coalesce(array_agg(DISTINCT u), ARRAY[]::uuid[]) INTO v_unique_ids
  FROM unnest(coalesce(p_selected_listing_ids, ARRAY[]::uuid[])) AS u
  WHERE u IS NOT NULL;

  IF coalesce(array_length(v_unique_ids, 1), 0) <> p_product_quantity THEN
    RAISE EXCEPTION 'PRODUCT_SELECTION_MISMATCH: Please select exactly % unique products matching your chosen quantity', p_product_quantity;
  END IF;

  SELECT count(*) INTO v_valid_count
  FROM public.listings l
  WHERE l.id = ANY(v_unique_ids)
    AND l.seller_id = v_seller.id
    AND l.category_id = p_target_category_id
    AND l.status = 'published';

  IF v_valid_count <> p_product_quantity THEN
    RAISE EXCEPTION 'INVALID_CAMPAIGN_PRODUCTS: All selected products must be published listings you own in the selected category';
  END IF;

  -- Check active server campaign rule for this objective + scope
  SELECT * INTO v_rule
  FROM public.coin_campaign_rules r
  WHERE upper(r.country_code) = v_billing_country
    AND r.objective = v_obj
    AND r.geo_scope_level = v_scope
    AND r.is_active = true
    AND r.effective_from <= now()
    AND (r.effective_to IS NULL OR r.effective_to > now())
  LIMIT 1;

  IF v_rule.id IS NULL OR v_rule.min_starting_coins_base IS NULL OR v_rule.click_coin_cost IS NULL THEN
    RAISE EXCEPTION 'CAMPAIGN_PRICING_NOT_CONFIGURED: Campaign minimum starting balances and click rates are pending owner activation in Command Center';
  END IF;

  IF p_product_quantity > v_rule.max_products_allowed THEN
    RAISE EXCEPTION 'PRODUCT_QUANTITY_EXCEEDED: Maximum allowed products per campaign is %', v_rule.max_products_allowed;
  END IF;

  v_required_coins := v_rule.min_starting_coins_base + ((p_product_quantity - 1) * v_rule.per_product_coins_increment);

  INSERT INTO public.coin_campaign_quotes (
    user_id, wallet_id, seller_id, rule_id, country_code, objective, geo_scope_level,
    target_country_code, target_region_id, target_city_id, target_locality_id,
    target_category_id, product_quantity, selected_listing_ids,
    required_starting_coins, estimated_click_coin_cost, pricing_snapshot,
    quote_hash, status, expires_at
  ) VALUES (
    v_user_id, v_wallet.id, v_seller.id, v_rule.id, v_billing_country, v_obj, v_scope,
    v_target_country, p_target_region_id, p_target_city_id, p_target_locality_id,
    p_target_category_id, p_product_quantity, v_unique_ids,
    v_required_coins, v_rule.click_coin_cost,
    jsonb_build_object(
      'rule_id', v_rule.id,
      'min_starting_coins_base', v_rule.min_starting_coins_base,
      'per_product_coins_increment', v_rule.per_product_coins_increment,
      'click_coin_cost', v_rule.click_coin_cost,
      'product_quantity', p_product_quantity,
      'geo_scope_level', v_scope,
      'country_code', v_billing_country,
      'computed_at', now()
    ),
    md5(v_user_id::text || ':' || v_rule.id::text || ':' || v_required_coins::text || ':' || now()::text),
    'quoted',
    now() + make_interval(mins => v_rule.quote_ttl_minutes)
  )
  RETURNING * INTO v_quote;

  RETURN jsonb_build_object(
    'quote_id', v_quote.id,
    'required_starting_coins', v_quote.required_starting_coins,
    'estimated_click_coin_cost', v_quote.estimated_click_coin_cost,
    'geo_scope_level', v_quote.geo_scope_level,
    'expires_at', v_quote.expires_at,
    'pricing_snapshot', v_quote.pricing_snapshot,
    'spendable_balance', (v_wallet.balance - v_wallet.reserved_balance),
    'has_sufficient_coins', ((v_wallet.balance - v_wallet.reserved_balance) >= v_quote.required_starting_coins)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_campaign_quote(text, text, uuid, uuid, uuid, uuid, integer, uuid[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_campaign_quote(text, text, uuid, uuid, uuid, uuid, integer, uuid[]) TO authenticated;

-- Gated launch RPC: requires Package 4 live click charging readiness flag before spending can activate
CREATE OR REPLACE FUNCTION public.launch_coin_campaign(
  p_quote_id uuid,
  p_budget_coins integer,
  p_title text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_quote public.coin_campaign_quotes;
  v_wallet public.wallets;
  v_flags jsonb;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  v_flags := public.get_coin_emergency_flags();
  IF NOT coalesce((v_flags->>'coin_live_click_charging_enabled')::boolean, false) THEN
    RAISE EXCEPTION 'CAMPAIGN_EXECUTION_PENDING_PACKAGE4: Live campaign execution activates in Package 4/5 once pay-per-click billing is enabled';
  END IF;

  SELECT * INTO v_quote FROM public.coin_campaign_quotes WHERE id = p_quote_id FOR UPDATE;
  IF v_quote.id IS NULL OR v_quote.user_id <> v_user_id THEN
    RAISE EXCEPTION 'CAMPAIGN_QUOTE_NOT_FOUND';
  END IF;
  IF v_quote.status <> 'quoted' OR v_quote.expires_at <= now() THEN
    RAISE EXCEPTION 'CAMPAIGN_QUOTE_EXPIRED';
  END IF;
  IF p_budget_coins IS NULL OR p_budget_coins < v_quote.required_starting_coins THEN
    RAISE EXCEPTION 'INSUFFICIENT_CAMPAIGN_BUDGET: Minimum starting balance is % coins', v_quote.required_starting_coins;
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE id = v_quote.wallet_id FOR UPDATE;
  IF (v_wallet.balance - v_wallet.reserved_balance) < p_budget_coins THEN
    RAISE EXCEPTION 'INSUFFICIENT_SPENDABLE_COINS: You need at least % spendable coins to launch this campaign', p_budget_coins;
  END IF;

  RETURN jsonb_build_object('status', 'ready');
END;
$function$;

REVOKE ALL ON FUNCTION public.launch_coin_campaign(uuid, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.launch_coin_campaign(uuid, integer, text) TO authenticated;

-- 3. Existing Customer Protection: Keep Showroom Active entitlement on sellers (NEVER credits coins or grants free clicks)
ALTER TABLE public.sellers
  ADD COLUMN IF NOT EXISTS keep_showroom_active boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS keep_showroom_active_until timestamptz,
  ADD COLUMN IF NOT EXISTS keep_showroom_active_plan_id uuid REFERENCES public.plans(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS keep_showroom_active_standard_price numeric(12, 2),
  ADD COLUMN IF NOT EXISTS keep_showroom_active_standard_duration_days integer,
  ADD COLUMN IF NOT EXISTS keep_showroom_active_reason text,
  ADD COLUMN IF NOT EXISTS keep_showroom_active_updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS keep_showroom_active_updated_at timestamptz;

ALTER TABLE public.sellers
  DROP CONSTRAINT IF EXISTS sellers_keep_showroom_price_chk,
  DROP CONSTRAINT IF EXISTS sellers_keep_showroom_duration_chk;

ALTER TABLE public.sellers
  ADD CONSTRAINT sellers_keep_showroom_price_chk CHECK (keep_showroom_active_standard_price IS NULL OR keep_showroom_active_standard_price >= 0),
  ADD CONSTRAINT sellers_keep_showroom_duration_chk CHECK (keep_showroom_active_standard_duration_days IS NULL OR keep_showroom_active_standard_duration_days >= 1);

-- Update seller_entitlement to honor active subscriptions FIRST, then explicit Keep Showroom Active protection,
-- then direct/Starter plan fallback. Never grants coins or free billable clicks.
CREATE OR REPLACE FUNCTION public.seller_entitlement(_seller uuid DEFAULT NULL::uuid, _key text DEFAULT NULL::text, _seller_id uuid DEFAULT NULL::uuid)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  SELECT CASE
    WHEN NOT EXISTS (
      SELECT 1 FROM public.sellers WHERE id = COALESCE(_seller, _seller_id) AND status = 'active'
    ) THEN 0
    ELSE coalesce(
      -- 1. Valid active subscription
      (
        SELECT e.int_value
        FROM public.seller_subscriptions ss
        JOIN public.sellers s ON s.id = ss.seller_id
        JOIN public.plans p ON p.id = ss.plan_id AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE ss.seller_id = COALESCE(_seller, _seller_id)
          AND ss.status = 'active'
          AND ss.starts_at <= now()
          AND ss.expires_at > now()
        ORDER BY ss.starts_at DESC, ss.created_at DESC
        LIMIT 1
      ),
      -- 2. Owner-granted Keep Showroom Active protection (transition protection for existing customers)
      (
        SELECT e.int_value
        FROM public.sellers s
        JOIN public.plans p ON p.id = coalesce(s.keep_showroom_active_plan_id, s.plan_id) AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE s.id = COALESCE(_seller, _seller_id)
          AND s.keep_showroom_active = true
          AND (s.keep_showroom_active_until IS NULL OR s.keep_showroom_active_until > now())
        LIMIT 1
      ),
      -- 3. Seller direct plan when seller has never held a subscription row
      (
        SELECT e.int_value
        FROM public.sellers s
        JOIN public.plans p ON p.id = s.plan_id AND p.is_active = true AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE s.id = COALESCE(_seller, _seller_id)
          AND NOT EXISTS (SELECT 1 FROM public.seller_subscriptions ss WHERE ss.seller_id = s.id)
        LIMIT 1
      ),
      -- 4. Default active free plan fallback (Starter Merchant / Starter Artisan)
      (
        SELECT e.int_value
        FROM public.sellers s
        JOIN public.plans p ON p.is_default = true AND p.is_active = true AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE s.id = COALESCE(_seller, _seller_id)
        ORDER BY (p.country_code IS NOT DISTINCT FROM s.country_code) DESC, p.sort_order ASC
        LIMIT 1
      ),
      0
    )
  END;
$function$;

-- Owner-only Keep Showroom Active protection management RPC with dual audit logging
CREATE OR REPLACE FUNCTION public.admin_set_keep_showroom_active(
  p_seller_id uuid,
  p_enabled boolean,
  p_plan_id uuid DEFAULT NULL,
  p_until timestamptz DEFAULT NULL,
  p_standard_price numeric DEFAULT NULL,
  p_standard_duration_days integer DEFAULT NULL,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner_id uuid := auth.uid();
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_seller public.sellers;
  v_prev jsonb;
  v_new jsonb;
  v_plan_mode text;
  v_duration_until timestamptz := p_until;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can manage Keep Showroom Active protection';
  END IF;

  IF p_seller_id IS NULL THEN
    RAISE EXCEPTION 'SELLER_ID_REQUIRED';
  END IF;

  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Provide an explicit audit reason (>=5 chars)';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id FOR UPDATE;
  IF v_seller.id IS NULL THEN
    RAISE EXCEPTION 'SELLER_NOT_FOUND';
  END IF;

  IF p_plan_id IS NOT NULL THEN
    SELECT target_mode INTO v_plan_mode FROM public.plans WHERE id = p_plan_id;
    IF v_plan_mode IS NULL THEN
      RAISE EXCEPTION 'PLAN_NOT_FOUND';
    END IF;
    IF v_plan_mode <> v_seller.mode THEN
      RAISE EXCEPTION 'PLAN_MODE_MISMATCH: Selected plan mode (%) does not match seller mode (%)', v_plan_mode, v_seller.mode;
    END IF;
  END IF;

  IF coalesce(p_enabled, false) AND v_duration_until IS NULL AND p_standard_duration_days IS NOT NULL AND p_standard_duration_days > 0 THEN
    v_duration_until := now() + make_interval(days => p_standard_duration_days);
  END IF;

  v_prev := jsonb_build_object(
    'keep_showroom_active', v_seller.keep_showroom_active,
    'keep_showroom_active_until', v_seller.keep_showroom_active_until,
    'keep_showroom_active_plan_id', v_seller.keep_showroom_active_plan_id,
    'keep_showroom_active_standard_price', v_seller.keep_showroom_active_standard_price,
    'keep_showroom_active_standard_duration_days', v_seller.keep_showroom_active_standard_duration_days,
    'keep_showroom_active_reason', v_seller.keep_showroom_active_reason
  );

  UPDATE public.sellers
  SET keep_showroom_active = coalesce(p_enabled, false),
      keep_showroom_active_until = CASE WHEN coalesce(p_enabled, false) THEN v_duration_until ELSE NULL END,
      keep_showroom_active_plan_id = CASE WHEN coalesce(p_enabled, false) THEN coalesce(p_plan_id, v_seller.keep_showroom_active_plan_id, v_seller.plan_id) ELSE NULL END,
      keep_showroom_active_standard_price = CASE WHEN coalesce(p_enabled, false) THEN p_standard_price ELSE NULL END,
      keep_showroom_active_standard_duration_days = CASE WHEN coalesce(p_enabled, false) THEN p_standard_duration_days ELSE NULL END,
      keep_showroom_active_reason = v_reason,
      keep_showroom_active_updated_by = v_owner_id,
      keep_showroom_active_updated_at = now(),
      updated_at = now()
  WHERE id = p_seller_id
  RETURNING * INTO v_seller;

  v_new := jsonb_build_object(
    'keep_showroom_active', v_seller.keep_showroom_active,
    'keep_showroom_active_until', v_seller.keep_showroom_active_until,
    'keep_showroom_active_plan_id', v_seller.keep_showroom_active_plan_id,
    'keep_showroom_active_standard_price', v_seller.keep_showroom_active_standard_price,
    'keep_showroom_active_standard_duration_days', v_seller.keep_showroom_active_standard_duration_days,
    'keep_showroom_active_reason', v_seller.keep_showroom_active_reason
  );

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_owner_id, (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role='owner' AND g.is_active=true LIMIT 1), (SELECT user_id FROM public.user_roles WHERE role='admin' LIMIT 1)),
    CASE WHEN coalesce(p_enabled, false) THEN 'enable_keep_showroom_active' ELSE 'disable_keep_showroom_active' END,
    'sellers',
    p_seller_id::text,
    v_prev,
    v_new,
    v_reason
  );

  INSERT INTO public.audit_log (actor_id, action, entity_type, entity_id, details)
  VALUES (
    coalesce(v_owner_id, v_seller.owner_id),
    CASE WHEN coalesce(p_enabled, false) THEN 'keep_showroom_active_enabled' ELSE 'keep_showroom_active_disabled' END,
    'seller',
    p_seller_id,
    jsonb_build_object(
      'seller_id', p_seller_id,
      'user_id', v_seller.owner_id,
      'previous', v_prev,
      'new', v_new,
      'reason', v_reason
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'seller_id', p_seller_id,
    'keep_showroom_active', v_seller.keep_showroom_active,
    'keep_showroom_active_until', v_seller.keep_showroom_active_until,
    'keep_showroom_active_plan_id', v_seller.keep_showroom_active_plan_id,
    'effective_max_listings', public.seller_entitlement(p_seller_id, CASE WHEN v_seller.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_set_keep_showroom_active(uuid, boolean, uuid, timestamptz, numeric, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_set_keep_showroom_active(uuid, boolean, uuid, timestamptz, numeric, integer, text) TO authenticated;

-- Include Keep Showroom Active protection fields inside admin_get_account_detail dossier
CREATE OR REPLACE FUNCTION public.admin_get_account_detail(p_user_id uuid DEFAULT NULL::uuid, p_account_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_target_id uuid := coalesce(p_user_id, p_account_id);
  v_profile RECORD;
  v_seller public.sellers;
  v_store public.storefronts;
  v_niche public.niches;
  v_country_name text;
  v_region_name text;
  v_city_name text;
  v_active_sub jsonb;
  v_sub_history jsonb;
  v_pending_payments jsonb;
  v_entitlements jsonb;
  v_refresh_policy jsonb;
  v_items jsonb;
  v_listings_summary jsonb;
  v_audits jsonb;
  v_prod_count int := 0;
  v_svc_count int := 0;
  v_pub_count int := 0;
  v_draft_count int := 0;
  v_susp_count int := 0;
  v_mismatch_count int := 0;
  v_missing_loc_count int := 0;
  v_profile_json jsonb;
  v_protection_plan_name text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF v_target_id IS NULL THEN
    RAISE EXCEPTION 'USER_ID_REQUIRED';
  END IF;

  SELECT
    p.id,
    u.email::text AS email,
    coalesce(nullif(btrim(u.raw_user_meta_data->>'full_name'), ''), p.display_name) AS full_name,
    p.display_name,
    p.phone AS phone_e164,
    p.locale,
    p.timezone,
    p.created_at,
    p.updated_at,
    u.last_sign_in_at,
    public.has_role(p.id, 'admin') AS is_admin
  INTO v_profile
  FROM public.profiles p
  JOIN auth.users u ON u.id = p.id
  WHERE p.id = v_target_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_target_id;

  IF v_seller.id IS NOT NULL THEN
    SELECT * INTO v_store FROM public.storefronts WHERE seller_id = v_seller.id;
    SELECT * INTO v_niche FROM public.niches WHERE id = v_seller.niche_id;
    SELECT name INTO v_country_name FROM public.countries WHERE code = v_seller.country_code;
    SELECT name INTO v_region_name FROM public.regions WHERE id = v_seller.region_id;
    SELECT name INTO v_city_name FROM public.cities WHERE id = v_seller.city_id;
    SELECT name INTO v_protection_plan_name FROM public.plans WHERE id = v_seller.keep_showroom_active_plan_id;

    SELECT count(*) INTO v_prod_count FROM public.listings WHERE seller_id = v_seller.id;
    SELECT count(*) INTO v_svc_count FROM public.services WHERE seller_id = v_seller.id;

    SELECT jsonb_build_object(
      'id', ss.id,
      'plan_id', ss.plan_id,
      'plan_name', pl.name,
      'plan_code', pl.code,
      'status', ss.status,
      'starts_at', ss.starts_at,
      'expires_at', ss.expires_at,
      'cancel_at_period_end', ss.cancel_at_period_end,
      'cancelled_at', ss.cancelled_at,
      'change_reason', ss.change_reason
    )
    INTO v_active_sub
    FROM public.seller_subscriptions ss
    JOIN public.plans pl ON pl.id = ss.plan_id
    WHERE ss.seller_id = v_seller.id AND ss.status = 'active'
    ORDER BY ss.starts_at DESC LIMIT 1;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', ss.id,
      'plan_id', ss.plan_id,
      'plan_name', pl.name,
      'status', ss.status,
      'starts_at', ss.starts_at,
      'expires_at', ss.expires_at,
      'ended_at', ss.ended_at,
      'cancel_at_period_end', ss.cancel_at_period_end,
      'cancelled_at', ss.cancelled_at,
      'change_reason', ss.change_reason,
      'created_at', ss.created_at
    ) ORDER BY ss.created_at DESC), '[]'::jsonb)
    INTO v_sub_history
    FROM public.seller_subscriptions ss
    JOIN public.plans pl ON pl.id = ss.plan_id
    WHERE ss.seller_id = v_seller.id;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', ps.id,
      'plan_id', ps.plan_id,
      'plan_name', pl.name,
      'amount', ps.amount,
      'currency_code', ps.currency_code,
      'status', ps.status::text,
      'reference', ps.reference,
      'created_at', ps.created_at
    ) ORDER BY ps.created_at DESC), '[]'::jsonb)
    INTO v_pending_payments
    FROM public.payment_submissions ps
    JOIN public.plans pl ON pl.id = ps.plan_id
    WHERE ps.seller_id = v_seller.id
      AND ps.status::text IN ('pending', 'processing');

    v_entitlements := jsonb_build_object(
      'max_active_listings', public.seller_entitlement(v_seller.id, 'max_active_listings'),
      'max_active_services', public.seller_entitlement(v_seller.id, 'max_active_services'),
      'max_categories', public.seller_entitlement(v_seller.id, CASE WHEN v_seller.mode = 'service' THEN 'max_service_categories' ELSE 'max_categories' END),
      'max_subcategories', public.seller_entitlement(v_seller.id, CASE WHEN v_seller.mode = 'service' THEN 'max_service_subcategories' ELSE 'max_subcategories' END),
      'max_images', public.seller_entitlement(v_seller.id, CASE WHEN v_seller.mode = 'service' THEN 'max_service_images' ELSE 'max_images_per_listing' END),
      'max_videos', public.seller_entitlement(v_seller.id, CASE WHEN v_seller.mode = 'service' THEN 'max_service_videos' ELSE 'max_videos_per_listing' END),
      'featured_slots', public.seller_entitlement(v_seller.id, 'featured_slots'),
      'auto_refresh_interval_hours', public.seller_refresh_interval_hours(v_seller.id)
    );

    v_refresh_policy := jsonb_build_object(
      'effective_interval_hours', public.seller_refresh_interval_hours(v_seller.id),
      'source_tier', CASE
        WHEN v_seller.refresh_interval_override_hours IS NOT NULL AND v_seller.refresh_interval_override_hours > 0 THEN 'admin_override'
        WHEN NULLIF(public.seller_entitlement(v_seller.id, 'auto_refresh_interval_hours'), 0) IS NOT NULL THEN 'plan_entitlement'
        ELSE 'platform_default'
      END,
      'override_hours', v_seller.refresh_interval_override_hours,
      'manual_enabled', true,
      'last_updated_at', v_seller.updated_at,
      'reason', 'Active configuration'
    );

    IF v_seller.mode = 'service' THEN
      SELECT
        count(*),
        count(*) FILTER (WHERE sv.status = 'published'),
        count(*) FILTER (WHERE sv.status = 'draft'),
        count(*) FILTER (WHERE sv.status NOT IN ('published', 'draft')),
        count(*) FILTER (WHERE c.niche_id IS DISTINCT FROM v_seller.niche_id),
        count(*) FILTER (WHERE sv.city IS NULL OR sv.country_code IS NULL)
      INTO v_svc_count, v_pub_count, v_draft_count, v_susp_count, v_mismatch_count, v_missing_loc_count
      FROM public.services sv
      JOIN public.categories c ON c.id = sv.category_id
      WHERE sv.seller_id = v_seller.id;

      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', sv.id,
        'item_kind', 'service',
        'title', sv.title,
        'slug', sv.slug,
        'status', sv.status,
        'category_id', sv.category_id,
        'category_name', c.name,
        'category_niche_id', c.niche_id,
        'subcategory_id', sv.subcategory_id,
        'subcategory_name', sub.name,
        'city', sv.city,
        'state', sv.state,
        'country_code', sv.country_code,
        'niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
        'is_niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
        'subcategory_invalid', (sv.subcategory_id IS NOT NULL AND sub.category_id IS DISTINCT FROM sv.category_id),
        'last_discovery_refresh_at', sv.last_discovery_refresh_at,
        'updated_at', sv.updated_at
      ) ORDER BY (c.niche_id IS DISTINCT FROM v_seller.niche_id) DESC, sv.updated_at DESC), '[]'::jsonb)
      INTO v_items
      FROM public.services sv
      JOIN public.categories c ON c.id = sv.category_id
      LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
      WHERE sv.seller_id = v_seller.id;
    ELSE
      SELECT
        count(*),
        count(*) FILTER (WHERE l.status = 'published'),
        count(*) FILTER (WHERE l.status = 'draft'),
        count(*) FILTER (WHERE l.status NOT IN ('published', 'draft')),
        count(*) FILTER (WHERE c.niche_id IS DISTINCT FROM v_seller.niche_id),
        count(*) FILTER (WHERE l.city IS NULL OR l.location_country IS NULL)
      INTO v_prod_count, v_pub_count, v_draft_count, v_susp_count, v_mismatch_count, v_missing_loc_count
      FROM public.listings l
      JOIN public.categories c ON c.id = l.category_id
      WHERE l.seller_id = v_seller.id;

      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', l.id,
        'item_kind', 'product',
        'title', l.title,
        'slug', l.slug,
        'status', l.status,
        'category_id', l.category_id,
        'category_name', c.name,
        'category_niche_id', c.niche_id,
        'subcategory_id', l.subcategory_id,
        'subcategory_name', sub.name,
        'city', l.city,
        'state', l.state,
        'country_code', l.location_country,
        'niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
        'is_niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
        'subcategory_invalid', (l.subcategory_id IS NOT NULL AND sub.category_id IS DISTINCT FROM l.category_id),
        'last_discovery_refresh_at', l.last_discovery_refresh_at,
        'updated_at', l.updated_at
      ) ORDER BY (c.niche_id IS DISTINCT FROM v_seller.niche_id) DESC, l.updated_at DESC), '[]'::jsonb)
      INTO v_items
      FROM public.listings l
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      WHERE l.seller_id = v_seller.id;
    END IF;
  END IF;

  v_listings_summary := jsonb_build_object(
    'total', coalesce(v_pub_count + v_draft_count + v_susp_count, 0),
    'published', coalesce(v_pub_count, 0),
    'draft', coalesce(v_draft_count, 0),
    'suspended', coalesce(v_susp_count, 0),
    'mismatched_niche_count', coalesce(v_mismatch_count, 0),
    'missing_location_count', coalesce(v_missing_loc_count, 0)
  );

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', al.id,
    'actor_id', al.actor_id,
    'actor_email', (SELECT u2.email FROM auth.users u2 WHERE u2.id = al.actor_id),
    'action', al.action,
    'entity_type', al.entity_type,
    'entity_id', al.entity_id,
    'details', al.details,
    'reason', coalesce(al.details->>'reason', al.details->>'change_reason', ''),
    'created_at', al.created_at
  ) ORDER BY al.created_at DESC), '[]'::jsonb)
  INTO v_audits
  FROM (
    SELECT * FROM public.audit_log
    WHERE entity_id = v_target_id
       OR (v_seller.id IS NOT NULL AND (
         entity_id = v_seller.id
         OR (details->>'seller_id')::text = v_seller.id::text
         OR (details->>'user_id')::text = v_target_id::text
       ))
    ORDER BY created_at DESC
    LIMIT 50
  ) al;

  v_profile_json := jsonb_build_object(
    'id', v_profile.id,
    'email', v_profile.email,
    'full_name', v_profile.full_name,
    'display_name', v_profile.display_name,
    'phone_e164', v_profile.phone_e164,
    'locale', v_profile.locale,
    'timezone', v_profile.timezone,
    'created_at', v_profile.created_at,
    'updated_at', v_profile.updated_at,
    'last_sign_in_at', v_profile.last_sign_in_at,
    'is_admin', v_profile.is_admin,
    'city', coalesce(v_city_name, v_store.city),
    'state', coalesce(v_region_name, v_store.state),
    'country_code', coalesce(v_seller.country_code, v_store.country_code)
  );

  RETURN jsonb_build_object(
    'profile', v_profile_json,
    'account', v_profile_json,
    'seller', CASE WHEN v_seller.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_seller.id,
      'mode', v_seller.mode,
      'status', v_seller.status,
      'is_verified', v_seller.is_verified,
      'whatsapp_e164', v_seller.whatsapp_e164,
      'niche_id', v_seller.niche_id,
      'niche_name', v_niche.name,
      'country_code', v_seller.country_code,
      'country_name', v_country_name,
      'region_id', v_seller.region_id,
      'region_name', v_region_name,
      'city_id', v_seller.city_id,
      'city_name', v_city_name,
      'plan_id', v_seller.plan_id,
      'keep_showroom_active', v_seller.keep_showroom_active,
      'keep_showroom_active_until', v_seller.keep_showroom_active_until,
      'keep_showroom_active_plan_id', v_seller.keep_showroom_active_plan_id,
      'keep_showroom_active_plan_name', v_protection_plan_name,
      'keep_showroom_active_standard_price', v_seller.keep_showroom_active_standard_price,
      'keep_showroom_active_standard_duration_days', v_seller.keep_showroom_active_standard_duration_days,
      'keep_showroom_active_reason', v_seller.keep_showroom_active_reason,
      'keep_showroom_active_updated_at', v_seller.keep_showroom_active_updated_at,
      'product_count', v_prod_count,
      'service_count', v_svc_count,
      'created_at', v_seller.created_at,
      'updated_at', v_seller.updated_at
    ) END,
    'storefront', CASE WHEN v_store.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_store.id,
      'display_name', v_store.display_name,
      'slug', v_store.slug,
      'tagline', v_store.tagline,
      'bio', v_store.bio,
      'identity_type', v_store.identity_type,
      'city', v_store.city,
      'state', v_store.state,
      'country_code', v_store.country_code
    ) END,
    'active_subscription', v_active_sub,
    'subscription_history', coalesce(v_sub_history, '[]'::jsonb),
    'past_subscriptions', coalesce(v_sub_history, '[]'::jsonb),
    'pending_payments', coalesce(v_pending_payments, '[]'::jsonb),
    'entitlements', coalesce(v_entitlements, '{}'::jsonb),
    'refresh_policy', v_refresh_policy,
    'listings_summary', v_listings_summary,
    'items', coalesce(v_items, '[]'::jsonb),
    'listings', coalesce(v_items, '[]'::jsonb),
    'audit_history', v_audits,
    'audit_trail', v_audits
  );
END;
$function$;

-- 4. Update trg_notifications_enrich_defaults so legacy subscription notification types link to /wallet instead of retired /subscription
CREATE OR REPLACE FUNCTION public.trg_notifications_enrich_defaults()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF NEW.category IS NULL OR NEW.category NOT IN ('comments', 'gifts', 'zitro') THEN
    NEW.category := CASE
      WHEN NEW.type IN ('listing_comment', 'comment_reply') THEN 'comments'
      WHEN NEW.type IN ('coin_gift_received') THEN 'gifts'
      ELSE 'zitro'
    END;
  ELSIF NEW.category = 'zitro' AND NEW.type IN ('listing_comment', 'comment_reply') THEN
    NEW.category := 'comments';
  ELSIF NEW.category = 'zitro' AND NEW.type = 'coin_gift_received' THEN
    NEW.category := 'gifts';
  END IF;

  NEW.source_type := coalesce(NEW.source_type, NEW.entity_type, NEW.type);
  NEW.source_id := coalesce(NEW.source_id, NEW.entity_id);

  IF NEW.action_url IS NULL OR btrim(NEW.action_url) = '' THEN
    NEW.action_url := CASE
      WHEN NEW.type = 'referral_reward_credited' THEN '/referrals'
      WHEN NEW.type LIKE 'referral%' OR NEW.entity_type IN ('referral_reward', 'referral_milestone') THEN '/referrals'
      WHEN NEW.type IN ('coin_gift_received', 'wallet_credit', 'wallet_reversal') THEN '/wallet'
      WHEN NEW.type = 'subscription' OR NEW.entity_type = 'subscription' THEN '/wallet'
      WHEN NEW.type = 'moderation' THEN '/profile'
      ELSE '/activity'
    END;
  END IF;

  RETURN NEW;
END;
$function$;
