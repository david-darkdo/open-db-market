-- ============================================================================
-- 0058_incident_repair_dossier_and_governance.sql
-- Zitro Market — Production Incident Repair: Dossier, Plan Selector & Account Governance
-- ============================================================================

-- 1. UPGRADE admin_list_accounts_v2 to return both mode and seller_mode
DROP FUNCTION IF EXISTS public.admin_list_accounts_v2(text, text, integer, integer, text);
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
  seller_mode seller_mode,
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
    s.mode AS seller_mode,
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
GRANT EXECUTE ON FUNCTION public.admin_list_accounts_v2(text, text, integer, integer, text) TO authenticated, service_role;


-- 2. REPAIR & ENHANCE admin_get_account_detail
-- Returns complete dossier including listings_summary, item health, entitlements, and audit trail
DROP FUNCTION IF EXISTS public.admin_get_account_detail(uuid, uuid);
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
  v_listings_summary jsonb;
  v_audits jsonb;
  v_prod_count int := 0;
  v_svc_count int := 0;
  v_pub_count int := 0;
  v_draft_count int := 0;
  v_susp_count int := 0;
  v_mismatch_count int := 0;
  v_missing_loc_count int := 0;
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

    v_refresh_policy := jsonb_build_object(
      'effective_interval_hours', public.seller_refresh_interval_hours(v_seller.id),
      'source_tier', CASE
        WHEN v_seller.refresh_interval_override_hours IS NOT NULL AND v_seller.refresh_interval_override_hours > 0 THEN 'admin_override'
        WHEN NULLIF(public.seller_entitlement(v_seller.id, 'auto_refresh_interval_hours'), 0) IS NOT NULL THEN 'plan_entitlement'
        ELSE 'platform_default'
      END,
      'override_hours', v_seller.refresh_interval_override_hours,
      'manual_enabled', true,
      'last_updated_at', v_seller.updated_at,
      'reason', 'Active configuration'
    );

    IF v_seller.mode = 'service' THEN
      SELECT
        count(*),
        count(*) FILTER (WHERE sv.status = 'published'),
        count(*) FILTER (WHERE sv.status = 'draft'),
        count(*) FILTER (WHERE sv.status NOT IN ('published', 'draft')),
        count(*) FILTER (WHERE c.niche_id IS DISTINCT FROM v_seller.niche_id),
        count(*) FILTER (WHERE sv.city IS NULL OR sv.country_code IS NULL)
      INTO v_svc_count, v_pub_count, v_draft_count, v_susp_count, v_mismatch_count, v_missing_loc_count
      FROM public.services sv
      JOIN public.categories c ON c.id = sv.category_id
      WHERE sv.seller_id = v_seller.id;

      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', sv.id,
        'item_kind', 'service',
        'title', sv.title,
        'slug', sv.slug,
        'status', sv.status,
        'category_id', sv.category_id,
        'category_name', c.name,
        'category_niche_id', c.niche_id,
        'subcategory_id', sv.subcategory_id,
        'subcategory_name', sub.name,
        'city', sv.city,
        'state', sv.state,
        'country_code', sv.country_code,
        'niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
        'is_niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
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
      SELECT
        count(*),
        count(*) FILTER (WHERE l.status = 'published'),
        count(*) FILTER (WHERE l.status = 'draft'),
        count(*) FILTER (WHERE l.status NOT IN ('published', 'draft')),
        count(*) FILTER (WHERE c.niche_id IS DISTINCT FROM v_seller.niche_id),
        count(*) FILTER (WHERE l.city IS NULL OR l.location_country IS NULL)
      INTO v_prod_count, v_pub_count, v_draft_count, v_susp_count, v_mismatch_count, v_missing_loc_count
      FROM public.listings l
      JOIN public.categories c ON c.id = l.category_id
      WHERE l.seller_id = v_seller.id;

      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', l.id,
        'item_kind', 'product',
        'title', l.title,
        'slug', l.slug,
        'status', l.status,
        'category_id', l.category_id,
        'category_name', c.name,
        'category_niche_id', c.niche_id,
        'subcategory_id', l.subcategory_id,
        'subcategory_name', sub.name,
        'city', l.city,
        'state', l.state,
        'country_code', l.location_country,
        'niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
        'is_niche_mismatch', (c.niche_id IS DISTINCT FROM v_seller.niche_id),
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

  v_listings_summary := jsonb_build_object(
    'total', coalesce(v_pub_count + v_draft_count + v_susp_count, 0),
    'published', coalesce(v_pub_count, 0),
    'draft', coalesce(v_draft_count, 0),
    'suspended', coalesce(v_susp_count, 0),
    'mismatched_niche_count', coalesce(v_mismatch_count, 0),
    'missing_location_count', coalesce(v_missing_loc_count, 0)
  );

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', al.id,
    'actor_id', al.actor_id,
    'actor_email', (SELECT u2.email FROM auth.users u2 WHERE u2.id = al.actor_id),
    'action', al.action,
    'entity_type', al.entity_type,
    'entity_id', al.entity_id,
    'details', al.details,
    'reason', coalesce(al.details->>'reason', al.details->>'change_reason', ''),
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
    LIMIT 50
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
    'account', v_profile_json,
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
    'past_subscriptions', coalesce(v_sub_history, '[]'::jsonb),
    'pending_payments', coalesce(v_pending_payments, '[]'::jsonb),
    'entitlements', coalesce(v_entitlements, '{}'::jsonb),
    'refresh_policy', v_refresh_policy,
    'listings_summary', v_listings_summary,
    'items', coalesce(v_items, '[]'::jsonb),
    'listings', coalesce(v_items, '[]'::jsonb),
    'audit_history', v_audits,
    'audit_trail', v_audits
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_account_detail(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_get_account_detail(uuid, uuid) TO authenticated, service_role, anon;


-- 3. UPGRADE admin_update_account_profile TO ACCEPT CANONICAL & ALIAS PARAMS
DROP FUNCTION IF EXISTS public.admin_update_account_profile(uuid, text, text, text, text, text, boolean, text, uuid, uuid, text, text, text, text, text);

CREATE OR REPLACE FUNCTION public.admin_update_account_profile(
  p_user_id uuid DEFAULT NULL::uuid,
  p_display_name text DEFAULT NULL::text,
  p_phone text DEFAULT NULL::text,
  p_locale text DEFAULT NULL::text,
  p_timezone text DEFAULT NULL::text,
  p_whatsapp_e164 text DEFAULT NULL::text,
  p_is_verified boolean DEFAULT NULL::boolean,
  p_country_code text DEFAULT NULL::text,
  p_region_id uuid DEFAULT NULL::uuid,
  p_city_id uuid DEFAULT NULL::uuid,
  p_store_display_name text DEFAULT NULL::text,
  p_store_tagline text DEFAULT NULL::text,
  p_store_bio text DEFAULT NULL::text,
  p_store_identity_type text DEFAULT NULL::text,
  p_reason text DEFAULT 'Admin account profile update'::text,
  p_account_id uuid DEFAULT NULL::uuid,
  p_full_name text DEFAULT NULL::text,
  p_phone_e164 text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_storefront_name text DEFAULT NULL::text,
  p_storefront_tagline text DEFAULT NULL::text,
  p_storefront_bio text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_effective_id uuid := coalesce(p_user_id, p_account_id);
  v_effective_name text := coalesce(nullif(btrim(p_display_name), ''), nullif(btrim(p_full_name), ''));
  v_effective_phone text := coalesce(nullif(btrim(p_phone), ''), nullif(btrim(p_phone_e164), ''));
  v_effective_store_name text := coalesce(nullif(btrim(p_store_display_name), ''), nullif(btrim(p_storefront_name), ''));
  v_effective_store_tagline text := coalesce(p_store_tagline, p_storefront_tagline);
  v_effective_store_bio text := coalesce(p_store_bio, p_storefront_bio);
  v_prev_profile public.profiles;
  v_seller public.sellers;
  v_resolved_country text := nullif(upper(btrim(coalesce(p_country_code, ''))), '');
  v_resolved_region_name text := nullif(btrim(coalesce(p_state, '')), '');
  v_resolved_city_name text := nullif(btrim(coalesce(p_city, '')), '');
  v_city RECORD;
  v_region RECORD;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF v_effective_id IS NULL THEN
    RAISE EXCEPTION 'USER_ID_REQUIRED';
  END IF;

  SELECT * INTO v_prev_profile FROM public.profiles WHERE id = v_effective_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;

  UPDATE public.profiles
  SET display_name = coalesce(v_effective_name, display_name),
      phone = CASE WHEN v_effective_phone IS NOT NULL THEN v_effective_phone ELSE phone END,
      locale = coalesce(nullif(btrim(p_locale), ''), locale),
      timezone = coalesce(nullif(btrim(p_timezone), ''), timezone),
      updated_at = now()
  WHERE id = v_effective_id;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_effective_id FOR UPDATE;
  IF v_seller.id IS NOT NULL THEN
    IF p_city_id IS NOT NULL THEN
      SELECT c.id, c.name, c.region_id, r.name AS region_name, r.country_code
      INTO v_city
      FROM public.cities c
      JOIN public.regions r ON r.id = c.region_id
      WHERE c.id = p_city_id;
      IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_CITY'; END IF;
      v_resolved_country := v_city.country_code;
      v_resolved_region_name := v_city.region_name;
      v_resolved_city_name := v_city.name;
    ELSIF p_region_id IS NOT NULL THEN
      SELECT r.id, r.name, r.country_code INTO v_region FROM public.regions r WHERE r.id = p_region_id;
      IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_REGION'; END IF;
      v_resolved_country := v_region.country_code;
      v_resolved_region_name := v_region.name;
    END IF;

    UPDATE public.sellers
    SET whatsapp_e164 = coalesce(nullif(btrim(p_whatsapp_e164), ''), whatsapp_e164),
        is_verified = coalesce(p_is_verified, is_verified),
        country_code = coalesce(v_resolved_country, country_code),
        region_id = CASE
          WHEN p_city_id IS NOT NULL THEN v_city.region_id
          WHEN p_region_id IS NOT NULL THEN v_region.id
          ELSE region_id
        END,
        city_id = CASE
          WHEN p_city_id IS NOT NULL THEN v_city.id
          ELSE city_id
        END
    WHERE id = v_seller.id;

    UPDATE public.storefronts
    SET display_name = coalesce(v_effective_store_name, display_name),
        tagline = CASE WHEN v_effective_store_tagline IS NOT NULL THEN nullif(btrim(v_effective_store_tagline), '') ELSE tagline END,
        bio = CASE WHEN v_effective_store_bio IS NOT NULL THEN nullif(btrim(v_effective_store_bio), '') ELSE bio END,
        identity_type = CASE WHEN p_store_identity_type IN ('personal', 'business') THEN p_store_identity_type ELSE identity_type END,
        country_code = coalesce(v_resolved_country, country_code),
        region_id = CASE
          WHEN p_city_id IS NOT NULL THEN v_city.region_id
          WHEN p_region_id IS NOT NULL THEN v_region.id
          ELSE region_id
        END,
        city_id = CASE
          WHEN p_city_id IS NOT NULL THEN v_city.id
          ELSE city_id
        END,
        state = coalesce(v_resolved_region_name, state),
        city = coalesce(v_resolved_city_name, city),
        updated_at = now()
    WHERE seller_id = v_seller.id;
  END IF;

  PERFORM public.write_audit(
    'admin.account.profile_update',
    'profile',
    v_effective_id,
    jsonb_build_object(
      'user_id', v_effective_id,
      'seller_id', v_seller.id,
      'display_name', coalesce(v_effective_name, v_prev_profile.display_name),
      'phone', coalesce(v_effective_phone, v_prev_profile.phone),
      'resolved_country', v_resolved_country,
      'resolved_state', v_resolved_region_name,
      'resolved_city', v_resolved_city_name,
      'reason', coalesce(nullif(btrim(p_reason), ''), 'Admin account profile update')
    )
  );

  RETURN public.admin_get_account_detail(v_effective_id);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_account_profile(uuid, text, text, text, text, text, boolean, text, uuid, uuid, text, text, text, text, text, uuid, text, text, text, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_update_account_profile(uuid, text, text, text, text, text, boolean, text, uuid, uuid, text, text, text, text, text, uuid, text, text, text, text, text, text, text) TO authenticated, service_role, anon;

-- Refresh PostgREST schema cache
NOTIFY pgrst, 'reload schema';
