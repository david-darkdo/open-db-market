-- Migration: 0035_global_search_intelligence.sql
-- Description: Phase 2B Global Search Intelligence, Location Discovery & Map-Led Retrieval Architecture

-- ============================================================================
-- 1. Precision Location Columns (Additive, Non-Destructive)
-- ============================================================================

ALTER TABLE public.listings
  ADD COLUMN IF NOT EXISTS latitude numeric,
  ADD COLUMN IF NOT EXISTS longitude numeric,
  ADD COLUMN IF NOT EXISTS location_precision text NOT NULL DEFAULT 'approximate_city';

ALTER TABLE public.storefronts
  ADD COLUMN IF NOT EXISTS latitude numeric,
  ADD COLUMN IF NOT EXISTS longitude numeric,
  ADD COLUMN IF NOT EXISTS location_precision text NOT NULL DEFAULT 'approximate_city';

ALTER TABLE public.services
  ADD COLUMN IF NOT EXISTS latitude numeric,
  ADD COLUMN IF NOT EXISTS longitude numeric,
  ADD COLUMN IF NOT EXISTS location_precision text NOT NULL DEFAULT 'approximate_city';

-- ============================================================================
-- 2. Geographic & Query Performance Indexes
-- ============================================================================

CREATE INDEX IF NOT EXISTS idx_cities_lat_lng
  ON public.cities (latitude, longitude)
  WHERE latitude IS NOT NULL AND longitude IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_cities_name_trgm
  ON public.cities USING gin (lower(name) extensions.gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_storefronts_search_tsv
  ON public.storefronts USING gin (to_tsvector('english', display_name || ' ' || coalesce(tagline, '') || ' ' || coalesce(bio, '')));

CREATE INDEX IF NOT EXISTS idx_services_category_sub
  ON public.services (category_id, subcategory_id)
  WHERE status = 'published';

CREATE INDEX IF NOT EXISTS idx_sellers_active_mode
  ON public.sellers (status, mode)
  WHERE status = 'active';

-- ============================================================================
-- 3. Search Analytics & Event Telemetry (Privacy-Preserving)
-- ============================================================================

CREATE TABLE IF NOT EXISTS public.search_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  query_raw text NOT NULL,
  query_normalized text NOT NULL,
  detected_intent text NOT NULL,
  section_tab text NOT NULL DEFAULT 'products',
  results_count integer NOT NULL DEFAULT 0,
  selected_id uuid,
  selected_type text,
  user_city text,
  user_country text,
  duration_ms integer NOT NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

ALTER TABLE public.search_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS search_events_insert_all ON public.search_events;
CREATE POLICY search_events_insert_all ON public.search_events
  FOR INSERT TO anon, authenticated, service_role
  WITH CHECK (char_length(query_raw) <= 250);

DROP POLICY IF EXISTS search_events_select_admin ON public.search_events;
CREATE POLICY search_events_select_admin ON public.search_events
  FOR SELECT TO authenticated, service_role
  USING (public.is_admin() OR auth.role() = 'service_role');

GRANT INSERT ON public.search_events TO anon, authenticated, service_role;
GRANT SELECT ON public.search_events TO service_role;

-- ============================================================================
-- 4. search_products_v2 (Physical Product Listings)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.search_products_v2(
  p_query text DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_subcategory text DEFAULT NULL,
  p_min_price numeric DEFAULT NULL,
  p_max_price numeric DEFAULT NULL,
  p_city text DEFAULT NULL,
  p_state text DEFAULT NULL,
  p_country_code text DEFAULT NULL,
  p_user_lat numeric DEFAULT NULL,
  p_user_lng numeric DEFAULT NULL,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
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
  total_count bigint
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  nq text;
  cleaned_q text;
  expanded_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
  dims_q text;
  tok_arr text[];
  tok_count int := 0;
BEGIN
  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|the|a|an)\M', ' ', 'gi'));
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
      l.id,
      l.slug,
      l.title,
      l.amount,
      l.currency_code,
      l.price_unit,
      l.is_starting_price,
      l.city,
      l.state,
      l.location_country,
      c.name AS category_name,
      c.slug AS category_slug,
      sub.name AS subcategory_name,
      sub.slug AS subcategory_slug,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        SELECT ma.storage_path
        FROM public.listing_media lm
        JOIN public.media_assets ma ON ma.id = lm.media_id
        WHERE lm.listing_id = l.id
        ORDER BY (lm.role = 'primary') DESC, lm.position ASC
        LIMIT 1
      ) AS primary_path,
      l.quality_score,
      coalesce(l.last_discovery_refresh_at, l.published_at, l.created_at) AS effective_refresh_at,
      l.published_at,
      coalesce(l.latitude, city_ref.latitude) AS effective_lat,
      coalesce(l.longitude, city_ref.longitude) AS effective_lng,
      CASE
        WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND coalesce(l.latitude, city_ref.latitude) IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(
            power(sin(radians(coalesce(l.latitude, city_ref.latitude) - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(coalesce(l.latitude, city_ref.latitude))) *
            power(sin(radians(coalesce(l.longitude, city_ref.longitude) - p_user_lng) / 2.0), 2)
          )))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      l.search_text,
      l.search_tsv,
      CASE
        WHEN tok_count > 0 THEN
          (SELECT count(*)::real / tok_count::real
           FROM unnest(tok_arr) AS tk
           WHERE position(tk IN l.search_text) > 0)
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
    LEFT JOIN public.cities city_ref ON city_ref.id = l.location_city_id
    WHERE l.status = 'published'
      AND s.status = 'active'
      AND (p_category IS NULL OR c.slug = p_category)
      AND (p_subcategory IS NULL OR sub.slug = p_subcategory)
      AND (p_city IS NULL OR lower(l.city) = lower(p_city))
      AND (p_state IS NULL OR lower(l.state) = lower(p_state))
      AND (p_country_code IS NULL OR upper(l.location_country) = upper(p_country_code))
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
  scored AS (
    SELECT
      b.*,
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
        (CASE WHEN b.seller_verified THEN 0.5 ELSE 0.0 END) +
        (CASE WHEN b.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (b.calc_distance_km / 15.0))) ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN b.search_text) > 0 THEN 'exact_specs'
        WHEN lower(b.title) = nq OR lower(b.title) = cleaned_q THEN 'exact_title'
        WHEN strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq THEN 'exact_phrase'
        WHEN expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq THEN 'synonym'
        ELSE 'fuzzy'
      END AS reason
    FROM base b
    WHERE nq IS NULL
       OR b.token_coverage >= (CASE WHEN tok_count >= 2 THEN 0.5 ELSE 0.34 END)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.trgm_sim >= 0.40
  )
  SELECT
    x.id,
    x.slug,
    x.title,
    x.amount,
    x.currency_code,
    x.price_unit,
    x.is_starting_price,
    x.city,
    x.state,
    x.location_country,
    x.category_name,
    x.category_slug,
    x.subcategory_name,
    x.subcategory_slug,
    x.seller_name,
    x.seller_slug,
    x.seller_verified,
    x.primary_path,
    x.sc,
    x.reason,
    x.calc_distance_km,
    x.loc_precision,
    count(*) OVER () AS total_count
  FROM scored x
  ORDER BY x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

