-- Migration 0134: PPC Billing Completion, Hyper-Local Sub-City Geo Discovery & Admin Monitor
-- 1) Seeds Nigerian urban neighborhoods (Abuja/FCT, Lagos, Port Harcourt, Kano, Ibadan) in geo_localities + geo_aliases
-- 2) Adds spatial coordinate indexes and upgrades compute_location_tier / resolve_edge_location_v1 / resolve_canonical_location_v1 / feed & search distance ranking
-- 3) Fixes reconcile_seller_quota_states (ON true) & record_qualifying_promotion_click (listing_promotions precedence + coin_spending_frozen guard + coin_campaigns support)
-- 4) Completes get_coin_emergency_flags, admin_set_coin_emergency_flag, launch_coin_campaign, geo_list_localities, admin_get_ppc_overview, and updates admin_get_discovery_oversight

-- ============================================================================
-- 1. Spatial B-tree Indexes for Sub-City Coords & Localities
-- ============================================================================
CREATE INDEX IF NOT EXISTS idx_listings_geo_bounds
  ON public.listings USING btree (latitude, longitude)
  WHERE status = 'published'::public.listing_status
    AND quota_paused_at IS NULL
    AND latitude IS NOT NULL
    AND longitude IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_geo_localities_coords_active
  ON public.geo_localities USING btree (latitude, longitude)
  WHERE is_active = true
    AND latitude IS NOT NULL
    AND longitude IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_geo_localities_slug_active
  ON public.geo_localities USING btree (slug)
  WHERE is_active = true;

CREATE INDEX IF NOT EXISTS idx_geo_localities_geo_slug_active
  ON public.geo_localities USING btree (public.geo_slugify(name))
  WHERE is_active = true;

CREATE INDEX IF NOT EXISTS idx_geo_aliases_entity_norm
  ON public.geo_aliases USING btree (entity_type, alias_norm);

-- ============================================================================
-- 2. Seed Sub-City Neighborhoods / Market Districts into geo_localities & geo_aliases
-- ============================================================================
WITH seed_localities(city_slug, loc_name, loc_type, lat, lng, aliases_arr) AS (
  VALUES
    -- Abuja / Federal Capital Territory (FCT)
    ('dei-dei', 'Dei-Dei International Building Materials Market', 'market_hub', 9.1136, 7.2589, ARRAY['Dei Dei Market', 'Dei-Dei Market', 'Dede', 'Timber Shed Dei-Dei']),
    ('dei-dei', 'Zuba / Dei-Dei Axis', 'district', 9.1025, 7.2110, ARRAY['Zuba', 'Zuba Dei-Dei']),
    ('kubwa', 'Kubwa Phase 4', 'neighbourhood', 9.1538, 7.3220, ARRAY['Phase 4 Kubwa', 'Kubwa NYSC']),
    ('kubwa', 'Kubwa Arab Road', 'neighbourhood', 9.1605, 7.3160, ARRAY['Arab Road Kubwa', 'PW Kubwa']),
    ('kubwa', 'Dutse Alhaji / Kubwa', 'district', 9.1462, 7.3672, ARRAY['Dutse Alhaji', 'Dutse Baupma']),
    ('jabi', 'Jabi Lake & Commercial District', 'district', 9.0644, 7.4256, ARRAY['Jabi District', 'Jabi Lake']),
    ('jabi', 'Dakibiyu', 'neighbourhood', 9.0558, 7.4235, ARRAY['Daki Biyu', 'Daki-Biyu']),
    ('wuse', 'Wuse II', 'district', 9.0747, 7.4760, ARRAY['Wuse 2', 'Wuse Two', 'Aminu Kano Crescent']),
    ('wuse', 'Wuse Zone 4', 'neighbourhood', 9.0598, 7.4660, ARRAY['Zone 4 Wuse', 'Wuse Zone 5', 'Wuse Market']),
    ('wuse', 'Wuye', 'neighbourhood', 9.0510, 7.4445, ARRAY['Wuye District']),
    ('garki', 'Garki II', 'district', 9.0355, 7.4892, ARRAY['Garki 2', 'Garki Two']),
    ('garki', 'Garki Area 1', 'neighbourhood', 9.0319, 7.4828, ARRAY['Area 1 Garki', 'Area 2', 'Area 11']),
    ('abuja', 'Central Business District (CBD)', 'district', 9.0563, 7.4985, ARRAY['Abuja CBD', 'Central Area Abuja']),
    ('abuja', 'Life Camp', 'district', 9.0803, 7.3964, ARRAY['Lifecamp', 'Kado Life Camp']),
    ('abuja', 'Jahi', 'district', 9.0931, 7.4465, ARRAY['Jahi District', 'Jahi Abuja']),
    ('abuja', 'Kado', 'neighbourhood', 9.0738, 7.4221, ARRAY['Kado Estate', 'Kado Fish Market']),
    ('abuja', 'Mabushi', 'neighbourhood', 9.0772, 7.4508, ARRAY['Mabushi Ultra Modern Market', 'Kado Mabushi']),
    ('abuja', 'Katampe & Katampe Extension', 'district', 9.0996, 7.4694, ARRAY['Katampe', 'Katampe Extension']),
    ('abuja', 'Dawaki', 'neighbourhood', 9.1243, 7.3812, ARRAY['Dawaki News Engineering', 'Dawaki Abuja']),
    ('abuja', 'Mpape', 'neighbourhood', 9.1180, 7.4981, ARRAY['Mpape Abuja', 'Crushed Rock Mpape']),
    ('abuja', 'Apo Resettlement & Mechanic Village', 'district', 8.9977, 7.4785, ARRAY['Apo', 'Apo Mechanic Village', 'Apo Resettlement']),
    ('abuja', 'Gudu', 'neighbourhood', 9.0052, 7.4706, ARRAY['Gudu Market', 'Gudu District']),
    ('abuja', 'Durumi', 'neighbourhood', 9.0205, 7.4712, ARRAY['Durumi Area 1', 'Durumi Phase 2']),
    ('abuja', 'Kaura & Games Village', 'neighbourhood', 9.0040, 7.4520, ARRAY['Kaura', 'Games Village Abuja']),
    ('abuja', 'Galadimawa', 'neighbourhood', 9.0021, 7.4345, ARRAY['Galadimawa Roundabout', 'Galadimawa Abuja']),
    ('abuja', 'Guzape', 'district', 9.0185, 7.5150, ARRAY['Guzape District', 'Guzape Abuja']),
    ('maitama', 'Maitama District', 'district', 9.0882, 7.4934, ARRAY['Maitama Main', 'Maitama Extension']),
    ('utako', 'Utako Market & Commercial District', 'district', 9.0691, 7.4419, ARRAY['Utako Market', 'Utako Plaza']),
    ('gwarinpa', 'Gwarinpa Estate', 'district', 9.1099, 7.4042, ARRAY['Gwarimpa', '3rd Avenue Gwarinpa', '6th Avenue Gwarinpa']),
    ('lugbe', 'Lugbe Airport Road', 'district', 8.9868, 7.3624, ARRAY['Lugbe FHA', 'Trademore Lugbe']),
    ('lugbe', 'Karsana', 'neighbourhood', 9.1310, 7.3090, ARRAY['Karsana Abuja']),
    -- Lagos
    ('lekki', 'Lekki Phase 1', 'district', 6.4474, 3.4723, ARRAY['Lekki Ph 1', 'Admiralty Way']),
    ('lekki', 'Chevron / Ikota', 'neighbourhood', 6.4414, 3.5370, ARRAY['Chevron Drive', 'Ikota Shopping Complex']),
    ('lekki', 'Ikate Elegushi', 'neighbourhood', 6.4442, 3.4950, ARRAY['Ikate', 'Elegushi']),
    ('victoria-island', 'Oniru', 'neighbourhood', 6.4275, 3.4470, ARRAY['Oniru Estate', 'Oniru VI']),
    ('ikeja', 'Computer Village / Ikeja', 'market_hub', 6.5944, 3.3388, ARRAY['Computer Village', 'Otigba Ikeja']),
    ('ikeja', 'Allen Avenue & Opebi', 'district', 6.6018, 3.3515, ARRAY['Allen Avenue', 'Opebi']),
    ('ikeja', 'Oregun Industrial', 'neighbourhood', 6.6050, 3.3630, ARRAY['Oregun', 'Kudirat Abiola Way']),
    ('ikeja', 'Alausa', 'district', 6.6152, 3.3578, ARRAY['Alausa Ikeja']),
    ('ikeja', 'Magodo Phase 2', 'neighbourhood', 6.6190, 3.3802, ARRAY['Magodo', 'Shangisha']),
    ('lagos', 'Ilupeju', 'neighbourhood', 6.5535, 3.3600, ARRAY['Ilupeju Estate']),
    ('lagos', 'Ogudu GRA', 'neighbourhood', 6.5780, 3.3890, ARRAY['Ogudu']),
    ('lagos', 'Isolo', 'neighbourhood', 6.5280, 3.3220, ARRAY['Isolo Industrial', 'Okota']),
    ('alimosho', 'Ikotun & Igando', 'neighbourhood', 6.5443, 3.2638, ARRAY['Ikotun', 'Igando']),
    -- Port Harcourt / Rivers
    ('port-harcourt', 'New GRA', 'district', 4.8241, 7.0010, ARRAY['Port Harcourt GRA', 'GRA Phase 2']),
    ('port-harcourt', 'Trans Amadi Industrial', 'market_hub', 4.8050, 7.0390, ARRAY['Trans Amadi']),
    ('port-harcourt', 'D-Line', 'neighbourhood', 4.8000, 7.0015, ARRAY['D Line Port Harcourt']),
    ('obio-akpor', 'Rumuola & Rumuigbo', 'neighbourhood', 4.8325, 7.0055, ARRAY['Rumuola', 'Rumuigbo']),
    ('obio-akpor', 'Choba', 'neighbourhood', 4.8920, 6.9150, ARRAY['Choba UNIPORT']),
    -- Kano
    ('kano', 'Kantin Kwari Market', 'market_hub', 11.9960, 8.5140, ARRAY['Kantin Kwari']),
    ('kano', 'Bompai Industrial', 'district', 12.0080, 8.5490, ARRAY['Bompai']),
    ('kano', 'Gyadi-Gyadi', 'neighbourhood', 11.9690, 8.5320, ARRAY['Gyadi Gyadi']),
    ('kano', 'Hotoro', 'neighbourhood', 11.9920, 8.5790, ARRAY['Hotoro Kano']),
    -- Ibadan / Oyo
    ('ibadan', 'Bodija', 'district', 7.4342, 3.9142, ARRAY['Bodija Market', 'New Bodija']),
    ('ibadan', 'Ring Road / Challenge', 'district', 7.3595, 3.8678, ARRAY['Ring Road Ibadan', 'Challenge Ibadan']),
    ('ibadan', 'Akobo', 'neighbourhood', 7.4272, 3.9495, ARRAY['Akobo Ibadan']),
    ('ibadan', 'Dugbe Commercial', 'market_hub', 7.3910, 3.8750, ARRAY['Dugbe'])
),
resolved_cities AS (
  SELECT
    sl.*,
    c.id AS city_id,
    public.geo_slugify(sl.loc_name) AS loc_slug
  FROM seed_localities sl
  JOIN public.cities c ON c.slug = sl.city_slug AND c.is_active = true
  JOIN public.regions r ON r.id = c.region_id AND r.country_code = 'NG'
),
inserted_localities AS (
  INSERT INTO public.geo_localities (city_id, name, slug, locality_type, aliases, latitude, longitude, source_name, is_active)
  SELECT
    rc.city_id,
    rc.loc_name,
    rc.loc_slug,
    rc.loc_type,
    rc.aliases_arr,
    rc.lat,
    rc.lng,
    'zitro_curated_v1',
    true
  FROM resolved_cities rc
  WHERE NOT EXISTS (
    SELECT 1 FROM public.geo_localities gl
    WHERE gl.city_id = rc.city_id AND gl.slug = rc.loc_slug
  )
  RETURNING id, name, slug, aliases
)
INSERT INTO public.geo_aliases (entity_type, entity_id, country_code, alias_norm, raw_alias)
SELECT DISTINCT
  'locality'::text,
  gl.id::text,
  'NG',
  public.geo_slugify(alias_item),
  alias_item
FROM public.geo_localities gl
CROSS JOIN LATERAL unnest(array_append(gl.aliases, gl.name)) AS alias_item
WHERE gl.is_active = true
  AND btrim(alias_item) <> ''
  AND public.geo_slugify(alias_item) <> ''
  AND NOT EXISTS (
    SELECT 1 FROM public.geo_aliases ga
    WHERE ga.entity_type = 'locality'
      AND ga.entity_id = gl.id::text
      AND ga.alias_norm = public.geo_slugify(alias_item)
  );

-- ============================================================================
-- 3. Neighborhood Listing Helper + Spatial Edge & Canonical Resolvers
-- ============================================================================
CREATE OR REPLACE FUNCTION public.geo_list_localities(
  p_city_id uuid,
  p_query text DEFAULT NULL::text,
  p_limit integer DEFAULT 60
)
RETURNS TABLE(id uuid, city_id uuid, name text, slug text, locality_type text, latitude numeric, longitude numeric)
LANGUAGE sql
STABLE
SET search_path TO 'public'
AS $function$
  SELECT gl.id, gl.city_id, gl.name, gl.slug, gl.locality_type, gl.latitude, gl.longitude
  FROM public.geo_localities gl
  WHERE gl.city_id = p_city_id
    AND gl.is_active = true
    AND (
      nullif(btrim(p_query), '') IS NULL
      OR lower(gl.name) LIKE '%' || lower(btrim(p_query)) || '%'
      OR EXISTS (SELECT 1 FROM unnest(gl.aliases) a WHERE lower(a) LIKE '%' || lower(btrim(p_query)) || '%')
    )
  ORDER BY gl.name ASC
  LIMIT least(greatest(coalesce(p_limit, 60), 1), 150);
$function$;

GRANT EXECUTE ON FUNCTION public.geo_list_localities(uuid, text, integer) TO anon, authenticated, service_role;

