-- Migration 0094: Global Discovery & SEO Reconciliation and Geographic RPC Fixes
-- Additive, non-destructive reconciliation applied on top of remote 0000-0093 sequence.
-- Fixes:
--   1. Seed canonical region aliases ('Abuja', 'FCT', 'Abuja FCT') on active Federal Capital Territory (FCT).
--   2. Update geo_list_regions() to match both regions.aliases and geo_aliases while enforcing is_active = true.
--   3. Update search_locations_v2() to enforce is_active = true on regions/cities (preventing merged FCT leaks)
--      and match region aliases cleanly.
--   4. Update search_services_v2() to use services.city_id and geo_city_matches_target() for metro-aware city matching
--      while preserving active subscription entitlement enforcement.
--   5. Extend refresh_geo_seo_landing_stats() to include Level 3C (Country + Region/State + Category + Subcategory)
--      so multi-city states/regions generate both category and subcategory landing pages automatically.

-- 1. Seed canonical aliases on active Federal Capital Territory (FCT) region
UPDATE public.regions
SET aliases = ARRAY(
  SELECT DISTINCT a
  FROM unnest(COALESCE(aliases, ARRAY[]::text[]) || ARRAY['Abuja', 'FCT', 'Abuja FCT', 'Federal Capital Territory']) AS a
  WHERE nullif(btrim(a), '') IS NOT NULL
  ORDER BY a
)
WHERE country_code = 'NG'
  AND is_active = true
  AND (
    lower(name) LIKE '%federal capital territory%'
    OR slug = 'federal-capital-territory'
  );

-- 2. Upgrade geo_list_regions to support alias lookup (regions.aliases + geo_aliases)
CREATE OR REPLACE FUNCTION public.geo_list_regions(
  p_country_code text,
  p_query text DEFAULT NULL::text,
  p_limit integer DEFAULT 100,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  id uuid,
  country_code text,
  code text,
  name text,
  admin_level smallint,
  admin_label text,
  latitude numeric,
  longitude numeric
)
LANGUAGE sql
STABLE
SET search_path TO 'public'
AS $function$
  SELECT r.id, r.country_code, r.code, r.name, r.admin_level, r.admin_label, r.latitude, r.longitude
  FROM public.regions r
  WHERE r.country_code = upper(p_country_code)
    AND r.is_active = true
    AND (
      nullif(btrim(p_query), '') IS NULL
      OR lower(r.name) LIKE '%' || lower(btrim(p_query)) || '%'
      OR EXISTS (
        SELECT 1
        FROM unnest(COALESCE(r.aliases, ARRAY[]::text[])) a
        WHERE lower(a) LIKE '%' || lower(btrim(p_query)) || '%'
      )
      OR EXISTS (
        SELECT 1
        FROM public.geo_aliases ga
        WHERE ga.entity_type = 'region'
          AND ga.entity_id = r.id::text
          AND ga.alias_norm LIKE '%' || lower(btrim(p_query)) || '%'
      )
    )
  ORDER BY r.name
  LIMIT least(greatest(coalesce(p_limit, 100), 1), 250)
  OFFSET greatest(coalesce(p_offset, 0), 0);
$function$;

