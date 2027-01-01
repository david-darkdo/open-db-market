-- Unified device-notification campaign eligibility.
-- This migration is already applied to the production Supabase project.
-- Keep this file in source control so new environments reproduce the deployed schema.

ALTER TABLE public.push_campaigns
  ADD COLUMN IF NOT EXISTS campaign_kind text NOT NULL DEFAULT 'promotional';

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.push_campaigns'::regclass
      AND conname = 'push_campaigns_campaign_kind_check'
  ) THEN
    ALTER TABLE public.push_campaigns
      ADD CONSTRAINT push_campaigns_campaign_kind_check
      CHECK (campaign_kind IN ('announcement', 'promotional'));
  END IF;
END $$;

DROP FUNCTION IF EXISTS public.admin_create_push_campaign_geo(text,text,text,text,uuid,uuid,text,text,text,boolean,text,uuid,uuid,uuid,numeric,numeric);
DROP FUNCTION IF EXISTS public.admin_push_campaign_preview_geo(uuid,uuid,text,text,text,text,uuid,uuid,uuid,numeric,numeric,numeric);

CREATE OR REPLACE FUNCTION public.admin_create_push_campaign_geo(p_title text, p_body text, p_destination_url text, p_image_url text DEFAULT NULL::text, p_category_id uuid DEFAULT NULL::uuid, p_niche_id uuid DEFAULT NULL::uuid, p_city text DEFAULT NULL::text, p_region text DEFAULT NULL::text, p_country_code text DEFAULT NULL::text, p_confirm boolean DEFAULT false, p_account_type text DEFAULT NULL::text, p_region_id uuid DEFAULT NULL::uuid, p_city_id uuid DEFAULT NULL::uuid, p_locality_id uuid DEFAULT NULL::uuid, p_target_latitude numeric DEFAULT NULL::numeric, p_target_longitude numeric DEFAULT NULL::numeric, p_target_radius_km numeric DEFAULT NULL::numeric, p_campaign_kind text DEFAULT 'promotional'::text)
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
 IF p_campaign_kind NOT IN ('announcement','promotional') THEN RAISE EXCEPTION 'INVALID_CAMPAIGN_KIND'; END IF;
 IF p_account_type IS NOT NULL AND p_account_type NOT IN ('buyer','product_seller','service_provider') THEN RAISE EXCEPTION 'INVALID_ACCOUNT_TYPE'; END IF;
 v_count:=public.admin_push_campaign_preview_geo(p_category_id,p_niche_id,p_city,p_region,p_country_code,p_account_type,p_region_id,p_city_id,p_locality_id,p_target_latitude,p_target_longitude,p_target_radius_km,p_campaign_kind);
 IF p_confirm AND coalesce(v_count,0)=0 THEN RAISE EXCEPTION 'NO_ELIGIBLE_RECIPIENTS'; END IF;
 INSERT INTO public.push_campaigns(created_by,title,body,destination_url,image_url,category_id,niche_id,city,region,country_code,
  target_region_id,target_city_id,target_locality_id,target_latitude,target_longitude,target_radius_km,
  account_type,audience_estimate,status,confirmed_at,campaign_kind)
 VALUES(auth.uid(),trim(p_title),trim(p_body),v_url,p_image_url,p_category_id,p_niche_id,
  nullif(trim(p_city),''),nullif(trim(p_region),''),upper(nullif(trim(p_country_code),'')),
  p_region_id,p_city_id,p_locality_id,p_target_latitude,p_target_longitude,p_target_radius_km,
  p_account_type,v_count,CASE WHEN p_confirm THEN 'queued' ELSE 'draft' END,CASE WHEN p_confirm THEN now() ELSE NULL END,p_campaign_kind)
 RETURNING id INTO v_id;
 IF p_confirm THEN
  INSERT INTO public.push_campaign_recipients(campaign_id,user_id)
  SELECT v_id,u.id FROM auth.users u
  WHERE EXISTS(SELECT 1 FROM public.push_subscriptions ps WHERE ps.user_id=u.id AND ps.is_active=true)
   AND (p_campaign_kind='announcement' OR EXISTS(SELECT 1 FROM public.notification_preferences np WHERE np.user_id=u.id AND np.marketing_enabled=true))
   AND (p_category_id IS NULL OR EXISTS(SELECT 1 FROM public.notification_preferences np WHERE np.user_id=u.id AND p_category_id=ANY(np.interested_category_ids)) OR EXISTS(
    SELECT 1 FROM public.listings l JOIN public.sellers s ON s.id=l.seller_id WHERE s.owner_id=u.id AND l.category_id=p_category_id AND l.status='published'))
   AND (p_niche_id IS NULL OR EXISTS(SELECT 1 FROM public.notification_preferences np WHERE np.user_id=u.id AND p_niche_id=ANY(np.interested_niche_ids)) OR EXISTS(
    SELECT 1 FROM public.sellers s WHERE s.owner_id=u.id AND s.niche_id=p_niche_id))
   AND private.geo_campaign_user_matches(u.id,p_country_code,p_region_id,p_city_id,p_locality_id,p_city,p_region,p_target_latitude,p_target_longitude,p_target_radius_km)
   AND (p_account_type IS NULL
    OR (p_account_type='buyer' AND NOT EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=u.id))
    OR (p_account_type='product_seller' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=u.id AND s.mode::text='product'))
    OR (p_account_type='service_provider' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=u.id AND s.mode::text='service')))
   AND (p_campaign_kind='announcement' OR NOT EXISTS(
    SELECT 1 FROM public.push_campaign_recipients oldr JOIN public.push_campaigns oldc ON oldc.id=oldr.campaign_id
    WHERE oldr.user_id=u.id AND oldr.status='sent' AND oldr.sent_at>now()-interval '24 hours' AND oldc.campaign_kind='promotional'))
  ON CONFLICT(campaign_id,user_id) DO NOTHING;
 END IF;
 RETURN v_id;
