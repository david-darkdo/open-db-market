-- 0074: Link seller, listing and service records to canonical operating locations. Approximate city-centre coordinates are labelled as such; no street address or precise GPS is invented.
CREATE UNIQUE INDEX IF NOT EXISTS listing_locations_listing_branch_uq ON public.listing_locations(listing_id,seller_location_id) WHERE seller_location_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS service_locations_service_branch_uq ON public.service_locations(service_id,seller_location_id) WHERE seller_location_id IS NOT NULL;
INSERT INTO public.seller_locations(seller_id,label,country_code,region_id,city_id,latitude,longitude,location_precision,is_default,is_public,is_active)
SELECT s.id,'Main location',s.country_code,s.region_id,s.city_id,c.latitude,c.longitude,'approximate_city',true,false,true
FROM public.sellers s JOIN public.cities c ON c.id=s.city_id AND c.region_id=s.region_id JOIN public.regions r ON r.id=s.region_id AND r.country_code=s.country_code
WHERE s.default_location_id IS NULL AND NOT EXISTS(SELECT 1 FROM public.seller_locations sl WHERE sl.seller_id=s.id AND sl.is_default AND sl.is_active);
UPDATE public.sellers s SET default_location_id=sl.id FROM public.seller_locations sl WHERE sl.seller_id=s.id AND sl.is_default AND sl.is_active AND s.default_location_id IS NULL;
UPDATE public.listings l SET seller_location_id=sl.id,latitude=coalesce(l.latitude,c.latitude),longitude=coalesce(l.longitude,c.longitude),
location_precision=CASE WHEN l.latitude IS NULL OR l.longitude IS NULL THEN 'approximate_city' ELSE l.location_precision END
FROM public.sellers s JOIN public.seller_locations sl ON sl.id=s.default_location_id AND sl.is_active JOIN public.cities c ON c.id=sl.city_id
WHERE l.seller_id=s.id AND l.seller_location_id IS NULL AND l.location_city_id=sl.city_id AND l.location_region_id=sl.region_id AND l.location_country=sl.country_code;
INSERT INTO public.listing_locations(listing_id,seller_location_id,country_code,region_id,city_id,latitude,longitude,is_primary,is_active)
SELECT l.id,sl.id,sl.country_code,l.location_region_id,l.location_city_id,coalesce(l.latitude,c.latitude),coalesce(l.longitude,c.longitude),true,true
FROM public.listings l JOIN public.seller_locations sl ON sl.id=l.seller_location_id LEFT JOIN public.cities c ON c.id=l.location_city_id
WHERE NOT EXISTS(SELECT 1 FROM public.listing_locations ll WHERE ll.listing_id=l.id AND ll.seller_location_id=sl.id) ON CONFLICT DO NOTHING;
UPDATE public.services sv SET region_id=coalesce(sv.region_id,s.region_id),city_id=coalesce(sv.city_id,s.city_id),seller_location_id=coalesce(sv.seller_location_id,sl.id),
latitude=coalesce(sv.latitude,c.latitude),longitude=coalesce(sv.longitude,c.longitude),
location_precision=CASE WHEN sv.latitude IS NULL OR sv.longitude IS NULL THEN 'approximate_city' ELSE sv.location_precision END
FROM public.sellers s JOIN public.seller_locations sl ON sl.id=s.default_location_id AND sl.is_active JOIN public.cities c ON c.id=sl.city_id JOIN public.regions r ON r.id=sl.region_id
WHERE sv.seller_id=s.id AND sv.location_mode='provider_location' AND (sv.city IS NULL OR lower(sv.city)=lower(c.name))
AND (sv.state IS NULL OR lower(sv.state)=lower(r.name)) AND (sv.country_code IS NULL OR sv.country_code=s.country_code);
INSERT INTO public.service_locations(service_id,seller_location_id,country_code,region_id,city_id,latitude,longitude)
SELECT sv.id,sl.id,sl.country_code,sl.region_id,sl.city_id,sl.latitude,sl.longitude FROM public.services sv JOIN public.seller_locations sl ON sl.id=sv.seller_location_id
WHERE sv.location_mode='provider_location' AND NOT EXISTS(SELECT 1 FROM public.service_locations x WHERE x.service_id=sv.id AND x.seller_location_id=sl.id) ON CONFLICT DO NOTHING;
ALTER TABLE public.listing_locations ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS listing_locations_owner_all ON public.listing_locations;
CREATE POLICY listing_locations_owner_all ON public.listing_locations FOR ALL TO authenticated
USING(EXISTS(SELECT 1 FROM public.listings l JOIN public.sellers s ON s.id=l.seller_id WHERE l.id=listing_id AND s.owner_id=(select auth.uid())))
WITH CHECK(EXISTS(SELECT 1 FROM public.listings l JOIN public.sellers s ON s.id=l.seller_id WHERE l.id=listing_id AND s.owner_id=(select auth.uid())));
GRANT SELECT,INSERT,UPDATE,DELETE ON public.listing_locations TO authenticated; GRANT ALL ON public.listing_locations TO service_role;
ALTER TABLE public.service_locations ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS service_locations_owner_all ON public.service_locations;
CREATE POLICY service_locations_owner_all ON public.service_locations FOR ALL TO authenticated
USING(EXISTS(SELECT 1 FROM public.services sv JOIN public.sellers s ON s.id=sv.seller_id WHERE sv.id=service_id AND s.owner_id=(select auth.uid())))
WITH CHECK(EXISTS(SELECT 1 FROM public.services sv JOIN public.sellers s ON s.id=sv.seller_id WHERE sv.id=service_id AND s.owner_id=(select auth.uid())));
GRANT SELECT,INSERT,UPDATE,DELETE ON public.service_locations TO authenticated; GRANT ALL ON public.service_locations TO service_role;

