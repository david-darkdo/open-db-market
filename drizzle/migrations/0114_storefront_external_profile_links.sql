-- Storefront website and one selected social profile; legacy rows stay NULL.
ALTER TABLE public.storefronts ADD COLUMN IF NOT EXISTS website_url text, ADD COLUMN IF NOT EXISTS social_platform text, ADD COLUMN IF NOT EXISTS social_url text;
ALTER TABLE public.storefronts ADD CONSTRAINT storefronts_social_platform_check CHECK (social_platform IS NULL OR social_platform IN ('facebook','instagram','tiktok','youtube')), ADD CONSTRAINT storefronts_social_pair_check CHECK ((social_platform IS NULL) = (social_url IS NULL));
CREATE OR REPLACE FUNCTION public.guard_storefront_external_links() RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public' AS $function$
DECLARE v_owner_id uuid; v_host text; v_website text; v_social text; v_platform text;
BEGIN
 IF TG_OP='UPDATE' AND NEW.website_url IS NOT DISTINCT FROM OLD.website_url AND NEW.social_platform IS NOT DISTINCT FROM OLD.social_platform AND NEW.social_url IS NOT DISTINCT FROM OLD.social_url THEN RETURN NEW; END IF;
 IF TG_OP='INSERT' AND NEW.website_url IS NULL AND NEW.social_platform IS NULL AND NEW.social_url IS NULL THEN RETURN NEW; END IF;
 SELECT owner_id INTO v_owner_id FROM public.sellers WHERE id=NEW.seller_id;
 IF v_owner_id IS NULL OR v_owner_id IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN_EXTERNAL_LINK_UPDATE' USING ERRCODE='42501'; END IF;
 v_website:=nullif(btrim(coalesce(NEW.website_url,'')),'');
 IF v_website IS NOT NULL THEN
  IF length(v_website)>300 THEN RAISE EXCEPTION 'WEBSITE_URL_TOO_LONG'; END IF;
  IF v_website !~* '^https?://' THEN v_website:='https://'||v_website; END IF;
  IF v_website !~* '^https?://[a-z0-9.-]+(:[0-9]{1,5})?([/?#][^[:space:]]*)?$' THEN RAISE EXCEPTION 'INVALID_WEBSITE_URL'; END IF;
  v_host:=lower(substring(v_website from '^https?://([^/:?#]+)'));
  IF v_host IS NULL OR v_host='' OR v_host !~ '^[a-z0-9.-]+$' OR v_host LIKE '.%' OR v_host LIKE '%.' OR v_host LIKE '%..%' THEN RAISE EXCEPTION 'INVALID_WEBSITE_URL'; END IF;
  IF length(v_website)>300 THEN RAISE EXCEPTION 'WEBSITE_URL_TOO_LONG'; END IF;
 END IF;
 NEW.website_url:=v_website; v_platform:=nullif(lower(btrim(coalesce(NEW.social_platform,''))),''); v_social:=nullif(btrim(coalesce(NEW.social_url,'')),'');
 IF v_social IS NULL THEN v_platform:=NULL; ELSIF v_platform IS NULL THEN RAISE EXCEPTION 'SOCIAL_PLATFORM_REQUIRED'; END IF;
 IF v_social IS NOT NULL THEN
  IF v_platform NOT IN ('facebook','instagram','tiktok','youtube') THEN RAISE EXCEPTION 'INVALID_SOCIAL_PLATFORM'; END IF;
  IF length(v_social)>300 THEN RAISE EXCEPTION 'SOCIAL_URL_TOO_LONG'; END IF;
  IF v_social !~* '^https?://' THEN v_social:='https://'||v_social; END IF;
  IF v_social !~* '^https?://[a-z0-9.-]+(:[0-9]{1,5})?([/?#][^[:space:]]*)?$' THEN RAISE EXCEPTION 'INVALID_SOCIAL_URL'; END IF;
  v_host:=lower(substring(v_social from '^https?://([^/:?#]+)'));
  IF v_host IS NULL OR v_host='' OR v_host !~ '^[a-z0-9.-]+$' OR v_host LIKE '.%' OR v_host LIKE '%.' OR v_host LIKE '%..%' THEN RAISE EXCEPTION 'INVALID_SOCIAL_URL'; END IF;
  IF NOT ((v_platform='facebook' AND (v_host='facebook.com' OR v_host LIKE '%.facebook.com' OR v_host='fb.com' OR v_host LIKE '%.fb.com')) OR (v_platform='instagram' AND (v_host='instagram.com' OR v_host LIKE '%.instagram.com')) OR (v_platform='tiktok' AND (v_host='tiktok.com' OR v_host LIKE '%.tiktok.com')) OR (v_platform='youtube' AND (v_host='youtube.com' OR v_host LIKE '%.youtube.com' OR v_host='youtu.be' OR v_host LIKE '%.youtu.be'))) THEN RAISE EXCEPTION 'SOCIAL_PLATFORM_DOMAIN_MISMATCH'; END IF;
  IF length(v_social)>300 THEN RAISE EXCEPTION 'SOCIAL_URL_TOO_LONG'; END IF;
 END IF;
 NEW.social_platform:=v_platform; NEW.social_url:=v_social; RETURN NEW;
