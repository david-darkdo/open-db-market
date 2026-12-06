-- 0080: Keep seller branch synchronization parent-safe and avoid linking off-site services to the wrong branch.
CREATE OR REPLACE FUNCTION public.inherit_service_seller_location()
RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE v_location public.seller_locations; v_city public.cities;
BEGIN
  IF NEW.location_mode='provider_location' THEN
    SELECT * INTO v_location FROM public.seller_locations WHERE seller_id=NEW.seller_id AND is_default AND is_active LIMIT 1;
    IF v_location.id IS NOT NULL
       AND (NEW.country_code IS NULL OR NEW.country_code=v_location.country_code)
       AND (NEW.region_id IS NULL OR NEW.region_id=v_location.region_id)
       AND (NEW.city_id IS NULL OR NEW.city_id=v_location.city_id) THEN
      NEW.seller_location_id:=coalesce(NEW.seller_location_id,v_location.id);
      NEW.country_code:=coalesce(NEW.country_code,v_location.country_code);
      NEW.region_id:=coalesce(NEW.region_id,v_location.region_id);
      NEW.city_id:=coalesce(NEW.city_id,v_location.city_id);
    END IF;
  END IF;
  IF NEW.city_id IS NOT NULL AND (NEW.latitude IS NULL OR NEW.longitude IS NULL) THEN
    SELECT * INTO v_city FROM public.cities WHERE id=NEW.city_id;
    IF v_city.id IS NOT NULL THEN
      NEW.latitude:=coalesce(NEW.latitude,v_city.latitude);
      NEW.longitude:=coalesce(NEW.longitude,v_city.longitude);
      NEW.location_precision:='approximate_city';
    END IF;
  END IF;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.inherit_service_seller_location() FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.sync_default_seller_location()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_location public.seller_locations; v_lat numeric; v_lng numeric;
BEGIN
  IF NEW.country_code IS NULL OR NEW.region_id IS NULL OR NEW.city_id IS NULL THEN RETURN NEW; END IF;
  SELECT latitude,longitude INTO v_lat,v_lng FROM public.cities WHERE id=NEW.city_id AND region_id=NEW.region_id;
  SELECT * INTO v_location FROM public.seller_locations WHERE id=NEW.default_location_id AND seller_id=NEW.id AND is_default AND is_active;
  IF v_location.id IS NOT NULL THEN
    IF v_location.address_line IS NULL AND v_location.location_precision='approximate_city' THEN
      UPDATE public.seller_locations SET country_code=NEW.country_code,region_id=NEW.region_id,city_id=NEW.city_id,
        latitude=v_lat,longitude=v_lng,updated_at=now() WHERE id=v_location.id;
    END IF;
    RETURN NEW;
  END IF;
  INSERT INTO public.seller_locations(seller_id,label,country_code,region_id,city_id,latitude,longitude,location_precision,is_default,is_public,is_active)
  VALUES(NEW.id,'Main location',NEW.country_code,NEW.region_id,NEW.city_id,v_lat,v_lng,'approximate_city',true,false,true)
  RETURNING id INTO v_location.id;
  UPDATE public.sellers SET default_location_id=v_location.id WHERE id=NEW.id;
  RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.sync_default_seller_location() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS sellers_sync_default_location ON public.sellers;
CREATE TRIGGER sellers_sync_default_location AFTER UPDATE OF country_code,region_id,city_id ON public.sellers
FOR EACH ROW WHEN (OLD.country_code IS DISTINCT FROM NEW.country_code OR OLD.region_id IS DISTINCT FROM NEW.region_id OR OLD.city_id IS DISTINCT FROM NEW.city_id)
EXECUTE FUNCTION public.sync_default_seller_location();