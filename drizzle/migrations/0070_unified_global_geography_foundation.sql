-- 0070: Unified global geography foundation (additive; preserves legacy text and IDs)
-- Existing countries/regions/subregions/cities remain the canonical hierarchy.
-- GeoNames is the primary gazetteer source; street/address data is intentionally separate.

ALTER TABLE public.countries
  ADD COLUMN IF NOT EXISTS iso_alpha3 text,
  ADD COLUMN IF NOT EXISTS iso_numeric text,
  ADD COLUMN IF NOT EXISTS dialing_code text,
  ADD COLUMN IF NOT EXISTS default_language text,
  ADD COLUMN IF NOT EXISTS aliases text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS bbox jsonb,
  ADD COLUMN IF NOT EXISTS source_name text,
  ADD COLUMN IF NOT EXISTS source_id text,
  ADD COLUMN IF NOT EXISTS source_updated_at timestamptz;
UPDATE public.countries SET iso_alpha3 = coalesce(iso_alpha3, code) WHERE iso_alpha3 IS NULL;
CREATE UNIQUE INDEX IF NOT EXISTS countries_iso_alpha3_uq ON public.countries(iso_alpha3) WHERE iso_alpha3 IS NOT NULL;
CREATE INDEX IF NOT EXISTS countries_name_search_idx ON public.countries(lower(name));

ALTER TABLE public.regions
  ADD COLUMN IF NOT EXISTS admin_level smallint NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS admin_label text NOT NULL DEFAULT 'State / Province / Region',
  ADD COLUMN IF NOT EXISTS latitude numeric,
  ADD COLUMN IF NOT EXISTS longitude numeric,
  ADD COLUMN IF NOT EXISTS aliases text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS source_name text,
  ADD COLUMN IF NOT EXISTS source_id text,
  ADD COLUMN IF NOT EXISTS source_updated_at timestamptz,
  ADD COLUMN IF NOT EXISTS bbox jsonb;
ALTER TABLE public.subregions
  ADD COLUMN IF NOT EXISTS admin_level smallint NOT NULL DEFAULT 2,
  ADD COLUMN IF NOT EXISTS admin_label text NOT NULL DEFAULT 'District / County / LGA',
  ADD COLUMN IF NOT EXISTS aliases text[] NOT NULL DEFAULT '{}',
  ADD COLUMN IF NOT EXISTS source_name text,
  ADD COLUMN IF NOT EXISTS source_id text,
  ADD COLUMN IF NOT EXISTS source_updated_at timestamptz,
  ADD COLUMN IF NOT EXISTS bbox jsonb;
ALTER TABLE public.cities
  ADD COLUMN IF NOT EXISTS source_id text,
  ADD COLUMN IF NOT EXISTS source_name text,
  ADD COLUMN IF NOT EXISTS feature_code text,
  ADD COLUMN IF NOT EXISTS population bigint,
  ADD COLUMN IF NOT EXISTS timezone text,
  ADD COLUMN IF NOT EXISTS source_updated_at timestamptz,
  ADD COLUMN IF NOT EXISTS bbox jsonb;
CREATE UNIQUE INDEX IF NOT EXISTS regions_source_uq ON public.regions(source_name,source_id) WHERE source_name IS NOT NULL AND source_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS subregions_source_uq ON public.subregions(source_name,source_id) WHERE source_name IS NOT NULL AND source_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS cities_source_uq ON public.cities(source_name,source_id) WHERE source_name IS NOT NULL AND source_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS regions_country_name_idx ON public.regions(country_code,lower(name));
CREATE INDEX IF NOT EXISTS cities_region_name_idx ON public.cities(region_id,lower(name));
CREATE INDEX IF NOT EXISTS cities_lat_lng_idx ON public.cities(latitude,longitude) WHERE latitude IS NOT NULL AND longitude IS NOT NULL;
CREATE INDEX IF NOT EXISTS cities_subregion_name_idx ON public.cities(subregion_id,lower(name));

