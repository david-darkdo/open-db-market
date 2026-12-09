-- Add an independent optional call contact to new seller onboarding.
-- Keep the existing 13-argument RPC intact for older clients.
CREATE OR REPLACE FUNCTION public.create_global_seller_identity(
  p_mode public.seller_mode,
  p_niche_id uuid,
  p_identity text,
  p_display_name text,
  p_slug text,
  p_whatsapp text,
  p_city text,
  p_state text,
  p_country text,
  p_tagline text,
  p_bio text,
  p_region_id uuid,
  p_city_id uuid,
  p_call_phone text
) RETURNS uuid
LANGUAGE plpgsql SET search_path=public AS $$
DECLARE
  sid uuid;
  v_region_id uuid;
  v_city_id uuid;
  v_city_region_id uuid;
  v_city_country text;
  v_city_name text := btrim(coalesce(p_city, ''));
  v_state_name text := btrim(coalesce(p_state, ''));
BEGIN
  IF p_call_phone IS NOT NULL AND p_call_phone !~ '^[+][1-9][0-9]{7,14} THEN
    RAISE EXCEPTION 'INVALID_CALL_PHONE: enter a valid international call number';
  END IF;
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.countries WHERE code = p_country AND is_active) THEN
    RAISE EXCEPTION 'INVALID_COUNTRY: choose a supported country';
  END IF;
  IF p_region_id IS NOT NULL THEN
    SELECT r.id, r.name INTO v_region_id, v_state_name
    FROM public.regions r WHERE r.id = p_region_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_REGION: selected state or region does not exist'; END IF;
    IF NOT EXISTS(SELECT 1 FROM public.regions WHERE id = p_region_id AND country_code = p_country) THEN
      RAISE EXCEPTION 'REGION_COUNTRY_MISMATCH: selected state or region does not belong to selected country';
    END IF;
  END IF;
  IF p_city_id IS NOT NULL THEN
    SELECT c.id, c.name, c.region_id, r.name, r.country_code
    INTO v_city_id, v_city_name, v_city_region_id, v_state_name, v_city_country
    FROM public.cities c JOIN public.regions r ON r.id = c.region_id WHERE c.id = p_city_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_CITY: selected city does not exist'; END IF;
    IF v_city_country <> p_country THEN RAISE EXCEPTION 'CITY_COUNTRY_MISMATCH: selected city does not belong to selected country'; END IF;
    IF v_region_id IS NOT NULL AND v_city_region_id <> v_region_id THEN
      RAISE EXCEPTION 'CITY_REGION_MISMATCH: selected city does not belong to selected state or region';
    END IF;
    v_region_id := v_city_region_id;
  END IF;
  IF v_region_id IS NULL OR v_city_id IS NULL THEN
    IF p_region_id IS NOT NULL AND p_city_id IS NULL THEN RAISE EXCEPTION 'INVALID_FIELD: location'; END IF;
    IF v_city_name <> '' AND v_state_name <> '' THEN
      SELECT r.id, c.id, r.name, c.name INTO v_region_id, v_city_id, v_state_name, v_city_name
      FROM public.cities c JOIN public.regions r ON r.id = c.region_id
      WHERE r.country_code = p_country AND lower(r.name) = lower(v_state_name)
        AND lower(c.name) = lower(v_city_name) LIMIT 1;
    END IF;
    IF EXISTS(SELECT 1 FROM public.regions WHERE country_code = p_country)
      AND (v_region_id IS NULL OR v_city_id IS NULL) THEN RAISE EXCEPTION 'INVALID_FIELD: location'; END IF;
  END IF;
  sid := public.create_seller_identity(
    p_mode, p_niche_id, p_identity, p_display_name, p_slug,
    p_whatsapp, v_city_name, v_state_name, p_tagline, p_bio
  );
  UPDATE public.sellers SET country_code=p_country, region_id=v_region_id,
    city_id=v_city_id, call_phone_e164=p_call_phone WHERE id=sid;
  UPDATE public.storefronts SET country_code=p_country, region_id=v_region_id,
    city_id=v_city_id, city=v_city_name, state=v_state_name WHERE seller_id=sid;
  RETURN sid;