-- Upgrade resolve_canonical_location_v1 to also check geo_aliases(entity_type='locality') AND prefer locality match when city not uniquely matched
CREATE OR REPLACE FUNCTION public.resolve_canonical_location_v1(
  p_country_slug text DEFAULT NULL::text,
  p_location_slug text DEFAULT NULL::text,
  p_query text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_entity_type text DEFAULT NULL::text
)
 RETURNS TABLE(entity_type text, entity_id text, country_code text, country_name text, country_slug text, region_id uuid, region_name text, region_slug text, city_id uuid, city_name text, city_slug text, metro_city_id uuid, metro_city_name text, metro_city_slug text, locality_id uuid, locality_name text, locality_slug text, display_label text, latitude double precision, longitude double precision, location_precision text, aliases text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_country_code text := NULL;
  v_country_name text := NULL;
  v_country_slug text := NULL;
  v_country_lat double precision := NULL;
  v_country_lng double precision := NULL;
  v_country_aliases text[] := ARRAY[]::text[];
  v_has_country boolean := false;
  v_norm_country text := NULLIF(public.geo_slugify(COALESCE(p_country_slug, '')), '');
  v_norm_loc text := NULLIF(public.geo_slugify(COALESCE(p_location_slug, p_query, '')), '');
  v_cc text := NULLIF(upper(trim(COALESCE(p_country_code, ''))), '');
  v_rec RECORD;
  v_found boolean := false;
BEGIN
  IF v_cc IS NOT NULL THEN
    SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
    INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
    FROM public.countries c WHERE c.code = v_cc AND c.is_active = true LIMIT 1;
    v_has_country := FOUND;
  ELSIF v_norm_country IS NOT NULL THEN
    SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
    INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
    FROM public.countries c
    WHERE c.is_active = true
      AND (c.slug = v_norm_country OR lower(c.code) = v_norm_country)
    LIMIT 1;
    v_has_country := FOUND;

    IF NOT v_has_country THEN
      SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
      INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
      FROM public.geo_aliases ga
      JOIN public.countries c ON c.code = ga.country_code AND c.is_active = true
      WHERE ga.entity_type = 'country' AND ga.alias_norm = v_norm_country
      LIMIT 1;
      v_has_country := FOUND;
    END IF;
  END IF;

  IF (v_cc IS NOT NULL OR v_norm_country IS NOT NULL) AND NOT v_has_country THEN
    RETURN;
  END IF;

  IF v_norm_loc IS NULL THEN
    IF v_has_country THEN
      RETURN QUERY SELECT
        'country'::text, v_country_code, v_country_code, v_country_name, v_country_slug,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        v_country_name, v_country_lat, v_country_lng,
        'approximate_country'::text, v_country_aliases;
    END IF;
    RETURN;
  END IF;

  -- Case B: City resolution
  IF p_entity_type IS NULL OR p_entity_type = 'city' THEN
    SELECT
      c.id AS cid, c.name AS cname, c.slug AS cslug, c.latitude AS clat, c.longitude AS clng, COALESCE(c.aliases, ARRAY[]::text[]) AS caliases,
      r.id AS rid, r.name AS rname, r.slug AS rslug,
      co.code AS cocode, co.name AS coname, co.slug AS coslug,
      mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug
    INTO v_rec
    FROM public.cities c
    JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    WHERE c.is_active = true
      AND c.slug = v_norm_loc
      AND (v_country_code IS NULL OR co.code = v_country_code)
    ORDER BY co.is_discovery_enabled DESC, c.is_major_hub DESC, COALESCE(c.population, 0) DESC, c.id ASC
    LIMIT 1;
    v_found := FOUND;

    IF NOT v_found THEN
      SELECT
        c.id AS cid, c.name AS cname, c.slug AS cslug, c.latitude AS clat, c.longitude AS clng, COALESCE(c.aliases, ARRAY[]::text[]) AS caliases,
        r.id AS rid, r.name AS rname, r.slug AS rslug,
        co.code AS cocode, co.name AS coname, co.slug AS coslug,
        mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug
      INTO v_rec
      FROM public.cities c
      JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
      WHERE c.is_active = true
        AND public.geo_slugify(c.name) = v_norm_loc
        AND (v_country_code IS NULL OR co.code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC, c.is_major_hub DESC, COALESCE(c.population, 0) DESC, c.id ASC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF NOT v_found THEN
      SELECT
        c.id AS cid, c.name AS cname, c.slug AS cslug, c.latitude AS clat, c.longitude AS clng, COALESCE(c.aliases, ARRAY[]::text[]) AS caliases,
        r.id AS rid, r.name AS rname, r.slug AS rslug,
        co.code AS cocode, co.name AS coname, co.slug AS coslug,
        mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug
      INTO v_rec
      FROM public.geo_aliases ga
      JOIN public.cities c ON c.id::text = ga.entity_id AND c.is_active = true
      JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
      WHERE ga.entity_type = 'city'
        AND ga.alias_norm = v_norm_loc
        AND (v_country_code IS NULL OR ga.country_code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC, c.is_major_hub DESC, COALESCE(c.population, 0) DESC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF v_found THEN
      RETURN QUERY SELECT
        'city'::text, v_rec.cid::text, v_rec.cocode::text, v_rec.coname::text, v_rec.coslug::text,
        v_rec.rid, v_rec.rname::text, v_rec.rslug::text,
        v_rec.cid, v_rec.cname::text, v_rec.cslug::text,
        v_rec.mcid, v_rec.mcname::text, v_rec.mcslug::text,
        NULL::uuid, NULL::text, NULL::text,
        CASE
          WHEN v_rec.mcname IS NOT NULL AND lower(v_rec.mcname) <> lower(v_rec.cname)
            THEN v_rec.cname || ', ' || v_rec.mcname
          ELSE v_rec.cname || ', ' || v_rec.coname
        END::text,
        v_rec.clat::double precision, v_rec.clng::double precision,
        'approximate_city'::text, v_rec.caliases;
      RETURN;
    END IF;
  END IF;

  -- Case C: Locality resolution (slug, name, and geo_aliases)
  IF p_entity_type IS NULL OR p_entity_type = 'locality' THEN
    SELECT
      gl.id AS lid, gl.name AS lname, gl.slug AS lslug, COALESCE(gl.latitude, c.latitude) AS llat, COALESCE(gl.longitude, c.longitude) AS llng, COALESCE(gl.aliases, ARRAY[]::text[]) AS laliases,
      c.id AS cid, c.name AS cname, c.slug AS cslug,
      mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug,
      r.id AS rid, r.name AS rname, r.slug AS rslug,
      co.code AS cocode, co.name AS coname, co.slug AS coslug
    INTO v_rec
    FROM public.geo_localities gl
    JOIN public.cities c ON c.id = gl.city_id AND c.is_active = true
    JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    WHERE gl.is_active = true
      AND gl.slug = v_norm_loc
      AND (v_country_code IS NULL OR co.code = v_country_code)
    ORDER BY co.is_discovery_enabled DESC
    LIMIT 1;
    v_found := FOUND;

    IF NOT v_found THEN
      SELECT
        gl.id AS lid, gl.name AS lname, gl.slug AS lslug, COALESCE(gl.latitude, c.latitude) AS llat, COALESCE(gl.longitude, c.longitude) AS llng, COALESCE(gl.aliases, ARRAY[]::text[]) AS laliases,
        c.id AS cid, c.name AS cname, c.slug AS cslug,
        mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug,
        r.id AS rid, r.name AS rname, r.slug AS rslug,
        co.code AS cocode, co.name AS coname, co.slug AS coslug
      INTO v_rec
      FROM public.geo_localities gl
      JOIN public.cities c ON c.id = gl.city_id AND c.is_active = true
      JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
      WHERE gl.is_active = true
        AND public.geo_slugify(gl.name) = v_norm_loc
        AND (v_country_code IS NULL OR co.code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF NOT v_found THEN
      SELECT
        gl.id AS lid, gl.name AS lname, gl.slug AS lslug, COALESCE(gl.latitude, c.latitude) AS llat, COALESCE(gl.longitude, c.longitude) AS llng, COALESCE(gl.aliases, ARRAY[]::text[]) AS laliases,
        c.id AS cid, c.name AS cname, c.slug AS cslug,
        mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug,
        r.id AS rid, r.name AS rname, r.slug AS rslug,
        co.code AS cocode, co.name AS coname, co.slug AS coslug
      INTO v_rec
      FROM public.geo_aliases ga
      JOIN public.geo_localities gl ON gl.id::text = ga.entity_id AND gl.is_active = true
      JOIN public.cities c ON c.id = gl.city_id AND c.is_active = true
      JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
      WHERE ga.entity_type = 'locality'
        AND ga.alias_norm = v_norm_loc
        AND (v_country_code IS NULL OR ga.country_code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF v_found THEN
      RETURN QUERY SELECT
        'locality'::text, v_rec.lid::text, v_rec.cocode::text, v_rec.coname::text, v_rec.coslug::text,
        v_rec.rid, v_rec.rname::text, v_rec.rslug::text,
        v_rec.cid, v_rec.cname::text, v_rec.cslug::text,
        v_rec.mcid, v_rec.mcname::text, v_rec.mcslug::text,
        v_rec.lid, v_rec.lname::text, v_rec.lslug::text,
        (v_rec.lname || ', ' || v_rec.cname)::text,
        v_rec.llat::double precision, v_rec.llng::double precision,
        'approximate_locality'::text, v_rec.laliases;
      RETURN;
    END IF;
  END IF;

  -- Case D: Region resolution
  IF p_entity_type IS NULL OR p_entity_type = 'region' THEN
    SELECT
      r.id AS rid, r.name AS rname, r.slug AS rslug, r.latitude AS rlat, r.longitude AS rlng, COALESCE(r.aliases, ARRAY[]::text[]) AS raliases,
      co.code AS cocode, co.name AS coname, co.slug AS coslug
    INTO v_rec
    FROM public.regions r
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    WHERE r.is_active = true
      AND r.slug = v_norm_loc
      AND (v_country_code IS NULL OR co.code = v_country_code)
    ORDER BY co.is_discovery_enabled DESC
    LIMIT 1;
    v_found := FOUND;

    IF NOT v_found THEN
      SELECT
        r.id AS rid, r.name AS rname, r.slug AS rslug, r.latitude AS rlat, r.longitude AS rlng, COALESCE(r.aliases, ARRAY[]::text[]) AS raliases,
        co.code AS cocode, co.name AS coname, co.slug AS coslug
      INTO v_rec
      FROM public.regions r
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      WHERE r.is_active = true
        AND public.geo_slugify(r.name) = v_norm_loc
        AND (v_country_code IS NULL OR co.code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF NOT v_found THEN
      SELECT
        r.id AS rid, r.name AS rname, r.slug AS rslug, r.latitude AS rlat, r.longitude AS rlng, COALESCE(r.aliases, ARRAY[]::text[]) AS raliases,
        co.code AS cocode, co.name AS coname, co.slug AS coslug
      INTO v_rec
      FROM public.geo_aliases ga
      JOIN public.regions r ON r.id::text = ga.entity_id AND r.is_active = true
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      WHERE ga.entity_type = 'region'
        AND ga.alias_norm = v_norm_loc
        AND (v_country_code IS NULL OR ga.country_code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF v_found THEN
      RETURN QUERY SELECT
        'region'::text, v_rec.rid::text, v_rec.cocode::text, v_rec.coname::text, v_rec.coslug::text,
        v_rec.rid, v_rec.rname::text, v_rec.rslug::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        (v_rec.rname || ', ' || v_rec.coname)::text,
        v_rec.rlat::double precision, v_rec.rlng::double precision,
        'approximate_region'::text, v_rec.raliases;
      RETURN;
    END IF;
  END IF;

  -- Case E: Standalone country match
  IF NOT v_has_country AND (p_entity_type IS NULL OR p_entity_type = 'country') THEN
    SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
    INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
    FROM public.countries c
    WHERE c.is_active = true
      AND (c.slug = v_norm_loc OR lower(c.code) = v_norm_loc)
    LIMIT 1;
    v_has_country := FOUND;

    IF NOT v_has_country THEN
      SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
      INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
      FROM public.geo_aliases ga
      JOIN public.countries c ON c.code = ga.country_code AND c.is_active = true
      WHERE ga.entity_type = 'country' AND ga.alias_norm = v_norm_loc
      LIMIT 1;
      v_has_country := FOUND;
    END IF;

    IF v_has_country THEN
      RETURN QUERY SELECT
        'country'::text, v_country_code, v_country_code, v_country_name, v_country_slug,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        v_country_name, v_country_lat, v_country_lng,
        'approximate_country'::text, v_country_aliases;
    END IF;
  END IF;
END;
$function$;

-- Upgrade resolve_edge_location_v1: When p_lat/p_lng are available, snap to nearest active locality (< 7km) or nearest sub-city (< 15km) FIRST!
CREATE OR REPLACE FUNCTION public.resolve_edge_location_v1(
  p_country_code text DEFAULT NULL::text,
  p_region_name text DEFAULT NULL::text,
  p_city_name text DEFAULT NULL::text,
  p_lat double precision DEFAULT NULL::double precision,
  p_lng double precision DEFAULT NULL::double precision
)
 RETURNS TABLE(entity_type text, entity_id text, country_code text, country_name text, country_slug text, region_id uuid, region_name text, region_slug text, city_id uuid, city_name text, city_slug text, metro_city_id uuid, metro_city_name text, metro_city_slug text, locality_id uuid, locality_name text, locality_slug text, display_label text, latitude double precision, longitude double precision, location_precision text, aliases text[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cc text := NULLIF(upper(trim(COALESCE(p_country_code, ''))), '');
  v_rec RECORD;
  v_loc_rec RECORD;
  v_dist_km double precision;
BEGIN
  -- 1. Hyper-local coordinate resolution FIRST: snap to nearest locality (<= 7km) when coordinates are present
  IF p_lat IS NOT NULL AND p_lng IS NOT NULL AND p_lat BETWEEN -90 AND 90 AND p_lng BETWEEN -180 AND 180 THEN
    SELECT
      gl.id AS lid, gl.name AS lname, gl.slug AS lslug, gl.latitude AS llat, gl.longitude AS llng, COALESCE(gl.aliases, ARRAY[]::text[]) AS laliases,
      c.id AS cid, c.name AS cname, c.slug AS cslug,
      mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug,
      r.id AS rid, r.name AS rname, r.slug AS rslug,
      co.code AS cocode, co.name AS coname, co.slug AS coslug,
      (6371.0 * 2.0 * asin(sqrt(least(1.0,
        power(sin(radians(gl.latitude::double precision - p_lat) / 2.0), 2) +
        cos(radians(p_lat)) * cos(radians(gl.latitude::double precision)) *
        power(sin(radians(gl.longitude::double precision - p_lng) / 2.0), 2)
      )))) AS dist_km
    INTO v_loc_rec
    FROM public.geo_localities gl
    JOIN public.cities c ON c.id = gl.city_id AND c.is_active = true
    JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    WHERE gl.is_active = true
      AND gl.latitude IS NOT NULL AND gl.longitude IS NOT NULL
      AND (v_cc IS NULL OR co.code = v_cc)
      AND gl.latitude BETWEEN (p_lat - 0.08) AND (p_lat + 0.08)
      AND gl.longitude BETWEEN (p_lng - 0.08) AND (p_lng + 0.08)
    ORDER BY ((gl.latitude::double precision - p_lat)^2 + (gl.longitude::double precision - p_lng)^2) ASC
    LIMIT 1;

    IF FOUND AND v_loc_rec.dist_km <= 7.0 THEN
      RETURN QUERY SELECT
        'locality'::text, v_loc_rec.lid::text, v_loc_rec.cocode::text, v_loc_rec.coname::text, v_loc_rec.coslug::text,
        v_loc_rec.rid, v_loc_rec.rname::text, v_loc_rec.rslug::text,
        v_loc_rec.cid, v_loc_rec.cname::text, v_loc_rec.cslug::text,
        v_loc_rec.mcid, v_loc_rec.mcname::text, v_loc_rec.mcslug::text,
        v_loc_rec.lid, v_loc_rec.lname::text, v_loc_rec.lslug::text,
        (v_loc_rec.lname || ', ' || v_loc_rec.cname)::text,
        v_loc_rec.llat::double precision,
        v_loc_rec.llng::double precision,
        'approximate_ip'::text,
        v_loc_rec.laliases;
      RETURN;
    END IF;

    -- 2. Next check nearest sub-city/city within ~15km before trusting a broad metro cf-ipcity string (e.g., "Abuja" -> Kubwa/Jabi/Wuse/Garki/Dei-Dei)
    SELECT
      c.id AS cid, c.name AS cname, c.slug AS cslug, c.latitude AS clat, c.longitude AS clng, COALESCE(c.aliases, ARRAY[]::text[]) AS caliases,
      r.id AS rid, r.name AS rname, r.slug AS rslug,
      co.code AS cocode, co.name AS coname, co.slug AS coslug,
      mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug,
      (6371.0 * 2.0 * asin(sqrt(least(1.0,
        power(sin(radians(c.latitude::double precision - p_lat) / 2.0), 2) +
        cos(radians(p_lat)) * cos(radians(c.latitude::double precision)) *
        power(sin(radians(c.longitude::double precision - p_lng) / 2.0), 2)
      )))) AS dist_km
    INTO v_rec
    FROM public.cities c
    JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    WHERE c.is_active = true
      AND c.latitude IS NOT NULL AND c.longitude IS NOT NULL
      AND (v_cc IS NULL OR co.code = v_cc)
      AND c.latitude BETWEEN (p_lat - 0.16) AND (p_lat + 0.16)
      AND c.longitude BETWEEN (p_lng - 0.16) AND (p_lng + 0.16)
    ORDER BY ((c.latitude::double precision - p_lat)^2 + (c.longitude::double precision - p_lng)^2) ASC
    LIMIT 1;

    IF FOUND AND v_rec.dist_km <= 15.0 THEN
      RETURN QUERY SELECT
        'city'::text,
        v_rec.cid::text, v_rec.cocode::text, v_rec.coname::text, v_rec.coslug::text,
        v_rec.rid, v_rec.rname::text, v_rec.rslug::text,
        v_rec.cid, v_rec.cname::text, v_rec.cslug::text,
        v_rec.mcid, v_rec.mcname::text, v_rec.mcslug::text,
        NULL::uuid, NULL::text, NULL::text,
        CASE
          WHEN v_rec.mcname IS NOT NULL AND lower(v_rec.mcname) <> lower(v_rec.cname)
            THEN v_rec.cname || ', ' || v_rec.mcname
          ELSE v_rec.cname || ', ' || v_rec.coname
        END::text,
        v_rec.clat::double precision,
        v_rec.clng::double precision,
        'approximate_ip'::text,
        v_rec.caliases;
      RETURN;
    END IF;
  END IF;

  -- 3. Text city match fallback
  IF v_cc IS NOT NULL AND NULLIF(trim(COALESCE(p_city_name, '')), '') IS NOT NULL THEN
    RETURN QUERY
    SELECT * FROM public.resolve_canonical_location_v1(NULL, NULL, p_city_name, v_cc, NULL)
    LIMIT 1;
    IF FOUND THEN RETURN; END IF;
  END IF;

  -- 4. Wider coordinate city match (<= 85km)
  IF p_lat IS NOT NULL AND p_lng IS NOT NULL AND p_lat BETWEEN -90 AND 90 AND p_lng BETWEEN -180 AND 180 THEN
    SELECT
      c.id AS cid, c.name AS cname, c.slug AS cslug, c.latitude AS clat, c.longitude AS clng, COALESCE(c.aliases, ARRAY[]::text[]) AS caliases,
      r.id AS rid, r.name AS rname, r.slug AS rslug,
      co.code AS cocode, co.name AS coname, co.slug AS coslug,
      mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug
    INTO v_rec
    FROM public.cities c
    JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    WHERE c.is_active = true
      AND c.latitude IS NOT NULL AND c.longitude IS NOT NULL
      AND (v_cc IS NULL OR co.code = v_cc)
      AND c.latitude BETWEEN (p_lat - 0.8) AND (p_lat + 0.8)
      AND c.longitude BETWEEN (p_lng - 0.8) AND (p_lng + 0.8)
    ORDER BY
      ((c.latitude::double precision - p_lat)^2 + (c.longitude::double precision - p_lng)^2) ASC,
      c.is_major_hub DESC
    LIMIT 1;

    IF FOUND THEN
      RETURN QUERY SELECT
        'city'::text,
        v_rec.cid::text, v_rec.cocode::text, v_rec.coname::text, v_rec.coslug::text,
        v_rec.rid, v_rec.rname::text, v_rec.rslug::text,
        v_rec.cid, v_rec.cname::text, v_rec.cslug::text,
        v_rec.mcid, v_rec.mcname::text, v_rec.mcslug::text,
        NULL::uuid, NULL::text, NULL::text,
        CASE
          WHEN v_rec.mcname IS NOT NULL AND lower(v_rec.mcname) <> lower(v_rec.cname)
            THEN v_rec.cname || ', ' || v_rec.mcname
          ELSE v_rec.cname || ', ' || v_rec.coname
        END::text,
        v_rec.clat::double precision,
        v_rec.clng::double precision,
        'approximate_ip'::text,
        v_rec.caliases;
      RETURN;
    END IF;
  END IF;

  IF v_cc IS NOT NULL AND NULLIF(trim(COALESCE(p_region_name, '')), '') IS NOT NULL THEN
    RETURN QUERY
    SELECT * FROM public.resolve_canonical_location_v1(NULL, NULL, p_region_name, v_cc, 'region')
    LIMIT 1;
    IF FOUND THEN RETURN; END IF;
  END IF;

  IF v_cc IS NOT NULL THEN
    RETURN QUERY
    SELECT * FROM public.resolve_canonical_location_v1(NULL, NULL, NULL, v_cc, 'country')
    LIMIT 1;
  END IF;
END;
$function$;

-- ============================================================================
-- 4. Continuous Intra-Metro Proximity Ranking (compute_location_tier + Feed + Search)
-- ============================================================================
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
AS $function$
DECLARE
  v_dist numeric;
  v_norm_target_state text := public.normalize_state_key(p_target_state);
  v_norm_item_state text := public.normalize_state_key(p_item_state);
BEGIN
  IF coalesce(p_item_precision, 'unspecified') = 'unspecified'
     OR (coalesce(btrim(p_item_country), '') = '' AND coalesce(btrim(p_item_city), '') = '' AND p_item_lat IS NULL) THEN
    RETURN 6;
  END IF;

  -- Tier 1: Exact matching neighborhood/city OR <= 5 km
  IF (coalesce(btrim(p_target_city), '') <> '' AND lower(btrim(coalesce(p_item_city, ''))) = lower(btrim(p_target_city))) THEN
    RETURN 1;
  END IF;

  IF p_target_lat IS NOT NULL AND p_target_lng IS NOT NULL AND p_item_lat IS NOT NULL AND p_item_lng IS NOT NULL THEN
    v_dist := 6371.0 * 2.0 * asin(sqrt(least(1.0,
      power(sin(radians(p_item_lat - p_target_lat) / 2.0), 2) +
      cos(radians(p_target_lat)) * cos(radians(p_item_lat)) *
      power(sin(radians(p_item_lng - p_target_lng) / 2.0), 2)
    )));
    IF v_dist <= 5.0 THEN
      RETURN 1;
    ELSIF v_dist <= 25.0 THEN
      RETURN 2; -- Distinct metro district (e.g. Kubwa <-> Dei-Dei <-> Wuse <-> Garki)
    ELSIF v_dist <= 85.0 THEN
      RETURN 3;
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

  -- Tier 5: Same continent
  IF coalesce(btrim(p_target_continent), '') <> '' AND lower(coalesce(p_item_continent, '')) = lower(btrim(p_target_continent)) THEN
    RETURN 5;
  END IF;

  RETURN 6;
END;
$function$;

-- Update get_discovery_feed_candidates_v2 with fine distance bands inside Tier 1/2 so closer sellers rank first inside the same metro/region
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
 RETURNS TABLE(entity_type text, id uuid, slug text, title text, description text, amount numeric, currency_code text, price_unit text, is_starting_price boolean, city text, state text, location_country text, category_id uuid, category_name text, category_slug text, subcategory_id uuid, subcategory_name text, subcategory_slug text, seller_id uuid, seller_name text, seller_slug text, seller_verified boolean, seller_avatar_path text, seller_plan_name text, seller_plan_icon_key text, primary_path text, quality_score integer, published_at timestamp with time zone, last_discovery_refresh_at timestamp with time zone, distance_km numeric, location_precision text, location_tier integer, is_explicit_match boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_target_city text := nullif(btrim(coalesce(nullif(btrim(p_city), ''), p_viewer_city, '')), '');
  v_target_city_lower text := lower(coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''), ''));
  v_target_city_slug text := nullif(public.geo_slugify(coalesce(nullif(btrim(p_city), ''), p_viewer_city, '')), '');
  v_seed_city_ids uuid[];
  v_target_city_ids uuid[];
  v_explicit_city text := nullif(btrim(coalesce(p_city, '')), '');
  v_explicit_city_slug text := nullif(public.geo_slugify(coalesce(p_city, '')), '');
  v_seed_explicit_ids uuid[];
  v_explicit_city_ids uuid[];
  v_target_state text := nullif(btrim(coalesce(nullif(btrim(p_state), ''), p_viewer_state, '')), '');
  v_target_state_norm text := public.normalize_state_key(coalesce(nullif(btrim(p_state), ''), p_viewer_state, ''));
  v_explicit_state_norm text := public.normalize_state_key(p_state);
  v_target_country text := nullif(upper(btrim(coalesce(nullif(btrim(p_country_code), ''), p_viewer_country_code, ''))), '');
  v_explicit_country text := nullif(upper(btrim(coalesce(p_country_code, ''))), '');
  v_target_continent text;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_safe_limit integer := least(greatest(coalesce(p_limit, 1500), 1), 3000);
BEGIN
  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country LIMIT 1;
  END IF;

  IF v_target_city_slug IS NOT NULL THEN
    SELECT coalesce(array_agg(DISTINCT cid), ARRAY[]::uuid[])
    INTO v_seed_city_ids
    FROM (
      SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND c.slug = v_target_city_slug
      UNION
      SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND public.geo_slugify(c.name) = v_target_city_slug
      UNION
      SELECT gl.city_id AS cid FROM public.geo_localities gl WHERE gl.is_active = true AND (gl.slug = v_target_city_slug OR public.geo_slugify(gl.name) = v_target_city_slug)
      UNION
      SELECT ga.entity_id::uuid AS cid FROM public.geo_aliases ga
      WHERE ga.entity_type = 'city' AND ga.alias_norm = v_target_city_slug AND ga.entity_id ~ '^[0-9a-f-]{36}$'
    ) seeds;

    IF cardinality(v_seed_city_ids) > 0 THEN
      SELECT coalesce(array_agg(DISTINCT cid), ARRAY[]::uuid[])
      INTO v_target_city_ids
      FROM (
        SELECT unnest(v_seed_city_ids) AS cid
        UNION
        SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND c.metro_city_id = ANY(v_seed_city_ids)
      ) expanded;
    ELSE
      v_target_city_ids := ARRAY[]::uuid[];
    END IF;
  ELSE
    v_target_city_ids := ARRAY[]::uuid[];
  END IF;

  IF v_explicit_city_slug IS NOT NULL THEN
    IF v_explicit_city_slug = v_target_city_slug THEN
      v_explicit_city_ids := v_target_city_ids;
    ELSE
      SELECT coalesce(array_agg(DISTINCT cid), ARRAY[]::uuid[])
      INTO v_seed_explicit_ids
      FROM (
        SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND c.slug = v_explicit_city_slug
        UNION
        SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND public.geo_slugify(c.name) = v_explicit_city_slug
        UNION
        SELECT gl.city_id AS cid FROM public.geo_localities gl WHERE gl.is_active = true AND (gl.slug = v_explicit_city_slug OR public.geo_slugify(gl.name) = v_explicit_city_slug)
        UNION
        SELECT ga.entity_id::uuid AS cid FROM public.geo_aliases ga
        WHERE ga.entity_type = 'city' AND ga.alias_norm = v_explicit_city_slug AND ga.entity_id ~ '^[0-9a-f-]{36}$'
      ) seeds;

      IF cardinality(v_seed_explicit_ids) > 0 THEN
        SELECT coalesce(array_agg(DISTINCT cid), ARRAY[]::uuid[])
        INTO v_explicit_city_ids
        FROM (
          SELECT unnest(v_seed_explicit_ids) AS cid
          UNION
          SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND c.metro_city_id = ANY(v_seed_explicit_ids)
        ) expanded;
      ELSE
        v_explicit_city_ids := ARRAY[]::uuid[];
      END IF;
    END IF;
  ELSE
    v_explicit_city_ids := ARRAY[]::uuid[];
  END IF;

  IF lower(coalesce(p_mode, 'product')) = 'service' THEN
    RETURN QUERY
    WITH svc_base AS (
      SELECT
        sv.id, sv.slug, sv.title, sv.description, sv.amount,
        coalesce(sv.currency_code, 'NGN') AS currency_code, sv.price_unit, true AS is_starting_price,
        coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), ''), item_city.name, st_city.name) AS eff_city,
        coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        sv.category_id, c.name AS category_name, c.slug AS category_slug,
        sv.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        st.avatar_media_id,
        coalesce(sv.quality_score, 6)::int AS quality_score,
        sv.published_at, sv.last_discovery_refresh_at,
        coalesce(sv.latitude, item_loc.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(sv.longitude, item_loc.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL AND coalesce(sv.location_precision, 'approximate_city') = 'exact_entity' THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL AND coalesce(st.location_precision, 'approximate_city') = 'exact_storefront' THEN 'exact_storefront'
          WHEN item_loc.latitude IS NOT NULL THEN 'approximate_locality'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent,
        least(2.5000, greatest(0.4500, coalesce(sv.visibility_multiplier, 0.4500))) AS vis_mult,
        sv.is_promoted
      FROM public.services sv
      JOIN public.sellers s ON s.id = sv.seller_id AND s.status = 'active'
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = sv.category_id
      LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
      LEFT JOIN public.geo_localities item_loc ON item_loc.id = sv.locality_id
      LEFT JOIN public.cities item_city ON item_city.id = sv.city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE sv.status = 'published'
        AND sv.quota_paused_at IS NULL
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    svc_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE
          WHEN b.loc_precision = 'unspecified' OR (b.eff_country IS NULL AND b.eff_city IS NULL AND b.eff_lat IS NULL) THEN 6
          WHEN (
            p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND
            (6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))) <= 5.0
          ) OR (v_target_city_lower <> '' AND lower(btrim(coalesce(b.eff_city, ''))) = v_target_city_lower) THEN 1
          WHEN (
            p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND
            (6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))) <= 25.0
          ) OR (v_target_city_slug IS NOT NULL AND b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_target_city_ids)) THEN 2
          WHEN (
            p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND
            (6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))) <= 85.0
          ) OR (v_target_state_norm <> '' AND b.eff_state IS NOT NULL AND (v_target_country IS NULL OR b.eff_country = v_target_country) AND public.normalize_state_key(b.eff_state) = v_target_state_norm) THEN 3
          WHEN v_target_country IS NOT NULL AND b.eff_country = v_target_country THEN 4
          WHEN v_target_continent IS NOT NULL AND lower(coalesce(b.item_continent, '')) = lower(v_target_continent) THEN 5
          ELSE 6
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (v_explicit_country IS NULL OR coalesce(b.eff_country, '') = v_explicit_country)
          AND (v_explicit_state_norm = '' OR public.normalize_state_key(b.eff_state) = v_explicit_state_norm)
          AND (v_explicit_city_slug IS NULL OR (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_explicit_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = lower(v_explicit_city))
          ))
        )) AS exp_match
      FROM svc_base b
    ),
    bounded AS (
      SELECT
        r.*,
        CASE
          WHEN r.calc_distance_km IS NULL THEN 5
          WHEN r.calc_distance_km <= 3.0 THEN 1
          WHEN r.calc_distance_km <= 8.0 THEN 2
          WHEN r.calc_distance_km <= 18.0 THEN 3
          WHEN r.calc_distance_km <= 40.0 THEN 4
          ELSE 5
        END AS dist_band
      FROM svc_ranked r
      ORDER BY r.exp_match DESC, r.calc_tier ASC, dist_band ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
      LIMIT v_safe_limit
    ),
    active_promo_marks AS (
      SELECT DISTINCT ON (sap.seller_id)
        sap.seller_id,
        sap.tier_label AS plan_name,
        coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key
      FROM public.seller_account_promotions sap
      JOIN public.wallets w ON w.user_id = sap.user_id
      WHERE sap.seller_id IN (SELECT DISTINCT b.seller_id FROM bounded b)
        AND sap.status = 'active'
        AND w.status = 'active'
        AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
        AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
      ORDER BY sap.seller_id, sap.updated_at DESC
    )
    SELECT
      'service'::text, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit, r.is_starting_price,
      r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug,
      r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified,
      st_avatar.storage_path,
      apm.plan_name,
      apm.icon_key,
      pm.primary_path,
      r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM bounded r
    LEFT JOIN public.media_assets st_avatar ON st_avatar.id = r.avatar_media_id
    LEFT JOIN active_promo_marks apm ON apm.seller_id = r.seller_id
    LEFT JOIN LATERAL (
      SELECT ma.storage_path AS primary_path
      FROM public.service_media sm
      JOIN public.media_assets ma ON ma.id = sm.media_id
      WHERE sm.service_id = r.id
      ORDER BY sm.position ASC
      LIMIT 1
    ) pm ON true
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.dist_band ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id;
  ELSE
    RETURN QUERY
    WITH prod_base AS (
      SELECT
        l.id, l.slug, l.title, l.amount,
        coalesce(l.currency_code, 'NGN') AS currency_code, l.price_unit, l.is_starting_price,
        coalesce(l.location_city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(l.city), ''), item_city.name, nullif(btrim(st.city), ''), st_city.name) AS eff_city,
        coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        l.category_id, c.name AS category_name, c.slug AS category_slug,
        l.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        st.avatar_media_id,
        l.quality_score, l.published_at, l.last_discovery_refresh_at,
        coalesce(l.latitude, item_loc.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(l.longitude, item_loc.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL AND coalesce(l.location_precision, 'approximate_city') = 'exact_entity' THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL AND coalesce(st.location_precision, 'approximate_city') = 'exact_storefront' THEN 'exact_storefront'
          WHEN item_loc.latitude IS NOT NULL THEN 'approximate_locality'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent,
        least(2.5000, greatest(0.4500, coalesce(l.visibility_multiplier, 0.4500))) AS vis_mult,
        l.is_promoted
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      LEFT JOIN public.geo_localities item_loc ON item_loc.id = l.location_locality_id
      LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    prod_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE
          WHEN b.loc_precision = 'unspecified' OR (b.eff_country IS NULL AND b.eff_city IS NULL AND b.eff_lat IS NULL) THEN 6
          WHEN (
            p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND
            (6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))) <= 5.0
          ) OR (v_target_city_lower <> '' AND lower(btrim(coalesce(b.eff_city, ''))) = v_target_city_lower) THEN 1
          WHEN (
            p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND
            (6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))) <= 25.0
          ) OR (v_target_city_slug IS NOT NULL AND b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_target_city_ids)) THEN 2
          WHEN (
            p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND
            (6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))) <= 85.0
          ) OR (v_target_state_norm <> '' AND b.eff_state IS NOT NULL AND (v_target_country IS NULL OR b.eff_country = v_target_country) AND public.normalize_state_key(b.eff_state) = v_target_state_norm) THEN 3
          WHEN v_target_country IS NOT NULL AND b.eff_country = v_target_country THEN 4
          WHEN v_target_continent IS NOT NULL AND lower(coalesce(b.item_continent, '')) = lower(v_target_continent) THEN 5
          ELSE 6
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (v_explicit_country IS NULL OR coalesce(b.eff_country, '') = v_explicit_country)
          AND (v_explicit_state_norm = '' OR public.normalize_state_key(b.eff_state) = v_explicit_state_norm)
          AND (v_explicit_city_slug IS NULL OR (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_explicit_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = lower(v_explicit_city))
          ))
        )) AS exp_match
      FROM prod_base b
    ),
    bounded AS (
      SELECT
        r.*,
        CASE
          WHEN r.calc_distance_km IS NULL THEN 5
          WHEN r.calc_distance_km <= 3.0 THEN 1
          WHEN r.calc_distance_km <= 8.0 THEN 2
          WHEN r.calc_distance_km <= 18.0 THEN 3
          WHEN r.calc_distance_km <= 40.0 THEN 4
          ELSE 5
        END AS dist_band
      FROM prod_ranked r
      ORDER BY r.exp_match DESC, r.calc_tier ASC, dist_band ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
      LIMIT v_safe_limit
    ),
    active_promo_marks AS (
      SELECT DISTINCT ON (sap.seller_id)
        sap.seller_id,
        sap.tier_label AS plan_name,
        coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key
      FROM public.seller_account_promotions sap
      JOIN public.wallets w ON w.user_id = sap.user_id
      WHERE sap.seller_id IN (SELECT DISTINCT b.seller_id FROM bounded b)
        AND sap.status = 'active'
        AND w.status = 'active'
        AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
        AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
      ORDER BY sap.seller_id, sap.updated_at DESC
    )
    SELECT
      'product'::text, r.id, r.slug, r.title, NULL::text AS description, r.amount, r.currency_code, r.price_unit, r.is_starting_price,
      r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug,
      r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified,
      st_avatar.storage_path,
      apm.plan_name,
      apm.icon_key,
      pm.primary_path,
      r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM bounded r
    LEFT JOIN public.media_assets st_avatar ON st_avatar.id = r.avatar_media_id
    LEFT JOIN active_promo_marks apm ON apm.seller_id = r.seller_id
    LEFT JOIN LATERAL (
      SELECT ma.storage_path AS primary_path
      FROM public.listing_media lm
      JOIN public.media_assets ma ON ma.id = lm.media_id
      WHERE lm.listing_id = r.id
      ORDER BY (lm.role = 'primary') DESC, lm.position ASC
      LIMIT 1
    ) pm ON true
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.dist_band ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id;
  END IF;
