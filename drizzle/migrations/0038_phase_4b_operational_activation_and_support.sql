-- ============================================================================
-- Migration 0038: Phase 4B — Command Center Activation, Business Performance
-- Intelligence, Subscription Target-Mode Guard & Customer Support Centre
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. TELEMETRY ENHANCEMENTS: Card Clicks, Seller Attribution & Owner Exclusion
-- ----------------------------------------------------------------------------

ALTER TABLE public.marketplace_events
  DROP CONSTRAINT IF EXISTS marketplace_events_event_type_check;

ALTER TABLE public.marketplace_events
  ADD CONSTRAINT marketplace_events_event_type_check
  CHECK (event_type IN ('view', 'search_click', 'card_click', 'whatsapp_inquiry', 'telephone_inquiry'));

DROP POLICY IF EXISTS marketplace_events_insert_all ON public.marketplace_events;
CREATE POLICY marketplace_events_insert_all ON public.marketplace_events
  FOR INSERT TO anon, authenticated, service_role
  WITH CHECK (
    char_length(session_id) >= 8
    AND char_length(session_id) <= 128
    AND event_type IN ('view', 'search_click', 'card_click', 'whatsapp_inquiry', 'telephone_inquiry')
    AND entity_type IN ('product', 'service', 'showroom', 'cart')
  );

-- Backfill missing seller_id on existing marketplace_events rows
UPDATE public.marketplace_events e
SET seller_id = l.seller_id
FROM public.listings l
WHERE e.entity_type = 'product'
  AND e.entity_id = l.id
  AND e.seller_id IS NULL;

UPDATE public.marketplace_events e
SET seller_id = s.seller_id
FROM public.services s
WHERE e.entity_type = 'service'
  AND e.entity_id = s.id
  AND e.seller_id IS NULL;

UPDATE public.marketplace_events e
SET seller_id = COALESCE(
  (SELECT id FROM public.sellers WHERE id = e.entity_id),
  (SELECT seller_id FROM public.storefronts WHERE id = e.entity_id)
)
WHERE e.entity_type = 'showroom'
  AND e.entity_id IS NOT NULL
  AND e.seller_id IS NULL;

-- Upgrade record_marketplace_event with automatic seller_id resolution,
-- owner self-engagement exclusion, and card_click support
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
  v_seller_id uuid;
  v_entity_id uuid;
  v_recent_id uuid;
  v_inserted_id uuid;
BEGIN
  IF p_event_type IS NULL OR p_event_type NOT IN ('view', 'search_click', 'card_click', 'whatsapp_inquiry', 'telephone_inquiry') THEN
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
  v_entity_id := p_entity_id;
  v_seller_id := p_seller_id;

  -- Automatically resolve seller_id when omitted
  IF v_seller_id IS NULL AND v_entity_id IS NOT NULL THEN
    IF p_entity_type = 'product' THEN
      SELECT seller_id INTO v_seller_id FROM public.listings WHERE id = v_entity_id;
    ELSIF p_entity_type = 'service' THEN
      SELECT seller_id INTO v_seller_id FROM public.services WHERE id = v_entity_id;
    ELSIF p_entity_type = 'showroom' THEN
      SELECT id INTO v_seller_id FROM public.sellers WHERE id = v_entity_id;
      IF v_seller_id IS NULL THEN
        SELECT seller_id INTO v_seller_id FROM public.storefronts WHERE id = v_entity_id;
      END IF;
    END IF;
  END IF;

  -- Normalize showroom entity_id to seller_id for consistent showroom analytics
  IF p_entity_type = 'showroom' AND v_seller_id IS NOT NULL THEN
    v_entity_id := v_seller_id;
  END IF;

  -- Owner Self-Visit / Self-Click Exclusion:
  -- Never count a seller's own visits or clicks on their own showroom/products/services
  IF v_user_id IS NOT NULL AND v_seller_id IS NOT NULL THEN
    IF EXISTS (
      SELECT 1 FROM public.sellers
      WHERE id = v_seller_id AND owner_id = v_user_id
    ) THEN
      RETURN jsonb_build_object('recorded', false, 'deduplicated', false, 'owner_excluded', true);
    END IF;
  END IF;

  -- Deduplication Rule 1: Product / Service / Showroom Views (30-minute window)
  IF p_event_type = 'view' AND v_entity_id IS NOT NULL THEN
    SELECT id INTO v_recent_id
    FROM public.marketplace_events
    WHERE session_id = v_session
      AND event_type = 'view'
      AND entity_type = p_entity_type
      AND entity_id = v_entity_id
      AND created_at > clock_timestamp() - interval '30 minutes'
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_recent_id IS NOT NULL THEN
      RETURN jsonb_build_object('recorded', false, 'deduplicated', true, 'existing_id', v_recent_id);
    END IF;
  END IF;

  -- Deduplication Rule 2: Card Clicks & Search Result Clicks (3-second debounce)
  IF p_event_type IN ('card_click', 'search_click') AND v_entity_id IS NOT NULL THEN
    SELECT id INTO v_recent_id
    FROM public.marketplace_events
    WHERE session_id = v_session
      AND event_type IN ('card_click', 'search_click')
      AND entity_type = p_entity_type
      AND entity_id = v_entity_id
      AND created_at > clock_timestamp() - interval '3 seconds'
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_recent_id IS NOT NULL THEN
      RETURN jsonb_build_object('recorded', false, 'deduplicated', true, 'existing_id', v_recent_id);
    END IF;
  END IF;

  -- Deduplication Rule 3: WhatsApp & Telephone Clicks (5-second debounce)
  IF p_event_type IN ('whatsapp_inquiry', 'telephone_inquiry') THEN
    SELECT id INTO v_recent_id
    FROM public.marketplace_events
    WHERE session_id = v_session
      AND event_type = p_event_type
      AND entity_type = p_entity_type
      AND (
        (v_entity_id IS NOT NULL AND entity_id = v_entity_id)
        OR (v_entity_id IS NULL AND v_seller_id IS NOT NULL AND seller_id = v_seller_id)
      )
      AND created_at > clock_timestamp() - interval '5 seconds'
    ORDER BY created_at DESC
    LIMIT 1;

    IF v_recent_id IS NOT NULL THEN
      RETURN jsonb_build_object('recorded', false, 'deduplicated', true, 'existing_id', v_recent_id);
    END IF;
  END IF;

  -- Backfill search_events.selected_id and selected_type when a search result is clicked
  IF p_event_type = 'search_click' AND p_search_event_id IS NOT NULL AND v_entity_id IS NOT NULL THEN
    UPDATE public.search_events
    SET selected_id = v_entity_id,
        selected_type = p_entity_type
    WHERE id = p_search_event_id
      AND selected_id IS NULL;
  END IF;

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
    v_entity_id,
    v_seller_id,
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

-- ----------------------------------------------------------------------------
-- 2. SUBSCRIPTION TARGET-MODE ENFORCEMENT (Workstream F)
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.subscription_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_seller_mode public.seller_mode;
  v_plan_mode public.seller_mode;
  v_plan_active boolean;