-- ============================================================================
-- 5. search_services_v2 (Service Offerings)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.search_services_v2(
  p_query text DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_subcategory text DEFAULT NULL,
  p_city text DEFAULT NULL,
  p_state text DEFAULT NULL,
  p_country_code text DEFAULT NULL,
  p_user_lat numeric DEFAULT NULL,
  p_user_lng numeric DEFAULT NULL,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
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
  total_count bigint
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  nq text;
  cleaned_q text;
  expanded_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
BEGIN
  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|the|a|an)\M', ' ', 'gi'));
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
      sv.city,
      sv.state,
      sv.country_code,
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
        ORDER BY sm.position ASC
        LIMIT 1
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
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND coalesce(sv.latitude, st.latitude, city_ref.latitude) IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(
            power(sin(radians(coalesce(sv.latitude, st.latitude, city_ref.latitude) - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(coalesce(sv.latitude, st.latitude, city_ref.latitude))) *
            power(sin(radians(coalesce(sv.longitude, st.longitude, city_ref.longitude) - p_user_lng) / 2.0), 2)
          )))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      sv.search_text,
      sv.search_tsv,
      CASE
        WHEN nq IS NOT NULL THEN extensions.word_similarity(cleaned_q, sv.search_text)
        ELSE 0.0
      END AS trgm_sim
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = sv.category_id
    LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
    LEFT JOIN public.cities city_ref ON city_ref.id = st.city_id
    WHERE sv.status = 'published'
      AND s.status = 'active'
      AND (p_category IS NULL OR c.slug = p_category)
      AND (p_subcategory IS NULL OR sub.slug = p_subcategory)
      AND (p_city IS NULL OR lower(sv.city) = lower(p_city))
      AND (p_state IS NULL OR lower(sv.state) = lower(p_state))
      AND (p_country_code IS NULL OR upper(sv.country_code) = upper(p_country_code))
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND sv.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND sv.search_tsv @@ expanded_tsq)
        OR cleaned_q <% sv.search_text
        OR extensions.word_similarity(cleaned_q, lower(sv.title)) >= 0.45
      )
  ),
  scored AS (
    SELECT
      b.*,
      (
        CASE
          WHEN nq IS NULL THEN
            (b.quality_score * 0.35) +
            (4.0 / (1.0 + greatest(0.0, extract(epoch FROM (now() - b.effective_refresh_at)) / 43200.0)))
          ELSE
            (CASE WHEN lower(b.title) = nq OR lower(b.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
            (CASE WHEN position(cleaned_q IN lower(b.title)) > 0 THEN 18.0 ELSE 0.0 END) +
            (CASE WHEN strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq THEN ts_rank_cd(b.search_tsv, strict_tsq) * 22.0 + 12.0 ELSE 0.0 END) +
            (CASE WHEN expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq THEN ts_rank_cd(b.search_tsv, expanded_tsq) * 10.0 + 5.0 ELSE 0.0 END) +
            (b.trgm_sim * 16.0) +
            (b.quality_score * 0.25)
        END +
        (CASE WHEN b.seller_verified THEN 0.5 ELSE 0.0 END) +
        (CASE WHEN b.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (b.calc_distance_km / 15.0))) ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN lower(b.title) = nq OR lower(b.title) = cleaned_q THEN 'exact_title'
        WHEN strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq THEN 'exact_phrase'
        WHEN expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq THEN 'synonym'
        ELSE 'fuzzy'
      END AS reason
    FROM base b
    WHERE nq IS NULL
       OR (strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.trgm_sim >= 0.38
  )
  SELECT
    x.id,
    x.slug,
    x.title,
    x.description,
    x.amount,
    x.currency_code,
    x.price_unit,
    x.is_starting_price,
    x.city,
    x.state,
    x.country_code,
    x.category_name,
    x.category_slug,
    x.seller_name,
    x.seller_slug,
    x.seller_verified,
    x.media_path,
    x.sc,
    x.reason,
    x.calc_distance_km,
    x.loc_precision,
    count(*) OVER () AS total_count
  FROM scored x
  ORDER BY x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

-- ============================================================================
-- 6. search_providers_v2 (Service Providers / Artisans)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.search_providers_v2(
  p_query text DEFAULT NULL,
  p_city text DEFAULT NULL,
  p_state text DEFAULT NULL,
  p_country_code text DEFAULT NULL,
  p_user_lat numeric DEFAULT NULL,
  p_user_lng numeric DEFAULT NULL,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  seller_id uuid,
  display_name text,
  slug text,
  tagline text,
  bio text,
  city text,
  state text,
  country_code text,
  is_verified boolean,
  active_services_count bigint,
  sample_service_titles text[],
  avatar_path text,
  score real,
  match_reason text,
  distance_km numeric,
  location_precision text,
  total_count bigint
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  nq text;
  cleaned_q text;
BEGIN
  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|the|a|an)\M', ' ', 'gi'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;
  END IF;

  RETURN QUERY
  WITH provider_services AS (
    SELECT
      sv.seller_id,
      count(*) AS svc_count,
      array_agg(sv.title ORDER BY sv.published_at DESC) AS titles,
      string_agg(lower(sv.title || ' ' || coalesce(sv.description, '')), ' ') AS services_corpus
    FROM public.services sv
    WHERE sv.status = 'published'
    GROUP BY sv.seller_id
  ),
  candidates AS (
    SELECT
      s.id AS seller_id,
      st.display_name,
      st.slug,
      st.tagline,
      st.bio,
      st.city,
      st.state,
      st.country_code,
      s.is_verified,
      coalesce(ps.svc_count, 0) AS active_services_count,
      (coalesce(ps.titles, ARRAY[]::text[]))[1:3] AS sample_service_titles,
      (
        SELECT ma.storage_path
        FROM public.media_assets ma
        WHERE ma.id = st.avatar_media_id
      ) AS avatar_path,
      coalesce(st.latitude, city_ref.latitude) AS effective_lat,
      coalesce(st.longitude, city_ref.longitude) AS effective_lng,
      CASE
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND coalesce(st.latitude, city_ref.latitude) IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(
            power(sin(radians(coalesce(st.latitude, city_ref.latitude) - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(coalesce(st.latitude, city_ref.latitude))) *
            power(sin(radians(coalesce(st.longitude, city_ref.longitude) - p_user_lng) / 2.0), 2)
          )))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      lower(concat_ws(' ', st.display_name, st.tagline, st.bio, st.city, st.state, coalesce(ps.services_corpus, ''))) AS corpus,
      st.updated_at
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    LEFT JOIN provider_services ps ON ps.seller_id = s.id
    LEFT JOIN public.cities city_ref ON city_ref.id = st.city_id
    WHERE s.status = 'active'
      AND (coalesce(ps.svc_count, 0) > 0 OR s.mode = 'service')
      AND (p_city IS NULL OR lower(st.city) = lower(p_city))
      AND (p_state IS NULL OR lower(st.state) = lower(p_state))
      AND (p_country_code IS NULL OR upper(st.country_code) = upper(p_country_code))
      AND (
        nq IS NULL
        OR lower(st.display_name) = nq
        OR position(cleaned_q IN lower(st.display_name)) > 0
        OR cleaned_q <% lower(st.display_name)
        OR (ps.services_corpus IS NOT NULL AND position(cleaned_q IN ps.services_corpus) > 0)
        OR (ps.services_corpus IS NOT NULL AND cleaned_q <% ps.services_corpus)
      )
  ),
  scored AS (
    SELECT
      c.*,
      (
        CASE
          WHEN nq IS NULL THEN 10.0 + (c.active_services_count * 2.0)
          ELSE
            (CASE WHEN lower(c.display_name) = nq OR lower(c.display_name) = cleaned_q THEN 35.0 ELSE 0.0 END) +
            (CASE WHEN position(cleaned_q IN lower(c.display_name)) > 0 THEN 20.0 ELSE 0.0 END) +
            (extensions.word_similarity(cleaned_q, c.corpus) * 22.0) +
            (least(c.active_services_count, 5) * 1.5)
        END +
        (CASE WHEN c.is_verified THEN 2.0 ELSE 0.0 END) +
        (CASE WHEN c.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (c.calc_distance_km / 15.0))) ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN lower(c.display_name) = nq OR lower(c.display_name) = cleaned_q THEN 'exact_name'
        WHEN position(cleaned_q IN lower(c.display_name)) > 0 THEN 'phrase_name'
        WHEN position(cleaned_q IN c.corpus) > 0 THEN 'service_match'
        ELSE 'fuzzy'
      END AS reason
    FROM candidates c
  )
  SELECT
    x.seller_id,
    x.display_name,
    x.slug,
    x.tagline,
    x.bio,
    x.city,
    x.state,
    x.country_code,
    x.is_verified,
    x.active_services_count,
    x.sample_service_titles,
    x.avatar_path,
    x.sc,
    x.reason,
    x.calc_distance_km,
    x.loc_precision,
    count(*) OVER () AS total_count
  FROM scored x
  ORDER BY x.sc DESC, x.is_verified DESC, x.updated_at DESC, x.seller_id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

-- ============================================================================
-- 7. search_showrooms_v2 (Product Showrooms / Business Storefronts)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.search_showrooms_v2(
  p_query text DEFAULT NULL,
  p_city text DEFAULT NULL,
  p_state text DEFAULT NULL,
  p_country_code text DEFAULT NULL,
  p_user_lat numeric DEFAULT NULL,
  p_user_lng numeric DEFAULT NULL,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  storefront_id uuid,
  seller_id uuid,
  display_name text,
  slug text,
  tagline text,
  bio text,
  city text,
  state text,
  country_code text,
  is_verified boolean,
  active_listings_count bigint,
  sample_categories text[],
  avatar_path text,
  cover_path text,
  score real,
  match_reason text,
  distance_km numeric,
  location_precision text,
  total_count bigint
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  nq text;
  cleaned_q text;
BEGIN
  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|the|a|an)\M', ' ', 'gi'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;
  END IF;

  RETURN QUERY
  WITH showroom_inventory AS (
    SELECT
      l.seller_id,
      count(*) AS listing_count,
      array_agg(DISTINCT cat.name) AS categories,
      string_agg(lower(l.title || ' ' || cat.name), ' ') AS inventory_corpus
    FROM public.listings l
    JOIN public.categories cat ON cat.id = l.category_id
    WHERE l.status = 'published'
    GROUP BY l.seller_id
  ),
  candidates AS (
    SELECT
      st.id AS storefront_id,
      s.id AS seller_id,
      st.display_name,
      st.slug,
      st.tagline,
      st.bio,
      st.city,
      st.state,
      st.country_code,
      s.is_verified,
      coalesce(si.listing_count, 0) AS active_listings_count,
      (coalesce(si.categories, ARRAY[]::text[]))[1:4] AS sample_categories,
      (
        SELECT ma.storage_path
        FROM public.media_assets ma
        WHERE ma.id = st.avatar_media_id
      ) AS avatar_path,
      (
        SELECT ma.storage_path
        FROM public.media_assets ma
        WHERE ma.id = st.cover_media_id
      ) AS cover_path,
      coalesce(st.latitude, city_ref.latitude) AS effective_lat,
      coalesce(st.longitude, city_ref.longitude) AS effective_lng,
      CASE
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND coalesce(st.latitude, city_ref.latitude) IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(
            power(sin(radians(coalesce(st.latitude, city_ref.latitude) - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(coalesce(st.latitude, city_ref.latitude))) *
            power(sin(radians(coalesce(st.longitude, city_ref.longitude) - p_user_lng) / 2.0), 2)
          )))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      lower(concat_ws(' ', st.display_name, st.tagline, st.bio, st.city, st.state, coalesce(si.inventory_corpus, ''))) AS corpus,
      st.updated_at
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    LEFT JOIN showroom_inventory si ON si.seller_id = s.id
    LEFT JOIN public.cities city_ref ON city_ref.id = st.city_id
    WHERE s.status = 'active'
      AND (coalesce(si.listing_count, 0) > 0 OR s.mode = 'product')
      AND (p_city IS NULL OR lower(st.city) = lower(p_city))
      AND (p_state IS NULL OR lower(st.state) = lower(p_state))
      AND (p_country_code IS NULL OR upper(st.country_code) = upper(p_country_code))
      AND (
        nq IS NULL
        OR lower(st.display_name) = nq
        OR position(cleaned_q IN lower(st.display_name)) > 0
        OR cleaned_q <% lower(st.display_name)
        OR (si.inventory_corpus IS NOT NULL AND position(cleaned_q IN si.inventory_corpus) > 0)
        OR (si.inventory_corpus IS NOT NULL AND cleaned_q <% si.inventory_corpus)
      )
  ),
  scored AS (
    SELECT
      c.*,
      (
        CASE
          WHEN nq IS NULL THEN 10.0 + (c.active_listings_count * 0.5)
          ELSE
            (CASE WHEN lower(c.display_name) = nq OR lower(c.display_name) = cleaned_q THEN 35.0 ELSE 0.0 END) +
            (CASE WHEN position(cleaned_q IN lower(c.display_name)) > 0 THEN 20.0 ELSE 0.0 END) +
            (extensions.word_similarity(cleaned_q, c.corpus) * 22.0) +
            (least(c.active_listings_count, 20) * 0.5)
        END +
        (CASE WHEN c.is_verified THEN 2.0 ELSE 0.0 END) +
        (CASE WHEN c.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (c.calc_distance_km / 15.0))) ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN lower(c.display_name) = nq OR lower(c.display_name) = cleaned_q THEN 'exact_name'
        WHEN position(cleaned_q IN lower(c.display_name)) > 0 THEN 'phrase_name'
        WHEN position(cleaned_q IN c.corpus) > 0 THEN 'inventory_match'
        ELSE 'fuzzy'
      END AS reason
    FROM candidates c
  )
  SELECT
    x.storefront_id,
    x.seller_id,
    x.display_name,
    x.slug,
    x.tagline,
    x.bio,
    x.city,
    x.state,
    x.country_code,
    x.is_verified,
    x.active_listings_count,
    x.sample_categories,
    x.avatar_path,
    x.cover_path,
    x.sc,
    x.reason,
    x.calc_distance_km,
    x.loc_precision,
    count(*) OVER () AS total_count
  FROM scored x
  ORDER BY x.sc DESC, x.is_verified DESC, x.updated_at DESC, x.storefront_id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

-- ============================================================================
-- 8. search_location_feed_v2 (Dedicated Map-Led Mixed Viewport Feed)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.search_location_feed_v2(
  p_query text DEFAULT NULL,
  p_min_lat numeric DEFAULT NULL,
  p_max_lat numeric DEFAULT NULL,
  p_min_lng numeric DEFAULT NULL,
  p_max_lng numeric DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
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
  lat numeric,
  lng numeric,
  location_precision text,
  primary_media_path text,
  seller_name text,
  seller_slug text,
  seller_verified boolean,
  score real,
  total_count bigint
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
  nq text;
  cleaned_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
BEGIN
  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|the|a|an)\M', ' ', 'gi'));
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
      l.id,
      l.slug,
      l.title,
      l.description,
      l.amount,
      l.currency_code,
      l.price_unit,
      l.is_starting_price,
      l.city,
      l.state,
      coalesce(l.latitude, city_ref.latitude) AS lat,
      coalesce(l.longitude, city_ref.longitude) AS lng,
      CASE
        WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      (
        SELECT ma.storage_path
        FROM public.listing_media lm
        JOIN public.media_assets ma ON ma.id = lm.media_id
        WHERE lm.listing_id = l.id
        ORDER BY (lm.role = 'primary') DESC, lm.position ASC
        LIMIT 1
      ) AS primary_media_path,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        CASE
          WHEN nq IS NULL THEN (l.quality_score * 0.35)
          ELSE
            (CASE WHEN lower(l.title) = nq OR lower(l.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
            (CASE WHEN position(cleaned_q IN lower(l.title)) > 0 THEN 18.0 ELSE 0.0 END) +
            (CASE WHEN strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq THEN ts_rank_cd(l.search_tsv, strict_tsq) * 20.0 + 10.0 ELSE 0.0 END) +
            (CASE WHEN expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq THEN ts_rank_cd(l.search_tsv, expanded_tsq) * 10.0 + 5.0 ELSE 0.0 END) +
            (extensions.word_similarity(cleaned_q, l.search_text) * 12.0)
        END +
        (CASE WHEN s.is_verified THEN 0.5 ELSE 0.0 END)
      )::real AS score,
      l.published_at
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.cities city_ref ON city_ref.id = l.location_city_id
    WHERE l.status = 'published'
      AND s.status = 'active'
      AND (p_category IS NULL OR c.slug = p_category)
      AND (
        (p_min_lat IS NULL OR coalesce(l.latitude, city_ref.latitude) >= p_min_lat) AND
        (p_max_lat IS NULL OR coalesce(l.latitude, city_ref.latitude) <= p_max_lat) AND
        (
          p_min_lng IS NULL OR p_max_lng IS NULL OR
          (p_min_lng <= p_max_lng AND coalesce(l.longitude, city_ref.longitude) BETWEEN p_min_lng AND p_max_lng) OR
          (p_min_lng > p_max_lng AND (coalesce(l.longitude, city_ref.longitude) >= p_min_lng OR coalesce(l.longitude, city_ref.longitude) <= p_max_lng))
        )
      )
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
        OR cleaned_q <% l.search_text
      )
  ),
  service_candidates AS (
    SELECT
      'service'::text AS entity_type,
      sv.id,
      sv.slug,
      sv.title,
      sv.description,
      sv.amount,
      sv.currency_code,
      sv.price_unit,
      sv.is_starting_price,
      sv.city,
      sv.state,
      coalesce(sv.latitude, st.latitude, city_ref.latitude) AS lat,
      coalesce(sv.longitude, st.longitude, city_ref.longitude) AS lng,
      CASE
        WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      (
        SELECT ma.storage_path
        FROM public.service_media sm
        JOIN public.media_assets ma ON ma.id = sm.media_id
        WHERE sm.service_id = sv.id
        ORDER BY sm.position ASC
        LIMIT 1
      ) AS primary_media_path,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        CASE
          WHEN nq IS NULL THEN (sv.quality_score * 0.35)
          ELSE
            (CASE WHEN lower(sv.title) = nq OR lower(sv.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
            (CASE WHEN position(cleaned_q IN lower(sv.title)) > 0 THEN 18.0 ELSE 0.0 END) +
            (CASE WHEN strict_tsq IS NOT NULL AND sv.search_tsv @@ strict_tsq THEN ts_rank_cd(sv.search_tsv, strict_tsq) * 20.0 + 10.0 ELSE 0.0 END) +
            (CASE WHEN expanded_tsq IS NOT NULL AND sv.search_tsv @@ expanded_tsq THEN ts_rank_cd(sv.search_tsv, expanded_tsq) * 10.0 + 5.0 ELSE 0.0 END) +
            (extensions.word_similarity(cleaned_q, sv.search_text) * 12.0)
        END +
        (CASE WHEN s.is_verified THEN 0.5 ELSE 0.0 END)
      )::real AS score,
      sv.published_at
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = sv.category_id
    LEFT JOIN public.cities city_ref ON city_ref.id = st.city_id
    WHERE sv.status = 'published'
      AND s.status = 'active'
      AND (p_category IS NULL OR c.slug = p_category)
      AND (
        (p_min_lat IS NULL OR coalesce(sv.latitude, st.latitude, city_ref.latitude) >= p_min_lat) AND
        (p_max_lat IS NULL OR coalesce(sv.latitude, st.latitude, city_ref.latitude) <= p_max_lat) AND
        (
          p_min_lng IS NULL OR p_max_lng IS NULL OR
          (p_min_lng <= p_max_lng AND coalesce(sv.longitude, st.longitude, city_ref.longitude) BETWEEN p_min_lng AND p_max_lng) OR
          (p_min_lng > p_max_lng AND (coalesce(sv.longitude, st.longitude, city_ref.longitude) >= p_min_lng OR coalesce(sv.longitude, st.longitude, city_ref.longitude) <= p_max_lng))
        )
      )
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND sv.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND sv.search_tsv @@ expanded_tsq)
        OR cleaned_q <% sv.search_text
      )
  ),
  combined AS (
    SELECT * FROM product_candidates
    UNION ALL
    SELECT * FROM service_candidates
  )
  SELECT
    cb.entity_type,
    cb.id,
    cb.slug,
    cb.title,
    cb.description,
    cb.amount,
    cb.currency_code,
    cb.price_unit,
    cb.is_starting_price,
    cb.city,
    cb.state,
    cb.lat,
    cb.lng,
    cb.loc_precision,
    cb.primary_media_path,
    cb.seller_name,
    cb.seller_slug,
    cb.seller_verified,
    cb.score,
    count(*) OVER () AS total_count
  FROM combined cb
  ORDER BY cb.score DESC, cb.published_at DESC NULLS LAST, cb.id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

-- Grant execution to public / anon / authenticated roles
GRANT EXECUTE ON FUNCTION public.search_products_v2 TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.search_services_v2 TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.search_providers_v2 TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.search_showrooms_v2 TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.search_location_feed_v2 TO anon, authenticated, service_role;