CREATE OR REPLACE FUNCTION public.create_default_seller_location()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_location_id uuid;
BEGIN
  IF NEW.default_location_id IS NOT NULL OR NEW.country_code IS NULL OR NEW.region_id IS NULL OR NEW.city_id IS NULL THEN RETURN NEW; END IF;
  INSERT INTO public.seller_locations(seller_id,label,country_code,region_id,city_id,latitude,longitude,location_precision,is_default,is_public,is_active)
  SELECT NEW.id,'Main location',NEW.country_code,NEW.region_id,NEW.city_id,c.latitude,c.longitude,'approximate_city',true,false,true
  FROM public.cities c JOIN public.regions r ON r.id=c.region_id
  WHERE c.id=NEW.city_id AND c.region_id=NEW.region_id AND r.country_code=NEW.country_code
  RETURNING id INTO v_location_id;
  IF v_location_id IS NOT NULL THEN UPDATE public.sellers SET default_location_id=v_location_id WHERE id=NEW.id; END IF;
  RETURN NEW;
END $function$


CREATE OR REPLACE FUNCTION public.inherit_listing_seller_location()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
DECLARE v_location public.seller_locations; v_city public.cities;
BEGIN
  IF NEW.seller_location_id IS NULL THEN
    SELECT * INTO v_location FROM public.seller_locations WHERE seller_id=NEW.seller_id AND is_default AND is_active LIMIT 1;
    IF v_location.id IS NOT NULL AND NEW.location_city_id=v_location.city_id AND NEW.location_region_id=v_location.region_id THEN NEW.seller_location_id:=v_location.id; END IF;
  END IF;
  IF NEW.location_city_id IS NOT NULL AND (NEW.latitude IS NULL OR NEW.longitude IS NULL) THEN
    SELECT * INTO v_city FROM public.cities WHERE id=NEW.location_city_id;
    IF v_city.id IS NOT NULL THEN NEW.latitude:=coalesce(NEW.latitude,v_city.latitude); NEW.longitude:=coalesce(NEW.longitude,v_city.longitude); NEW.location_precision:='approximate_city'; END IF;
  END IF;
  RETURN NEW;
END $function$


CREATE OR REPLACE FUNCTION public.inherit_service_seller_location()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
DECLARE v_location public.seller_locations; v_city public.cities;
BEGIN
  IF NEW.location_mode='provider_location' THEN
    SELECT * INTO v_location FROM public.seller_locations WHERE seller_id=NEW.seller_id AND is_default AND is_active LIMIT 1;
    IF v_location.id IS NOT NULL THEN
      NEW.seller_location_id:=coalesce(NEW.seller_location_id,v_location.id);
      NEW.country_code:=coalesce(NEW.country_code,v_location.country_code);
      NEW.region_id:=coalesce(NEW.region_id,v_location.region_id);
      NEW.city_id:=coalesce(NEW.city_id,v_location.city_id);
    END IF;
  END IF;
  IF NEW.city_id IS NOT NULL AND (NEW.latitude IS NULL OR NEW.longitude IS NULL) THEN
    SELECT * INTO v_city FROM public.cities WHERE id=NEW.city_id;
    IF v_city.id IS NOT NULL THEN NEW.latitude:=coalesce(NEW.latitude,v_city.latitude); NEW.longitude:=coalesce(NEW.longitude,v_city.longitude); NEW.location_precision:='approximate_city'; END IF;
  END IF;
  RETURN NEW;
END $function$


DROP TRIGGER IF EXISTS sellers_create_default_location ON public.sellers;
CREATE TRIGGER sellers_create_default_location AFTER INSERT ON public.sellers FOR EACH ROW EXECUTE FUNCTION public.create_default_seller_location();
DROP TRIGGER IF EXISTS listings_inherit_seller_location ON public.listings;
CREATE TRIGGER listings_inherit_seller_location BEFORE INSERT OR UPDATE OF seller_id,location_country,location_region_id,location_city_id,seller_location_id,latitude,longitude ON public.listings FOR EACH ROW EXECUTE FUNCTION public.inherit_listing_seller_location();
DROP TRIGGER IF EXISTS services_inherit_seller_location ON public.services;
CREATE TRIGGER services_inherit_seller_location BEFORE INSERT OR UPDATE OF seller_id,location_mode,country_code,region_id,city_id,seller_location_id,latitude,longitude ON public.services FOR EACH ROW EXECUTE FUNCTION public.inherit_service_seller_location();