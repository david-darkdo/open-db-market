-- Migration 0056: Marketplace Discovery Intelligence, 30/30/40 Distribution Support,
-- Subscription Lifecycle Hardening, Discovery Refresh Policy Hierarchy & Admin Control System
-- Target Baseline: Production commit 0a1010a / Migration 0055

-- ============================================================================
-- 1. GEOGRAPHY COMPLETION & INTERNATIONAL CITY/REGION SEEDING
-- ============================================================================

-- Backfill approximate country centroids for key global commercial hubs when NULL
UPDATE public.countries SET latitude = 51.1657, longitude = 10.4515 WHERE code = 'DE' AND latitude IS NULL;
UPDATE public.countries SET latitude = 23.4241, longitude = 53.8478 WHERE code = 'AE' AND latitude IS NULL;
UPDATE public.countries SET latitude = 38.9637, longitude = 35.2433 WHERE code = 'TR' AND latitude IS NULL;
UPDATE public.countries SET latitude = -30.5595, longitude = 22.9375 WHERE code = 'ZA' AND latitude IS NULL;
UPDATE public.countries SET latitude = 46.2276, longitude = 2.2137 WHERE code = 'FR' AND latitude IS NULL;
UPDATE public.countries SET latitude = 56.1304, longitude = -106.3468 WHERE code = 'CA' AND latitude IS NULL;
UPDATE public.countries SET latitude = 35.8617, longitude = 104.1954 WHERE code = 'CN' AND latitude IS NULL;
UPDATE public.countries SET latitude = 9.0820, longitude = 8.6753 WHERE code = 'NG' AND latitude IS NULL;
UPDATE public.countries SET latitude = 55.3781, longitude = -3.4360 WHERE code = 'GB' AND latitude IS NULL;
UPDATE public.countries SET latitude = 37.0902, longitude = -95.7129 WHERE code = 'US' AND latitude IS NULL;
UPDATE public.countries SET latitude = 7.9465, longitude = -1.0232 WHERE code = 'GH' AND latitude IS NULL;
UPDATE public.countries SET latitude = -0.0236, longitude = 37.9062 WHERE code = 'KE' AND latitude IS NULL;

-- Ensure Nigeria Abuja / Dei-Dei / Lagos carry helpful discovery aliases when empty
UPDATE public.cities c
SET aliases = ARRAY['FCT', 'Abuja FCT', 'Central Business District', 'Wuse', 'Garki', 'Maitama', 'Gwarinpa']
FROM public.regions r
WHERE c.region_id = r.id
  AND r.country_code = 'NG'
  AND lower(c.name) = 'abuja'
  AND coalesce(array_length(c.aliases, 1), 0) = 0;

UPDATE public.cities c
SET aliases = ARRAY['Deidei', 'Dei Dei', 'Dei-Dei Building Materials']
FROM public.regions r
WHERE c.region_id = r.id
  AND r.country_code = 'NG'
  AND lower(c.name) = 'dei-dei'
  AND coalesce(array_length(c.aliases, 1), 0) = 0;

-- Seed regions for DE, AE, TR, ZA, FR, CA (previously at 0 regions/cities)
INSERT INTO public.regions (country_code, code, name) VALUES
  ('DE', 'BE', 'Berlin'),
  ('DE', 'BY', 'Bavaria'),
  ('DE', 'HE', 'Hesse'),
  ('DE', 'HH', 'Hamburg'),
  ('DE', 'NW', 'North Rhine-Westphalia'),
  ('AE', 'DU', 'Dubai'),
  ('AE', 'AZ', 'Abu Dhabi'),
  ('AE', 'SH', 'Sharjah'),
  ('TR', '34', 'Istanbul'),
  ('TR', '06', 'Ankara'),
  ('TR', '35', 'Izmir'),
  ('ZA', 'GP', 'Gauteng'),
  ('ZA', 'WC', 'Western Cape'),
  ('ZA', 'KZN', 'KwaZulu-Natal'),
  ('FR', 'IDF', 'Ile-de-France'),
  ('FR', 'ARA', 'Auvergne-Rhone-Alpes'),
  ('FR', 'PAC', 'Provence-Alpes-Cote d''Azur'),
  ('CA', 'ON', 'Ontario'),
  ('CA', 'BC', 'British Columbia'),
  ('CA', 'QC', 'Quebec')
ON CONFLICT (country_code, code) DO NOTHING;

-- Seed major cities for DE, AE, TR, ZA, FR, CA
WITH seed_cities(country_code, region_code, name, lat, lng, aliases) AS (
  VALUES
    ('DE', 'BE', 'Berlin', 52.5200, 13.4050, ARRAY['Berlin City']),
    ('DE', 'BY', 'Munich', 48.1351, 11.5820, ARRAY['Muenchen', 'Munchen']),
    ('DE', 'HE', 'Frankfurt', 50.1109, 8.6821, ARRAY['Frankfurt am Main']),
    ('DE', 'HH', 'Hamburg', 53.5511, 9.9937, ARRAY[]::text[]),
    ('DE', 'NW', 'Cologne', 50.9375, 6.9603, ARRAY['Koeln', 'Koln']),
    ('DE', 'NW', 'Dusseldorf', 51.2277, 6.7735, ARRAY['Duesseldorf']),
    ('AE', 'DU', 'Dubai', 25.2048, 55.2708, ARRAY['Dubai City']),
    ('AE', 'AZ', 'Abu Dhabi', 24.4539, 54.3773, ARRAY[]::text[]),
    ('AE', 'SH', 'Sharjah', 25.3463, 55.4209, ARRAY[]::text[]),
    ('TR', '34', 'Istanbul', 41.0082, 28.9784, ARRAY[]::text[]),
    ('TR', '06', 'Ankara', 39.9334, 32.8597, ARRAY[]::text[]),
    ('TR', '35', 'Izmir', 38.4237, 27.1428, ARRAY[]::text[]),
    ('ZA', 'GP', 'Johannesburg', -26.2041, 28.0473, ARRAY['Joburg']),
    ('ZA', 'GP', 'Pretoria', -25.7479, 28.2293, ARRAY[]::text[]),
    ('ZA', 'WC', 'Cape Town', -33.9249, 18.4241, ARRAY[]::text[]),
    ('ZA', 'KZN', 'Durban', -29.8587, 31.0218, ARRAY[]::text[]),
    ('FR', 'IDF', 'Paris', 48.8566, 2.3522, ARRAY[]::text[]),
    ('FR', 'ARA', 'Lyon', 45.7640, 4.8357, ARRAY[]::text[]),
    ('FR', 'PAC', 'Marseille', 43.2965, 5.3698, ARRAY[]::text[]),
    ('CA', 'ON', 'Toronto', 43.6532, -79.3832, ARRAY[]::text[]),
    ('CA', 'BC', 'Vancouver', 49.2827, -123.1207, ARRAY[]::text[]),
    ('CA', 'QC', 'Montreal', 45.5017, -73.5673, ARRAY[]::text[])
)
INSERT INTO public.cities (region_id, name, latitude, longitude, is_approximate, aliases, data_source)
SELECT r.id, sc.name, sc.lat, sc.lng, true, sc.aliases, 'seed_v2'
FROM seed_cities sc
JOIN public.regions r ON r.country_code = sc.country_code AND r.code = sc.region_code
ON CONFLICT (region_id, name) DO NOTHING;


-- ============================================================================
-- 2. LOCATION TIER RANKING, COUNTRY AUTOCOMPLETE & NL QUERY RESOLUTION
-- ============================================================================

