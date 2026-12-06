-- Push campaign audience diagnostics and overload consistency.
-- Marketing consent remains opt-in; this migration does not change any user preferences.

CREATE OR REPLACE FUNCTION public.admin_push_system_overview()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE result jsonb;
BEGIN
  IF NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'Admin access required' USING errcode='42501';
  END IF;
  SELECT jsonb_build_object(
    'accounts',(SELECT count(*) FROM auth.users),
    'profiles',(SELECT count(*) FROM public.profiles),
    'accounts_missing_notification_preferences',(SELECT count(*) FROM auth.users u WHERE NOT EXISTS (SELECT 1 FROM public.notification_preferences np WHERE np.user_id=u.id)),
    'notification_preference_records',(SELECT count(*) FROM public.notification_preferences),
    'marketing_opt_ins',(SELECT count(*) FROM public.notification_preferences WHERE marketing_enabled=true),
    'push_opt_ins',(SELECT count(*) FROM public.notification_preferences WHERE push_enabled=true),
    'marketing_and_push_opt_ins',(SELECT count(*) FROM public.notification_preferences WHERE marketing_enabled=true AND push_enabled=true),
    'users_with_active_devices',(SELECT count(DISTINCT user_id) FROM public.push_subscriptions WHERE is_active=true),
    'campaign_eligible_users',(SELECT count(DISTINCT np.user_id)
      FROM public.notification_preferences np
      WHERE np.marketing_enabled=true AND np.push_enabled=true
      AND EXISTS (SELECT 1 FROM public.push_subscriptions ps WHERE ps.user_id=np.user_id AND ps.is_active=true)
      AND NOT EXISTS (SELECT 1 FROM public.push_campaign_recipients r WHERE r.user_id=np.user_id AND r.status='sent' AND r.sent_at>now()-interval '24 hours')),
    'registered_devices',(SELECT count(*) FROM public.push_subscriptions),
    'active_devices',(SELECT count(*) FROM public.push_subscriptions WHERE is_active),
    'inactive_devices',(SELECT count(*) FROM public.push_subscriptions WHERE NOT is_active),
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
END;
$function$;

-- Keep the historical five-argument preview overload on the same eligibility rules
-- as the current six-argument overload, including active devices and 24-hour suppression.
CREATE OR REPLACE FUNCTION public.admin_push_campaign_preview(
 p_category_id uuid DEFAULT NULL,
 p_niche_id uuid DEFAULT NULL,
 p_city text DEFAULT NULL,
 p_region text DEFAULT NULL,
 p_country_code text DEFAULT NULL
)
RETURNS integer
LANGUAGE sql
SECURITY INVOKER
SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT public.admin_push_campaign_preview(
   p_category_id, p_niche_id, p_city, p_region, p_country_code, NULL::text
 );
$function$;

-- Keep the historical ten-argument campaign creation overload consistent with the
-- current eleven-argument path so it cannot bypass active-device or suppression rules.
CREATE OR REPLACE FUNCTION public.admin_create_push_campaign(
 p_title text,
 p_body text,
 p_destination_url text,
 p_image_url text DEFAULT NULL,
 p_category_id uuid DEFAULT NULL,
 p_niche_id uuid DEFAULT NULL,
 p_city text DEFAULT NULL,
 p_region text DEFAULT NULL,
 p_country_code text DEFAULT NULL,
 p_confirm boolean DEFAULT false
)
RETURNS uuid
LANGUAGE sql
SECURITY INVOKER
SET search_path TO 'public', 'pg_temp'
AS $function$
 SELECT public.admin_create_push_campaign(
   p_title, p_body, p_destination_url, p_image_url, p_category_id,
   p_niche_id, p_city, p_region, p_country_code, p_confirm, NULL::text
 );
$function$;