-- 3. Upgrade search_locations_v2 to filter inactive/merged regions & cities and match region aliases
CREATE OR REPLACE FUNCTION public.search_locations_v2(
  p_query text,
  p_country_code text DEFAULT NULL::text,
  p_region_id uuid DEFAULT NULL::uuid,
  p_limit integer DEFAULT 20
)
RETURNS TABLE(
  id uuid,
  name text,
  location_type text,
  display_name text,
  country_code text,
  country_name text,
  region_id uuid,
  region_name text,
  subregion_id uuid,
  subregion_name text,
  latitude numeric,
  longitude numeric,
  is_approximate boolean
)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  WITH clean_query AS (
    SELECT btrim(lower(coalesce(p_query, ''))) AS q
  ),
  matched_countries AS (
    SELECT
      ('00000000-0000-4000-8000-' || lpad(to_hex(ascii(left(co.code, 1)) * 256 + ascii(right(co.code, 1))), 12, '0'))::uuid AS id,
      co.name,
      'country'::text AS location_type,
      co.name || ' (' || co.code || ')' AS display_name,
      co.code AS country_code,
      co.name AS country_name,
      NULL::uuid AS region_id,
      NULL::text AS region_name,
      NULL::uuid AS subregion_id,
      NULL::text AS subregion_name,
      co.latitude,
      co.longitude,
      true AS is_approximate,
      CASE
        WHEN lower(co.name) = (SELECT q FROM clean_query) OR lower(co.code) = (SELECT q FROM clean_query) THEN 0
        WHEN lower(co.name) LIKE (SELECT q FROM clean_query) || '%' THEN 1
        ELSE 3
      END AS priority
    FROM public.countries co
    WHERE (SELECT q FROM clean_query) <> ''
      AND co.is_active = true
      AND (
        lower(co.name) LIKE '%' || (SELECT q FROM clean_query) || '%'
        OR lower(co.code) = (SELECT q FROM clean_query)
      )
      AND (p_country_code IS NULL OR co.code = upper(p_country_code))
      AND p_region_id IS NULL
    ORDER BY priority, co.name
    LIMIT p_limit
  ),
  matched_cities AS (
    SELECT
      c.id,
      c.name,
      'city'::text AS location_type,
      c.name || ', ' || r.name || ', ' || co.name AS display_name,
      co.code AS country_code,
      co.name AS country_name,
      r.id AS region_id,
      r.name AS region_name,
      sr.id AS subregion_id,
      sr.name AS subregion_name,
      c.latitude,
      c.longitude,
      c.is_approximate,
      CASE
        WHEN lower(c.name) = (SELECT q FROM clean_query) THEN 1
        WHEN lower(c.name) LIKE (SELECT q FROM clean_query) || '%' THEN 2
        ELSE 3
      END AS priority
    FROM public.cities c
    JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    LEFT JOIN public.subregions sr ON sr.id = c.subregion_id
    WHERE (SELECT q FROM clean_query) <> ''
      AND c.is_active = true
      AND (
        lower(c.name) LIKE '%' || (SELECT q FROM clean_query) || '%'
        OR (c.aliases IS NOT NULL AND EXISTS (
          SELECT 1 FROM unnest(c.aliases) a WHERE lower(a) LIKE '%' || (SELECT q FROM clean_query) || '%'
        ))
      )
      AND (p_country_code IS NULL OR co.code = upper(p_country_code))
      AND (p_region_id IS NULL OR r.id = p_region_id)
    ORDER BY priority,
      CASE WHEN co.code IN ('NG','CN','GB','GH','KE','DE','AE','TR','ZA') THEN 0 ELSE 1 END,
      c.name
    LIMIT p_limit
  ),
  matched_subregions AS (
    SELECT
      sr.id,
      sr.name,
      'lga'::text AS location_type,
      sr.name || ' (Area/LGA), ' || r.name || ', ' || co.name AS display_name,
      co.code AS country_code,
      co.name AS country_name,
      r.id AS region_id,
      r.name AS region_name,
      sr.id AS subregion_id,
      sr.name AS subregion_name,
      sr.latitude,
      sr.longitude,
      true AS is_approximate,
      CASE
        WHEN lower(sr.name) = (SELECT q FROM clean_query) THEN 1
        WHEN lower(sr.name) LIKE (SELECT q FROM clean_query) || '%' THEN 2
        ELSE 3
      END AS priority
    FROM public.subregions sr
    JOIN public.regions r ON r.id = sr.region_id AND r.is_active = true
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    WHERE (SELECT q FROM clean_query) <> ''
      AND lower(sr.name) LIKE '%' || (SELECT q FROM clean_query) || '%'
      AND (p_country_code IS NULL OR co.code = upper(p_country_code))
      AND (p_region_id IS NULL OR r.id = p_region_id)
    ORDER BY priority, sr.name
    LIMIT p_limit
  ),
  matched_regions AS (
    SELECT
      r.id,
      r.name,
      'region'::text AS location_type,
      r.name || ', ' || co.name AS display_name,
      co.code AS country_code,
      co.name AS country_name,
      r.id AS region_id,
      r.name AS region_name,
      NULL::uuid AS subregion_id,
      NULL::text AS subregion_name,
      COALESCE(r.latitude, co.latitude) AS latitude,
      COALESCE(r.longitude, co.longitude) AS longitude,
      true AS is_approximate,
      CASE
        WHEN lower(r.name) = (SELECT q FROM clean_query) THEN 1
        WHEN lower(r.name) LIKE (SELECT q FROM clean_query) || '%' THEN 2
        ELSE 3
      END AS priority
    FROM public.regions r
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    WHERE (SELECT q FROM clean_query) <> ''
      AND r.is_active = true
      AND (
        lower(r.name) LIKE '%' || (SELECT q FROM clean_query) || '%'
        OR EXISTS (
          SELECT 1 FROM unnest(COALESCE(r.aliases, ARRAY[]::text[])) a
          WHERE lower(a) LIKE '%' || (SELECT q FROM clean_query) || '%'
        )
        OR EXISTS (
          SELECT 1 FROM public.geo_aliases ga
          WHERE ga.entity_type = 'region'
            AND ga.entity_id = r.id::text
            AND ga.alias_norm LIKE '%' || (SELECT q FROM clean_query) || '%'
        )
      )
      AND (p_country_code IS NULL OR co.code = upper(p_country_code))
      AND (p_region_id IS NULL OR r.id = p_region_id)
    ORDER BY priority, r.name
    LIMIT p_limit
  )
  SELECT id, name, location_type, display_name, country_code, country_name,
         region_id, region_name, subregion_id, subregion_name, latitude, longitude, is_approximate
  FROM (
    SELECT * FROM matched_countries
    UNION ALL
    SELECT * FROM matched_cities
    UNION ALL
    SELECT * FROM matched_regions
    UNION ALL
    SELECT * FROM matched_subregions
  ) u
  ORDER BY priority,
    CASE location_type WHEN 'country' THEN 0 WHEN 'city' THEN 1 WHEN 'region' THEN 2 ELSE 3 END,
    name
  LIMIT p_limit;