END;
$function$;

-- Strengthen intra-region proximity in search_products_v2 & search_services_v2: steeper distance weight (14.0 / (1 + km/4)) & locality coords fallback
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
 RETURNS TABLE(id uuid, slug text, title text, amount numeric, currency_code text, price_unit text, is_starting_price boolean, city text, state text, location_country text, category_name text, category_slug text, subcategory_name text, subcategory_slug text, seller_name text, seller_slug text, seller_verified boolean, primary_path text, score real, match_reason text, distance_km numeric, location_precision text, total_count bigint, location_tier integer, is_expanded_scope boolean)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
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
  v_exclude_free boolean := true;
  v_strict_hits int := 0;
  v_use_trgm_fallback boolean := false;
BEGIN
  SELECT coalesce((value->>'exclude_free_from_search')::boolean, true)
  INTO v_exclude_free
  FROM public.app_settings WHERE key = 'discovery_visibility_weights';

  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country;
  END IF;

  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '[[:space:]]+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi'));
    cleaned_q := btrim(regexp_replace(cleaned_q, '[[:space:]]+', ' ', 'g'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;

    dims_q := public.extract_normalized_dimensions(cleaned_q);
    expanded_tsq := public.expand_search_query_tsquery(cleaned_q);

    BEGIN
      SELECT to_tsquery('english', string_agg(quote_literal(clean_w) || ':*', ' & '))
      INTO strict_tsq
      FROM (
        SELECT regexp_replace(w, '[^a-z0-9]', '', 'g') AS clean_w
        FROM unnest(regexp_split_to_array(cleaned_q, '[[:space:]]+')) AS w
      ) t
      WHERE char_length(clean_w) >= 2;
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := NULL;
    END;

    SELECT array_agg(clean_w) INTO tok_arr
    FROM (
      SELECT regexp_replace(w, '[^a-z0-9]', '', 'g') AS clean_w
      FROM unnest(regexp_split_to_array(cleaned_q, '[[:space:]]+')) AS w
    ) t
    WHERE char_length(clean_w) >= 2;
    tok_count := coalesce(array_length(tok_arr, 1), 0);

    SELECT count(*)::int INTO v_strict_hits
    FROM (
      SELECT 1
      FROM public.listings l
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
        AND (
          (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
          OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
        )
      LIMIT 3
    ) probe;
    v_use_trgm_fallback := (v_strict_hits = 0);
  END IF;

  RETURN QUERY
  WITH base AS (
    SELECT
      l.id, l.slug, l.title, l.amount,
      coalesce(l.currency_code, 'NGN') AS currency_code,
      l.price_unit, l.is_starting_price,
      coalesce(nullif(btrim(l.city), ''), item_city.name, nullif(btrim(st.city), ''), st_city.name) AS eff_city,
      coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
      coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
      c.name AS category_name, c.slug AS category_slug,
      sub.name AS subcategory_name, sub.slug AS subcategory_slug,
      st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
      l.quality_score,
      coalesce(l.last_discovery_refresh_at, l.published_at, l.created_at) AS effective_refresh_at,
      l.published_at,
      coalesce(l.latitude, item_loc.latitude, item_city.latitude, st.latitude, st_city.latitude) AS effective_lat,
      coalesce(l.longitude, item_loc.longitude, item_city.longitude, st.longitude, st_city.longitude) AS effective_lng,
      CASE
        WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN item_loc.latitude IS NOT NULL THEN 'approximate_locality'
        WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      l.search_tsv,
      l.is_promoted,
      least(2.5000, greatest(0.4500, coalesce(l.visibility_multiplier, 0.4500))) AS visibility_multiplier,
      lower(concat_ws(' ', l.title, c.name, coalesce(sub.name, ''), coalesce(cf.name, ''))) AS core_text,
      CASE
        WHEN tok_count > 0 THEN (
          SELECT count(*)::real / tok_count::real
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN lower(concat_ws(' ', l.title, c.name, coalesce(sub.name, ''), coalesce(cf.name, '')))) > 0
        )
        ELSE 1.0
      END AS core_token_coverage,
      CASE
        WHEN tok_count > 0 THEN (
          SELECT count(*)::real / tok_count::real
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN l.search_text) > 0
        )
        ELSE 1.0
      END AS token_coverage,
      CASE
        WHEN nq IS NULL THEN 0.0
        WHEN v_use_trgm_fallback THEN greatest(extensions.word_similarity(cleaned_q, lower(l.title)), extensions.word_similarity(cleaned_q, l.search_text) * 0.8)
        ELSE extensions.word_similarity(cleaned_q, lower(l.title))
      END AS trgm_sim,
      (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0) AS dim_matched
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
    LEFT JOIN public.catalogue_families cf ON cf.id = l.catalogue_family_id
    LEFT JOIN public.geo_localities item_loc ON item_loc.id = l.location_locality_id
    LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
    LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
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
        OR position(cleaned_q IN lower(l.title)) > 0
        OR (v_use_trgm_fallback AND (
          lower(l.title) % cleaned_q
          OR cleaned_q <% l.search_text
          OR EXISTS (
            SELECT 1 FROM unnest(tok_arr) AS tk
            WHERE char_length(tk) >= 4 AND tk <% l.search_text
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
       OR b.dim_matched
       OR (strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.core_token_coverage >= (CASE WHEN tok_count <= 2 THEN 0.99 ELSE 0.65 END)
       OR b.trgm_sim >= 0.52
  ),
  has_exact AS (
    SELECT EXISTS(SELECT 1 FROM with_loc w WHERE w.explicit_loc_ok) AS any_exact
  ),
  scored AS (
    SELECT
      w.*,
      (NOT w.explicit_loc_ok) AS expanded_flag,
      CASE
        WHEN nq IS NULL THEN 2
        WHEN lower(w.title) = nq
          OR lower(w.title) = cleaned_q
          OR position(cleaned_q IN lower(w.title)) > 0
          OR w.dim_matched
          OR w.core_token_coverage >= 0.99
          THEN 3
        WHEN (expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq)
          OR (strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq AND w.core_token_coverage >= 0.50)
          THEN 2
        ELSE 1
      END AS rel_band,
      (
        (
          CASE
            WHEN nq IS NULL THEN
              (w.quality_score * 0.35) +
              (4.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
            ELSE
              (CASE WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 40.0 ELSE 0.0 END) +
              (CASE WHEN position(cleaned_q IN lower(w.title)) > 0 THEN 22.0 ELSE 0.0 END) +
              (CASE WHEN w.dim_matched THEN 24.0 ELSE 0.0 END) +
              (CASE WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN ts_rank_cd(w.search_tsv, strict_tsq) * 20.0 + 12.0 ELSE 0.0 END) +
              (CASE WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN ts_rank_cd(w.search_tsv, expanded_tsq) * 10.0 + 6.0 ELSE 0.0 END) +
              (w.core_token_coverage * 24.0) +
              (w.token_coverage * 8.0) +
              (w.trgm_sim * 12.0) +
              (w.quality_score * 0.25) +
              (2.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
          END +
          (CASE WHEN w.seller_verified THEN 0.5 ELSE 0.0 END) +
          (CASE w.loc_tier
            WHEN 1 THEN 26.0
            WHEN 2 THEN 18.0
            WHEN 3 THEN 12.0
            WHEN 4 THEN 7.0
            WHEN 5 THEN 2.5
            ELSE 0.0
          END) +
          (CASE WHEN w.calc_distance_km IS NOT NULL THEN (14.0 / (1.0 + (w.calc_distance_km / 4.0))) ELSE 0.0 END)
        ) * least(2.50, greatest(0.45, coalesce(w.visibility_multiplier, 0.45)))
        + (CASE WHEN w.is_promoted THEN 4.0 ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN w.dim_matched THEN 'exact_specs'
        WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 'exact_title'
        WHEN position(cleaned_q IN lower(w.title)) > 0 OR w.core_token_coverage >= 0.99 THEN 'exact_phrase'
        WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN 'synonym'
        WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN 'exact_phrase'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE
      (NOT v_has_explicit)
      OR w.explicit_loc_ok
      OR (p_expand_global AND NOT he.any_exact)
      OR (p_expand_global AND he.any_exact)
  ),
  bounded AS (
    SELECT
      s_row.*,
      count(*) OVER() AS total_cnt
    FROM scored s_row
    ORDER BY s_row.rel_band DESC, s_row.loc_tier ASC, s_row.sc DESC, coalesce(s_row.calc_distance_km, 99999) ASC, s_row.published_at DESC NULLS LAST, s_row.id
    LIMIT least(greatest(p_limit, 1), 100)
    OFFSET greatest(p_offset, 0)
  )
  SELECT
    b.id, b.slug, b.title, b.amount, b.currency_code, b.price_unit, b.is_starting_price,
    b.eff_city, b.eff_state, b.eff_country,
    b.category_name, b.category_slug, b.subcategory_name, b.subcategory_slug,
    b.seller_name, b.seller_slug, b.seller_verified,
    pm.primary_path,
    b.sc, b.reason, b.calc_distance_km, b.loc_precision,
    b.total_cnt,
    b.loc_tier, b.expanded_flag
  FROM bounded b
  LEFT JOIN LATERAL (
    SELECT ma.storage_path AS primary_path
    FROM public.listing_media lm
    JOIN public.media_assets ma ON ma.id = lm.media_id
    WHERE lm.listing_id = b.id
    ORDER BY (lm.role = 'primary') DESC, lm.position ASC
    LIMIT 1
  ) pm ON true
  ORDER BY b.rel_band DESC, b.loc_tier ASC, b.sc DESC, coalesce(b.calc_distance_km, 99999) ASC, b.published_at DESC NULLS LAST, b.id;
END;
$function$;

-- ============================================================================
-- 5. PPC Billing Completion, Safeguards & Admin Monitor RPCs
-- ============================================================================
-- Add live charging flag support cleanly to emergency controls and coin_campaigns schema
ALTER TABLE public.coin_campaigns
  ADD COLUMN IF NOT EXISTS click_coin_cost integer NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS spent_coins integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS clicks_charged_count integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS activated_at timestamptz,
  ADD COLUMN IF NOT EXISTS paused_at timestamptz;

ALTER TABLE public.promotion_click_events
  ADD COLUMN IF NOT EXISTS campaign_id uuid REFERENCES public.coin_campaigns(id) ON DELETE CASCADE;

ALTER TABLE public.promotion_click_events
  DROP CONSTRAINT IF EXISTS promotion_click_events_status_check;

ALTER TABLE public.promotion_click_events
  ADD CONSTRAINT promotion_click_events_status_check
  CHECK (status = ANY (ARRAY['charged'::text, 'deduped'::text, 'owner_excluded'::text, 'bot_filtered'::text, 'insufficient_balance'::text, 'budget_exhausted'::text, 'frozen'::text]));

ALTER TABLE public.promotion_click_events
  DROP CONSTRAINT IF EXISTS promotion_click_events_promo_ref_check;

ALTER TABLE public.promotion_click_events
  ADD CONSTRAINT promotion_click_events_promo_ref_check
  CHECK ((promotion_id IS NOT NULL) OR (account_promotion_id IS NOT NULL) OR (campaign_id IS NOT NULL));

INSERT INTO public.app_settings (key, value, description)
VALUES (
  'coin_live_click_charging_enabled',
  jsonb_build_object('enabled', false, 'reason', 'Ready for owner activation in Coin Economy Controls', 'updated_at', now()),
  'Controls whether Campaign Studio paid click campaigns may launch and deduct coins per qualifying click.'
)
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public.get_coin_emergency_flags()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT jsonb_build_object(
    'coin_issuance_frozen', coalesce((SELECT (value->>'enabled')::boolean FROM public.app_settings WHERE key = 'coin_issuance_frozen'), false),
    'coin_spending_frozen', coalesce((SELECT (value->>'enabled')::boolean FROM public.app_settings WHERE key = 'coin_spending_frozen'), false),
    'coin_purchases_held', coalesce((SELECT (value->>'enabled')::boolean FROM public.app_settings WHERE key = 'coin_purchases_held'), false),
    'coin_live_click_charging_enabled', coalesce((SELECT (value->>'enabled')::boolean FROM public.app_settings WHERE key = 'coin_live_click_charging_enabled'), false),
    'details', coalesce((
      SELECT jsonb_object_agg(key, value)
      FROM public.app_settings
      WHERE key IN ('coin_issuance_frozen', 'coin_spending_frozen', 'coin_purchases_held', 'coin_live_click_charging_enabled')
    ), '{}'::jsonb)
  );
$function$;

CREATE OR REPLACE FUNCTION public.admin_set_coin_emergency_flag(p_key text, p_enabled boolean, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner_id uuid := auth.uid();
  v_prev jsonb;
  v_new jsonb;
  v_clean_reason text := nullif(btrim(coalesce(p_reason, '')), '');
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner may toggle financial/PPC controls';
  END IF;

  IF p_key NOT IN ('coin_issuance_frozen', 'coin_spending_frozen', 'coin_purchases_held', 'coin_live_click_charging_enabled') THEN
    RAISE EXCEPTION 'INVALID_FLAG_KEY: %', p_key;
  END IF;

  IF v_clean_reason IS NULL OR char_length(v_clean_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Clear operational reason (5+ chars) is required';
  END IF;

  SELECT value INTO v_prev FROM public.app_settings WHERE key = p_key;

  v_new := jsonb_build_object(
    'enabled', coalesce(p_enabled, false),
    'reason', v_clean_reason,
    'updated_by', v_owner_id,
    'updated_at', now()
  );

  INSERT INTO public.app_settings (key, value, updated_at)
  VALUES (p_key, v_new, now())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  IF v_owner_id IS NULL THEN
    SELECT ur.user_id INTO v_owner_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;
  END IF;

  IF v_owner_id IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (v_owner_id, 'emergency_flag_' || p_key, 'app_settings', p_key, v_prev, v_new, v_clean_reason);
  END IF;

  RETURN public.get_coin_emergency_flags();
END;
$function$;

-- Fix ON false -> ON true in reconcile_seller_quota_states so higher-tier funded listing_promotions lift item multiplier properly
CREATE OR REPLACE FUNCTION public.reconcile_seller_quota_states(p_seller_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller public.sellers%ROWTYPE;
  v_acct_promo public.seller_account_promotions%ROWTYPE;
  v_wallet public.wallets%ROWTYPE;
  v_spendable bigint := 0;
  v_has_active_account_promo boolean := false;
  v_has_active_sub boolean := false;
  v_weights jsonb;
  v_free_mult numeric(8,4) := 0.1000;
  v_prot_mult numeric(8,4) := 0.5000;
  v_paid_mult numeric(8,4) := 1.0000;
  v_step_inc numeric(8,4) := 0.2500;
  v_promo_mult numeric(8,4);
  v_prod_quota integer := 0;
  v_svc_quota integer := 0;
  v_listings_paused integer := 0;
  v_listings_restored integer := 0;
  v_services_paused integer := 0;
  v_services_restored integer := 0;
  v_pause_reason text;
  v_designated_listing uuid;
  v_designated_service uuid;
  v_use_free_single boolean := false;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
BEGIN
  IF p_seller_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'missing_seller_id');
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id FOR UPDATE;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'seller_not_found');
  END IF;

  SELECT value INTO v_weights FROM public.app_settings WHERE key = 'discovery_visibility_weights';
  IF v_weights IS NOT NULL THEN
    v_free_mult := coalesce((v_weights->>'free_multiplier')::numeric, 0.1000);
    v_prot_mult := coalesce((v_weights->>'protected_multiplier')::numeric, 0.5000);
    v_paid_mult := coalesce((v_weights->>'paid_baseline')::numeric, 1.0000);
    v_step_inc := coalesce((v_weights->>'promoted_step_increment')::numeric, 0.2500);
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.seller_subscriptions ss
    WHERE ss.seller_id = p_seller_id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now()
  ) INTO v_has_active_sub;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_seller.owner_id;
  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);

  UPDATE public.listing_promotions lp
  SET status = CASE WHEN lp.spent_coins + lp.click_coin_cost > lp.budget_coins THEN 'exhausted' ELSE 'paused' END,
      exhausted_at = CASE WHEN lp.spent_coins + lp.click_coin_cost > lp.budget_coins THEN coalesce(lp.exhausted_at, now()) ELSE lp.exhausted_at END,
      paused_at = CASE WHEN lp.spent_coins + lp.click_coin_cost <= lp.budget_coins THEN coalesce(lp.paused_at, now()) ELSE lp.paused_at END,
      updated_at = now()
  WHERE lp.seller_id = p_seller_id
    AND lp.status = 'active'
    AND (
      v_seller.status <> 'active'
      OR v_wallet.id IS NULL
      OR v_wallet.status <> 'active'
      OR lp.spent_coins + lp.click_coin_cost > lp.budget_coins
      OR v_spendable < lp.click_coin_cost
    );

  SELECT * INTO v_acct_promo FROM public.seller_account_promotions WHERE seller_id = p_seller_id FOR UPDATE;
  IF v_acct_promo.id IS NOT NULL AND v_acct_promo.status = 'active' THEN
    IF v_seller.status = 'active' AND v_wallet.id IS NOT NULL AND v_wallet.status = 'active' AND v_spendable >= v_acct_promo.click_coin_cost THEN
      v_has_active_account_promo := true;
    ELSE
      UPDATE public.seller_account_promotions
      SET status = 'paused',
          pause_reason = CASE WHEN v_seller.status <> 'active' THEN 'seller_inactive' ELSE 'insufficient_balance' END,
          paused_at = now(), updated_at = now()
      WHERE id = v_acct_promo.id
      RETURNING * INTO v_acct_promo;
      v_has_active_account_promo := false;
    END IF;
  END IF;

  IF v_seller.keep_showroom_active = false AND NOT v_has_active_sub AND NOT v_has_active_account_promo AND v_seller.visibility_mode IN ('paid_active', 'protected') THEN
    UPDATE public.sellers SET visibility_mode = 'free' WHERE id = p_seller_id AND visibility_mode = 'paid_active';
    v_seller.visibility_mode := 'free';
  END IF;

  v_use_free_single := (
    v_seller.keep_showroom_active = false AND NOT v_has_active_sub AND v_seller.visibility_mode = 'free' AND NOT v_has_active_account_promo
  );

  BEGIN
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);

    IF v_seller.status <> 'active' THEN
      UPDATE public.listings
      SET quota_paused_at = coalesce(quota_paused_at, now()), quota_pause_reason = 'seller_inactive', is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL
      WHERE seller_id = p_seller_id AND status = 'published' AND (quota_paused_at IS NULL OR is_promoted = true);
      GET DIAGNOSTICS v_listings_paused = ROW_COUNT;

      UPDATE public.services
      SET quota_paused_at = coalesce(quota_paused_at, now()), quota_pause_reason = 'seller_inactive', is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL
      WHERE seller_id = p_seller_id AND status = 'published' AND (quota_paused_at IS NULL OR is_promoted = true);
      GET DIAGNOSTICS v_services_paused = ROW_COUNT;

      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      IF (v_listings_paused + v_services_paused) > 0 THEN PERFORM public.enqueue_geo_seo_refresh_signal(); END IF;
      RETURN jsonb_build_object('ok', true, 'seller_id', p_seller_id, 'mode', 'seller_inactive', 'listings_paused', v_listings_paused, 'services_paused', v_services_paused);
    END IF;

    IF v_has_active_account_promo THEN
      v_promo_mult := round((v_paid_mult + v_acct_promo.tuner_step_order * v_step_inc)::numeric, 4);

      WITH promoted_l AS (
        UPDATE public.listings l
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            is_promoted = true,
            active_promotion_id = coalesce(lp_best.id, v_acct_promo.id),
            promotion_tier_step = greatest(v_acct_promo.tuner_step_order, coalesce(lp_best.tuner_step_order, 0)),
            visibility_tier = 'promoted',
            visibility_multiplier = round((v_paid_mult + greatest(v_acct_promo.tuner_step_order, coalesce(lp_best.tuner_step_order, 0)) * v_step_inc)::numeric, 4)
        FROM public.listings l_ref
        LEFT JOIN LATERAL (
          SELECT lp.id, lp.tuner_step_order
          FROM public.listing_promotions lp
          WHERE lp.item_kind = 'product' AND lp.listing_id = l_ref.id AND lp.status = 'active'
            AND lp.tuner_step_order >= v_acct_promo.tuner_step_order
            AND lp.seller_id = p_seller_id
            AND lp.spent_coins + lp.click_coin_cost <= lp.budget_coins
          ORDER BY lp.tuner_step_order DESC
          LIMIT 1
        ) lp_best ON true
        WHERE l.id = l_ref.id
          AND l.seller_id = p_seller_id
          AND l.status = 'published'
          AND (
            l.quota_paused_at IS NOT NULL
            OR l.is_promoted = false
            OR l.visibility_tier IS DISTINCT FROM 'promoted'
            OR l.active_promotion_id IS DISTINCT FROM coalesce(lp_best.id, v_acct_promo.id)
            OR l.promotion_tier_step IS DISTINCT FROM greatest(v_acct_promo.tuner_step_order, coalesce(lp_best.tuner_step_order, 0))
            OR l.visibility_multiplier IS DISTINCT FROM round((v_paid_mult + greatest(v_acct_promo.tuner_step_order, coalesce(lp_best.tuner_step_order, 0)) * v_step_inc)::numeric, 4)
          )
        RETURNING l.id
      )
      SELECT count(*) INTO v_listings_restored FROM promoted_l;

      WITH promoted_s AS (
        UPDATE public.services sv
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            is_promoted = true,
            active_promotion_id = coalesce(lp_best.id, v_acct_promo.id),
            promotion_tier_step = greatest(v_acct_promo.tuner_step_order, coalesce(lp_best.tuner_step_order, 0)),
            visibility_tier = 'promoted',
            visibility_multiplier = round((v_paid_mult + greatest(v_acct_promo.tuner_step_order, coalesce(lp_best.tuner_step_order, 0)) * v_step_inc)::numeric, 4)
        FROM public.services sv_ref
        LEFT JOIN LATERAL (
          SELECT lp.id, lp.tuner_step_order
          FROM public.listing_promotions lp
          WHERE lp.item_kind = 'service' AND lp.service_id = sv_ref.id AND lp.status = 'active'
            AND lp.tuner_step_order >= v_acct_promo.tuner_step_order
            AND lp.seller_id = p_seller_id
            AND lp.spent_coins + lp.click_coin_cost <= lp.budget_coins
          ORDER BY lp.tuner_step_order DESC
          LIMIT 1
        ) lp_best ON true
        WHERE sv.id = sv_ref.id
          AND sv.seller_id = p_seller_id
          AND sv.status = 'published'
          AND (
            sv.quota_paused_at IS NOT NULL
            OR sv.is_promoted = false
            OR sv.visibility_tier IS DISTINCT FROM 'promoted'
            OR sv.active_promotion_id IS DISTINCT FROM coalesce(lp_best.id, v_acct_promo.id)
          )
        RETURNING sv.id
      )
      SELECT count(*) INTO v_services_restored FROM promoted_s;

      INSERT INTO public.listing_refresh_schedules (item_kind, listing_id, seller_id, interval_hours, last_refresh_at, next_refresh_at, refresh_status, pause_reason)
      SELECT 'product'::public.seller_mode, l.id, l.seller_id, v_acct_promo.refresh_interval_hours, coalesce(l.last_discovery_refresh_at, l.published_at, now()), now() + make_interval(hours => v_acct_promo.refresh_interval_hours), 'active', NULL
      FROM public.listings l WHERE l.seller_id = p_seller_id AND l.status = 'published'
      ON CONFLICT (listing_id) DO UPDATE SET interval_hours = EXCLUDED.interval_hours, next_refresh_at = now() + make_interval(hours => EXCLUDED.interval_hours), refresh_status = 'active', pause_reason = NULL, updated_at = now();

      INSERT INTO public.listing_refresh_schedules (item_kind, service_id, seller_id, interval_hours, last_refresh_at, next_refresh_at, refresh_status, pause_reason)
      SELECT 'service'::public.seller_mode, sv.id, sv.seller_id, v_acct_promo.refresh_interval_hours, coalesce(sv.last_discovery_refresh_at, sv.published_at, now()), now() + make_interval(hours => v_acct_promo.refresh_interval_hours), 'active', NULL
      FROM public.services sv WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
      ON CONFLICT (service_id) DO UPDATE SET interval_hours = EXCLUDED.interval_hours, next_refresh_at = now() + make_interval(hours => EXCLUDED.interval_hours), refresh_status = 'active', pause_reason = NULL, updated_at = now();

    ELSE
      WITH active_item_lp AS (
        SELECT DISTINCT ON (lp.listing_id) lp.id, lp.listing_id, lp.tuner_step_order
        FROM public.listing_promotions lp
        WHERE lp.seller_id = p_seller_id AND lp.item_kind = 'product' AND lp.status = 'active' AND lp.listing_id IS NOT NULL
        ORDER BY lp.listing_id, lp.tuner_step_order DESC
      )
      UPDATE public.listings l
      SET is_promoted = true,
          active_promotion_id = ailp.id,
          promotion_tier_step = ailp.tuner_step_order,
          visibility_tier = 'promoted',
          visibility_multiplier = round((v_paid_mult + ailp.tuner_step_order * v_step_inc)::numeric, 4),
          quota_paused_at = NULL,
          quota_pause_reason = NULL
      FROM active_item_lp ailp
      WHERE l.seller_id = p_seller_id AND l.id = ailp.listing_id AND l.status = 'published';

      UPDATE public.listings l
      SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL
      WHERE l.seller_id = p_seller_id
        AND (l.is_promoted = true OR l.active_promotion_id IS NOT NULL OR l.promotion_tier_step IS NOT NULL)
        AND NOT EXISTS (SELECT 1 FROM public.listing_promotions lp WHERE lp.listing_id = l.id AND lp.status = 'active' AND lp.item_kind = 'product');

      WITH active_item_sp AS (
        SELECT DISTINCT ON (lp.service_id) lp.id, lp.service_id, lp.tuner_step_order
        FROM public.listing_promotions lp
        WHERE lp.seller_id = p_seller_id AND lp.item_kind = 'service' AND lp.status = 'active' AND lp.service_id IS NOT NULL
        ORDER BY lp.service_id, lp.tuner_step_order DESC
      )
      UPDATE public.services sv
      SET is_promoted = true,
          active_promotion_id = aisp.id,
          promotion_tier_step = aisp.tuner_step_order,
          visibility_tier = 'promoted',
          visibility_multiplier = round((v_paid_mult + aisp.tuner_step_order * v_step_inc)::numeric, 4),
          quota_paused_at = NULL,
          quota_pause_reason = NULL
      FROM active_item_sp aisp
      WHERE sv.seller_id = p_seller_id AND sv.id = aisp.service_id AND sv.status = 'published';

      UPDATE public.services sv
      SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL
      WHERE sv.seller_id = p_seller_id
        AND (sv.is_promoted = true OR sv.active_promotion_id IS NOT NULL OR sv.promotion_tier_step IS NOT NULL)
        AND NOT EXISTS (SELECT 1 FROM public.listing_promotions lp WHERE lp.service_id = sv.id AND lp.status = 'active' AND lp.item_kind = 'service');

      IF NOT v_has_active_sub AND v_seller.keep_showroom_active = false THEN
        UPDATE public.listing_refresh_schedules lrs
        SET refresh_status = 'paused', pause_reason = 'promotion_inactive', updated_at = now()
        WHERE lrs.seller_id = p_seller_id AND lrs.refresh_status = 'active'
          AND NOT EXISTS (SELECT 1 FROM public.listing_promotions lp WHERE lp.status = 'active' AND (lp.listing_id = lrs.listing_id OR lp.service_id = lrs.service_id));
      END IF;

      IF v_use_free_single THEN
        SELECT l.id INTO v_designated_listing FROM public.listings l WHERE l.id = v_seller.free_active_listing_id AND l.seller_id = p_seller_id AND l.status = 'published' LIMIT 1;
        IF v_designated_listing IS NULL THEN
          SELECT l.id INTO v_designated_listing FROM public.listings l WHERE l.seller_id = p_seller_id AND l.status = 'published' ORDER BY coalesce(l.published_at, l.created_at) ASC, l.created_at ASC, l.id ASC LIMIT 1;
          UPDATE public.sellers SET free_active_listing_id = v_designated_listing WHERE id = p_seller_id AND free_active_listing_id IS DISTINCT FROM v_designated_listing;
        END IF;

        SELECT sv.id INTO v_designated_service FROM public.services sv WHERE sv.id = v_seller.free_active_service_id AND sv.seller_id = p_seller_id AND sv.status = 'published' LIMIT 1;
        IF v_designated_service IS NULL THEN
          SELECT sv.id INTO v_designated_service FROM public.services sv WHERE sv.seller_id = p_seller_id AND sv.status = 'published' ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.created_at ASC, sv.id ASC LIMIT 1;
          UPDATE public.sellers SET free_active_service_id = v_designated_service WHERE id = p_seller_id AND free_active_service_id IS DISTINCT FROM v_designated_service;
        END IF;

        WITH paused AS (
          UPDATE public.listings SET quota_paused_at = coalesce(quota_paused_at, now()), quota_pause_reason = 'free_visibility_entitlement', visibility_tier = 'free', visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id AND status = 'published' AND is_promoted = false AND id IS DISTINCT FROM v_designated_listing
            AND (quota_paused_at IS NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        ),
        restored AS (
          UPDATE public.listings SET quota_paused_at = NULL, quota_pause_reason = NULL, visibility_tier = 'free', visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id AND status = 'published' AND is_promoted = false AND id = v_designated_listing
            AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        )
        SELECT (SELECT count(*) FROM paused), (SELECT count(*) FROM restored) INTO v_listings_paused, v_listings_restored;

        WITH paused_s AS (
          UPDATE public.services SET quota_paused_at = coalesce(quota_paused_at, now()), quota_pause_reason = 'free_visibility_entitlement', visibility_tier = 'free', visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id AND status = 'published' AND is_promoted = false AND id IS DISTINCT FROM v_designated_service
            AND (quota_paused_at IS NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        ),
        restored_s AS (
          UPDATE public.services SET quota_paused_at = NULL, quota_pause_reason = NULL, visibility_tier = 'free', visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id AND status = 'published' AND is_promoted = false AND id = v_designated_service
            AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        )
        SELECT (SELECT count(*) FROM paused_s), (SELECT count(*) FROM restored_s) INTO v_services_paused, v_services_restored;
      ELSE
        IF v_has_active_sub AND v_seller.visibility_mode = 'free' AND v_seller.keep_showroom_active = false THEN
          UPDATE public.sellers SET visibility_mode = 'paid_active' WHERE id = p_seller_id;
          v_seller.visibility_mode := 'paid_active';
        END IF;

        v_prod_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_listings'), 1));
        v_svc_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_services'), 1));
        v_pause_reason := 'plan_quota_exceeded';

        WITH ranked AS (
          SELECT l.id, row_number() OVER (ORDER BY coalesce(l.published_at, l.created_at) ASC, l.id ASC) AS rn
          FROM public.listings l WHERE l.seller_id = p_seller_id AND l.status = 'published'
        ),
        to_pause AS (
          UPDATE public.listings l SET quota_paused_at = coalesce(l.quota_paused_at, now()), quota_pause_reason = v_pause_reason,
            visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
            visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked r WHERE l.id = r.id AND r.rn > v_prod_quota AND l.is_promoted = false AND l.quota_paused_at IS NULL
          RETURNING l.id
        ),
        to_restore AS (
          UPDATE public.listings l SET quota_paused_at = NULL, quota_pause_reason = NULL,
            visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
            visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked r WHERE l.id = r.id AND r.rn <= v_prod_quota AND l.is_promoted = false
            AND (l.quota_paused_at IS NOT NULL OR l.visibility_tier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END OR l.visibility_multiplier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END)
          RETURNING l.id
        )
        SELECT (SELECT count(*) FROM to_pause), (SELECT count(*) FROM to_restore) INTO v_listings_paused, v_listings_restored;

        WITH ranked_s AS (
          SELECT sv.id, row_number() OVER (ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.id ASC) AS rn
          FROM public.services sv WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
        ),
        to_pause_s AS (
          UPDATE public.services sv SET quota_paused_at = coalesce(sv.quota_paused_at, now()), quota_pause_reason = v_pause_reason,
            visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
            visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked_s r WHERE sv.id = r.id AND r.rn > v_svc_quota AND sv.is_promoted = false AND sv.quota_paused_at IS NULL
          RETURNING sv.id
        ),
        to_restore_s AS (
          UPDATE public.services sv SET quota_paused_at = NULL, quota_pause_reason = NULL,
            visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
            visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked_s r WHERE sv.id = r.id AND r.rn <= v_svc_quota AND sv.is_promoted = false
            AND (sv.quota_paused_at IS NOT NULL OR sv.visibility_tier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END OR sv.visibility_multiplier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END)
          RETURNING sv.id
        )
        SELECT (SELECT count(*) FROM to_pause_s), (SELECT count(*) FROM to_restore_s) INTO v_services_paused, v_services_restored;
      END IF;
    END IF;

    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    RAISE;
  END;

  IF (v_listings_paused + v_listings_restored + v_services_paused + v_services_restored) > 0 THEN
    PERFORM public.enqueue_geo_seo_refresh_signal();
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'seller_id', p_seller_id,
    'account_promotion_active', v_has_active_account_promo,
    'free_single_mode', v_use_free_single,
    'designated_free_listing_id', v_designated_listing,
    'designated_free_service_id', v_designated_service,
    'listings_paused', v_listings_paused,
    'listings_restored', v_listings_restored,
    'services_paused', v_services_paused,
    'services_restored', v_services_restored
  );
END;
$function$;

-- Upgrade record_qualifying_promotion_click:
--   1. Respects coin_spending_frozen
--   2. Prioritizes funded active listing_promotions when its tuner_step_order >= active seller_account_promotions (or no account promo active)
--   3. Supports active funded coin_campaigns when coin_live_click_charging_enabled = true
CREATE OR REPLACE FUNCTION public.record_qualifying_promotion_click(
  p_listing_id uuid DEFAULT NULL::uuid,
  p_session_id text DEFAULT NULL::text,
  p_click_kind text DEFAULT 'card_click'::text,
  p_idempotency_key text DEFAULT NULL::text,
  p_is_bot boolean DEFAULT false,
  p_service_id uuid DEFAULT NULL::uuid
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_item_kind text;
  v_entity_id uuid;
  v_seller_id uuid;
  v_is_promoted_item boolean := false;
  v_item_status public.listing_status;
  v_item_paused timestamptz;
  v_flags jsonb;
  v_acct_promo public.seller_account_promotions;
  v_item_promo public.listing_promotions;
  v_campaign public.coin_campaigns;
  v_source_kind text := NULL; -- 'listing_promo' | 'account_promo' | 'campaign'
  v_promo_id uuid;
  v_promo_user_id uuid;
  v_tuner_step integer;
  v_click_cost integer;
  v_tier_code text;
  v_seller public.sellers;
  v_wallet public.wallets;
  v_tx public.coin_transactions;
  v_event public.promotion_click_events;
  v_clean_session text := nullif(btrim(coalesce(p_session_id, '')), '');
  v_idem text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_spendable bigint;
  v_remaining_after bigint;
  v_next_spent integer;
  v_exhausted boolean := false;
  v_auto_paused boolean := false;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
BEGIN
  IF p_listing_id IS NOT NULL THEN
    v_item_kind := 'product';
    v_entity_id := p_listing_id;
    SELECT l.seller_id, l.is_promoted, l.status, l.quota_paused_at
    INTO v_seller_id, v_is_promoted_item, v_item_status, v_item_paused
    FROM public.listings l
    WHERE l.id = p_listing_id;
  ELSIF p_service_id IS NOT NULL THEN
    v_item_kind := 'service';
    v_entity_id := p_service_id;
    SELECT sv.seller_id, sv.is_promoted, sv.status, sv.quota_paused_at
    INTO v_seller_id, v_is_promoted_item, v_item_status, v_item_paused
    FROM public.services sv
    WHERE sv.id = p_service_id;
  ELSE
    RETURN jsonb_build_object('charged', false, 'status', 'no_listing');
  END IF;

  IF v_seller_id IS NULL OR v_item_status <> 'published' OR v_item_paused IS NOT NULL THEN
    RETURN jsonb_build_object('charged', false, 'status', 'no_active_promotion');
  END IF;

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

  -- Check both per-listing promo and account promo cleanly so the winning active promotion is billed
  SELECT * INTO v_item_promo
  FROM public.listing_promotions
  WHERE status = 'active'
    AND (
      (v_item_kind = 'product' AND listing_id = p_listing_id)
      OR (v_item_kind = 'service' AND service_id = p_service_id)
    )
  ORDER BY tuner_step_order DESC, updated_at DESC
  LIMIT 1
  FOR UPDATE;

  SELECT * INTO v_acct_promo
  FROM public.seller_account_promotions
  WHERE seller_id = v_seller_id AND status = 'active'
  FOR UPDATE;

  IF v_item_promo.id IS NOT NULL AND (v_acct_promo.id IS NULL OR v_item_promo.tuner_step_order >= v_acct_promo.tuner_step_order) THEN
    v_source_kind := 'listing_promo';
    v_promo_id := v_item_promo.id;
    v_promo_user_id := v_item_promo.user_id;
    v_tuner_step := v_item_promo.tuner_step_order;
    v_click_cost := v_item_promo.click_coin_cost;
    v_tier_code := v_item_promo.tier_code;
  ELSIF v_acct_promo.id IS NOT NULL AND v_is_promoted_item THEN
    v_source_kind := 'account_promo';
    v_promo_id := v_acct_promo.id;
    v_promo_user_id := v_acct_promo.user_id;
    v_tuner_step := v_acct_promo.tuner_step_order;
    v_click_cost := v_acct_promo.click_coin_cost;
    v_tier_code := v_acct_promo.tier_code;
  ELSIF v_item_kind = 'product' THEN
    -- Optional Campaign Studio click fallback when live campaign charging is enabled
    v_flags := public.get_coin_emergency_flags();
    IF coalesce((v_flags->>'coin_live_click_charging_enabled')::boolean, false) THEN
      SELECT cc.* INTO v_campaign
      FROM public.coin_campaigns cc
      JOIN public.coin_campaign_items cci ON cci.campaign_id = cc.id
      WHERE cc.status = 'active'
        AND cci.listing_id = p_listing_id
        AND cc.remaining_budget_coins >= cc.click_coin_cost
      ORDER BY cc.click_coin_cost DESC, cc.updated_at DESC
      LIMIT 1
      FOR UPDATE OF cc;

      IF v_campaign.id IS NOT NULL THEN
        v_source_kind := 'campaign';
        v_promo_id := v_campaign.id;
        v_promo_user_id := v_campaign.user_id;
        v_tuner_step := 10;
        v_click_cost := v_campaign.click_coin_cost;
        v_tier_code := 'campaign_' || v_campaign.objective;
      END IF;
    END IF;
  END IF;

  IF v_source_kind IS NULL THEN
    RETURN jsonb_build_object('charged', false, 'status', 'no_active_promotion');
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = v_seller_id;

  v_flags := coalesce(v_flags, public.get_coin_emergency_flags());
  IF coalesce((v_flags->>'coin_spending_frozen')::boolean, false) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, account_promotion_id, campaign_id, seller_id, item_kind, listing_id, service_id,
      actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      CASE WHEN v_source_kind = 'listing_promo' THEN v_promo_id ELSE NULL END,
      CASE WHEN v_source_kind = 'account_promo' THEN v_promo_id ELSE NULL END,
      CASE WHEN v_source_kind = 'campaign' THEN v_promo_id ELSE NULL END,
      v_seller_id, v_item_kind, p_listing_id, p_service_id,
      v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'frozen', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'frozen', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF coalesce(p_is_bot, false) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, account_promotion_id, campaign_id, seller_id, item_kind, listing_id, service_id,
      actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      CASE WHEN v_source_kind = 'listing_promo' THEN v_promo_id ELSE NULL END,
      CASE WHEN v_source_kind = 'account_promo' THEN v_promo_id ELSE NULL END,
      CASE WHEN v_source_kind = 'campaign' THEN v_promo_id ELSE NULL END,
      v_seller_id, v_item_kind, p_listing_id, p_service_id,
      v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'bot_filtered', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'bot_filtered', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_actor IS NOT NULL AND v_seller.owner_id = v_actor THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, account_promotion_id, campaign_id, seller_id, item_kind, listing_id, service_id,
      actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      CASE WHEN v_source_kind = 'listing_promo' THEN v_promo_id ELSE NULL END,
      CASE WHEN v_source_kind = 'account_promo' THEN v_promo_id ELSE NULL END,
      CASE WHEN v_source_kind = 'campaign' THEN v_promo_id ELSE NULL END,
      v_seller_id, v_item_kind, p_listing_id, p_service_id,
      v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'owner_excluded', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'owner_excluded', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_clean_session IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.promotion_click_events e
    WHERE e.session_id = v_clean_session
      AND e.status = 'charged'
      AND e.created_at >= now() - interval '30 minutes'
      AND coalesce(e.listing_id, e.service_id) = v_entity_id
      AND (
        (v_source_kind = 'account_promo' AND e.account_promotion_id = v_promo_id)
        OR (v_source_kind = 'listing_promo' AND e.promotion_id = v_promo_id)
        OR (v_source_kind = 'campaign' AND e.campaign_id = v_promo_id)
      )
  ) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, account_promotion_id, campaign_id, seller_id, item_kind, listing_id, service_id,
      actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      CASE WHEN v_source_kind = 'listing_promo' THEN v_promo_id ELSE NULL END,
      CASE WHEN v_source_kind = 'account_promo' THEN v_promo_id ELSE NULL END,
      CASE WHEN v_source_kind = 'campaign' THEN v_promo_id ELSE NULL END,
      v_seller_id, v_item_kind, p_listing_id, p_service_id,
      v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'deduped', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'deduped', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_source_kind = 'listing_promo' AND v_item_promo.spent_coins + v_click_cost > v_item_promo.budget_coins THEN
    UPDATE public.listing_promotions SET status = 'exhausted', exhausted_at = now(), updated_at = now() WHERE id = v_promo_id;
    PERFORM public.reconcile_seller_quota_states(v_seller_id);
    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, service_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo_id, v_seller_id, v_item_kind, p_listing_id, p_service_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'budget_exhausted', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'budget_exhausted', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_promo_user_id FOR UPDATE;
  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);

  IF v_source_kind <> 'campaign' AND (v_wallet.id IS NULL OR v_wallet.status <> 'active' OR v_spendable < v_click_cost) THEN
    IF v_source_kind = 'account_promo' THEN
      UPDATE public.seller_account_promotions
      SET status = 'paused', pause_reason = 'insufficient_balance', paused_at = now(), updated_at = now()
      WHERE id = v_promo_id;
    ELSE
      UPDATE public.listing_promotions SET status = 'paused', paused_at = now(), updated_at = now() WHERE id = v_promo_id;
    END IF;
    PERFORM public.reconcile_seller_quota_states(v_seller_id);

    INSERT INTO public.promotion_click_events (
      promotion_id, account_promotion_id, seller_id, item_kind, listing_id, service_id,
      actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      CASE WHEN v_source_kind = 'listing_promo' THEN v_promo_id ELSE NULL END,
      CASE WHEN v_source_kind = 'account_promo' THEN v_promo_id ELSE NULL END,
      v_seller_id, v_item_kind, p_listing_id, p_service_id,
      v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'insufficient_balance', v_idem
    ) RETURNING * INTO v_event;

    RETURN jsonb_build_object('charged', false, 'status', 'insufficient_balance', 'coins_charged', 0, 'promotion_paused', true, 'event_id', v_event.id);
  END IF;

  IF v_idem IS NULL THEN
    v_idem := 'promo_clk_' || v_promo_id::text || '_' || coalesce(v_clean_session, gen_random_uuid()::text) || '_' || floor(extract(epoch FROM now()))::text;
  END IF;

  IF v_source_kind = 'campaign' THEN
    -- Release pre-reserved coins proportionally as real click charge executes via debit_coins_core
    IF v_wallet.reserved_balance >= v_click_cost THEN
      UPDATE public.wallets SET reserved_balance = reserved_balance - v_click_cost, updated_at = now() WHERE id = v_wallet.id;
    END IF;
  END IF;

  v_tx := internal.debit_coins_core(
    v_promo_user_id,
    v_click_cost,
    'promotion_spend',
    v_idem,
    CASE v_source_kind
      WHEN 'listing_promo' THEN 'Listing Promotion Click: Step ' || v_tuner_step::text
      WHEN 'campaign' THEN 'Campaign Studio Click: ' || coalesce(v_campaign.title, v_campaign.objective)
      ELSE 'Account Promotion Click: Step ' || v_tuner_step::text
    END,
    jsonb_build_object(
      'account_promotion_id', CASE WHEN v_source_kind = 'account_promo' THEN v_promo_id ELSE NULL END,
      'promotion_id', CASE WHEN v_source_kind = 'listing_promo' THEN v_promo_id ELSE NULL END,
      'campaign_id', CASE WHEN v_source_kind = 'campaign' THEN v_promo_id ELSE NULL END,
      'item_kind', v_item_kind,
      'listing_id', p_listing_id,
      'service_id', p_service_id,
      'tier_code', v_tier_code,
      'click_kind', coalesce(p_click_kind, 'card_click'),
      'session_id', v_clean_session
    ),
    'system_revenue'
  );

  v_remaining_after := v_spendable - v_click_cost;

  IF v_source_kind = 'account_promo' THEN
    v_auto_paused := (v_remaining_after < v_click_cost);
    UPDATE public.seller_account_promotions
    SET spent_coins = spent_coins + v_click_cost,
        clicks_charged_count = clicks_charged_count + 1,
        status = CASE WHEN v_auto_paused THEN 'paused' ELSE 'active' END,
        pause_reason = CASE WHEN v_auto_paused THEN 'insufficient_balance' ELSE NULL END,
        paused_at = CASE WHEN v_auto_paused THEN now() ELSE NULL END,
        updated_at = now()
    WHERE id = v_promo_id;
    IF v_auto_paused THEN PERFORM public.reconcile_seller_quota_states(v_seller_id); END IF;
  ELSIF v_source_kind = 'listing_promo' THEN
    v_next_spent := v_item_promo.spent_coins + v_click_cost;
    v_exhausted := (v_next_spent + v_click_cost > v_item_promo.budget_coins);
    UPDATE public.listing_promotions
    SET spent_coins = v_next_spent,
        clicks_charged_count = clicks_charged_count + 1,
        status = CASE WHEN v_exhausted THEN 'exhausted' ELSE 'active' END,
        exhausted_at = CASE WHEN v_exhausted THEN now() ELSE NULL END,
        updated_at = now()
    WHERE id = v_promo_id;
    PERFORM public.reconcile_seller_quota_states(v_seller_id);
  ELSE
    -- Campaign budget decrement
    v_exhausted := ((v_campaign.remaining_budget_coins - v_click_cost) < v_click_cost);
    UPDATE public.coin_campaigns
    SET spent_coins = spent_coins + v_click_cost,
        clicks_charged_count = clicks_charged_count + 1,
        remaining_budget_coins = greatest(0, remaining_budget_coins - v_click_cost),
        status = CASE WHEN v_exhausted THEN 'completed' ELSE 'active' END,
        updated_at = now()
    WHERE id = v_promo_id;
  END IF;

  INSERT INTO public.promotion_click_events (
    promotion_id, account_promotion_id, campaign_id, seller_id, item_kind, listing_id, service_id,
    actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, coin_transaction_id, idempotency_key
  ) VALUES (
    CASE WHEN v_source_kind = 'listing_promo' THEN v_promo_id ELSE NULL END,
    CASE WHEN v_source_kind = 'account_promo' THEN v_promo_id ELSE NULL END,
    CASE WHEN v_source_kind = 'campaign' THEN v_promo_id ELSE NULL END,
    v_seller_id, v_item_kind, p_listing_id, p_service_id,
    v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, v_click_cost, 'charged', v_tx.id, v_idem
  ) RETURNING * INTO v_event;

  RETURN jsonb_build_object(
    'charged', true,
    'status', 'charged',
    'source', v_source_kind,
    'coins_charged', v_click_cost,
    'transaction_id', v_tx.id,
    'event_id', v_event.id,
    'remaining_spendable', v_remaining_after,
    'promotion_paused', v_auto_paused,
    'promotion_exhausted', v_exhausted
  );
END;
$function$;

-- Complete launch_coin_campaign so when owner enables coin_live_click_charging_enabled, quotes launch cleanly into coin_campaigns + items
CREATE OR REPLACE FUNCTION public.launch_coin_campaign(p_quote_id uuid, p_budget_coins integer, p_title text DEFAULT NULL::text)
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
  v_campaign public.coin_campaigns;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  v_flags := public.get_coin_emergency_flags();
  IF coalesce((v_flags->>'coin_spending_frozen')::boolean, false) THEN
    RAISE EXCEPTION 'SPENDING_FROZEN: Coin campaign launches are temporarily paused';
  END IF;
  IF NOT coalesce((v_flags->>'coin_live_click_charging_enabled')::boolean, false) THEN
    RAISE EXCEPTION 'CAMPAIGN_EXECUTION_PENDING_PACKAGE4: Live campaign execution activates once pay-per-click campaign billing is enabled by the owner';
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
  IF v_wallet.id IS NULL OR v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE';
  END IF;
  IF (v_wallet.balance - v_wallet.reserved_balance) < p_budget_coins THEN
    RAISE EXCEPTION 'INSUFFICIENT_SPENDABLE_COINS: You need at least % spendable coins to launch this campaign', p_budget_coins;
  END IF;

  UPDATE public.wallets
  SET reserved_balance = reserved_balance + p_budget_coins, updated_at = now()
  WHERE id = v_wallet.id;

  INSERT INTO public.coin_campaigns (
    user_id, wallet_id, seller_id, quote_id, title, objective,
    country_code, geo_scope_level, target_country_code, target_region_id, target_city_id, target_locality_id,
    target_category_id, product_quantity, budget_coins, required_starting_coins, remaining_budget_coins,
    click_coin_cost, status, activated_at
  ) VALUES (
    v_user_id, v_wallet.id, v_quote.seller_id, v_quote.id, nullif(btrim(coalesce(p_title, '')), ''), v_quote.objective,
    v_quote.country_code, v_quote.geo_scope_level, v_quote.target_country_code, v_quote.target_region_id, v_quote.target_city_id, v_quote.target_locality_id,
    v_quote.target_category_id, v_quote.product_quantity, p_budget_coins, v_quote.required_starting_coins, p_budget_coins,
    greatest(1, coalesce(v_quote.estimated_click_coin_cost, 1)), 'active', now()
  )
  RETURNING * INTO v_campaign;

  INSERT INTO public.coin_campaign_items (campaign_id, listing_id)
  SELECT v_campaign.id, unnest(coalesce(v_quote.selected_listing_ids, ARRAY[]::uuid[]));

  UPDATE public.coin_campaign_quotes SET status = 'converted' WHERE id = v_quote.id;

  RETURN jsonb_build_object(
    'status', 'active',
    'campaign_id', v_campaign.id,
    'budget_coins', v_campaign.budget_coins,
    'click_coin_cost', v_campaign.click_coin_cost
  );
END;
$function$;

-- Admin Live PPC Monitor RPC
CREATE OR REPLACE FUNCTION public.admin_get_ppc_overview(p_limit integer DEFAULT 60)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_limit int := least(greatest(coalesce(p_limit, 60), 10), 200);
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  RETURN jsonb_build_object(
    'emergency_flags', public.get_coin_emergency_flags(),
    'summary', (
      SELECT jsonb_build_object(
        'active_account_promos', (SELECT count(*)::int FROM public.seller_account_promotions WHERE status = 'active'),
        'paused_account_promos', (SELECT count(*)::int FROM public.seller_account_promotions WHERE status = 'paused'),
        'active_listing_promos', (SELECT count(*)::int FROM public.listing_promotions WHERE status = 'active'),
        'paused_listing_promos', (SELECT count(*)::int FROM public.listing_promotions WHERE status = 'paused'),
        'exhausted_listing_promos', (SELECT count(*)::int FROM public.listing_promotions WHERE status = 'exhausted'),
        'active_campaigns', (SELECT count(*)::int FROM public.coin_campaigns WHERE status = 'active'),
        'clicks_charged_7d', (SELECT count(*)::int FROM public.promotion_click_events WHERE status = 'charged' AND created_at >= now() - interval '7 days'),
        'coins_billed_7d', (SELECT coalesce(sum(coins_charged), 0)::bigint FROM public.promotion_click_events WHERE status = 'charged' AND created_at >= now() - interval '7 days'),
        'clicks_deduped_7d', (SELECT count(*)::int FROM public.promotion_click_events WHERE status = 'deduped' AND created_at >= now() - interval '7 days'),
        'clicks_insufficient_7d', (SELECT count(*)::int FROM public.promotion_click_events WHERE status = 'insufficient_balance' AND created_at >= now() - interval '7 days')
      )
    ),
    'account_promotions', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', sap.id,
        'seller_id', sap.seller_id,
        'storefront_name', st.display_name,
        'storefront_slug', st.slug,
        'tier_code', sap.tier_code,
        'tier_label', sap.tier_label,
        'tuner_step_order', sap.tuner_step_order,
        'click_coin_cost', sap.click_coin_cost,
        'status', sap.status,
        'pause_reason', sap.pause_reason,
        'spent_coins', sap.spent_coins,
        'clicks_charged_count', sap.clicks_charged_count,
        'wallet_spendable', greatest(0, coalesce(w.balance, 0) - coalesce(w.reserved_balance, 0)),
        'updated_at', sap.updated_at
      ) ORDER BY (sap.status = 'active') DESC, sap.spent_coins DESC, sap.updated_at DESC)
      FROM public.seller_account_promotions sap
      LEFT JOIN public.storefronts st ON st.seller_id = sap.seller_id
      LEFT JOIN public.wallets w ON w.user_id = sap.user_id
    ), '[]'::jsonb),
    'listing_promotions', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', lp.id,
        'seller_id', lp.seller_id,
        'storefront_name', st.display_name,
        'item_kind', lp.item_kind,
        'listing_id', lp.listing_id,
        'service_id', lp.service_id,
        'item_title', coalesce(l.title, sv.title),
        'tier_label', lp.tier_label,
        'tuner_step_order', lp.tuner_step_order,
        'click_coin_cost', lp.click_coin_cost,
        'budget_coins', lp.budget_coins,
        'spent_coins', lp.spent_coins,
        'clicks_charged_count', lp.clicks_charged_count,
        'status', lp.status,
        'updated_at', lp.updated_at
      ) ORDER BY (lp.status = 'active') DESC, lp.updated_at DESC)
      FROM public.listing_promotions lp
      LEFT JOIN public.storefronts st ON st.seller_id = lp.seller_id
      LEFT JOIN public.listings l ON l.id = lp.listing_id
      LEFT JOIN public.services sv ON sv.id = lp.service_id
    ), '[]'::jsonb),
    'recent_click_events', coalesce((
      SELECT jsonb_agg(x)
      FROM (
        SELECT
          e.id,
          e.created_at,
          e.status,
          e.click_kind,
          e.item_kind,
          e.click_coin_cost,
          e.coins_charged,
          coalesce(l.title, sv.title) AS item_title,
          st.display_name AS storefront_name,
          CASE WHEN e.promotion_id IS NOT NULL THEN 'listing_promo' WHEN e.campaign_id IS NOT NULL THEN 'campaign' ELSE 'account_promo' END AS billing_source
        FROM public.promotion_click_events e
        LEFT JOIN public.listings l ON l.id = e.listing_id
        LEFT JOIN public.services sv ON sv.id = e.service_id
        LEFT JOIN public.storefronts st ON st.seller_id = e.seller_id
        ORDER BY e.created_at DESC
        LIMIT v_limit
      ) x
    ), '[]'::jsonb)
  );
