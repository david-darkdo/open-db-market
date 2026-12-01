-- Keep top product/service rankings aligned with the selected seller analytics period.
-- The range RPC aggregates totals over the complete period and limits daily trend rows to the most recent 120 days.
CREATE OR REPLACE FUNCTION public.get_seller_analytics_range(
  p_seller_id uuid,
  p_period text DEFAULT 'last_30_days',
  p_start timestamptz DEFAULT NULL,
  p_end timestamptz DEFAULT now()
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE
  v_period text := coalesce(nullif(btrim(p_period),''),'last_30_days');
  v_end timestamptz := coalesce(p_end,now());
  v_start timestamptz;
  v_label text;
  v_base jsonb;
  v_metrics jsonb;
  v_products jsonb;
  v_top_products jsonb;
  v_top_services jsonb;
  v_daily jsonb;
BEGIN
  IF auth.uid() IS NULL OR (NOT public.is_admin() AND NOT public.owns_seller(p_seller_id)) THEN RAISE EXCEPTION 'NOT_AUTHORIZED'; END IF;
  IF v_period='lifetime' THEN
    SELECT created_at INTO v_start FROM public.sellers WHERE id=p_seller_id;
    IF v_start IS NULL THEN RAISE EXCEPTION 'SELLER_NOT_FOUND'; END IF;
    v_label := 'Lifetime';
  ELSIF v_period='custom' THEN
    IF p_start IS NULL OR p_end IS NULL OR v_end<=p_start OR v_end-p_start>interval '3660 days' THEN RAISE EXCEPTION 'INVALID_DATE_RANGE'; END IF;
    v_start := p_start; v_label := 'Custom range';
  ELSE
    IF v_period !~ '^last_(30|60|90|120)_days$' THEN RAISE EXCEPTION 'INVALID_PERIOD'; END IF;
    v_start := v_end - (substring(v_period from '^last_([0-9]+)_days$')::integer || ' days')::interval;
    v_label := 'Last ' || substring(v_period from '^last_([0-9]+)_days$') || ' days';
  END IF;
  IF v_start IS NULL OR v_end<=v_start THEN RAISE EXCEPTION 'INVALID_DATE_RANGE'; END IF;
  v_base := public.get_seller_analytics(p_seller_id,90,'rolling_days');
  WITH ev AS (SELECT * FROM public.marketplace_events WHERE seller_id=p_seller_id AND created_at>=v_start AND created_at<v_end)
  SELECT jsonb_build_object(
    'product_views',count(*) FILTER(WHERE event_type='view' AND entity_type='product'),
    'product_card_clicks',count(*) FILTER(WHERE event_type IN ('card_click','search_click') AND entity_type='product'),
    'product_search_clicks',count(*) FILTER(WHERE event_type='search_click' AND entity_type='product'),
    'product_whatsapp_inquiries',count(*) FILTER(WHERE event_type='whatsapp_inquiry' AND entity_type='product'),
    'service_views',count(*) FILTER(WHERE event_type='view' AND entity_type='service'),
    'service_card_clicks',count(*) FILTER(WHERE event_type IN ('card_click','search_click') AND entity_type='service'),
    'service_search_clicks',count(*) FILTER(WHERE event_type='search_click' AND entity_type='service'),
    'service_whatsapp_inquiries',count(*) FILTER(WHERE event_type='whatsapp_inquiry' AND entity_type='service'),
    'showroom_views',count(*) FILTER(WHERE event_type='view' AND entity_type='showroom'),
    'showroom_unique_sessions',count(DISTINCT session_id) FILTER(WHERE event_type='view' AND entity_type='showroom'),
    'showroom_whatsapp_inquiries',count(*) FILTER(WHERE event_type='whatsapp_inquiry' AND entity_type='showroom'),
    'cart_inquiries',count(*) FILTER(WHERE event_type='whatsapp_inquiry' AND entity_type='cart'),
    'total_views',count(*) FILTER(WHERE event_type='view'),
    'total_card_clicks',count(*) FILTER(WHERE event_type IN ('card_click','search_click')),
    'total_search_clicks',count(*) FILTER(WHERE event_type='search_click'),
    'total_whatsapp_inquiries',count(*) FILTER(WHERE event_type='whatsapp_inquiry'),
    'total_telephone_inquiries',count(*) FILTER(WHERE event_type='telephone_inquiry'),
    'total_engagement_events',count(*)
  ) INTO v_metrics FROM ev;
  WITH per_item AS (
    SELECT l.id,count(e.id) FILTER(WHERE e.event_type='view') views,
      count(e.id) FILTER(WHERE e.event_type IN ('card_click','search_click')) card_clicks,
      count(e.id) FILTER(WHERE e.event_type='search_click') search_clicks,
      count(e.id) FILTER(WHERE e.event_type='whatsapp_inquiry') whatsapp_inquiries
    FROM public.listings l LEFT JOIN public.marketplace_events e
      ON e.entity_id=l.id AND e.entity_type='product' AND e.seller_id=p_seller_id AND e.created_at>=v_start AND e.created_at<v_end
    WHERE l.seller_id=p_seller_id GROUP BY l.id
  )
  SELECT coalesce(jsonb_object_agg(id::text,jsonb_build_object('views',views,'card_clicks',card_clicks,'search_clicks',search_clicks,'whatsapp_inquiries',whatsapp_inquiries)),'{}'::jsonb)
  INTO v_products FROM per_item;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.whatsapp_inquiries DESC,x.card_clicks DESC,x.views DESC),'[]'::jsonb)
  INTO v_top_products FROM (
    SELECT l.id,l.title,l.slug,l.status,
      count(e.id) FILTER(WHERE e.event_type='view') views,
      count(e.id) FILTER(WHERE e.event_type IN ('card_click','search_click')) card_clicks,
      count(e.id) FILTER(WHERE e.event_type='search_click') search_clicks,
      count(e.id) FILTER(WHERE e.event_type='whatsapp_inquiry') whatsapp_inquiries
    FROM public.listings l LEFT JOIN public.marketplace_events e
      ON e.entity_id=l.id AND e.entity_type='product' AND e.seller_id=p_seller_id AND e.created_at>=v_start AND e.created_at<v_end
    WHERE l.seller_id=p_seller_id AND l.status='published'
    GROUP BY l.id,l.title,l.slug,l.status ORDER BY whatsapp_inquiries DESC,card_clicks DESC,views DESC LIMIT 15
  ) x;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.whatsapp_inquiries DESC,x.card_clicks DESC,x.views DESC),'[]'::jsonb)
  INTO v_top_services FROM (
    SELECT sv.id,sv.title,sv.slug,sv.status,
      count(e.id) FILTER(WHERE e.event_type='view') views,
      count(e.id) FILTER(WHERE e.event_type IN ('card_click','search_click')) card_clicks,
      count(e.id) FILTER(WHERE e.event_type='search_click') search_clicks,
      count(e.id) FILTER(WHERE e.event_type='whatsapp_inquiry') whatsapp_inquiries
    FROM public.services sv LEFT JOIN public.marketplace_events e
      ON e.entity_id=sv.id AND e.entity_type='service' AND e.seller_id=p_seller_id AND e.created_at>=v_start AND e.created_at<v_end
    WHERE sv.seller_id=p_seller_id AND sv.status='published'
    GROUP BY sv.id,sv.title,sv.slug,sv.status ORDER BY whatsapp_inquiries DESC,card_clicks DESC,views DESC LIMIT 15
  ) x;
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'day',d::date,'showroom_visits',count(e.id) FILTER(WHERE e.event_type='view' AND e.entity_type='showroom'),
    'views',count(e.id) FILTER(WHERE e.event_type='view'),
    'card_clicks',count(e.id) FILTER(WHERE e.event_type IN ('card_click','search_click')),
    'search_clicks',count(e.id) FILTER(WHERE e.event_type='search_click'),
    'inquiries',count(e.id) FILTER(WHERE e.event_type='whatsapp_inquiry')
  ) ORDER BY d),'[]'::jsonb) INTO v_daily
  FROM generate_series(greatest(v_start::date,current_date-120),least(v_end::date,current_date),interval '1 day') d
  LEFT JOIN public.marketplace_events e ON e.seller_id=p_seller_id AND e.created_at>=d AND e.created_at<d+interval '1 day';
  RETURN v_base || jsonb_build_object(
    'period_mode',v_period,'period_key',v_period,'period_label',v_label,'is_partial_period',false,
    'period_start',to_char(v_start::date,'YYYY-MM-DD'),'period_end',to_char(least(v_end::date,current_date),'YYYY-MM-DD'),
    'time_window_days',greatest(1,ceil(extract(epoch from (v_end-v_start))/86400)::integer),
    'metrics',v_metrics,'product_metrics_by_id',v_products,'top_products',v_top_products,'top_services',v_top_services,'daily_trend',v_daily
  );
END $$;
REVOKE ALL ON FUNCTION public.get_seller_analytics_range(uuid,text,timestamptz,timestamptz) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_seller_analytics_range(uuid,text,timestamptz,timestamptz) TO authenticated,service_role;