$function$;

-- 4. Upgrade search_services_v2 to support services.city_id & metro-aware city matching via geo_city_matches_target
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
  country_code text,
  category_name text,
  category_slug text,
  seller_name text,
  seller_slug text,
  seller_verified boolean,
  media_path text,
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
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
BEGIN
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
      CASE WHEN nq IS NOT NULL THEN extensions.word_similarity(cleaned_q, sv.search_text) ELSE 0.0 END AS trgm_sim
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = sv.category_id
    LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(sv.city_id, st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
    WHERE sv.status = 'published'
      AND s.status = 'active'
      AND public.seller_entitlement(s.id, 'max_active_services') > 0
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
  ORDER BY x.expanded_flag ASC, x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$function$;

-- 5. Extend refresh_geo_seo_landing_stats() to include Level 3C (Country + Region/State + Category + Subcategory)
CREATE OR REPLACE FUNCTION public.refresh_geo_seo_landing_stats()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg jsonb;
  v_min_listings int := 3;
  v_min_sellers int := 1;
  v_inc_country_cat boolean := true;
  v_inc_loc_cat boolean := true;
  v_inc_loc_sub boolean := true;
  v_upserted int := 0;
  v_deactivated int := 0;
  v_indexable_total int := 0;
BEGIN
  SELECT value INTO v_cfg
  FROM public.app_settings
  WHERE key = 'geo_seo_eligibility_config';

  IF v_cfg IS NOT NULL THEN
    v_min_listings := GREATEST(1, COALESCE((v_cfg->>'min_listings')::int, 3));
    v_min_sellers := GREATEST(1, COALESCE((v_cfg->>'min_distinct_sellers')::int, 1));
    v_inc_country_cat := COALESCE((v_cfg->>'include_country_category')::boolean, true);
    v_inc_loc_cat := COALESCE((v_cfg->>'include_location_category')::boolean, true);
    v_inc_loc_sub := COALESCE((v_cfg->>'include_location_subcategory')::boolean, true);
  END IF;

  CREATE TEMP TABLE _fresh_landing_stats ON COMMIT DROP AS
  WITH eligible_sellers AS (
    SELECT s.id AS seller_id
    FROM public.sellers s
    WHERE s.status = 'active'
      AND public.is_seller_discovery_eligible(s.id, 'max_active_listings')
  ),
  base_listings AS (
    SELECT
      l.id AS listing_id,
      l.seller_id,
      l.amount,
      l.currency_code,
      COALESCE(l.updated_at, l.published_at, l.created_at) AS updated_at,
      cat.id AS category_id,
      cat.slug AS category_slug,
      cat.name AS category_name,
      sub.id AS subcategory_id,
      sub.slug AS subcategory_slug,
      sub.name AS subcategory_name,
      co.code AS country_code,
      co.slug AS country_slug,
      co.name AS country_name,
      co.is_discovery_enabled,
      c.id AS city_id,
      c.slug AS city_slug,
      c.name AS city_name,
      mc.id AS metro_city_id,
      mc.slug AS metro_city_slug,
      mc.name AS metro_city_name,
      r.id AS region_id,
      r.slug AS region_slug,
      r.name AS region_name
    FROM public.listings l
    JOIN eligible_sellers es ON es.seller_id = l.seller_id
    JOIN public.categories cat ON cat.id = l.category_id AND cat.is_active = true
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id AND sub.is_active = true
    LEFT JOIN public.cities c ON c.id = l.location_city_id AND c.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    LEFT JOIN public.regions r ON r.id = COALESCE(c.region_id, l.location_region_id) AND r.is_active = true
    JOIN public.countries co ON co.code = COALESCE(r.country_code, l.location_country) AND co.is_active = true
    WHERE l.status = 'published'
      AND co.slug IS NOT NULL
  ),
  buckets AS (
    -- Level 1: Country + Category
    SELECT
      '/l/' || bl.country_slug || '/' || bl.category_slug AS canonical_path,
      'country_category'::text AS page_level,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      NULL::text AS location_entity_type, NULL::uuid AS location_entity_id,
      NULL::text AS location_slug, NULL::text AS location_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid AS subcategory_id, NULL::text AS subcategory_slug, NULL::text AS subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl

    UNION

    -- Level 2A: Country + Direct City + Category
    SELECT
      '/l/' || bl.country_slug || '/' || bl.city_slug || '/' || bl.category_slug,
      'location_category'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.city_id, bl.city_slug, bl.city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid, NULL::text, NULL::text,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.city_id IS NOT NULL AND bl.city_slug IS NOT NULL

    UNION

    -- Level 2B: Country + Metro Rollup City + Category
    SELECT
      '/l/' || bl.country_slug || '/' || bl.metro_city_slug || '/' || bl.category_slug,
      'location_category'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.metro_city_id, bl.metro_city_slug, bl.metro_city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid, NULL::text, NULL::text,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.metro_city_id IS NOT NULL AND bl.metro_city_slug IS NOT NULL AND bl.metro_city_id <> bl.city_id

    UNION

    -- Level 2C: Country + Region/State + Category
    SELECT
      '/l/' || bl.country_slug || '/' || bl.region_slug || '/' || bl.category_slug,
      'location_category'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'region'::text, bl.region_id, bl.region_slug, bl.region_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid, NULL::text, NULL::text,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.region_id IS NOT NULL
      AND bl.region_slug IS NOT NULL
      AND bl.region_slug <> COALESCE(bl.city_slug, '')
      AND bl.region_slug <> COALESCE(bl.metro_city_slug, '')

    UNION

    -- Level 3A: Country + Direct City + Category + Subcategory
    SELECT
      '/l/' || bl.country_slug || '/' || bl.city_slug || '/' || bl.category_slug || '/' || bl.subcategory_slug,
      'location_subcategory'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.city_id, bl.city_slug, bl.city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      bl.subcategory_id, bl.subcategory_slug, bl.subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.city_id IS NOT NULL AND bl.city_slug IS NOT NULL AND bl.subcategory_id IS NOT NULL AND bl.subcategory_slug IS NOT NULL

    UNION

    -- Level 3B: Country + Metro Rollup City + Category + Subcategory
    SELECT
      '/l/' || bl.country_slug || '/' || bl.metro_city_slug || '/' || bl.category_slug || '/' || bl.subcategory_slug,
      'location_subcategory'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.metro_city_id, bl.metro_city_slug, bl.metro_city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      bl.subcategory_id, bl.subcategory_slug, bl.subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.metro_city_id IS NOT NULL AND bl.metro_city_slug IS NOT NULL AND bl.metro_city_id <> bl.city_id
      AND bl.subcategory_id IS NOT NULL AND bl.subcategory_slug IS NOT NULL

    UNION

    -- Level 3C: Country + Region/State + Category + Subcategory
    SELECT
      '/l/' || bl.country_slug || '/' || bl.region_slug || '/' || bl.category_slug || '/' || bl.subcategory_slug,
      'location_subcategory'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'region'::text, bl.region_id, bl.region_slug, bl.region_name,
      bl.category_id, bl.category_slug, bl.category_name,
      bl.subcategory_id, bl.subcategory_slug, bl.subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.region_id IS NOT NULL
      AND bl.region_slug IS NOT NULL
      AND bl.subcategory_id IS NOT NULL
      AND bl.subcategory_slug IS NOT NULL
      AND bl.region_slug <> COALESCE(bl.city_slug, '')
      AND bl.region_slug <> COALESCE(bl.metro_city_slug, '')
  ),
  agg AS (
    SELECT
      b.canonical_path, b.page_level, b.country_code, b.country_slug, b.country_name, b.is_discovery_enabled,
      b.location_entity_type, b.location_entity_id, b.location_slug, b.location_name,
      b.category_id, b.category_slug, b.category_name,
      b.subcategory_id, b.subcategory_slug, b.subcategory_name,
      COUNT(DISTINCT b.listing_id)::int AS eligible_listing_count,
      COUNT(DISTINCT b.seller_id)::int AS distinct_seller_count,
      MIN(b.amount) FILTER (WHERE b.amount IS NOT NULL AND b.amount > 0) AS min_amount,
      MAX(b.amount) FILTER (WHERE b.amount IS NOT NULL AND b.amount > 0) AS max_amount,
      (ARRAY_AGG(b.currency_code ORDER BY b.updated_at DESC) FILTER (WHERE b.currency_code IS NOT NULL))[1] AS primary_currency_code,
      MAX(b.updated_at) AS last_listing_updated_at
    FROM buckets b
    GROUP BY
      b.canonical_path, b.page_level, b.country_code, b.country_slug, b.country_name, b.is_discovery_enabled,
      b.location_entity_type, b.location_entity_id, b.location_slug, b.location_name,
      b.category_id, b.category_slug, b.category_name,
      b.subcategory_id, b.subcategory_slug, b.subcategory_name
  ),
  evaluated AS (
    SELECT
      a.*,
      (
        a.location_entity_type = 'region'
        AND EXISTS (
          SELECT 1
          FROM agg city_agg
          JOIN public.cities c ON c.id = city_agg.location_entity_id
          WHERE city_agg.location_entity_type = 'city'
            AND c.region_id = a.location_entity_id
            AND city_agg.category_id = a.category_id
            AND city_agg.subcategory_id IS NOT DISTINCT FROM a.subcategory_id
            AND city_agg.eligible_listing_count = a.eligible_listing_count
        )
      ) AS is_redundant_region
    FROM agg a
  )
  SELECT
    e.canonical_path, e.page_level, e.country_code, e.country_slug, e.country_name,
    e.location_entity_type, e.location_entity_id, e.location_slug, e.location_name,
    e.category_id, e.category_slug, e.category_name,
    e.subcategory_id, e.subcategory_slug, e.subcategory_name,
    e.eligible_listing_count, e.distinct_seller_count, e.min_amount, e.max_amount, e.primary_currency_code,
    (
      e.is_discovery_enabled = true
      AND e.eligible_listing_count >= v_min_listings
      AND e.distinct_seller_count >= v_min_sellers
      AND NOT e.is_redundant_region
      AND (
        (e.page_level = 'country_category' AND v_inc_country_cat)
        OR (e.page_level = 'location_category' AND v_inc_loc_cat)
        OR (e.page_level = 'location_subcategory' AND v_inc_loc_sub)
      )
    ) AS is_indexable,
    CASE
      WHEN e.is_discovery_enabled <> true THEN 'country_not_enabled'
      WHEN e.eligible_listing_count < v_min_listings THEN 'below_listing_threshold'
      WHEN e.distinct_seller_count < v_min_sellers THEN 'below_seller_threshold'
      WHEN e.is_redundant_region THEN 'redundant_with_city_or_metro'
      WHEN (e.page_level = 'country_category' AND NOT v_inc_country_cat)
        OR (e.page_level = 'location_category' AND NOT v_inc_loc_cat)
        OR (e.page_level = 'location_subcategory' AND NOT v_inc_loc_sub) THEN 'page_level_disabled'
      ELSE NULL
    END AS ineligible_reason,
    e.last_listing_updated_at
  FROM evaluated e;

  INSERT INTO public.geo_seo_landing_stats (
    canonical_path, page_level, country_code, country_slug, country_name,
    location_entity_type, location_entity_id, location_slug, location_name,
    category_id, category_slug, category_name,
    subcategory_id, subcategory_slug, subcategory_name,
    eligible_listing_count, distinct_seller_count, min_amount, max_amount,
    primary_currency_code, is_indexable, ineligible_reason, last_listing_updated_at, refreshed_at
  )
  SELECT
    canonical_path, page_level, country_code, country_slug, country_name,
    location_entity_type, location_entity_id, location_slug, location_name,
    category_id, category_slug, category_name,
    subcategory_id, subcategory_slug, subcategory_name,
    eligible_listing_count, distinct_seller_count, min_amount, max_amount,
    primary_currency_code, is_indexable, ineligible_reason, last_listing_updated_at, now()
  FROM _fresh_landing_stats
  ON CONFLICT (canonical_path) DO UPDATE SET
    page_level = EXCLUDED.page_level,
    country_code = EXCLUDED.country_code,
    country_slug = EXCLUDED.country_slug,
    country_name = EXCLUDED.country_name,
    location_entity_type = EXCLUDED.location_entity_type,
    location_entity_id = EXCLUDED.location_entity_id,
    location_slug = EXCLUDED.location_slug,
    location_name = EXCLUDED.location_name,
    category_id = EXCLUDED.category_id,
    category_slug = EXCLUDED.category_slug,
    category_name = EXCLUDED.category_name,
    subcategory_id = EXCLUDED.subcategory_id,
    subcategory_slug = EXCLUDED.subcategory_slug,
    subcategory_name = EXCLUDED.subcategory_name,
    eligible_listing_count = EXCLUDED.eligible_listing_count,
    distinct_seller_count = EXCLUDED.distinct_seller_count,
    min_amount = EXCLUDED.min_amount,
    max_amount = EXCLUDED.max_amount,
    primary_currency_code = EXCLUDED.primary_currency_code,
    is_indexable = EXCLUDED.is_indexable,
    ineligible_reason = EXCLUDED.ineligible_reason,
    last_listing_updated_at = EXCLUDED.last_listing_updated_at,
    refreshed_at = now();
  GET DIAGNOSTICS v_upserted = ROW_COUNT;

  UPDATE public.geo_seo_landing_stats s
  SET eligible_listing_count = 0,
      distinct_seller_count = 0,
      min_amount = NULL,
      max_amount = NULL,
      is_indexable = false,
      ineligible_reason = 'no_eligible_inventory',
      refreshed_at = now()
  WHERE NOT EXISTS (
    SELECT 1 FROM _fresh_landing_stats f WHERE f.canonical_path = s.canonical_path
  )
    AND (s.is_indexable = true OR s.eligible_listing_count > 0);
  GET DIAGNOSTICS v_deactivated = ROW_COUNT;

  SELECT count(*)::int INTO v_indexable_total
  FROM public.geo_seo_landing_stats
  WHERE is_indexable = true;

  RETURN jsonb_build_object(
    'upserted', v_upserted,
    'deactivated', v_deactivated,
    'indexable_total', v_indexable_total,
    'min_listings', v_min_listings,
    'min_distinct_sellers', v_min_sellers,
    'refreshed_at', now()
  );
END;
$function$;

-- 6. Refresh landing stats so Level 3C rows are populated immediately
SELECT public.refresh_geo_seo_landing_stats();