END;
$function$;

GRANT EXECUTE ON FUNCTION public.admin_get_ppc_overview(integer) TO authenticated, service_role;

-- Update admin_get_discovery_oversight to include sub-city/locality pin breakdown alongside country totals
CREATE OR REPLACE FUNCTION public.admin_get_discovery_oversight(
  p_preview_country text DEFAULT NULL::text,
  p_preview_state text DEFAULT NULL::text,
  p_preview_city text DEFAULT NULL::text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_cat_dist jsonb;
  v_loc_dist jsonb;
  v_subcity_dist jsonb;
  v_missing_loc_items jsonb;
  v_invalid_tax_items jsonb;
  v_refresh_stats jsonb;
  v_sub_summary jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'category_id', c.id,
    'category_name', c.name,
    'niche_name', n.name,
    'niche_mode', n.mode::text,
    'product_count', coalesce(pc.cnt, 0),
    'service_count', coalesce(sc.cnt, 0),
    'total_active', coalesce(pc.cnt, 0) + coalesce(sc.cnt, 0)
  ) ORDER BY (coalesce(pc.cnt, 0) + coalesce(sc.cnt, 0)) DESC, c.name), '[]'::jsonb)
  INTO v_cat_dist
  FROM public.categories c
  JOIN public.niches n ON n.id = c.niche_id
  LEFT JOIN (SELECT category_id, count(*) cnt FROM public.listings WHERE status = 'published' GROUP BY category_id) pc ON pc.category_id = c.id
  LEFT JOIN (SELECT category_id, count(*) cnt FROM public.services WHERE status = 'published' GROUP BY category_id) sc ON sc.category_id = c.id;

  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_loc_dist
  FROM (
    SELECT
      coalesce(st.country_code, s.country_code, 'NG') AS country_code,
      coalesce(co.name, 'Nigeria') AS country_name,
      count(DISTINCT l.id) AS listing_count,
      count(DISTINCT sv.id) AS service_count,
      count(DISTINCT st.id) AS storefront_count
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    LEFT JOIN public.countries co ON co.code = coalesce(st.country_code, s.country_code)
    LEFT JOIN public.listings l ON l.seller_id = s.id AND l.status = 'published'
    LEFT JOIN public.services sv ON sv.seller_id = s.id AND sv.status = 'published'
    WHERE s.status = 'active'
    GROUP BY 1, 2
    ORDER BY listing_count DESC, storefront_count DESC
    LIMIT 60
  ) x;

  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_subcity_dist
  FROM (
    SELECT
      coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), ''), 'Unspecified') AS city_name,
      coalesce(gl.name, NULL) AS locality_name,
      coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), ''), '') AS state_name,
      coalesce(l.location_country, st.country_code, 'NG') AS country_code,
      count(DISTINCT l.id)::int AS listing_count,
      count(DISTINCT l.id) FILTER (WHERE l.latitude IS NOT NULL AND l.longitude IS NOT NULL)::int AS pinned_count,
      count(DISTINCT st.id)::int AS storefront_count
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
    JOIN public.storefronts st ON st.seller_id = s.id
    LEFT JOIN public.geo_localities gl ON gl.id = l.location_locality_id
    WHERE l.status = 'published' AND l.quota_paused_at IS NULL
    GROUP BY 1, 2, 3, 4
    ORDER BY listing_count DESC, city_name ASC
    LIMIT 60
  ) x;

  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_missing_loc_items
  FROM (
    SELECT
      l.id, l.title, 'product'::text AS kind, st.display_name AS seller_name,
      ARRAY[
        CASE WHEN coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) IS NULL THEN 'City' ELSE NULL END,
        CASE WHEN coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) IS NULL THEN 'State' ELSE NULL END,
        CASE WHEN coalesce(l.location_country, st.country_code, s.country_code) IS NULL THEN 'Country' ELSE NULL END
      ]::text[] AS missing_fields
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    WHERE l.status = 'published'
      AND (coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) IS NULL OR coalesce(l.location_country, st.country_code, s.country_code) IS NULL)
    LIMIT 40
  ) x;

  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_invalid_tax_items
  FROM (
    SELECT l.id AS listing_id, l.title AS listing_title, st.display_name AS seller_name, sn.name AS seller_niche_name, cn.name AS category_niche_name
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.niches sn ON sn.id = s.niche_id
    JOIN public.categories c ON c.id = l.category_id
    JOIN public.niches cn ON cn.id = c.niche_id
    WHERE c.niche_id IS DISTINCT FROM s.niche_id
    LIMIT 60
  ) x;

  SELECT jsonb_build_object(
    'total_schedules', (SELECT count(*) FROM public.listing_refresh_schedules),
    'active_schedules', (SELECT count(*) FROM public.listing_refresh_schedules WHERE refresh_status = 'active'),
    'paused_schedules', (SELECT count(*) FROM public.listing_refresh_schedules WHERE refresh_status = 'paused'),
    'refreshes_last_24h', (SELECT count(*) FROM public.listing_refresh_events WHERE refreshed_at >= now() - interval '24 hours'),
    'refreshes_last_7d', (SELECT count(*) FROM public.listing_refresh_events WHERE refreshed_at >= now() - interval '7 days')
  ) INTO v_refresh_stats;

  SELECT jsonb_build_object(
    'total_active', (SELECT count(*) FROM public.seller_subscriptions WHERE status = 'active' AND (expires_at IS NULL OR expires_at > now())),
    'scheduled_cancellations', (SELECT count(*) FROM public.seller_subscriptions WHERE status = 'active' AND cancel_at_period_end = true),
    'expired_last_30d', (SELECT count(*) FROM public.seller_subscriptions WHERE (status = 'expired' OR (status = 'active' AND expires_at <= now())) AND (expires_at >= now() - interval '30 days'))
  ) INTO v_sub_summary;

  RETURN jsonb_build_object(
    'generated_at', now(),
    'category_distribution', v_cat_dist,
    'location_distribution', v_loc_dist,
    'subcity_distribution', v_subcity_dist,
    'active_localities_count', (SELECT count(*)::int FROM public.geo_localities WHERE is_active = true),
    'missing_locations', v_missing_loc_items,
    'taxonomy_mismatches', v_invalid_tax_items,
    'refresh_monitoring', v_refresh_stats,
    'subscription_summary', v_sub_summary,
    'missing_location_items', v_missing_loc_items,
    'invalid_taxonomy_items', v_invalid_tax_items,
    'subscription_health', v_sub_summary
  );
END;
$function$;