CREATE TABLE IF NOT EXISTS public.geo_localities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), city_id uuid NOT NULL REFERENCES public.cities(id) ON DELETE CASCADE,
  name text NOT NULL, locality_type text NOT NULL DEFAULT 'neighbourhood', aliases text[] NOT NULL DEFAULT '{}',
  latitude numeric, longitude numeric, source_name text, source_id text, source_updated_at timestamptz,
  is_active boolean NOT NULL DEFAULT true, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT geo_localities_latitude_ck CHECK(latitude IS NULL OR latitude BETWEEN -90 AND 90),
  CONSTRAINT geo_localities_longitude_ck CHECK(longitude IS NULL OR longitude BETWEEN -180 AND 180)
);
CREATE UNIQUE INDEX IF NOT EXISTS geo_localities_source_uq ON public.geo_localities(source_name,source_id) WHERE source_name IS NOT NULL AND source_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS geo_localities_city_name_uq ON public.geo_localities(city_id,lower(name));
CREATE INDEX IF NOT EXISTS geo_localities_city_name_idx ON public.geo_localities(city_id,lower(name));

CREATE TABLE IF NOT EXISTS public.geo_streets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), locality_id uuid REFERENCES public.geo_localities(id) ON DELETE SET NULL,
  city_id uuid NOT NULL REFERENCES public.cities(id) ON DELETE CASCADE, name text NOT NULL, aliases text[] NOT NULL DEFAULT '{}',
  source_name text, source_id text, source_updated_at timestamptz, created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX IF NOT EXISTS geo_streets_source_uq ON public.geo_streets(source_name,source_id) WHERE source_name IS NOT NULL AND source_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS geo_streets_city_name_idx ON public.geo_streets(city_id,lower(name));
CREATE TABLE IF NOT EXISTS public.geo_dataset_imports (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), source_name text NOT NULL, source_version text,
  imported_at timestamptz NOT NULL DEFAULT now(), countries_upserted integer NOT NULL DEFAULT 0,
  regions_upserted integer NOT NULL DEFAULT 0, subregions_upserted integer NOT NULL DEFAULT 0,
  cities_upserted integer NOT NULL DEFAULT 0, status text NOT NULL DEFAULT 'completed', details jsonb NOT NULL DEFAULT '{}'::jsonb
);

ALTER TABLE public.sellers ADD COLUMN IF NOT EXISTS default_location_id uuid;
CREATE TABLE IF NOT EXISTS public.seller_locations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  label text NOT NULL DEFAULT 'Main location', country_code text NOT NULL REFERENCES public.countries(code),
  region_id uuid REFERENCES public.regions(id), city_id uuid REFERENCES public.cities(id),
  locality_id uuid REFERENCES public.geo_localities(id), street_id uuid REFERENCES public.geo_streets(id),
  address_line text, latitude numeric, longitude numeric, location_precision text NOT NULL DEFAULT 'approximate_city',
  is_default boolean NOT NULL DEFAULT false, is_public boolean NOT NULL DEFAULT false, is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT seller_locations_latitude_ck CHECK(latitude IS NULL OR latitude BETWEEN -90 AND 90),
  CONSTRAINT seller_locations_longitude_ck CHECK(longitude IS NULL OR longitude BETWEEN -180 AND 180)
);
CREATE INDEX IF NOT EXISTS seller_locations_seller_idx ON public.seller_locations(seller_id,is_active);
CREATE UNIQUE INDEX IF NOT EXISTS seller_locations_one_default_idx ON public.seller_locations(seller_id) WHERE is_default AND is_active;
ALTER TABLE public.sellers ADD CONSTRAINT sellers_default_location_fk FOREIGN KEY(default_location_id) REFERENCES public.seller_locations(id) ON DELETE SET NULL;

ALTER TABLE public.listings ADD COLUMN IF NOT EXISTS location_locality_id uuid REFERENCES public.geo_localities(id),
  ADD COLUMN IF NOT EXISTS seller_location_id uuid REFERENCES public.seller_locations(id), ADD COLUMN IF NOT EXISTS availability_radius_km numeric;
