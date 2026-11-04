-- ============================================================================
-- Migration 0036: Marketplace Measurement, Engagement & Conversion Instrumentation
-- Phase 3C: Append-only telemetry for search clicks, views, and inquiries
-- ============================================================================

-- 1. Create table public.marketplace_events
CREATE TABLE IF NOT EXISTS public.marketplace_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_type text NOT NULL CHECK (event_type IN ('view', 'search_click', 'whatsapp_inquiry', 'telephone_inquiry')),
  entity_type text NOT NULL CHECK (entity_type IN ('product', 'service', 'showroom', 'cart')),
  entity_id uuid,
  seller_id uuid,
  search_event_id uuid REFERENCES public.search_events(id) ON DELETE SET NULL,
  rank_position integer CHECK (rank_position IS NULL OR rank_position >= 1),
  source_component text CHECK (source_component IS NULL OR char_length(source_component) <= 100),
  referrer_source text CHECK (referrer_source IS NULL OR char_length(referrer_source) <= 100),
  session_id text NOT NULL CHECK (char_length(session_id) <= 128),
  user_id uuid,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

-- 2. Indexes for efficient aggregation, deduplication, and seller reporting
CREATE INDEX IF NOT EXISTS idx_marketplace_events_type_created 
  ON public.marketplace_events(event_type, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_marketplace_events_entity 
  ON public.marketplace_events(entity_type, entity_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_marketplace_events_seller 
  ON public.marketplace_events(seller_id, created_at DESC) 
  WHERE seller_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_marketplace_events_search 
  ON public.marketplace_events(search_event_id) 
  WHERE search_event_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_marketplace_events_dedupe 
  ON public.marketplace_events(session_id, entity_type, entity_id, created_at DESC);

-- 3. Row Level Security & Access Control
ALTER TABLE public.marketplace_events ENABLE ROW LEVEL SECURITY;

-- Allow INSERT with strict validation checks
DROP POLICY IF EXISTS marketplace_events_insert_all ON public.marketplace_events;
CREATE POLICY marketplace_events_insert_all ON public.marketplace_events
  FOR INSERT TO anon, authenticated, service_role
  WITH CHECK (
    char_length(session_id) >= 8 
    AND char_length(session_id) <= 128
    AND event_type IN ('view', 'search_click', 'whatsapp_inquiry', 'telephone_inquiry')
    AND entity_type IN ('product', 'service', 'showroom', 'cart')
  );

-- Strictly restrict SELECT to administrators and service role
DROP POLICY IF EXISTS marketplace_events_select_admin ON public.marketplace_events;
CREATE POLICY marketplace_events_select_admin ON public.marketplace_events
  FOR SELECT TO authenticated, service_role
  USING (public.is_admin() OR auth.role() = 'service_role');

-- Grant permissions (No public UPDATE or DELETE)
GRANT INSERT ON public.marketplace_events TO anon, authenticated, service_role;
GRANT SELECT ON public.marketplace_events TO service_role;

-- 4. Ingestion & Deduplication RPC: record_marketplace_event
CREATE OR REPLACE FUNCTION public.record_marketplace_event(
  p_event_type text,
  p_entity_type text,
  p_entity_id uuid DEFAULT NULL,
  p_seller_id uuid DEFAULT NULL,
  p_search_event_id uuid DEFAULT NULL,
  p_rank_position integer DEFAULT NULL,
  p_source_component text DEFAULT NULL,
  p_referrer_source text DEFAULT NULL,
  p_session_id text DEFAULT '',
  p_metadata jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid;
  v_session text;
  v_recent_id uuid;
  v_inserted_id uuid;
BEGIN
  -- Validate basic inputs
  IF p_event_type IS NULL OR p_event_type NOT IN ('view', 'search_click', 'whatsapp_inquiry', 'telephone_inquiry') THEN
    RETURN jsonb_build_object('recorded', false, 'error', 'Invalid event_type');
  END IF;

  IF p_entity_type IS NULL OR p_entity_type NOT IN ('product', 'service', 'showroom', 'cart') THEN
    RETURN jsonb_build_object('recorded', false, 'error', 'Invalid entity_type');
  END IF;

  v_session := trim(COALESCE(p_session_id, ''));
  IF length(v_session) < 8 THEN
    RETURN jsonb_build_object('recorded', false, 'error', 'Invalid session_id');
  END IF;

  v_user_id := auth.uid();

  -- Deduplication Rule 1: Product / Service / Showroom Views
  -- Prevent page refreshes / repeated visits from skewing view counts within 30 minutes
  IF p_event_type = 'view' AND p_entity_id IS NOT NULL THEN
    SELECT id INTO v_recent_id
    FROM public.marketplace_events
    WHERE session_id = v_session
      AND event_type = 'view'
      AND entity_type = p_entity_type
      AND entity_id = p_entity_id
      AND created_at > clock_timestamp() - interval '30 minutes'
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_recent_id IS NOT NULL THEN
      RETURN jsonb_build_object('recorded', false, 'deduplicated', true, 'existing_id', v_recent_id);
    END IF;
  END IF;

  -- Deduplication Rule 2: WhatsApp & Telephone Clicks
  -- Prevent rapid double-clicks (e.g. within 5 seconds for same session and entity)
  IF p_event_type IN ('whatsapp_inquiry', 'telephone_inquiry') THEN
    SELECT id INTO v_recent_id
    FROM public.marketplace_events
    WHERE session_id = v_session
      AND event_type = p_event_type
      AND entity_type = p_entity_type
      AND (
        (p_entity_id IS NOT NULL AND entity_id = p_entity_id)
        OR (p_entity_id IS NULL AND p_seller_id IS NOT NULL AND seller_id = p_seller_id)
      )
      AND created_at > clock_timestamp() - interval '5 seconds'
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_recent_id IS NOT NULL THEN
      RETURN jsonb_build_object('recorded', false, 'deduplicated', true, 'existing_id', v_recent_id);
    END IF;
  END IF;

  -- Workstream A Compatibility: If this is a search click with an originating search_event_id,
  -- backfill search_events.selected_id and selected_type if not yet set
  IF p_event_type = 'search_click' AND p_search_event_id IS NOT NULL AND p_entity_id IS NOT NULL THEN
    UPDATE public.search_events
    SET selected_id = p_entity_id,
        selected_type = p_entity_type
    WHERE id = p_search_event_id
      AND selected_id IS NULL;
  END IF;

  -- Insert the event record
  INSERT INTO public.marketplace_events (
    event_type,
    entity_type,
    entity_id,
    seller_id,
    search_event_id,
    rank_position,
    source_component,
    referrer_source,
    session_id,
    user_id,
    metadata,
    created_at
  ) VALUES (
    p_event_type,
    p_entity_type,
    p_entity_id,
    p_seller_id,
    p_search_event_id,
    p_rank_position,
    substring(trim(COALESCE(p_source_component, '')) from 1 for 100),
    substring(trim(COALESCE(p_referrer_source, '')) from 1 for 100),
    v_session,
    v_user_id,
    COALESCE(p_metadata, '{}'::jsonb),
    clock_timestamp()
  )
  RETURNING id INTO v_inserted_id;

  RETURN jsonb_build_object('recorded', true, 'id', v_inserted_id);
END;
$$;

GRANT EXECUTE ON FUNCTION public.record_marketplace_event TO anon, authenticated, service_role;
