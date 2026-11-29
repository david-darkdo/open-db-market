-- Prevent direct RPC callers from publishing empty push campaigns.
-- Keep the 24-hour suppression, explicit consent, active-device and admin checks.
CREATE OR REPLACE FUNCTION public.admin_create_push_campaign(
 p_title text,p_body text,p_destination_url text,p_image_url text DEFAULT NULL,
 p_category_id uuid DEFAULT NULL,p_niche_id uuid DEFAULT NULL,p_city text DEFAULT NULL,
 p_region text DEFAULT NULL,p_country_code text DEFAULT NULL,p_confirm boolean DEFAULT false,
 p_account_type text DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE v_id uuid; v_count integer; v_url text;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ACCESS_DENIED'; END IF;
 v_url:=trim(p_destination_url);
 IF NOT ((left(v_url,1)='/' AND left(v_url,2)<>'//') OR v_url ~ '^https://zitromarket[.]com(/|$)') THEN RAISE EXCEPTION 'INVALID_DESTINATION'; END IF;
 IF length(trim(p_title))=0 OR length(trim(p_title))>80 OR length(trim(p_body))=0 OR length(trim(p_body))>180 THEN RAISE EXCEPTION 'INVALID_CAMPAIGN_CONTENT'; END IF;
 IF p_account_type IS NOT NULL AND p_account_type NOT IN ('buyer','product_seller','service_provider') THEN RAISE EXCEPTION 'INVALID_ACCOUNT_TYPE'; END IF;
 v_count:=public.admin_push_campaign_preview(p_category_id,p_niche_id,p_city,p_region,p_country_code,p_account_type);
 IF p_confirm AND coalesce(v_count,0)=0 THEN RAISE EXCEPTION 'NO_ELIGIBLE_RECIPIENTS'; END IF;
 INSERT INTO public.push_campaigns(created_by,title,body,destination_url,image_url,category_id,niche_id,city,region,country_code,account_type,audience_estimate,status,confirmed_at)
 VALUES(auth.uid(),trim(p_title),trim(p_body),v_url,p_image_url,p_category_id,p_niche_id,nullif(trim(p_city),''),nullif(trim(p_region),''),upper(nullif(trim(p_country_code),'')),p_account_type,v_count,CASE WHEN p_confirm THEN 'queued' ELSE 'draft' END,CASE WHEN p_confirm THEN now() ELSE NULL END)
 RETURNING id INTO v_id;
 IF p_confirm THEN
  INSERT INTO public.push_campaign_recipients(campaign_id,user_id)
  SELECT v_id,p.user_id FROM public.notification_preferences p
  WHERE p.marketing_enabled=true AND p.push_enabled=true
  AND EXISTS(SELECT 1 FROM public.push_subscriptions ps WHERE ps.user_id=p.user_id AND ps.is_active=true)
  AND (p_category_id IS NULL OR p_category_id=ANY(p.interested_category_ids) OR EXISTS(SELECT 1 FROM public.listings l JOIN public.sellers s ON s.id=l.seller_id WHERE s.owner_id=p.user_id AND l.category_id=p_category_id AND l.status='published'))
  AND (p_niche_id IS NULL OR p_niche_id=ANY(p.interested_niche_ids) OR EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND s.niche_id=p_niche_id))
  AND (nullif(trim(p_city),'') IS NULL OR lower(coalesce(p.preferred_city,''))=lower(trim(p_city)) OR EXISTS(SELECT 1 FROM public.storefronts sf JOIN public.sellers s ON s.id=sf.seller_id WHERE s.owner_id=p.user_id AND lower(coalesce(sf.city,''))=lower(trim(p_city))))
  AND (nullif(trim(p_region),'') IS NULL OR lower(coalesce(p.preferred_region,''))=lower(trim(p_region)) OR EXISTS(SELECT 1 FROM public.storefronts sf JOIN public.sellers s ON s.id=sf.seller_id WHERE s.owner_id=p.user_id AND lower(coalesce(sf.state,''))=lower(trim(p_region))))
  AND (nullif(trim(p_country_code),'') IS NULL OR upper(coalesce(p.preferred_country,''))=upper(trim(p_country_code)) OR EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND upper(coalesce(s.country_code,''))=upper(trim(p_country_code))))
  AND (p_account_type IS NULL OR (p_account_type='buyer' AND NOT EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id)) OR (p_account_type='product_seller' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND s.mode::text='product')) OR (p_account_type='service_provider' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=p.user_id AND s.mode::text='service')))
  AND NOT EXISTS(SELECT 1 FROM public.push_campaign_recipients oldr WHERE oldr.user_id=p.user_id AND oldr.status='sent' AND oldr.sent_at>now()-interval '24 hours')
  ON CONFLICT(campaign_id,user_id) DO NOTHING;
 END IF;
 RETURN v_id;
END;
$function$;