ALTER TABLE public.services ADD COLUMN IF NOT EXISTS region_id uuid REFERENCES public.regions(id),
  ADD COLUMN IF NOT EXISTS city_id uuid REFERENCES public.cities(id), ADD COLUMN IF NOT EXISTS locality_id uuid REFERENCES public.geo_localities(id),
  ADD COLUMN IF NOT EXISTS seller_location_id uuid REFERENCES public.seller_locations(id),
  ADD COLUMN IF NOT EXISTS location_mode text NOT NULL DEFAULT 'provider_location', ADD COLUMN IF NOT EXISTS availability_radius_km numeric,
  ADD CONSTRAINT services_location_mode_ck CHECK(location_mode IN ('provider_location','customer_location','service_radius','selected_areas','remote'));
CREATE TABLE IF NOT EXISTS public.listing_locations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), listing_id uuid NOT NULL REFERENCES public.listings(id) ON DELETE CASCADE,
  seller_location_id uuid REFERENCES public.seller_locations(id) ON DELETE SET NULL, country_code text NOT NULL REFERENCES public.countries(code),
  region_id uuid REFERENCES public.regions(id), city_id uuid REFERENCES public.cities(id), locality_id uuid REFERENCES public.geo_localities(id),
  latitude numeric, longitude numeric, is_primary boolean NOT NULL DEFAULT false, is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS listing_locations_listing_idx ON public.listing_locations(listing_id,is_active);
CREATE INDEX IF NOT EXISTS listing_locations_city_idx ON public.listing_locations(city_id,is_active);
CREATE TABLE IF NOT EXISTS public.service_locations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(), service_id uuid NOT NULL REFERENCES public.services(id) ON DELETE CASCADE,
  seller_location_id uuid REFERENCES public.seller_locations(id) ON DELETE SET NULL, country_code text REFERENCES public.countries(code),
  region_id uuid REFERENCES public.regions(id), city_id uuid REFERENCES public.cities(id), locality_id uuid REFERENCES public.geo_localities(id),
  latitude numeric, longitude numeric, radius_km numeric, created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT service_locations_radius_ck CHECK(radius_km IS NULL OR radius_km > 0)
);
CREATE INDEX IF NOT EXISTS service_locations_service_idx ON public.service_locations(service_id);
CREATE INDEX IF NOT EXISTS service_locations_city_idx ON public.service_locations(city_id);

CREATE TABLE IF NOT EXISTS public.user_location_preferences (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE, country_code text REFERENCES public.countries(code),
  region_id uuid REFERENCES public.regions(id), city_id uuid REFERENCES public.cities(id), locality_id uuid REFERENCES public.geo_localities(id),
  latitude numeric, longitude numeric, location_source text NOT NULL DEFAULT 'manual', location_precision text NOT NULL DEFAULT 'city',
  share_precise_location boolean NOT NULL DEFAULT false, updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT user_location_source_ck CHECK(location_source IN ('manual','browser_gps','profile')),
  CONSTRAINT user_location_latitude_ck CHECK(latitude IS NULL OR latitude BETWEEN -90 AND 90),
  CONSTRAINT user_location_longitude_ck CHECK(longitude IS NULL OR longitude BETWEEN -180 AND 180)
);
ALTER TABLE public.notification_preferences ADD COLUMN IF NOT EXISTS preferred_region_id uuid REFERENCES public.regions(id),
  ADD COLUMN IF NOT EXISTS preferred_city_id uuid REFERENCES public.cities(id), ADD COLUMN IF NOT EXISTS preferred_locality_id uuid REFERENCES public.geo_localities(id);
ALTER TABLE public.push_campaigns ADD COLUMN IF NOT EXISTS target_region_id uuid REFERENCES public.regions(id),
  ADD COLUMN IF NOT EXISTS target_city_id uuid REFERENCES public.cities(id), ADD COLUMN IF NOT EXISTS target_locality_id uuid REFERENCES public.geo_localities(id),
  ADD COLUMN IF NOT EXISTS target_latitude numeric, ADD COLUMN IF NOT EXISTS target_longitude numeric, ADD COLUMN IF NOT EXISTS target_radius_km numeric,
  ADD CONSTRAINT push_campaigns_target_radius_ck CHECK(target_radius_km IS NULL OR target_radius_km > 0);

