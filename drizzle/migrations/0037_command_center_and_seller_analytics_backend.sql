-- ============================================================================
-- Migration 0037: Command Center & Seller Analytics Backend Foundation
-- Phase 3D: High-performance aggregated analytical RPCs with strict ownership
-- ============================================================================

-- 1. get_command_center_telemetry
-- Administrative aggregation for platform overview, search intelligence, telemetry funnel & SEO outbox
CREATE OR REPLACE FUNCTION public.get_command_center_telemetry(p_days integer DEFAULT 30)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_days integer := greatest(1, least(coalesce(p_days, 30), 90));
  v_payload jsonb;
BEGIN
  -- Strict administrative gate
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  WITH search_metrics AS (
    SELECT
      count(*) AS total_searches,
      count(*) FILTER (WHERE results_count = 0) AS zero_result_searches,
      round(
        CASE WHEN count(*) > 0
          THEN (count(*) FILTER (WHERE results_count = 0)::numeric / count(*)::numeric) * 100.0
          ELSE 0.0
        END, 1
      ) AS zero_result_rate_pct,
      round(avg(duration_ms)::numeric, 1) AS avg_duration_ms,
      count(DISTINCT query_normalized) AS unique_queries
    FROM public.search_events
    WHERE created_at > clock_timestamp() - (v_days || ' days')::interval
  ),
  event_metrics AS (
    SELECT
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'product') AS product_views,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'service') AS service_views,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_views,
      count(*) FILTER (WHERE event_type = 'search_click') AS search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry') AS whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'cart') AS cart_inquiries,
      count(*) AS total_events
    FROM public.marketplace_events
    WHERE created_at > clock_timestamp() - (v_days || ' days')::interval
  ),
  top_searches AS (
    SELECT coalesce(jsonb_agg(sub), '[]'::jsonb) AS top_searches
    FROM (
      SELECT
        query_raw,
        query_normalized,
        count(*) AS query_count,
        round(avg(results_count)::numeric, 1) AS avg_results
      FROM public.search_events
      WHERE created_at > clock_timestamp() - (v_days || ' days')::interval
      GROUP BY query_raw, query_normalized
      ORDER BY query_count DESC
      LIMIT 10
    ) sub
  ),
  zero_searches AS (
    SELECT coalesce(jsonb_agg(sub), '[]'::jsonb) AS zero_searches
    FROM (
      SELECT
        query_raw,
        query_normalized,
        count(*) AS query_count,
        max(created_at) AS last_seen
      FROM public.search_events
      WHERE results_count = 0
        AND created_at > clock_timestamp() - (v_days || ' days')::interval
      GROUP BY query_raw, query_normalized
      ORDER BY query_count DESC
      LIMIT 10
    ) sub
  ),
  outbox_metrics AS (
    SELECT coalesce(jsonb_object_agg(status, count), '{}'::jsonb) AS outbox_by_status
    FROM (
      SELECT status, count(*) AS count
      FROM public.seo_discovery_outbox
      GROUP BY status
    ) s
  )
  SELECT
    jsonb_build_object(
      'time_window_days', v_days,
      'overview', jsonb_build_object(
        'total_listings', (SELECT count(*) FROM public.listings),
        'published_listings', (SELECT count(*) FROM public.listings WHERE status = 'published'),
        'total_services', (SELECT count(*) FROM public.services),
        'published_services', (SELECT count(*) FROM public.services WHERE status = 'published'),
        'total_storefronts', (SELECT count(*) FROM public.storefronts),
        'active_sellers', (SELECT count(*) FROM public.sellers WHERE status = 'active'),
        'catalogue_families', (SELECT count(*) FROM public.catalogue_families WHERE is_active = true)
      ),
      'search', (SELECT to_jsonb(search_metrics.*) FROM search_metrics),
      'top_queries', (SELECT top_searches FROM top_searches),
      'zero_result_queries', (SELECT zero_searches FROM zero_searches),
      'events', (SELECT to_jsonb(event_metrics.*) FROM event_metrics),
      'seo_outbox', (SELECT outbox_by_status FROM outbox_metrics)
    ) INTO v_payload;

  RETURN v_payload;
END;
$$;

