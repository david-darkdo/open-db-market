-- Production logic hardening:
-- 1. Normalize singular/malformed category & subcategory display names without altering slugs/URLs.
-- 2. Align media_entitlement_guard() + primary-image guard for product (max 2 videos, image first) & service (max 3 videos, flexible order).
-- 3. Remove N+1 public_active_seller_plan_marks calls in get_discovery_feed_candidates_v2 and trigram scan overhead in search_products_v2.
-- 4. Harden Paperclip/refresh triggers: pause interval revert in zitro_assign_refresh_slot, narrow UPDATE OF column list on zitro_promo_changed, advisory lock in process_due_listing_refreshes.

BEGIN;

-- ============================================================================
-- 1. CATEGORY & SUBCATEGORY DISPLAY PLURALIZATION (PRESERVING SLUGS)
-- ============================================================================

UPDATE public.categories
SET name = 'Engine-Powered Tools'
WHERE id = '495a6ca0-8ff6-4862-a918-449363602789'
  AND name <> 'Engine-Powered Tools';

UPDATE public.categories
SET name = 'Construction Machines'
WHERE id = 'c25728e9-684c-4df5-be14-fb45fd017a52'
  AND name <> 'Construction Machines';

UPDATE public.categories
SET name = 'Agricultural Machines & Equipment'
WHERE id = '98431a3f-676c-4a3b-86f1-aece2b94e82d'
  AND name <> 'Agricultural Machines & Equipment';

UPDATE public.subcategories
SET name = regexp_replace(btrim(name), '\s*[–—\-:]+$', '')
WHERE id IN (
  '12dfcf70-1a6f-48c9-b6ea-754d03a4c903',
  '09ed280f-a8fc-4b0e-be4c-bb96165faae1'
)
  AND name <> regexp_replace(btrim(name), '\s*[–—\-:]+$', '');

SELECT public.refresh_geo_seo_landing_stats();

-- ============================================================================
-- 2. MEDIA ENTITLEMENT & ORDERING GUARDS (PRODUCTS MAX 2, SERVICES MAX 3)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.media_entitlement_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  sid uuid;
  k public.media_kind;
  n int;
  lim int;
  key text;
  has_img boolean;
BEGIN
  SELECT kind INTO k FROM public.media_assets WHERE id = NEW.media_id;

  IF TG_TABLE_NAME = 'listing_media' THEN
    SELECT seller_id INTO sid FROM public.listings WHERE id = NEW.listing_id;

    IF k = 'video' THEN
      IF NEW.role = 'primary' THEN
        RAISE EXCEPTION 'PRIMARY_VIDEO_FORBIDDEN: Primary product media must be an image';
      END IF;
      SELECT EXISTS (
        SELECT 1
        FROM public.listing_media lm
        JOIN public.media_assets m ON m.id = lm.media_id
        WHERE lm.listing_id = NEW.listing_id
          AND m.kind = 'image'
          AND lm.id <> NEW.id
      ) INTO has_img;
      IF NOT coalesce(has_img, false) THEN
        RAISE EXCEPTION 'PRODUCT_IMAGE_REQUIRED_FIRST: A valid product image must be uploaded before adding a video';
      END IF;
      lim := 2;
    ELSE
      lim := greatest(coalesce(public.seller_entitlement(sid, 'max_images_per_listing'), 0), 8);
    END IF;

    SELECT count(*)
      INTO n
    FROM public.listing_media lm
    JOIN public.media_assets m ON m.id = lm.media_id
    WHERE lm.listing_id = NEW.listing_id
      AND m.kind = k
      AND lm.id <> NEW.id;
  ELSE
    SELECT seller_id INTO sid FROM public.services WHERE id = NEW.service_id;
    key := CASE WHEN k = 'video' THEN 'max_service_videos' ELSE 'max_service_images' END;
    lim := greatest(
      coalesce(public.seller_entitlement(sid, key), 0),
      CASE WHEN k = 'video' THEN 3 ELSE 8 END
    );

    SELECT count(*)
      INTO n
    FROM public.service_media sm
    JOIN public.media_assets m ON m.id = sm.media_id
    WHERE sm.service_id = NEW.service_id
      AND m.kind = k
      AND sm.id <> NEW.id;
  END IF;

  IF n >= lim THEN
    RAISE EXCEPTION 'MEDIA_LIMIT_REACHED: maximum % % allowed per item', lim, CASE WHEN k = 'video' THEN 'videos' ELSE 'images' END;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.enforce_listing_media_primary_is_image()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  k public.media_kind;
