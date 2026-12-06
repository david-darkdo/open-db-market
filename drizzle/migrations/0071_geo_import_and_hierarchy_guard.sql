-- 0071: Geography import conflict keys and hierarchy guard correction
DROP INDEX IF EXISTS public.regions_source_uq;
DROP INDEX IF EXISTS public.subregions_source_uq;
DROP INDEX IF EXISTS public.cities_source_uq;
DROP INDEX IF EXISTS public.geo_localities_source_uq;
DROP INDEX IF EXISTS public.geo_streets_source_uq;
CREATE UNIQUE INDEX IF NOT EXISTS regions_source_uq ON public.regions(source_name,source_id);
CREATE UNIQUE INDEX IF NOT EXISTS subregions_source_uq ON public.subregions(source_name,source_id);
CREATE UNIQUE INDEX IF NOT EXISTS cities_source_uq ON public.cities(source_name,source_id);
CREATE UNIQUE INDEX IF NOT EXISTS geo_localities_source_uq ON public.geo_localities(source_name,source_id);
CREATE UNIQUE INDEX IF NOT EXISTS geo_streets_source_uq ON public.geo_streets(source_name,source_id);
DO $$ BEGIN ALTER TABLE public.sellers ADD CONSTRAINT sellers_default_location_fk FOREIGN KEY(default_location_id) REFERENCES public.seller_locations(id) ON DELETE SET NULL; EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE OR REPLACE FUNCTION public.validate_marketplace_location_hierarchy()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_country text; v_region uuid; v_city uuid;
BEGIN
 IF TG_TABLE_NAME='sellers' THEN v_country:=NEW.country_code; v_region:=NEW.region_id; v_city:=NEW.city_id;
 ELSIF TG_TABLE_NAME='listings' THEN v_region:=NEW.location_region_id; v_city:=NEW.location_city_id; v_country:=coalesce(NEW.location_country,(SELECT r.country_code FROM public.regions r WHERE r.id=v_region));
 ELSIF TG_TABLE_NAME='services' THEN v_region:=NEW.region_id; v_city:=NEW.city_id; v_country:=coalesce(NEW.country_code,(SELECT r.country_code FROM public.regions r WHERE r.id=v_region)); END IF;
 IF v_region IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.regions r WHERE r.id=v_region AND r.country_code=upper(v_country)) THEN RAISE EXCEPTION 'LOCATION_REGION_COUNTRY_MISMATCH' USING ERRCODE='23514'; END IF;
 IF v_city IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.cities c WHERE c.id=v_city AND (v_region IS NULL OR c.region_id=v_region)) THEN RAISE EXCEPTION 'LOCATION_CITY_REGION_MISMATCH' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;