END $$;

REVOKE ALL ON FUNCTION public.create_global_seller_identity(
  public.seller_mode,uuid,text,text,text,text,text,text,text,text,text,uuid,uuid,text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_global_seller_identity(
  public.seller_mode,uuid,text,text,text,text,text,text,text,text,text,uuid,uuid,text
) TO authenticated;
 THEN
    RAISE EXCEPTION 'INVALID_CALL_PHONE: enter a valid international call number';
  END IF;
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.countries WHERE code = p_country AND is_active) THEN
    RAISE EXCEPTION 'INVALID_COUNTRY: choose a supported country';
  END IF;
  IF p_region_id IS NOT NULL THEN
    SELECT r.id, r.name INTO v_region_id, v_state_name
    FROM public.regions r WHERE r.id = p_region_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_REGION: selected state or region does not exist'; END IF;
    IF NOT EXISTS(SELECT 1 FROM public.regions WHERE id = p_region_id AND country_code = p_country) THEN
      RAISE EXCEPTION 'REGION_COUNTRY_MISMATCH: selected state or region does not belong to selected country';
    END IF;
  END IF;
  IF p_city_id IS NOT NULL THEN
    SELECT c.id, c.name, c.region_id, r.name, r.country_code
    INTO v_city_id, v_city_name, v_city_region_id, v_state_name, v_city_country
    FROM public.cities c JOIN public.regions r ON r.id = c.region_id WHERE c.id = p_city_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_CITY: selected city does not exist'; END IF;
    IF v_city_country <> p_country THEN RAISE EXCEPTION 'CITY_COUNTRY_MISMATCH: selected city does not belong to selected country'; END IF;
    IF v_region_id IS NOT NULL AND v_city_region_id <> v_region_id THEN
      RAISE EXCEPTION 'CITY_REGION_MISMATCH: selected city does not belong to selected state or region';
    END IF;
    v_region_id := v_city_region_id;
  END IF;
  IF v_region_id IS NULL OR v_city_id IS NULL THEN
    IF p_region_id IS NOT NULL AND p_city_id IS NULL THEN RAISE EXCEPTION 'INVALID_FIELD: location'; END IF;
    IF v_city_name <> '' AND v_state_name <> '' THEN
      SELECT r.id, c.id, r.name, c.name INTO v_region_id, v_city_id, v_state_name, v_city_name
      FROM public.cities c JOIN public.regions r ON r.id = c.region_id
      WHERE r.country_code = p_country AND lower(r.name) = lower(v_state_name)
        AND lower(c.name) = lower(v_city_name) LIMIT 1;
    END IF;
    IF EXISTS(SELECT 1 FROM public.regions WHERE country_code = p_country)
      AND (v_region_id IS NULL OR v_city_id IS NULL) THEN RAISE EXCEPTION 'INVALID_FIELD: location'; END IF;
  END IF;
  sid := public.create_seller_identity(
    p_mode, p_niche_id, p_identity, p_display_name, p_slug,
    p_whatsapp, v_city_name, v_state_name, p_tagline, p_bio
  );
  UPDATE public.sellers SET country_code=p_country, region_id=v_region_id,
    city_id=v_city_id, call_phone_e164=p_call_phone WHERE id=sid;
  UPDATE public.storefronts SET country_code=p_country, region_id=v_region_id,
    city_id=v_city_id, city=v_city_name, state=v_state_name WHERE seller_id=sid;
  RETURN sid;
END $$;

REVOKE ALL ON FUNCTION public.create_global_seller_identity(
  public.seller_mode,uuid,text,text,text,text,text,text,text,text,text,uuid,uuid,text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_global_seller_identity(
  public.seller_mode,uuid,text,text,text,text,text,text,text,text,text,uuid,uuid,text
) TO authenticated;
