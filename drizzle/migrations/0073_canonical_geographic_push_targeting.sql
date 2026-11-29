CREATE SCHEMA IF NOT EXISTS private;

REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;

GRANT USAGE ON SCHEMA private TO postgres, service_role;

CREATE OR REPLACE FUNCTION private.geo_campaign_user_matches(p_user_id uuid, p_country_code text, p_region_id uuid, p_city_id uuid, p_locality_id uuid, p_city_name text, p_region_name text, p_latitude numeric, p_longitude numeric, p_radius_km numeric)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'public', 'private'
AS $function$
  SELECT
    (p_country_code IS NULL AND p_region_id IS NULL AND p_city_id IS NULL AND p_locality_id IS NULL AND p_radius_km IS NULL)
    OR EXISTS (
      WITH contexts AS (
        SELECT
          coalesce(ulp.country_code, r.country_code) AS country_code,
          coalesce(ulp.region_id, c.region_id, lc.region_id) AS region_id,
          coalesce(ulp.city_id, ul.city_id) AS city_id,
          ulp.locality_id,
          CASE WHEN ulp.share_precise_location THEN ulp.latitude END AS latitude,
          CASE WHEN ulp.share_precise_location THEN ulp.longitude END AS longitude,
          coalesce(c.name, lc.name) AS city_name,
          r.name AS region_name
        FROM public.user_location_preferences ulp
        LEFT JOIN public.cities c ON c.id=ulp.city_id
        LEFT JOIN public.geo_localities ul ON ul.id=ulp.locality_id
        LEFT JOIN public.cities lc ON lc.id=ul.city_id
        LEFT JOIN public.regions r ON r.id=coalesce(ulp.region_id,c.region_id,lc.region_id)
        WHERE ulp.user_id=p_user_id

        UNION ALL

        SELECT
          coalesce(country.code, r.country_code) AS country_code,
          coalesce(np.preferred_region_id,c.region_id,lc.region_id) AS region_id,
          coalesce(np.preferred_city_id,ul.city_id) AS city_id,
          np.preferred_locality_id,
          NULL::numeric, NULL::numeric,
          coalesce(c.name,lc.name,np.preferred_city) AS city_name,
          coalesce(r.name,np.preferred_region) AS region_name
        FROM public.notification_preferences np
        LEFT JOIN public.cities c ON c.id=np.preferred_city_id
        LEFT JOIN public.geo_localities ul ON ul.id=np.preferred_locality_id
        LEFT JOIN public.cities lc ON lc.id=ul.city_id
        LEFT JOIN public.regions r ON r.id=coalesce(np.preferred_region_id,c.region_id,lc.region_id)
        LEFT JOIN public.countries country ON upper(country.code)=upper(np.preferred_country)
          OR upper(coalesce(country.iso_alpha3,''))=upper(np.preferred_country)
          OR lower(country.name)=lower(np.preferred_country)
        WHERE np.user_id=p_user_id

        UNION ALL

        SELECT
          coalesce(sl.country_code,s.country_code) AS country_code,
          coalesce(sl.region_id,s.region_id,c.region_id,lc.region_id) AS region_id,
          coalesce(sl.city_id,s.city_id,ul.city_id) AS city_id,
          sl.locality_id,
          sl.latitude, sl.longitude,
          coalesce(c.name,lc.name,sf.city) AS city_name,
          coalesce(r.name,sf.state) AS region_name
        FROM public.sellers s
        LEFT JOIN public.seller_locations sl ON sl.seller_id=s.id AND sl.is_active
        LEFT JOIN public.cities c ON c.id=coalesce(sl.city_id,s.city_id)
        LEFT JOIN public.geo_localities ul ON ul.id=sl.locality_id
        LEFT JOIN public.cities lc ON lc.id=ul.city_id
        LEFT JOIN public.regions r ON r.id=coalesce(sl.region_id,s.region_id,c.region_id,lc.region_id)
        LEFT JOIN public.storefronts sf ON sf.seller_id=s.id
        WHERE s.owner_id=p_user_id
      )
      SELECT 1 FROM contexts x
      WHERE CASE
        WHEN p_radius_km IS NOT NULL THEN
          p_latitude IS NOT NULL AND p_longitude IS NOT NULL
          AND x.latitude IS NOT NULL AND x.longitude IS NOT NULL
          AND (6371 * acos(least(1,greatest(-1,
            cos(radians(p_latitude::double precision))*cos(radians(x.latitude::double precision))
            *cos(radians(x.longitude::double precision)-radians(p_longitude::double precision))
            +sin(radians(p_latitude::double precision))*sin(radians(x.latitude::double precision))
          )))) <= p_radius_km
        ELSE
          (p_country_code IS NULL OR upper(x.country_code)=upper(p_country_code))
          AND (p_region_id IS NULL OR x.region_id=p_region_id OR lower(coalesce(x.region_name,''))=lower(coalesce(p_region_name,'')))
          AND (p_city_id IS NULL OR x.city_id=p_city_id OR lower(coalesce(x.city_name,''))=lower(coalesce(p_city_name,'')))
          AND (p_locality_id IS NULL OR x.locality_id=p_locality_id)
          AND (nullif(btrim(p_region_name),'') IS NULL OR lower(coalesce(x.region_name,''))=lower(btrim(p_region_name)) OR p_region_id IS NOT NULL AND x.region_id=p_region_id)
          AND (nullif(btrim(p_city_name),'') IS NULL OR lower(coalesce(x.city_name,''))=lower(btrim(p_city_name)) OR p_city_id IS NOT NULL AND x.city_id=p_city_id)
      END
    );
