-- 0082: Controlled request queue for missing geographic records.
CREATE TABLE IF NOT EXISTS public.geo_location_requests(
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  requested_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  requested_level text NOT NULL CHECK(requested_level IN ('region','city','locality','street')),
  requested_name text NOT NULL CHECK(length(btrim(requested_name)) BETWEEN 2 AND 120),
  country_code text REFERENCES public.countries(code),
  region_id uuid REFERENCES public.regions(id),
  city_id uuid REFERENCES public.cities(id),
  parent_location_text text,
  source_context text NOT NULL DEFAULT 'location_selector',
  latitude numeric,
  longitude numeric,
  status text NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','approved','rejected','duplicate')),
  reviewed_by uuid REFERENCES auth.users(id),
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK((latitude IS NULL AND longitude IS NULL) OR (latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180))
);
CREATE UNIQUE INDEX IF NOT EXISTS geo_location_requests_pending_unique
  ON public.geo_location_requests(requested_by,requested_level,lower(requested_name),coalesce(country_code,''),coalesce(region_id,'00000000-0000-0000-0000-000000000000'::uuid),coalesce(city_id,'00000000-0000-0000-0000-000000000000'::uuid))
  WHERE status='pending';
CREATE INDEX IF NOT EXISTS geo_location_requests_status_created_idx ON public.geo_location_requests(status,created_at DESC);
CREATE INDEX IF NOT EXISTS geo_location_requests_country_region_idx ON public.geo_location_requests(country_code,region_id);

CREATE OR REPLACE FUNCTION public.validate_geo_location_request_hierarchy()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_country text; v_region uuid;
BEGIN
  IF NEW.region_id IS NOT NULL THEN
    SELECT country_code INTO v_country FROM public.regions WHERE id=NEW.region_id;
    IF NOT FOUND OR (NEW.country_code IS NOT NULL AND NEW.country_code<>v_country) THEN RAISE EXCEPTION 'INVALID_REQUEST_REGION_PARENT'; END IF;
    NEW.country_code:=coalesce(NEW.country_code,v_country);
  END IF;
  IF NEW.city_id IS NOT NULL THEN
    SELECT region_id INTO v_region FROM public.cities WHERE id=NEW.city_id;
    IF NOT FOUND OR (NEW.region_id IS NOT NULL AND NEW.region_id<>v_region) THEN RAISE EXCEPTION 'INVALID_REQUEST_CITY_PARENT'; END IF;
    NEW.region_id:=coalesce(NEW.region_id,v_region);
    SELECT country_code INTO v_country FROM public.regions WHERE id=NEW.region_id;
    IF NEW.country_code IS NOT NULL AND NEW.country_code<>v_country THEN RAISE EXCEPTION 'INVALID_REQUEST_CITY_COUNTRY'; END IF;
    NEW.country_code:=coalesce(NEW.country_code,v_country);
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.validate_geo_location_request_hierarchy() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS geo_location_requests_validate_parent ON public.geo_location_requests;
CREATE TRIGGER geo_location_requests_validate_parent BEFORE INSERT OR UPDATE ON public.geo_location_requests
FOR EACH ROW EXECUTE FUNCTION public.validate_geo_location_request_hierarchy();

ALTER TABLE public.geo_location_requests ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS geo_location_requests_read_own_or_admin ON public.geo_location_requests;
CREATE POLICY geo_location_requests_read_own_or_admin ON public.geo_location_requests FOR SELECT TO authenticated
USING(requested_by=(select auth.uid()) OR public.is_admin());
DROP POLICY IF EXISTS geo_location_requests_insert_own ON public.geo_location_requests;
CREATE POLICY geo_location_requests_insert_own ON public.geo_location_requests FOR INSERT TO authenticated
WITH CHECK(requested_by=(select auth.uid()));
DROP POLICY IF EXISTS geo_location_requests_admin_update ON public.geo_location_requests;
CREATE POLICY geo_location_requests_admin_update ON public.geo_location_requests FOR UPDATE TO authenticated
USING(public.is_admin()) WITH CHECK(public.is_admin());
GRANT SELECT,INSERT ON public.geo_location_requests TO authenticated;
GRANT UPDATE ON public.geo_location_requests TO authenticated;
GRANT ALL ON public.geo_location_requests TO service_role;