CREATE OR REPLACE FUNCTION public.normalize_state_key(p_state text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $$
  SELECT CASE
    WHEN p_state IS NULL OR btrim(p_state) = '' THEN ''
    WHEN lower(p_state) IN ('abuja', 'fct', 'fct abuja', 'fct (abuja)', 'federal capital territory', 'federal capital territory (fct)', 'abuja fct') THEN 'federal capital territory'
    ELSE lower(btrim(regexp_replace(regexp_replace(p_state, '\([^)]*\)', '', 'g'), '\s+state$', '', 'gi')))
  END;
$$;

CREATE OR REPLACE FUNCTION public.compute_location_tier(
  p_target_city text,
  p_target_state text,
  p_target_country text,
  p_target_lat numeric,
  p_target_lng numeric,
  p_target_continent text,
  p_item_city text,
  p_item_state text,
  p_item_country text,
  p_item_lat numeric,
  p_item_lng numeric,
  p_item_precision text,
  p_item_continent text
)
RETURNS integer
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
  v_dist numeric;
  v_norm_target_state text := public.normalize_state_key(p_target_state);
  v_norm_item_state text := public.normalize_state_key(p_item_state);
BEGIN
  -- Items with unspecified or missing origin/seller location NEVER rank as nearby.
  IF coalesce(p_item_precision, 'unspecified') = 'unspecified'
     OR (coalesce(btrim(p_item_country), '') = '' AND coalesce(btrim(p_item_city), '') = '' AND p_item_lat IS NULL) THEN
    RETURN 6;
  END IF;

  -- Tier 1: Same city name OR within 25 km
  IF (coalesce(btrim(p_target_city), '') <> '' AND lower(btrim(coalesce(p_item_city, ''))) = lower(btrim(p_target_city))) THEN
    RETURN 1;
  END IF;

  IF p_target_lat IS NOT NULL AND p_target_lng IS NOT NULL AND p_item_lat IS NOT NULL AND p_item_lng IS NOT NULL THEN
    v_dist := 6371.0 * 2.0 * asin(sqrt(least(1.0,
      power(sin(radians(p_item_lat - p_target_lat) / 2.0), 2) +
      cos(radians(p_target_lat)) * cos(radians(p_item_lat)) *
      power(sin(radians(p_item_lng - p_target_lng) / 2.0), 2)
    )));
    IF v_dist <= 25 THEN
      RETURN 1;
    ELSIF v_dist <= 85 THEN
      RETURN 2;
    END IF;
  END IF;

  -- Tier 3: Same state / province / region
  IF v_norm_target_state <> '' AND v_norm_item_state <> '' AND v_norm_target_state = v_norm_item_state
     AND (coalesce(btrim(p_target_country), '') = '' OR upper(coalesce(p_item_country, '')) = upper(p_target_country)) THEN
    RETURN 3;
  END IF;

  -- Tier 4: Same country
  IF coalesce(btrim(p_target_country), '') <> '' AND upper(coalesce(p_item_country, '')) = upper(btrim(p_target_country)) THEN
    RETURN 4;
  END IF;

  -- Tier 5: Same continent / nearby regional markets
  IF coalesce(btrim(p_target_continent), '') <> '' AND lower(coalesce(p_item_continent, '')) = lower(btrim(p_target_continent)) THEN
    RETURN 5;
  END IF;

  RETURN 6;
END;
$$;

-- Extend search_locations_v2 to also match sovereign Countries cleanly
DROP FUNCTION IF EXISTS public.search_locations_v2(text, text, uuid, integer);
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
AS $$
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
      AND p_country_code IS NULL
      AND p_region_id IS NULL
      AND (
        lower(co.name) LIKE '%' || (SELECT q FROM clean_query) || '%'
        OR lower(co.code) = (SELECT q FROM clean_query)
      )
    ORDER BY priority, co.name
    LIMIT least(8, p_limit)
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
      c.subregion_id,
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
    JOIN public.regions r ON r.id = c.region_id
    JOIN public.countries co ON co.code = r.country_code
    LEFT JOIN public.subregions sr ON sr.id = c.subregion_id
    WHERE (SELECT q FROM clean_query) <> ''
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
    JOIN public.regions r ON r.id = sr.region_id
    JOIN public.countries co ON co.code = r.country_code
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
      co.latitude,
      co.longitude,
      true AS is_approximate,
      CASE
        WHEN lower(r.name) = (SELECT q FROM clean_query) THEN 1
        WHEN lower(r.name) LIKE (SELECT q FROM clean_query) || '%' THEN 2
        ELSE 3
      END AS priority
    FROM public.regions r
    JOIN public.countries co ON co.code = r.country_code
    WHERE (SELECT q FROM clean_query) <> ''
      AND lower(r.name) LIKE '%' || (SELECT q FROM clean_query) || '%'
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
$$;

-- Natural-language query location extractor backed by real DB countries, regions, and cities
CREATE OR REPLACE FUNCTION public.resolve_location_query_v2(p_query text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $$
DECLARE
  v_raw text := coalesce(btrim(p_query), '');
  v_norm text;
  v_prep_tail text;
  v_tail_parts text[];
  v_country_code text;
  v_country_name text;
  v_country_lat numeric;
  v_country_lng numeric;
  v_region_id uuid;
  v_region_name text;
  v_region_cc text;
  v_region_cn text;
  v_region_lat numeric;
  v_region_lng numeric;
  v_city_id uuid;
  v_city_name text;
  v_city_lat numeric;
  v_city_lng numeric;
  v_city_region_id uuid;
  v_city_region_name text;
  v_city_cc text;
  v_city_cn text;
  v_stripped text;
  v_noun_blocklist text[] := ARRAY[
    'door','doors','tile','tiles','sink','sinks','bath','baths','gold','diamond',
    'silver','wood','stone','marble','white','black','green','orange','blue',
    'price','best','good','new','home','house','power','solar','water','pipe',
    'car','auto','electric','motor','bed','chair','table','sofa','glass','paint',
    'cement','steel','roof','wall','floor','light','fan','pipe','shop','store','service'
  ];
BEGIN
  IF char_length(v_raw) < 2 THEN
    RETURN jsonb_build_object('matched', false, 'stripped_query', v_raw);
  END IF;

  v_norm := lower(btrim(regexp_replace(coalesce(extensions.unaccent(v_raw), v_raw), '\s+', ' ', 'g')));

  -- Extract trailing prepositional location phrase if present ("... in Enugu, Nigeria", "... in Guangzhou, China", "... around Abuja")
  v_prep_tail := (regexp_match(v_norm, '\m(?:in|from|at|near|around)\s+([a-z0-9\s,.-]{2,80})$'))[1];

  -- 1) Look for explicit Country mention (country name >= 4 chars or UK/USA/UAE)
  SELECT co.code, co.name, co.latitude, co.longitude
  INTO v_country_code, v_country_name, v_country_lat, v_country_lng
  FROM public.countries co
  WHERE co.is_active = true
    AND (
      (char_length(co.name) >= 4 AND v_norm ~ ('\m' || regexp_replace(lower(co.name), '([.^$*+?()[\]{}|\\])', '\\\1', 'g') || '\M'))
      OR (co.code = 'GB' AND v_norm ~ '\m(uk|u\.k\.|united kingdom|britain|england)\M')
      OR (co.code = 'US' AND v_norm ~ '\m(usa|u\.s\.a\.|united states|in us)\M')
      OR (co.code = 'AE' AND v_norm ~ '\m(uae|united arab emirates)\M')
    )
  ORDER BY char_length(co.name) DESC
  LIMIT 1;

  -- 2) Look for City match within prepositional tail OR comma-separated pair OR priority hubs
  IF v_prep_tail IS NOT NULL THEN
    v_tail_parts := string_to_array(btrim(regexp_replace(v_prep_tail, '\s*,\s*', ',', 'g')), ',');
    IF array_length(v_tail_parts, 1) >= 1 THEN
      SELECT c.id, c.name, c.latitude, c.longitude, r.id, r.name, co.code, co.name
      INTO v_city_id, v_city_name, v_city_lat, v_city_lng, v_city_region_id, v_city_region_name, v_city_cc, v_city_cn
      FROM public.cities c
      JOIN public.regions r ON r.id = c.region_id
      JOIN public.countries co ON co.code = r.country_code
      WHERE co.is_active = true
        AND (v_country_code IS NULL OR co.code = v_country_code)
        AND (
          lower(c.name) = btrim(v_tail_parts[1])
          OR (c.aliases IS NOT NULL AND btrim(v_tail_parts[1]) = ANY(SELECT lower(a) FROM unnest(c.aliases) a))
        )
        AND NOT (btrim(v_tail_parts[1]) = ANY(v_noun_blocklist))
      ORDER BY
        CASE WHEN co.code IN ('NG','CN','DE','GB','AE','GH','KE','ZA','TR','FR','CA') THEN 0 ELSE 1 END,
        (lower(c.name) = btrim(v_tail_parts[1])) DESC,
        c.name
      LIMIT 1;
    END IF;
  END IF;

  -- Fallback city check when city is explicitly named alongside country or matches unambiguous hub
  IF v_city_id IS NULL THEN
    SELECT c.id, c.name, c.latitude, c.longitude, r.id, r.name, co.code, co.name
    INTO v_city_id, v_city_name, v_city_lat, v_city_lng, v_city_region_id, v_city_region_name, v_city_cc, v_city_cn
    FROM public.cities c
    JOIN public.regions r ON r.id = c.region_id
    JOIN public.countries co ON co.code = r.country_code
    WHERE co.is_active = true
      AND char_length(c.name) >= 4
      AND NOT (lower(c.name) = ANY(v_noun_blocklist))
      AND (
        (v_country_code IS NOT NULL AND co.code = v_country_code AND v_norm ~ ('\m' || regexp_replace(lower(c.name), '([.^$*+?()[\]{}|\\])', '\\\1', 'g') || '\M'))
        OR (
          v_country_code IS NULL
          AND co.code IN ('NG','CN','DE','AE','GH','KE','TR','ZA')
          AND v_norm ~ ('\m' || regexp_replace(lower(c.name), '([.^$*+?()[\]{}|\\])', '\\\1', 'g') || '\M')
          AND lower(c.name) IN (
            'abuja','dei-dei','kubwa','lagos','ikeja','lekki','enugu','port harcourt','kano','ibadan','onitsha','aba','owerri','asaba','calabar','uyo','kaduna',
            'guangzhou','shenzhen','shanghai','beijing','yiwu','foshan','dongguan','hangzhou','ningbo',
            'berlin','munich','frankfurt','hamburg','cologne',
            'dubai','abu dhabi','istanbul','accra','kumasi','nairobi','mombasa','johannesburg','cape town'
          )
        )
      )
    ORDER BY
      CASE WHEN co.code IN ('NG','CN','DE','GB','AE','GH','KE') THEN 0 ELSE 1 END,
      char_length(c.name) DESC
    LIMIT 1;
  END IF;

  -- 3) Look for Region/State match if no city matched
  IF v_city_id IS NULL THEN
    SELECT r.id, r.name, co.code, co.name, co.latitude, co.longitude
    INTO v_region_id, v_region_name, v_region_cc, v_region_cn, v_region_lat, v_region_lng
    FROM public.regions r
    JOIN public.countries co ON co.code = r.country_code
    WHERE co.is_active = true
      AND (v_country_code IS NULL OR co.code = v_country_code)
      AND char_length(r.name) >= 4
      AND NOT (lower(r.name) = ANY(v_noun_blocklist))
      AND (
        (v_prep_tail IS NOT NULL AND lower(r.name) = btrim(split_part(v_prep_tail, ',', 1)))
        OR (co.code IN ('NG','CN','DE','AE','GH','KE') AND v_norm ~ ('\m' || regexp_replace(lower(r.name), '([.^$*+?()[\]{}|\\])', '\\\1', 'g') || '\M'))
      )
    ORDER BY char_length(r.name) DESC
    LIMIT 1;
  END IF;

  IF v_city_id IS NULL AND v_region_id IS NULL AND v_country_code IS NULL THEN
    RETURN jsonb_build_object('matched', false, 'stripped_query', v_raw);
  END IF;

  -- Strip matched location tokens and trailing prepositions cleanly for subject keyword query
  v_stripped := v_norm;
  IF v_prep_tail IS NOT NULL THEN
    v_stripped := btrim(regexp_replace(v_stripped, '\m(?:in|from|at|near|around)\s+' || regexp_replace(v_prep_tail, '([.^$*+?()[\]{}|\\])', '\\\1', 'g') || '$', '', 'i'));
  END IF;
  IF v_city_id IS NOT NULL THEN
    v_stripped := btrim(regexp_replace(v_stripped, '\m(?:in|from|at|near|around)?\s*' || regexp_replace(lower(v_city_name), '([.^$*+?()[\]{}|\\])', '\\\1', 'g') || '\M', ' ', 'gi'));
  END IF;
  IF v_region_id IS NOT NULL THEN
    v_stripped := btrim(regexp_replace(v_stripped, '\m(?:in|from|at|near|around)?\s*' || regexp_replace(lower(v_region_name), '([.^$*+?()[\]{}|\\])', '\\\1', 'g') || '\M', ' ', 'gi'));
  END IF;
  IF v_country_code IS NOT NULL THEN
    v_stripped := btrim(regexp_replace(v_stripped, '\m(?:in|from|at|near|around)?\s*(?:' || regexp_replace(lower(v_country_name), '([.^$*+?()[\]{}|\\])', '\\\1', 'g') || '|uk|usa|uae|united kingdom|united states)\M', ' ', 'gi'));
  END IF;
  v_stripped := btrim(regexp_replace(v_stripped, '[,]+|\s+', ' ', 'g'));
  v_stripped := btrim(regexp_replace(v_stripped, '\m(?:in|from|at|near|around)$', '', 'i'));

  RETURN jsonb_build_object(
    'matched', true,
    'match_kind', CASE WHEN v_city_id IS NOT NULL THEN 'city' WHEN v_region_id IS NOT NULL THEN 'region' ELSE 'country' END,
    'country_code', coalesce(v_city_cc, v_region_cc, v_country_code),
    'country_name', coalesce(v_city_cn, v_region_cn, v_country_name),
    'region_id', coalesce(v_city_region_id, v_region_id),
    'region_name', coalesce(v_city_region_name, v_region_name),
    'city_id', v_city_id,
    'city_name', v_city_name,
    'latitude', coalesce(v_city_lat, v_region_lat, v_country_lat),
    'longitude', coalesce(v_city_lng, v_region_lng, v_country_lng),
    'label', concat_ws(', ', v_city_name, CASE WHEN v_region_name IS DISTINCT FROM v_city_name THEN coalesce(v_city_region_name, v_region_name) ELSE NULL END, coalesce(v_city_cn, v_region_cn, v_country_name)),
    'stripped_query', v_stripped
  );
END;
$$;


-- ============================================================================
-- 3. ENTITLEMENT-SAFE DISCOVERY CANDIDATES & UPGRADED V2 SEARCH RPCS
-- ============================================================================

-- Unified candidate fetcher for Home Feed (/) & Default Search (/search State 1) & Admin Simulator
CREATE OR REPLACE FUNCTION public.get_discovery_feed_candidates_v2(
  p_mode text DEFAULT 'product',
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
  published_at timestamptz,
  last_discovery_refresh_at timestamptz,
  distance_km numeric,
  location_precision text,
  location_tier integer,
  is_explicit_match boolean
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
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
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country;
  END IF;

  IF coalesce(p_mode, 'product') = 'service' THEN
    RETURN QUERY
    WITH svc_base AS (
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
        coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), '')) AS eff_city,
        coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        sv.category_id,
        c.name AS category_name,
        c.slug AS category_slug,
        sv.subcategory_id,
        sub.name AS subcategory_name,
        sub.slug AS subcategory_slug,
        s.id AS seller_id,
        st.display_name AS seller_name,
        st.slug AS seller_slug,
        s.is_verified AS seller_verified,
        (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS seller_avatar_path,
        (
          SELECT pl.name
          FROM public.seller_subscriptions ss
          JOIN public.plans pl ON pl.id = ss.plan_id
          WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now()
          ORDER BY ss.starts_at DESC LIMIT 1
        ) AS seller_plan_name,
        (
          SELECT pl.icon_key
          FROM public.seller_subscriptions ss
          JOIN public.plans pl ON pl.id = ss.plan_id
          WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now()
          ORDER BY ss.starts_at DESC LIMIT 1
        ) AS seller_plan_icon_key,
        (
          SELECT ma.storage_path
          FROM public.service_media sm
          JOIN public.media_assets ma ON ma.id = sm.media_id
          WHERE sm.service_id = sv.id
          ORDER BY sm.position ASC LIMIT 1
        ) AS primary_path,
        sv.quality_score,
        sv.published_at,
        sv.last_discovery_refresh_at,
        coalesce(sv.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(sv.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
          WHEN st_city.latitude IS NOT NULL AND st_city.longitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent
      FROM public.services sv
      JOIN public.sellers s ON s.id = sv.seller_id
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = sv.category_id
      LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE sv.status = 'published'
        AND s.status = 'active'
        AND public.seller_entitlement(s.id, 'max_active_services') > 0
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    svc_ranked AS (
      SELECT
        b.*,
        CASE
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
            round((6371.0 * 2.0 * asin(sqrt(least(1.0,
              power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) +
              cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) *
              power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)
            ))))::numeric, 1)
          ELSE NULL
        END AS calc_distance_km,
        public.compute_location_tier(
          v_target_city, v_target_state, v_target_country, p_viewer_lat, p_viewer_lng, v_target_continent,
          b.eff_city, b.eff_state, b.eff_country, b.eff_lat, b.eff_lng, b.loc_precision, b.item_continent
        ) AS calc_tier,
        (
          NOT v_has_explicit
          OR (
            (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(p_country_code))
            AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
            AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(b.eff_city, '')) = lower(btrim(p_city)))
          )
        ) AS exp_match
      FROM svc_base b
    )
    SELECT
      r.entity_type, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit,
      r.is_starting_price, r.eff_city, r.eff_state, r.eff_country,
      r.category_id, r.category_name, r.category_slug, r.subcategory_id, r.subcategory_name, r.subcategory_slug,
      r.seller_id, r.seller_name, r.seller_slug, r.seller_verified, r.seller_avatar_path,
      r.seller_plan_name, r.seller_plan_icon_key, r.primary_path,
      r.quality_score, r.published_at, r.last_discovery_refresh_at,
      r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM svc_ranked r
    ORDER BY r.exp_match DESC, r.calc_tier ASC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
    LIMIT least(greatest(coalesce(p_limit, 1500), 1), 3000);
  ELSE
    RETURN QUERY
    WITH prod_base AS (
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
        coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) AS eff_city,
        coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        l.category_id,
        c.name AS category_name,
        c.slug AS category_slug,
        l.subcategory_id,
        sub.name AS subcategory_name,
        sub.slug AS subcategory_slug,
        s.id AS seller_id,
        st.display_name AS seller_name,
        st.slug AS seller_slug,
        s.is_verified AS seller_verified,
        (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS seller_avatar_path,
        (
          SELECT pl.name
          FROM public.seller_subscriptions ss
          JOIN public.plans pl ON pl.id = ss.plan_id
          WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now()
          ORDER BY ss.starts_at DESC LIMIT 1
        ) AS seller_plan_name,
        (
          SELECT pl.icon_key
          FROM public.seller_subscriptions ss
          JOIN public.plans pl ON pl.id = ss.plan_id
          WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now()
          ORDER BY ss.starts_at DESC LIMIT 1
        ) AS seller_plan_icon_key,
        (
          SELECT ma.storage_path
          FROM public.listing_media lm
          JOIN public.media_assets ma ON ma.id = lm.media_id
          WHERE lm.listing_id = l.id
          ORDER BY (lm.role = 'primary') DESC, lm.position ASC LIMIT 1
        ) AS primary_path,
        l.quality_score,
        l.published_at,
        l.last_discovery_refresh_at,
        coalesce(l.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(l.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE l.status = 'published'
        AND s.status = 'active'
        AND public.seller_entitlement(s.id, 'max_active_listings') > 0
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    prod_ranked AS (
      SELECT
        b.*,
        CASE
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
            round((6371.0 * 2.0 * asin(sqrt(least(1.0,
              power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) +
              cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) *
              power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)
            ))))::numeric, 1)
          ELSE NULL
        END AS calc_distance_km,
        public.compute_location_tier(
          v_target_city, v_target_state, v_target_country, p_viewer_lat, p_viewer_lng, v_target_continent,
          b.eff_city, b.eff_state, b.eff_country, b.eff_lat, b.eff_lng, b.loc_precision, b.item_continent
        ) AS calc_tier,
        (
          NOT v_has_explicit
          OR (
            (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(p_country_code))
            AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
            AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(b.eff_city, '')) = lower(btrim(p_city)))
          )
        ) AS exp_match
      FROM prod_base b
    )
    SELECT
      r.entity_type, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit,
      r.is_starting_price, r.eff_city, r.eff_state, r.eff_country,
      r.category_id, r.category_name, r.category_slug, r.subcategory_id, r.subcategory_name, r.subcategory_slug,
      r.seller_id, r.seller_name, r.seller_slug, r.seller_verified, r.seller_avatar_path,
      r.seller_plan_name, r.seller_plan_icon_key, r.primary_path,
      r.quality_score, r.published_at, r.last_discovery_refresh_at,
      r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM prod_ranked r
    ORDER BY r.exp_match DESC, r.calc_tier ASC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
    LIMIT least(greatest(coalesce(p_limit, 1500), 1), 3000);
  END IF;
