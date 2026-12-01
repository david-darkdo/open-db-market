-- Preserve the existing WhatsApp field and allow a separate optional call number.
-- The original seven-argument RPC remains available for older clients.
CREATE OR REPLACE FUNCTION public.update_showroom_profile(
  p_seller uuid, p_name text, p_bio text, p_whatsapp text, p_country text,
  p_city uuid DEFAULT NULL, p_region uuid DEFAULT NULL, p_call_phone text DEFAULT NULL
) RETURNS void
LANGUAGE plpgsql SET search_path TO 'public' AS $function$
DECLARE v_region_id uuid; v_city_region_id uuid; v_city_country text;
BEGIN
  IF NOT public.owns_seller(p_seller) THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
  IF p_whatsapp !~ '^\+[1-9][0-9]{7,14}$' OR btrim(p_name) = '' THEN RAISE EXCEPTION 'INVALID_PROFILE'; END IF;
  IF p_call_phone IS NOT NULL AND p_call_phone !~ '^\+[1-9][0-9]{7,14}$' THEN RAISE EXCEPTION 'INVALID_CALL_PHONE'; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.countries WHERE code = p_country AND is_active) THEN RAISE EXCEPTION 'INVALID_COUNTRY'; END IF;
  IF p_region IS NOT NULL THEN
    SELECT r.id INTO v_region_id FROM public.regions r WHERE r.id = p_region AND r.country_code = p_country;
    IF NOT FOUND THEN RAISE EXCEPTION 'REGION_COUNTRY_MISMATCH'; END IF;
  END IF;
  IF p_city IS NOT NULL THEN
    SELECT c.region_id, r.country_code INTO v_city_region_id, v_city_country
    FROM public.cities c JOIN public.regions r ON r.id = c.region_id WHERE c.id = p_city;
    IF NOT FOUND OR v_city_country <> p_country THEN RAISE EXCEPTION 'CITY_COUNTRY_MISMATCH'; END IF;
    IF v_region_id IS NOT NULL AND v_city_region_id <> v_region_id THEN RAISE EXCEPTION 'CITY_REGION_MISMATCH'; END IF;
    v_region_id := v_city_region_id;
  END IF;
  UPDATE public.sellers SET whatsapp_e164=p_whatsapp, call_phone_e164=p_call_phone,
    country_code=p_country,
    region_id=COALESCE(v_region_id, CASE WHEN p_city IS NULL AND p_region IS NULL THEN region_id ELSE v_region_id END),
    city_id=COALESCE(p_city,city_id) WHERE id=p_seller;
  UPDATE public.storefronts SET display_name=btrim(p_name), bio=p_bio, country_code=p_country,
    region_id=v_region_id, city_id=p_city,
    city=CASE WHEN p_city IS NULL THEN NULL ELSE city END,
    state=CASE WHEN p_city IS NULL AND v_region_id IS NULL THEN NULL ELSE state END
    WHERE seller_id=p_seller;
END $function$;
REVOKE ALL ON FUNCTION public.update_showroom_profile(uuid,text,text,text,text,uuid,uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_showroom_profile(uuid,text,text,text,text,uuid,uuid,text) TO authenticated;
