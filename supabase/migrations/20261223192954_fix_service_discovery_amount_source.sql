CREATE OR REPLACE FUNCTION public.get_discovery_feed_candidates_v2(p_mode text DEFAULT 'product'::text, p_category text DEFAULT NULL::text, p_subcategory text DEFAULT NULL::text, p_city text DEFAULT NULL::text, p_state text DEFAULT NULL::text, p_country_code text DEFAULT NULL::text, p_viewer_city text DEFAULT NULL::text, p_viewer_state text DEFAULT NULL::text, p_viewer_country_code text DEFAULT NULL::text, p_viewer_lat numeric DEFAULT NULL::numeric, p_viewer_lng numeric DEFAULT NULL::numeric, p_limit integer DEFAULT 1500)
 RETURNS TABLE(entity_type text, id uuid, slug text, title text, description text, amount numeric, currency_code text, price_unit text, is_starting_price boolean, city text, state text, location_country text, category_id uuid, category_name text, category_slug text, subcategory_id uuid, subcategory_name text, subcategory_slug text, seller_id uuid, seller_name text, seller_slug text, seller_verified boolean, seller_avatar_path text, seller_plan_name text, seller_plan_icon_key text, primary_path text, quality_score integer, published_at timestamp with time zone, last_discovery_refresh_at timestamp with time zone, distance_km numeric, location_precision text, location_tier integer, is_explicit_match boolean)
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
        sv.id, sv.slug, sv.title, sv.description, sv.amount AS amount,
        coalesce(sv.currency_code, 'NGN') AS currency_code, sv.price_unit, true AS is_starting_price,
        coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), ''), item_city.name, st_city.name) AS eff_city,
        coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        sv.category_id, c.name AS category_name, c.slug AS category_slug,
        sv.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS seller_avatar_path,
        coalesce(
          (SELECT pm.plan_name FROM public.public_active_seller_plan_marks(ARRAY[s.id]) pm LIMIT 1),
          NULL
        ) AS seller_plan_name,
        coalesce(
          (SELECT pm.icon_key FROM public.public_active_seller_plan_marks(ARRAY[s.id]) pm LIMIT 1),
          NULL
        ) AS seller_plan_icon_key,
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
        coalesce(
          (SELECT pm.plan_name FROM public.public_active_seller_plan_marks(ARRAY[s.id]) pm LIMIT 1),
          NULL
        ) AS seller_plan_name,
        coalesce(
          (SELECT pm.icon_key FROM public.public_active_seller_plan_marks(ARRAY[s.id]) pm LIMIT 1),
          NULL
        ) AS seller_plan_icon_key,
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
$function$

