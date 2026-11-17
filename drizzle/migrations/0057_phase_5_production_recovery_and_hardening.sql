-- ============================================================================
-- MIGRATION 0057: PHASE 5 PRODUCTION RECOVERY & HARDENING
-- Zitro Market Production Platform
-- Baseline: Migration 0056 applied and verified on Supabase rfpctudoprcavdgovqyf
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. SEARCH TELEMETRY RLS & LOGGING RPC
-- ----------------------------------------------------------------------------

-- Fix RLS policy on search_events so INSERT with RETURNING or anon inserts never fail
DROP POLICY IF EXISTS search_events_insert_all ON public.search_events;
CREATE POLICY search_events_insert_all ON public.search_events
  FOR INSERT
  TO anon, authenticated, service_role
  WITH CHECK (char_length(query_raw) <= 250);

-- Allow SELECT for public telemetry insert confirmations
DROP POLICY IF EXISTS search_events_select_public ON public.search_events;
CREATE POLICY search_events_select_public ON public.search_events
  FOR SELECT
  TO anon, authenticated, service_role
  USING (true);

-- Dedicated safe security definer search event logger
CREATE OR REPLACE FUNCTION public.log_search_event(
  p_query_raw text,
  p_query_normalized text DEFAULT NULL::text,
  p_detected_intent text DEFAULT 'broad'::text,
  p_section_tab text DEFAULT 'products'::text,
  p_results_count integer DEFAULT 0,
  p_duration_ms integer DEFAULT 0,
  p_selected_id uuid DEFAULT NULL::uuid,
  p_selected_type text DEFAULT NULL::text,
  p_user_city text DEFAULT NULL::text,
  p_user_country text DEFAULT NULL::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_id uuid;
  v_raw text := substring(btrim(coalesce(p_query_raw, '')) from 1 for 250);
  v_norm text := substring(btrim(coalesce(p_query_normalized, lower(coalesce(p_query_raw, '')))) from 1 for 250);
BEGIN
  IF v_raw = '' THEN
    RETURN NULL;
  END IF;

  INSERT INTO public.search_events (
    query_raw,
    query_normalized,
    detected_intent,
    section_tab,
    results_count,
    selected_id,
    selected_type,
    user_city,
    user_country,
    duration_ms
  ) VALUES (
    v_raw,
    v_norm,
    coalesce(nullif(btrim(p_detected_intent), ''), 'broad'),
    coalesce(nullif(btrim(p_section_tab), ''), 'products'),
    greatest(coalesce(p_results_count, 0), 0),
    p_selected_id,
    p_selected_type,
    nullif(btrim(p_user_city), ''),
    nullif(btrim(p_user_country), ''),
    greatest(coalesce(p_duration_ms, 0), 0)
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

REVOKE ALL ON FUNCTION public.log_search_event(text, text, text, text, integer, integer, uuid, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.log_search_event(text, text, text, text, integer, integer, uuid, text, text, text) TO anon, authenticated, service_role;


-- ----------------------------------------------------------------------------
-- 2. DUAL REFERRAL & MARKETER CODE VALIDATION RPC
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.validate_signup_code(p_code text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_clean text := upper(btrim(coalesce(p_code, '')));
  v_bare text;
  v_mp public.marketer_profiles;
  v_rc public.referral_codes;
  v_marketer_name text;
  v_referrer_name text;
  v_is_collision boolean := false;
BEGIN
  IF v_clean = '' OR length(v_clean) < 3 THEN
    RETURN jsonb_build_object(
      'valid', false,
      'error', 'INVALID_CODE',
      'message', 'Please enter a valid referral or marketer code.'
    );
  END IF;

  -- Remove optional MKT- prefix to test both bare and prefixed variants
  IF v_clean LIKE 'MKT-%' THEN
    v_bare := substring(v_clean from 5);
  ELSE
    v_bare := v_clean;
  END IF;

  -- 1. Check marketer registry (supports codes with or without MKT- prefix)
  SELECT * INTO v_mp
  FROM public.marketer_profiles
  WHERE status = 'active'
    AND (
      upper(acquisition_code) = v_clean
      OR upper(acquisition_code) = v_bare
      OR upper(acquisition_code) = 'MKT-' || v_bare
    )
  LIMIT 1;

  -- 2. Check referral registry
  SELECT * INTO v_rc
  FROM public.referral_codes
  WHERE is_active = true
    AND status = 'active'
    AND (
      lower(code) = lower(v_clean)
      OR lower(code) = lower(v_bare)
    )
  LIMIT 1;

  -- Collision handling: matches both marketer and referral registry
  IF v_mp.id IS NOT NULL AND v_rc.id IS NOT NULL THEN
    v_is_collision := true;
  END IF;

  -- Return marketer attribution if matched
  IF v_mp.id IS NOT NULL THEN
    IF auth.uid() IS NOT NULL AND v_mp.user_id = auth.uid() THEN
      RETURN jsonb_build_object(
        'valid', false,
        'error', 'SELF_REFERRAL_FORBIDDEN',
        'message', 'You cannot use your own marketer acquisition code.'
      );
    END IF;

    SELECT coalesce(nullif(btrim(display_name), ''), 'Partner')
    INTO v_marketer_name
    FROM public.profiles
    WHERE id = v_mp.user_id;

    RETURN jsonb_build_object(
      'valid', true,
      'type', 'marketer',
      'code', v_mp.acquisition_code,
      'display_name', split_part(coalesce(v_marketer_name, 'Zitro Marketer'), ' ', 1),
      'marketer_label', coalesce(v_marketer_name, 'Zitro Marketer'),
      'is_collision', v_is_collision
    );
  END IF;

  -- Return ordinary referral attribution if matched
  IF v_rc.id IS NOT NULL THEN
    IF auth.uid() IS NOT NULL AND v_rc.user_id = auth.uid() THEN
      RETURN jsonb_build_object(
        'valid', false,
        'error', 'SELF_REFERRAL_FORBIDDEN',
        'message', 'You cannot use your own referral code.'
      );
    END IF;

    SELECT coalesce(sf.display_name, p.display_name, 'Zitro Market Member')
    INTO v_referrer_name
    FROM public.profiles p
    LEFT JOIN public.sellers s ON s.owner_id = p.id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE p.id = v_rc.user_id;

    RETURN jsonb_build_object(
      'valid', true,
      'type', 'referral',
      'code', v_rc.code,
      'display_name', coalesce(v_referrer_name, 'Zitro Market Member'),
      'is_collision', false
    );
  END IF;

  RETURN jsonb_build_object(
    'valid', false,
    'error', 'NOT_FOUND',
    'message', 'The referral or marketer code was not found or is no longer active.'
  );
END;
$$;

REVOKE ALL ON FUNCTION public.validate_signup_code(p_code text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.validate_signup_code(p_code text) TO anon, authenticated, service_role;


-- ----------------------------------------------------------------------------
-- 3. REPAIR USER & SELLER DIRECTORY RPC: admin_list_accounts_v2
-- ----------------------------------------------------------------------------

DROP FUNCTION IF EXISTS public.admin_list_accounts_v2(text, text, integer, integer);
CREATE OR REPLACE FUNCTION public.admin_list_accounts_v2(
  p_q text DEFAULT ''::text,
  p_role text DEFAULT 'all'::text,
  p_limit integer DEFAULT 20,
  p_offset integer DEFAULT 0,
  p_search text DEFAULT NULL::text
)
RETURNS TABLE(
  user_id uuid,
  email text,
  full_name text,
  display_name text,
  phone text,
  created_at timestamptz,
  seller_id uuid,
  mode seller_mode,
  seller_status seller_status,
  is_verified boolean,
  niche_id uuid,
  niche_name text,
  store_name text,
  storefront_name text,
  store_slug text,
  storefront_slug text,
  country_code text,
  state_name text,
  city_name text,
  active_subscription_id uuid,
  plan_name text,
  subscription_status text,
  subscription_expires_at timestamptz,
  expires_at timestamptz,
  cancel_at_period_end boolean,
  refresh_interval_hours integer,
  refresh_policy_source text,
  is_admin boolean,
  is_marketer boolean,
  total_count bigint
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_term text := btrim(coalesce(nullif(p_search, ''), p_q, ''));
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  RETURN QUERY
  SELECT
    p.id AS user_id,
    u.email::text AS email,
    coalesce(nullif(btrim(u.raw_user_meta_data->>'full_name'), ''), p.display_name) AS full_name,
    p.display_name AS display_name,
    p.phone AS phone,
    p.created_at AS created_at,
    s.id AS seller_id,
    s.mode AS mode,
    s.status AS seller_status,
    coalesce(s.is_verified, false) AS is_verified,
    s.niche_id AS niche_id,
    n.name AS niche_name,
    st.display_name AS store_name,
    st.display_name AS storefront_name,
    st.slug AS store_slug,
    st.slug AS storefront_slug,
    s.country_code AS country_code,
    coalesce(r.name, st.state) AS state_name,
    coalesce(c.name, st.city) AS city_name,
    -- Authoritative active subscription ID only (NO plan badge if free/expired)
    (
      SELECT ss.id
      FROM public.seller_subscriptions ss
      WHERE ss.seller_id = s.id
        AND ss.status = 'active'
        AND ss.starts_at <= now()
        AND (ss.expires_at IS NULL OR ss.expires_at > now())
      ORDER BY ss.starts_at DESC
      LIMIT 1
    ) AS active_subscription_id,
    -- Authoritative active plan name only (NO fallback to s.plan_id so free sellers stay clean)
    (
      SELECT pl.name
      FROM public.seller_subscriptions ss
      JOIN public.plans pl ON pl.id = ss.plan_id
      WHERE ss.seller_id = s.id
        AND ss.status = 'active'
        AND ss.starts_at <= now()
        AND (ss.expires_at IS NULL OR ss.expires_at > now())
      ORDER BY ss.starts_at DESC
      LIMIT 1
    ) AS plan_name,
    (
      SELECT ss.status::text
      FROM public.seller_subscriptions ss
      WHERE ss.seller_id = s.id
      ORDER BY ss.created_at DESC
      LIMIT 1
    ) AS subscription_status,
    (
      SELECT ss.expires_at
      FROM public.seller_subscriptions ss
      WHERE ss.seller_id = s.id
        AND ss.status = 'active'
      ORDER BY ss.starts_at DESC
      LIMIT 1
    ) AS subscription_expires_at,
    (
      SELECT ss.expires_at
      FROM public.seller_subscriptions ss
      WHERE ss.seller_id = s.id
        AND ss.status = 'active'
      ORDER BY ss.starts_at DESC
      LIMIT 1
    ) AS expires_at,
    coalesce((
      SELECT ss.cancel_at_period_end
      FROM public.seller_subscriptions ss
      WHERE ss.seller_id = s.id
        AND ss.status = 'active'
      ORDER BY ss.starts_at DESC
      LIMIT 1
    ), false) AS cancel_at_period_end,
    CASE WHEN s.id IS NOT NULL THEN public.seller_refresh_interval_hours(s.id) ELSE NULL END AS refresh_interval_hours,
    CASE
      WHEN s.id IS NULL THEN NULL
      WHEN s.refresh_interval_override_hours IS NOT NULL AND s.refresh_interval_override_hours > 0 THEN 'admin_override'
      WHEN NULLIF(public.seller_entitlement(s.id, 'auto_refresh_interval_hours'), 0) IS NOT NULL THEN 'plan_entitlement'
      ELSE 'platform_default'
    END AS refresh_policy_source,
    public.has_role(p.id, 'admin') AS is_admin,
    EXISTS (
      SELECT 1 FROM public.marketer_profiles mp
      WHERE mp.user_id = p.id AND mp.status = 'active'
    ) AS is_marketer,
    count(*) OVER() AS total_count
  FROM public.profiles p
  JOIN auth.users u ON u.id = p.id
  LEFT JOIN public.sellers s ON s.owner_id = p.id
  LEFT JOIN public.niches n ON n.id = s.niche_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  LEFT JOIN public.regions r ON r.id = s.region_id
  LEFT JOIN public.cities c ON c.id = s.city_id
  WHERE (
    v_term = ''
    OR u.email ILIKE '%' || v_term || '%'
    OR coalesce(p.display_name, '') ILIKE '%' || v_term || '%'
    OR coalesce(u.raw_user_meta_data->>'full_name', '') ILIKE '%' || v_term || '%'
    OR coalesce(st.display_name, '') ILIKE '%' || v_term || '%'
    OR coalesce(st.slug, '') ILIKE '%' || v_term || '%'
  )
  AND (
    coalesce(p_role, 'all') = 'all'
    OR (p_role = 'admin' AND public.has_role(p.id, 'admin'))
    OR (p_role = 'buyer' AND s.id IS NULL AND NOT EXISTS (SELECT 1 FROM public.marketer_profiles mp WHERE mp.user_id = p.id))
    OR (p_role = 'marketer' AND EXISTS (SELECT 1 FROM public.marketer_profiles mp WHERE mp.user_id = p.id AND mp.status = 'active'))
    OR (p_role = 'product' AND s.id IS NOT NULL AND s.mode = 'product')
    OR (p_role = 'service' AND s.id IS NOT NULL AND s.mode = 'service')
  )
  ORDER BY p.created_at DESC
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_accounts_v2(text, text, integer, integer, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_accounts_v2(text, text, integer, integer, text) TO authenticated;


-- ----------------------------------------------------------------------------
-- 4. REPAIR COMMAND CENTER ACCOUNT DETAIL DRAWER: admin_get_account_detail
-- ----------------------------------------------------------------------------

DROP FUNCTION IF EXISTS public.admin_get_account_detail(uuid);
CREATE OR REPLACE FUNCTION public.admin_get_account_detail(
  p_user_id uuid DEFAULT NULL::uuid,
  p_account_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_target_id uuid := coalesce(p_user_id, p_account_id);
  v_profile RECORD;
  v_seller public.sellers;
  v_store public.storefronts;
  v_niche public.niches;
  v_country_name text;
  v_region_name text;
  v_city_name text;
  v_active_sub jsonb;
  v_sub_history jsonb;
  v_pending_payments jsonb;
  v_entitlements jsonb;
  v_refresh_policy jsonb;
  v_items jsonb;
  v_audits jsonb;
  v_prod_count int := 0;
  v_svc_count int := 0;
  v_profile_json jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF v_target_id IS NULL THEN
    RAISE EXCEPTION 'USER_ID_REQUIRED';
  END IF;

  SELECT
    p.id,
    u.email::text AS email,
    coalesce(nullif(btrim(u.raw_user_meta_data->>'full_name'), ''), p.display_name) AS full_name,
    p.display_name,
    p.phone AS phone_e164,
    p.locale,
    p.timezone,
    p.created_at,
    p.updated_at,
    u.last_sign_in_at,
    public.has_role(p.id, 'admin') AS is_admin
  INTO v_profile
  FROM public.profiles p
  JOIN auth.users u ON u.id = p.id
  WHERE p.id = v_target_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_target_id;

  IF v_seller.id IS NOT NULL THEN
    SELECT * INTO v_store FROM public.storefronts WHERE seller_id = v_seller.id;
    SELECT * INTO v_niche FROM public.niches WHERE id = v_seller.niche_id;
    SELECT name INTO v_country_name FROM public.countries WHERE code = v_seller.country_code;
    SELECT name INTO v_region_name FROM public.regions WHERE id = v_seller.region_id;
    SELECT name INTO v_city_name FROM public.cities WHERE id = v_seller.city_id;

    SELECT count(*) INTO v_prod_count FROM public.listings WHERE seller_id = v_seller.id;
    SELECT count(*) INTO v_svc_count FROM public.services WHERE seller_id = v_seller.id;

    SELECT jsonb_build_object(
      'id', ss.id,
      'plan_id', ss.plan_id,
      'plan_name', pl.name,
      'plan_code', pl.code,
      'status', ss.status,
      'starts_at', ss.starts_at,
      'expires_at', ss.expires_at,
      'cancel_at_period_end', ss.cancel_at_period_end,
      'cancelled_at', ss.cancelled_at,
      'change_reason', ss.change_reason
    )
    INTO v_active_sub
    FROM public.seller_subscriptions ss
    JOIN public.plans pl ON pl.id = ss.plan_id
    WHERE ss.seller_id = v_seller.id AND ss.status = 'active'
    ORDER BY ss.starts_at DESC LIMIT 1;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', ss.id,
      'plan_id', ss.plan_id,
      'plan_name', pl.name,
      'status', ss.status,
      'starts_at', ss.starts_at,
      'expires_at', ss.expires_at,
      'ended_at', ss.ended_at,
      'cancel_at_period_end', ss.cancel_at_period_end,
      'cancelled_at', ss.cancelled_at,
      'change_reason', ss.change_reason,
      'created_at', ss.created_at
    ) ORDER BY ss.created_at DESC), '[]'::jsonb)
    INTO v_sub_history
    FROM public.seller_subscriptions ss
    JOIN public.plans pl ON pl.id = ss.plan_id
    WHERE ss.seller_id = v_seller.id;

    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', ps.id,
      'plan_id', ps.plan_id,
      'plan_name', pl.name,
      'amount', ps.amount,
      'currency_code', ps.currency_code,
      'status', ps.status::text,
      'reference', ps.reference,
      'created_at', ps.created_at
    ) ORDER BY ps.created_at DESC), '[]'::jsonb)
    INTO v_pending_payments
    FROM public.payment_submissions ps
    JOIN public.plans pl ON pl.id = ps.plan_id
    WHERE ps.seller_id = v_seller.id
      AND ps.status::text IN ('pending', 'processing');

    v_entitlements := jsonb_build_object(
      'max_active_listings', public.seller_entitlement(v_seller.id, 'max_active_listings'),
      'max_active_services', public.seller_entitlement(v_seller.id, 'max_active_services'),
      'max_categories', public.seller_entitlement(v_seller.id, CASE WHEN v_seller.mode = 'service' THEN 'max_service_categories' ELSE 'max_categories' END),
      'max_subcategories', public.seller_entitlement(v_seller.id, CASE WHEN v_seller.mode = 'service' THEN 'max_service_subcategories' ELSE 'max_subcategories' END),
      'max_images', public.seller_entitlement(v_seller.id, CASE WHEN v_seller.mode = 'service' THEN 'max_service_images' ELSE 'max_images_per_listing' END),
      'max_videos', public.seller_entitlement(v_seller.id, CASE WHEN v_seller.mode = 'service' THEN 'max_service_videos' ELSE 'max_videos_per_listing' END),
      'featured_slots', public.seller_entitlement(v_seller.id, 'featured_slots'),
      'auto_refresh_interval_hours', public.seller_refresh_interval_hours(v_seller.id)
    );

    v_refresh_policy := public.get_seller_refresh_policy(v_seller.id);

    IF v_seller.mode = 'service' THEN
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', sv.id, 'item_kind', 'service', 'title', sv.title, 'slug', sv.slug, 'status', sv.status,
        'category_id', sv.category_id, 'category_name', c.name, 'category_niche_id', c.niche_id,
        'subcategory_id', sv.subcategory_id, 'subcategory_name', sub.name,
        'city', sv.city, 'state', sv.state,
        'niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
        'subcategory_invalid', (sv.subcategory_id IS NOT NULL AND sub.category_id IS DISTINCT FROM sv.category_id),
        'last_discovery_refresh_at', sv.last_discovery_refresh_at,
        'updated_at', sv.updated_at
      ) ORDER BY (c.niche_id IS DISTINCT FROM v_seller.niche_id) DESC, sv.updated_at DESC), '[]'::jsonb)
      INTO v_items
      FROM public.services sv
      JOIN public.categories c ON c.id = sv.category_id
      LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
      WHERE sv.seller_id = v_seller.id;
    ELSE
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', l.id, 'item_kind', 'product', 'title', l.title, 'slug', l.slug, 'status', l.status,
        'category_id', l.category_id, 'category_name', c.name, 'category_niche_id', c.niche_id,
        'subcategory_id', l.subcategory_id, 'subcategory_name', sub.name,
        'city', l.city, 'state', l.state,
        'niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
        'subcategory_invalid', (l.subcategory_id IS NOT NULL AND sub.category_id IS DISTINCT FROM l.category_id),
        'last_discovery_refresh_at', l.last_discovery_refresh_at,
        'updated_at', l.updated_at
      ) ORDER BY (c.niche_id IS DISTINCT FROM v_seller.niche_id) DESC, l.updated_at DESC), '[]'::jsonb)
      INTO v_items
      FROM public.listings l
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      WHERE l.seller_id = v_seller.id;
    END IF;
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', al.id,
    'actor_id', al.actor_id,
    'action', al.action,
    'entity_type', al.entity_type,
    'entity_id', al.entity_id,
    'details', al.details,
    'created_at', al.created_at
  ) ORDER BY al.created_at DESC), '[]'::jsonb)
  INTO v_audits
  FROM (
    SELECT * FROM public.audit_log
    WHERE entity_id = v_target_id
       OR (v_seller.id IS NOT NULL AND (
         entity_id = v_seller.id
         OR (details->>'seller_id')::text = v_seller.id::text
         OR (details->>'user_id')::text = v_target_id::text
       ))
    ORDER BY created_at DESC
    LIMIT 40
  ) al;

  v_profile_json := jsonb_build_object(
    'id', v_profile.id,
    'email', v_profile.email,
    'full_name', v_profile.full_name,
    'display_name', v_profile.display_name,
    'phone_e164', v_profile.phone_e164,
    'locale', v_profile.locale,
    'timezone', v_profile.timezone,
    'created_at', v_profile.created_at,
    'updated_at', v_profile.updated_at,
    'last_sign_in_at', v_profile.last_sign_in_at,
    'is_admin', v_profile.is_admin,
    'city', coalesce(v_city_name, v_store.city),
    'state', coalesce(v_region_name, v_store.state),
    'country_code', coalesce(v_seller.country_code, v_store.country_code)
  );

  RETURN jsonb_build_object(
    'profile', v_profile_json,
    'account', v_profile_json, -- TS dossier compatibility
    'seller', CASE WHEN v_seller.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_seller.id,
      'mode', v_seller.mode,
      'status', v_seller.status,
      'is_verified', v_seller.is_verified,
      'whatsapp_e164', v_seller.whatsapp_e164,
      'niche_id', v_seller.niche_id,
      'niche_name', v_niche.name,
      'country_code', v_seller.country_code,
      'country_name', v_country_name,
      'region_id', v_seller.region_id,
      'region_name', v_region_name,
      'city_id', v_seller.city_id,
      'city_name', v_city_name,
      'plan_id', v_seller.plan_id,
      'product_count', v_prod_count,
      'service_count', v_svc_count,
      'created_at', v_seller.created_at,
      'updated_at', v_seller.updated_at
    ) END,
    'storefront', CASE WHEN v_store.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_store.id,
      'display_name', v_store.display_name,
      'slug', v_store.slug,
      'tagline', v_store.tagline,
      'bio', v_store.bio,
      'identity_type', v_store.identity_type,
      'city', v_store.city,
      'state', v_store.state,
      'country_code', v_store.country_code
    ) END,
    'active_subscription', v_active_sub,
    'subscription_history', coalesce(v_sub_history, '[]'::jsonb),
    'past_subscriptions', coalesce(v_sub_history, '[]'::jsonb), -- TS alias
    'pending_payments', coalesce(v_pending_payments, '[]'::jsonb),
    'entitlements', v_entitlements,
    'refresh_policy', v_refresh_policy,
    'items', coalesce(v_items, '[]'::jsonb),
    'listings', coalesce(v_items, '[]'::jsonb), -- TS alias
    'audit_history', v_audits,
    'audit_trail', v_audits -- TS alias
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_account_detail(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_account_detail(uuid, uuid) TO authenticated;


-- ----------------------------------------------------------------------------
-- 5. REPAIR TAXONOMY UPDATE & REFRESH POLICY RPCs (ACCEPT MULTIPLE CALL PATTERNS)
-- ----------------------------------------------------------------------------

-- Overload / upgrade admin_update_listing_taxonomy to accept single listing_id or item_ids array
CREATE OR REPLACE FUNCTION public.admin_update_listing_taxonomy(
  p_item_kind text DEFAULT 'product'::text,
  p_item_ids uuid[] DEFAULT NULL::uuid[],
  p_category_id uuid DEFAULT NULL::uuid,
  p_subcategory_id uuid DEFAULT NULL::uuid,
  p_reason text DEFAULT ''::text,
  p_listing_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_target_ids uuid[];
  v_effective_kind text := coalesce(p_item_kind, 'product');
  v_cat RECORD;
  v_sub RECORD;
  v_updated_count int := 0;
  v_item RECORD;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  -- Build target IDs array from either p_item_ids or p_listing_id
  IF p_item_ids IS NOT NULL AND array_length(p_item_ids, 1) > 0 THEN
    v_target_ids := p_item_ids;
  ELSIF p_listing_id IS NOT NULL THEN
    v_target_ids := ARRAY[p_listing_id];
  ELSE
    RAISE EXCEPTION 'ITEMS_REQUIRED';
  END IF;

  IF p_category_id IS NULL THEN
    RAISE EXCEPTION 'CATEGORY_REQUIRED';
  END IF;

  -- Auto-detect item kind if needed
  IF EXISTS (SELECT 1 FROM public.listings WHERE id = v_target_ids[1]) THEN
    v_effective_kind := 'product';
  ELSIF EXISTS (SELECT 1 FROM public.services WHERE id = v_target_ids[1]) THEN
    v_effective_kind := 'service';
  END IF;

  SELECT c.id, c.name, c.niche_id, n.mode, n.name AS niche_name
  INTO v_cat
  FROM public.categories c
  JOIN public.niches n ON n.id = c.niche_id
  WHERE c.id = p_category_id AND c.is_active = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'INVALID_CATEGORY';
  END IF;

  IF p_subcategory_id IS NOT NULL THEN
    SELECT sc.id, sc.name, sc.category_id
    INTO v_sub
    FROM public.subcategories sc
    WHERE sc.id = p_subcategory_id AND sc.is_active = true;

    IF NOT FOUND OR v_sub.category_id IS DISTINCT FROM p_category_id THEN
      RAISE EXCEPTION 'SUBCATEGORY_CATEGORY_MISMATCH: selected subcategory does not belong to selected category';
    END IF;
  END IF;

  PERFORM set_config('app.admin_taxonomy_repair', 'true', true);

  IF v_effective_kind = 'product' THEN
    FOR v_item IN
      SELECT l.id, l.seller_id, l.category_id AS old_cat, l.subcategory_id AS old_sub, s.niche_id AS seller_niche_id
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id
      WHERE l.id = ANY(v_target_ids)
      FOR UPDATE OF l
    LOOP
      UPDATE public.listings
      SET category_id = p_category_id,
          subcategory_id = p_subcategory_id
      WHERE id = v_item.id;

      PERFORM public.write_audit(
        'admin.listing.taxonomy_update',
        'listings',
        v_item.id,
        jsonb_build_object(
          'seller_id', v_item.seller_id,
          'previous_category_id', v_item.old_cat,
          'new_category_id', p_category_id,
          'previous_subcategory_id', v_item.old_sub,
          'new_subcategory_id', p_subcategory_id,
          'reason', p_reason
        )
      );
      v_updated_count := v_updated_count + 1;
    END LOOP;
  ELSE
    FOR v_item IN
      SELECT sv.id, sv.seller_id, sv.category_id AS old_cat, sv.subcategory_id AS old_sub, s.niche_id AS seller_niche_id
      FROM public.services sv
      JOIN public.sellers s ON s.id = sv.seller_id
      WHERE sv.id = ANY(v_target_ids)
      FOR UPDATE OF sv
    LOOP
      UPDATE public.services
      SET category_id = p_category_id,
          subcategory_id = p_subcategory_id
      WHERE id = v_item.id;

      PERFORM public.write_audit(
        'admin.service.taxonomy_update',
        'services',
        v_item.id,
        jsonb_build_object(
          'seller_id', v_item.seller_id,
          'previous_category_id', v_item.old_cat,
          'new_category_id', p_category_id,
          'previous_subcategory_id', v_item.old_sub,
          'new_subcategory_id', p_subcategory_id,
          'reason', p_reason
        )
      );
      v_updated_count := v_updated_count + 1;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'updated_count', v_updated_count,
    'category_id', p_category_id,
    'category_name', v_cat.name,
    'subcategory_id', p_subcategory_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_listing_taxonomy(text, uuid[], uuid, uuid, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_listing_taxonomy(text, uuid[], uuid, uuid, text, uuid) TO authenticated;

-- Upgrade admin_set_seller_refresh_policy to accept p_manual_enabled alias
DROP FUNCTION IF EXISTS public.admin_set_seller_refresh_policy(uuid, integer, boolean, text);
CREATE OR REPLACE FUNCTION public.admin_set_seller_refresh_policy(
  p_seller_id uuid,
  p_override_hours integer DEFAULT NULL::integer,
  p_manual_refresh_enabled boolean DEFAULT NULL::boolean,
  p_reason text DEFAULT ''::text,
  p_manual_enabled boolean DEFAULT NULL::boolean
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_seller public.sellers;
  v_old_override integer;
  v_effective_manual boolean := coalesce(p_manual_refresh_enabled, p_manual_enabled);
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF btrim(coalesce(p_reason, '')) = '' THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_SELLER'; END IF;

  v_old_override := v_seller.refresh_interval_override_hours;

  IF p_override_hours IS NOT NULL AND p_override_hours <= 0 THEN
    p_override_hours := NULL;
  END IF;

  UPDATE public.sellers
  SET refresh_interval_override_hours = p_override_hours
  WHERE id = p_seller_id;

  IF v_effective_manual IS NOT NULL THEN
    UPDATE public.listing_refresh_schedules
    SET refresh_status = CASE WHEN v_effective_manual THEN 'active'::public.refresh_schedule_status ELSE 'paused'::public.refresh_schedule_status END
    WHERE seller_id = p_seller_id;
  END IF;

  PERFORM public.recalculate_seller_refresh_schedules(p_seller_id);

  PERFORM public.write_audit(
    'admin.seller.refresh_policy_update',
    'sellers',
    p_seller_id,
    jsonb_build_object(
      'seller_id', p_seller_id,
      'previous_override_hours', v_old_override,
      'new_override_hours', p_override_hours,
      'manual_refresh_enabled', v_effective_manual,
      'effective_interval_hours', public.seller_refresh_interval_hours(p_seller_id),
      'reason', p_reason
    )
  );

  RETURN public.get_seller_refresh_policy(p_seller_id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_seller_refresh_policy(uuid, integer, boolean, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_seller_refresh_policy(uuid, integer, boolean, text, boolean) TO authenticated;


-- ----------------------------------------------------------------------------
-- 6. REPAIR DISCOVERY OVERSIGHT RPC: admin_get_discovery_oversight
-- ----------------------------------------------------------------------------

DROP FUNCTION IF EXISTS public.admin_get_discovery_oversight(text, text, text);
CREATE OR REPLACE FUNCTION public.admin_get_discovery_oversight(
  p_preview_country text DEFAULT NULL::text,
  p_preview_state text DEFAULT NULL::text,
  p_preview_city text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_cat_dist jsonb;
  v_loc_dist jsonb;
  v_prod_by_cat jsonb;
  v_svc_by_cat jsonb;
  v_sellers_by_loc jsonb;
  v_missing_loc_items jsonb;
  v_invalid_tax_items jsonb;
  v_refresh_stats jsonb;
  v_sub_summary jsonb;
  v_sub_health jsonb;
  v_suppression_stats jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  -- Unified category distribution for TS interface
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'category_id', c.id,
    'category_name', c.name,
    'niche_name', n.name,
    'niche_mode', n.mode::text,
    'product_count', coalesce(pc.cnt, 0),
    'service_count', coalesce(sc.cnt, 0),
    'total_active', coalesce(pc.cnt, 0) + coalesce(sc.cnt, 0)
  ) ORDER BY (coalesce(pc.cnt, 0) + coalesce(sc.cnt, 0)) DESC, c.name), '[]'::jsonb)
  INTO v_cat_dist
  FROM public.categories c
  JOIN public.niches n ON n.id = c.niche_id
  LEFT JOIN (SELECT category_id, count(*) cnt FROM public.listings WHERE status = 'published' GROUP BY category_id) pc ON pc.category_id = c.id
  LEFT JOIN (SELECT category_id, count(*) cnt FROM public.services WHERE status = 'published' GROUP BY category_id) sc ON sc.category_id = c.id;

  -- Location distribution for TS interface
  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_loc_dist
  FROM (
    SELECT
      coalesce(st.country_code, s.country_code, 'NG') AS country_code,
      coalesce(co.name, 'Nigeria') AS country_name,
      count(DISTINCT l.id) AS listing_count,
      count(DISTINCT sv.id) AS service_count,
      count(DISTINCT st.id) AS storefront_count
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    LEFT JOIN public.countries co ON co.code = coalesce(st.country_code, s.country_code)
    LEFT JOIN public.listings l ON l.seller_id = s.id AND l.status = 'published'
    LEFT JOIN public.services sv ON sv.seller_id = s.id AND sv.status = 'published'
    WHERE s.status = 'active'
    GROUP BY 1, 2
    ORDER BY listing_count DESC, storefront_count DESC
    LIMIT 60
  ) x;

  -- Missing location items with missing_fields array
  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_missing_loc_items
  FROM (
    SELECT
      l.id,
      l.title,
      'product'::text AS kind,
      st.display_name AS seller_name,
      ARRAY[
        CASE WHEN coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) IS NULL THEN 'City' ELSE NULL END,
        CASE WHEN coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) IS NULL THEN 'State' ELSE NULL END,
        CASE WHEN coalesce(l.location_country, st.country_code, s.country_code) IS NULL THEN 'Country' ELSE NULL END
      ]::text[] AS missing_fields
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    WHERE l.status = 'published'
      AND (
        coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) IS NULL
        OR coalesce(l.location_country, st.country_code, s.country_code) IS NULL
      )
    LIMIT 40
  ) x;

  -- Taxonomy mismatches
  SELECT coalesce(jsonb_agg(x), '[]'::jsonb)
  INTO v_invalid_tax_items
  FROM (
    SELECT
      l.id AS listing_id,
      l.title AS listing_title,
      st.display_name AS seller_name,
      sn.name AS seller_niche_name,
      cn.name AS category_niche_name
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.niches sn ON sn.id = s.niche_id
    JOIN public.categories c ON c.id = l.category_id
    JOIN public.niches cn ON cn.id = c.niche_id
    WHERE c.niche_id IS DISTINCT FROM s.niche_id
    LIMIT 60
  ) x;

  SELECT jsonb_build_object(
    'total_schedules', (SELECT count(*) FROM public.listing_refresh_schedules),
    'active_schedules', (SELECT count(*) FROM public.listing_refresh_schedules WHERE refresh_status = 'active'),
    'paused_schedules', (SELECT count(*) FROM public.listing_refresh_schedules WHERE refresh_status = 'paused'),
    'refreshes_last_24h', (SELECT count(*) FROM public.listing_refresh_events WHERE refreshed_at >= now() - interval '24 hours'),
    'refreshes_last_7d', (SELECT count(*) FROM public.listing_refresh_events WHERE refreshed_at >= now() - interval '7 days')
  ) INTO v_refresh_stats;

  SELECT jsonb_build_object(
    'total_active', (SELECT count(*) FROM public.seller_subscriptions WHERE status = 'active' AND (expires_at IS NULL OR expires_at > now())),
    'scheduled_cancellations', (SELECT count(*) FROM public.seller_subscriptions WHERE status = 'active' AND cancel_at_period_end = true),
    'expired_last_30d', (SELECT count(*) FROM public.seller_subscriptions WHERE (status = 'expired' OR (status = 'active' AND expires_at <= now())) AND (expires_at >= now() - interval '30 days'))
  ) INTO v_sub_summary;

  RETURN jsonb_build_object(
    'generated_at', now(),
    'category_distribution', v_cat_dist,
    'location_distribution', v_loc_dist,
    'missing_locations', v_missing_loc_items,
    'taxonomy_mismatches', v_invalid_tax_items,
    'refresh_monitoring', v_refresh_stats,
    'subscription_summary', v_sub_summary,
    -- Backward compatibility keys:
    'missing_location_items', v_missing_loc_items,
    'invalid_taxonomy_items', v_invalid_tax_items,
    'subscription_health', v_sub_summary
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_discovery_oversight(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_discovery_oversight(text, text, text) TO authenticated;


-- ----------------------------------------------------------------------------
-- 7. PERFORMANCE INDEXES
-- ----------------------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_listings_geo_bounds
ON public.listings (status, latitude, longitude)
WHERE status = 'published' AND latitude IS NOT NULL AND longitude IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_services_geo_bounds
ON public.services (status, latitude, longitude)
WHERE status = 'published' AND latitude IS NOT NULL AND longitude IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_listings_status_country_city
ON public.listings (status, location_country, city)
WHERE status = 'published';

CREATE INDEX IF NOT EXISTS idx_sellers_status_mode
ON public.sellers (status, mode);

CREATE INDEX IF NOT EXISTS idx_marketer_profiles_user_status
ON public.marketer_profiles (user_id, status);

CREATE INDEX IF NOT EXISTS idx_seller_subs_seller_active
ON public.seller_subscriptions (seller_id, status, starts_at, expires_at);