END $function$


CREATE OR REPLACE FUNCTION public.admin_push_campaign_preview_geo(p_category_id uuid DEFAULT NULL::uuid, p_niche_id uuid DEFAULT NULL::uuid, p_city text DEFAULT NULL::text, p_region text DEFAULT NULL::text, p_country_code text DEFAULT NULL::text, p_account_type text DEFAULT NULL::text, p_region_id uuid DEFAULT NULL::uuid, p_city_id uuid DEFAULT NULL::uuid, p_locality_id uuid DEFAULT NULL::uuid, p_target_latitude numeric DEFAULT NULL::numeric, p_target_longitude numeric DEFAULT NULL::numeric, p_target_radius_km numeric DEFAULT NULL::numeric, p_campaign_kind text DEFAULT 'promotional'::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'pg_temp'
AS $function$
DECLARE v_count integer;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ACCESS_DENIED'; END IF;
 IF p_account_type IS NOT NULL AND p_account_type NOT IN ('buyer','product_seller','service_provider') THEN RAISE EXCEPTION 'INVALID_ACCOUNT_TYPE'; END IF;
 IF p_campaign_kind NOT IN ('announcement','promotional') THEN RAISE EXCEPTION 'INVALID_CAMPAIGN_KIND'; END IF;
 IF p_target_radius_km IS NOT NULL AND (p_target_radius_km<=0 OR p_target_radius_km>1000 OR p_target_latitude IS NULL OR p_target_longitude IS NULL OR p_target_latitude NOT BETWEEN -90 AND 90 OR p_target_longitude NOT BETWEEN -180 AND 180) THEN RAISE EXCEPTION 'INVALID_GEO_RADIUS'; END IF;
 SELECT count(DISTINCT u.id)::integer INTO v_count
 FROM auth.users u
 WHERE EXISTS(SELECT 1 FROM public.push_subscriptions ps WHERE ps.user_id=u.id AND ps.is_active=true)
 AND (p_campaign_kind='announcement' OR EXISTS(SELECT 1 FROM public.notification_preferences np WHERE np.user_id=u.id AND np.marketing_enabled=true))
 AND (p_category_id IS NULL OR EXISTS(SELECT 1 FROM public.notification_preferences np WHERE np.user_id=u.id AND p_category_id=ANY(np.interested_category_ids)) OR EXISTS(
   SELECT 1 FROM public.listings l JOIN public.sellers s ON s.id=l.seller_id WHERE s.owner_id=u.id AND l.category_id=p_category_id AND l.status='published'))
 AND (p_niche_id IS NULL OR EXISTS(SELECT 1 FROM public.notification_preferences np WHERE np.user_id=u.id AND p_niche_id=ANY(np.interested_niche_ids)) OR EXISTS(
   SELECT 1 FROM public.sellers s WHERE s.owner_id=u.id AND s.niche_id=p_niche_id))
 AND private.geo_campaign_user_matches(u.id,p_country_code,p_region_id,p_city_id,p_locality_id,p_city,p_region,p_target_latitude,p_target_longitude,p_target_radius_km)
 AND (p_account_type IS NULL
   OR (p_account_type='buyer' AND NOT EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=u.id))
   OR (p_account_type='product_seller' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=u.id AND s.mode::text='product'))
   OR (p_account_type='service_provider' AND EXISTS(SELECT 1 FROM public.sellers s WHERE s.owner_id=u.id AND s.mode::text='service')))
 AND (p_campaign_kind='announcement' OR NOT EXISTS(
   SELECT 1 FROM public.push_campaign_recipients oldr JOIN public.push_campaigns oldc ON oldc.id=oldr.campaign_id
   WHERE oldr.user_id=u.id AND oldr.status='sent' AND oldr.sent_at>now()-interval '24 hours' AND oldc.campaign_kind='promotional'));
 RETURN coalesce(v_count,0);
END $function$