ALTER TABLE public.user_location_preferences ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS user_location_preferences_owner_select ON public.user_location_preferences;
CREATE POLICY user_location_preferences_owner_select ON public.user_location_preferences FOR SELECT TO authenticated USING((select auth.uid())=user_id);
DROP POLICY IF EXISTS user_location_preferences_owner_insert ON public.user_location_preferences;
CREATE POLICY user_location_preferences_owner_insert ON public.user_location_preferences FOR INSERT TO authenticated WITH CHECK((select auth.uid())=user_id);
DROP POLICY IF EXISTS user_location_preferences_owner_update ON public.user_location_preferences;
CREATE POLICY user_location_preferences_owner_update ON public.user_location_preferences FOR UPDATE TO authenticated USING((select auth.uid())=user_id) WITH CHECK((select auth.uid())=user_id);
GRANT SELECT,INSERT,UPDATE,DELETE ON public.user_location_preferences TO authenticated;
GRANT ALL ON public.user_location_preferences TO service_role;

ALTER TABLE public.seller_locations ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS seller_locations_public_select ON public.seller_locations;
CREATE POLICY seller_locations_public_select ON public.seller_locations FOR SELECT TO anon,authenticated USING(is_active AND is_public);
DROP POLICY IF EXISTS seller_locations_owner_all ON public.seller_locations;
CREATE POLICY seller_locations_owner_all ON public.seller_locations FOR ALL TO authenticated
  USING(EXISTS(SELECT 1 FROM public.sellers s WHERE s.id=seller_id AND s.owner_id=(select auth.uid())))
  WITH CHECK(EXISTS(SELECT 1 FROM public.sellers s WHERE s.id=seller_id AND s.owner_id=(select auth.uid())));
GRANT SELECT ON public.seller_locations TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.seller_locations TO authenticated;
GRANT ALL ON public.seller_locations TO service_role;

ALTER TABLE public.geo_localities ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS geo_localities_public_select ON public.geo_localities;
CREATE POLICY geo_localities_public_select ON public.geo_localities FOR SELECT TO anon,authenticated USING(is_active);
DROP POLICY IF EXISTS geo_localities_admin_write ON public.geo_localities;
CREATE POLICY geo_localities_admin_write ON public.geo_localities FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
GRANT SELECT ON public.geo_localities TO anon,authenticated; GRANT ALL ON public.geo_localities TO service_role;
ALTER TABLE public.geo_streets ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS geo_streets_public_select ON public.geo_streets;
CREATE POLICY geo_streets_public_select ON public.geo_streets FOR SELECT TO anon,authenticated USING(true);
DROP POLICY IF EXISTS geo_streets_admin_write ON public.geo_streets;
CREATE POLICY geo_streets_admin_write ON public.geo_streets FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
GRANT SELECT ON public.geo_streets TO anon,authenticated; GRANT ALL ON public.geo_streets TO service_role;
ALTER TABLE public.geo_dataset_imports ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS geo_dataset_imports_admin_select ON public.geo_dataset_imports;
CREATE POLICY geo_dataset_imports_admin_select ON public.geo_dataset_imports FOR SELECT TO authenticated USING(public.is_admin());
GRANT SELECT ON public.geo_dataset_imports TO authenticated; GRANT ALL ON public.geo_dataset_imports TO service_role;

CREATE OR REPLACE FUNCTION public.validate_marketplace_location_hierarchy()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_country text; v_region uuid; v_city uuid;
BEGIN
 IF TG_TABLE_NAME='sellers' THEN v_country:=NEW.country_code; v_region:=NEW.region_id; v_city:=NEW.city_id;
 ELSIF TG_TABLE_NAME='listings' THEN v_country:=NEW.location_country; v_region:=NEW.location_region_id; v_city:=NEW.location_city_id;
 ELSE v_country:=NEW.country_code; v_region:=NEW.region_id; v_city:=NEW.city_id; END IF;
 IF v_region IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.regions r WHERE r.id=v_region AND r.country_code=upper(v_country))
 THEN RAISE EXCEPTION 'LOCATION_REGION_COUNTRY_MISMATCH' USING ERRCODE='23514'; END IF;
 IF v_city IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.cities c WHERE c.id=v_city AND (v_region IS NULL OR c.region_id=v_region))
 THEN RAISE EXCEPTION 'LOCATION_CITY_REGION_MISMATCH' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS sellers_location_hierarchy_guard ON public.sellers;