END; $function$;
DROP TRIGGER IF EXISTS storefronts_guard_external_links ON public.storefronts;
CREATE TRIGGER storefronts_guard_external_links BEFORE INSERT OR UPDATE OF website_url,social_platform,social_url ON public.storefronts FOR EACH ROW EXECUTE FUNCTION public.guard_storefront_external_links();
DROP FUNCTION public.update_showroom_profile(uuid,text,text,text,text,uuid,uuid,text,boolean);
CREATE FUNCTION public.update_showroom_profile(p_seller uuid,p_name text,p_bio text,p_whatsapp text,p_country text,p_city uuid DEFAULT NULL,p_region uuid DEFAULT NULL,p_call_phone text DEFAULT NULL,p_adapt_slug boolean DEFAULT true,p_website_url text DEFAULT NULL,p_social_platform text DEFAULT NULL,p_social_url text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SET search_path TO 'public' AS $function$
DECLARE v_region_id uuid; v_city_region_id uuid; v_city_country text; v_clean_name text:=btrim(coalesce(p_name,'')); v_prev_name text; v_prev_slug text; v_next_slug text; v_established boolean:=false; v_slug_changed boolean:=false; v_slug_preserved boolean:=false; v_redirect_created boolean:=false;
BEGIN
 IF NOT public.owns_seller(p_seller) THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_whatsapp !~ '^\+[1-9][0-9]{7,14}$' OR v_clean_name='' THEN RAISE EXCEPTION 'INVALID_PROFILE'; END IF;
 IF p_call_phone IS NOT NULL AND p_call_phone !~ '^\+[1-9][0-9]{7,14}$' THEN RAISE EXCEPTION 'INVALID_CALL_PHONE'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.countries WHERE code=p_country AND is_active) THEN RAISE EXCEPTION 'INVALID_COUNTRY'; END IF;
 IF p_region IS NOT NULL THEN SELECT r.id INTO v_region_id FROM public.regions r WHERE r.id=p_region AND r.country_code=p_country; IF NOT FOUND THEN RAISE EXCEPTION 'REGION_COUNTRY_MISMATCH'; END IF; END IF;
 IF p_city IS NOT NULL THEN SELECT c.region_id,r.country_code INTO v_city_region_id,v_city_country FROM public.cities c JOIN public.regions r ON r.id=c.region_id WHERE c.id=p_city; IF NOT FOUND OR v_city_country<>p_country THEN RAISE EXCEPTION 'CITY_COUNTRY_MISMATCH'; END IF; IF v_region_id IS NOT NULL AND v_city_region_id<>v_region_id THEN RAISE EXCEPTION 'CITY_REGION_MISMATCH'; END IF; v_region_id:=v_city_region_id; END IF;
 SELECT st.display_name,st.slug INTO v_prev_name,v_prev_slug FROM public.storefronts st WHERE st.seller_id=p_seller FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'STOREFRONT_NOT_FOUND'; END IF;
 v_next_slug:=v_prev_slug;
 IF coalesce(p_adapt_slug,true) AND lower(v_clean_name) IS DISTINCT FROM lower(btrim(coalesce(v_prev_name,''))) THEN v_established:=public.is_storefront_slug_established(p_seller,v_prev_slug); IF v_established THEN v_slug_preserved:=true; ELSE v_next_slug:=public.generate_unique_storefront_slug(v_clean_name,p_seller); IF v_next_slug IS DISTINCT FROM v_prev_slug THEN v_redirect_created:=public._record_storefront_slug_redirect(p_seller,v_prev_slug,v_next_slug); v_slug_changed:=true; END IF; END IF; END IF;
 UPDATE public.sellers SET whatsapp_e164=p_whatsapp,call_phone_e164=p_call_phone,country_code=p_country,region_id=COALESCE(v_region_id,CASE WHEN p_city IS NULL AND p_region IS NULL THEN region_id ELSE v_region_id END),city_id=COALESCE(p_city,city_id) WHERE id=p_seller;
 UPDATE public.storefronts SET display_name=v_clean_name,slug=v_next_slug,bio=p_bio,country_code=p_country,region_id=v_region_id,city_id=p_city,city=CASE WHEN p_city IS NULL THEN NULL ELSE city END,state=CASE WHEN p_city IS NULL AND v_region_id IS NULL THEN NULL ELSE state END,website_url=p_website_url,social_platform=p_social_platform,social_url=p_social_url WHERE seller_id=p_seller;
 RETURN jsonb_build_object('seller_id',p_seller,'display_name',v_clean_name,'previous_slug',v_prev_slug,'slug',v_next_slug,'slug_changed',v_slug_changed,'slug_preserved_for_seo',v_slug_preserved,'redirect_created',v_redirect_created);
END; $function$;
REVOKE ALL ON FUNCTION public.update_showroom_profile(uuid,text,text,text,text,uuid,uuid,text,boolean,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.update_showroom_profile(uuid,text,text,text,text,uuid,uuid,text,boolean,text,text,text) TO authenticated;