CREATE OR REPLACE FUNCTION public.admin_push_system_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE result jsonb;
BEGIN
 IF NOT coalesce(public.is_admin(),false) THEN RAISE EXCEPTION 'Admin access required' USING errcode='42501'; END IF;
 SELECT jsonb_build_object(
  'accounts',(SELECT count(*) FROM auth.users),
  'accounts_missing_notification_preferences',(SELECT count(*) FROM auth.users u WHERE NOT EXISTS(SELECT 1 FROM public.notification_preferences np WHERE np.user_id=u.id)),
  'notification_preference_records',(SELECT count(*) FROM public.notification_preferences),
  'marketing_opt_ins',(SELECT count(*) FROM public.notification_preferences WHERE marketing_enabled=true),
  'push_opt_ins',(SELECT count(*) FROM public.notification_preferences WHERE push_enabled=true),
  'marketing_and_push_opt_ins',(SELECT count(*) FROM public.notification_preferences WHERE marketing_enabled=true AND push_enabled=true),
  'users_with_active_devices',(SELECT count(DISTINCT user_id) FROM public.push_subscriptions WHERE is_active=true),
  'campaign_eligible_users',(SELECT count(DISTINCT u.id) FROM auth.users u WHERE EXISTS(SELECT 1 FROM public.push_subscriptions ps WHERE ps.user_id=u.id AND ps.is_active=true) AND NOT EXISTS(SELECT 1 FROM public.push_campaign_recipients r JOIN public.push_campaigns c ON c.id=r.campaign_id WHERE r.user_id=u.id AND r.status='sent' AND r.sent_at>now()-interval '24 hours' AND c.campaign_kind='promotional')),
  'registered_devices',(SELECT count(*) FROM public.push_subscriptions),
  'active_devices',(SELECT count(*) FROM public.push_subscriptions WHERE is_active),
  'inactive_devices',(SELECT count(*) FROM public.push_subscriptions WHERE NOT is_active),
  'expired_devices',(SELECT count(*) FROM public.push_subscriptions WHERE NOT is_active AND failure_count>0),
  'users_without_active_devices',greatest(0,(SELECT count(*) FROM auth.users)-(SELECT count(DISTINCT user_id) FROM public.push_subscriptions WHERE is_active)),
  'device_platforms',coalesce((SELECT jsonb_agg(jsonb_build_object('platform',platform,'devices',device_count)) FROM (SELECT coalesce(platform,'Unknown') platform,count(*) device_count FROM public.push_subscriptions GROUP BY platform ORDER BY count(*) DESC) d),'[]'::jsonb),
  'device_browsers',coalesce((SELECT jsonb_agg(jsonb_build_object('browser',browser,'devices',device_count)) FROM (SELECT coalesce(browser,'Unknown') browser,count(*) device_count FROM public.push_subscriptions GROUP BY browser ORDER BY count(*) DESC) d),'[]'::jsonb),
  'recent_devices',coalesce((SELECT jsonb_agg(jsonb_build_object('id',id,'user_id',user_id,'device_label',device_label,'platform',platform,'browser',browser,'is_active',is_active,'last_seen_at',last_seen_at,'created_at',created_at,'last_success_at',last_success_at)) FROM (SELECT id,user_id,device_label,platform,browser,is_active,last_seen_at,created_at,last_success_at FROM public.push_subscriptions ORDER BY last_seen_at DESC NULLS LAST LIMIT 30) d),'[]'::jsonb),
  'notification_records',(SELECT count(*) FROM public.notifications),
  'outbox_by_status',coalesce((SELECT jsonb_object_agg(status,n) FROM (SELECT status,count(*) n FROM public.push_dispatch_outbox GROUP BY status) q),'{}'::jsonb),
  'delivery_by_status',coalesce((SELECT jsonb_object_agg(status,n) FROM (SELECT status,count(*) n FROM public.notification_delivery_logs GROUP BY status) q),'{}'::jsonb),
  'delivery_failures',(SELECT count(*) FROM public.notification_delivery_logs WHERE status IN ('failed','expired_subscription')),
  'expired_subscriptions',(SELECT count(*) FROM public.notification_delivery_logs WHERE status='expired_subscription'),
  'delivery_retries',(SELECT coalesce(sum(attempt_count),0) FROM public.notification_delivery_logs),
  'new_accounts_30d',(SELECT count(*) FROM auth.users WHERE created_at>=now()-interval '30 days'),
  'google_signups_30d',(SELECT count(*) FROM auth.users WHERE created_at>=now()-interval '30 days' AND coalesce(raw_app_meta_data->>'provider','')='google'),
  'email_signups_30d',(SELECT count(*) FROM auth.users WHERE created_at>=now()-interval '30 days' AND coalesce(raw_app_meta_data->>'provider','email')='email'),
  'welcome_notifications',(SELECT count(*) FROM public.notifications WHERE type='welcome'),
  'welcome_push_accepted',(SELECT count(*) FROM public.notification_delivery_logs WHERE notification_type='welcome' AND status='sent'),
  'welcome_push_failed',(SELECT count(*) FROM public.notification_delivery_logs WHERE notification_type='welcome' AND status IN ('failed','expired_subscription')),
  'campaigns',(SELECT count(*) FROM public.push_campaigns),
  'campaign_recipients',(SELECT count(*) FROM public.push_campaign_recipients)
 ) INTO result;
 RETURN result;
END $function$


