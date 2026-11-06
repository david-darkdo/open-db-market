-- Migration 0040: Phase 4E Global Location Intelligence & Hierarchical Directory
-- Subregions (LGAs / Districts / Counties), normalized hierarchy, and search RPCs

-- 1. Create subregions table for second-level administrative divisions (e.g., Nigerian LGAs)
CREATE TABLE IF NOT EXISTS public.subregions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  region_id uuid NOT NULL REFERENCES public.regions(id) ON DELETE CASCADE,
  name text NOT NULL,
  code text,
  type text NOT NULL DEFAULT 'lga',
  latitude numeric,
  longitude numeric,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(region_id, name)
);

CREATE INDEX IF NOT EXISTS idx_subregions_region_id ON public.subregions(region_id);
CREATE INDEX IF NOT EXISTS idx_subregions_name ON public.subregions(name);

ALTER TABLE public.subregions ENABLE ROW LEVEL SECURITY;
CREATE POLICY subregions_read ON public.subregions FOR SELECT TO anon, authenticated USING (true);
CREATE POLICY subregions_admin ON public.subregions FOR ALL TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());

GRANT SELECT ON public.subregions TO anon, authenticated;
GRANT ALL ON public.subregions TO service_role;

--> statement-breakpoint

-- 2. Add additive columns to countries, regions, and cities
ALTER TABLE public.countries ADD COLUMN IF NOT EXISTS continent text;
ALTER TABLE public.countries ADD COLUMN IF NOT EXISTS region_name text;
ALTER TABLE public.countries ADD COLUMN IF NOT EXISTS latitude numeric;
ALTER TABLE public.countries ADD COLUMN IF NOT EXISTS longitude numeric;

ALTER TABLE public.cities ADD COLUMN IF NOT EXISTS subregion_id uuid REFERENCES public.subregions(id) ON DELETE SET NULL;
ALTER TABLE public.cities ADD COLUMN IF NOT EXISTS is_approximate boolean NOT NULL DEFAULT false;
ALTER TABLE public.cities ADD COLUMN IF NOT EXISTS aliases text[] DEFAULT '{}';
ALTER TABLE public.cities ADD COLUMN IF NOT EXISTS data_source text DEFAULT 'seed';

CREATE INDEX IF NOT EXISTS idx_cities_subregion ON public.cities(subregion_id);
CREATE INDEX IF NOT EXISTS idx_cities_name_lower ON public.cities(lower(name));

--> statement-breakpoint

-- 3. Unified Location Search RPC (search_locations_v2)
-- Searches across countries, regions (states), subregions (LGAs), and cities/towns
CREATE OR REPLACE FUNCTION public.search_locations_v2(
  p_query text,
  p_country_code text DEFAULT NULL,
  p_region_id uuid DEFAULT NULL,
  p_limit int DEFAULT 20
)
RETURNS TABLE (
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
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  WITH clean_query AS (
    SELECT btrim(lower(coalesce(p_query, ''))) AS q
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
      AND (p_country_code IS NULL OR co.code = p_country_code)
      AND (p_region_id IS NULL OR r.id = p_region_id)
    ORDER BY priority, c.name
    LIMIT p_limit
  ),
  matched_subregions AS (
    SELECT
      sr.id,
      sr.name,
      'lga'::text AS location_type,
      sr.name || ' (LGA), ' || r.name || ', ' || co.name AS display_name,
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
      AND (p_country_code IS NULL OR co.code = p_country_code)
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
      NULL::numeric AS latitude,
      NULL::numeric AS longitude,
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
      AND (p_country_code IS NULL OR co.code = p_country_code)
      AND (p_region_id IS NULL OR r.id = p_region_id)
    ORDER BY priority, r.name
    LIMIT p_limit
  )
  SELECT
    id, name, location_type, display_name, country_code, country_name,
    region_id, region_name, subregion_id, subregion_name, latitude, longitude, is_approximate
  FROM (
    SELECT * FROM matched_cities
    UNION ALL
    SELECT * FROM matched_subregions
    UNION ALL
    SELECT * FROM matched_regions
  ) combined
  ORDER BY priority, name
  LIMIT p_limit;
$$;

GRANT EXECUTE ON FUNCTION public.search_locations_v2(text, text, uuid, int) TO anon, authenticated;

--> statement-breakpoint

-- 4. Fast helper RPCs for hierarchical dropdowns
CREATE OR REPLACE FUNCTION public.list_countries_v2()
RETURNS TABLE (
  code text,
  name text,
  currency_code text,
  phone_code text,
  continent text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT code, name, currency_code, phone_code, continent
  FROM public.countries
  WHERE is_active = true
  ORDER BY
    CASE WHEN code = 'NG' THEN 0 WHEN continent = 'Africa' THEN 1 ELSE 2 END,
    name ASC;
$$;

GRANT EXECUTE ON FUNCTION public.list_countries_v2() TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.list_regions_v2(p_country_code text)
RETURNS TABLE (
  id uuid,
  country_code text,
  code text,
  name text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT id, country_code, code, name
  FROM public.regions
  WHERE country_code = p_country_code
  ORDER BY name ASC;
$$;

GRANT EXECUTE ON FUNCTION public.list_regions_v2(text) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.list_subregions_v2(p_region_id uuid)
RETURNS TABLE (
  id uuid,
  region_id uuid,
  code text,
  name text,
  type text,
  latitude numeric,
  longitude numeric
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT id, region_id, code, name, type, latitude, longitude
  FROM public.subregions
  WHERE region_id = p_region_id
  ORDER BY name ASC;
$$;

GRANT EXECUTE ON FUNCTION public.list_subregions_v2(uuid) TO anon, authenticated;
