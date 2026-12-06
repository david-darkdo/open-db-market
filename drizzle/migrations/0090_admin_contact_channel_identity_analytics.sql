CREATE OR REPLACE FUNCTION public.admin_contact_channel_summary(
  p_start timestamptz DEFAULT now()-interval '30 days',
  p_end timestamptz DEFAULT now(),
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public,auth,pg_temp AS $$
DECLARE
  v_start timestamptz := coalesce(p_start,now()-interval '30 days');
  v_end timestamptz := coalesce(p_end,now());
  v_limit integer := greatest(1,least(coalesce(p_limit,50),100));
  v_offset integer := greatest(0,coalesce(p_offset,0));
  v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF v_end<=v_start OR v_end-v_start>interval '366 days' THEN RAISE EXCEPTION 'INVALID_DATE_RANGE'; END IF;
  WITH ev AS (
    SELECT e.*, coalesce(e.metadata->>'inquiry_ref','') inquiry_ref,
      coalesce(e.metadata->>'device_type','unknown') device_type,
      coalesce(e.metadata->>'destination_number','') destination_number
    FROM public.marketplace_events e
    WHERE e.event_type IN ('whatsapp_inquiry','telephone_inquiry')
      AND e.created_at>=v_start AND e.created_at<v_end
  ),
  metrics AS (
    SELECT count(*) total_contact_clicks,
      count(*) FILTER(WHERE event_type='whatsapp_inquiry') whatsapp_clicks,
      count(*) FILTER(WHERE event_type='telephone_inquiry') telephone_clicks,
      count(DISTINCT coalesce(user_id::text,'anon:'||session_id)) unique_visitors,
      count(DISTINCT user_id) FILTER(WHERE user_id IS NOT NULL) authenticated_customers,
      count(DISTINCT seller_id) FILTER(WHERE seller_id IS NOT NULL) sellers_contacted
    FROM ev
  ),
  activity AS (
    SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC),'[]'::jsonb) rows
    FROM (
      SELECT e.id,e.created_at,e.event_type,e.user_id,e.session_id,e.entity_type,e.entity_id,e.seller_id,
        e.source_component,e.referrer_source,e.inquiry_ref,e.device_type,e.destination_number,
        u.email customer_email, u.phone customer_phone,
        coalesce(l.title,sv.title,sf.display_name,initcap(e.entity_type)) entity_name,
        coalesce(sf.display_name,'—') seller_name
      FROM ev e
      LEFT JOIN auth.users u ON u.id=e.user_id
      LEFT JOIN public.listings l ON e.entity_type='product' AND l.id=e.entity_id
      LEFT JOIN public.services sv ON e.entity_type='service' AND sv.id=e.entity_id
      LEFT JOIN public.storefronts sf ON sf.seller_id=e.seller_id
      ORDER BY e.created_at DESC LIMIT v_limit OFFSET v_offset
    ) x
  )
  SELECT jsonb_build_object('start',v_start,'end',v_end,
    'metrics',(SELECT to_jsonb(metrics.*) FROM metrics),
    'activity',(SELECT rows FROM activity),'limit',v_limit,'offset',v_offset,
    'has_more',(SELECT count(*) FROM ev)>v_offset+v_limit)
  INTO v_result;
  RETURN v_result;
END $$;
REVOKE ALL ON FUNCTION public.admin_contact_channel_summary(timestamptz,timestamptz,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_contact_channel_summary(timestamptz,timestamptz,integer,integer) TO authenticated,service_role;
CREATE INDEX IF NOT EXISTS marketplace_events_contact_channel_created_idx
  ON public.marketplace_events(event_type,created_at DESC)
  WHERE event_type IN ('whatsapp_inquiry','telephone_inquiry');