-- 2. get_seller_analytics
-- Scoped seller performance metrics with strict ownership boundary
CREATE OR REPLACE FUNCTION public.get_seller_analytics(
  p_seller_id uuid,
  p_days integer DEFAULT 30
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_days integer := greatest(1, least(coalesce(p_days, 30), 90));
  v_seller record;
  v_store record;
  v_payload jsonb;
BEGIN
  -- Strict authorization: caller must be admin OR the owner of the requested seller
  IF auth.uid() IS NULL OR (NOT public.is_admin() AND NOT public.owns_seller(p_seller_id)) THEN
    RAISE EXCEPTION 'NOT_AUTHORIZED';
  END IF;

  SELECT id, mode, status, owner_id INTO v_seller
  FROM public.sellers
  WHERE id = p_seller_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'SELLER_NOT_FOUND';
  END IF;

  SELECT display_name, slug INTO v_store
  FROM public.storefronts
  WHERE seller_id = p_seller_id;

  WITH seller_events AS (
    SELECT *
    FROM public.marketplace_events
    WHERE seller_id = p_seller_id
      AND created_at > clock_timestamp() - (v_days || ' days')::interval
  ),
  overall_metrics AS (
    SELECT
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'product') AS product_views,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'product') AS product_search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'product') AS product_whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'service') AS service_views,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'service') AS service_search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'service') AS service_whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_views,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'showroom') AS showroom_whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'cart') AS cart_inquiries,
      count(*) FILTER (WHERE event_type = 'view') AS total_views,
      count(*) FILTER (WHERE event_type = 'search_click') AS total_search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry') AS total_whatsapp_inquiries,
      count(*) AS total_engagement_events
    FROM seller_events
  ),
  top_products AS (
    SELECT coalesce(jsonb_agg(p), '[]'::jsonb) AS listings
    FROM (
      SELECT
        l.id,
        l.title,
        l.slug,
        count(*) FILTER (WHERE e.event_type = 'view') AS views,
        count(*) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(*) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS whatsapp_inquiries
      FROM public.listings l
      LEFT JOIN seller_events e ON e.entity_id = l.id
      WHERE l.seller_id = p_seller_id AND l.status = 'published'
      GROUP BY l.id, l.title, l.slug
      ORDER BY whatsapp_inquiries DESC, search_clicks DESC, views DESC
      LIMIT 10
    ) p
  ),
  top_services AS (
    SELECT coalesce(jsonb_agg(s), '[]'::jsonb) AS services
    FROM (
      SELECT
        sv.id,
        sv.title,
        sv.slug,
        count(*) FILTER (WHERE e.event_type = 'view') AS views,
        count(*) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(*) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS whatsapp_inquiries
      FROM public.services sv
      LEFT JOIN seller_events e ON e.entity_id = sv.id
      WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
      GROUP BY sv.id, sv.title, sv.slug
      ORDER BY whatsapp_inquiries DESC, search_clicks DESC, views DESC
      LIMIT 10
    ) s
  ),
  daily_trend AS (
    SELECT coalesce(jsonb_agg(d ORDER BY d.day), '[]'::jsonb) AS trend
    FROM (
      SELECT
        dt::date AS day,
        count(e.id) FILTER (WHERE e.event_type = 'view') AS views,
        count(e.id) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS inquiries
      FROM generate_series(
        (current_date - (v_days - 1)),
        current_date,
        interval '1 day'
      ) dt
      LEFT JOIN seller_events e ON e.created_at::date = dt::date
      GROUP BY dt::date
    ) d
  )
  SELECT
    jsonb_build_object(
      'seller_id', p_seller_id,
      'store_name', v_store.display_name,
      'store_slug', v_store.slug,
      'mode', v_seller.mode,
      'status', v_seller.status,
      'time_window_days', v_days,
      'metrics', (SELECT to_jsonb(overall_metrics.*) FROM overall_metrics),
      'top_products', (SELECT listings FROM top_products),
      'top_services', (SELECT services FROM top_services),
      'daily_trend', (SELECT trend FROM daily_trend)
    ) INTO v_payload;

  RETURN v_payload;
END;
$$;

-- 3. Security, Revocations and Grants
REVOKE EXECUTE ON FUNCTION public.get_command_center_telemetry(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_command_center_telemetry(integer) TO authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.get_seller_analytics(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_seller_analytics(uuid, integer) TO authenticated, service_role;
