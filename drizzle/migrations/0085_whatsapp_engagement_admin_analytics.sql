-- WhatsApp engagement analytics reuses marketplace_events and preserves legacy whatsapp_inquiry records.
CREATE OR REPLACE FUNCTION public.admin_whatsapp_engagement_analytics(
  p_start timestamptz DEFAULT now()-interval '30 days',
  p_end timestamptz DEFAULT now(),
  p_limit integer DEFAULT 50,
  p_offset integer DEFAULT 0
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_start timestamptz:=coalesce(p_start,now()-interval '30 days');
 v_end timestamptz:=coalesce(p_end,now()); v_limit integer:=greatest(1,least(coalesce(p_limit,50),100));
 v_offset integer:=greatest(0,coalesce(p_offset,0)); v_result jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
 IF v_end<=v_start OR v_end-v_start>interval '366 days' THEN RAISE EXCEPTION 'INVALID_DATE_RANGE'; END IF;
 WITH ev AS (
  SELECT e.*,coalesce(e.metadata->>'inquiry_ref','') inquiry_ref,
   coalesce(e.metadata->>'device_type','unknown') device_type,
   coalesce(e.metadata->>'destination_number','') destination_number,
   coalesce(e.metadata->>'page_url','') page_url
  FROM public.marketplace_events e
  WHERE e.event_type='whatsapp_inquiry' AND e.created_at>=v_start AND e.created_at<v_end
 ), metrics AS (
  SELECT count(*) total_clicks,
   count(DISTINCT coalesce(user_id::text,'anon:'||session_id)) unique_visitors,
   count(*) FILTER(WHERE entity_type='product') product_inquiries,
   count(*) FILTER(WHERE entity_type='showroom') showroom_inquiries,
   count(*) FILTER(WHERE entity_type='cart') cart_inquiries,
   count(DISTINCT seller_id) FILTER(WHERE seller_id IS NOT NULL) sellers_contacted
  FROM ev
 ), products AS (
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.clicks DESC),'[]'::jsonb) rows FROM (
   SELECT e.entity_id product_id,l.title product_name,e.seller_id,
    coalesce(sf.display_name,s.display_name,'Seller') seller_name,count(*) clicks,
    count(DISTINCT coalesce(e.user_id::text,'anon:'||e.session_id)) unique_visitors,max(e.created_at) last_inquiry
   FROM ev e LEFT JOIN public.listings l ON l.id=e.entity_id
   LEFT JOIN public.sellers s ON s.id=e.seller_id
   LEFT JOIN public.storefronts sf ON sf.seller_id=e.seller_id
   WHERE e.entity_type='product' GROUP BY e.entity_id,l.title,e.seller_id,s.display_name,sf.display_name
   ORDER BY clicks DESC LIMIT 100
  ) x
 ), sellers AS (
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.clicks DESC),'[]'::jsonb) rows FROM (
   SELECT e.seller_id,coalesce(sf.display_name,s.display_name,'Seller') seller_name,count(*) clicks,
    count(DISTINCT e.entity_id) FILTER(WHERE e.entity_type='product') products_generating_inquiries,
    (SELECT l.title FROM ev e2 LEFT JOIN public.listings l ON l.id=e2.entity_id
      WHERE e2.seller_id=e.seller_id AND e2.entity_type='product'
      GROUP BY l.title ORDER BY count(*) DESC LIMIT 1) most_contacted_product,
    max(e.created_at) last_inquiry
   FROM ev e LEFT JOIN public.sellers s ON s.id=e.seller_id
   LEFT JOIN public.storefronts sf ON sf.seller_id=e.seller_id
   WHERE e.seller_id IS NOT NULL GROUP BY e.seller_id,s.display_name,sf.display_name
   ORDER BY clicks DESC LIMIT 100
  ) x
 ), activity AS (
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC),'[]'::jsonb) rows FROM (
   SELECT e.id,e.created_at,e.user_id,e.session_id,e.entity_type,e.entity_id,e.seller_id,
    e.source_component,e.referrer_source,e.inquiry_ref,e.device_type,e.destination_number,e.page_url,
    coalesce(l.title,sv.title,sf.display_name,s.display_name,initcap(e.entity_type)) entity_name,
    coalesce(sf.display_name,s.display_name,'—') seller_name
   FROM ev e LEFT JOIN public.listings l ON e.entity_type='product' AND l.id=e.entity_id
   LEFT JOIN public.services sv ON e.entity_type='service' AND sv.id=e.entity_id
   LEFT JOIN public.sellers s ON s.id=e.seller_id
   LEFT JOIN public.storefronts sf ON sf.seller_id=e.seller_id
   ORDER BY e.created_at DESC LIMIT v_limit OFFSET v_offset
  ) x
 )
 SELECT jsonb_build_object('start',v_start,'end',v_end,'metrics',(SELECT to_jsonb(metrics.*) FROM metrics),
  'products',(SELECT rows FROM products),'sellers',(SELECT rows FROM sellers),
  'activity',(SELECT rows FROM activity),'limit',v_limit,'offset',v_offset,
  'has_more',(SELECT count(*) FROM ev)>v_offset+v_limit)
 INTO v_result;
 RETURN v_result;
END $$;
REVOKE ALL ON FUNCTION public.admin_whatsapp_engagement_analytics(timestamptz,timestamptz,integer,integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_whatsapp_engagement_analytics(timestamptz,timestamptz,integer,integer) TO authenticated,service_role;
CREATE INDEX IF NOT EXISTS marketplace_events_whatsapp_created_idx ON public.marketplace_events(created_at DESC) WHERE event_type='whatsapp_inquiry';
CREATE INDEX IF NOT EXISTS marketplace_events_whatsapp_seller_idx ON public.marketplace_events(seller_id,created_at DESC) WHERE event_type='whatsapp_inquiry';
CREATE INDEX IF NOT EXISTS marketplace_events_whatsapp_entity_idx ON public.marketplace_events(entity_type,entity_id,created_at DESC) WHERE event_type='whatsapp_inquiry';