BEGIN
  IF NEW.role = 'primary' THEN
    SELECT kind INTO k FROM public.media_assets WHERE id = NEW.media_id;
    IF k = 'video' THEN
      RAISE EXCEPTION 'PRIMARY_VIDEO_FORBIDDEN: Primary product media must be an image';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS a03_listing_media_primary_guard ON public.listing_media;
CREATE TRIGGER a03_listing_media_primary_guard
  BEFORE INSERT OR UPDATE OF role, media_id ON public.listing_media
  FOR EACH ROW
  EXECUTE FUNCTION public.enforce_listing_media_primary_is_image();

-- ============================================================================
-- 3. DISCOVERY & SEARCH QUERY PERFORMANCE HARDENING
-- ============================================================================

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
    WITH active_promo_marks AS (
      SELECT DISTINCT ON (sap.seller_id)
        sap.seller_id,
        sap.tier_label AS plan_name,
        coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key
      FROM public.seller_account_promotions sap
      JOIN public.sellers s ON s.id = sap.seller_id
      JOIN public.wallets w ON w.user_id = sap.user_id
      WHERE s.status = 'active'
        AND sap.status = 'active'
        AND w.status = 'active'
        AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
        AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
      ORDER BY sap.seller_id, sap.updated_at DESC
    ),
    svc_base AS (
      SELECT
        'service'::text AS entity_type,
        sv.id, sv.slug, sv.title, sv.description, sv.amount AS amount,
        coalesce(sv.currency_code, 'NGN') AS currency_code, sv.price_unit, true AS is_starting_price,
        coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), ''), item_city.name, st_city.name) AS eff_city,
        coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        sv.category_id, c.name AS category_name, c.slug AS category_slug,
        sv.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        st_avatar.storage_path AS seller_avatar_path,
        apm.plan_name AS seller_plan_name,
        apm.icon_key AS seller_plan_icon_key,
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
      LEFT JOIN public.media_assets st_avatar ON st_avatar.id = st.avatar_media_id
      LEFT JOIN active_promo_marks apm ON apm.seller_id = s.id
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
    WITH active_promo_marks AS (
      SELECT DISTINCT ON (sap.seller_id)
        sap.seller_id,
        sap.tier_label AS plan_name,
        coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key
      FROM public.seller_account_promotions sap
      JOIN public.sellers s ON s.id = sap.seller_id
      JOIN public.wallets w ON w.user_id = sap.user_id
      WHERE s.status = 'active'
        AND sap.status = 'active'
        AND w.status = 'active'
        AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
        AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
      ORDER BY sap.seller_id, sap.updated_at DESC
    ),
    prod_base AS (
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
        st_avatar.storage_path AS seller_avatar_path,
        apm.plan_name AS seller_plan_name,
        apm.icon_key AS seller_plan_icon_key,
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
      LEFT JOIN public.media_assets st_avatar ON st_avatar.id = st.avatar_media_id
      LEFT JOIN active_promo_marks apm ON apm.seller_id = s.id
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
  id uuid,
  slug text,
  title text,
  amount numeric,
  currency_code text,
  price_unit text,
  is_starting_price boolean,
  city text,
  state text,
  location_country text,
  category_name text,
  category_slug text,
  subcategory_name text,
  subcategory_slug text,
  seller_name text,
  seller_slug text,
  seller_verified boolean,
  primary_path text,
  score real,
  match_reason text,
  distance_km numeric,
  location_precision text,
  total_count bigint,
  location_tier integer,
  is_expanded_scope boolean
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
  v_use_trgm_fallback boolean := false;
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

    -- Fast index check first so normal queries avoid scanning long search_text with trigram similarity.
    SELECT count(*) < 3 INTO v_use_trgm_fallback
    FROM (
      SELECT 1
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND s.status = 'active'
        AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
        AND (p_min_price IS NULL OR l.amount >= p_min_price)
        AND (p_max_price IS NULL OR l.amount <= p_max_price)
        AND (
          (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
          OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
          OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
          OR lower(l.title) % cleaned_q
          OR position(cleaned_q IN lower(l.title)) > 0
        )
      LIMIT 3
    ) fast_probe;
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
      l.search_tsv,
      l.is_promoted,
      coalesce(l.visibility_multiplier, 0.1000) AS visibility_multiplier,
      CASE
        WHEN tok_count > 0 THEN
          (SELECT count(*)::real / tok_count::real FROM unnest(tok_arr) AS tk WHERE position(tk IN l.search_text) > 0)
        ELSE 1.0
      END AS token_coverage,
      CASE
        WHEN nq IS NULL THEN 0.0
        WHEN v_use_trgm_fallback THEN extensions.word_similarity(cleaned_q, l.search_text)
        ELSE extensions.word_similarity(cleaned_q, lower(l.title))
      END AS trgm_sim,
      (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0) AS dim_matched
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
        OR lower(l.title) % cleaned_q
        OR position(cleaned_q IN lower(l.title)) > 0
        OR (v_use_trgm_fallback AND (
          cleaned_q <% l.search_text
          OR EXISTS (
            SELECT 1 FROM unnest(tok_arr) AS tk
            WHERE position(tk IN l.search_text) > 0
               OR (char_length(tk) >= 4 AND tk <% l.search_text)
          )
        ))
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
       OR (strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq)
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
              (CASE WHEN w.dim_matched THEN 24.0 ELSE 0.0 END) +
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
        WHEN w.dim_matched THEN 'exact_specs'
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
  ),
  paged AS (
    SELECT
      x.*,
      count(*) OVER () AS total_cnt
    FROM scored x
    ORDER BY x.expanded_flag ASC, x.is_promoted DESC, x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.id
    LIMIT least(greatest(p_limit, 1), 100)
    OFFSET greatest(p_offset, 0)
  )
  SELECT
    p.id, p.slug, p.title, p.amount, p.currency_code, p.price_unit, p.is_starting_price,
    p.eff_city, p.eff_state, p.eff_country,
    p.category_name, p.category_slug, p.subcategory_name, p.subcategory_slug,
    p.seller_name, p.seller_slug, p.seller_verified,
    (
      SELECT ma.storage_path
      FROM public.listing_media lm
      JOIN public.media_assets ma ON ma.id = lm.media_id
      WHERE lm.listing_id = p.id
      ORDER BY (lm.role = 'primary') DESC, lm.position ASC
      LIMIT 1
    ) AS primary_path,
    p.sc, p.reason, p.calc_distance_km, p.loc_precision,
    p.total_cnt,
    p.loc_tier,
    p.expanded_flag
  FROM paged p
  ORDER BY p.expanded_flag ASC, p.is_promoted DESC, p.sc DESC, p.effective_refresh_at DESC, p.published_at DESC NULLS LAST, p.id;
END;
$function$;

-- ============================================================================
-- 4. PAPERCLIP & REFRESH SCHEDULE HARDENING
-- ============================================================================

DROP TRIGGER IF EXISTS zitro_promo_changed ON public.seller_account_promotions;
CREATE TRIGGER zitro_promo_changed
  AFTER UPDATE OF status, refresh_interval_hours, tier_code ON public.seller_account_promotions
  FOR EACH ROW
  WHEN (
    (old.status IS DISTINCT FROM new.status)
    OR (old.refresh_interval_hours IS DISTINCT FROM new.refresh_interval_hours)
    OR (old.tier_code IS DISTINCT FROM new.tier_code)
  )
  EXECUTE FUNCTION public.zitro_reslot_seller();

CREATE OR REPLACE FUNCTION public.zitro_assign_refresh_slot()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  h integer;
  v_fallback integer;
  p bigint;
  o bigint;
  e bigint;
begin
  if new.refresh_status <> 'active' then
    return new;
  end if;

  select refresh_interval_hours
    into h
  from public.seller_account_promotions
  where seller_id = new.seller_id
    and status = 'active'
    and refresh_interval_hours > 0
  order by updated_at desc
  limit 1;

  if h is null then
    v_fallback := public.seller_refresh_interval_hours(new.seller_id);
    if v_fallback > 0 and (
      tg_op = 'INSERT'
      or (
        new.last_refresh_at is not distinct from old.last_refresh_at
        and new.next_refresh_at is not distinct from old.next_refresh_at
        and new.interval_hours is distinct from v_fallback
      )
    ) then
      new.interval_hours := v_fallback;
      if tg_op = 'UPDATE'
         and old.refresh_status = 'active'
         and old.next_refresh_at <= now() then
        new.next_refresh_at := old.next_refresh_at;
        return new;
      end if;
      p := v_fallback::bigint * 3600;
      o := (('x' || substr(md5(coalesce(new.listing_id, new.service_id)::text), 1, 8))::bit(32)::bigint % p);
      e := floor(extract(epoch from now()))::bigint;
      new.next_refresh_at := to_timestamp(((e - o) / p + 1) * p + o);
    end if;
    return new;
  end if;

  new.interval_hours := h;

  if tg_op = 'UPDATE'
     and old.refresh_status = 'active'
     and old.next_refresh_at <= now()
     and new.last_refresh_at is not distinct from old.last_refresh_at
     and new.next_refresh_at is not distinct from old.next_refresh_at then
    new.next_refresh_at := old.next_refresh_at;
    return new;
  end if;

  p := h::bigint * 3600;
  o := (('x' || substr(md5(coalesce(new.listing_id, new.service_id)::text), 1, 8))::bit(32)::bigint % p);
  e := floor(extract(epoch from now()))::bigint;
  new.next_refresh_at := to_timestamp(((e - o) / p + 1) * p + o);
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.process_due_listing_refreshes(p_batch_size integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  rec RECORD;
  v_now timestamptz := now();
  v_interval integer;
  v_sub_id uuid;
  v_stagger_minutes integer;
  v_next timestamptz;
  v_seller_active boolean;
  v_item_published boolean;
  v_item_public boolean;
  v_quota integer;
  v_refreshed_products integer := 0;
  v_refreshed_services integer := 0;
  v_paused integer := 0;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('zitro_process_due_listing_refreshes')) THEN
    RETURN jsonb_build_object(
      'processed_count', 0,
      'refreshed_products', 0,
      'refreshed_services', 0,
      'paused_count', 0,
      'skipped_concurrent', true,
      'executed_at', v_now
    );
  END IF;

  PERFORM set_config('app.in_discovery_refresh', 'true', true);

  FOR rec IN
    SELECT *
    FROM public.listing_refresh_schedules
    WHERE refresh_status = 'active'
      AND next_refresh_at <= v_now
    ORDER BY next_refresh_at ASC
    LIMIT greatest(1, least(coalesce(p_batch_size, 100), 500))
    FOR UPDATE SKIP LOCKED
  LOOP
    SELECT (status = 'active') INTO v_seller_active FROM public.sellers WHERE id = rec.seller_id;

    IF rec.item_kind = 'product' THEN
      SELECT (status = 'published'), (quota_paused_at IS NULL)
      INTO v_item_published, v_item_public
      FROM public.listings WHERE id = rec.listing_id;
      v_quota := public.seller_entitlement(rec.seller_id, 'max_active_listings');
    ELSE
      SELECT (status = 'published'), (quota_paused_at IS NULL)
      INTO v_item_published, v_item_public
      FROM public.services WHERE id = rec.service_id;
      v_quota := public.seller_entitlement(rec.seller_id, 'max_active_services');
    END IF;

    IF NOT coalesce(v_seller_active, false)
       OR NOT coalesce(v_item_published, false)
       OR NOT coalesce(v_item_public, false)
       OR coalesce(v_quota, 0) <= 0 THEN
      UPDATE public.listing_refresh_schedules
      SET refresh_status = 'paused',
          pause_reason = CASE
            WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive'
            WHEN NOT coalesce(v_item_published, false) THEN 'item_not_published'
            WHEN NOT coalesce(v_item_public, false) THEN 'item_not_public'
            ELSE 'entitlement_exhausted'
          END,
          updated_at = v_now
      WHERE id = rec.id;
      v_paused := v_paused + 1;
      CONTINUE;
    END IF;

    v_interval := GREATEST(1, public.seller_refresh_interval_hours(rec.seller_id));
    v_sub_id := public.active_seller_subscription_id(rec.seller_id);
    v_stagger_minutes := abs(('x' || substr(md5(coalesce(rec.listing_id, rec.service_id)::text), 1, 6))::bit(24)::integer) % 45;
    v_next := v_now + make_interval(hours => v_interval, mins => v_stagger_minutes);

    IF rec.item_kind = 'product' THEN
      UPDATE public.listings
      SET last_discovery_refresh_at = v_now,
          refresh_count = refresh_count + 1
      WHERE id = rec.listing_id AND status = 'published';
      v_refreshed_products := v_refreshed_products + 1;
    ELSE
      UPDATE public.services
      SET last_discovery_refresh_at = v_now,
          refresh_count = refresh_count + 1
      WHERE id = rec.service_id AND status = 'published';
      v_refreshed_services := v_refreshed_services + 1;
    END IF;

    UPDATE public.listing_refresh_schedules
    SET last_refresh_at = v_now,
        next_refresh_at = v_next,
        interval_hours = v_interval,
        subscription_id = v_sub_id,
        refresh_count = refresh_count + 1,
        updated_at = v_now
    WHERE id = rec.id;

    INSERT INTO public.listing_refresh_events (
      schedule_id, item_kind, listing_id, service_id, seller_id,
      interval_hours, refreshed_at, next_refresh_at
    )
    VALUES (
      rec.id, rec.item_kind, rec.listing_id, rec.service_id, rec.seller_id,
      v_interval, v_now, v_next
    );
  END LOOP;

  RETURN jsonb_build_object(
    'processed_count', v_refreshed_products + v_refreshed_services + v_paused,
    'refreshed_products', v_refreshed_products,
    'refreshed_services', v_refreshed_services,
    'paused_count', v_paused,
    'executed_at', v_now
  );
END;
$function$;

COMMIT;