END;
$$;

-- Upgrade search_products_v2: enforces seller_entitlement, seller fallback location,
-- hierarchical 6-tier viewer ranking, and explicit location scope isolation with optional expansion metadata.
DROP FUNCTION IF EXISTS public.search_products_v2(text, text, text, numeric, numeric, text, text, text, numeric, numeric, integer, integer);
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
      coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) AS eff_city,
      coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
      coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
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
    LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
    LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
    WHERE l.status = 'published'
      AND s.status = 'active'
      AND public.seller_entitlement(s.id, 'max_active_listings') > 0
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
  ORDER BY x.expanded_flag ASC, x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

-- Upgrade search_services_v2
DROP FUNCTION IF EXISTS public.search_services_v2(text, text, text, text, text, text, numeric, numeric, integer, integer);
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
AS $$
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
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(st.city_id, s.city_id)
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
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(b.eff_city, '')) = lower(btrim(p_city)))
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
$$;

-- Upgrade search_providers_v2
DROP FUNCTION IF EXISTS public.search_providers_v2(text, text, text, text, numeric, numeric, integer, integer);
CREATE OR REPLACE FUNCTION public.search_providers_v2(
  p_query text DEFAULT NULL::text,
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
  total_count bigint,
  location_tier integer,
  is_expanded_scope boolean
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $$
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
  WITH provider_services AS (
    SELECT
      sv.seller_id,
      count(*) AS svc_count,
      array_agg(sv.title ORDER BY sv.published_at DESC) AS titles,
      string_agg(lower(sv.title || ' ' || coalesce(sv.description, '') || ' ' || c.name), ' ') AS services_corpus
    FROM public.services sv
    JOIN public.categories c ON c.id = sv.category_id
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
      coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code))) AS eff_country,
      s.is_verified,
      coalesce(ps.svc_count, 0) AS active_services_count,
      (coalesce(ps.titles, ARRAY[]::text[]))[1:3] AS sample_service_titles,
      (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS avatar_path,
      coalesce(st.latitude, city_ref.latitude) AS effective_lat,
      coalesce(st.longitude, city_ref.longitude) AS effective_lng,
      CASE
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      lower(concat_ws(' ', st.display_name, st.tagline, st.bio, st.city, st.state, n.name, coalesce(ps.services_corpus, ''))) AS corpus,
      st.updated_at
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.niches n ON n.id = s.niche_id
    LEFT JOIN provider_services ps ON ps.seller_id = s.id
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code)))
    WHERE s.status = 'active'
      AND (coalesce(ps.svc_count, 0) > 0 OR s.mode = 'service')
      AND public.seller_entitlement(s.id, 'max_active_services') > 0
      AND (
        nq IS NULL
        OR lower(st.display_name) = nq
        OR position(cleaned_q IN lower(st.display_name)) > 0
        OR cleaned_q <% lower(st.display_name)
        OR position(cleaned_q IN lower(n.name)) > 0
        OR (ps.services_corpus IS NOT NULL AND position(cleaned_q IN ps.services_corpus) > 0)
        OR (ps.services_corpus IS NOT NULL AND cleaned_q <% ps.services_corpus)
      )
  ),
  with_loc AS (
    SELECT
      c.*,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND c.effective_lat IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0,
            power(sin(radians(c.effective_lat - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(c.effective_lat)) *
            power(sin(radians(c.effective_lng - p_user_lng) / 2.0), 2)
          ))))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      public.compute_location_tier(
        v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent,
        c.city, c.state, c.eff_country, c.effective_lat, c.effective_lng, c.loc_precision, c.item_continent
      ) AS loc_tier,
      (
        NOT v_has_explicit
        OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(c.eff_country, '')) = upper(btrim(p_country_code)))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(c.state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(c.city, '')) = lower(btrim(p_city)))
        )
      ) AS explicit_loc_ok
    FROM candidates c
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
          WHEN nq IS NULL THEN 10.0 + (w.active_services_count * 2.0)
          ELSE
            (CASE WHEN lower(w.display_name) = nq OR lower(w.display_name) = cleaned_q THEN 35.0 ELSE 0.0 END) +
            (CASE WHEN position(cleaned_q IN lower(w.display_name)) > 0 THEN 20.0 ELSE 0.0 END) +
            (extensions.word_similarity(cleaned_q, w.corpus) * 22.0) +
            (least(w.active_services_count, 5) * 1.5)
        END +
        (CASE WHEN w.is_verified THEN 2.0 ELSE 0.0 END) +
        (CASE w.loc_tier WHEN 1 THEN 22.0 WHEN 2 THEN 16.0 WHEN 3 THEN 12.0 WHEN 4 THEN 8.0 WHEN 5 THEN 3.0 ELSE 0.0 END) +
        (CASE WHEN w.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (w.calc_distance_km / 15.0))) ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN lower(w.display_name) = nq OR lower(w.display_name) = cleaned_q THEN 'exact_name'
        WHEN position(cleaned_q IN lower(w.display_name)) > 0 THEN 'phrase_name'
        WHEN position(cleaned_q IN w.corpus) > 0 THEN 'service_match'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE (NOT v_has_explicit) OR w.explicit_loc_ok OR (p_expand_global AND NOT he.any_exact)
  )
  SELECT
    x.seller_id, x.display_name, x.slug, x.tagline, x.bio, x.city, x.state, x.eff_country,
    x.is_verified, x.active_services_count, x.sample_service_titles, x.avatar_path,
    x.sc, x.reason, x.calc_distance_km, x.loc_precision, count(*) OVER () AS total_count,
    x.loc_tier, x.expanded_flag
  FROM scored x
  ORDER BY x.expanded_flag ASC, x.sc DESC, x.is_verified DESC, x.updated_at DESC, x.seller_id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

-- Upgrade search_showrooms_v2
DROP FUNCTION IF EXISTS public.search_showrooms_v2(text, text, text, text, numeric, numeric, integer, integer);
CREATE OR REPLACE FUNCTION public.search_showrooms_v2(
  p_query text DEFAULT NULL::text,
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
  total_count bigint,
  location_tier integer,
  is_expanded_scope boolean
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $$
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
      coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code))) AS eff_country,
      s.is_verified,
      coalesce(si.listing_count, 0) AS active_listings_count,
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
    LEFT JOIN showroom_inventory si ON si.seller_id = s.id
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code)))
    WHERE s.status = 'active'
      AND (coalesce(si.listing_count, 0) > 0 OR s.mode = 'product')
      AND public.seller_entitlement(s.id, 'max_active_listings') > 0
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
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND c.effective_lat IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0,
            power(sin(radians(c.effective_lat - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(c.effective_lat)) *
            power(sin(radians(c.effective_lng - p_user_lng) / 2.0), 2)
          ))))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      public.compute_location_tier(
        v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent,
        c.city, c.state, c.eff_country, c.effective_lat, c.effective_lng, c.loc_precision, c.item_continent
      ) AS loc_tier,
      (
        NOT v_has_explicit
        OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(c.eff_country, '')) = upper(btrim(p_country_code)))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(c.state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(c.city, '')) = lower(btrim(p_city)))
        )
      ) AS explicit_loc_ok
    FROM candidates c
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
          WHEN nq IS NULL THEN 10.0 + (w.active_listings_count * 0.5)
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
  SELECT
    x.storefront_id, x.seller_id, x.display_name, x.slug, x.tagline, x.bio, x.city, x.state, x.eff_country,
    x.is_verified, x.active_listings_count, x.sample_categories, x.avatar_path, x.cover_path,
    x.sc, x.reason, x.calc_distance_km, x.loc_precision, count(*) OVER () AS total_count,
    x.loc_tier, x.expanded_flag
  FROM scored x
  ORDER BY x.expanded_flag ASC, x.sc DESC, x.is_verified DESC, x.updated_at DESC, x.storefront_id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