$function$


REVOKE ALL ON FUNCTION private.geo_campaign_user_matches(uuid,text,uuid,uuid,uuid,text,text,numeric,numeric,numeric) FROM PUBLIC,anon,authenticated;

GRANT EXECUTE ON FUNCTION private.geo_campaign_user_matches(uuid,text,uuid,uuid,uuid,text,text,numeric,numeric,numeric) TO postgres,service_role;

CREATE OR REPLACE FUNCTION public.admin_push_campaign_preview_geo(p_category_id uuid DEFAULT NULL::uuid, p_niche_id uuid DEFAULT NULL::uuid, p_city text DEFAULT NULL::text, p_region text DEFAULT NULL::text, p_country_code text DEFAULT NULL::text, p_account_type text DEFAULT NULL::text, p_region_id uuid DEFAULT NULL::uuid, p_city_id uuid DEFAULT NULL::uuid, p_locality_id uuid DEFAULT NULL::uuid, p_target_latitude numeric DEFAULT NULL::numeric, p_target_longitude numeric DEFAULT NULL::numeric, p_target_radius_km numeric DEFAULT NULL::numeric)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE v_count integer;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ACCESS_DENIED'; END IF;
  IF p_account_type IS NOT NULL AND p_account_type NOT IN ('buyer','product_seller','service_provider') THEN RAISE EXCEPTION 'INVALID_ACCOUNT_TYPE'; END IF;
  IF p_target_radius_km IS NOT NULL AND (p_target_radius_km<=0 OR p_target_radius_km>1000 OR p_target_latitude IS NULL OR p_target_longitude IS NULL OR p_target_latitude NOT BETWEEN -90 AND 90 OR p_target_longitude NOT BETWEEN -180 AND 180) THEN RAISE EXCEPTION 'INVALID_GEO_RADIUS'; END IF;

  SELECT count(DISTINCT p.user_id)::integer INTO v_count
  FROM public.notification_preferences p
  WHERE p.marketing_enabled=true AND p.push_enabled=true
    AND EXISTS(SELECT 1 FROM public.push_subscriptions ps WHERE ps.user_id=p.user_id AND ps.is_active=true)
    AND (p_category_id IS NULL OR p_category_id=ANY(p.interested_category_ids) OR EXISTS(
      SELECT 1 FROM public.listings l JOIN public.sellers s ON s.id=l.seller_id
      WHERE s.owner_id=p.user_id AND l.category_id=p_category_id AND l.status='published'))
    AND (p_niche_id IS NULL OR p_niche_id=ANY(p.interested_niche_ids) OR EXISTS(
      SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND s.niche_id=p_niche_id))
    AND private.geo_campaign_user_matches(p.user_id,p_country_code,p_region_id,p_city_id,p_locality_id,p_city,p_region,p_target_latitude,p_target_longitude,p_target_radius_km)
    AND (p_account_type IS NULL
      OR (p_account_type='buyer' AND NOT EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id))
      OR (p_account_type='product_seller' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND s.mode::text='product'))
      OR (p_account_type='service_provider' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND s.mode::text='service')))
    AND NOT EXISTS(SELECT 1 FROM public.push_campaign_recipients oldr WHERE oldr.user_id=p.user_id AND oldr.status='sent' AND oldr.sent_at>now()-interval '24 hours');
  RETURN coalesce(v_count,0);
END $function$


REVOKE ALL ON FUNCTION public.admin_push_campaign_preview_geo(uuid,uuid,text,text,text,text,uuid,uuid,uuid,numeric,numeric,numeric) FROM PUBLIC,anon;

GRANT EXECUTE ON FUNCTION public.admin_push_campaign_preview_geo(uuid,uuid,text,text,text,text,uuid,uuid,uuid,numeric,numeric,numeric) TO authenticated;

