CREATE OR REPLACE FUNCTION public.search_showrooms_v2(p_query text DEFAULT NULL::text, p_city text DEFAULT NULL::text, p_state text DEFAULT NULL::text, p_country_code text DEFAULT NULL::text, p_user_lat numeric DEFAULT NULL::numeric, p_user_lng numeric DEFAULT NULL::numeric, p_limit integer DEFAULT 24, p_offset integer DEFAULT 0, p_viewer_city text DEFAULT NULL::text, p_viewer_state text DEFAULT NULL::text, p_viewer_country_code text DEFAULT NULL::text, p_expand_global boolean DEFAULT true)
 RETURNS TABLE(storefront_id uuid, seller_id uuid, display_name text, slug text, tagline text, bio text, city text, state text, country_code text, is_verified boolean, active_listings_count bigint, sample_categories text[], avatar_path text, cover_path text, score real, match_reason text, distance_km numeric, location_precision text, total_count bigint, location_tier integer, is_expanded_scope boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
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
  END IF;

  RETURN QUERY
  WITH showroom_inventory AS (
    SELECT
      u.seller_id,
      count(*) AS listing_count,
      array_agg(DISTINCT u.cat_name) AS categories,
      string_agg(lower(u.title || ' ' || u.cat_name), ' ') AS inventory_corpus
    FROM (
      SELECT l.seller_id, l.title, cat.name AS cat_name
      FROM public.listings l
      JOIN public.categories cat ON cat.id = l.category_id
      WHERE l.status = 'published' AND l.quota_paused_at IS NULL
      UNION ALL
      SELECT sv.seller_id, sv.title, cat.name AS cat_name
      FROM public.services sv
      JOIN public.categories cat ON cat.id = sv.category_id
      WHERE sv.status = 'published' AND sv.quota_paused_at IS NULL
    ) u
    GROUP BY u.seller_id
  ),
  candidates AS (
    SELECT
      st.id AS storefront_id, s.id AS seller_id, st.display_name, st.slug, st.tagline, st.bio, st.city, st.state,
      coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code))) AS eff_country,
      s.is_verified, coalesce(si.listing_count, 0) AS active_listings_count,
      (coalesce(si.categories, ARRAY[]::text[]))[1:4] AS sample_categories,
      (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS avatar_path,
      (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.cover_media_id) AS cover_path,
      coalesce(st.latitude, city_ref.latitude) AS effective_lat,
      coalesce(st.longitude, city_ref.longitude) AS effective_lng,
      CASE
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      lower(concat_ws(' ', st.display_name, st.tagline, st.bio, st.city, st.state, n.name, coalesce(si.inventory_corpus, ''))) AS corpus,
      st.updated_at
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.niches n ON n.id = s.niche_id
    JOIN showroom_inventory si ON si.seller_id = s.id AND si.listing_count > 0
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code)))
    WHERE s.status = 'active'
      -- Public inventory is already constrained to published, non-sleeping rows.
      -- Avoid per-candidate seller_entitlement calls: quota reconciliation is the
      -- authoritative gate and the 41-seller production audit showed exact parity.
      AND (
        nq IS NULL
        OR lower(st.display_name) = nq
        OR position(cleaned_q IN lower(st.display_name)) > 0
        OR cleaned_q <% lower(st.display_name)
        OR position(cleaned_q IN lower(n.name)) > 0
        OR (si.inventory_corpus IS NOT NULL AND position(cleaned_q IN si.inventory_corpus) > 0)
        OR (si.inventory_corpus IS NOT NULL AND cleaned_q <% si.inventory_corpus)
      )
  ),
  with_loc AS (
    SELECT
      c.*,
      CASE WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND c.effective_lat IS NOT NULL THEN
        round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(c.effective_lat - p_user_lat) / 2.0), 2) + cos(radians(p_user_lat)) * cos(radians(c.effective_lat)) * power(sin(radians(c.effective_lng - p_user_lng) / 2.0), 2)))))::numeric, 2)
      ELSE NULL END AS calc_distance_km,
      public.compute_location_tier(v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent, c.city, c.state, c.eff_country, c.effective_lat, c.effective_lng, c.loc_precision, c.item_continent) AS loc_tier,
      (NOT v_has_explicit OR (
        (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(c.eff_country, '')) = upper(btrim(p_country_code)))
        AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(c.state) = public.normalize_state_key(p_state))
        AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(c.city, '')) = lower(btrim(p_city)))
      )) AS explicit_loc_ok
    FROM candidates c
  ),
  has_exact AS (SELECT EXISTS(SELECT 1 FROM with_loc w WHERE w.explicit_loc_ok) AS any_exact),
  scored AS (
    SELECT
      w.*, (NOT w.explicit_loc_ok) AS expanded_flag,
      (
        CASE WHEN nq IS NULL THEN 10.0 + (w.active_listings_count * 0.5)
        ELSE
          (CASE WHEN lower(w.display_name) = nq OR lower(w.display_name) = cleaned_q THEN 35.0 ELSE 0.0 END) +
          (CASE WHEN position(cleaned_q IN lower(w.display_name)) > 0 THEN 20.0 ELSE 0.0 END) +
          (extensions.word_similarity(cleaned_q, w.corpus) * 22.0) +
          (least(w.active_listings_count, 20) * 0.5)
        END +
        (CASE WHEN w.is_verified THEN 2.0 ELSE 0.0 END) +
        (CASE w.loc_tier WHEN 1 THEN 22.0 WHEN 2 THEN 16.0 WHEN 3 THEN 12.0 WHEN 4 THEN 8.0 WHEN 5 THEN 3.0 ELSE 0.0 END) +
        (CASE WHEN w.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (w.calc_distance_km / 15.0))) ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN lower(w.display_name) = nq OR lower(w.display_name) = cleaned_q THEN 'exact_name'
        WHEN position(cleaned_q IN lower(w.display_name)) > 0 THEN 'phrase_name'
        WHEN position(cleaned_q IN w.corpus) > 0 THEN 'inventory_match'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE (NOT v_has_explicit) OR w.explicit_loc_ok OR (p_expand_global AND NOT he.any_exact)
  )
  SELECT x.storefront_id, x.seller_id, x.display_name, x.slug, x.tagline, x.bio, x.city, x.state, x.eff_country, x.is_verified, x.active_listings_count, x.sample_categories, x.avatar_path, x.cover_path, x.sc, x.reason, x.calc_distance_km, x.loc_precision, count(*) OVER () AS total_count, x.loc_tier, x.expanded_flag
  FROM scored x
  ORDER BY x.expanded_flag ASC, x.sc DESC, x.is_verified DESC, x.updated_at DESC, x.storefront_id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$function$