-- Upgrade search_location_feed_v2 (adds entitlement checks + optional location text filters)
DROP FUNCTION IF EXISTS public.search_location_feed_v2(text, numeric, numeric, numeric, numeric, text, integer, integer);
CREATE OR REPLACE FUNCTION public.search_location_feed_v2(
  p_query text DEFAULT NULL::text,
  p_min_lat numeric DEFAULT NULL::numeric,
  p_max_lat numeric DEFAULT NULL::numeric,
  p_min_lng numeric DEFAULT NULL::numeric,
  p_max_lng numeric DEFAULT NULL::numeric,
  p_category text DEFAULT NULL::text,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text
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
SET search_path TO 'public', 'extensions'
AS $$
DECLARE
  nq text;
  cleaned_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
BEGIN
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
        WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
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
        WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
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
    cb.seller_name, cb.seller_slug, cb.seller_verified, cb.score, count(*) OVER () AS total_count
  FROM combined cb
  ORDER BY cb.score DESC, cb.published_at DESC NULLS LAST, cb.id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;


-- ============================================================================
-- 4. SUBSCRIPTION LIFECYCLE CANCEL AT PERIOD END, EXPIRY FIX & ADMIN ASSIGNMENT
-- ============================================================================

ALTER TABLE public.seller_subscriptions
  ADD COLUMN IF NOT EXISTS cancel_at_period_end boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS cancelled_at timestamptz,
  ADD COLUMN IF NOT EXISTS cancelled_by uuid REFERENCES auth.users(id);

CREATE OR REPLACE FUNCTION public.subscription_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_seller_mode public.seller_mode;
  v_plan_mode public.seller_mode;
  v_plan_active boolean;
BEGIN
  IF current_setting('app.subscription_activation', true) IS DISTINCT FROM 'true' THEN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
      RAISE EXCEPTION 'ADMIN_REQUIRED';
    END IF;
  END IF;

  SELECT mode INTO v_seller_mode
  FROM public.sellers
  WHERE id = NEW.seller_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_SELLER';
  END IF;

  IF btrim(coalesce(NEW.change_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  IF NEW.expires_at IS NULL OR NEW.expires_at <= NEW.starts_at THEN
    RAISE EXCEPTION 'INVALID_SUBSCRIPTION_PERIOD';
  END IF;

  IF TG_OP = 'INSERT' THEN
    SELECT target_mode, is_active INTO v_plan_mode, v_plan_active
    FROM public.plans
    WHERE id = NEW.plan_id;

    IF NEW.status <> 'active' OR v_plan_active IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'INVALID_SUBSCRIPTION';
    END IF;

    IF v_plan_mode IS DISTINCT FROM v_seller_mode THEN
      RAISE EXCEPTION 'PLAN_MODE_MISMATCH';
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.seller_subscriptions
      WHERE seller_id = NEW.seller_id
        AND status = 'active'
        AND starts_at < NEW.expires_at
        AND expires_at > NEW.starts_at
    ) THEN
      RAISE EXCEPTION 'OVERLAPPING_SUBSCRIPTION';
    END IF;

    NEW.created_at := now();
    NEW.ended_at := NULL;
  ELSE
    IF NEW.id <> OLD.id
       OR NEW.seller_id <> OLD.seller_id
       OR NEW.plan_id <> OLD.plan_id
       OR NEW.starts_at <> OLD.starts_at
       OR NEW.expires_at IS DISTINCT FROM OLD.expires_at
       OR NEW.created_at <> OLD.created_at THEN
      RAISE EXCEPTION 'SUBSCRIPTION_IMMUTABLE';
    END IF;

    IF OLD.status = 'active' AND NEW.status = 'active' THEN
      -- Allow scheduling or clearing cancel_at_period_end on an active subscription
      IF NEW.cancel_at_period_end IS DISTINCT FROM OLD.cancel_at_period_end THEN
        IF NEW.cancel_at_period_end THEN
          NEW.cancelled_at := coalesce(NEW.cancelled_at, now());
          NEW.cancelled_by := coalesce(NEW.cancelled_by, auth.uid());
        ELSE
          NEW.cancelled_at := NULL;
          NEW.cancelled_by := NULL;
        END IF;
        RETURN NEW;
      END IF;
      RAISE EXCEPTION 'INVALID_SUBSCRIPTION_TRANSITION';
    END IF;

    IF OLD.status <> 'active' OR NEW.status NOT IN ('cancelled', 'expired') THEN
      RAISE EXCEPTION 'INVALID_SUBSCRIPTION_TRANSITION';
    END IF;

    IF NEW.status = 'expired' AND NEW.expires_at > now() THEN
      RAISE EXCEPTION 'SUBSCRIPTION_NOT_EXPIRED';
    END IF;

    IF NEW.status = 'cancelled' THEN
      NEW.cancelled_at := coalesce(NEW.cancelled_at, now());
      NEW.cancelled_by := coalesce(NEW.cancelled_by, auth.uid());
    END IF;
    NEW.ended_at := now();
  END IF;

  RETURN NEW;
END;
$$;

-- Fix critical Stage 0 bug: pg_cron expiry failed subscription_guard because app.subscription_activation wasn't set
CREATE OR REPLACE FUNCTION public.expire_due_seller_subscriptions()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_count integer := 0;
  v_seller_ids uuid[];
  v_sid uuid;
  v_default_plan uuid;
  v_mode public.seller_mode;
BEGIN
  PERFORM set_config('app.subscription_activation', 'true', true);

  WITH updated AS (
    UPDATE public.seller_subscriptions
    SET status = CASE
          WHEN cancel_at_period_end THEN 'cancelled'::public.subscription_status
          ELSE 'expired'::public.subscription_status
        END,
        ended_at = now(),
        cancelled_at = CASE WHEN cancel_at_period_end THEN coalesce(cancelled_at, now()) ELSE cancelled_at END,
        change_reason = CASE
          WHEN cancel_at_period_end THEN 'Cancelled automatically at end of paid billing period'
          ELSE 'Subscription term expired automatically'
        END
    WHERE status = 'active'
      AND expires_at <= now()
    RETURNING seller_id
  )
  SELECT array_agg(DISTINCT seller_id), count(*) INTO v_seller_ids, v_count FROM updated;

  IF v_seller_ids IS NOT NULL THEN
    FOREACH v_sid IN ARRAY v_seller_ids LOOP
      IF NOT EXISTS (
        SELECT 1 FROM public.seller_subscriptions ss
        WHERE ss.seller_id = v_sid AND ss.status = 'active' AND ss.expires_at > now()
      ) THEN
        SELECT mode INTO v_mode FROM public.sellers WHERE id = v_sid;
        SELECT id INTO v_default_plan FROM public.plans WHERE is_default = true AND is_active = true AND target_mode = v_mode LIMIT 1;
        IF v_default_plan IS NOT NULL THEN
          UPDATE public.sellers SET plan_id = v_default_plan WHERE id = v_sid;
        END IF;
      END IF;
      PERFORM public.recalculate_seller_refresh_schedules(v_sid);
    END LOOP;
  END IF;

  RETURN coalesce(v_count, 0);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_subscription_change(
  p_seller uuid,
  p_plan uuid,
  p_expires timestamp with time zone,
  p_reason text,
  p_cancel uuid DEFAULT NULL::uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  sid uuid;
  v_seller_mode public.seller_mode;
  v_plan_mode public.seller_mode;
  v_plan_active boolean;
  v_default_plan uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT mode INTO v_seller_mode
  FROM public.sellers
  WHERE id = p_seller
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_SELLER';
  END IF;

  IF p_cancel IS NOT NULL THEN
    UPDATE public.seller_subscriptions
    SET status = 'cancelled',
        cancel_at_period_end = false,
        cancelled_at = now(),
        cancelled_by = auth.uid(),
        change_reason = p_reason
    WHERE id = p_cancel
      AND seller_id = p_seller
      AND status = 'active'
    RETURNING id INTO sid;

    IF sid IS NULL THEN
      RAISE EXCEPTION 'INVALID_SUBSCRIPTION';
    END IF;

    SELECT id INTO v_default_plan FROM public.plans WHERE is_default = true AND is_active = true AND target_mode = v_seller_mode LIMIT 1;
    IF v_default_plan IS NOT NULL THEN
      UPDATE public.sellers SET plan_id = v_default_plan WHERE id = p_seller;
    END IF;
    PERFORM public.recalculate_seller_refresh_schedules(p_seller);
    RETURN sid;
  END IF;

  SELECT target_mode, is_active INTO v_plan_mode, v_plan_active
  FROM public.plans
  WHERE id = p_plan;

  IF NOT FOUND OR v_plan_active IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'INVALID_SUBSCRIPTION';
  END IF;

  IF v_plan_mode IS DISTINCT FROM v_seller_mode THEN
    RAISE EXCEPTION 'PLAN_MODE_MISMATCH';
  END IF;

  UPDATE public.seller_subscriptions
  SET status = CASE
        WHEN expires_at <= now() THEN 'expired'::public.subscription_status
        ELSE 'cancelled'::public.subscription_status
      END,
      cancel_at_period_end = false,
      cancelled_at = CASE WHEN expires_at > now() THEN now() ELSE cancelled_at END,
      cancelled_by = CASE WHEN expires_at > now() THEN auth.uid() ELSE cancelled_by END,
      change_reason = p_reason
  WHERE seller_id = p_seller
    AND status = 'active';

  INSERT INTO public.seller_subscriptions(seller_id, plan_id, expires_at, change_reason)
  VALUES (p_seller, p_plan, p_expires, p_reason)
  RETURNING id INTO sid;

  UPDATE public.sellers SET plan_id = p_plan WHERE id = p_seller;
  PERFORM public.recalculate_seller_refresh_schedules(p_seller);

  PERFORM public.write_audit(
    'admin.subscription.assign',
    'seller_subscriptions',
    sid,
    jsonb_build_object('seller_id', p_seller, 'plan_id', p_plan, 'expires_at', p_expires, 'reason', p_reason)
  );

  RETURN sid;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cancel_seller_subscription(
  p_seller_id uuid,
  p_subscription_id uuid DEFAULT NULL::uuid,
  p_mode text DEFAULT 'immediate'::text,
  p_reason text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_seller public.sellers;
  v_sub public.seller_subscriptions;
  v_plan_name text;
  v_default_plan_id uuid;
  v_pending_payments int := 0;
  v_action text;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  IF p_mode NOT IN ('immediate', 'period_end') THEN
    RAISE EXCEPTION 'INVALID_CANCELLATION_MODE';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_SELLER';
  END IF;

  SELECT * INTO v_sub
  FROM public.seller_subscriptions
  WHERE seller_id = p_seller_id
    AND status = 'active'
    AND (p_subscription_id IS NULL OR id = p_subscription_id)
  ORDER BY expires_at DESC, created_at DESC
  LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'NO_ACTIVE_SUBSCRIPTION';
  END IF;

  SELECT name INTO v_plan_name FROM public.plans WHERE id = v_sub.plan_id;

  SELECT count(*) INTO v_pending_payments
  FROM public.payment_submissions ps
  WHERE ps.seller_id = p_seller_id
    AND ps.status::text IN ('pending', 'processing');

  IF p_mode = 'period_end' THEN
    UPDATE public.seller_subscriptions
    SET cancel_at_period_end = true,
        cancelled_at = now(),
        cancelled_by = v_admin_id,
        change_reason = p_reason
    WHERE id = v_sub.id
    RETURNING * INTO v_sub;

    v_action := 'admin.subscription.cancel_period_end';
  ELSE
    UPDATE public.seller_subscriptions
    SET status = 'cancelled',
        cancel_at_period_end = false,
        cancelled_at = now(),
        cancelled_by = v_admin_id,
        change_reason = p_reason
    WHERE id = v_sub.id
    RETURNING * INTO v_sub;

    SELECT id INTO v_default_plan_id
    FROM public.plans
    WHERE is_default = true AND is_active = true AND target_mode = v_seller.mode
    LIMIT 1;

    IF v_default_plan_id IS NOT NULL THEN
      UPDATE public.sellers SET plan_id = v_default_plan_id WHERE id = p_seller_id;
    END IF;

    PERFORM public.recalculate_seller_refresh_schedules(p_seller_id);
    v_action := 'admin.subscription.cancel_immediate';
  END IF;

  PERFORM public.write_audit(
    v_action,
    'seller_subscriptions',
    v_sub.id,
    jsonb_build_object(
      'seller_id', p_seller_id,
      'plan_id', v_sub.plan_id,
      'plan_name', v_plan_name,
      'mode', p_mode,
      'effective_status', v_sub.status,
      'cancel_at_period_end', v_sub.cancel_at_period_end,
      'expires_at', v_sub.expires_at,
      'pending_payment_submissions', v_pending_payments,
      'reason', p_reason
    )
  );

  RETURN jsonb_build_object(
    'ok', true,
    'action', v_action,
    'subscription_id', v_sub.id,
    'plan_name', v_plan_name,
    'status', v_sub.status,
    'cancel_at_period_end', v_sub.cancel_at_period_end,
    'expires_at', v_sub.expires_at,
    'ended_at', v_sub.ended_at,
    'pending_payment_submissions', v_pending_payments
  );
END;
$$;


-- ============================================================================
-- 5. PRODUCT DISCOVERY-REFRESH INTERVAL OVERRIDE & POLICY ENGINE
-- ============================================================================

ALTER TABLE public.sellers
  ADD COLUMN IF NOT EXISTS refresh_interval_override_hours integer
    CHECK (refresh_interval_override_hours IS NULL OR (refresh_interval_override_hours >= 1 AND refresh_interval_override_hours <= 720)),
  ADD COLUMN IF NOT EXISTS manual_refresh_enabled boolean,
  ADD COLUMN IF NOT EXISTS refresh_policy_reason text,
  ADD COLUMN IF NOT EXISTS refresh_policy_updated_at timestamptz,
  ADD COLUMN IF NOT EXISTS refresh_policy_updated_by uuid REFERENCES auth.users(id);

INSERT INTO public.app_settings (key, value, description)
VALUES
  ('discovery_default_refresh_interval_hours', '48'::jsonb, 'Platform default discovery refresh interval in hours when no seller override or plan entitlement applies'),
  ('discovery_allow_manual_refresh', 'true'::jsonb, 'Platform default allowing eligible sellers to trigger manual discovery refresh when interval is due')
ON CONFLICT (key) DO NOTHING;

-- Protect admin-only seller fields including refresh policy overrides
CREATE OR REPLACE FUNCTION public.sellers_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  nm public.seller_mode;
  admin boolean := public.is_admin() OR auth.uid() IS NULL;
BEGIN
  SELECT mode INTO nm FROM public.niches WHERE id = NEW.niche_id AND is_active;
  IF nm IS NULL THEN RAISE EXCEPTION 'INVALID_NICHE: niche not found or inactive'; END IF;
  IF nm <> NEW.mode THEN RAISE EXCEPTION 'NICHE_MODE_MISMATCH: niche does not match seller mode'; END IF;

  IF TG_OP = 'INSERT' THEN
    IF NOT admin THEN
      IF NEW.owner_id <> auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN: owner mismatch'; END IF;
      NEW.status := 'active';
      NEW.is_verified := false;
      NEW.plan_id := NULL;
      NEW.refresh_interval_override_hours := NULL;
      NEW.manual_refresh_enabled := NULL;
      NEW.refresh_policy_reason := NULL;
      NEW.refresh_policy_updated_at := NULL;
      NEW.refresh_policy_updated_by := NULL;
    END IF;
    IF NEW.plan_id IS NULL THEN
      SELECT id INTO NEW.plan_id FROM public.plans WHERE is_default AND target_mode = NEW.mode LIMIT 1;
    END IF;
  ELSE
    IF NOT admin AND (
      NEW.owner_id <> OLD.owner_id
      OR NEW.mode <> OLD.mode
      OR NEW.niche_id <> OLD.niche_id
      OR NEW.status <> OLD.status
      OR NEW.is_verified <> OLD.is_verified
      OR NEW.plan_id IS DISTINCT FROM OLD.plan_id
      OR NEW.refresh_interval_override_hours IS DISTINCT FROM OLD.refresh_interval_override_hours
      OR NEW.manual_refresh_enabled IS DISTINCT FROM OLD.manual_refresh_enabled
    ) THEN
      RAISE EXCEPTION 'LOCKED: seller mode, niche, status, verification, plan, and refresh policy can only be changed by an admin';
    END IF;

    IF NEW.owner_id <> OLD.owner_id THEN
      RAISE EXCEPTION 'LOCKED: owner cannot change';
    END IF;

    NEW.updated_at := now();

    IF admin AND auth.uid() IS NOT NULL AND (
      NEW.status <> OLD.status
      OR NEW.is_verified <> OLD.is_verified
      OR NEW.plan_id IS DISTINCT FROM OLD.plan_id
      OR NEW.niche_id <> OLD.niche_id
    ) THEN
      PERFORM public.write_audit(
        'seller.update',
        'seller',
        NEW.id,
        jsonb_build_object(
          'status', jsonb_build_array(OLD.status, NEW.status),
          'verified', jsonb_build_array(OLD.is_verified, NEW.is_verified),
          'plan', jsonb_build_array(OLD.plan_id, NEW.plan_id),
          'niche', jsonb_build_array(OLD.niche_id, NEW.niche_id)
        )
      );
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- Upgrade seller_refresh_interval_hours with 3-tier hierarchy:
-- 1) Explicit admin override on sellers -> 2) Active plan entitlement -> 3) Platform default
CREATE OR REPLACE FUNCTION public.seller_refresh_interval_hours(_seller uuid)
RETURNS integer
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT CASE
    WHEN NOT EXISTS (
      SELECT 1 FROM public.sellers WHERE id = _seller AND status = 'active'
    ) THEN 0
    ELSE GREATEST(
      1,
      COALESCE(
        (SELECT NULLIF(s.refresh_interval_override_hours, 0) FROM public.sellers s WHERE s.id = _seller),
        NULLIF(public.seller_entitlement(_seller, 'auto_refresh_interval_hours'), 0),
        (
          SELECT e.int_value
          FROM public.sellers s
          JOIN public.plans p ON p.is_default AND p.is_active AND p.target_mode = s.mode
          JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = 'auto_refresh_interval_hours'
          WHERE s.id = _seller
          LIMIT 1
        ),
        (SELECT greatest(1, least(720, (value::text)::integer)) FROM public.app_settings WHERE key = 'discovery_default_refresh_interval_hours' AND value::text ~ '^[0-9]+$' LIMIT 1),
        48
      )
    )
  END;
$$;

CREATE OR REPLACE FUNCTION public.get_seller_refresh_policy(p_seller_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_seller public.sellers;
  v_plan_hours integer;
  v_default_hours integer;
  v_effective_hours integer;
  v_policy_source text;
  v_platform_manual boolean;
  v_manual_allowed boolean;
  v_active_cnt int;
  v_paused_cnt int;
  v_last_refresh timestamptz;
  v_next_eligible timestamptz;
  v_plan_name text;
BEGIN
  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_SELLER';
  END IF;

  IF NOT public.is_admin() AND (auth.uid() IS NULL OR v_seller.owner_id <> auth.uid()) THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  SELECT pl.name INTO v_plan_name
  FROM public.seller_subscriptions ss
  JOIN public.plans pl ON pl.id = ss.plan_id
  WHERE ss.seller_id = p_seller_id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now()
  ORDER BY ss.starts_at DESC LIMIT 1;

  v_plan_hours := NULLIF(public.seller_entitlement(p_seller_id, 'auto_refresh_interval_hours'), 0);

  SELECT coalesce(
    (SELECT greatest(1, least(720, (value::text)::integer)) FROM public.app_settings WHERE key = 'discovery_default_refresh_interval_hours' AND value::text ~ '^[0-9]+$' LIMIT 1),
    (SELECT e.int_value FROM public.plans p JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = 'auto_refresh_interval_hours' WHERE p.is_default AND p.is_active AND p.target_mode = v_seller.mode LIMIT 1),
    48
  ) INTO v_default_hours;

  IF v_seller.refresh_interval_override_hours IS NOT NULL AND v_seller.refresh_interval_override_hours > 0 THEN
    v_policy_source := 'admin_override';
    v_effective_hours := v_seller.refresh_interval_override_hours;
  ELSIF v_plan_hours IS NOT NULL AND v_plan_hours > 0 THEN
    v_policy_source := 'plan_entitlement';
    v_effective_hours := v_plan_hours;
  ELSE
    v_policy_source := 'platform_default';
    v_effective_hours := v_default_hours;
  END IF;

  SELECT coalesce((SELECT CASE WHEN lower(value::text) = 'false' THEN false ELSE true END FROM public.app_settings WHERE key = 'discovery_allow_manual_refresh' LIMIT 1), true)
  INTO v_platform_manual;

  v_manual_allowed := coalesce(v_seller.manual_refresh_enabled, v_platform_manual);

  SELECT
    count(*) FILTER (WHERE refresh_status = 'active'),
    count(*) FILTER (WHERE refresh_status = 'paused'),
    max(last_refresh_at),
    min(next_refresh_at) FILTER (WHERE refresh_status = 'active')
  INTO v_active_cnt, v_paused_cnt, v_last_refresh, v_next_eligible
  FROM public.listing_refresh_schedules
  WHERE seller_id = p_seller_id;

  RETURN jsonb_build_object(
    'seller_id', p_seller_id,
    'seller_status', v_seller.status,
    'effective_interval_hours', v_effective_hours,
    'policy_source', v_policy_source,
    'admin_override_hours', v_seller.refresh_interval_override_hours,
    'plan_interval_hours', v_plan_hours,
    'plan_name', v_plan_name,
    'platform_default_hours', v_default_hours,
    'manual_refresh_override', v_seller.manual_refresh_enabled,
    'platform_manual_refresh_default', v_platform_manual,
    'manual_refresh_allowed', v_manual_allowed,
    'policy_reason', v_seller.refresh_policy_reason,
    'policy_updated_at', v_seller.refresh_policy_updated_at,
    'active_schedules_count', coalesce(v_active_cnt, 0),
    'paused_schedules_count', coalesce(v_paused_cnt, 0),
    'last_refresh_at', v_last_refresh,
    'next_eligible_refresh_at', v_next_eligible,
    'can_manual_refresh_now', (v_manual_allowed AND v_seller.status = 'active' AND v_next_eligible IS NOT NULL AND v_next_eligible <= now())
  );
END;
$$;

-- Fix refresh schedule recalculation so reactivated/renewed sellers recover from paused schedules automatically
CREATE OR REPLACE FUNCTION public.recalculate_seller_refresh_schedules(p_seller_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_interval integer;
  v_sub_id uuid;
  v_seller_active boolean;
  v_mode public.seller_mode;
  v_quota integer;
BEGIN
  SELECT (status = 'active'), mode INTO v_seller_active, v_mode FROM public.sellers WHERE id = p_seller_id;
  v_interval := GREATEST(1, public.seller_refresh_interval_hours(p_seller_id));
  v_sub_id := public.active_seller_subscription_id(p_seller_id);
  v_quota := public.seller_entitlement(p_seller_id, CASE WHEN v_mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END);

  IF NOT coalesce(v_seller_active, false) OR coalesce(v_quota, 0) <= 0 THEN
    UPDATE public.listing_refresh_schedules
    SET refresh_status = 'paused',
        pause_reason = CASE WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive' ELSE 'entitlement_exhausted' END,
        updated_at = now()
    WHERE seller_id = p_seller_id AND refresh_status = 'active';
    RETURN;
  END IF;

  -- Reactivate eligible paused items AND align all schedules to effective interval
  UPDATE public.listing_refresh_schedules s
  SET interval_hours = v_interval,
      subscription_id = v_sub_id,
      refresh_status = CASE
        WHEN s.refresh_status = 'paused' AND s.pause_reason IN ('seller_inactive', 'entitlement_exhausted', 'item_not_published')
             AND (
               (s.item_kind = 'product' AND EXISTS (SELECT 1 FROM public.listings l WHERE l.id = s.listing_id AND l.status = 'published'))
               OR
               (s.item_kind = 'service' AND EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = s.service_id AND sv.status = 'published'))
             )
        THEN 'active'
        ELSE s.refresh_status
      END,
      pause_reason = CASE
        WHEN s.refresh_status = 'paused' AND s.pause_reason IN ('seller_inactive', 'entitlement_exhausted', 'item_not_published')
             AND (
               (s.item_kind = 'product' AND EXISTS (SELECT 1 FROM public.listings l WHERE l.id = s.listing_id AND l.status = 'published'))
               OR
               (s.item_kind = 'service' AND EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = s.service_id AND sv.status = 'published'))
             )
        THEN NULL
        ELSE s.pause_reason
      END,
      next_refresh_at = s.last_refresh_at + make_interval(
        hours => v_interval,
        mins => abs(('x' || substr(md5(coalesce(s.listing_id, s.service_id)::text), 1, 6))::bit(24)::integer) % 45
      ),
      updated_at = now()
  WHERE s.seller_id = p_seller_id;
END;
$$;

-- Fix process_due_listing_refreshes to preserve deterministic per-item stagger on every cycle
CREATE OR REPLACE FUNCTION public.process_due_listing_refreshes(p_batch_size integer DEFAULT 100)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  rec RECORD;
  v_now timestamptz := now();
  v_interval integer;
  v_sub_id uuid;
  v_stagger_minutes integer;
  v_next timestamptz;
  v_seller_active boolean;
  v_item_published boolean;
  v_quota integer;
  v_refreshed_products integer := 0;
  v_refreshed_services integer := 0;
  v_paused integer := 0;
BEGIN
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
      SELECT (status = 'published') INTO v_item_published FROM public.listings WHERE id = rec.listing_id;
      v_quota := public.seller_entitlement(rec.seller_id, 'max_active_listings');
    ELSE
      SELECT (status = 'published') INTO v_item_published FROM public.services WHERE id = rec.service_id;
      v_quota := public.seller_entitlement(rec.seller_id, 'max_active_services');
    END IF;

    IF NOT coalesce(v_seller_active, false) OR NOT coalesce(v_item_published, false) OR coalesce(v_quota, 0) <= 0 THEN
      UPDATE public.listing_refresh_schedules
      SET refresh_status = 'paused',
          pause_reason = CASE
            WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive'
            WHEN NOT coalesce(v_item_published, false) THEN 'item_not_published'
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
$$;

CREATE OR REPLACE FUNCTION public.admin_set_seller_refresh_policy(
  p_seller_id uuid,
  p_override_hours integer DEFAULT NULL::integer,
  p_manual_refresh_enabled boolean DEFAULT NULL::boolean,
  p_reason text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_prev public.sellers;
  v_prev_effective int;
  v_new_policy jsonb;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  IF p_override_hours IS NOT NULL AND (p_override_hours < 1 OR p_override_hours > 720) THEN
    RAISE EXCEPTION 'INVALID_REFRESH_INTERVAL: must be between 1 and 720 hours';
  END IF;

  SELECT * INTO v_prev FROM public.sellers WHERE id = p_seller_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_SELLER';
  END IF;

  v_prev_effective := public.seller_refresh_interval_hours(p_seller_id);

  UPDATE public.sellers
  SET refresh_interval_override_hours = p_override_hours,
      manual_refresh_enabled = p_manual_refresh_enabled,
      refresh_policy_reason = p_reason,
      refresh_policy_updated_at = now(),
      refresh_policy_updated_by = v_admin_id
  WHERE id = p_seller_id;

  PERFORM public.recalculate_seller_refresh_schedules(p_seller_id);
  v_new_policy := public.get_seller_refresh_policy(p_seller_id);

  PERFORM public.write_audit(
    'admin.seller.refresh_policy',
    'sellers',
    p_seller_id,
    jsonb_build_object(
      'previous_override_hours', v_prev.refresh_interval_override_hours,
      'new_override_hours', p_override_hours,
      'previous_effective_hours', v_prev_effective,
      'new_effective_hours', (v_new_policy->>'effective_interval_hours')::int,
      'previous_manual_override', v_prev.manual_refresh_enabled,
      'new_manual_override', p_manual_refresh_enabled,
      'reason', p_reason
    )
  );

  RETURN v_new_policy;
END;
$$;

-- Seller or Admin triggered listing/seller refresh respecting interval & status guarantees (NEVER modifies published_at)
CREATE OR REPLACE FUNCTION public.admin_trigger_seller_refresh(
  p_seller_id uuid,
  p_item_kind text DEFAULT NULL::text,
  p_item_id uuid DEFAULT NULL::uuid,
  p_force boolean DEFAULT false,
  p_reason text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_now timestamptz := now();
  v_interval int;
  v_sub_id uuid;
  v_seller public.sellers;
  rec RECORD;
  v_next timestamptz;
  v_stagger int;
  v_count int := 0;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id;
  IF NOT FOUND OR v_seller.status <> 'active' THEN
    RAISE EXCEPTION 'ACTIVE_SELLER_REQUIRED';
  END IF;

  PERFORM set_config('app.in_discovery_refresh', 'true', true);
  v_interval := GREATEST(1, public.seller_refresh_interval_hours(p_seller_id));
  v_sub_id := public.active_seller_subscription_id(p_seller_id);

  FOR rec IN
    SELECT *
    FROM public.listing_refresh_schedules
    WHERE seller_id = p_seller_id
      AND refresh_status = 'active'
      AND (p_item_id IS NULL OR listing_id = p_item_id OR service_id = p_item_id)
      AND (p_item_kind IS NULL OR item_kind::text = p_item_kind)
      AND (p_force OR next_refresh_at <= v_now)
    FOR UPDATE SKIP LOCKED
  LOOP
    v_stagger := abs(('x' || substr(md5(coalesce(rec.listing_id, rec.service_id)::text), 1, 6))::bit(24)::integer) % 45;
    v_next := v_now + make_interval(hours => v_interval, mins => v_stagger);

    IF rec.item_kind = 'product' THEN
      UPDATE public.listings SET last_discovery_refresh_at = v_now, refresh_count = refresh_count + 1
      WHERE id = rec.listing_id AND status = 'published';
    ELSE
      UPDATE public.services SET last_discovery_refresh_at = v_now, refresh_count = refresh_count + 1
      WHERE id = rec.service_id AND status = 'published';
    END IF;

    UPDATE public.listing_refresh_schedules
    SET last_refresh_at = v_now,
        next_refresh_at = v_next,
        interval_hours = v_interval,
        subscription_id = v_sub_id,
        refresh_count = refresh_count + 1,
        updated_at = v_now
    WHERE id = rec.id;

    INSERT INTO public.listing_refresh_events (schedule_id, item_kind, listing_id, service_id, seller_id, interval_hours, refreshed_at, next_refresh_at)
    VALUES (rec.id, rec.item_kind, rec.listing_id, rec.service_id, rec.seller_id, v_interval, v_now, v_next);

    v_count := v_count + 1;
  END LOOP;

  PERFORM public.write_audit(
    'admin.seller.trigger_refresh',
    'sellers',
    p_seller_id,
    jsonb_build_object('refreshed_count', v_count, 'forced', p_force, 'item_id', p_item_id, 'reason', p_reason)
  );

  RETURN jsonb_build_object('ok', true, 'refreshed_count', v_count, 'interval_hours', v_interval, 'executed_at', v_now);
END;
$$;

CREATE OR REPLACE FUNCTION public.request_my_listing_refresh(
  p_item_kind text,
  p_item_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_now timestamptz := now();
  v_seller public.sellers;
  v_sched public.listing_refresh_schedules;
  v_policy jsonb;
  v_interval int;
  v_stagger int;
  v_next timestamptz;
  v_quota int;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;

  IF p_item_kind NOT IN ('product', 'service') THEN
    RAISE EXCEPTION 'INVALID_ITEM_KIND';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_uid;
  IF NOT FOUND OR v_seller.status <> 'active' THEN
    RAISE EXCEPTION 'ACTIVE_SELLER_REQUIRED';
  END IF;

  v_policy := public.get_seller_refresh_policy(v_seller.id);
  IF NOT coalesce((v_policy->>'manual_refresh_allowed')::boolean, false) THEN
    RAISE EXCEPTION 'MANUAL_REFRESH_DISABLED';
  END IF;

  v_quota := public.seller_entitlement(v_seller.id, CASE WHEN p_item_kind = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END);
  IF coalesce(v_quota, 0) <= 0 THEN
    RAISE EXCEPTION 'ENTITLEMENT_EXHAUSTED';
  END IF;

  SELECT * INTO v_sched
  FROM public.listing_refresh_schedules
  WHERE seller_id = v_seller.id
    AND item_kind::text = p_item_kind
    AND ((p_item_kind = 'product' AND listing_id = p_item_id) OR (p_item_kind = 'service' AND service_id = p_item_id))
  FOR UPDATE;

  IF NOT FOUND OR v_sched.refresh_status <> 'active' THEN
    RAISE EXCEPTION 'REFRESH_SCHEDULE_INACTIVE';
  END IF;

  IF v_sched.next_refresh_at > v_now THEN
    RAISE EXCEPTION 'REFRESH_COOLDOWN_ACTIVE: next eligible at %', v_sched.next_refresh_at;
  END IF;

  PERFORM set_config('app.in_discovery_refresh', 'true', true);
  v_interval := GREATEST(1, public.seller_refresh_interval_hours(v_seller.id));
  v_stagger := abs(('x' || substr(md5(p_item_id::text), 1, 6))::bit(24)::integer) % 45;
  v_next := v_now + make_interval(hours => v_interval, mins => v_stagger);

  IF p_item_kind = 'product' THEN
    UPDATE public.listings SET last_discovery_refresh_at = v_now, refresh_count = refresh_count + 1
    WHERE id = p_item_id AND seller_id = v_seller.id AND status = 'published';
  ELSE
    UPDATE public.services SET last_discovery_refresh_at = v_now, refresh_count = refresh_count + 1
    WHERE id = p_item_id AND seller_id = v_seller.id AND status = 'published';
  END IF;

  UPDATE public.listing_refresh_schedules
  SET last_refresh_at = v_now,
      next_refresh_at = v_next,
      interval_hours = v_interval,
      refresh_count = refresh_count + 1,
      updated_at = v_now
  WHERE id = v_sched.id;

  INSERT INTO public.listing_refresh_events (schedule_id, item_kind, listing_id, service_id, seller_id, interval_hours, refreshed_at, next_refresh_at)
  VALUES (v_sched.id, v_sched.item_kind, v_sched.listing_id, v_sched.service_id, v_seller.id, v_interval, v_now, v_next);

  RETURN jsonb_build_object('ok', true, 'refreshed_at', v_now, 'next_refresh_at', v_next, 'interval_hours', v_interval);
END;
$$;


-- ============================================================================
-- 6. ADMIN USER / SELLER PROFILE, NICHE, TAXONOMY & OVERSIGHT CONTROLS
-- ============================================================================

-- Protect admin taxonomy repair inside listings_guard / category guards (preserves niche + subcategory guards!)
CREATE OR REPLACE FUNCTION public.listing_category_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_limit int;
  v_used_count int;
  v_is_already_used boolean;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR coalesce(current_setting('app.admin_taxonomy_repair', true), '') = 'true'
    OR (OLD.status = 'published' AND NEW.status = 'published' AND NEW.category_id IS NOT DISTINCT FROM OLD.category_id)
  ) THEN
    RETURN NEW;
  END IF;

  IF NEW.status = 'published' AND NEW.category_id IS NOT NULL THEN
    v_limit := public.seller_entitlement(NEW.seller_id, 'max_categories');
    IF v_limit IS NOT NULL AND v_limit > 0 THEN
      SELECT EXISTS (
        SELECT 1 FROM public.listings
        WHERE seller_id = NEW.seller_id AND status = 'published' AND id <> NEW.id AND category_id = NEW.category_id
      ) INTO v_is_already_used;

      IF NOT v_is_already_used THEN
        SELECT count(DISTINCT category_id) INTO v_used_count
        FROM public.listings
        WHERE seller_id = NEW.seller_id AND status = 'published' AND id <> NEW.id AND category_id IS NOT NULL;

        IF v_used_count >= v_limit THEN
          RAISE EXCEPTION 'PLAN_LIMIT: your subscription plan allows up to % distinct product categories (currently using %)', v_limit, v_used_count;
        END IF;
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION public.listing_subcategory_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_limit int;
  v_used_count int;
  v_is_already_used boolean;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR coalesce(current_setting('app.admin_taxonomy_repair', true), '') = 'true'
    OR (OLD.status = 'published' AND NEW.status = 'published' AND NEW.subcategory_id IS NOT DISTINCT FROM OLD.subcategory_id)
  ) THEN
    RETURN NEW;
  END IF;

  IF NEW.status = 'published' AND NEW.subcategory_id IS NOT NULL THEN
    v_limit := public.seller_entitlement(NEW.seller_id, 'max_subcategories');
    IF v_limit IS NOT NULL AND v_limit > 0 THEN
      SELECT EXISTS (
        SELECT 1 FROM public.listings
        WHERE seller_id = NEW.seller_id AND status = 'published' AND id <> NEW.id AND subcategory_id = NEW.subcategory_id
      ) INTO v_is_already_used;

      IF NOT v_is_already_used THEN
        SELECT count(DISTINCT subcategory_id) INTO v_used_count
        FROM public.listings
        WHERE seller_id = NEW.seller_id AND status = 'published' AND id <> NEW.id AND subcategory_id IS NOT NULL;

        IF v_used_count >= v_limit THEN
          RAISE EXCEPTION 'PLAN_LIMIT: your subscription plan allows up to % distinct product subcategories (currently using %)', v_limit, v_used_count;
        END IF;
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

-- Patch listings_guard via DO block safely (surgical extension of app.admin_taxonomy_repair alongside 0041)
DO $$
DECLARE
  v_definition text;
  v_old text := 'if becoming_published or (auth.uid() is not null and (new.category_id is distinct from old.category_id or new.subcategory_id is distinct from old.subcategory_id or new.catalogue_family_id is distinct from old.catalogue_family_id)) then';
  v_new text := 'if (coalesce(current_setting(''app.admin_taxonomy_repair'', true), '''') <> ''true'') and (becoming_published or (auth.uid() is not null and (new.category_id is distinct from old.category_id or new.subcategory_id is distinct from old.subcategory_id or new.catalogue_family_id is distinct from old.catalogue_family_id))) then';
BEGIN
  SELECT pg_get_functiondef('public.listings_guard()'::regprocedure) INTO v_definition;
  IF position(v_new in v_definition) = 0 THEN
    IF position(v_old in v_definition) = 0 THEN
      RAISE EXCEPTION 'Expected listings_guard condition not found; skipping unsafe patch';
    END IF;
    v_definition := replace(v_definition, v_old, v_new);
    EXECUTE v_definition;
  END IF;
END $$;

-- Fix admin_list_accounts stale active plan check AND add admin_list_accounts_v2 with server-side role filter
CREATE OR REPLACE FUNCTION public.admin_list_accounts(
  p_q text DEFAULT ''::text,
  p_limit integer DEFAULT 25,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  user_id uuid,
  email text,
  display_name text,
  created_at timestamptz,
  seller_id uuid,
  mode seller_mode,
  seller_status seller_status,
  store_name text,
  store_slug text,
  plan_name text,
  is_admin boolean,
  total_count bigint
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  RETURN QUERY
  SELECT p.id, u.email::text, p.display_name, p.created_at, s.id, s.mode, s.status, st.display_name, st.slug,
    coalesce(
      (SELECT pl.name FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id=ss.plan_id WHERE ss.seller_id=s.id AND ss.status='active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1),
      (SELECT pl.name FROM public.plans pl WHERE pl.id = s.plan_id)
    ),
    public.has_role(p.id,'admin'),
    count(*) OVER()
  FROM public.profiles p JOIN auth.users u ON u.id=p.id
  LEFT JOIN public.sellers s ON s.owner_id=p.id LEFT JOIN public.storefronts st ON st.seller_id=s.id
  WHERE coalesce(p_q,'')='' OR u.email ILIKE '%'||p_q||'%' OR p.display_name ILIKE '%'||p_q||'%' OR st.display_name ILIKE '%'||p_q||'%'
  ORDER BY p.created_at DESC LIMIT least(greatest(p_limit,1),100) OFFSET greatest(p_offset,0);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_list_accounts_v2(
  p_q text DEFAULT ''::text,
  p_role text DEFAULT 'all'::text,
  p_limit integer DEFAULT 20,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  user_id uuid,
  email text,
  display_name text,
  phone text,
  created_at timestamptz,
  seller_id uuid,
  mode seller_mode,
  seller_status seller_status,
  is_verified boolean,
  niche_id uuid,
  niche_name text,
  store_name text,
  store_slug text,
  country_code text,
  state_name text,
  city_name text,
  plan_name text,
  subscription_status text,
  subscription_expires_at timestamptz,
  cancel_at_period_end boolean,
  refresh_interval_hours integer,
  refresh_policy_source text,
  is_admin boolean,
  total_count bigint
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  RETURN QUERY
  SELECT
    p.id,
    u.email::text,
    p.display_name,
    p.phone,
    p.created_at,
    s.id,
    s.mode,
    s.status,
    coalesce(s.is_verified, false),
    s.niche_id,
    n.name,
    st.display_name,
    st.slug,
    s.country_code,
    coalesce(r.name, st.state),
    coalesce(c.name, st.city),
    coalesce(
      (SELECT pl.name FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id = ss.plan_id WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1),
      (SELECT pl.name FROM public.plans pl WHERE pl.id = s.plan_id)
    ),
    (SELECT ss.status::text FROM public.seller_subscriptions ss WHERE ss.seller_id = s.id ORDER BY ss.created_at DESC LIMIT 1),
    (SELECT ss.expires_at FROM public.seller_subscriptions ss WHERE ss.seller_id = s.id AND ss.status = 'active' ORDER BY ss.starts_at DESC LIMIT 1),
    coalesce((SELECT ss.cancel_at_period_end FROM public.seller_subscriptions ss WHERE ss.seller_id = s.id AND ss.status = 'active' ORDER BY ss.starts_at DESC LIMIT 1), false),
    CASE WHEN s.id IS NOT NULL THEN public.seller_refresh_interval_hours(s.id) ELSE NULL END,
    CASE
      WHEN s.id IS NULL THEN NULL
      WHEN s.refresh_interval_override_hours IS NOT NULL AND s.refresh_interval_override_hours > 0 THEN 'admin_override'
      WHEN NULLIF(public.seller_entitlement(s.id, 'auto_refresh_interval_hours'), 0) IS NOT NULL THEN 'plan_entitlement'
      ELSE 'platform_default'
    END,
    public.has_role(p.id, 'admin'),
    count(*) OVER()
  FROM public.profiles p
  JOIN auth.users u ON u.id = p.id
  LEFT JOIN public.sellers s ON s.owner_id = p.id
  LEFT JOIN public.niches n ON n.id = s.niche_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  LEFT JOIN public.regions r ON r.id = s.region_id
  LEFT JOIN public.cities c ON c.id = s.city_id
  WHERE (
    coalesce(btrim(p_q), '') = ''
    OR u.email ILIKE '%' || btrim(p_q) || '%'
    OR coalesce(p.display_name, '') ILIKE '%' || btrim(p_q) || '%'
    OR coalesce(st.display_name, '') ILIKE '%' || btrim(p_q) || '%'
    OR coalesce(st.slug, '') ILIKE '%' || btrim(p_q) || '%'
  )
  AND (
    coalesce(p_role, 'all') = 'all'
    OR (p_role = 'admin' AND public.has_role(p.id, 'admin'))
    OR (p_role = 'buyer' AND s.id IS NULL)
    OR (p_role = 'product' AND s.id IS NOT NULL AND s.mode = 'product')
    OR (p_role = 'service' AND s.id IS NOT NULL AND s.mode = 'service')
  )
  ORDER BY p.created_at DESC
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

-- Full single-account operational detail view for Command Center drawer
CREATE OR REPLACE FUNCTION public.admin_get_account_detail(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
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
  v_audits jsonb;
  v_prod_count int := 0;
  v_svc_count int := 0;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  SELECT
    p.id, u.email::text AS email, p.display_name, p.phone, p.locale, p.timezone,
    p.created_at, p.updated_at, u.last_sign_in_at,
    public.has_role(p.id, 'admin') AS is_admin
  INTO v_profile
  FROM public.profiles p
  JOIN auth.users u ON u.id = p.id
  WHERE p.id = p_user_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = p_user_id;

  IF v_seller.id IS NOT NULL THEN
    SELECT * INTO v_store FROM public.storefronts WHERE seller_id = v_seller.id;
    SELECT * INTO v_niche FROM public.niches WHERE id = v_seller.niche_id;
    SELECT name INTO v_country_name FROM public.countries WHERE code = v_seller.country_code;
    SELECT name INTO v_region_name FROM public.regions WHERE id = v_seller.region_id;
    SELECT name INTO v_city_name FROM public.cities WHERE id = v_seller.city_id;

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

    v_refresh_policy := public.get_seller_refresh_policy(v_seller.id);

    IF v_seller.mode = 'service' THEN
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', sv.id, 'item_kind', 'service', 'title', sv.title, 'slug', sv.slug, 'status', sv.status,
        'category_id', sv.category_id, 'category_name', c.name, 'category_niche_id', c.niche_id,
        'subcategory_id', sv.subcategory_id, 'subcategory_name', sub.name,
        'city', sv.city, 'state', sv.state,
        'niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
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
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', l.id, 'item_kind', 'product', 'title', l.title, 'slug', l.slug, 'status', l.status,
        'category_id', l.category_id, 'category_name', c.name, 'category_niche_id', c.niche_id,
        'subcategory_id', l.subcategory_id, 'subcategory_name', sub.name,
        'city', l.city, 'state', l.state,
        'niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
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

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', al.id,
    'actor_id', al.actor_id,
    'action', al.action,
    'entity_type', al.entity_type,
    'entity_id', al.entity_id,
    'details', al.details,
    'created_at', al.created_at
  ) ORDER BY al.created_at DESC), '[]'::jsonb)
  INTO v_audits
  FROM (
    SELECT * FROM public.audit_log
    WHERE entity_id = p_user_id
       OR (v_seller.id IS NOT NULL AND (
         entity_id = v_seller.id
         OR (details->>'seller_id')::text = v_seller.id::text
         OR (details->>'user_id')::text = p_user_id::text
       ))
    ORDER BY created_at DESC
    LIMIT 40
  ) al;

  RETURN jsonb_build_object(
    'profile', to_jsonb(v_profile),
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
    'pending_payments', coalesce(v_pending_payments, '[]'::jsonb),
    'entitlements', v_entitlements,
    'refresh_policy', v_refresh_policy,
    'items', coalesce(v_items, '[]'::jsonb),
    'audit_history', v_audits
  );
END;
$$;

-- Safe Admin User/Seller/Storefront Profile Update (never alters auth passwords/tokens)
CREATE OR REPLACE FUNCTION public.admin_update_account_profile(
  p_user_id uuid,
  p_display_name text DEFAULT NULL::text,
  p_phone text DEFAULT NULL::text,
  p_locale text DEFAULT NULL::text,
  p_timezone text DEFAULT NULL::text,
  p_whatsapp_e164 text DEFAULT NULL::text,
  p_is_verified boolean DEFAULT NULL::boolean,
  p_country_code text DEFAULT NULL::text,
  p_region_id uuid DEFAULT NULL::uuid,
  p_city_id uuid DEFAULT NULL::uuid,
  p_store_display_name text DEFAULT NULL::text,
  p_store_tagline text DEFAULT NULL::text,
  p_store_bio text DEFAULT NULL::text,
  p_store_identity_type text DEFAULT NULL::text,
  p_reason text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_prev_profile public.profiles;
  v_seller public.sellers;
  v_city RECORD;
  v_region RECORD;
  v_resolved_city_name text;
  v_resolved_region_name text;
  v_resolved_country text;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_prev_profile FROM public.profiles WHERE id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;

  UPDATE public.profiles
  SET display_name = coalesce(nullif(btrim(p_display_name), ''), display_name),
      phone = CASE WHEN p_phone IS NOT NULL THEN nullif(btrim(p_phone), '') ELSE phone END,
      locale = coalesce(nullif(btrim(p_locale), ''), locale),
      timezone = coalesce(nullif(btrim(p_timezone), ''), timezone),
      updated_at = now()
  WHERE id = p_user_id;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = p_user_id FOR UPDATE;
  IF v_seller.id IS NOT NULL THEN
    -- Validate geographic hierarchy consistently when supplied
    IF p_city_id IS NOT NULL THEN
      SELECT c.id, c.name, c.region_id, r.name AS region_name, r.country_code
      INTO v_city
      FROM public.cities c
      JOIN public.regions r ON r.id = c.region_id
      WHERE c.id = p_city_id;
      IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_CITY'; END IF;
      v_resolved_country := v_city.country_code;
      v_resolved_region_name := v_city.region_name;
      v_resolved_city_name := v_city.name;
    ELSIF p_region_id IS NOT NULL THEN
      SELECT r.id, r.name, r.country_code INTO v_region FROM public.regions r WHERE r.id = p_region_id;
      IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_REGION'; END IF;
      v_resolved_country := v_region.country_code;
      v_resolved_region_name := v_region.name;
      v_resolved_city_name := NULL;
    ELSIF nullif(upper(btrim(coalesce(p_country_code, ''))), '') IS NOT NULL THEN
      IF NOT EXISTS (SELECT 1 FROM public.countries WHERE code = upper(btrim(p_country_code))) THEN
        RAISE EXCEPTION 'INVALID_COUNTRY';
      END IF;
      v_resolved_country := upper(btrim(p_country_code));
    END IF;

    UPDATE public.sellers
    SET whatsapp_e164 = coalesce(nullif(btrim(p_whatsapp_e164), ''), whatsapp_e164),
        is_verified = coalesce(p_is_verified, is_verified),
        country_code = coalesce(v_resolved_country, country_code),
        region_id = CASE
          WHEN p_city_id IS NOT NULL THEN v_city.region_id
          WHEN p_region_id IS NOT NULL THEN v_region.id
          WHEN p_country_code IS NOT NULL AND p_country_code <> country_code THEN NULL
          ELSE region_id
        END,
        city_id = CASE
          WHEN p_city_id IS NOT NULL THEN v_city.id
          WHEN p_region_id IS NOT NULL OR (p_country_code IS NOT NULL AND p_country_code <> country_code) THEN NULL
          ELSE city_id
        END
    WHERE id = v_seller.id;

    UPDATE public.storefronts
    SET display_name = coalesce(nullif(btrim(p_store_display_name), ''), display_name),
        tagline = CASE WHEN p_store_tagline IS NOT NULL THEN nullif(btrim(p_store_tagline), '') ELSE tagline END,
        bio = CASE WHEN p_store_bio IS NOT NULL THEN nullif(btrim(p_store_bio), '') ELSE bio END,
        identity_type = CASE WHEN p_store_identity_type IN ('personal', 'business') THEN p_store_identity_type ELSE identity_type END,
        country_code = coalesce(v_resolved_country, country_code),
        region_id = CASE
          WHEN p_city_id IS NOT NULL THEN v_city.region_id
          WHEN p_region_id IS NOT NULL THEN v_region.id
          WHEN p_country_code IS NOT NULL AND p_country_code <> country_code THEN NULL
          ELSE region_id
        END,
        city_id = CASE
          WHEN p_city_id IS NOT NULL THEN v_city.id
          WHEN p_region_id IS NOT NULL OR (p_country_code IS NOT NULL AND p_country_code <> country_code) THEN NULL
          ELSE city_id
        END,
        state = CASE
          WHEN v_resolved_region_name IS NOT NULL THEN v_resolved_region_name
          WHEN p_country_code IS NOT NULL AND p_country_code <> country_code THEN NULL
          ELSE state
        END,
        city = CASE
          WHEN p_city_id IS NOT NULL THEN v_resolved_city_name
          WHEN p_region_id IS NOT NULL OR (p_country_code IS NOT NULL AND p_country_code <> country_code) THEN NULL
          ELSE city
        END,
        updated_at = now()
    WHERE seller_id = v_seller.id;
  END IF;

  PERFORM public.write_audit(
    'admin.account.profile_update',
    'profile',
    p_user_id,
    jsonb_build_object(
      'user_id', p_user_id,
      'seller_id', v_seller.id,
      'previous_display_name', v_prev_profile.display_name,
      'new_display_name', coalesce(nullif(btrim(p_display_name), ''), v_prev_profile.display_name),
      'previous_phone', v_prev_profile.phone,
      'new_phone', CASE WHEN p_phone IS NOT NULL THEN nullif(btrim(p_phone), '') ELSE v_prev_profile.phone END,
      'resolved_country', v_resolved_country,
      'resolved_state', v_resolved_region_name,
      'resolved_city', v_resolved_city_name,
      'reason', p_reason
    )
  );

  RETURN public.admin_get_account_detail(p_user_id);
END;
$$;

-- Safe Admin Seller Niche Assignment (preserves all existing listings, flags mismatched listings for attention)
CREATE OR REPLACE FUNCTION public.admin_set_seller_niche(
  p_seller_id uuid,
  p_niche_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_seller public.sellers;
  v_old_niche public.niches;
  v_new_niche public.niches;
  v_mismatched jsonb;
  v_mismatch_count int := 0;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_SELLER'; END IF;

  SELECT * INTO v_old_niche FROM public.niches WHERE id = v_seller.niche_id;
  SELECT * INTO v_new_niche FROM public.niches WHERE id = p_niche_id AND is_active = true;
  IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_NICHE'; END IF;

  IF v_new_niche.mode IS DISTINCT FROM v_seller.mode THEN
    RAISE EXCEPTION 'NICHE_MODE_MISMATCH: niche mode (%) does not match seller mode (%)', v_new_niche.mode, v_seller.mode;
  END IF;

  UPDATE public.sellers SET niche_id = p_niche_id WHERE id = p_seller_id;

  IF v_seller.mode = 'service' THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', sv.id, 'title', sv.title, 'status', sv.status,
      'category_id', c.id, 'category_name', c.name, 'category_niche_id', c.niche_id
    )), '[]'::jsonb), count(*)
    INTO v_mismatched, v_mismatch_count
    FROM public.services sv
    JOIN public.categories c ON c.id = sv.category_id
    WHERE sv.seller_id = p_seller_id AND c.niche_id IS DISTINCT FROM p_niche_id;
  ELSE
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', l.id, 'title', l.title, 'status', l.status,
      'category_id', c.id, 'category_name', c.name, 'category_niche_id', c.niche_id
    )), '[]'::jsonb), count(*)
    INTO v_mismatched, v_mismatch_count
    FROM public.listings l
    JOIN public.categories c ON c.id = l.category_id
    WHERE l.seller_id = p_seller_id AND c.niche_id IS DISTINCT FROM p_niche_id;
  END IF;

  PERFORM public.write_audit(
    'admin.seller.niche_change',
    'sellers',
    p_seller_id,
    jsonb_build_object(
      'seller_id', p_seller_id,
      'previous_niche_id', v_old_niche.id,
      'previous_niche_name', v_old_niche.name,
      'new_niche_id', v_new_niche.id,
      'new_niche_name', v_new_niche.name,
      'mismatched_items_count', v_mismatch_count,
      'reason', p_reason
    )
  );

  RETURN jsonb_build_object(
    'ok', true,
    'seller_id', p_seller_id,
    'previous_niche', jsonb_build_object('id', v_old_niche.id, 'name', v_old_niche.name),
    'new_niche', jsonb_build_object('id', v_new_niche.id, 'name', v_new_niche.name),
    'mismatched_items_count', v_mismatch_count,
    'mismatched_items', v_mismatched
  );
END;
$$;

-- Safe Single/Bulk Listing & Service Category/Subcategory Taxonomy Correction
CREATE OR REPLACE FUNCTION public.admin_update_listing_taxonomy(
  p_item_kind text,
  p_item_ids uuid[],
  p_category_id uuid,
  p_subcategory_id uuid DEFAULT NULL::uuid,
  p_reason text DEFAULT ''::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_cat RECORD;
  v_sub RECORD;
  v_updated_count int := 0;
  v_item RECORD;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  IF p_item_kind NOT IN ('product', 'service') THEN
    RAISE EXCEPTION 'INVALID_ITEM_KIND';
  END IF;

  IF coalesce(array_length(p_item_ids, 1), 0) = 0 THEN
    RAISE EXCEPTION 'ITEMS_REQUIRED';
  END IF;

  SELECT c.id, c.name, c.niche_id, n.mode, n.name AS niche_name
  INTO v_cat
  FROM public.categories c
  JOIN public.niches n ON n.id = c.niche_id
  WHERE c.id = p_category_id AND c.is_active = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_CATEGORY';
  END IF;

  IF v_cat.mode::text IS DISTINCT FROM p_item_kind THEN
    RAISE EXCEPTION 'CATEGORY_MODE_MISMATCH: category belongs to % mode, not %', v_cat.mode, p_item_kind;
  END IF;

  IF p_subcategory_id IS NOT NULL THEN
    SELECT sc.id, sc.name, sc.category_id
    INTO v_sub
    FROM public.subcategories sc
    WHERE sc.id = p_subcategory_id AND sc.is_active = true;

    IF NOT FOUND OR v_sub.category_id IS DISTINCT FROM p_category_id THEN
      RAISE EXCEPTION 'SUBCATEGORY_CATEGORY_MISMATCH: selected subcategory does not belong to selected category';
    END IF;
  END IF;

  PERFORM set_config('app.admin_taxonomy_repair', 'true', true);

  IF p_item_kind = 'product' THEN
    FOR v_item IN
      SELECT l.id, l.seller_id, l.category_id AS old_cat, l.subcategory_id AS old_sub, s.niche_id AS seller_niche_id
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id
      WHERE l.id = ANY(p_item_ids)
      FOR UPDATE OF l
    LOOP
      IF v_cat.niche_id IS DISTINCT FROM v_item.seller_niche_id THEN
        RAISE EXCEPTION 'CATEGORY_OUTSIDE_SELLER_NICHE: category (%) belongs to niche %, which does not match seller niche %', v_cat.name, v_cat.niche_name, v_item.seller_niche_id;
      END IF;

      UPDATE public.listings
      SET category_id = p_category_id,
          subcategory_id = p_subcategory_id
      WHERE id = v_item.id;

      PERFORM public.write_audit(
        'admin.listing.taxonomy_update',
        'listings',
        v_item.id,
        jsonb_build_object(
          'seller_id', v_item.seller_id,
          'previous_category_id', v_item.old_cat,
          'new_category_id', p_category_id,
          'previous_subcategory_id', v_item.old_sub,
          'new_subcategory_id', p_subcategory_id,
          'reason', p_reason
        )
      );
      v_updated_count := v_updated_count + 1;
    END LOOP;
  ELSE
    FOR v_item IN
      SELECT sv.id, sv.seller_id, sv.category_id AS old_cat, sv.subcategory_id AS old_sub, s.niche_id AS seller_niche_id
      FROM public.services sv
      JOIN public.sellers s ON s.id = sv.seller_id
      WHERE sv.id = ANY(p_item_ids)
      FOR UPDATE OF sv
    LOOP
      IF v_cat.niche_id IS DISTINCT FROM v_item.seller_niche_id THEN
        RAISE EXCEPTION 'CATEGORY_OUTSIDE_SELLER_NICHE: category (%) belongs to niche %, which does not match seller niche %', v_cat.name, v_cat.niche_name, v_item.seller_niche_id;
      END IF;

      UPDATE public.services
      SET category_id = p_category_id,
          subcategory_id = p_subcategory_id
      WHERE id = v_item.id;

      PERFORM public.write_audit(
        'admin.service.taxonomy_update',
        'services',
        v_item.id,
        jsonb_build_object(
          'seller_id', v_item.seller_id,
          'previous_category_id', v_item.old_cat,
          'new_category_id', p_category_id,
          'previous_subcategory_id', v_item.old_sub,
          'new_subcategory_id', p_subcategory_id,
          'reason', p_reason
        )
      );
      v_updated_count := v_updated_count + 1;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'updated_count', v_updated_count,
    'category_id', p_category_id,
    'category_name', v_cat.name,
    'subcategory_id', p_subcategory_id
  );
END;
$$;

-- Operational Oversight & Discovery Diagnostics RPC for Command Center
CREATE OR REPLACE FUNCTION public.admin_get_discovery_oversight(
  p_preview_country text DEFAULT NULL::text,
  p_preview_state text DEFAULT NULL::text,
  p_preview_city text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_prod_by_cat jsonb;
  v_svc_by_cat jsonb;
  v_sellers_by_loc jsonb;
  v_missing_loc_items jsonb;
  v_invalid_tax_items jsonb;
  v_refresh_stats jsonb;
  v_sub_health jsonb;
  v_suppression_stats jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'category_id', c.id, 'category_name', c.name, 'category_slug', c.slug, 'niche_name', n.name,
    'published_count', coalesce(pc.cnt, 0)
  ) ORDER BY coalesce(pc.cnt, 0) DESC, c.name), '[]'::jsonb)
  INTO v_prod_by_cat
  FROM public.categories c
  JOIN public.niches n ON n.id = c.niche_id
  LEFT JOIN (SELECT category_id, count(*) cnt FROM public.listings WHERE status = 'published' GROUP BY category_id) pc ON pc.category_id = c.id
  WHERE n.mode = 'product';

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'category_id', c.id, 'category_name', c.name, 'category_slug', c.slug, 'niche_name', n.name,
    'published_count', coalesce(sc.cnt, 0)
  ) ORDER BY coalesce(sc.cnt, 0) DESC, c.name), '[]'::jsonb)
  INTO v_svc_by_cat
  FROM public.categories c
  JOIN public.niches n ON n.id = c.niche_id
  LEFT JOIN (SELECT category_id, count(*) cnt FROM public.services WHERE status = 'published' GROUP BY category_id) sc ON sc.category_id = c.id
  WHERE n.mode = 'service';

  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_sellers_by_loc
  FROM (
    SELECT
      coalesce(st.country_code, s.country_code, 'UNKNOWN') AS country_code,
      coalesce(co.name, 'Unknown') AS country_name,
      coalesce(st.state, r.name, 'Unspecified') AS state_name,
      coalesce(st.city, ci.name, 'Unspecified') AS city_name,
      count(*) AS active_sellers,
      count(*) FILTER (WHERE s.mode = 'product') AS product_sellers,
      count(*) FILTER (WHERE s.mode = 'service') AS service_sellers
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    LEFT JOIN public.countries co ON co.code = coalesce(st.country_code, s.country_code)
    LEFT JOIN public.regions r ON r.id = s.region_id
    LEFT JOIN public.cities ci ON ci.id = s.city_id
    WHERE s.status = 'active'
    GROUP BY 1, 2, 3, 4
    ORDER BY active_sellers DESC, country_code, state_name
    LIMIT 60
  ) x;

  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_missing_loc_items
  FROM (
    SELECT
      'product'::text AS item_kind,
      l.id, l.title, l.slug, l.status,
      st.display_name AS seller_name,
      l.city, l.state, l.location_country,
      (l.latitude IS NOT NULL AND l.longitude IS NOT NULL) AS has_exact_coords,
      coalesce(l.location_country, st.country_code, s.country_code) IS NULL AS missing_country,
      coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) IS NULL AS missing_city
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    WHERE l.status = 'published'
      AND (
        coalesce(l.location_country, st.country_code, s.country_code) IS NULL
        OR coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) IS NULL
      )
    LIMIT 40
  ) x;

  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_invalid_tax_items
  FROM (
    SELECT
      'product'::text AS item_kind,
      l.id, l.title, l.slug, l.status,
      s.id AS seller_id,
      s.owner_id AS user_id,
      st.display_name AS seller_name,
      sn.name AS seller_niche,
      cn.name AS category_niche,
      c.name AS category_name,
      sub.name AS subcategory_name,
      (c.niche_id IS DISTINCT FROM s.niche_id) AS niche_mismatch,
      (l.subcategory_id IS NOT NULL AND sub.category_id IS DISTINCT FROM l.category_id) AS subcategory_mismatch,
      (cn.mode::text IS DISTINCT FROM s.mode::text) AS mode_mismatch
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.niches sn ON sn.id = s.niche_id
    JOIN public.categories c ON c.id = l.category_id
    JOIN public.niches cn ON cn.id = c.niche_id
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
    WHERE (c.niche_id IS DISTINCT FROM s.niche_id)
       OR (l.subcategory_id IS NOT NULL AND sub.category_id IS DISTINCT FROM l.category_id)
       OR (cn.mode IS DISTINCT FROM s.mode)
    UNION ALL
    SELECT
      'service'::text AS item_kind,
      sv.id, sv.title, sv.slug, sv.status,
      s.id AS seller_id,
      s.owner_id AS user_id,
      st.display_name AS seller_name,
      sn.name AS seller_niche,
      cn.name AS category_niche,
      c.name AS category_name,
      sub.name AS subcategory_name,
      (c.niche_id IS DISTINCT FROM s.niche_id) AS niche_mismatch,
      (sv.subcategory_id IS NOT NULL AND sub.category_id IS DISTINCT FROM sv.category_id) AS subcategory_mismatch,
      (cn.mode::text IS DISTINCT FROM s.mode::text) AS mode_mismatch
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.niches sn ON sn.id = s.niche_id
    JOIN public.categories c ON c.id = sv.category_id
    JOIN public.niches cn ON cn.id = c.niche_id
    LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
    WHERE (c.niche_id IS DISTINCT FROM s.niche_id)
       OR (sv.subcategory_id IS NOT NULL AND sub.category_id IS DISTINCT FROM sv.category_id)
       OR (cn.mode IS DISTINCT FROM s.mode)
    LIMIT 60
  ) x;

  SELECT jsonb_build_object(
    'due_now_count', (SELECT count(*) FROM public.listing_refresh_schedules WHERE refresh_status = 'active' AND next_refresh_at <= now()),
    'active_schedules', (SELECT count(*) FROM public.listing_refresh_schedules WHERE refresh_status = 'active'),
    'paused_schedules', (SELECT count(*) FROM public.listing_refresh_schedules WHERE refresh_status = 'paused'),
    'refreshes_last_24h', (SELECT count(*) FROM public.listing_refresh_events WHERE refreshed_at >= now() - interval '24 hours'),
    'custom_seller_overrides', (SELECT count(*) FROM public.sellers WHERE refresh_interval_override_hours IS NOT NULL)
  ) INTO v_refresh_stats;

  SELECT jsonb_build_object(
    'active_subscriptions', (SELECT count(*) FROM public.seller_subscriptions WHERE status = 'active' AND expires_at > now()),
    'cancel_at_period_end', (SELECT count(*) FROM public.seller_subscriptions WHERE status = 'active' AND cancel_at_period_end = true),
    'expired_subscriptions', (SELECT count(*) FROM public.seller_subscriptions WHERE status = 'expired' OR (status = 'active' AND expires_at <= now())),
    'cancelled_subscriptions', (SELECT count(*) FROM public.seller_subscriptions WHERE status = 'cancelled')
  ) INTO v_sub_health;

  SELECT jsonb_build_object(
    'suspended_sellers', (SELECT count(*) FROM public.sellers WHERE status = 'suspended'),
    'unpublished_or_draft_products', (SELECT count(*) FROM public.listings WHERE status <> 'published'),
    'rejected_products', (SELECT count(*) FROM public.listings WHERE status = 'rejected'),
    'suppressed_by_entitlement', (
      SELECT count(*) FROM public.listings l JOIN public.sellers s ON s.id = l.seller_id
      WHERE l.status = 'published' AND (s.status <> 'active' OR public.seller_entitlement(s.id, 'max_active_listings') <= 0)
    )
  ) INTO v_suppression_stats;

  RETURN jsonb_build_object(
    'generated_at', now(),
    'preview_location', jsonb_build_object(
      'country_code', nullif(upper(btrim(coalesce(p_preview_country, ''))), ''),
      'state', nullif(btrim(coalesce(p_preview_state, '')), ''),
      'city', nullif(btrim(coalesce(p_preview_city, '')), '')
    ),
    'products_by_category', v_prod_by_cat,
    'services_by_category', v_svc_by_cat,
    'active_sellers_by_location', v_sellers_by_loc,
    'missing_location_items', v_missing_loc_items,
    'invalid_taxonomy_items', v_invalid_tax_items,
    'refresh_monitoring', v_refresh_stats,
    'subscription_health', v_sub_health,
    'suppression_stats', v_suppression_stats
  );
END;
$$;


-- ============================================================================
-- 7. EXPLICIT EXECUTION PERMISSIONS
-- ============================================================================

REVOKE ALL ON FUNCTION public.normalize_state_key(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.normalize_state_key(text) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.compute_location_tier(text, text, text, numeric, numeric, text, text, text, text, numeric, numeric, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.compute_location_tier(text, text, text, numeric, numeric, text, text, text, text, numeric, numeric, text, text) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.search_locations_v2(text, text, uuid, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_locations_v2(text, text, uuid, integer) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.resolve_location_query_v2(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resolve_location_query_v2(text) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.get_discovery_feed_candidates_v2(text, text, text, text, text, text, text, text, text, numeric, numeric, integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_discovery_feed_candidates_v2(text, text, text, text, text, text, text, text, text, numeric, numeric, integer) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.search_products_v2(text, text, text, numeric, numeric, text, text, text, numeric, numeric, integer, integer, text, text, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_products_v2(text, text, text, numeric, numeric, text, text, text, numeric, numeric, integer, integer, text, text, text, boolean) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.search_services_v2(text, text, text, text, text, text, numeric, numeric, integer, integer, text, text, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_services_v2(text, text, text, text, text, text, numeric, numeric, integer, integer, text, text, text, boolean) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.search_providers_v2(text, text, text, text, numeric, numeric, integer, integer, text, text, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_providers_v2(text, text, text, text, numeric, numeric, integer, integer, text, text, text, boolean) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.search_showrooms_v2(text, text, text, text, numeric, numeric, integer, integer, text, text, text, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_showrooms_v2(text, text, text, text, numeric, numeric, integer, integer, text, text, text, boolean) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.search_location_feed_v2(text, numeric, numeric, numeric, numeric, text, integer, integer, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.search_location_feed_v2(text, numeric, numeric, numeric, numeric, text, integer, integer, text, text, text) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.expire_due_seller_subscriptions() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.get_seller_refresh_policy(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_seller_refresh_policy(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.request_my_listing_refresh(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_my_listing_refresh(text, uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_cancel_seller_subscription(uuid, uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cancel_seller_subscription(uuid, uuid, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_set_seller_refresh_policy(uuid, integer, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_seller_refresh_policy(uuid, integer, boolean, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_trigger_seller_refresh(uuid, text, uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_trigger_seller_refresh(uuid, text, uuid, boolean, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_list_accounts(text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_accounts(text, integer, integer) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_list_accounts_v2(text, text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_accounts_v2(text, text, integer, integer) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_get_account_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_account_detail(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_update_account_profile(uuid, text, text, text, text, text, boolean, text, uuid, uuid, text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_account_profile(uuid, text, text, text, text, text, boolean, text, uuid, uuid, text, text, text, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_set_seller_niche(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_seller_niche(uuid, uuid, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_update_listing_taxonomy(text, uuid[], uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_listing_taxonomy(text, uuid[], uuid, uuid, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_get_discovery_oversight(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_discovery_oversight(text, text, text) TO authenticated;