CREATE TRIGGER sellers_location_hierarchy_guard BEFORE INSERT OR UPDATE OF country_code,region_id,city_id ON public.sellers FOR EACH ROW EXECUTE FUNCTION public.validate_marketplace_location_hierarchy();
DROP TRIGGER IF EXISTS listings_location_hierarchy_guard ON public.listings;
CREATE TRIGGER listings_location_hierarchy_guard BEFORE INSERT OR UPDATE OF location_country,location_region_id,location_city_id ON public.listings FOR EACH ROW EXECUTE FUNCTION public.validate_marketplace_location_hierarchy();
DROP TRIGGER IF EXISTS services_location_hierarchy_guard ON public.services;
CREATE TRIGGER services_location_hierarchy_guard BEFORE INSERT OR UPDATE OF country_code,region_id,city_id ON public.services FOR EACH ROW EXECUTE FUNCTION public.validate_marketplace_location_hierarchy();

CREATE OR REPLACE FUNCTION public.geo_list_countries(p_query text DEFAULT NULL,p_limit integer DEFAULT 250,p_offset integer DEFAULT 0)
RETURNS TABLE(code text,name text,iso_alpha3 text,iso_numeric text,dialing_code text,currency_code text,default_language text,continent text,latitude numeric,longitude numeric)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public AS $$
 SELECT c.code,c.name,c.iso_alpha3,c.iso_numeric,coalesce(c.dialing_code,c.phone_code),c.currency_code,c.default_language,c.continent,c.latitude,c.longitude
 FROM public.countries c WHERE c.is_active AND
 (nullif(btrim(p_query),'') IS NULL OR lower(c.name) LIKE '%'||lower(btrim(p_query))||'%' OR c.code ILIKE btrim(p_query) OR c.iso_alpha3 ILIKE btrim(p_query)
 OR EXISTS(SELECT 1 FROM unnest(c.aliases) a WHERE lower(a) LIKE '%'||lower(btrim(p_query))||'%'))
 ORDER BY c.name LIMIT least(greatest(coalesce(p_limit,250),1),250) OFFSET greatest(coalesce(p_offset,0),0)
$$;
GRANT EXECUTE ON FUNCTION public.geo_list_countries(text,integer,integer) TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.geo_list_regions(p_country_code text,p_query text DEFAULT NULL,p_limit integer DEFAULT 100,p_offset integer DEFAULT 0)
RETURNS TABLE(id uuid,country_code text,code text,name text,admin_level smallint,admin_label text,latitude numeric,longitude numeric)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public AS $$
 SELECT r.id,r.country_code,r.code,r.name,r.admin_level,r.admin_label,r.latitude,r.longitude FROM public.regions r
 WHERE r.country_code=upper(p_country_code) AND (nullif(btrim(p_query),'') IS NULL OR lower(r.name) LIKE '%'||lower(btrim(p_query))||'%' OR EXISTS(SELECT 1 FROM unnest(r.aliases) a WHERE lower(a) LIKE '%'||lower(btrim(p_query))||'%'))
 ORDER BY r.name LIMIT least(greatest(coalesce(p_limit,100),1),250) OFFSET greatest(coalesce(p_offset,0),0)
