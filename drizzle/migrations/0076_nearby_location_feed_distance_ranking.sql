CREATE OR REPLACE FUNCTION public.search_location_feed_nearby_v3(p_query text DEFAULT NULL::text, p_min_lat numeric DEFAULT NULL::numeric, p_max_lat numeric DEFAULT NULL::numeric, p_min_lng numeric DEFAULT NULL::numeric, p_max_lng numeric DEFAULT NULL::numeric, p_category text DEFAULT NULL::text, p_limit integer DEFAULT 24, p_offset integer DEFAULT 0, p_city text DEFAULT NULL::text, p_state text DEFAULT NULL::text, p_country_code text DEFAULT NULL::text, p_viewer_lat numeric DEFAULT NULL::numeric, p_viewer_lng numeric DEFAULT NULL::numeric, p_radius_km numeric DEFAULT NULL::numeric)
 RETURNS TABLE(entity_type text, id uuid, slug text, title text, description text, amount numeric, currency_code text, price_unit text, is_starting_price boolean, city text, state text, lat numeric, lng numeric, location_precision text, primary_media_path text, seller_name text, seller_slug text, seller_verified boolean, score real, total_count bigint, distance_km numeric)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
BEGIN
  IF p_radius_km IS NOT NULL AND (p_radius_km <= 0 OR p_radius_km > 1000 OR p_viewer_lat IS NULL OR p_viewer_lng IS NULL OR p_viewer_lat NOT BETWEEN -90 AND 90 OR p_viewer_lng NOT BETWEEN -180 AND 180) THEN
    RAISE EXCEPTION 'INVALID_DISCOVERY_RADIUS';
  END IF;
  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;

    BEGIN
      strict_tsq := to_tsquery('english', string_agg(quote_literal(w) || ':*', ' & '))
      FROM unnest(regexp_split_to_array(cleaned_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := NULL;
    END;

    BEGIN
      expanded_tsq := to_tsquery('english', string_agg(quote_literal(w) || ':*', ' | '))
      FROM unnest(regexp_split_to_array(public.expand_search_query(cleaned_q), '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      expanded_tsq := NULL;
    END;
  END IF;

  RETURN QUERY
  WITH product_candidates AS (
    SELECT
      'product'::text AS entity_type,
      l.id, l.slug, l.title, l.description, l.amount, l.currency_code, l.price_unit, l.is_starting_price,
      coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) AS city,
      coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS state,
      coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) AS lat,
      coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) AS lng,
      CASE
        WHEN l.location_precision IN ('approximate_city','exact_storefront','exact_entity') THEN l.location_precision
        WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) IS NOT NULL AND coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) IS NOT NULL THEN (6371 * acos(least(1,greatest(-1,cos(radians(p_viewer_lat::double precision))*cos(radians((coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude))::double precision))*cos(radians((coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude))::double precision)-radians(p_viewer_lng::double precision))+sin(radians(p_viewer_lat::double precision))*sin(radians((coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude))::double precision))))))::numeric ELSE NULL::numeric END AS distance_km,
      (SELECT ma.storage_path FROM public.listing_media lm JOIN public.media_assets ma ON ma.id = lm.media_id WHERE lm.listing_id = l.id ORDER BY (lm.role = 'primary') DESC, lm.position ASC LIMIT 1) AS primary_media_path,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        CASE WHEN nq IS NULL THEN (l.quality_score * 0.35)
        ELSE
          (CASE WHEN lower(l.title) = nq OR lower(l.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
          (CASE WHEN position(cleaned_q IN lower(l.title)) > 0 THEN 18.0 ELSE 0.0 END) +
          (CASE WHEN strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq THEN ts_rank_cd(l.search_tsv, strict_tsq) * 20.0 + 10.0 ELSE 0.0 END) +
          (CASE WHEN expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq THEN ts_rank_cd(l.search_tsv, expanded_tsq) * 10.0 + 5.0 ELSE 0.0 END) +
          (extensions.word_similarity(cleaned_q, l.search_text) * 12.0)
        END + (CASE WHEN s.is_verified THEN 0.5 ELSE 0.0 END)
      )::real AS score,
      l.published_at
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.cities city_ref ON city_ref.id = l.location_city_id
    LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
    WHERE l.status = 'published'
      AND s.status = 'active'
      AND public.seller_entitlement(s.id, 'max_active_listings') > 0
      AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
      AND (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(l.location_country, st.country_code, s.country_code, '')) = upper(btrim(p_country_code)))
      AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(coalesce(l.state, st.state)) = public.normalize_state_key(p_state))
      AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(l.city, st.city, '')) = lower(btrim(p_city)))
      AND (
        (p_min_lat IS NULL OR coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) >= p_min_lat) AND
        (p_max_lat IS NULL OR coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) <= p_max_lat) AND
        (
          p_min_lng IS NULL OR p_max_lng IS NULL OR
          (p_min_lng <= p_max_lng AND coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) BETWEEN p_min_lng AND p_max_lng) OR
          (p_min_lng > p_max_lng AND (coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) >= p_min_lng OR coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) <= p_max_lng))
        )
      )
      AND (p_radius_km IS NULL OR (p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) IS NOT NULL AND coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) IS NOT NULL AND (6371 * acos(least(1,greatest(-1,cos(radians(p_viewer_lat::double precision))*cos(radians((coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude))::double precision))*cos(radians((coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude))::double precision)-radians(p_viewer_lng::double precision))+sin(radians(p_viewer_lat::double precision))*sin(radians((coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude))::double precision)))))) <= p_radius_km))
      AND (nq IS NULL OR (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq) OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq) OR cleaned_q <% l.search_text)
  ),
  service_candidates AS (
    SELECT
      'service'::text AS entity_type,
      sv.id, sv.slug, sv.title, sv.description, sv.amount, sv.currency_code, sv.price_unit, sv.is_starting_price,
      coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), '')) AS city,
      coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS state,
      coalesce(sv.latitude, st.latitude, city_ref.latitude) AS lat,
      coalesce(sv.longitude, st.longitude, city_ref.longitude) AS lng,
      CASE
        WHEN sv.location_precision IN ('approximate_city','exact_storefront','exact_entity') THEN sv.location_precision
        WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND coalesce(sv.latitude, st.latitude, city_ref.latitude) IS NOT NULL AND coalesce(sv.longitude, st.longitude, city_ref.longitude) IS NOT NULL THEN (6371 * acos(least(1,greatest(-1,cos(radians(p_viewer_lat::double precision))*cos(radians((coalesce(sv.latitude, st.latitude, city_ref.latitude))::double precision))*cos(radians((coalesce(sv.longitude, st.longitude, city_ref.longitude))::double precision)-radians(p_viewer_lng::double precision))+sin(radians(p_viewer_lat::double precision))*sin(radians((coalesce(sv.latitude, st.latitude, city_ref.latitude))::double precision))))))::numeric ELSE NULL::numeric END AS distance_km,
      (SELECT ma.storage_path FROM public.service_media sm JOIN public.media_assets ma ON ma.id = sm.media_id WHERE sm.service_id = sv.id ORDER BY sm.position ASC LIMIT 1) AS primary_media_path,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        CASE WHEN nq IS NULL THEN (sv.quality_score * 0.35)
        ELSE
          (CASE WHEN lower(sv.title) = nq OR lower(sv.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
          (CASE WHEN position(cleaned_q IN lower(sv.title)) > 0 THEN 18.0 ELSE 0.0 END) +
          (CASE WHEN strict_tsq IS NOT NULL AND sv.search_tsv @@ strict_tsq THEN ts_rank_cd(sv.search_tsv, strict_tsq) * 20.0 + 10.0 ELSE 0.0 END) +
          (CASE WHEN expanded_tsq IS NOT NULL AND sv.search_tsv @@ expanded_tsq THEN ts_rank_cd(sv.search_tsv, expanded_tsq) * 10.0 + 5.0 ELSE 0.0 END) +
          (extensions.word_similarity(cleaned_q, sv.search_text) * 12.0)
        END + (CASE WHEN s.is_verified THEN 0.5 ELSE 0.0 END)
      )::real AS score,
      sv.published_at
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = sv.category_id
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(st.city_id, s.city_id)
    WHERE sv.status = 'published'
      AND s.status = 'active'
      AND public.seller_entitlement(s.id, 'max_active_services') > 0
      AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
      AND (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(sv.country_code, st.country_code, s.country_code, '')) = upper(btrim(p_country_code)))
      AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(coalesce(sv.state, st.state)) = public.normalize_state_key(p_state))
      AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(sv.city, st.city, '')) = lower(btrim(p_city)))
      AND (
        (p_min_lat IS NULL OR coalesce(sv.latitude, st.latitude, city_ref.latitude) >= p_min_lat) AND
        (p_max_lat IS NULL OR coalesce(sv.latitude, st.latitude, city_ref.latitude) <= p_max_lat) AND
        (
          p_min_lng IS NULL OR p_max_lng IS NULL OR
          (p_min_lng <= p_max_lng AND coalesce(sv.longitude, st.longitude, city_ref.longitude) BETWEEN p_min_lng AND p_max_lng) OR
          (p_min_lng > p_max_lng AND (coalesce(sv.longitude, st.longitude, city_ref.longitude) >= p_min_lng OR coalesce(sv.longitude, st.longitude, city_ref.longitude) <= p_max_lng))
        )
      )
      AND (p_radius_km IS NULL OR (p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND coalesce(sv.latitude, st.latitude, city_ref.latitude) IS NOT NULL AND coalesce(sv.longitude, st.longitude, city_ref.longitude) IS NOT NULL AND (6371 * acos(least(1,greatest(-1,cos(radians(p_viewer_lat::double precision))*cos(radians((coalesce(sv.latitude, st.latitude, city_ref.latitude))::double precision))*cos(radians((coalesce(sv.longitude, st.longitude, city_ref.longitude))::double precision)-radians(p_viewer_lng::double precision))+sin(radians(p_viewer_lat::double precision))*sin(radians((coalesce(sv.latitude, st.latitude, city_ref.latitude))::double precision)))))) <= p_radius_km))
      AND (nq IS NULL OR (strict_tsq IS NOT NULL AND sv.search_tsv @@ strict_tsq) OR (expanded_tsq IS NOT NULL AND sv.search_tsv @@ expanded_tsq) OR cleaned_q <% sv.search_text)
  ),
  combined AS (
    SELECT * FROM product_candidates
    UNION ALL
    SELECT * FROM service_candidates
  )
  SELECT
    cb.entity_type, cb.id, cb.slug, cb.title, cb.description, cb.amount, cb.currency_code, cb.price_unit,
    cb.is_starting_price, cb.city, cb.state, cb.lat, cb.lng, cb.loc_precision, cb.primary_media_path,
    cb.seller_name, cb.seller_slug, cb.seller_verified, cb.score, count(*) OVER () AS total_count, cb.distance_km
  FROM combined cb
  ORDER BY cb.score DESC, cb.distance_km ASC NULLS LAST, cb.published_at DESC NULLS LAST, cb.id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$function$;
GRANT EXECUTE ON FUNCTION public.search_location_feed_nearby_v3(text,numeric,numeric,numeric,numeric,text,integer,integer,text,text,text,numeric,numeric,numeric) TO anon,authenticated;