BEGIN
  IF current_setting('app.subscription_activation', true) IS DISTINCT FROM 'true' THEN
    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
      RAISE EXCEPTION 'ADMIN_REQUIRED';
    END IF;
  END IF;

  SELECT mode INTO v_seller_mode
  FROM public.sellers
  WHERE id = NEW.seller_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_SELLER';
  END IF;

  IF btrim(coalesce(NEW.change_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  IF NEW.expires_at IS NULL OR NEW.expires_at <= NEW.starts_at THEN
    RAISE EXCEPTION 'INVALID_SUBSCRIPTION_PERIOD';
  END IF;

  IF TG_OP = 'INSERT' THEN
    SELECT target_mode, is_active INTO v_plan_mode, v_plan_active
    FROM public.plans
    WHERE id = NEW.plan_id;

    IF NEW.status <> 'active' OR v_plan_active IS DISTINCT FROM true THEN
      RAISE EXCEPTION 'INVALID_SUBSCRIPTION';
    END IF;

    IF v_plan_mode IS DISTINCT FROM v_seller_mode THEN
      RAISE EXCEPTION 'PLAN_MODE_MISMATCH';
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.seller_subscriptions
      WHERE seller_id = NEW.seller_id
        AND status = 'active'
        AND starts_at < NEW.expires_at
        AND expires_at > NEW.starts_at
    ) THEN
      RAISE EXCEPTION 'OVERLAPPING_SUBSCRIPTION';
    END IF;

    NEW.created_at := now();
    NEW.ended_at := NULL;
  ELSE
    IF NEW.id <> OLD.id
       OR NEW.seller_id <> OLD.seller_id
       OR NEW.plan_id <> OLD.plan_id
       OR NEW.starts_at <> OLD.starts_at
       OR NEW.expires_at IS DISTINCT FROM OLD.expires_at
       OR NEW.created_at <> OLD.created_at THEN
      RAISE EXCEPTION 'SUBSCRIPTION_IMMUTABLE';
    END IF;

    IF OLD.status <> 'active' OR NEW.status NOT IN ('cancelled', 'expired') THEN
      RAISE EXCEPTION 'INVALID_SUBSCRIPTION_TRANSITION';
    END IF;

    IF NEW.status = 'expired' AND NEW.expires_at > now() THEN
      RAISE EXCEPTION 'SUBSCRIPTION_NOT_EXPIRED';
    END IF;

    NEW.ended_at := now();
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_subscription_change(
  p_seller uuid,
  p_plan uuid,
  p_expires timestamp with time zone,
  p_reason text,
  p_cancel uuid DEFAULT NULL::uuid
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  sid uuid;
  v_seller_mode public.seller_mode;
  v_plan_mode public.seller_mode;
  v_plan_active boolean;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT mode INTO v_seller_mode
  FROM public.sellers
  WHERE id = p_seller
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_SELLER';
  END IF;

  IF p_cancel IS NOT NULL THEN
    UPDATE public.seller_subscriptions
    SET status = 'cancelled',
        change_reason = p_reason
    WHERE id = p_cancel
      AND seller_id = p_seller
      AND status = 'active'
    RETURNING id INTO sid;

    IF sid IS NULL THEN
      RAISE EXCEPTION 'INVALID_SUBSCRIPTION';
    END IF;
    RETURN sid;
  END IF;

  SELECT target_mode, is_active INTO v_plan_mode, v_plan_active
  FROM public.plans
  WHERE id = p_plan;

  IF NOT FOUND OR v_plan_active IS DISTINCT FROM true THEN
    RAISE EXCEPTION 'INVALID_SUBSCRIPTION';
  END IF;

  IF v_plan_mode IS DISTINCT FROM v_seller_mode THEN
    RAISE EXCEPTION 'PLAN_MODE_MISMATCH';
  END IF;

  UPDATE public.seller_subscriptions
  SET status = CASE
        WHEN expires_at <= now() THEN 'expired'::public.subscription_status
        ELSE 'cancelled'::public.subscription_status
      END,
      change_reason = p_reason
  WHERE seller_id = p_seller
    AND status = 'active';

  INSERT INTO public.seller_subscriptions(seller_id, plan_id, expires_at, change_reason)
  VALUES (p_seller, p_plan, p_expires, p_reason)
  RETURNING id INTO sid;

  RETURN sid;
END;
$function$;

-- ----------------------------------------------------------------------------
-- 3. CUSTOMER SUPPORT CENTRE TABLES, RLS & FUNCTIONS (Workstreams G & K)
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.support_faqs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  category text NOT NULL CHECK (char_length(btrim(category)) >= 2),
  question text NOT NULL CHECK (char_length(btrim(question)) >= 3),
  answer text NOT NULL CHECK (char_length(btrim(answer)) >= 3),
  sort_order integer NOT NULL DEFAULT 100,
  is_published boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX IF NOT EXISTS idx_support_faqs_published_order
  ON public.support_faqs(is_published, category, sort_order, created_at);

ALTER TABLE public.support_faqs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS support_faqs_select_public ON public.support_faqs;
CREATE POLICY support_faqs_select_public ON public.support_faqs
  FOR SELECT TO anon, authenticated, service_role
  USING (is_published = true OR public.is_admin() OR auth.role() = 'service_role');

DROP POLICY IF EXISTS support_faqs_admin_write ON public.support_faqs;
CREATE POLICY support_faqs_admin_write ON public.support_faqs
  FOR ALL TO authenticated, service_role
  USING (public.is_admin() OR auth.role() = 'service_role')
  WITH CHECK (public.is_admin() OR auth.role() = 'service_role');

GRANT SELECT ON public.support_faqs TO anon, authenticated, service_role;
GRANT INSERT, UPDATE, DELETE ON public.support_faqs TO authenticated, service_role;

CREATE TABLE IF NOT EXISTS public.support_guides (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug text NOT NULL UNIQUE CHECK (char_length(btrim(slug)) >= 2),
  category text NOT NULL DEFAULT 'Marketplace Guide',
  heading text NOT NULL CHECK (char_length(btrim(heading)) >= 3),
  short_description text NOT NULL DEFAULT '',
  body_content text NOT NULL CHECK (char_length(btrim(body_content)) >= 10),
  media_url text,
  sort_order integer NOT NULL DEFAULT 100,
  is_published boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX IF NOT EXISTS idx_support_guides_published_order
  ON public.support_guides(is_published, sort_order, created_at);

ALTER TABLE public.support_guides ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS support_guides_select_public ON public.support_guides;
CREATE POLICY support_guides_select_public ON public.support_guides
  FOR SELECT TO anon, authenticated, service_role
  USING (is_published = true OR public.is_admin() OR auth.role() = 'service_role');

DROP POLICY IF EXISTS support_guides_admin_write ON public.support_guides;
CREATE POLICY support_guides_admin_write ON public.support_guides
  FOR ALL TO authenticated, service_role
  USING (public.is_admin() OR auth.role() = 'service_role')
  WITH CHECK (public.is_admin() OR auth.role() = 'service_role');

GRANT SELECT ON public.support_guides TO anon, authenticated, service_role;
GRANT INSERT, UPDATE, DELETE ON public.support_guides TO authenticated, service_role;

CREATE TABLE IF NOT EXISTS public.support_cases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reference_code text NOT NULL UNIQUE,
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  seller_id uuid REFERENCES public.sellers(id) ON DELETE SET NULL,
  requester_role text NOT NULL DEFAULT 'visitor'
    CHECK (requester_role IN ('visitor', 'buyer', 'product_seller', 'service_provider', 'admin')),
  contact_name text,
  contact_email text,
  contact_phone text,
  category text NOT NULL DEFAULT 'general',
  subject text,
  initial_message text NOT NULL
    CHECK (char_length(btrim(initial_message)) >= 3 AND char_length(initial_message) <= 4000),
  status text NOT NULL DEFAULT 'new'
    CHECK (status IN ('new', 'open', 'awaiting_customer', 'awaiting_support', 'escalated', 'resolved', 'closed')),
  preferred_contact_method text NOT NULL DEFAULT 'in_app'
    CHECK (preferred_contact_method IN ('in_app', 'whatsapp', 'callback')),
  callback_requested boolean NOT NULL DEFAULT false,
  callback_phone text,
  callback_context text,
  session_id text,
  assigned_admin_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  resolved_at timestamptz
);

CREATE INDEX IF NOT EXISTS idx_support_cases_status_created
  ON public.support_cases(status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_support_cases_user
  ON public.support_cases(user_id, created_at DESC)
  WHERE user_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_support_cases_callback
  ON public.support_cases(callback_requested, status, created_at DESC)
  WHERE callback_requested = true;

ALTER TABLE public.support_cases ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS support_cases_select_owner_or_admin ON public.support_cases;
CREATE POLICY support_cases_select_owner_or_admin ON public.support_cases
  FOR SELECT TO authenticated, service_role
  USING (
    (auth.uid() IS NOT NULL AND user_id = auth.uid())
    OR public.is_admin()
    OR auth.role() = 'service_role'
  );

DROP POLICY IF EXISTS support_cases_admin_update ON public.support_cases;
CREATE POLICY support_cases_admin_update ON public.support_cases
  FOR UPDATE TO authenticated, service_role
  USING (public.is_admin() OR auth.role() = 'service_role')
  WITH CHECK (public.is_admin() OR auth.role() = 'service_role');

GRANT SELECT, UPDATE ON public.support_cases TO authenticated, service_role;

CREATE TABLE IF NOT EXISTS public.support_case_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  case_id uuid NOT NULL REFERENCES public.support_cases(id) ON DELETE CASCADE,
  sender_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  sender_type text NOT NULL CHECK (sender_type IN ('customer', 'support_agent', 'system')),
  is_internal_note boolean NOT NULL DEFAULT false,
  body text NOT NULL CHECK (char_length(btrim(body)) >= 1 AND char_length(body) <= 5000),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX IF NOT EXISTS idx_support_case_messages_case
  ON public.support_case_messages(case_id, created_at ASC);

ALTER TABLE public.support_case_messages ENABLE ROW LEVEL SECURITY;

-- Customers can ONLY read non-internal messages on their own cases;
-- administrators can read all messages including internal notes.
DROP POLICY IF EXISTS support_case_messages_select ON public.support_case_messages;
CREATE POLICY support_case_messages_select ON public.support_case_messages
  FOR SELECT TO authenticated, service_role
  USING (
    public.is_admin()
    OR auth.role() = 'service_role'
    OR (
      is_internal_note = false
      AND auth.uid() IS NOT NULL
      AND EXISTS (
        SELECT 1 FROM public.support_cases c
        WHERE c.id = support_case_messages.case_id
          AND c.user_id = auth.uid()
      )
    )
  );

GRANT SELECT ON public.support_case_messages TO authenticated, service_role;

-- RPC 1: create_support_case (callable by authenticated users and anonymous visitors with rate limit)
CREATE OR REPLACE FUNCTION public.create_support_case(
  p_message text,
  p_category text DEFAULT 'general',
  p_subject text DEFAULT NULL,
  p_contact_name text DEFAULT NULL,
  p_contact_email text DEFAULT NULL,
  p_contact_phone text DEFAULT NULL,
  p_session_id text DEFAULT ''
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_seller record;
  v_profile record;
  v_role text := 'visitor';
  v_clean_msg text := btrim(coalesce(p_message, ''));
  v_session text := substring(btrim(coalesce(p_session_id, '')) from 1 for 128);
  v_recent_count integer := 0;
  v_ref text;
  v_case_id uuid;
  v_email text;
  v_name text;
  v_phone text;
BEGIN
  IF char_length(v_clean_msg) < 3 THEN
    RAISE EXCEPTION 'MESSAGE_TOO_SHORT: Please describe how we can help you.';
  END IF;

  IF char_length(v_clean_msg) > 4000 THEN
    RAISE EXCEPTION 'MESSAGE_TOO_LONG: Support message cannot exceed 4,000 characters.';
  END IF;

  -- Abuse & rate-limit protection: max 8 cases per hour per user or session
  SELECT count(*) INTO v_recent_count
  FROM public.support_cases
  WHERE created_at > clock_timestamp() - interval '1 hour'
    AND (
      (v_user_id IS NOT NULL AND user_id = v_user_id)
      OR (v_session <> '' AND session_id = v_session)
    );

  IF v_recent_count >= 8 THEN
    RAISE EXCEPTION 'RATE_LIMIT_EXCEEDED: Too many support requests submitted recently. Please wait before opening another request.';
  END IF;

  IF v_user_id IS NOT NULL THEN
    v_role := 'buyer';
    SELECT p.display_name, u.email::text INTO v_profile
    FROM public.profiles p
    JOIN auth.users u ON u.id = p.id
    WHERE p.id = v_user_id;

    SELECT id, mode, whatsapp_e164 INTO v_seller
    FROM public.sellers
    WHERE owner_id = v_user_id
    LIMIT 1;

    IF v_seller.id IS NOT NULL THEN
      v_role := CASE WHEN v_seller.mode = 'service' THEN 'service_provider' ELSE 'product_seller' END;
    END IF;

    IF public.is_admin() THEN
      v_role := 'admin';
    END IF;
  END IF;

  v_name := coalesce(nullif(btrim(p_contact_name), ''), v_profile.display_name);
  v_email := coalesce(nullif(btrim(p_contact_email), ''), v_profile.email);
  v_phone := coalesce(nullif(btrim(p_contact_phone), ''), v_seller.whatsapp_e164);

  -- Generate collision-safe human-readable reference code
  LOOP
    v_ref := 'ZM-' || to_char(clock_timestamp(), 'YYMM') || '-' || upper(substring(md5(random()::text || clock_timestamp()::text) from 1 for 5));
    EXIT WHEN NOT EXISTS (SELECT 1 FROM public.support_cases WHERE reference_code = v_ref);
  END LOOP;

  INSERT INTO public.support_cases (
    reference_code,
    user_id,
    seller_id,
    requester_role,
    contact_name,
    contact_email,
    contact_phone,
    category,
    subject,
    initial_message,
    status,
    preferred_contact_method,
    session_id
  ) VALUES (
    v_ref,
    v_user_id,
    v_seller.id,
    v_role,
    v_name,
    v_email,
    v_phone,
    coalesce(nullif(btrim(p_category), ''), 'general'),
    coalesce(nullif(btrim(p_subject), ''), substring(v_clean_msg from 1 for 80)),
    v_clean_msg,
    'new',
    'in_app',
    nullif(v_session, '')
  )
  RETURNING id INTO v_case_id;

  INSERT INTO public.support_case_messages (
    case_id,
    sender_user_id,
    sender_type,
    is_internal_note,
    body
  ) VALUES (
    v_case_id,
    v_user_id,
    'customer',
    false,
    v_clean_msg
  );

  RETURN jsonb_build_object(
    'id', v_case_id,
    'reference_code', v_ref,
    'status', 'new',
    'contact_phone', v_phone,
    'contact_name', v_name
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.create_support_case TO anon, authenticated, service_role;

-- RPC 2: update_support_case_preference (WhatsApp escalation or Callback request)
CREATE OR REPLACE FUNCTION public.update_support_case_preference(
  p_case_id uuid,
  p_method text,
  p_session_id text DEFAULT '',
  p_callback_phone text DEFAULT NULL,
  p_callback_name text DEFAULT NULL,
  p_callback_context text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_case record;
  v_phone text;
  v_name text;
  v_ctx text;
  v_support_wa text;
BEGIN
  IF p_method IS NULL OR p_method NOT IN ('whatsapp', 'callback', 'in_app') THEN
    RAISE EXCEPTION 'INVALID_CONTACT_METHOD';
  END IF;

  SELECT * INTO v_case
  FROM public.support_cases
  WHERE id = p_case_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CASE_NOT_FOUND';
  END IF;

  -- Authorization check: must be case owner, matching anonymous session, or admin
  IF NOT (
    public.is_admin()
    OR (v_user_id IS NOT NULL AND v_case.user_id = v_user_id)
    OR (v_case.user_id IS NULL AND v_case.session_id IS NOT NULL AND v_case.session_id = btrim(coalesce(p_session_id, '')))
  ) THEN
    RAISE EXCEPTION 'NOT_AUTHORIZED';
  END IF;

  IF p_method = 'callback' THEN
    v_phone := coalesce(nullif(btrim(p_callback_phone), ''), v_case.callback_phone, v_case.contact_phone);
    IF coalesce(v_phone, '') = '' OR char_length(v_phone) < 7 THEN
      RAISE EXCEPTION 'CALLBACK_PHONE_REQUIRED: Please provide a reachable phone number for your callback.';
    END IF;
    v_name := coalesce(nullif(btrim(p_callback_name), ''), v_case.contact_name);
    v_ctx := nullif(btrim(p_callback_context), '');

    UPDATE public.support_cases
    SET preferred_contact_method = 'callback',
        callback_requested = true,
        callback_phone = v_phone,
        contact_phone = coalesce(contact_phone, v_phone),
        contact_name = coalesce(v_name, contact_name),
        callback_context = coalesce(v_ctx, callback_context),
        status = CASE WHEN status = 'new' THEN 'awaiting_support' ELSE status END,
        updated_at = clock_timestamp()
    WHERE id = p_case_id;

    INSERT INTO public.support_case_messages (
      case_id,
      sender_user_id,
      sender_type,
      is_internal_note,
      body
    ) VALUES (
      p_case_id,
      v_user_id,
      'system',
      false,
      'Customer requested a phone callback at ' || v_phone ||
      CASE WHEN v_ctx IS NOT NULL THEN ' — Note: ' || v_ctx ELSE '' END
    );

    RETURN jsonb_build_object(
      'ok', true,
      'id', v_case.id,
      'reference_code', v_case.reference_code,
      'preferred_contact_method', 'callback',
      'callback_requested', true,
      'callback_phone', v_phone
    );
  ELSIF p_method = 'whatsapp' THEN
    UPDATE public.support_cases
    SET preferred_contact_method = 'whatsapp',
        status = CASE WHEN status = 'new' THEN 'awaiting_support' ELSE status END,
        updated_at = clock_timestamp()
    WHERE id = p_case_id;

    INSERT INTO public.support_case_messages (
      case_id,
      sender_user_id,
      sender_type,
      is_internal_note,
      body
    ) VALUES (
      p_case_id,
      v_user_id,
      'system',
      false,
      'Customer selected Continue on WhatsApp for support request ' || v_case.reference_code || '.'
    );

    SELECT trim(both '"' from (value::text)) INTO v_support_wa
    FROM public.app_settings
    WHERE key = 'support_whatsapp_e164';

    RETURN jsonb_build_object(
      'ok', true,
      'id', v_case.id,
      'reference_code', v_case.reference_code,
      'preferred_contact_method', 'whatsapp',
      'support_whatsapp_e164', v_support_wa
    );
  END IF;

  RETURN jsonb_build_object('ok', true, 'id', v_case.id, 'reference_code', v_case.reference_code);
END;
$$;

GRANT EXECUTE ON FUNCTION public.update_support_case_preference TO anon, authenticated, service_role;

-- RPC 3: add_support_case_message (for customer follow-ups, admin replies, and private internal notes)
CREATE OR REPLACE FUNCTION public.add_support_case_message(
  p_case_id uuid,
  p_body text,
  p_is_internal_note boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_is_admin boolean := public.is_admin();
  v_case record;
  v_clean_body text := btrim(coalesce(p_body, ''));
  v_msg_id uuid;
  v_sender_type text;
  v_internal boolean := false;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;

  IF char_length(v_clean_body) < 1 OR char_length(v_clean_body) > 5000 THEN
    RAISE EXCEPTION 'INVALID_MESSAGE_LENGTH';
  END IF;

  SELECT * INTO v_case
  FROM public.support_cases
  WHERE id = p_case_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CASE_NOT_FOUND';
  END IF;

  IF v_is_admin THEN
    v_sender_type := 'support_agent';
    v_internal := coalesce(p_is_internal_note, false);
  ELSIF v_case.user_id = v_user_id THEN
    v_sender_type := 'customer';
    v_internal := false;
  ELSE
    RAISE EXCEPTION 'NOT_AUTHORIZED';
  END IF;

  INSERT INTO public.support_case_messages (
    case_id,
    sender_user_id,
    sender_type,
    is_internal_note,
    body
  ) VALUES (
    p_case_id,
    v_user_id,
    v_sender_type,
    v_internal,
    v_clean_body
  )
  RETURNING id INTO v_msg_id;

  IF NOT v_internal THEN
    UPDATE public.support_cases
    SET updated_at = clock_timestamp(),
        status = CASE
          WHEN v_is_admin AND status IN ('new', 'open', 'awaiting_support') THEN 'awaiting_customer'
          WHEN NOT v_is_admin AND status IN ('awaiting_customer', 'resolved') THEN 'awaiting_support'
          ELSE status
        END
    WHERE id = p_case_id;
  ELSE
    UPDATE public.support_cases
    SET updated_at = clock_timestamp()
    WHERE id = p_case_id;
  END IF;

  RETURN jsonb_build_object(
    'id', v_msg_id,
    'case_id', p_case_id,
    'sender_type', v_sender_type,
    'is_internal_note', v_internal
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.add_support_case_message TO authenticated, service_role;

-- RPC 4: admin_update_support_case (status changes, assignment, resolution)
CREATE OR REPLACE FUNCTION public.admin_update_support_case(
  p_case_id uuid,
  p_status text DEFAULT NULL,
  p_assigned_admin_id uuid DEFAULT NULL,
  p_internal_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_case record;
  v_new_status text;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  SELECT * INTO v_case
  FROM public.support_cases
  WHERE id = p_case_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'CASE_NOT_FOUND';
  END IF;

  v_new_status := coalesce(nullif(btrim(p_status), ''), v_case.status);
  IF v_new_status NOT IN ('new', 'open', 'awaiting_customer', 'awaiting_support', 'escalated', 'resolved', 'closed') THEN
    RAISE EXCEPTION 'INVALID_CASE_STATUS';
  END IF;

  UPDATE public.support_cases
  SET status = v_new_status,
      assigned_admin_id = COALESCE(p_assigned_admin_id, assigned_admin_id),
      resolved_at = CASE
        WHEN v_new_status = 'resolved' AND resolved_at IS NULL THEN clock_timestamp()
        WHEN v_new_status IN ('new', 'open', 'awaiting_customer', 'awaiting_support', 'escalated') THEN NULL
        ELSE resolved_at
      END,
      updated_at = clock_timestamp()
  WHERE id = p_case_id;

  IF btrim(coalesce(p_internal_note, '')) <> '' THEN
    INSERT INTO public.support_case_messages (
      case_id,
      sender_user_id,
      sender_type,
      is_internal_note,
      body
    ) VALUES (
      p_case_id,
      auth.uid(),
      'support_agent',
      true,
      btrim(p_internal_note)
    );
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'id', p_case_id,
    'status', v_new_status
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.admin_update_support_case FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_support_case TO authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. SEED INITIAL FAQ LIBRARY & MARKETPLACE GUIDES (Workstreams G2, G3 & K)
-- ----------------------------------------------------------------------------

INSERT INTO public.support_faqs (category, question, answer, sort_order, is_published)
SELECT v.category, v.question, v.answer, v.sort_order, true
FROM (
  VALUES
    -- Accounts & Profiles
    ('Accounts & Profiles', 'How do I create a Zitro Market account?', 'Click "Sign in" from the main menu and select "Create account". Enter your email address and password to register. Once signed in, you can browse, save items, build a cart, or open a business showroom.', 10),
    ('Accounts & Profiles', 'How do I become a merchant?', 'Sign in to your account and open "Seller centre" (or click the "+" Create button). Choose "Product Merchant" during onboarding, provide your business name, location, category niche, and WhatsApp business number to create your showroom.', 20),
    ('Accounts & Profiles', 'How do I register as a service provider?', 'Sign in and go to "Seller centre". Select "Service Provider" as your operating mode during onboarding. You will be able to publish service portfolios with photos, videos, pricing units, and direct WhatsApp contact.', 30),
    ('Accounts & Profiles', 'Can I have more than one business profile?', 'Each Zitro Market user account manages one dedicated seller identity (either a Product Merchant showroom or a Service Provider profile) so business credibility and verification remain clear to buyers.', 40),
    ('Accounts & Profiles', 'How do I edit my business information?', 'Open your public showroom or profile page while signed in and click "Edit Profile". You can update your showroom display name, bio, tagline, avatar, cover banner, and location details.', 50),

    -- Buying
    ('Buying', 'How do I find a product or service?', 'Use the home feed category carousels or visit the Search page to search by keyword, product dimensions (such as 60x120), category, state, city, or interactive map area.', 10),
    ('Buying', 'How do I contact a seller?', 'Every product page, service page, and showroom includes a direct "Message on WhatsApp" or "Enquire on WhatsApp" button that opens a pre-filled conversation with the business.', 20),
    ('Buying', 'How does Add to Cart work?', 'Clicking the cart icon on any product card or "Add to cart" on a product page adds the item to your Zitro Market cart. Your cart automatically groups items by seller and calculates your vendor subtotal.', 30),
    ('Buying', 'How do I complete an order through WhatsApp?', 'Open your Cart page, review the items grouped under each seller, and click "Check out on WhatsApp". Zitro Market formats your entire item list, quantities, prices, and product links into a single message to the seller.', 40),
    ('Buying', 'Does Zitro Market process payments or hold escrow?', 'No. Zitro Market is a commercial discovery and connection marketplace. Zitro Market does not currently process buyer-to-seller payments, hold funds in escrow, or guarantee delivery. Always verify goods and agree on safe payment and delivery terms directly with the seller.', 50),
    ('Buying', 'How do I report a suspicious listing or business?', 'Use the "Contact Support" section on this page and click "Start a Support Conversation". Include the showroom or product name and describe the issue so our moderation team can investigate.', 60),

    -- Selling
    ('Selling', 'How do I add a product?', 'Go to Seller Centre (or click "+ Add Product" on your showroom), complete the guided product steps—including title, category, attributes, pricing, location, and photos—and publish when ready.', 10),
    ('Selling', 'How do I create a showroom?', 'Your public showroom (/s/your-slug) is created automatically when you complete Seller Onboarding. You can customize its cover photo, profile photo, bio, and collections at any time.', 20),
    ('Selling', 'How do I add a service?', 'Service providers can open Service Studio from the menu, click "Create Service", upload portfolio images or videos, specify pricing and service units (e.g., per sqm, per project, per day), and publish.', 30),
    ('Selling', 'How do I manage my products?', 'You can edit, unpublish to draft, archive, or delete your products either from Seller Centre or directly from the owner action control in the top-right corner of each product card on your showroom.', 40),
    ('Selling', 'How can I see my business performance?', 'Visit your showroom to see your owner-only "Visitors" button and per-product card click counts, or open Seller Centre and select the "Business Performance" tab for full monthly analytics.', 50),
    ('Selling', 'How do I receive customer inquiries?', 'Buyers contact you directly on the WhatsApp business number configured on your seller profile when they click "Enquire on WhatsApp" or check out from their cart.', 60),

    -- Subscriptions
    ('Subscriptions', 'What are the available subscription plans?', 'Zitro Market offers dedicated monthly plans tailored separately for Product Merchants and Service Providers. Visit the Subscriptions page from your menu to compare active plan tiers and entitlements.', 10),
    ('Subscriptions', 'What does my subscription include?', 'Each plan defines your maximum active published listings or services, category allowances, media capacity (images and videos per listing), and automatic discovery refresh intervals.', 20),
    ('Subscriptions', 'How do I upgrade or renew my subscription?', 'Open the Subscriptions page, select an eligible plan for your seller mode, transfer the plan amount to an official Zitro Market receiving account, and upload your payment receipt for administrator activation.', 30),
    ('Subscriptions', 'What happens when my subscription expires?', 'When a subscription expires, your public listings or services are temporarily hidden from public search and feeds until you reactivate. Your saved products, drafts, media, and historical analytics are safely preserved.', 40),

    -- Verification & Trust
    ('Verification & Trust', 'How do I request business verification?', 'Open Seller Centre and go to the Verification section to submit your business verification evidence for administrator review.', 10),
    ('Verification & Trust', 'What does a verification badge mean?', 'A verification badge indicates that the seller has submitted business or identity evidence that was reviewed and approved by Zitro Market administrators. Buyers should still exercise standard commercial diligence during transactions.', 20),
    ('Verification & Trust', 'What documents or information may be required for verification?', 'Sellers may provide business registration details (such as CAC registration), verifiable showroom or workshop address details, and active business contact confirmation.', 30),
    ('Verification & Trust', 'How can I report a misleading business?', 'Start a Support Conversation below and select "Report a suspicious seller". Provide the showroom link and details so our team can review the account.', 40),

    -- Privacy & Safety
    ('Privacy & Safety', 'How does Zitro Market protect buyer privacy?', 'Buyer browsing is private. Sellers only see aggregated anonymous visit and click counts—never a list of visitor names, phone numbers, email addresses, or individual browsing histories.', 10),
    ('Privacy & Safety', 'How do I report fraud or suspicious activity?', 'Click "Start a Support Conversation" on this page, describe the incident, and choose either to continue on WhatsApp with Zitro Market Support or request a phone callback from our team.', 20),
    ('Privacy & Safety', 'How do I contact the Zitro Market support team?', 'Use the "Start a Support Conversation" button on this Support Centre page to log a tracked support case, escalate to our official support WhatsApp line, or request a callback.', 30)
) AS v(category, question, answer, sort_order)
WHERE NOT EXISTS (SELECT 1 FROM public.support_faqs LIMIT 1);

INSERT INTO public.support_guides (slug, category, heading, short_description, body_content, sort_order, is_published)
SELECT v.slug, v.category, v.heading, v.short_description, v.body_content, v.sort_order, true
FROM (
  VALUES
    (
      'getting-started-on-zitro-market',
      'Getting Started',
      'About Zitro Market & How the Marketplace Works',
      'Understand how Zitro Market connects buyers with independent product merchants and trade service professionals.',
      E'Zitro Market is a commercial discovery marketplace built to connect buyers directly with real product showrooms, building material suppliers, makers, and skilled service professionals.\n\n1. Direct Discovery: Browse verified categories, search exact product dimensions or specifications, and explore nearby businesses using the interactive location map.\n2. Transparent Showrooms: Every merchant and service provider operates a dedicated public showroom displaying their active catalogue, location, platform tenure, and verification status.\n3. Direct Commercial Engagement: When you find what you need, add products to your seller-grouped cart or message the business directly on WhatsApp to confirm availability, delivery, and payment terms.',
      10
    ),
    (
      'finding-products-services-and-location-discovery',
      'Buying Guide',
      'Finding Products, Services & Using Location Discovery',
      'Step-by-step instructions for searching inventory, filtering by state or city, and exploring the interactive map.',
      E'Zitro Market gives you multiple ways to locate the exact materials or services your project requires:\n\n• Category Carousels: On the home feed, switch seamlessly between Product Categories and Service Categories, then drill down into specific subcategories.\n• Structured Search: Enter product names, technical dimensions (such as 60x120 or 400x400mm), service trades, or business names on the Search page.\n• 5 Discovery Views: After submitting a search, switch across Products, Services, Service Providers, Product Showrooms, and the interactive Location Map.\n• Map Viewport Discovery: On the Location tab, pan or zoom the map (in Standard or Satellite Hybrid view) to see commercial offerings located within that geographic area.',
      20
    ),
    (
      'contacting-sellers-and-whatsapp-checkout',
      'Buying Guide',
      'Contacting Sellers & Completing Orders via WhatsApp',
      'How to use your multi-seller cart and communicate safely with merchants and service providers.',
      E'Zitro Market streamlines multi-item inquiries through WhatsApp while keeping you in control of your order:\n\n1. Single-Item Inquiries: On any product or service detail page, click "Enquire on WhatsApp" to open a chat pre-filled with the item title, price, and link.\n2. Multi-Item Cart Checkout: Add multiple products to your Cart. Your cart automatically groups items by seller and calculates the subtotal for each showroom.\n3. Sending Your Order List: Click "Check out on WhatsApp" under a seller group to send a formatted order summary containing quantities, unit prices, and direct product links.\n4. Important Payment Notice: Zitro Market does not process payments or hold escrow. Always inspect items or confirm delivery arrangements directly with the seller before making payment.',
      30
    ),
    (
      'creating-and-managing-your-showroom',
      'Selling Guide',
      'Creating and Managing Your Showroom or Service Portfolio',
      'How to onboard as a Product Merchant or Service Provider and build a credible public business profile.',
      E'Setting up your business presence on Zitro Market takes only a few minutes:\n\n1. Choose Your Seller Mode: In Seller Centre, select either Product Merchant (for physical goods and materials) or Service Provider (for trade, installation, and professional services).\n2. Complete Your Showroom Identity: Provide your business display name, tagline, detailed bio, city/state location, and an active WhatsApp business number in international format.\n3. Upload Visual Branding: Add a clear profile logo/avatar and a cover banner so buyers immediately recognize your business.\n4. Keep Inventory Structured: Organize products into categories, subcategories, and reusable collections so buyers can filter your showroom effortlessly.',
      40
    ),
    (
      'understanding-business-performance-analytics',
      'Selling Guide',
      'Understanding Business Performance Analytics',
      'How Showroom Visits, Product Card Clicks, Detail Views, and WhatsApp Inquiries are measured.',
      E'Zitro Market provides private, owner-only commercial analytics so you can measure real buyer interest without exposing your data to competitors:\n\n• Showroom Visits: Accessible via the owner-only "Visitors" button on your showroom. Shows deduplicated visits and distinct visitor sessions for the current and previous calendar month (excluding your own visits).\n• Product Card Clicks: Shown on the compact top-right performance badge on your showroom product cards. Counts how many times buyers selected your product card across the feed, search results, categories, and showroom.\n• Product & Service Detail Views: Counts how many times your full product or service detail page was opened, including arrivals from external search engines.\n• WhatsApp & Cart Inquiries: Tracks when a buyer clicks a WhatsApp button on your product, service, showroom, or cart checkout. Note: Inquiry clicks measure buyer contact intent, not confirmed sales.',
      50
    ),
    (
      'understanding-subscriptions-and-entitlements',
      'Subscriptions',
      'Understanding Subscriptions, Entitlements & Renewals',
      'How Merchant and Service Provider plans work, what entitlements they unlock, and how manual payment verification works.',
      E'Subscriptions on Zitro Market are separated by business type so Product Merchants only see merchant plans and Service Providers only see service plans:\n\n• Plan Entitlements: Your active plan governs your maximum published listings or services, category breadth, images/videos per item, and automatic discovery refresh schedule.\n• Manual Payment & Activation: Select your desired plan on the Subscriptions page, transfer the fee to an official Zitro Market receiving bank account, and submit your payment receipt. Once verified by an administrator, your subscription activates immediately.\n• Expiration Protection: If your plan expires, your showroom and listings pause visibility until renewed, but none of your products, media, or analytics are deleted.',
      60
    ),
    (
      'staying-safe-and-marketplace-guidelines',
      'Trust & Policies',
      'Staying Safe, Prohibited Activities & Dispute Reporting',
      'Safety practices for buyers and sellers, community standards, and how to report suspicious conduct.',
      E'To keep Zitro Market a trusted commercial environment for everyone:\n\n• For Buyers: Verify product specifications, confirm physical showroom addresses where applicable, and avoid sending advance payments to unverified personal accounts without inspecting goods.\n• For Sellers: Publish accurate photographs, honest pricing, and genuine stock availability. Misleading listings, counterfeit goods, or fraudulent payment requests result in immediate account suspension.\n• Prohibited Listings: Illegal goods, stolen property, hazardous contraband, and deceptive financial schemes are strictly prohibited.\n• Reporting Issues: Use the Contact Support button on this page to report any listing violation, impersonation, or commercial dispute.',
      70
    ),
    (
      'privacy-and-terms-of-use',
      'Trust & Policies',
      'Privacy Policy, Data Protection & Terms of Use',
      'How Zitro Market handles account data, anonymous session telemetry, and platform terms for buyers and sellers.',
      E'Zitro Market is designed with strict data privacy and access controls:\n\n• Buyer Privacy: Browsing sessions use anonymous session identifiers to deduplicate page views. Sellers never receive visitor names, email addresses, phone numbers, or browsing histories unless a buyer voluntarily initiates contact.\n• Seller Analytics Isolation: Each seller''s performance metrics (visits, card clicks, views, and inquiries) are protected by database row-level security and ownership checks so competitors can never view your analytics.\n• Platform Terms: By using Zitro Market, merchants and service providers agree to represent their businesses truthfully, honor quoted specifications, and comply with applicable commercial laws.',
      80
    )
) AS v(slug, category, heading, short_description, body_content, sort_order)
WHERE NOT EXISTS (SELECT 1 FROM public.support_guides LIMIT 1);

-- ----------------------------------------------------------------------------
-- 5. UPGRADED COMMAND CENTER & SELLER ANALYTICS RPCs (Workstreams B, C, D, E)
-- ----------------------------------------------------------------------------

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
      round(coalesce(avg(duration_ms), 0)::numeric, 1) AS avg_duration_ms,
      round(coalesce(avg(results_count), 0)::numeric, 1) AS avg_results_count,
      count(DISTINCT query_normalized) AS unique_queries
    FROM public.search_events
    WHERE created_at > clock_timestamp() - (v_days || ' days')::interval
  ),
  event_metrics AS (
    SELECT
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'product') AS product_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'product') AS product_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'product') AS product_search_clicks,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'service') AS service_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'service') AS service_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'service') AS service_search_clicks,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_views,
      count(DISTINCT session_id) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_unique_sessions,
      count(*) FILTER (WHERE event_type = 'search_click') AS search_clicks,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click')) AS card_clicks,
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
  daily_search_series AS (
    SELECT coalesce(jsonb_agg(d ORDER BY d.day), '[]'::jsonb) AS trend
    FROM (
      SELECT
        dt::date AS day,
        count(se.id) AS searches,
        count(se.id) FILTER (WHERE se.results_count = 0) AS zero_results
      FROM generate_series(
        (current_date - (least(v_days, 30) - 1)),
        current_date,
        interval '1 day'
      ) dt
      LEFT JOIN public.search_events se ON se.created_at::date = dt::date
      GROUP BY dt::date
    ) d
  ),
  outbox_metrics AS (
    SELECT coalesce(jsonb_object_agg(status, count), '{}'::jsonb) AS outbox_by_status
    FROM (
      SELECT status, count(*) AS count
      FROM public.seo_discovery_outbox
      GROUP BY status
    ) s
  ),
  sub_by_plan AS (
    SELECT coalesce(jsonb_agg(sp), '[]'::jsonb) AS rows
    FROM (
      SELECT
        p.name AS plan_name,
        p.target_mode::text AS target_mode,
        count(ss.id) AS active_count
      FROM public.plans p
      LEFT JOIN public.seller_subscriptions ss
        ON ss.plan_id = p.id
        AND ss.status = 'active'
        AND ss.expires_at > now()
      WHERE p.is_active = true
      GROUP BY p.id, p.name, p.target_mode, p.sort_order
      ORDER BY p.target_mode, p.sort_order
    ) sp
  )
  SELECT
    jsonb_build_object(
      'time_window_days', v_days,
      'overview', jsonb_build_object(
        'total_listings', (SELECT count(*) FROM public.listings),
        'published_listings', (SELECT count(*) FROM public.listings WHERE status = 'published'),
        'draft_listings', (SELECT count(*) FROM public.listings WHERE status = 'draft'),
        'total_services', (SELECT count(*) FROM public.services),
        'published_services', (SELECT count(*) FROM public.services WHERE status = 'published'),
        'draft_services', (SELECT count(*) FROM public.services WHERE status = 'draft'),
        'total_storefronts', (SELECT count(*) FROM public.storefronts),
        'active_storefronts', (
          SELECT count(*) FROM public.storefronts st
          JOIN public.sellers s ON s.id = st.seller_id
          WHERE s.status = 'active'
        ),
        'total_sellers', (SELECT count(*) FROM public.sellers),
        'active_sellers', (SELECT count(*) FROM public.sellers WHERE status = 'active'),
        'product_sellers', (SELECT count(*) FROM public.sellers WHERE mode = 'product'),
        'service_providers', (SELECT count(*) FROM public.sellers WHERE mode = 'service'),
        'verified_sellers', (SELECT count(*) FROM public.sellers WHERE is_verified = true),
        'catalogue_families', (SELECT count(*) FROM public.catalogue_families WHERE is_active = true)
      ),
      'search', (SELECT to_jsonb(search_metrics.*) FROM search_metrics),
      'top_queries', (SELECT top_searches FROM top_searches),
      'zero_result_queries', (SELECT zero_searches FROM zero_searches),
      'daily_search_trend', (SELECT trend FROM daily_search_series),
      'events', (SELECT to_jsonb(event_metrics.*) FROM event_metrics),
      'seo_outbox', (SELECT outbox_by_status FROM outbox_metrics),
      'seo_dispatch', jsonb_build_object(
        'last_successful_dispatch', (
          SELECT max(updated_at) FROM public.seo_discovery_outbox WHERE status = 'submitted'
        ),
        'pending_events', (
          SELECT count(*) FROM public.seo_discovery_outbox WHERE status = 'pending'
        ),
        'submitted_events', (
          SELECT count(*) FROM public.seo_discovery_outbox WHERE status = 'submitted'
        ),
        'failed_events', (
          SELECT count(*) FROM public.seo_discovery_outbox WHERE status IN ('failed', 'dead_letter')
        ),
        'gsc_connected', false,
        'bing_connected', false
      ),
      'commercial_operations', jsonb_build_object(
        'active_subscriptions', (
          SELECT count(*) FROM public.seller_subscriptions
          WHERE status = 'active' AND expires_at > now()
        ),
        'expiring_soon_subscriptions', (
          SELECT count(*) FROM public.seller_subscriptions
          WHERE status = 'active'
            AND expires_at > now()
            AND expires_at <= now() + interval '14 days'
        ),
        'active_product_subscriptions', (
          SELECT count(*) FROM public.seller_subscriptions ss
          JOIN public.plans p ON p.id = ss.plan_id
          WHERE ss.status = 'active' AND ss.expires_at > now() AND p.target_mode = 'product'
        ),
        'active_service_subscriptions', (
          SELECT count(*) FROM public.seller_subscriptions ss
          JOIN public.plans p ON p.id = ss.plan_id
          WHERE ss.status = 'active' AND ss.expires_at > now() AND p.target_mode = 'service'
        ),
        'subscriptions_by_plan', (SELECT rows FROM sub_by_plan),
        'pending_verifications', (
          SELECT count(*) FROM public.verification_requests WHERE workflow_state = 'pending'
        ),
        'open_support_cases', (
          SELECT count(*) FROM public.support_cases WHERE status NOT IN ('resolved', 'closed')
        ),
        'new_support_cases', (
          SELECT count(*) FROM public.support_cases WHERE status = 'new'
        ),
        'callback_support_cases', (
          SELECT count(*) FROM public.support_cases
          WHERE callback_requested = true AND status NOT IN ('resolved', 'closed')
        ),
        'resolved_support_cases', (
          SELECT count(*) FROM public.support_cases WHERE status IN ('resolved', 'closed')
        ),
        'published_faqs', (
          SELECT count(*) FROM public.support_faqs WHERE is_published = true
        ),
        'published_guides', (
          SELECT count(*) FROM public.support_guides WHERE is_published = true
        )
      )
    ) INTO v_payload;

  RETURN v_payload;
END;
$$;

-- Upgrade get_seller_analytics to support calendar-month periods ('current_month', 'previous_month')
-- while remaining 100% backward-compatible with (p_seller_id, p_days) callers.
DROP FUNCTION IF EXISTS public.get_seller_analytics(uuid, integer);

CREATE OR REPLACE FUNCTION public.get_seller_analytics(
  p_seller_id uuid,
  p_days integer DEFAULT 30,
  p_period text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_days integer := greatest(1, least(coalesce(p_days, 30), 90));
  v_period_key text := coalesce(nullif(btrim(p_period), ''), 'rolling_days');
  v_start_ts timestamptz;
  v_end_ts timestamptz;
  v_prev_month_start timestamptz := date_trunc('month', clock_timestamp() - interval '1 month');
  v_prev_month_end timestamptz := date_trunc('month', clock_timestamp());
  v_period_label text;
  v_seller record;
  v_store record;
  v_prev_visits bigint := 0;
  v_prev_unique_sessions bigint := 0;
  v_payload jsonb;
BEGIN
  IF auth.uid() IS NULL OR (NOT public.is_admin() AND NOT public.owns_seller(p_seller_id)) THEN
    RAISE EXCEPTION 'NOT_AUTHORIZED';
  END IF;

  SELECT id, mode, status, owner_id, created_at INTO v_seller
  FROM public.sellers
  WHERE id = p_seller_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'SELLER_NOT_FOUND';
  END IF;

  SELECT display_name, slug INTO v_store
  FROM public.storefronts
  WHERE seller_id = p_seller_id;

  IF v_period_key = 'current_month' THEN
    v_start_ts := date_trunc('month', clock_timestamp());
    v_end_ts := clock_timestamp();
    v_period_label := to_char(v_start_ts, 'FMMonth YYYY');
  ELSIF v_period_key = 'previous_month' THEN
    v_start_ts := v_prev_month_start;
    v_end_ts := v_prev_month_end;
    v_period_label := to_char(v_start_ts, 'FMMonth YYYY');
  ELSE
    v_period_key := 'rolling_days';
    v_start_ts := clock_timestamp() - (v_days || ' days')::interval;
    v_end_ts := clock_timestamp();
    v_period_label := 'Last ' || v_days || ' days';
  END IF;

  -- Compute previous calendar month showroom visits for comparison
  SELECT
    count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom'),
    count(DISTINCT session_id) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom')
  INTO v_prev_visits, v_prev_unique_sessions
  FROM public.marketplace_events
  WHERE seller_id = p_seller_id
    AND created_at >= v_prev_month_start
    AND created_at < v_prev_month_end;

  WITH seller_events AS (
    SELECT *
    FROM public.marketplace_events
    WHERE seller_id = p_seller_id
      AND created_at >= v_start_ts
      AND created_at <= v_end_ts
  ),
  overall_metrics AS (
    SELECT
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'product') AS product_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'product') AS product_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'product') AS product_search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'product') AS product_whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'service') AS service_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click') AND entity_type = 'service') AS service_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click' AND entity_type = 'service') AS service_search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'service') AS service_whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_views,
      count(DISTINCT session_id) FILTER (WHERE event_type = 'view' AND entity_type = 'showroom') AS showroom_unique_sessions,
      v_prev_visits AS prev_month_showroom_views,
      v_prev_unique_sessions AS prev_month_unique_sessions,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'showroom') AS showroom_whatsapp_inquiries,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry' AND entity_type = 'cart') AS cart_inquiries,
      count(*) FILTER (WHERE event_type = 'view') AS total_views,
      count(*) FILTER (WHERE event_type IN ('card_click', 'search_click')) AS total_card_clicks,
      count(*) FILTER (WHERE event_type = 'search_click') AS total_search_clicks,
      count(*) FILTER (WHERE event_type = 'whatsapp_inquiry') AS total_whatsapp_inquiries,
      count(*) AS total_engagement_events
    FROM seller_events
  ),
  per_product_map AS (
    SELECT coalesce(
      jsonb_object_agg(
        p_row.id::text,
        jsonb_build_object(
          'views', p_row.views,
          'card_clicks', p_row.card_clicks,
          'search_clicks', p_row.search_clicks,
          'whatsapp_inquiries', p_row.whatsapp_inquiries
        )
      ),
      '{}'::jsonb
    ) AS map_json
    FROM (
      SELECT
        l.id,
        count(e.id) FILTER (WHERE e.event_type = 'view') AS views,
        count(e.id) FILTER (WHERE e.event_type IN ('card_click', 'search_click')) AS card_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS whatsapp_inquiries
      FROM public.listings l
      LEFT JOIN seller_events e ON e.entity_id = l.id AND e.entity_type = 'product'
      WHERE l.seller_id = p_seller_id
      GROUP BY l.id
    ) p_row
  ),
  top_products AS (
    SELECT coalesce(jsonb_agg(p), '[]'::jsonb) AS listings
    FROM (
      SELECT
        l.id,
        l.title,
        l.slug,
        count(e.id) FILTER (WHERE e.event_type = 'view') AS views,
        count(e.id) FILTER (WHERE e.event_type IN ('card_click', 'search_click')) AS card_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS whatsapp_inquiries
      FROM public.listings l
      LEFT JOIN seller_events e ON e.entity_id = l.id AND e.entity_type = 'product'
      WHERE l.seller_id = p_seller_id AND l.status = 'published'
      GROUP BY l.id, l.title, l.slug
      ORDER BY whatsapp_inquiries DESC, card_clicks DESC, views DESC
      LIMIT 15
    ) p
  ),
  top_services AS (
    SELECT coalesce(jsonb_agg(s), '[]'::jsonb) AS services
    FROM (
      SELECT
        sv.id,
        sv.title,
        sv.slug,
        count(e.id) FILTER (WHERE e.event_type = 'view') AS views,
        count(e.id) FILTER (WHERE e.event_type IN ('card_click', 'search_click')) AS card_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS whatsapp_inquiries
      FROM public.services sv
      LEFT JOIN seller_events e ON e.entity_id = sv.id AND e.entity_type = 'service'
      WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
      GROUP BY sv.id, sv.title, sv.slug
      ORDER BY whatsapp_inquiries DESC, card_clicks DESC, views DESC
      LIMIT 15
    ) s
  ),
  daily_trend AS (
    SELECT coalesce(jsonb_agg(d ORDER BY d.day), '[]'::jsonb) AS trend
    FROM (
      SELECT
        dt::date AS day,
        count(e.id) FILTER (WHERE e.event_type = 'view' AND e.entity_type = 'showroom') AS showroom_visits,
        count(e.id) FILTER (WHERE e.event_type = 'view') AS views,
        count(e.id) FILTER (WHERE e.event_type IN ('card_click', 'search_click')) AS card_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'search_click') AS search_clicks,
        count(e.id) FILTER (WHERE e.event_type = 'whatsapp_inquiry') AS inquiries
      FROM generate_series(
        v_start_ts::date,
        least(current_date, v_end_ts::date),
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
      'period_key', v_period_key,
      'period_label', v_period_label,
      'period_start', to_char(v_start_ts::date, 'YYYY-MM-DD'),
      'period_end', to_char(least(current_date, v_end_ts::date), 'YYYY-MM-DD'),
      'metrics', (SELECT to_jsonb(overall_metrics.*) FROM overall_metrics),
      'product_metrics_by_id', (SELECT map_json FROM per_product_map),
      'top_products', (SELECT listings FROM top_products),
      'top_services', (SELECT services FROM top_services),
      'daily_trend', (SELECT trend FROM daily_trend)
    ) INTO v_payload;

  RETURN v_payload;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.get_command_center_telemetry(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_command_center_telemetry(integer) TO authenticated, service_role;

REVOKE EXECUTE ON FUNCTION public.get_seller_analytics(uuid, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_seller_analytics(uuid, integer, text) TO authenticated, service_role;