$$;
GRANT EXECUTE ON FUNCTION public.geo_list_regions(text,text,integer,integer) TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.geo_list_cities(p_region_id uuid,p_query text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0)
RETURNS TABLE(id uuid,region_id uuid,subregion_id uuid,name text,latitude numeric,longitude numeric,is_approximate boolean,aliases text[],population bigint)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public AS $$
 SELECT c.id,c.region_id,c.subregion_id,c.name,c.latitude,c.longitude,c.is_approximate,c.aliases,c.population FROM public.cities c
 WHERE c.region_id=p_region_id AND (nullif(btrim(p_query),'') IS NULL OR lower(c.name) LIKE '%'||lower(btrim(p_query))||'%' OR EXISTS(SELECT 1 FROM unnest(c.aliases) a WHERE lower(a) LIKE '%'||lower(btrim(p_query))||'%'))
 ORDER BY c.name LIMIT least(greatest(coalesce(p_limit,50),1),100) OFFSET greatest(coalesce(p_offset,0),0)
$$;
GRANT EXECUTE ON FUNCTION public.geo_list_cities(uuid,text,integer,integer) TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.geo_list_localities(p_city_id uuid,p_query text DEFAULT NULL,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0)
RETURNS TABLE(id uuid,city_id uuid,name text,locality_type text,latitude numeric,longitude numeric,aliases text[])
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public AS $$
 SELECT l.id,l.city_id,l.name,l.locality_type,l.latitude,l.longitude,l.aliases FROM public.geo_localities l
 WHERE l.city_id=p_city_id AND l.is_active AND (nullif(btrim(p_query),'') IS NULL OR lower(l.name) LIKE '%'||lower(btrim(p_query))||'%' OR EXISTS(SELECT 1 FROM unnest(l.aliases) a WHERE lower(a) LIKE '%'||lower(btrim(p_query))||'%'))
 ORDER BY l.name LIMIT least(greatest(coalesce(p_limit,50),1),100) OFFSET greatest(coalesce(p_offset,0),0)
$$;
GRANT EXECUTE ON FUNCTION public.geo_list_localities(uuid,text,integer,integer) TO anon,authenticated;
CREATE OR REPLACE FUNCTION public.geo_nearest_city(p_lat numeric,p_lng numeric,p_radius_km numeric DEFAULT 100)
RETURNS TABLE(id uuid,name text,region_id uuid,country_code text,latitude numeric,longitude numeric,distance_km numeric)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=public AS $$
 SELECT c.id,c.name,c.region_id,r.country_code,c.latitude,c.longitude,
 (6371*acos(least(1,greatest(-1,cos(radians(p_lat::double precision))*cos(radians(c.latitude::double precision))*cos(radians(c.longitude::double precision)-radians(p_lng::double precision))+sin(radians(p_lat::double precision))*sin(radians(c.latitude::double precision))))))::numeric AS distance_km
 FROM public.cities c JOIN public.regions r ON r.id=c.region_id
 WHERE p_lat BETWEEN -90 AND 90 AND p_lng BETWEEN -180 AND 180 AND c.latitude IS NOT NULL AND c.longitude IS NOT NULL
 AND c.latitude BETWEEN p_lat-(coalesce(p_radius_km,100)/110.574) AND p_lat+(coalesce(p_radius_km,100)/110.574)
 AND c.longitude BETWEEN p_lng-(coalesce(p_radius_km,100)/(111.320*greatest(0.01,cos(radians(p_lat::double precision))))) AND p_lng+(coalesce(p_radius_km,100)/(111.320*greatest(0.01,cos(radians(p_lat::double precision)))))
 ORDER BY distance_km LIMIT 1
$$;
GRANT EXECUTE ON FUNCTION public.geo_nearest_city(numeric,numeric,numeric) TO anon,authenticated;

COMMENT ON TABLE public.geo_localities IS 'Canonical locality, district and neighbourhood records from GeoNames or vetted national datasets.';
COMMENT ON TABLE public.geo_streets IS 'Optional street gazetteer; populated only from licensed, maintained street datasets.';
COMMENT ON TABLE public.seller_locations IS 'Seller-owned operating locations/branches; exact coordinates remain private unless explicitly public.';
COMMENT ON TABLE public.user_location_preferences IS 'Private selected or consented device location; precise coordinates are never exposed by public marketplace queries.';
COMMENT ON TABLE public.geo_dataset_imports IS 'Audit history for repeatable, source-attributed geographic data imports.';