CREATE OR REPLACE FUNCTION public.admin_create_push_campaign_geo(p_title text, p_body text, p_destination_url text, p_image_url text DEFAULT NULL::text, p_category_id uuid DEFAULT NULL::uuid, p_niche_id uuid DEFAULT NULL::uuid, p_city text DEFAULT NULL::text, p_region text DEFAULT NULL::text, p_country_code text DEFAULT NULL::text, p_confirm boolean DEFAULT false, p_account_type text DEFAULT NULL::text, p_region_id uuid DEFAULT NULL::uuid, p_city_id uuid DEFAULT NULL::uuid, p_locality_id uuid DEFAULT NULL::uuid, p_target_latitude numeric DEFAULT NULL::numeric, p_target_longitude numeric DEFAULT NULL::numeric, p_target_radius_km numeric DEFAULT NULL::numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE v_id uuid; v_count integer; v_url text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ACCESS_DENIED'; END IF;
  v_url:=trim(p_destination_url);
  IF NOT ((left(v_url,1)='/' AND left(v_url,2)<>'//') OR v_url ~ '^https://zitromarket[.]com(/|$)') THEN RAISE EXCEPTION 'INVALID_DESTINATION'; END IF;
  IF length(trim(p_title))=0 OR length(trim(p_title))>80 OR length(trim(p_body))=0 OR length(trim(p_body))>180 THEN RAISE EXCEPTION 'INVALID_CAMPAIGN_CONTENT'; END IF;
  IF p_account_type IS NOT NULL AND p_account_type NOT IN ('buyer','product_seller','service_provider') THEN RAISE EXCEPTION 'INVALID_ACCOUNT_TYPE'; END IF;

  v_count:=public.admin_push_campaign_preview_geo(p_category_id,p_niche_id,p_city,p_region,p_country_code,p_account_type,p_region_id,p_city_id,p_locality_id,p_target_latitude,p_target_longitude,p_target_radius_km);
  IF p_confirm AND coalesce(v_count,0)=0 THEN RAISE EXCEPTION 'NO_ELIGIBLE_RECIPIENTS'; END IF;

  INSERT INTO public.push_campaigns(created_by,title,body,destination_url,image_url,category_id,niche_id,city,region,country_code,
    target_region_id,target_city_id,target_locality_id,target_latitude,target_longitude,target_radius_km,
    account_type,audience_estimate,status,confirmed_at)
  VALUES(auth.uid(),trim(p_title),trim(p_body),v_url,p_image_url,p_category_id,p_niche_id,
    nullif(trim(p_city),''),nullif(trim(p_region),''),upper(nullif(trim(p_country_code),'')),
    p_region_id,p_city_id,p_locality_id,p_target_latitude,p_target_longitude,p_target_radius_km,
    p_account_type,v_count,CASE WHEN p_confirm THEN 'queued' ELSE 'draft' END,CASE WHEN p_confirm THEN now() ELSE NULL END)
  RETURNING id INTO v_id;

  IF p_confirm THEN
    INSERT INTO public.push_campaign_recipients(campaign_id,user_id)
    SELECT v_id,p.user_id FROM public.notification_preferences p
    WHERE p.marketing_enabled=true AND p.push_enabled=true
      AND EXISTS(SELECT 1 FROM public.push_subscriptions ps WHERE ps.user_id=p.user_id AND ps.is_active=true)
      AND (p_category_id IS NULL OR p_category_id=ANY(p.interested_category_ids) OR EXISTS(
        SELECT 1 FROM public.listings l JOIN public.sellers s ON s.id=l.seller_id
        WHERE s.owner_id=p.user_id AND l.category_id=p_category_id AND l.status='published'))
      AND (p_niche_id IS NULL OR p_niche_id=ANY(p.interested_niche_ids) OR EXISTS(
        SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND s.niche_id=p_niche_id))
      AND private.geo_campaign_user_matches(p.user_id,p_country_code,p_region_id,p_city_id,p_locality_id,p_city,p_region,p_target_latitude,p_target_longitude,p_target_radius_km)
      AND (p_account_type IS NULL
        OR (p_account_type='buyer' AND NOT EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id))
        OR (p_account_type='product_seller' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND s.mode::text='product'))
        OR (p_account_type='service_provider' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND s.mode::text='service')))
      AND NOT EXISTS(SELECT 1 FROM public.push_campaign_recipients oldr WHERE oldr.user_id=p.user_id AND oldr.status='sent' AND oldr.sent_at>now()-interval '24 hours')
    ON CONFLICT(campaign_id,user_id) DO NOTHING;
  END IF;
  RETURN v_id;
END $function$


REVOKE ALL ON FUNCTION public.admin_create_push_campaign_geo(text,text,text,text,uuid,uuid,text,text,text,boolean,text,uuid,uuid,uuid,numeric,numeric,numeric) FROM PUBLIC,anon;

GRANT EXECUTE ON FUNCTION public.admin_create_push_campaign_geo(text,text,text,text,uuid,uuid,text,text,text,boolean,text,uuid,uuid,uuid,numeric,numeric,numeric) TO authenticated;