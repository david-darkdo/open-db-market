-- Migration: 0100_seo_entitlement_and_lifecycle_foundation
-- Purpose:
--   1. Preserve valid active paid subscriptions even on retired plans (plans.is_active = false).
--   2. Fall back cleanly to the seller's active default free plan when prior subscriptions expire.
--   3. Add deterministic non-destructive paused-quota state (quota_paused_at, quota_pause_reason)
--      to listings & services, synced automatically on subscription expiry/renewal and seller status changes.
--   4. Add persistent historical URL & redirect preservation registry (seo_url_redirects) with chain flattening.
--   5. Expose central lifecycle & sitemap parity RPCs (resolve_entity_seo_state, resolve_public_url_lifecycle,
--      get_sitemap_eligible_inventory_v1, get_active_taxonomy_counts_v1).
--   6. Enforce quota_paused_at IS NULL across RLS, discovery, search, showroom facets, recommendations,
--      geo location landing stats, and location_subcategory distinct seller threshold (>= 2).

-- =====================================================================
-- 1. NON-DESTRUCTIVE QUOTA PAUSE COLUMNS & PARTIAL ELIGIBILITY INDEXES
-- =====================================================================
ALTER TABLE public.listings
  ADD COLUMN IF NOT EXISTS quota_paused_at timestamptz NULL,
  ADD COLUMN IF NOT EXISTS quota_pause_reason text NULL;

ALTER TABLE public.services
  ADD COLUMN IF NOT EXISTS quota_paused_at timestamptz NULL,
  ADD COLUMN IF NOT EXISTS quota_pause_reason text NULL;

CREATE INDEX IF NOT EXISTS listings_public_eligible_idx
  ON public.listings (category_id, subcategory_id, published_at DESC NULLS LAST, id)
  WHERE status = 'published' AND quota_paused_at IS NULL;

CREATE INDEX IF NOT EXISTS listings_seller_active_pub_idx
  ON public.listings (seller_id, published_at DESC NULLS LAST, created_at DESC, id)
  WHERE status = 'published';

CREATE INDEX IF NOT EXISTS services_public_eligible_idx
  ON public.services (category_id, subcategory_id, published_at DESC NULLS LAST, id)
  WHERE status = 'published' AND quota_paused_at IS NULL;

CREATE INDEX IF NOT EXISTS services_seller_active_pub_idx
  ON public.services (seller_id, published_at DESC NULLS LAST, created_at DESC, id)
  WHERE status = 'published';

-- =====================================================================
-- 2. HISTORICAL URL & REDIRECT PRESERVATION REGISTRY
-- =====================================================================
CREATE TABLE IF NOT EXISTS public.seo_url_redirects (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  old_path text NOT NULL UNIQUE,
  target_path text NULL,
  entity_type text NOT NULL CHECK (entity_type IN ('product', 'service', 'showroom')),
  entity_id uuid NOT NULL,
  http_status integer NOT NULL CHECK (http_status IN (301, 302, 410)),
  reason text NOT NULL,
  was_published boolean NOT NULL DEFAULT true,
  was_indexed boolean NOT NULL DEFAULT false,
  category_slug text NULL,
  subcategory_slug text NULL,
  seller_slug text NULL,
  entity_title text NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS seo_url_redirects_entity_idx
  ON public.seo_url_redirects (entity_type, entity_id);

CREATE INDEX IF NOT EXISTS seo_url_redirects_target_idx
  ON public.seo_url_redirects (target_path)
  WHERE target_path IS NOT NULL;

ALTER TABLE public.seo_url_redirects ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS seo_url_redirects_public_read ON public.seo_url_redirects;
CREATE POLICY seo_url_redirects_public_read
  ON public.seo_url_redirects
  FOR SELECT
  TO anon, authenticated
  USING (true);

GRANT SELECT ON public.seo_url_redirects TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public._normalize_seo_path(p_path text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_clean text;
BEGIN
  IF p_path IS NULL OR btrim(p_path) = '' THEN
    RETURN NULL;
  END IF;
  v_clean := regexp_replace(lower(btrim(p_path)), '[?#].*$', '');
  IF left(v_clean, 1) <> '/' THEN
    v_clean := '/' || v_clean;
  END IF;
  IF length(v_clean) > 1 THEN
    v_clean := regexp_replace(v_clean, '/+$', '');
  END IF;
  RETURN v_clean;
END;
$function$;

CREATE OR REPLACE FUNCTION public._record_seo_url_redirect(
  p_old_path text,
  p_target_path text,
  p_entity_type text,
  p_entity_id uuid,
  p_http_status integer,
  p_reason text,
  p_entity_title text DEFAULT NULL,
  p_category_slug text DEFAULT NULL,
  p_subcategory_slug text DEFAULT NULL,
  p_seller_slug text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_old text := public._normalize_seo_path(p_old_path);
  v_target text := public._normalize_seo_path(p_target_path);
BEGIN
  IF v_old IS NULL OR p_entity_id IS NULL THEN
    RETURN;
  END IF;

  IF p_http_status IN (301, 302) AND (v_target IS NULL OR v_target = v_old) THEN
    RETURN;
  END IF;

  INSERT INTO public.seo_url_redirects (
    old_path,
    target_path,
    entity_type,
    entity_id,
    http_status,
    reason,
    was_published,
    category_slug,
    subcategory_slug,
    seller_slug,
    entity_title,
    updated_at
  )
  VALUES (
    v_old,
    CASE WHEN p_http_status = 410 THEN NULL ELSE v_target END,
    p_entity_type,
    p_entity_id,
    p_http_status,
    p_reason,
    true,
    p_category_slug,
    p_subcategory_slug,
    p_seller_slug,
    p_entity_title,
    now()
  )
  ON CONFLICT (old_path) DO UPDATE SET
    target_path = CASE WHEN EXCLUDED.http_status = 410 THEN NULL ELSE EXCLUDED.target_path END,
    entity_type = EXCLUDED.entity_type,
    entity_id = EXCLUDED.entity_id,
    http_status = EXCLUDED.http_status,
    reason = EXCLUDED.reason,
    category_slug = COALESCE(EXCLUDED.category_slug, public.seo_url_redirects.category_slug),
    subcategory_slug = COALESCE(EXCLUDED.subcategory_slug, public.seo_url_redirects.subcategory_slug),
    seller_slug = COALESCE(EXCLUDED.seller_slug, public.seo_url_redirects.seller_slug),
    entity_title = COALESCE(EXCLUDED.entity_title, public.seo_url_redirects.entity_title),
    updated_at = now();

  -- Flatten any prior redirects that pointed at v_old so we never form chains
  IF p_http_status IN (301, 302) AND v_target IS NOT NULL THEN
    UPDATE public.seo_url_redirects
    SET target_path = v_target,
        updated_at = now()
    WHERE target_path = v_old
      AND old_path <> v_old
      AND old_path <> v_target
      AND http_status IN (301, 302);
  END IF;
END;
$function$;

-- Backfill storefront slug redirects into seo_url_redirects
INSERT INTO public.seo_url_redirects (
  old_path,
  target_path,
  entity_type,
  entity_id,
  http_status,
  reason,
  was_published,
  seller_slug,
  entity_title
)
SELECT
  '/s/' || lower(r.old_slug),
  '/s/' || lower(sf.slug),
  'showroom',
  r.seller_id,
  301,
  'storefront_slug_renamed',
  true,
  sf.slug,
  sf.display_name
FROM public.storefront_slug_redirects r
JOIN public.storefronts sf ON sf.seller_id = r.seller_id
WHERE lower(r.old_slug) <> lower(sf.slug)
ON CONFLICT (old_path) DO NOTHING;

-- Backfill previously published listings that are now archived/rejected
INSERT INTO public.seo_url_redirects (
  old_path,
  target_path,
  entity_type,
  entity_id,
  http_status,
  reason,
  was_published,
  category_slug,
  subcategory_slug,
  seller_slug,
  entity_title
)
SELECT
  '/p/' || lower(l.slug),
  NULL,
  'product',
  l.id,
  410,
  CASE WHEN l.status = 'rejected' THEN 'moderation_removed' ELSE 'permanently_archived' END,
  true,
  c.slug,
  sub.slug,
  sf.slug,
  l.title
FROM public.listings l
LEFT JOIN public.categories c ON c.id = l.category_id
LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
LEFT JOIN public.storefronts sf ON sf.seller_id = l.seller_id
WHERE l.status IN ('archived', 'rejected')
  AND l.published_at IS NOT NULL
  AND l.slug IS NOT NULL
  AND NOT EXISTS (
    SELECT 1 FROM public.listings active_l
    WHERE lower(active_l.slug) = lower(l.slug) AND active_l.status = 'published'
  )
ON CONFLICT (old_path) DO NOTHING;

-- Backfill previously published services that are now archived/rejected
INSERT INTO public.seo_url_redirects (
  old_path,
  target_path,
  entity_type,
  entity_id,
  http_status,
  reason,
  was_published,
  category_slug,
  subcategory_slug,
  seller_slug,
  entity_title
)
SELECT
  '/service/' || lower(sv.slug),
  NULL,
  'service',
  sv.id,
  410,
  CASE WHEN sv.status = 'rejected' THEN 'moderation_removed' ELSE 'permanently_archived' END,
  true,
  c.slug,
  sub.slug,
  sf.slug,
  sv.title
FROM public.services sv
LEFT JOIN public.categories c ON c.id = sv.category_id
LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
LEFT JOIN public.storefronts sf ON sf.seller_id = sv.seller_id
WHERE sv.status IN ('archived', 'rejected')
  AND sv.published_at IS NOT NULL
  AND sv.slug IS NOT NULL
  AND NOT EXISTS (
    SELECT 1 FROM public.services active_sv
    WHERE lower(active_sv.slug) = lower(sv.slug) AND active_sv.status = 'published'
  )
ON CONFLICT (old_path) DO NOTHING;

-- =====================================================================
-- 3. ENTITLEMENT RESOLUTION FIX (HONOR RETIRED PLANS + FREE FALLBACK)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.seller_entitlement(
  _seller uuid DEFAULT NULL::uuid,
  _key text DEFAULT NULL::text,
  _seller_id uuid DEFAULT NULL::uuid
)
RETURNS integer
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT CASE
    WHEN NOT EXISTS (
      SELECT 1 FROM public.sellers WHERE id = COALESCE(_seller, _seller_id) AND status = 'active'
    ) THEN 0
    ELSE coalesce(
      -- 1. Valid active subscription (retains purchased entitlement even when plans.is_active = false)
      (
        SELECT e.int_value
        FROM public.seller_subscriptions ss
        JOIN public.sellers s ON s.id = ss.seller_id
        JOIN public.plans p ON p.id = ss.plan_id AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE ss.seller_id = COALESCE(_seller, _seller_id)
          AND ss.status = 'active'
          AND ss.starts_at <= now()
          AND ss.expires_at > now()
        ORDER BY ss.starts_at DESC, ss.created_at DESC
        LIMIT 1
      ),
      -- 2. Seller direct plan when seller has never held a subscription row
      (
        SELECT e.int_value
        FROM public.sellers s
        JOIN public.plans p ON p.id = s.plan_id AND p.is_active = true AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE s.id = COALESCE(_seller, _seller_id)
          AND NOT EXISTS (SELECT 1 FROM public.seller_subscriptions ss WHERE ss.seller_id = s.id)
        LIMIT 1
      ),
      -- 3. Default active free plan fallback (Starter Merchant / Starter Artisan) on expiry/cancellation
      (
        SELECT e.int_value
        FROM public.sellers s
        JOIN public.plans p ON p.is_default = true AND p.is_active = true AND p.target_mode = s.mode
        JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = _key
        WHERE s.id = COALESCE(_seller, _seller_id)
        ORDER BY (p.country_code IS NOT DISTINCT FROM s.country_code) DESC, p.sort_order ASC
        LIMIT 1
      ),
      0
    )
  END;
$function$;

CREATE OR REPLACE FUNCTION public.active_seller_subscription_id(_seller uuid)
RETURNS uuid
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT ss.id
  FROM public.seller_subscriptions ss
  JOIN public.sellers s ON s.id = ss.seller_id
  JOIN public.plans p ON p.id = ss.plan_id AND p.target_mode = s.mode
  WHERE ss.seller_id = _seller
    AND ss.status = 'active'
    AND ss.starts_at <= now()
    AND ss.expires_at > now()
  ORDER BY ss.starts_at DESC, ss.created_at DESC
  LIMIT 1;
$function$;

-- =====================================================================
-- 4. ELIGIBILITY HELPERS, RLS ALIGNMENT, & QUOTA GUARDS
-- =====================================================================
CREATE OR REPLACE FUNCTION public.listing_is_public(_listing uuid)
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    WHERE l.id = _listing
      AND l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND s.status = 'active'
  );
$function$;

CREATE OR REPLACE FUNCTION public.is_showroom_discovery_eligible(p_seller_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_active boolean;
  v_has_quota boolean;
  v_has_inventory boolean;
BEGIN
  IF p_seller_id IS NULL THEN
    RETURN false;
  END IF;

  SELECT (status = 'active') INTO v_active
  FROM public.sellers
  WHERE id = p_seller_id;

  IF NOT coalesce(v_active, false) THEN
    RETURN false;
  END IF;

  v_has_quota := (
    coalesce(public.seller_entitlement(p_seller_id, 'max_active_listings'), 0) > 0 OR
    coalesce(public.seller_entitlement(p_seller_id, 'max_active_services'), 0) > 0
  );

  IF NOT v_has_quota THEN
    RETURN false;
  END IF;

  SELECT (
    EXISTS (
      SELECT 1 FROM public.listings l
      WHERE l.seller_id = p_seller_id
        AND l.status = 'published'
        AND l.quota_paused_at IS NULL
    )
    OR
    EXISTS (
      SELECT 1 FROM public.services sv
      WHERE sv.seller_id = p_seller_id
        AND sv.status = 'published'
        AND sv.quota_paused_at IS NULL
    )
  ) INTO v_has_inventory;

  RETURN coalesce(v_has_inventory, false);
EXCEPTION
  WHEN OTHERS THEN
    RETURN false;
END;
$function$;

-- Align public RLS so paused_quota items never appear in anonymous queries
DROP POLICY IF EXISTS "published or own listings" ON public.listings;
CREATE POLICY "published or own listings"
  ON public.listings
  FOR SELECT
  TO anon, authenticated
  USING (
    (status = 'published'::listing_status AND quota_paused_at IS NULL AND seller_is_public(seller_id))
    OR owns_seller(seller_id)
    OR is_admin()
  );

DROP POLICY IF EXISTS "published or own services" ON public.services;
CREATE POLICY "published or own services"
  ON public.services
  FOR SELECT
  TO anon, authenticated
  USING (
    (status = 'published'::listing_status AND quota_paused_at IS NULL AND seller_is_public(seller_id))
    OR owns_seller(seller_id)
    OR is_admin()
  );

DROP POLICY IF EXISTS "service media visible" ON public.service_media;
CREATE POLICY "service media visible"
  ON public.service_media
  FOR SELECT
  TO anon, authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.services sv
      WHERE sv.id = service_media.service_id
        AND (
          (sv.status = 'published'::listing_status AND sv.quota_paused_at IS NULL AND seller_is_public(sv.seller_id))
          OR owns_seller(sv.seller_id)
          OR is_admin()
        )
    )
  );

-- Update listings_guard to ignore quota_paused_at IS NOT NULL against active cap & support quota reconciliation
CREATE OR REPLACE FUNCTION public.listings_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  s public.sellers;
  admin boolean := public.is_admin() OR auth.uid() IS NULL;
  cat_niche uuid; cat_name text; sub_name text; niche_name text; store_name text; st_city text; st_state text;
  missing text; img_count int; attrs_txt text; pub_count int; quota int;
  becoming_published boolean;
  unpausing boolean;
  has_family_schema boolean := false;
BEGIN
  -- Fast-path for automated discovery refresh or quota reconciliation
  IF tg_op = 'UPDATE'
     AND (
       coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
       OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
     )
     AND new.status = old.status
     AND new.title = old.title
     AND new.seller_id = old.seller_id THEN
    RETURN new;
  END IF;

  SELECT * INTO s FROM public.sellers WHERE id = new.seller_id;
  IF s.id IS NULL THEN RAISE EXCEPTION 'INVALID_SELLER'; END IF;
  IF NOT admin AND s.owner_id <> auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN: not your listing'; END IF;
  IF tg_op = 'UPDATE' AND new.seller_id <> old.seller_id THEN RAISE EXCEPTION 'LOCKED: listing seller cannot change'; END IF;
  new.kind := s.mode;

  SELECT c.niche_id, c.name, n.name INTO cat_niche, cat_name, niche_name
  FROM public.categories c JOIN public.niches n ON n.id = c.niche_id
  WHERE c.id = new.category_id;
  IF cat_niche IS DISTINCT FROM s.niche_id THEN RAISE EXCEPTION 'CATEGORY_OUTSIDE_NICHE: category is not in your seller niche'; END IF;
  IF new.subcategory_id IS NOT NULL THEN
    SELECT name INTO sub_name FROM public.subcategories WHERE id = new.subcategory_id AND category_id = new.category_id;
    IF sub_name IS NULL THEN RAISE EXCEPTION 'SUBCATEGORY_MISMATCH: subcategory does not belong to category'; END IF;
  END IF;
  IF new.family_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.product_families WHERE id = new.family_id AND seller_id = new.seller_id) THEN
    RAISE EXCEPTION 'FAMILY_MISMATCH: family belongs to another seller';
  END IF;

  IF NOT admin THEN
    IF new.status = 'rejected' AND (tg_op = 'INSERT' OR old.status <> 'rejected') THEN RAISE EXCEPTION 'FORBIDDEN: only admins can reject'; END IF;
    IF tg_op = 'UPDATE' AND old.status = 'rejected' AND new.status = 'published' THEN RAISE EXCEPTION 'REJECTED: edit and resubmit as draft first'; END IF;
    IF tg_op = 'UPDATE' AND new.moderation_note IS DISTINCT FROM old.moderation_note THEN RAISE EXCEPTION 'FORBIDDEN: moderation note is admin-only'; END IF;
  END IF;

  IF tg_op = 'INSERT' AND (new.slug IS NULL OR new.slug = '') THEN
    new.slug := left(public.slugify(new.title), 80) || '-' || substr(replace(new.id::text,'-',''), 1, 6);
  END IF;

  SELECT display_name, city, state INTO store_name, st_city, st_state FROM public.storefronts WHERE seller_id = new.seller_id;
  new.city := coalesce(nullif(new.city,''), st_city);
  new.state := coalesce(nullif(new.state,''), st_state);

  becoming_published := new.status = 'published' AND (tg_op = 'INSERT' OR old.status <> 'published');
  unpausing := tg_op = 'UPDATE' AND new.status = 'published' AND old.quota_paused_at IS NOT NULL AND new.quota_paused_at IS NULL;

  IF new.status <> 'published' THEN
    new.quota_paused_at := NULL;
    new.quota_pause_reason := NULL;
  END IF;

  IF new.status = 'published' THEN
    IF tg_op = 'INSERT' THEN RAISE EXCEPTION 'PUBLISH_REQUIRES_DRAFT: save as draft and add media first'; END IF;
    IF s.status <> 'active' THEN RAISE EXCEPTION 'SELLER_SUSPENDED: seller is not active'; END IF;
    IF s.mode = 'product' AND new.price_ngn IS NULL THEN RAISE EXCEPTION 'MISSING_FIELDS: price'; END IF;
    IF (coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true')
       AND (becoming_published OR (auth.uid() IS NOT NULL AND (new.category_id IS DISTINCT FROM old.category_id OR new.subcategory_id IS DISTINCT FROM old.subcategory_id OR new.catalogue_family_id IS DISTINCT FROM old.catalogue_family_id))) THEN
      IF new.catalogue_family_id IS NOT NULL THEN
        SELECT EXISTS (
          SELECT 1 FROM public.attribute_definitions af
          WHERE af.family_id = new.catalogue_family_id AND af.is_active
        ) INTO has_family_schema;
      END IF;

      SELECT string_agg(a.key, ',' ORDER BY a.sort_order) INTO missing
        FROM public.attribute_definitions a
        WHERE a.is_required AND a.is_active
          AND (
            CASE
              WHEN has_family_schema THEN a.family_id = new.catalogue_family_id
              ELSE a.family_id IS NULL
                   AND a.category_id = new.category_id
                   AND (a.subcategory_id IS NULL OR a.subcategory_id = new.subcategory_id)
            END
          )
          AND NOT EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.listing_id = new.id AND v.attribute_id = a.id);
      IF missing IS NOT NULL THEN RAISE EXCEPTION 'MISSING_ATTRIBUTES: %', missing; END IF;
      IF NOT EXISTS (SELECT 1 FROM public.listing_media lm JOIN public.media_assets m ON m.id = lm.media_id WHERE lm.listing_id = new.id AND lm.role = 'primary' AND m.kind = 'image') THEN
        RAISE EXCEPTION 'MISSING_PRIMARY_IMAGE: a primary image is required';
      END IF;
    END IF;

    IF becoming_published OR unpausing THEN
      SELECT count(*) INTO pub_count
      FROM public.listings
      WHERE seller_id = new.seller_id
        AND status = 'published'
        AND quota_paused_at IS NULL
        AND id <> new.id;
      quota := public.seller_entitlement(new.seller_id, 'max_active_listings');
      IF pub_count >= quota THEN RAISE EXCEPTION 'PLAN_LIMIT: your plan allows % active listings', quota; END IF;
      new.quota_paused_at := NULL;
      new.quota_pause_reason := NULL;
      new.published_at := coalesce(new.published_at, now());
      new.last_discovery_refresh_at := coalesce(new.last_discovery_refresh_at, new.published_at, now());
    END IF;
  END IF;

  IF new.last_discovery_refresh_at IS NULL THEN
    new.last_discovery_refresh_at := coalesce(new.published_at, new.created_at, now());
  END IF;

  SELECT string_agg(coalesce(v.value_text, v.value_number::text || coalesce(' ' || a.unit, ''), CASE WHEN v.value_bool THEN a.label END), ' ')
    INTO attrs_txt FROM public.listing_attribute_values v JOIN public.attribute_definitions a ON a.id = v.attribute_id WHERE v.listing_id = new.id;
  SELECT count(*) INTO img_count FROM public.listing_media WHERE listing_id = new.id;

  new.quality_score := least(10, (CASE WHEN char_length(new.description) >= 80 THEN 3 ELSE 0 END) + least(img_count, 4) + (CASE WHEN attrs_txt IS NOT NULL THEN 3 ELSE 0 END));
  new.search_text := lower(concat_ws(' ', new.title, cat_name, sub_name, niche_name, store_name, new.city, new.state, attrs_txt));
  new.search_tsv :=
      setweight(to_tsvector('english', coalesce(new.title,'')), 'A')
   || setweight(to_tsvector('english', concat_ws(' ', cat_name, sub_name, niche_name)), 'B')
   || setweight(to_tsvector('simple', coalesce(store_name,'')), 'B')
   || setweight(to_tsvector('english', concat_ws(' ', attrs_txt, new.city, new.state)), 'C')
   || setweight(to_tsvector('english', coalesce(new.description,'')), 'D');
  new.updated_at := now();

  IF tg_op = 'UPDATE' AND new.status <> old.status AND auth.uid() IS NOT NULL AND s.owner_id <> auth.uid() THEN
    PERFORM public.write_audit('listing.status', 'listing', new.id, jsonb_build_object('from', old.status, 'to', new.status, 'note', new.moderation_note));
  END IF;
  RETURN new;
END;
$function$;

CREATE OR REPLACE FUNCTION public.service_quota_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  n int;
  lim int;
  becoming_published boolean;
  unpausing boolean;
BEGIN
  IF tg_op = 'UPDATE'
     AND coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
     AND NEW.status = OLD.status
     AND NEW.seller_id = OLD.seller_id THEN
    RETURN NEW;
  END IF;

  IF NEW.status <> 'published' THEN
    NEW.quota_paused_at := NULL;
    NEW.quota_pause_reason := NULL;
    RETURN NEW;
  END IF;

  becoming_published := (TG_OP = 'INSERT' OR OLD.status <> 'published');
  unpausing := (TG_OP = 'UPDATE' AND OLD.quota_paused_at IS NOT NULL AND NEW.quota_paused_at IS NULL);

  IF becoming_published OR unpausing THEN
    PERFORM 1 FROM public.sellers WHERE id = NEW.seller_id FOR UPDATE;
    SELECT count(*) INTO n
    FROM public.services
    WHERE seller_id = NEW.seller_id
      AND status = 'published'
      AND quota_paused_at IS NULL
      AND id <> NEW.id;
    lim := public.seller_entitlement(NEW.seller_id, 'max_active_services');
    IF n >= lim THEN
      RAISE EXCEPTION 'PLAN_LIMIT: your plan allows % active services', lim;
    END IF;
    NEW.quota_paused_at := NULL;
    NEW.quota_pause_reason := NULL;
  END IF;
  RETURN NEW;
END;
$function$;

-- =====================================================================
-- 5. DETERMINISTIC SELLER QUOTA RECONCILIATION & SUBSCRIPTION TRIGGERS
-- =====================================================================
CREATE OR REPLACE FUNCTION public.reconcile_seller_quota_states(p_seller_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller public.sellers%ROWTYPE;
  v_prod_quota integer := 0;
  v_svc_quota integer := 0;
  v_listings_paused integer := 0;
  v_listings_restored integer := 0;
  v_services_paused integer := 0;
  v_services_restored integer := 0;
  v_pause_reason text;
BEGIN
  IF p_seller_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'missing_seller_id');
  END IF;

  SELECT * INTO v_seller
  FROM public.sellers
  WHERE id = p_seller_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'seller_not_found');
  END IF;

  v_prod_quota := greatest(0, coalesce(public.seller_entitlement(p_seller_id, 'max_active_listings'), 0));
  v_svc_quota := greatest(0, coalesce(public.seller_entitlement(p_seller_id, 'max_active_services'), 0));
  v_pause_reason := CASE WHEN v_seller.status <> 'active' THEN 'seller_inactive' ELSE 'plan_quota_exceeded' END;

  PERFORM set_config('app.in_quota_reconciliation', 'true', true);

  -- Reconcile listings deterministically (newest N published stay active)
  WITH ranked AS (
    SELECT
      l.id,
      l.quota_paused_at,
      row_number() OVER (
        ORDER BY coalesce(l.published_at, l.created_at) DESC, l.created_at DESC, l.id ASC
      ) AS rn
    FROM public.listings l
    WHERE l.seller_id = p_seller_id
      AND l.status = 'published'
  ),
  to_pause AS (
    UPDATE public.listings l
    SET quota_paused_at = now(),
        quota_pause_reason = v_pause_reason
    FROM ranked r
    WHERE l.id = r.id
      AND (v_seller.status <> 'active' OR v_prod_quota <= 0 OR r.rn > v_prod_quota)
      AND l.quota_paused_at IS NULL
    RETURNING l.id
  ),
  to_restore AS (
    UPDATE public.listings l
    SET quota_paused_at = NULL,
        quota_pause_reason = NULL
    FROM ranked r
    WHERE l.id = r.id
      AND v_seller.status = 'active'
      AND v_prod_quota > 0
      AND r.rn <= v_prod_quota
      AND l.quota_paused_at IS NOT NULL
    RETURNING l.id
  )
  SELECT
    (SELECT count(*) FROM to_pause),
    (SELECT count(*) FROM to_restore)
  INTO v_listings_paused, v_listings_restored;

  -- Reconcile services deterministically (newest N published stay active)
  WITH ranked_s AS (
    SELECT
      sv.id,
      sv.quota_paused_at,
      row_number() OVER (
        ORDER BY coalesce(sv.published_at, sv.created_at) DESC, sv.created_at DESC, sv.id ASC
      ) AS rn
    FROM public.services sv
    WHERE sv.seller_id = p_seller_id
      AND sv.status = 'published'
  ),
  to_pause_s AS (
    UPDATE public.services sv
    SET quota_paused_at = now(),
        quota_pause_reason = v_pause_reason
    FROM ranked_s r
    WHERE sv.id = r.id
      AND (v_seller.status <> 'active' OR v_svc_quota <= 0 OR r.rn > v_svc_quota)
      AND sv.quota_paused_at IS NULL
    RETURNING sv.id
  ),
  to_restore_s AS (
    UPDATE public.services sv
    SET quota_paused_at = NULL,
        quota_pause_reason = NULL
    FROM ranked_s r
    WHERE sv.id = r.id
      AND v_seller.status = 'active'
      AND v_svc_quota > 0
      AND r.rn <= v_svc_quota
      AND sv.quota_paused_at IS NOT NULL
    RETURNING sv.id
  )
  SELECT
    (SELECT count(*) FROM to_pause_s),
    (SELECT count(*) FROM to_restore_s)
  INTO v_services_paused, v_services_restored;

  IF (v_listings_paused + v_listings_restored + v_services_paused + v_services_restored) > 0 THEN
    BEGIN
      PERFORM public.refresh_geo_seo_landing_stats();
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING '[reconcile_seller_quota_states] geo_seo refresh skipped: %', SQLERRM;
    END;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'seller_id', p_seller_id,
    'product_quota', v_prod_quota,
    'service_quota', v_svc_quota,
    'listings_paused', v_listings_paused,
    'listings_restored', v_listings_restored,
    'services_paused', v_services_paused,
    'services_restored', v_services_restored
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.expire_due_seller_subscriptions()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_count integer := 0;
  v_seller_ids uuid[];
  v_sid uuid;
  v_default_plan uuid;
  v_mode public.seller_mode;
BEGIN
  PERFORM set_config('app.subscription_activation', 'true', true);

  WITH updated AS (
    UPDATE public.seller_subscriptions
    SET status = CASE
          WHEN cancel_at_period_end THEN 'cancelled'::public.subscription_status
          ELSE 'expired'::public.subscription_status
        END,
        ended_at = now(),
        cancelled_at = CASE WHEN cancel_at_period_end THEN coalesce(cancelled_at, now()) ELSE cancelled_at END,
        change_reason = CASE
          WHEN cancel_at_period_end THEN 'Cancelled automatically at end of paid billing period'
          ELSE 'Subscription term expired automatically'
        END
    WHERE status = 'active'
      AND expires_at <= now()
    RETURNING seller_id
  )
  SELECT array_agg(DISTINCT seller_id), count(*) INTO v_seller_ids, v_count FROM updated;

  IF v_seller_ids IS NOT NULL THEN
    FOREACH v_sid IN ARRAY v_seller_ids LOOP
      IF NOT EXISTS (
        SELECT 1 FROM public.seller_subscriptions ss
        WHERE ss.seller_id = v_sid AND ss.status = 'active' AND ss.expires_at > now()
      ) THEN
        SELECT mode INTO v_mode FROM public.sellers WHERE id = v_sid;
        SELECT id INTO v_default_plan FROM public.plans WHERE is_default = true AND is_active = true AND target_mode = v_mode LIMIT 1;
        IF v_default_plan IS NOT NULL THEN
          UPDATE public.sellers SET plan_id = v_default_plan WHERE id = v_sid;
        END IF;
      END IF;
      PERFORM public.recalculate_seller_refresh_schedules(v_sid);
      PERFORM public.reconcile_seller_quota_states(v_sid);
    END LOOP;
  END IF;

  RETURN coalesce(v_count, 0);
END;
$function$;

CREATE OR REPLACE FUNCTION public.on_subscription_or_seller_seo_quota_sync()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller_id uuid;
BEGIN
  IF TG_TABLE_NAME = 'sellers' THEN
    v_seller_id := NEW.id;
  ELSIF TG_TABLE_NAME = 'seller_subscriptions' THEN
    v_seller_id := NEW.seller_id;
  END IF;

  IF v_seller_id IS NOT NULL THEN
    PERFORM public.reconcile_seller_quota_states(v_seller_id);
  END IF;
  RETURN NULL;
END;
$function$;

DROP TRIGGER IF EXISTS zz_subscription_seo_quota_sync ON public.seller_subscriptions;
CREATE TRIGGER zz_subscription_seo_quota_sync
  AFTER INSERT OR UPDATE OF status, plan_id, starts_at, expires_at
  ON public.seller_subscriptions
  FOR EACH ROW
  EXECUTE FUNCTION public.on_subscription_or_seller_seo_quota_sync();

DROP TRIGGER IF EXISTS zz_seller_seo_quota_sync ON public.sellers;
CREATE TRIGGER zz_seller_seo_quota_sync
  AFTER UPDATE OF status, plan_id
  ON public.sellers
  FOR EACH ROW
  EXECUTE FUNCTION public.on_subscription_or_seller_seo_quota_sync();

-- =====================================================================
-- 6. LIFECYCLE REDIRECT & DISCOVERY OUTBOX TRIGGERS
-- =====================================================================
CREATE OR REPLACE FUNCTION public.trg_seo_listings_lifecycle_redirect()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cat_slug text;
  v_sub_slug text;
  v_store_slug text;
BEGIN
  IF tg_op = 'DELETE' THEN
    IF (OLD.status = 'published' OR OLD.published_at IS NOT NULL) AND OLD.slug IS NOT NULL AND btrim(OLD.slug) <> '' THEN
      SELECT slug INTO v_cat_slug FROM public.categories WHERE id = OLD.category_id;
      SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = OLD.subcategory_id;
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = OLD.seller_id;
      PERFORM public._record_seo_url_redirect(
        '/p/' || OLD.slug,
        NULL,
        'product',
        OLD.id,
        410,
        'permanently_deleted',
        OLD.title,
        v_cat_slug,
        v_sub_slug,
        v_store_slug
      );
    END IF;
    RETURN OLD;
  END IF;

  IF tg_op = 'UPDATE' THEN
    SELECT slug INTO v_cat_slug FROM public.categories WHERE id = coalesce(NEW.category_id, OLD.category_id);
    SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = coalesce(NEW.subcategory_id, OLD.subcategory_id);
    SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = NEW.seller_id;

    -- Slug rename of published/previously-published product -> 301 redirect
    IF OLD.slug IS DISTINCT FROM NEW.slug AND (OLD.status = 'published' OR OLD.published_at IS NOT NULL) AND OLD.slug IS NOT NULL AND NEW.slug IS NOT NULL THEN
      PERFORM public._record_seo_url_redirect(
        '/p/' || OLD.slug,
        '/p/' || NEW.slug,
        'product',
        NEW.id,
        301,
        'slug_renamed',
        NEW.title,
        v_cat_slug,
        v_sub_slug,
        v_store_slug
      );
    END IF;

    -- Previously published moved to archived or rejected -> 410 Gone
    IF (OLD.status = 'published' OR OLD.published_at IS NOT NULL) AND NEW.status IN ('archived', 'rejected') AND OLD.status <> NEW.status AND NEW.slug IS NOT NULL THEN
      PERFORM public._record_seo_url_redirect(
        '/p/' || NEW.slug,
        NULL,
        'product',
        NEW.id,
        410,
        CASE WHEN NEW.status = 'rejected' THEN 'moderation_removed' ELSE 'permanently_archived' END,
        NEW.title,
        v_cat_slug,
        v_sub_slug,
        v_store_slug
      );
    END IF;
  END IF;

  -- Active published product clears any obsolete redirect on its current canonical path
  IF NEW.status = 'published' AND NEW.quota_paused_at IS NULL AND NEW.slug IS NOT NULL THEN
    DELETE FROM public.seo_url_redirects WHERE old_path = public._normalize_seo_path('/p/' || NEW.slug);
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_seo_listings_lifecycle_redirect ON public.listings;
CREATE TRIGGER trg_seo_listings_lifecycle_redirect
  AFTER INSERT OR UPDATE OR DELETE
  ON public.listings
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_seo_listings_lifecycle_redirect();

CREATE OR REPLACE FUNCTION public.trg_seo_services_lifecycle_redirect()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cat_slug text;
  v_sub_slug text;
  v_store_slug text;
BEGIN
  IF tg_op = 'DELETE' THEN
    IF (OLD.status = 'published' OR OLD.published_at IS NOT NULL) AND OLD.slug IS NOT NULL AND btrim(OLD.slug) <> '' THEN
      SELECT slug INTO v_cat_slug FROM public.categories WHERE id = OLD.category_id;
      SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = OLD.subcategory_id;
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = OLD.seller_id;
      PERFORM public._record_seo_url_redirect(
        '/service/' || OLD.slug,
        NULL,
        'service',
        OLD.id,
        410,
        'permanently_deleted',
        OLD.title,
        v_cat_slug,
        v_sub_slug,
        v_store_slug
      );
    END IF;
    RETURN OLD;
  END IF;

  IF tg_op = 'UPDATE' THEN
    SELECT slug INTO v_cat_slug FROM public.categories WHERE id = coalesce(NEW.category_id, OLD.category_id);
    SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = coalesce(NEW.subcategory_id, OLD.subcategory_id);
    SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = NEW.seller_id;

    IF OLD.slug IS DISTINCT FROM NEW.slug AND (OLD.status = 'published' OR OLD.published_at IS NOT NULL) AND OLD.slug IS NOT NULL AND NEW.slug IS NOT NULL THEN
      PERFORM public._record_seo_url_redirect(
        '/service/' || OLD.slug,
        '/service/' || NEW.slug,
        'service',
        NEW.id,
        301,
        'slug_renamed',
        NEW.title,
        v_cat_slug,
        v_sub_slug,
        v_store_slug
      );
    END IF;

    IF (OLD.status = 'published' OR OLD.published_at IS NOT NULL) AND NEW.status IN ('archived', 'rejected') AND OLD.status <> NEW.status AND NEW.slug IS NOT NULL THEN
      PERFORM public._record_seo_url_redirect(
        '/service/' || NEW.slug,
        NULL,
        'service',
        NEW.id,
        410,
        CASE WHEN NEW.status = 'rejected' THEN 'moderation_removed' ELSE 'permanently_archived' END,
        NEW.title,
        v_cat_slug,
        v_sub_slug,
        v_store_slug
      );
    END IF;
  END IF;

  IF NEW.status = 'published' AND NEW.quota_paused_at IS NULL AND NEW.slug IS NOT NULL THEN
    DELETE FROM public.seo_url_redirects WHERE old_path = public._normalize_seo_path('/service/' || NEW.slug);
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_seo_services_lifecycle_redirect ON public.services;
CREATE TRIGGER trg_seo_services_lifecycle_redirect
  AFTER INSERT OR UPDATE OR DELETE
  ON public.services
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_seo_services_lifecycle_redirect();

CREATE OR REPLACE FUNCTION public.trg_seo_storefronts_lifecycle_redirect()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF tg_op = 'DELETE' THEN
    IF OLD.slug IS NOT NULL AND btrim(OLD.slug) <> '' THEN
      PERFORM public._record_seo_url_redirect(
        '/s/' || OLD.slug,
        NULL,
        'showroom',
        OLD.seller_id,
        410,
        'showroom_deleted',
        OLD.display_name,
        NULL,
        NULL,
        OLD.slug
      );
    END IF;
    RETURN OLD;
  END IF;

  IF tg_op = 'UPDATE' AND OLD.slug IS DISTINCT FROM NEW.slug AND OLD.slug IS NOT NULL AND NEW.slug IS NOT NULL THEN
    PERFORM public._record_seo_url_redirect(
      '/s/' || OLD.slug,
      '/s/' || NEW.slug,
      'showroom',
      NEW.seller_id,
      301,
      'storefront_slug_renamed',
      NEW.display_name,
      NULL,
      NULL,
      NEW.slug
    );
  END IF;

  IF NEW.slug IS NOT NULL THEN
    DELETE FROM public.seo_url_redirects WHERE old_path = public._normalize_seo_path('/s/' || NEW.slug);
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_seo_storefronts_lifecycle_redirect ON public.storefronts;
CREATE TRIGGER trg_seo_storefronts_lifecycle_redirect
  AFTER INSERT OR UPDATE OR DELETE
  ON public.storefronts
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_seo_storefronts_lifecycle_redirect();

-- Outbox triggers must track quota_paused_at changes and refresh impacted category/location URLs
CREATE OR REPLACE FUNCTION public.trg_seo_discovery_listings()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cat_slug text;
  v_sub_slug text;
  v_store_slug text;
  v_was_public boolean := false;
  v_is_public boolean := false;
BEGIN
  IF tg_op = 'DELETE' THEN
    IF old.status = 'published' AND old.slug IS NOT NULL AND btrim(old.slug) <> '' THEN
      PERFORM public.enqueue_seo_discovery_url('/p/' || old.slug, 'product', old.id, 'deleted');
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = old.seller_id;
      IF v_store_slug IS NOT NULL AND NOT public.is_showroom_discovery_eligible(old.seller_id) THEN
        PERFORM public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', old.seller_id, 'unpublished');
      END IF;
      SELECT slug INTO v_cat_slug FROM public.categories WHERE id = old.category_id;
      IF v_cat_slug IS NOT NULL THEN
        PERFORM public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', old.category_id, 'updated');
      END IF;
    END IF;
    RETURN old;
  END IF;

  v_was_public := (
    tg_op = 'UPDATE'
    AND old.status = 'published'
    AND old.quota_paused_at IS NULL
  );
  v_is_public := (
    new.status = 'published'
    AND new.quota_paused_at IS NULL
    AND public.is_seller_discovery_eligible(new.seller_id, 'max_active_listings')
  );

  IF tg_op = 'INSERT' THEN
    IF v_is_public AND new.slug IS NOT NULL AND btrim(new.slug) <> '' THEN
      PERFORM public.enqueue_seo_discovery_url('/p/' || new.slug, 'product', new.id, 'published');
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = new.seller_id;
      IF v_store_slug IS NOT NULL AND public.is_showroom_discovery_eligible(new.seller_id) THEN
        PERFORM public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'published');
      END IF;
      IF new.category_id IS NOT NULL THEN
        SELECT slug INTO v_cat_slug FROM public.categories WHERE id = new.category_id;
        IF v_cat_slug IS NOT NULL THEN
          PERFORM public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', new.category_id, 'updated');
          IF new.subcategory_id IS NOT NULL THEN
            SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = new.subcategory_id;
            IF v_sub_slug IS NOT NULL THEN
              PERFORM public.enqueue_seo_discovery_url('/c/' || v_cat_slug || '/' || v_sub_slug, 'subcategory', new.subcategory_id, 'updated');
            END IF;
          END IF;
        END IF;
      END IF;
    END IF;
    RETURN new;
  END IF;

  IF tg_op = 'UPDATE' THEN
    IF NOT v_was_public AND v_is_public AND new.slug IS NOT NULL THEN
      PERFORM public.enqueue_seo_discovery_url('/p/' || new.slug, 'product', new.id, 'published');
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = new.seller_id;
      IF v_store_slug IS NOT NULL AND public.is_showroom_discovery_eligible(new.seller_id) THEN
        PERFORM public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'published');
      END IF;
      IF new.category_id IS NOT NULL THEN
        SELECT slug INTO v_cat_slug FROM public.categories WHERE id = new.category_id;
        IF v_cat_slug IS NOT NULL THEN
          PERFORM public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', new.category_id, 'updated');
        END IF;
      END IF;
    ELSIF v_was_public AND NOT v_is_public AND old.slug IS NOT NULL THEN
      PERFORM public.enqueue_seo_discovery_url('/p/' || old.slug, 'product', new.id, 'unpublished');
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = old.seller_id;
      IF v_store_slug IS NOT NULL AND NOT public.is_showroom_discovery_eligible(old.seller_id) THEN
        PERFORM public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', old.seller_id, 'unpublished');
      END IF;
    ELSIF v_is_public AND (
      old.slug IS DISTINCT FROM new.slug OR
      old.title IS DISTINCT FROM new.title OR
      old.description IS DISTINCT FROM new.description OR
      old.amount IS DISTINCT FROM new.amount OR
      old.currency_code IS DISTINCT FROM new.currency_code OR
      old.category_id IS DISTINCT FROM new.category_id OR
      old.subcategory_id IS DISTINCT FROM new.subcategory_id
    ) THEN
      IF old.slug IS DISTINCT FROM new.slug AND old.slug IS NOT NULL THEN
        PERFORM public.enqueue_seo_discovery_url('/p/' || old.slug, 'product', new.id, 'unpublished');
      END IF;
      IF new.slug IS NOT NULL THEN
        PERFORM public.enqueue_seo_discovery_url('/p/' || new.slug, 'product', new.id, 'updated');
      END IF;
      IF old.category_id IS DISTINCT FROM new.category_id THEN
        SELECT slug INTO v_cat_slug FROM public.categories WHERE id = old.category_id;
        IF v_cat_slug IS NOT NULL THEN
          PERFORM public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', old.category_id, 'updated');
        END IF;
        SELECT slug INTO v_cat_slug FROM public.categories WHERE id = new.category_id;
        IF v_cat_slug IS NOT NULL THEN
          PERFORM public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', new.category_id, 'updated');
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN new;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_seo_discovery_services()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cat_slug text;
  v_sub_slug text;
  v_store_slug text;
  v_was_public boolean := false;
  v_is_public boolean := false;
BEGIN
  IF tg_op = 'DELETE' THEN
    IF old.status = 'published' AND old.slug IS NOT NULL AND btrim(old.slug) <> '' THEN
      PERFORM public.enqueue_seo_discovery_url('/service/' || old.slug, 'service', old.id, 'deleted');
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = old.seller_id;
      IF v_store_slug IS NOT NULL AND NOT public.is_showroom_discovery_eligible(old.seller_id) THEN
        PERFORM public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', old.seller_id, 'unpublished');
      END IF;
    END IF;
    RETURN old;
  END IF;

  v_was_public := (
    tg_op = 'UPDATE'
    AND old.status = 'published'
    AND old.quota_paused_at IS NULL
  );
  v_is_public := (
    new.status = 'published'
    AND new.quota_paused_at IS NULL
    AND public.is_seller_discovery_eligible(new.seller_id, 'max_active_services')
  );

  IF tg_op = 'INSERT' THEN
    IF v_is_public AND new.slug IS NOT NULL AND btrim(new.slug) <> '' THEN
      PERFORM public.enqueue_seo_discovery_url('/service/' || new.slug, 'service', new.id, 'published');
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = new.seller_id;
      IF v_store_slug IS NOT NULL AND public.is_showroom_discovery_eligible(new.seller_id) THEN
        PERFORM public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'published');
      END IF;
      IF new.category_id IS NOT NULL THEN
        SELECT slug INTO v_cat_slug FROM public.categories WHERE id = new.category_id;
        IF v_cat_slug IS NOT NULL THEN
          PERFORM public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', new.category_id, 'updated');
          IF new.subcategory_id IS NOT NULL THEN
            SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = new.subcategory_id;
            IF v_sub_slug IS NOT NULL THEN
              PERFORM public.enqueue_seo_discovery_url('/c/' || v_cat_slug || '/' || v_sub_slug, 'subcategory', new.subcategory_id, 'updated');
            END IF;
          END IF;
        END IF;
      END IF;
    END IF;
    RETURN new;
  END IF;

  IF tg_op = 'UPDATE' THEN
    IF NOT v_was_public AND v_is_public AND new.slug IS NOT NULL THEN
      PERFORM public.enqueue_seo_discovery_url('/service/' || new.slug, 'service', new.id, 'published');
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = new.seller_id;
      IF v_store_slug IS NOT NULL AND public.is_showroom_discovery_eligible(new.seller_id) THEN
        PERFORM public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'published');
      END IF;
    ELSIF v_was_public AND NOT v_is_public AND old.slug IS NOT NULL THEN
      PERFORM public.enqueue_seo_discovery_url('/service/' || old.slug, 'service', new.id, 'unpublished');
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = old.seller_id;
      IF v_store_slug IS NOT NULL AND NOT public.is_showroom_discovery_eligible(old.seller_id) THEN
        PERFORM public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', old.seller_id, 'unpublished');
      END IF;
    ELSIF v_is_public AND (
      old.slug IS DISTINCT FROM new.slug OR
      old.title IS DISTINCT FROM new.title OR
      old.description IS DISTINCT FROM new.description OR
      old.amount IS DISTINCT FROM new.amount OR
      old.currency_code IS DISTINCT FROM new.currency_code OR
      old.category_id IS DISTINCT FROM new.category_id OR
      old.subcategory_id IS DISTINCT FROM new.subcategory_id
    ) THEN
      IF old.slug IS DISTINCT FROM new.slug AND old.slug IS NOT NULL THEN
        PERFORM public.enqueue_seo_discovery_url('/service/' || old.slug, 'service', new.id, 'unpublished');
      END IF;
      IF new.slug IS NOT NULL THEN
        PERFORM public.enqueue_seo_discovery_url('/service/' || new.slug, 'service', new.id, 'updated');
      END IF;
    END IF;
  END IF;

  RETURN new;
END;
$function$;

DROP TRIGGER IF EXISTS trg_listings_refresh_geo_seo_stats ON public.listings;
CREATE TRIGGER trg_listings_refresh_geo_seo_stats
  AFTER INSERT OR DELETE OR UPDATE OF status, quota_paused_at, category_id, subcategory_id, location_city_id, location_region_id, location_country, amount, currency_code
  ON public.listings
  FOR EACH STATEMENT
  EXECUTE FUNCTION public.trg_refresh_geo_seo_landing_stats();

CREATE OR REPLACE FUNCTION public.claim_seo_discovery_queue(
  p_batch_size integer DEFAULT 200,
  p_lock_seconds integer DEFAULT 300
)
RETURNS TABLE(id uuid, canonical_url text, entity_type text, entity_id uuid, event_type text, attempts integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_candidate_id uuid;
  v_entity_type text;
  v_entity_id uuid;
  v_event_type text;
  v_canonical_url text;
  v_is_eligible boolean;
  v_skip_reason text;
BEGIN
  IF NOT (public.is_admin() OR auth.role() = 'service_role') THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  FOR v_candidate_id, v_canonical_url, v_entity_type, v_entity_id, v_event_type IN
    SELECT o.id, o.canonical_url, o.entity_type, o.entity_id, o.event_type
    FROM public.seo_discovery_outbox o
    WHERE (
      (o.status IN ('pending', 'failed') AND o.next_attempt_at <= now())
      OR
      (o.status = 'processing' AND o.next_attempt_at <= now())
    )
      AND o.attempts < 6
    ORDER BY o.next_attempt_at ASC, o.created_at ASC
    LIMIT least(greatest(coalesce(p_batch_size, 200), 1), 1000)
    FOR UPDATE SKIP LOCKED
  LOOP
    v_is_eligible := true;
    v_skip_reason := null;

    IF v_event_type IN ('published', 'updated', 'visibility_changed') THEN
      IF v_entity_type = 'product' AND v_entity_id IS NOT NULL THEN
        SELECT (
          l.status = 'published' AND
          l.quota_paused_at IS NULL AND
          l.slug IS NOT NULL AND
          public.is_seller_discovery_eligible(l.seller_id, 'max_active_listings')
        )
        INTO v_is_eligible
        FROM public.listings l
        WHERE l.id = v_entity_id;

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Product is not active/published or seller quota exceeded';
        END IF;

      ELSIF v_entity_type = 'service' AND v_entity_id IS NOT NULL THEN
        SELECT (
          s.status = 'published' AND
          s.quota_paused_at IS NULL AND
          s.slug IS NOT NULL AND
          public.is_seller_discovery_eligible(s.seller_id, 'max_active_services')
        )
        INTO v_is_eligible
        FROM public.services s
        WHERE s.id = v_entity_id;

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Service is not active/published or seller quota exceeded';
        END IF;

      ELSIF v_entity_type = 'showroom' AND v_entity_id IS NOT NULL THEN
        v_is_eligible := public.is_showroom_discovery_eligible(v_entity_id);
        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Showroom no longer satisfies active inventory or seller entitlement criteria';
        END IF;

      ELSIF v_entity_type = 'category' AND v_entity_id IS NOT NULL THEN
        SELECT (
          c.is_active AND (
            EXISTS (SELECT 1 FROM public.listings l JOIN public.sellers sel ON sel.id = l.seller_id WHERE l.category_id = c.id AND l.status = 'published' AND l.quota_paused_at IS NULL AND sel.status = 'active')
            OR EXISTS (SELECT 1 FROM public.services sv JOIN public.sellers sel ON sel.id = sv.seller_id WHERE sv.category_id = c.id AND sv.status = 'published' AND sv.quota_paused_at IS NULL AND sel.status = 'active')
          )
        ) INTO v_is_eligible
        FROM public.categories c
        WHERE c.id = v_entity_id;

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Category is inactive or has zero active eligible inventory';
        END IF;

      ELSIF v_entity_type = 'subcategory' AND v_entity_id IS NOT NULL THEN
        SELECT (
          sub.is_active AND c.is_active AND (
            EXISTS (SELECT 1 FROM public.listings l JOIN public.sellers sel ON sel.id = l.seller_id WHERE l.subcategory_id = sub.id AND l.status = 'published' AND l.quota_paused_at IS NULL AND sel.status = 'active')
            OR EXISTS (SELECT 1 FROM public.services sv JOIN public.sellers sel ON sel.id = sv.seller_id WHERE sv.subcategory_id = sub.id AND sv.status = 'published' AND sv.quota_paused_at IS NULL AND sel.status = 'active')
          )
        ) INTO v_is_eligible
        FROM public.subcategories sub
        JOIN public.categories c ON c.id = sub.category_id
        WHERE sub.id = v_entity_id;

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Subcategory is inactive or has zero active eligible inventory';
        END IF;
      END IF;
    END IF;

    IF NOT coalesce(v_is_eligible, true) THEN
      UPDATE public.seo_discovery_outbox
      SET status = 'skipped',
          last_error = v_skip_reason,
          updated_at = now()
      WHERE id = v_candidate_id;
    END IF;
  END LOOP;

  RETURN QUERY
  WITH claimed AS (
    SELECT o.id
    FROM public.seo_discovery_outbox o
    WHERE (
      (o.status IN ('pending', 'failed') AND o.next_attempt_at <= now())
      OR
      (o.status = 'processing' AND o.next_attempt_at <= now())
    )
      AND o.attempts < 6
    ORDER BY o.next_attempt_at ASC, o.created_at ASC
    LIMIT least(greatest(coalesce(p_batch_size, 200), 1), 1000)
    FOR UPDATE SKIP LOCKED
  )
  UPDATE public.seo_discovery_outbox u
  SET status = 'processing',
      next_attempt_at = now() + (least(greatest(coalesce(p_lock_seconds, 300), 60), 3600) || ' seconds')::interval,
      updated_at = now()
  FROM claimed
  WHERE u.id = claimed.id
  RETURNING u.id, u.canonical_url, u.entity_type, u.entity_id, u.event_type, u.attempts;
END;
$function$;

-- =====================================================================
-- 7. CENTRAL LIFECYCLE RESOLVER & PUBLIC URL RESOLVER RPCS
-- =====================================================================
CREATE OR REPLACE FUNCTION public.resolve_entity_seo_state(
  p_entity_type text,
  p_entity_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_type text := lower(coalesce(p_entity_type, ''));
  v_rec RECORD;
  v_entitlement integer := 0;
  v_sub_active boolean := false;
  v_inv_count integer := 0;
  v_canon text;
BEGIN
  IF p_entity_id IS NULL THEN
    RETURN jsonb_build_object('found', false, 'http_status', 404, 'indexable', false, 'robots', 'noindex, nofollow');
  END IF;

  IF v_type = 'product' THEN
    SELECT
      l.id, l.slug, l.title, l.status::text AS item_status, l.quota_paused_at, l.quota_pause_reason, l.published_at,
      s.id AS seller_id, s.status::text AS seller_status, s.mode::text AS seller_mode,
      sf.slug AS seller_slug, sf.display_name AS seller_name,
      c.slug AS category_slug, c.name AS category_name,
      sub.slug AS subcategory_slug, sub.name AS subcategory_name
    INTO v_rec
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
    WHERE l.id = p_entity_id;

    IF NOT FOUND THEN
      RETURN jsonb_build_object('found', false, 'http_status', 404, 'indexable', false, 'robots', 'noindex, nofollow');
    END IF;

    v_entitlement := coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_listings'), 0);
    v_sub_active := public.active_seller_subscription_id(v_rec.seller_id) IS NOT NULL;
    v_canon := '/p/' || v_rec.slug;

    IF v_rec.item_status = 'published' AND v_rec.quota_paused_at IS NULL AND v_rec.seller_status = 'active' AND v_entitlement > 0 THEN
      RETURN jsonb_build_object(
        'found', true, 'entity_type', 'product', 'entity_id', v_rec.id,
        'seller_status', v_rec.seller_status, 'seller_mode', v_rec.seller_mode,
        'billing_state', CASE WHEN v_sub_active THEN 'paid_active' ELSE 'free_default' END,
        'effective_entitlement', v_entitlement,
        'entity_status', 'published',
        'public_discovery_eligible', true,
        'indexable', true, 'robots', 'index, follow', 'http_status', 200,
        'canonical_path', v_canon, 'redirect_target_path', NULL, 'reason', 'active'
      );
    ELSIF v_rec.item_status = 'published' THEN
      RETURN jsonb_build_object(
        'found', true, 'entity_type', 'product', 'entity_id', v_rec.id,
        'seller_status', v_rec.seller_status, 'seller_mode', v_rec.seller_mode,
        'billing_state', CASE WHEN v_sub_active THEN 'paid_active' ELSE 'free_default_or_expired' END,
        'effective_entitlement', v_entitlement,
        'entity_status', 'paused_quota',
        'public_discovery_eligible', false,
        'indexable', false, 'robots', 'noindex, follow', 'http_status', 200,
        'canonical_path', v_canon, 'redirect_target_path', NULL,
        'reason', coalesce(v_rec.quota_pause_reason, CASE WHEN v_rec.seller_status <> 'active' THEN 'seller_inactive' ELSE 'plan_quota_exceeded' END)
      );
    ELSIF v_rec.item_status IN ('archived', 'rejected') AND v_rec.published_at IS NOT NULL THEN
      RETURN jsonb_build_object(
        'found', true, 'entity_type', 'product', 'entity_id', v_rec.id,
        'seller_status', v_rec.seller_status, 'seller_mode', v_rec.seller_mode,
        'entity_status', v_rec.item_status, 'public_discovery_eligible', false,
        'indexable', false, 'robots', 'noindex, follow', 'http_status', 410,
        'canonical_path', v_canon, 'redirect_target_path', NULL, 'reason', v_rec.item_status
      );
    ELSE
      RETURN jsonb_build_object(
        'found', true, 'entity_type', 'product', 'entity_id', v_rec.id,
        'entity_status', v_rec.item_status, 'public_discovery_eligible', false,
        'indexable', false, 'robots', 'noindex, nofollow', 'http_status', 404,
        'canonical_path', v_canon, 'redirect_target_path', NULL, 'reason', 'draft_private'
      );
    END IF;

  ELSIF v_type = 'service' THEN
    SELECT
      sv.id, sv.slug, sv.title, sv.status::text AS item_status, sv.quota_paused_at, sv.quota_pause_reason, sv.published_at,
      s.id AS seller_id, s.status::text AS seller_status, s.mode::text AS seller_mode
    INTO v_rec
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    WHERE sv.id = p_entity_id;

    IF NOT FOUND THEN
      RETURN jsonb_build_object('found', false, 'http_status', 404, 'indexable', false, 'robots', 'noindex, nofollow');
    END IF;

    v_entitlement := coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_services'), 0);
    v_sub_active := public.active_seller_subscription_id(v_rec.seller_id) IS NOT NULL;
    v_canon := '/service/' || v_rec.slug;

    IF v_rec.item_status = 'published' AND v_rec.quota_paused_at IS NULL AND v_rec.seller_status = 'active' AND v_entitlement > 0 THEN
      RETURN jsonb_build_object(
        'found', true, 'entity_type', 'service', 'entity_id', v_rec.id,
        'seller_status', v_rec.seller_status, 'billing_state', CASE WHEN v_sub_active THEN 'paid_active' ELSE 'free_default' END,
        'effective_entitlement', v_entitlement, 'entity_status', 'published',
        'public_discovery_eligible', true, 'indexable', true, 'robots', 'index, follow',
        'http_status', 200, 'canonical_path', v_canon, 'redirect_target_path', NULL, 'reason', 'active'
      );
    ELSIF v_rec.item_status = 'published' THEN
      RETURN jsonb_build_object(
        'found', true, 'entity_type', 'service', 'entity_id', v_rec.id,
        'seller_status', v_rec.seller_status, 'effective_entitlement', v_entitlement,
        'entity_status', 'paused_quota', 'public_discovery_eligible', false,
        'indexable', false, 'robots', 'noindex, follow', 'http_status', 200,
        'canonical_path', v_canon, 'redirect_target_path', NULL,
        'reason', coalesce(v_rec.quota_pause_reason, 'plan_quota_exceeded')
      );
    ELSIF v_rec.item_status IN ('archived', 'rejected') AND v_rec.published_at IS NOT NULL THEN
      RETURN jsonb_build_object(
        'found', true, 'entity_type', 'service', 'entity_id', v_rec.id,
        'entity_status', v_rec.item_status, 'public_discovery_eligible', false,
        'indexable', false, 'robots', 'noindex, follow', 'http_status', 410,
        'canonical_path', v_canon, 'redirect_target_path', NULL, 'reason', v_rec.item_status
      );
    ELSE
      RETURN jsonb_build_object(
        'found', true, 'entity_type', 'service', 'entity_id', v_rec.id,
        'entity_status', v_rec.item_status, 'public_discovery_eligible', false,
        'indexable', false, 'robots', 'noindex, nofollow', 'http_status', 404,
        'canonical_path', v_canon, 'redirect_target_path', NULL, 'reason', 'draft_private'
      );
    END IF;

  ELSIF v_type = 'showroom' THEN
    SELECT sf.id, sf.slug, sf.display_name, s.id AS seller_id, s.status::text AS seller_status, s.mode::text AS seller_mode
    INTO v_rec
    FROM public.storefronts sf
    JOIN public.sellers s ON s.id = sf.seller_id
    WHERE sf.seller_id = p_entity_id OR sf.id = p_entity_id
    LIMIT 1;

    IF NOT FOUND THEN
      RETURN jsonb_build_object('found', false, 'http_status', 404, 'indexable', false, 'robots', 'noindex, nofollow');
    END IF;

    v_entitlement := greatest(
      coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_listings'), 0),
      coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_services'), 0)
    );
    SELECT (
      (SELECT count(*) FROM public.listings l WHERE l.seller_id = v_rec.seller_id AND l.status = 'published' AND l.quota_paused_at IS NULL) +
      (SELECT count(*) FROM public.services sv WHERE sv.seller_id = v_rec.seller_id AND sv.status = 'published' AND sv.quota_paused_at IS NULL)
    )::int INTO v_inv_count;
    v_canon := '/s/' || v_rec.slug;

    RETURN jsonb_build_object(
      'found', true, 'entity_type', 'showroom', 'entity_id', v_rec.seller_id,
      'seller_status', v_rec.seller_status, 'seller_mode', v_rec.seller_mode,
      'effective_entitlement', v_entitlement,
      'active_inventory_count', v_inv_count,
      'public_discovery_eligible', (v_rec.seller_status = 'active' AND v_entitlement > 0 AND v_inv_count > 0),
      'indexable', (v_rec.seller_status = 'active' AND v_entitlement > 0 AND v_inv_count > 0),
      'robots', CASE WHEN v_rec.seller_status = 'active' AND v_entitlement > 0 AND v_inv_count > 0 THEN 'index, follow' ELSE 'noindex, follow' END,
      'http_status', 200,
      'canonical_path', v_canon,
      'reason', CASE
        WHEN v_rec.seller_status <> 'active' THEN 'seller_inactive'
        WHEN v_entitlement <= 0 THEN 'no_entitlement'
        WHEN v_inv_count <= 0 THEN 'empty_showroom'
        ELSE 'active'
      END
    );
  END IF;

  RETURN jsonb_build_object('found', false, 'http_status', 404, 'indexable', false, 'robots', 'noindex, nofollow');
END;
$function$;

CREATE OR REPLACE FUNCTION public.resolve_public_url_lifecycle(
  p_entity_type text,
  p_slug text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_type text := lower(coalesce(p_entity_type, ''));
  v_slug text := lower(btrim(coalesce(p_slug, '')));
  v_path text;
  v_rec RECORD;
  v_redir RECORD;
  v_entitlement integer := 0;
  v_inv_count integer := 0;
BEGIN
  IF v_slug = '' THEN
    RETURN jsonb_build_object('outcome', 'not_found', 'http_status', 404);
  END IF;

  IF v_type = 'product' THEN
    v_path := '/p/' || v_slug;
    SELECT
      l.id, l.slug, l.title, l.status::text AS item_status, l.quota_paused_at, l.quota_pause_reason, l.published_at,
      s.id AS seller_id, s.status::text AS seller_status,
      sf.slug AS seller_slug, sf.display_name AS seller_name,
      c.slug AS category_slug, c.name AS category_name,
      sub.slug AS subcategory_slug, sub.name AS subcategory_name,
      (SELECT ma.storage_path FROM public.listing_media lm JOIN public.media_assets ma ON ma.id = lm.media_id WHERE lm.listing_id = l.id ORDER BY (lm.role = 'primary') DESC, lm.position ASC LIMIT 1) AS primary_path
    INTO v_rec
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
    WHERE lower(l.slug) = v_slug
    LIMIT 1;

    IF FOUND THEN
      v_entitlement := coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_listings'), 0);
      IF v_rec.item_status = 'published' AND v_rec.quota_paused_at IS NULL AND v_rec.seller_status = 'active' AND v_entitlement > 0 THEN
        RETURN jsonb_build_object('outcome', 'active', 'http_status', 200, 'indexable', true, 'robots', 'index, follow', 'entity_id', v_rec.id, 'canonical_path', '/p/' || v_rec.slug);
      ELSIF v_rec.item_status = 'published' THEN
        RETURN jsonb_build_object(
          'outcome', 'temporarily_unavailable',
          'http_status', 200,
          'indexable', false,
          'robots', 'noindex, follow',
          'reason', coalesce(v_rec.quota_pause_reason, CASE WHEN v_rec.seller_status <> 'active' THEN 'seller_inactive' ELSE 'plan_quota_exceeded' END),
          'canonical_path', '/p/' || v_rec.slug,
          'entity', jsonb_build_object(
            'id', v_rec.id,
            'slug', v_rec.slug,
            'title', v_rec.title,
            'primary_path', v_rec.primary_path,
            'category_slug', v_rec.category_slug,
            'category_name', v_rec.category_name,
            'subcategory_slug', v_rec.subcategory_slug,
            'subcategory_name', v_rec.subcategory_name,
            'seller_slug', v_rec.seller_slug,
            'seller_name', v_rec.seller_name
          )
        );
      ELSIF v_rec.item_status IN ('archived', 'rejected') AND v_rec.published_at IS NOT NULL THEN
        RETURN jsonb_build_object(
          'outcome', 'gone',
          'http_status', 410,
          'indexable', false,
          'robots', 'noindex, follow',
          'reason', CASE WHEN v_rec.item_status = 'rejected' THEN 'moderation_removed' ELSE 'permanently_archived' END,
          'entity', jsonb_build_object(
            'id', v_rec.id, 'slug', v_rec.slug, 'title', v_rec.title,
            'category_slug', v_rec.category_slug, 'category_name', v_rec.category_name,
            'subcategory_slug', v_rec.subcategory_slug, 'subcategory_name', v_rec.subcategory_name,
            'seller_slug', v_rec.seller_slug, 'seller_name', v_rec.seller_name
          )
        );
      ELSE
        RETURN jsonb_build_object('outcome', 'not_found', 'http_status', 404);
      END IF;
    END IF;

  ELSIF v_type = 'service' THEN
    v_path := '/service/' || v_slug;
    SELECT
      sv.id, sv.slug, sv.title, sv.status::text AS item_status, sv.quota_paused_at, sv.quota_pause_reason, sv.published_at,
      s.id AS seller_id, s.status::text AS seller_status,
      sf.slug AS seller_slug, sf.display_name AS seller_name,
      c.slug AS category_slug, c.name AS category_name,
      sub.slug AS subcategory_slug, sub.name AS subcategory_name,
      (SELECT ma.storage_path FROM public.service_media sm JOIN public.media_assets ma ON ma.id = sm.media_id WHERE sm.service_id = sv.id ORDER BY sm.position ASC LIMIT 1) AS primary_path
    INTO v_rec
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.categories c ON c.id = sv.category_id
    LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
    WHERE lower(sv.slug) = v_slug
    LIMIT 1;

    IF FOUND THEN
      v_entitlement := coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_services'), 0);
      IF v_rec.item_status = 'published' AND v_rec.quota_paused_at IS NULL AND v_rec.seller_status = 'active' AND v_entitlement > 0 THEN
        RETURN jsonb_build_object('outcome', 'active', 'http_status', 200, 'indexable', true, 'robots', 'index, follow', 'entity_id', v_rec.id, 'canonical_path', '/service/' || v_rec.slug);
      ELSIF v_rec.item_status = 'published' THEN
        RETURN jsonb_build_object(
          'outcome', 'temporarily_unavailable',
          'http_status', 200,
          'indexable', false,
          'robots', 'noindex, follow',
          'reason', coalesce(v_rec.quota_pause_reason, 'plan_quota_exceeded'),
          'canonical_path', '/service/' || v_rec.slug,
          'entity', jsonb_build_object(
            'id', v_rec.id, 'slug', v_rec.slug, 'title', v_rec.title, 'primary_path', v_rec.primary_path,
            'category_slug', v_rec.category_slug, 'category_name', v_rec.category_name,
            'subcategory_slug', v_rec.subcategory_slug, 'subcategory_name', v_rec.subcategory_name,
            'seller_slug', v_rec.seller_slug, 'seller_name', v_rec.seller_name
          )
        );
      ELSIF v_rec.item_status IN ('archived', 'rejected') AND v_rec.published_at IS NOT NULL THEN
        RETURN jsonb_build_object(
          'outcome', 'gone', 'http_status', 410, 'indexable', false, 'robots', 'noindex, follow',
          'reason', CASE WHEN v_rec.item_status = 'rejected' THEN 'moderation_removed' ELSE 'permanently_archived' END,
          'entity', jsonb_build_object(
            'id', v_rec.id, 'slug', v_rec.slug, 'title', v_rec.title,
            'category_slug', v_rec.category_slug, 'category_name', v_rec.category_name,
            'subcategory_slug', v_rec.subcategory_slug, 'subcategory_name', v_rec.subcategory_name,
            'seller_slug', v_rec.seller_slug, 'seller_name', v_rec.seller_name
          )
        );
      ELSE
        RETURN jsonb_build_object('outcome', 'not_found', 'http_status', 404);
      END IF;
    END IF;

  ELSIF v_type = 'showroom' THEN
    v_path := '/s/' || v_slug;
    SELECT sf.id, sf.slug, sf.display_name, s.id AS seller_id, s.status::text AS seller_status
    INTO v_rec
    FROM public.storefronts sf
    JOIN public.sellers s ON s.id = sf.seller_id
    WHERE lower(sf.slug) = v_slug
    LIMIT 1;

    IF FOUND THEN
      v_entitlement := greatest(
        coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_listings'), 0),
        coalesce(public.seller_entitlement(v_rec.seller_id, 'max_active_services'), 0)
      );
      SELECT (
        (SELECT count(*) FROM public.listings l WHERE l.seller_id = v_rec.seller_id AND l.status = 'published' AND l.quota_paused_at IS NULL) +
        (SELECT count(*) FROM public.services sv WHERE sv.seller_id = v_rec.seller_id AND sv.status = 'published' AND sv.quota_paused_at IS NULL)
      )::int INTO v_inv_count;

      RETURN jsonb_build_object(
        'outcome', CASE WHEN v_rec.seller_status = 'active' AND v_entitlement > 0 AND v_inv_count > 0 THEN 'active' ELSE 'inactive_or_empty' END,
        'http_status', 200,
        'indexable', (v_rec.seller_status = 'active' AND v_entitlement > 0 AND v_inv_count > 0),
        'robots', CASE WHEN v_rec.seller_status = 'active' AND v_entitlement > 0 AND v_inv_count > 0 THEN 'index, follow' ELSE 'noindex, follow' END,
        'eligible_inventory_count', v_inv_count,
        'effective_entitlement', v_entitlement,
        'seller_status', v_rec.seller_status,
        'canonical_path', '/s/' || v_rec.slug
      );
    END IF;
  END IF;

  -- Check historical redirect/gone registry (and legacy storefront_slug_redirects)
  SELECT * INTO v_redir
  FROM public.seo_url_redirects r
  WHERE r.old_path = v_path
  LIMIT 1;

  IF FOUND THEN
    RETURN jsonb_build_object(
      'outcome', CASE WHEN v_redir.http_status IN (301, 302) THEN 'redirect' ELSE 'gone' END,
      'http_status', v_redir.http_status,
      'indexable', false,
      'robots', 'noindex, follow',
      'target_path', v_redir.target_path,
      'reason', v_redir.reason,
      'entity', jsonb_build_object(
        'title', v_redir.entity_title,
        'category_slug', v_redir.category_slug,
        'subcategory_slug', v_redir.subcategory_slug,
        'seller_slug', v_redir.seller_slug
      )
    );
  END IF;

  IF v_type = 'showroom' THEN
    SELECT '/s/' || sf.slug AS target_path INTO v_redir
    FROM public.storefront_slug_redirects sr
    JOIN public.storefronts sf ON sf.seller_id = sr.seller_id
    WHERE lower(sr.old_slug) = v_slug
    LIMIT 1;

    IF FOUND AND v_redir.target_path IS NOT NULL THEN
      RETURN jsonb_build_object(
        'outcome', 'redirect',
        'http_status', 301,
        'indexable', false,
        'robots', 'noindex, follow',
        'target_path', v_redir.target_path,
        'reason', 'storefront_slug_renamed'
      );
    END IF;
  END IF;

  RETURN jsonb_build_object('outcome', 'not_found', 'http_status', 404);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.resolve_entity_seo_state(text, uuid) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.resolve_public_url_lifecycle(text, text) TO anon, authenticated, service_role;

-- =====================================================================
-- 8. SITEMAP & ACTIVE TAXONOMY PARITY RPCS
-- =====================================================================
CREATE OR REPLACE FUNCTION public.get_active_taxonomy_counts_v1()
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  WITH eligible_prod_sellers AS (
    SELECT s.id
    FROM public.sellers s
    WHERE s.status = 'active'
      AND coalesce(public.seller_entitlement(s.id, 'max_active_listings'), 0) > 0
  ),
  eligible_svc_sellers AS (
    SELECT s.id
    FROM public.sellers s
    WHERE s.status = 'active'
      AND coalesce(public.seller_entitlement(s.id, 'max_active_services'), 0) > 0
  ),
  prod_counts AS (
    SELECT l.category_id, l.subcategory_id, count(*)::int AS cnt
    FROM public.listings l
    JOIN eligible_prod_sellers es ON es.id = l.seller_id
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
    GROUP BY GROUPING SETS ((l.category_id), (l.subcategory_id))
  ),
  svc_counts AS (
    SELECT sv.category_id, sv.subcategory_id, count(*)::int AS cnt
    FROM public.services sv
    JOIN eligible_svc_sellers es ON es.id = sv.seller_id
    WHERE sv.status = 'published'
      AND sv.quota_paused_at IS NULL
    GROUP BY GROUPING SETS ((sv.category_id), (sv.subcategory_id))
  )
  SELECT jsonb_build_object(
    'product_categories', coalesce((SELECT jsonb_agg(jsonb_build_object('category_id', category_id, 'count', cnt)) FROM prod_counts WHERE category_id IS NOT NULL AND subcategory_id IS NULL), '[]'::jsonb),
    'product_subcategories', coalesce((SELECT jsonb_agg(jsonb_build_object('subcategory_id', subcategory_id, 'count', cnt)) FROM prod_counts WHERE subcategory_id IS NOT NULL), '[]'::jsonb),
    'service_categories', coalesce((SELECT jsonb_agg(jsonb_build_object('category_id', category_id, 'count', cnt)) FROM svc_counts WHERE category_id IS NOT NULL AND subcategory_id IS NULL), '[]'::jsonb),
    'service_subcategories', coalesce((SELECT jsonb_agg(jsonb_build_object('subcategory_id', subcategory_id, 'count', cnt)) FROM svc_counts WHERE subcategory_id IS NOT NULL), '[]'::jsonb)
  );
$function$;

GRANT EXECUTE ON FUNCTION public.get_active_taxonomy_counts_v1() TO anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.get_sitemap_eligible_inventory_v1()
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
  WITH eligible_prod_sellers AS (
    SELECT s.id
    FROM public.sellers s
    WHERE s.status = 'active'
      AND coalesce(public.seller_entitlement(s.id, 'max_active_listings'), 0) > 0
  ),
  eligible_svc_sellers AS (
    SELECT s.id
    FROM public.sellers s
    WHERE s.status = 'active'
      AND coalesce(public.seller_entitlement(s.id, 'max_active_services'), 0) > 0
  ),
  active_products AS (
    SELECT
      l.id, l.slug, l.seller_id, l.category_id, l.subcategory_id,
      coalesce(l.updated_at, l.published_at, l.created_at) AS lastmod_at
    FROM public.listings l
    JOIN eligible_prod_sellers es ON es.id = l.seller_id
    JOIN public.categories c ON c.id = l.category_id AND c.is_active = true
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND l.slug IS NOT NULL
      AND btrim(l.slug) <> ''
  ),
  active_services AS (
    SELECT
      sv.id, sv.slug, sv.seller_id, sv.category_id, sv.subcategory_id,
      coalesce(sv.updated_at, sv.published_at, sv.created_at) AS lastmod_at
    FROM public.services sv
    JOIN eligible_svc_sellers es ON es.id = sv.seller_id
    JOIN public.categories c ON c.id = sv.category_id AND c.is_active = true
    WHERE sv.status = 'published'
      AND sv.quota_paused_at IS NULL
      AND sv.slug IS NOT NULL
      AND btrim(sv.slug) <> ''
  ),
  cat_stats AS (
    SELECT cid, max(lastmod_at) AS lastmod_at, count(*)::int AS item_count
    FROM (
      SELECT category_id AS cid, lastmod_at FROM active_products
      UNION ALL
      SELECT category_id AS cid, lastmod_at FROM active_services
    ) u
    GROUP BY cid
  ),
  sub_stats AS (
    SELECT sid, max(lastmod_at) AS lastmod_at, count(*)::int AS item_count
    FROM (
      SELECT subcategory_id AS sid, lastmod_at FROM active_products WHERE subcategory_id IS NOT NULL
      UNION ALL
      SELECT subcategory_id AS sid, lastmod_at FROM active_services WHERE subcategory_id IS NOT NULL
    ) u
    GROUP BY sid
  ),
  showroom_inv AS (
    SELECT seller_id, max(lastmod_at) AS lastmod_at, count(*)::int AS item_count
    FROM (
      SELECT seller_id, lastmod_at FROM active_products
      UNION ALL
      SELECT seller_id, lastmod_at FROM active_services
    ) u
    GROUP BY seller_id
  ),
  loc_flag AS (
    SELECT coalesce((value->>'enabled')::boolean, true) AS enabled
    FROM public.app_settings
    WHERE key = 'ff_geo_location_sitemaps'
    LIMIT 1
  )
  SELECT jsonb_build_object(
    'generated_at', now(),
    'location_sitemaps_enabled', coalesce((SELECT enabled FROM loc_flag), true),
    'categories', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'slug', c.slug,
        'lastmod_at', greatest(c.updated_at, cs.lastmod_at),
        'item_count', cs.item_count
      ) ORDER BY c.sort_order NULLS LAST, c.slug)
      FROM public.categories c
      JOIN cat_stats cs ON cs.cid = c.id
      WHERE c.is_active = true AND cs.item_count > 0
    ), '[]'::jsonb),
    'subcategories', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'slug', sub.slug,
        'category_slug', c.slug,
        'lastmod_at', greatest(sub.updated_at, ss.lastmod_at),
        'item_count', ss.item_count
      ) ORDER BY c.sort_order NULLS LAST, sub.sort_order NULLS LAST, sub.slug)
      FROM public.subcategories sub
      JOIN public.categories c ON c.id = sub.category_id AND c.is_active = true
      JOIN sub_stats ss ON ss.sid = sub.id
      WHERE sub.is_active = true AND ss.item_count > 0
    ), '[]'::jsonb),
    'products', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'slug', p.slug,
        'lastmod_at', p.lastmod_at
      ) ORDER BY p.lastmod_at DESC NULLS LAST, p.slug)
      FROM active_products p
    ), '[]'::jsonb),
    'services', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'slug', sv.slug,
        'lastmod_at', sv.lastmod_at
      ) ORDER BY sv.lastmod_at DESC NULLS LAST, sv.slug)
      FROM active_services sv
    ), '[]'::jsonb),
    'showrooms', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'slug', sf.slug,
        'lastmod_at', greatest(sf.updated_at, si.lastmod_at),
        'item_count', si.item_count
      ) ORDER BY greatest(sf.updated_at, si.lastmod_at) DESC NULLS LAST, sf.slug)
      FROM public.storefronts sf
      JOIN public.sellers s ON s.id = sf.seller_id AND s.status = 'active'
      JOIN showroom_inv si ON si.seller_id = s.id AND si.item_count > 0
      WHERE sf.slug IS NOT NULL AND btrim(sf.slug) <> ''
    ), '[]'::jsonb),
    'locations', CASE WHEN coalesce((SELECT enabled FROM loc_flag), true) THEN coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'canonical_path', g.canonical_path,
        'lastmod_at', coalesce(g.last_listing_updated_at, g.refreshed_at)
      ) ORDER BY g.canonical_path)
      FROM public.geo_seo_landing_stats g
      WHERE g.is_indexable = true
        AND g.eligible_listing_count > 0
    ), '[]'::jsonb) ELSE '[]'::jsonb END
  );
$function$;

GRANT EXECUTE ON FUNCTION public.get_sitemap_eligible_inventory_v1() TO anon, authenticated, service_role;

-- =====================================================================
-- 9. DISCOVERY / SEARCH / GEO SEO UPDATES (QUOTA_PAUSED_AT + MIN SELLERS)
-- =====================================================================
UPDATE public.app_settings
SET value = jsonb_set(
      coalesce(value, '{}'::jsonb),
      '{min_distinct_sellers_location_subcategory}',
      '2'::jsonb,
      true
    ),
    updated_at = now()
WHERE key = 'geo_seo_eligibility_config';

-- Patch showroom_facets, recommend_listings, search_listings, search_directory, search_showrooms_v2, get_discovery_feed_candidates_v2
CREATE OR REPLACE FUNCTION public.showroom_facets(p_seller uuid)
RETURNS TABLE(category_id uuid, category_name text, category_slug text, subcategory_id uuid, subcategory_name text, subcategory_slug text, listings bigint)
LANGUAGE sql
STABLE
SET search_path TO 'public'
AS $function$
  SELECT c.id, c.name, c.slug, s.id, s.name, s.slug, count(*)
  FROM public.listings l
  JOIN public.categories c ON c.id = l.category_id
  LEFT JOIN public.subcategories s ON s.id = l.subcategory_id
  WHERE l.seller_id = p_seller
    AND l.status = 'published'
    AND l.quota_paused_at IS NULL
    AND public.seller_is_public(l.seller_id)
  GROUP BY c.id, c.name, c.slug, c.sort_order, s.id, s.name, s.slug, s.sort_order
  ORDER BY c.sort_order, c.name, s.sort_order NULLS FIRST, s.name;
$function$;

CREATE OR REPLACE FUNCTION public.recommend_listings(p_listing uuid DEFAULT NULL::uuid, p_city text DEFAULT NULL::text, p_limit integer DEFAULT 8)
RETURNS TABLE(listing_id uuid, score numeric)
LANGUAGE sql
STABLE
SET search_path TO 'public'
AS $function$
  WITH src AS (
    SELECT * FROM public.listings WHERE id = p_listing AND status = 'published' AND quota_paused_at IS NULL
  )
  SELECT l.id,
    ( CASE WHEN l.catalogue_family_id IS NOT NULL AND l.catalogue_family_id = (SELECT catalogue_family_id FROM src) THEN 4 ELSE 0 END
    + CASE WHEN l.subcategory_id = (SELECT subcategory_id FROM src) THEN 2 ELSE 0 END
    + CASE WHEN l.category_id = (SELECT category_id FROM src) THEN 2 ELSE 0 END
    + CASE WHEN coalesce(p_city,(SELECT city FROM src)) IS NOT NULL AND l.city = coalesce(p_city,(SELECT city FROM src)) THEN 1 ELSE 0 END
    + ln(1 + (SELECT count(*) FROM public.listing_likes k WHERE k.listing_id = l.id))
    + l.quality_score / 10.0
    + greatest(0, 1 - extract(epoch FROM now() - coalesce(l.published_at, l.created_at)) / (86400 * 60)) )::numeric AS score
  FROM public.listings l
  WHERE l.status = 'published'
    AND l.quota_paused_at IS NULL
    AND public.seller_is_public(l.seller_id)
    AND l.id IS DISTINCT FROM p_listing
    AND NOT EXISTS (
      SELECT 1 FROM src
      WHERE src.seller_id = l.seller_id
        AND src.catalogue_family_id IS NOT NULL
        AND src.catalogue_family_id = l.catalogue_family_id
    )
    AND (p_listing IS NULL OR EXISTS (SELECT 1 FROM src))
  ORDER BY score DESC, l.published_at DESC NULLS LAST
  LIMIT least(greatest(p_limit, 1), 24);
$function$;

-- Update refresh_geo_seo_landing_stats with quota_paused_at IS NULL + min_distinct_sellers_location_subcategory = 2
CREATE OR REPLACE FUNCTION public.refresh_geo_seo_landing_stats()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg jsonb;
  v_min_listings int := 3;
  v_min_sellers int := 1;
  v_min_sellers_loc_sub int := 2;
  v_inc_country_cat boolean := true;
  v_inc_loc_cat boolean := true;
  v_inc_loc_sub boolean := true;
  v_upserted int := 0;
  v_deactivated int := 0;
  v_indexable_total int := 0;
BEGIN
  SELECT value INTO v_cfg
  FROM public.app_settings
  WHERE key = 'geo_seo_eligibility_config';

  IF v_cfg IS NOT NULL THEN
    v_min_listings := GREATEST(1, COALESCE((v_cfg->>'min_listings')::int, 3));
    v_min_sellers := GREATEST(1, COALESCE((v_cfg->>'min_distinct_sellers')::int, 1));
    v_min_sellers_loc_sub := GREATEST(v_min_sellers, COALESCE((v_cfg->>'min_distinct_sellers_location_subcategory')::int, 2));
    v_inc_country_cat := COALESCE((v_cfg->>'include_country_category')::boolean, true);
    v_inc_loc_cat := COALESCE((v_cfg->>'include_location_category')::boolean, true);
    v_inc_loc_sub := COALESCE((v_cfg->>'include_location_subcategory')::boolean, true);
  END IF;

  DROP TABLE IF EXISTS pg_temp._fresh_landing_stats;
  CREATE TEMP TABLE _fresh_landing_stats ON COMMIT DROP AS
  WITH eligible_sellers AS (
    SELECT s.id AS seller_id
    FROM public.sellers s
    WHERE s.status = 'active'
      AND public.is_seller_discovery_eligible(s.id, 'max_active_listings')
  ),
  base_listings AS (
    SELECT
      l.id AS listing_id,
      l.seller_id,
      l.amount,
      l.currency_code,
      COALESCE(l.updated_at, l.published_at, l.created_at) AS updated_at,
      cat.id AS category_id,
      cat.slug AS category_slug,
      cat.name AS category_name,
      sub.id AS subcategory_id,
      sub.slug AS subcategory_slug,
      sub.name AS subcategory_name,
      co.code AS country_code,
      co.slug AS country_slug,
      co.name AS country_name,
      co.is_discovery_enabled,
      c.id AS city_id,
      c.slug AS city_slug,
      c.name AS city_name,
      mc.id AS metro_city_id,
      mc.slug AS metro_city_slug,
      mc.name AS metro_city_name,
      r.id AS region_id,
      r.slug AS region_slug,
      r.name AS region_name
    FROM public.listings l
    JOIN eligible_sellers es ON es.seller_id = l.seller_id
    JOIN public.categories cat ON cat.id = l.category_id AND cat.is_active = true
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id AND sub.is_active = true
    LEFT JOIN public.cities c ON c.id = l.location_city_id AND c.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    LEFT JOIN public.regions r ON r.id = COALESCE(c.region_id, l.location_region_id) AND r.is_active = true
    JOIN public.countries co ON co.code = COALESCE(r.country_code, l.location_country) AND co.is_active = true
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND co.slug IS NOT NULL
  ),
  buckets AS (
    SELECT
      '/l/' || bl.country_slug || '/' || bl.category_slug AS canonical_path,
      'country_category'::text AS page_level,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      NULL::text AS location_entity_type, NULL::uuid AS location_entity_id,
      NULL::text AS location_slug, NULL::text AS location_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid AS subcategory_id, NULL::text AS subcategory_slug, NULL::text AS subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.city_slug || '/' || bl.category_slug,
      'location_category'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.city_id, bl.city_slug, bl.city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid, NULL::text, NULL::text,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.city_id IS NOT NULL AND bl.city_slug IS NOT NULL
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.metro_city_slug || '/' || bl.category_slug,
      'location_category'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.metro_city_id, bl.metro_city_slug, bl.metro_city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid, NULL::text, NULL::text,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.metro_city_id IS NOT NULL AND bl.metro_city_slug IS NOT NULL AND bl.metro_city_id <> bl.city_id
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.region_slug || '/' || bl.category_slug,
      'location_category'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'region'::text, bl.region_id, bl.region_slug, bl.region_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid, NULL::text, NULL::text,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.region_id IS NOT NULL
      AND bl.region_slug IS NOT NULL
      AND bl.region_slug <> COALESCE(bl.city_slug, '')
      AND bl.region_slug <> COALESCE(bl.metro_city_slug, '')
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.city_slug || '/' || bl.category_slug || '/' || bl.subcategory_slug,
      'location_subcategory'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.city_id, bl.city_slug, bl.city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      bl.subcategory_id, bl.subcategory_slug, bl.subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.city_id IS NOT NULL AND bl.city_slug IS NOT NULL AND bl.subcategory_id IS NOT NULL AND bl.subcategory_slug IS NOT NULL
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.metro_city_slug || '/' || bl.category_slug || '/' || bl.subcategory_slug,
      'location_subcategory'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.metro_city_id, bl.metro_city_slug, bl.metro_city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      bl.subcategory_id, bl.subcategory_slug, bl.subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.metro_city_id IS NOT NULL AND bl.metro_city_slug IS NOT NULL AND bl.metro_city_id <> bl.city_id
      AND bl.subcategory_id IS NOT NULL AND bl.subcategory_slug IS NOT NULL
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.region_slug || '/' || bl.category_slug || '/' || bl.subcategory_slug,
      'location_subcategory'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'region'::text, bl.region_id, bl.region_slug, bl.region_name,
      bl.category_id, bl.category_slug, bl.category_name,
      bl.subcategory_id, bl.subcategory_slug, bl.subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.region_id IS NOT NULL
      AND bl.region_slug IS NOT NULL
      AND bl.subcategory_id IS NOT NULL
      AND bl.subcategory_slug IS NOT NULL
      AND bl.region_slug <> COALESCE(bl.city_slug, '')
      AND bl.region_slug <> COALESCE(bl.metro_city_slug, '')
  ),
  agg AS (
    SELECT
      b.canonical_path, b.page_level, b.country_code, b.country_slug, b.country_name, b.is_discovery_enabled,
      b.location_entity_type, b.location_entity_id, b.location_slug, b.location_name,
      b.category_id, b.category_slug, b.category_name,
      b.subcategory_id, b.subcategory_slug, b.subcategory_name,
      COUNT(DISTINCT b.listing_id)::int AS eligible_listing_count,
      COUNT(DISTINCT b.seller_id)::int AS distinct_seller_count,
      MIN(b.amount) FILTER (WHERE b.amount IS NOT NULL AND b.amount > 0) AS min_amount,
      MAX(b.amount) FILTER (WHERE b.amount IS NOT NULL AND b.amount > 0) AS max_amount,
      (ARRAY_AGG(b.currency_code ORDER BY b.updated_at DESC) FILTER (WHERE b.currency_code IS NOT NULL))[1] AS primary_currency_code,
      MAX(b.updated_at) AS last_listing_updated_at
    FROM buckets b
    GROUP BY
      b.canonical_path, b.page_level, b.country_code, b.country_slug, b.country_name, b.is_discovery_enabled,
      b.location_entity_type, b.location_entity_id, b.location_slug, b.location_name,
      b.category_id, b.category_slug, b.category_name,
      b.subcategory_id, b.subcategory_slug, b.subcategory_name
  ),
  evaluated AS (
    SELECT
      a.*,
      CASE WHEN a.page_level = 'location_subcategory' THEN v_min_sellers_loc_sub ELSE v_min_sellers END AS required_sellers,
      (
        a.location_entity_type = 'region'
        AND EXISTS (
          SELECT 1
          FROM agg city_agg
          JOIN public.cities c ON c.id = city_agg.location_entity_id
          WHERE city_agg.location_entity_type = 'city'
            AND c.region_id = a.location_entity_id
            AND city_agg.category_id = a.category_id
            AND city_agg.subcategory_id IS NOT DISTINCT FROM a.subcategory_id
            AND city_agg.eligible_listing_count = a.eligible_listing_count
        )
      ) AS is_redundant_region
    FROM agg a
  )
  SELECT
    e.canonical_path, e.page_level, e.country_code, e.country_slug, e.country_name,
    e.location_entity_type, e.location_entity_id, e.location_slug, e.location_name,
    e.category_id, e.category_slug, e.category_name,
    e.subcategory_id, e.subcategory_slug, e.subcategory_name,
    e.eligible_listing_count, e.distinct_seller_count, e.min_amount, e.max_amount, e.primary_currency_code,
    (
      e.is_discovery_enabled = true
      AND e.eligible_listing_count >= v_min_listings
      AND e.distinct_seller_count >= e.required_sellers
      AND NOT e.is_redundant_region
      AND (
        (e.page_level = 'country_category' AND v_inc_country_cat)
        OR (e.page_level = 'location_category' AND v_inc_loc_cat)
        OR (e.page_level = 'location_subcategory' AND v_inc_loc_sub)
      )
    ) AS is_indexable,
    CASE
      WHEN e.is_discovery_enabled <> true THEN 'country_not_enabled'
      WHEN e.eligible_listing_count < v_min_listings THEN 'below_listing_threshold'
      WHEN e.distinct_seller_count < e.required_sellers THEN 'below_seller_threshold'
      WHEN e.is_redundant_region THEN 'redundant_with_city_or_metro'
      WHEN (e.page_level = 'country_category' AND NOT v_inc_country_cat)
        OR (e.page_level = 'location_category' AND NOT v_inc_loc_cat)
        OR (e.page_level = 'location_subcategory' AND NOT v_inc_loc_sub) THEN 'page_level_disabled'
      ELSE NULL
    END AS ineligible_reason,
    e.last_listing_updated_at
  FROM evaluated e;

  INSERT INTO public.geo_seo_landing_stats (
    canonical_path, page_level, country_code, country_slug, country_name,
    location_entity_type, location_entity_id, location_slug, location_name,
    category_id, category_slug, category_name,
    subcategory_id, subcategory_slug, subcategory_name,
    eligible_listing_count, distinct_seller_count, min_amount, max_amount,
    primary_currency_code, is_indexable, ineligible_reason, last_listing_updated_at, refreshed_at
  )
  SELECT
    canonical_path, page_level, country_code, country_slug, country_name,
    location_entity_type, location_entity_id, location_slug, location_name,
    category_id, category_slug, category_name,
    subcategory_id, subcategory_slug, subcategory_name,
    eligible_listing_count, distinct_seller_count, min_amount, max_amount,
    primary_currency_code, is_indexable, ineligible_reason, last_listing_updated_at, now()
  FROM _fresh_landing_stats
  ON CONFLICT (canonical_path) DO UPDATE SET
    page_level = EXCLUDED.page_level,
    country_code = EXCLUDED.country_code,
    country_slug = EXCLUDED.country_slug,
    country_name = EXCLUDED.country_name,
    location_entity_type = EXCLUDED.location_entity_type,
    location_entity_id = EXCLUDED.location_entity_id,
    location_slug = EXCLUDED.location_slug,
    location_name = EXCLUDED.location_name,
    category_id = EXCLUDED.category_id,
    category_slug = EXCLUDED.category_slug,
    category_name = EXCLUDED.category_name,
    subcategory_id = EXCLUDED.subcategory_id,
    subcategory_slug = EXCLUDED.subcategory_slug,
    subcategory_name = EXCLUDED.subcategory_name,
    eligible_listing_count = EXCLUDED.eligible_listing_count,
    distinct_seller_count = EXCLUDED.distinct_seller_count,
    min_amount = EXCLUDED.min_amount,
    max_amount = EXCLUDED.max_amount,
    primary_currency_code = EXCLUDED.primary_currency_code,
    is_indexable = EXCLUDED.is_indexable,
    ineligible_reason = EXCLUDED.ineligible_reason,
    last_listing_updated_at = EXCLUDED.last_listing_updated_at,
    refreshed_at = now();
  GET DIAGNOSTICS v_upserted = ROW_COUNT;

  UPDATE public.geo_seo_landing_stats s
  SET eligible_listing_count = 0,
      distinct_seller_count = 0,
      min_amount = NULL,
      max_amount = NULL,
      is_indexable = false,
      ineligible_reason = 'no_eligible_inventory',
      refreshed_at = now()
  WHERE NOT EXISTS (
    SELECT 1 FROM _fresh_landing_stats f WHERE f.canonical_path = s.canonical_path
  )
    AND (s.is_indexable = true OR s.eligible_listing_count > 0);
  GET DIAGNOSTICS v_deactivated = ROW_COUNT;

  DROP TABLE IF EXISTS pg_temp._fresh_landing_stats;

  SELECT count(*)::int INTO v_indexable_total
  FROM public.geo_seo_landing_stats
  WHERE is_indexable = true;

  RETURN jsonb_build_object(
    'upserted', v_upserted,
    'deactivated', v_deactivated,
    'indexable_total', v_indexable_total,
    'min_listings', v_min_listings,
    'min_distinct_sellers', v_min_sellers,
    'min_distinct_sellers_location_subcategory', v_min_sellers_loc_sub,
    'refreshed_at', now()
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_location_category_landing_v1(
  p_country_slug text,
  p_location_slug text DEFAULT NULL::text,
  p_category_slug text DEFAULT NULL::text,
  p_sub_slug text DEFAULT NULL::text,
  p_page integer DEFAULT 1,
  p_limit integer DEFAULT 24
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_country RECORD;
  v_cat RECORD;
  v_has_loc boolean := false;
  v_loc_type text := NULL;
  v_loc_id uuid := NULL;
  v_loc_name text := NULL;
  v_loc_slug text := NULL;
  v_loc_lat double precision := NULL;
  v_loc_lng double precision := NULL;
  v_loc_region_name text := NULL;
  v_loc_region_slug text := NULL;
  v_loc_metro_name text := NULL;
  v_loc_metro_slug text := NULL;
  v_has_sub boolean := false;
  v_sub_id uuid := NULL;
  v_sub_name text := NULL;
  v_sub_slug text := NULL;
  v_cfg jsonb;
  v_min_listings int := 3;
  v_min_sellers int := 1;
  v_min_sellers_loc_sub int := 2;
  v_required_sellers int := 1;
  v_inc_country_cat boolean := true;
  v_inc_loc_cat boolean := true;
  v_inc_loc_sub boolean := true;
  v_page int := GREATEST(1, COALESCE(p_page, 1));
  v_limit int := LEAST(48, GREATEST(1, COALESCE(p_limit, 24)));
  v_offset int := (GREATEST(1, COALESCE(p_page, 1)) - 1) * LEAST(48, GREATEST(1, COALESCE(p_limit, 24)));
  v_page_level text;
  v_canonical_path text;
  v_total_count int := 0;
  v_distinct_sellers int := 0;
  v_min_amount numeric := NULL;
  v_max_amount numeric := NULL;
  v_currency_code text := NULL;
  v_is_redundant_region boolean := false;
  v_is_indexable boolean := false;
  v_ineligible_reason text := NULL;
  v_listings jsonb := '[]'::jsonb;
  v_showrooms jsonb := '[]'::jsonb;
  v_related_subs jsonb := '[]'::jsonb;
  v_related_locations jsonb := '[]'::jsonb;
  v_parent_links jsonb := '[]'::jsonb;
  v_target_city_ids uuid[] := ARRAY[]::uuid[];
BEGIN
  SELECT c.* INTO v_country
  FROM public.countries c
  WHERE c.is_active = true AND c.slug = lower(trim(COALESCE(p_country_slug, '')))
  LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('found', false, 'status', 404, 'error', 'invalid_country');
  END IF;

  SELECT cat.* INTO v_cat
  FROM public.categories cat
  WHERE cat.is_active = true AND cat.slug = lower(trim(COALESCE(p_category_slug, '')))
  LIMIT 1;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('found', false, 'status', 404, 'error', 'invalid_category');
  END IF;

  IF NULLIF(trim(COALESCE(p_sub_slug, '')), '') IS NOT NULL THEN
    SELECT sub.id, sub.name, sub.slug
    INTO v_sub_id, v_sub_name, v_sub_slug
    FROM public.subcategories sub
    WHERE sub.is_active = true
      AND sub.category_id = v_cat.id
      AND sub.slug = lower(trim(p_sub_slug))
    LIMIT 1;
    IF NOT FOUND THEN
      RETURN jsonb_build_object('found', false, 'status', 404, 'error', 'invalid_subcategory');
    END IF;
    v_has_sub := true;
  END IF;

  IF NULLIF(trim(COALESCE(p_location_slug, '')), '') IS NOT NULL THEN
    SELECT
      'city'::text,
      c.id, c.name, c.slug,
      c.latitude::double precision, c.longitude::double precision,
      r.name, r.slug,
      mc.name, mc.slug
    INTO
      v_loc_type,
      v_loc_id, v_loc_name, v_loc_slug,
      v_loc_lat, v_loc_lng,
      v_loc_region_name, v_loc_region_slug,
      v_loc_metro_name, v_loc_metro_slug
    FROM public.cities c
    JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    WHERE c.is_active = true
      AND r.country_code = v_country.code
      AND c.slug = lower(trim(p_location_slug))
    ORDER BY c.is_major_hub DESC, COALESCE(c.population, 0) DESC
    LIMIT 1;
    v_has_loc := FOUND;

    IF NOT v_has_loc THEN
      SELECT
        'region'::text,
        r.id, r.name, r.slug,
        r.latitude::double precision, r.longitude::double precision,
        r.name, r.slug,
        NULL::text, NULL::text
      INTO
        v_loc_type,
        v_loc_id, v_loc_name, v_loc_slug,
        v_loc_lat, v_loc_lng,
        v_loc_region_name, v_loc_region_slug,
        v_loc_metro_name, v_loc_metro_slug
      FROM public.regions r
      WHERE r.is_active = true
        AND r.country_code = v_country.code
        AND r.slug = lower(trim(p_location_slug))
      LIMIT 1;
      v_has_loc := FOUND;
    END IF;

    IF NOT v_has_loc THEN
      RETURN jsonb_build_object('found', false, 'status', 404, 'error', 'invalid_location');
    END IF;

    IF v_loc_type = 'city' THEN
      SELECT ARRAY(
        SELECT c.id FROM public.cities c
        WHERE c.is_active = true
          AND (c.id = v_loc_id OR c.metro_city_id = v_loc_id)
      ) INTO v_target_city_ids;
    END IF;
  END IF;

  IF NOT v_has_loc THEN
    v_page_level := 'country_category';
    v_canonical_path := '/l/' || v_country.slug || '/' || v_cat.slug;
  ELSIF NOT v_has_sub THEN
    v_page_level := 'location_category';
    v_canonical_path := '/l/' || v_country.slug || '/' || v_loc_slug || '/' || v_cat.slug;
  ELSE
    v_page_level := 'location_subcategory';
    v_canonical_path := '/l/' || v_country.slug || '/' || v_loc_slug || '/' || v_cat.slug || '/' || v_sub_slug;
  END IF;

  SELECT value INTO v_cfg FROM public.app_settings WHERE key = 'geo_seo_eligibility_config';
  IF v_cfg IS NOT NULL THEN
    v_min_listings := GREATEST(1, COALESCE((v_cfg->>'min_listings')::int, 3));
    v_min_sellers := GREATEST(1, COALESCE((v_cfg->>'min_distinct_sellers')::int, 1));
    v_min_sellers_loc_sub := GREATEST(v_min_sellers, COALESCE((v_cfg->>'min_distinct_sellers_location_subcategory')::int, 2));
    v_inc_country_cat := COALESCE((v_cfg->>'include_country_category')::boolean, true);
    v_inc_loc_cat := COALESCE((v_cfg->>'include_location_category')::boolean, true);
    v_inc_loc_sub := COALESCE((v_cfg->>'include_location_subcategory')::boolean, true);
  END IF;
  v_required_sellers := CASE WHEN v_page_level = 'location_subcategory' THEN v_min_sellers_loc_sub ELSE v_min_sellers END;

  WITH matched AS (
    SELECT DISTINCT ON (l.id)
      l.id,
      l.slug,
      l.title,
      l.amount,
      l.currency_code,
      l.price_unit,
      l.is_starting_price,
      l.city,
      l.state,
      l.location_country,
      l.seller_id,
      l.published_at,
      l.updated_at,
      l.quality_score,
      c.name AS canonical_city_name,
      mc.name AS metro_city_name,
      sf.display_name AS seller_name,
      sf.slug AS seller_slug,
      s.is_verified AS seller_verified,
      pm.storage_path AS primary_path,
      av.storage_path AS seller_avatar_path
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.cities c ON c.id = l.location_city_id AND c.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    LEFT JOIN public.regions r ON r.id = COALESCE(c.region_id, l.location_region_id) AND r.is_active = true
    LEFT JOIN LATERAL (
      SELECT ma.storage_path
      FROM public.listing_media lm
      JOIN public.media_assets ma ON ma.id = lm.media_id
      WHERE lm.listing_id = l.id AND lm.role = 'primary'
      ORDER BY lm.position ASC
      LIMIT 1
    ) pm ON true
    LEFT JOIN public.media_assets av ON av.id = sf.avatar_media_id
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND l.category_id = v_cat.id
      AND (NOT v_has_sub OR l.subcategory_id = v_sub_id)
      AND COALESCE(r.country_code, l.location_country) = v_country.code
      AND (
        NOT v_has_loc
        OR (v_loc_type = 'city' AND l.location_city_id = ANY(v_target_city_ids))
        OR (v_loc_type = 'region' AND COALESCE(c.region_id, l.location_region_id) = v_loc_id)
      )
      AND public.is_seller_discovery_eligible(l.seller_id, 'max_active_listings')
    ORDER BY l.id
  ),
  ordered AS (
    SELECT * FROM matched
    ORDER BY seller_verified DESC, COALESCE(quality_score, 6) DESC, published_at DESC NULLS LAST, id ASC
  )
  SELECT
    COUNT(*)::int,
    COUNT(DISTINCT seller_id)::int,
    MIN(amount) FILTER (WHERE amount IS NOT NULL AND amount > 0),
    MAX(amount) FILTER (WHERE amount IS NOT NULL AND amount > 0),
    (ARRAY_AGG(currency_code ORDER BY updated_at DESC) FILTER (WHERE currency_code IS NOT NULL))[1],
    COALESCE((
      SELECT jsonb_agg(to_jsonb(p))
      FROM (
        SELECT
          id, slug, title, amount, currency_code, price_unit, is_starting_price,
          COALESCE(canonical_city_name, city) AS city,
          metro_city_name,
          state,
          location_country AS country_code,
          seller_id, seller_name, seller_slug, seller_verified,
          primary_path, seller_avatar_path, published_at
        FROM ordered
        LIMIT v_limit OFFSET v_offset
      ) p
    ), '[]'::jsonb),
    COALESCE((
      SELECT jsonb_agg(to_jsonb(sh))
      FROM (
        SELECT
          seller_slug AS slug,
          seller_name AS display_name,
          bool_or(seller_verified) AS is_verified,
          MAX(seller_avatar_path) AS avatar_path,
          COUNT(*)::int AS item_count,
          MAX(COALESCE(canonical_city_name, city)) AS city
        FROM ordered
        WHERE seller_slug IS NOT NULL AND seller_name IS NOT NULL
        GROUP BY seller_slug, seller_name
        ORDER BY bool_or(seller_verified) DESC, COUNT(*) DESC
        LIMIT 6
      ) sh
    ), '[]'::jsonb)
  INTO
    v_total_count,
    v_distinct_sellers,
    v_min_amount,
    v_max_amount,
    v_currency_code,
    v_listings,
    v_showrooms
  FROM ordered;

  IF v_has_loc AND v_loc_type = 'region' AND v_total_count > 0 THEN
    SELECT EXISTS (
      SELECT 1
      FROM public.geo_seo_landing_stats s
      JOIN public.cities c ON c.id = s.location_entity_id
      WHERE s.location_entity_type = 'city'
        AND c.region_id = v_loc_id
        AND s.category_id = v_cat.id
        AND s.subcategory_id IS NOT DISTINCT FROM v_sub_id
        AND s.eligible_listing_count = v_total_count
    ) INTO v_is_redundant_region;
  END IF;

  IF v_country.is_discovery_enabled <> true THEN
    v_is_indexable := false;
    v_ineligible_reason := 'country_not_enabled';
  ELSIF v_total_count < v_min_listings THEN
    v_is_indexable := false;
    v_ineligible_reason := 'below_listing_threshold';
  ELSIF v_distinct_sellers < v_required_sellers THEN
    v_is_indexable := false;
    v_ineligible_reason := 'below_seller_threshold';
  ELSIF v_is_redundant_region THEN
    v_is_indexable := false;
    v_ineligible_reason := 'redundant_with_city_or_metro';
  ELSIF (v_page_level = 'country_category' AND NOT v_inc_country_cat)
     OR (v_page_level = 'location_category' AND NOT v_inc_loc_cat)
     OR (v_page_level = 'location_subcategory' AND NOT v_inc_loc_sub) THEN
    v_is_indexable := false;
    v_ineligible_reason := 'page_level_disabled';
  ELSE
    v_is_indexable := true;
    v_ineligible_reason := NULL;
  END IF;

  IF v_has_loc THEN
    SELECT COALESCE(jsonb_agg(to_jsonb(rs)), '[]'::jsonb) INTO v_related_subs
    FROM (
      SELECT
        s.canonical_path AS path,
        s.subcategory_name AS name,
        s.subcategory_slug AS slug,
        s.eligible_listing_count AS count
      FROM public.geo_seo_landing_stats s
      WHERE s.is_indexable = true
        AND s.page_level = 'location_subcategory'
        AND s.country_slug = v_country.slug
        AND s.location_slug = v_loc_slug
        AND s.category_id = v_cat.id
        AND (NOT v_has_sub OR s.subcategory_id <> v_sub_id)
      ORDER BY s.eligible_listing_count DESC, s.subcategory_name ASC
      LIMIT 12
    ) rs;
  END IF;

  SELECT COALESCE(jsonb_agg(to_jsonb(rl)), '[]'::jsonb) INTO v_related_locations
  FROM (
    SELECT
      s.canonical_path AS path,
      s.location_name AS name,
      s.location_slug AS slug,
      s.eligible_listing_count AS count
    FROM public.geo_seo_landing_stats s
    WHERE s.is_indexable = true
      AND s.country_slug = v_country.slug
      AND s.category_id = v_cat.id
      AND (
        (v_has_sub AND s.page_level = 'location_subcategory' AND s.subcategory_id = v_sub_id)
        OR (NOT v_has_sub AND s.page_level = 'location_category')
      )
      AND (NOT v_has_loc OR s.location_slug <> v_loc_slug)
    ORDER BY s.eligible_listing_count DESC, s.location_name ASC
    LIMIT 10
  ) rl;

  IF v_has_loc AND v_loc_metro_slug IS NOT NULL AND v_loc_metro_slug <> v_loc_slug THEN
    v_parent_links := v_parent_links || jsonb_build_array(jsonb_build_object(
      'label', CASE WHEN v_has_sub THEN v_sub_name || ' in ' || v_loc_metro_name ELSE v_cat.name || ' in ' || v_loc_metro_name END,
      'path', CASE WHEN v_has_sub THEN '/l/' || v_country.slug || '/' || v_loc_metro_slug || '/' || v_cat.slug || '/' || v_sub_slug ELSE '/l/' || v_country.slug || '/' || v_loc_metro_slug || '/' || v_cat.slug END
    ));
  END IF;

  IF v_has_loc THEN
    v_parent_links := v_parent_links || jsonb_build_array(jsonb_build_object(
      'label', v_cat.name || ' in ' || v_country.name,
      'path', '/l/' || v_country.slug || '/' || v_cat.slug
    ));
  END IF;

  v_parent_links := v_parent_links || jsonb_build_array(jsonb_build_object(
    'label', CASE WHEN v_has_sub THEN 'All ' || v_sub_name || ' on Zitro Market' ELSE 'All ' || v_cat.name || ' on Zitro Market' END,
    'path', CASE WHEN v_has_sub THEN '/c/' || v_cat.slug || '/' || v_sub_slug ELSE '/c/' || v_cat.slug END
  ));

  RETURN jsonb_build_object(
    'found', true,
    'status', 200,
    'page_level', v_page_level,
    'canonical_path', v_canonical_path,
    'country', jsonb_build_object(
      'code', v_country.code,
      'name', v_country.name,
      'slug', v_country.slug,
      'currency_code', v_country.currency_code,
      'is_discovery_enabled', v_country.is_discovery_enabled
    ),
    'location', CASE WHEN v_has_loc THEN jsonb_build_object(
      'entity_type', v_loc_type,
      'entity_id', v_loc_id,
      'name', v_loc_name,
      'slug', v_loc_slug,
      'latitude', v_loc_lat,
      'longitude', v_loc_lng,
      'region_name', v_loc_region_name,
      'region_slug', v_loc_region_slug,
      'metro_city_name', v_loc_metro_name,
      'metro_city_slug', v_loc_metro_slug
    ) ELSE NULL END,
    'category', jsonb_build_object('id', v_cat.id, 'name', v_cat.name, 'slug', v_cat.slug),
    'subcategory', CASE WHEN v_has_sub THEN jsonb_build_object('id', v_sub_id, 'name', v_sub_name, 'slug', v_sub_slug) ELSE NULL END,
    'eligibility', jsonb_build_object(
      'is_indexable', v_is_indexable,
      'ineligible_reason', v_ineligible_reason,
      'eligible_count', v_total_count,
      'distinct_sellers', v_distinct_sellers,
      'min_amount', v_min_amount,
      'max_amount', v_max_amount,
      'currency_code', v_currency_code,
      'threshold_min_listings', v_min_listings,
      'threshold_min_sellers', v_required_sellers
    ),
    'pagination', jsonb_build_object(
      'page', v_page,
      'limit', v_limit,
      'total', v_total_count,
      'has_more', (v_offset + v_limit) < v_total_count
    ),
    'listings', v_listings,
    'showrooms', v_showrooms,
    'related_subcategories', v_related_subs,
    'related_locations', v_related_locations,
    'parent_links', v_parent_links
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_discovery_feed_candidates_v2(
  p_mode text DEFAULT 'product'::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_viewer_city text DEFAULT NULL::text,
  p_viewer_state text DEFAULT NULL::text,
  p_viewer_country_code text DEFAULT NULL::text,
  p_viewer_lat numeric DEFAULT NULL::numeric,
  p_viewer_lng numeric DEFAULT NULL::numeric,
  p_limit integer DEFAULT 1500
)
RETURNS TABLE(entity_type text, id uuid, slug text, title text, description text, amount numeric, currency_code text, price_unit text, is_starting_price boolean, city text, state text, location_country text, category_id uuid, category_name text, category_slug text, subcategory_id uuid, subcategory_name text, subcategory_slug text, seller_id uuid, seller_name text, seller_slug text, seller_verified boolean, seller_avatar_path text, seller_plan_name text, seller_plan_icon_key text, primary_path text, quality_score integer, published_at timestamp with time zone, last_discovery_refresh_at timestamp with time zone, distance_km numeric, location_precision text, location_tier integer, is_explicit_match boolean)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
BEGIN
  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country LIMIT 1;
  END IF;

  IF lower(coalesce(p_mode, 'product')) = 'service' THEN
    RETURN QUERY
    WITH svc_base AS (
      SELECT
        'service'::text AS entity_type,
        sv.id, sv.slug, sv.title, sv.description, sv.starting_price AS amount,
        coalesce(sv.currency_code, 'NGN') AS currency_code, sv.price_unit, true AS is_starting_price,
        coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), ''), item_city.name, st_city.name) AS eff_city,
        coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        sv.category_id, c.name AS category_name, c.slug AS category_slug,
        sv.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS seller_avatar_path,
        (SELECT pl.name FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id = ss.plan_id WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1) AS seller_plan_name,
        (SELECT pl.icon_key FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id = ss.plan_id WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1) AS seller_plan_icon_key,
        (SELECT ma.storage_path FROM public.service_media sm JOIN public.media_assets ma ON ma.id = sm.media_id WHERE sm.service_id = sv.id ORDER BY sm.position ASC LIMIT 1) AS primary_path,
        coalesce(sv.quality_score, 6)::int AS quality_score,
        sv.published_at, sv.last_discovery_refresh_at,
        coalesce(sv.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(sv.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL AND coalesce(sv.location_precision, 'approximate_city') = 'exact_entity' THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL AND coalesce(st.location_precision, 'approximate_city') = 'exact_storefront' THEN 'exact_storefront'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent
      FROM public.services sv
      JOIN public.sellers s ON s.id = sv.seller_id
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = sv.category_id
      LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = sv.city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE sv.status = 'published'
        AND sv.quota_paused_at IS NULL
        AND s.status = 'active'
        AND public.seller_entitlement(s.id, 'max_active_services') > 0
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    svc_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE WHEN v_target_city IS NOT NULL AND public.geo_city_matches_target(b.eff_city_id, b.eff_city, v_target_city) THEN 1
        ELSE public.compute_location_tier(v_target_city, v_target_state, v_target_country, p_viewer_lat, p_viewer_lng, v_target_continent, b.eff_city, b.eff_state, b.eff_country, b.eff_lat, b.eff_lng, b.loc_precision, b.item_continent)
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(p_country_code))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR public.geo_city_matches_target(b.eff_city_id, b.eff_city, p_city))
        )) AS exp_match
      FROM svc_base b
    )
    SELECT r.entity_type, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit, r.is_starting_price, r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug, r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified, r.seller_avatar_path, r.seller_plan_name, r.seller_plan_icon_key, r.primary_path, r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM svc_ranked r
    ORDER BY r.exp_match DESC, r.calc_tier ASC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
    LIMIT least(greatest(coalesce(p_limit, 1500), 1), 3000);
  ELSE
    RETURN QUERY
    WITH prod_base AS (
      SELECT
        'product'::text AS entity_type,
        l.id, l.slug, l.title, l.description, l.amount,
        coalesce(l.currency_code, 'NGN') AS currency_code, l.price_unit, l.is_starting_price,
        coalesce(l.location_city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(l.city), ''), item_city.name, nullif(btrim(st.city), ''), st_city.name) AS eff_city,
        coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        l.category_id, c.name AS category_name, c.slug AS category_slug,
        l.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS seller_avatar_path,
        (SELECT pl.name FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id = ss.plan_id WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1) AS seller_plan_name,
        (SELECT pl.icon_key FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id = ss.plan_id WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now() ORDER BY ss.starts_at DESC LIMIT 1) AS seller_plan_icon_key,
        (SELECT ma.storage_path FROM public.listing_media lm JOIN public.media_assets ma ON ma.id = lm.media_id WHERE lm.listing_id = l.id ORDER BY (lm.role = 'primary') DESC, lm.position ASC LIMIT 1) AS primary_path,
        l.quality_score, l.published_at, l.last_discovery_refresh_at,
        coalesce(l.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(l.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL AND coalesce(l.location_precision, 'approximate_city') = 'exact_entity' THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL AND coalesce(st.location_precision, 'approximate_city') = 'exact_storefront' THEN 'exact_storefront'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND s.status = 'active'
        AND public.seller_entitlement(s.id, 'max_active_listings') > 0
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    prod_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE WHEN v_target_city IS NOT NULL AND public.geo_city_matches_target(b.eff_city_id, b.eff_city, v_target_city) THEN 1
        ELSE public.compute_location_tier(v_target_city, v_target_state, v_target_country, p_viewer_lat, p_viewer_lng, v_target_continent, b.eff_city, b.eff_state, b.eff_country, b.eff_lat, b.eff_lng, b.loc_precision, b.item_continent)
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(p_country_code))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR public.geo_city_matches_target(b.eff_city_id, b.eff_city, p_city))
        )) AS exp_match
      FROM prod_base b
    )
    SELECT r.entity_type, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit, r.is_starting_price, r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug, r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified, r.seller_avatar_path, r.seller_plan_name, r.seller_plan_icon_key, r.primary_path, r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM prod_ranked r
    ORDER BY r.exp_match DESC, r.calc_tier ASC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
    LIMIT least(greatest(coalesce(p_limit, 1500), 1), 3000);
  END IF;
END;
$function$;

-- Note: public.search_listings and public.search_directory remain SECURITY INVOKER with their existing
-- pg_trgm threshold GUC settings and automatically inherit quota_paused_at IS NULL via updated RLS.

CREATE OR REPLACE FUNCTION public.search_showrooms_v2(
  p_query text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_user_lat numeric DEFAULT NULL::numeric,
  p_user_lng numeric DEFAULT NULL::numeric,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0,
  p_viewer_city text DEFAULT NULL::text,
  p_viewer_state text DEFAULT NULL::text,
  p_viewer_country_code text DEFAULT NULL::text,
  p_expand_global boolean DEFAULT true
)
RETURNS TABLE(storefront_id uuid, seller_id uuid, display_name text, slug text, tagline text, bio text, city text, state text, country_code text, is_verified boolean, active_listings_count bigint, sample_categories text[], avatar_path text, cover_path text, score real, match_reason text, distance_km numeric, location_precision text, total_count bigint, location_tier integer, is_expanded_scope boolean)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
BEGIN
  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country;
  END IF;
  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;
  END IF;

  RETURN QUERY
  WITH showroom_inventory AS (
    SELECT
      u.seller_id,
      count(*) AS listing_count,
      array_agg(DISTINCT u.cat_name) AS categories,
      string_agg(lower(u.title || ' ' || u.cat_name), ' ') AS inventory_corpus
    FROM (
      SELECT l.seller_id, l.title, cat.name AS cat_name
      FROM public.listings l
      JOIN public.categories cat ON cat.id = l.category_id
      WHERE l.status = 'published' AND l.quota_paused_at IS NULL
      UNION ALL
      SELECT sv.seller_id, sv.title, cat.name AS cat_name
      FROM public.services sv
      JOIN public.categories cat ON cat.id = sv.category_id
      WHERE sv.status = 'published' AND sv.quota_paused_at IS NULL
    ) u
    GROUP BY u.seller_id
  ),
  candidates AS (
    SELECT
      st.id AS storefront_id, s.id AS seller_id, st.display_name, st.slug, st.tagline, st.bio, st.city, st.state,
      coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code))) AS eff_country,
      s.is_verified, coalesce(si.listing_count, 0) AS active_listings_count,
      (coalesce(si.categories, ARRAY[]::text[]))[1:4] AS sample_categories,
      (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS avatar_path,
      (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.cover_media_id) AS cover_path,
      coalesce(st.latitude, city_ref.latitude) AS effective_lat,
      coalesce(st.longitude, city_ref.longitude) AS effective_lng,
      CASE
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      lower(concat_ws(' ', st.display_name, st.tagline, st.bio, st.city, st.state, n.name, coalesce(si.inventory_corpus, ''))) AS corpus,
      st.updated_at
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.niches n ON n.id = s.niche_id
    JOIN showroom_inventory si ON si.seller_id = s.id AND si.listing_count > 0
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code)))
    WHERE s.status = 'active'
      AND (
        coalesce(public.seller_entitlement(s.id, 'max_active_listings'), 0) > 0
        OR coalesce(public.seller_entitlement(s.id, 'max_active_services'), 0) > 0
      )
      AND (
        nq IS NULL
        OR lower(st.display_name) = nq
        OR position(cleaned_q IN lower(st.display_name)) > 0
        OR cleaned_q <% lower(st.display_name)
        OR position(cleaned_q IN lower(n.name)) > 0
        OR (si.inventory_corpus IS NOT NULL AND position(cleaned_q IN si.inventory_corpus) > 0)
        OR (si.inventory_corpus IS NOT NULL AND cleaned_q <% si.inventory_corpus)
      )
  ),
  with_loc AS (
    SELECT
      c.*,
      CASE WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND c.effective_lat IS NOT NULL THEN
        round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(c.effective_lat - p_user_lat) / 2.0), 2) + cos(radians(p_user_lat)) * cos(radians(c.effective_lat)) * power(sin(radians(c.effective_lng - p_user_lng) / 2.0), 2)))))::numeric, 2)
      ELSE NULL END AS calc_distance_km,
      public.compute_location_tier(v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent, c.city, c.state, c.eff_country, c.effective_lat, c.effective_lng, c.loc_precision, c.item_continent) AS loc_tier,
      (NOT v_has_explicit OR (
        (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(c.eff_country, '')) = upper(btrim(p_country_code)))
        AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(c.state) = public.normalize_state_key(p_state))
        AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(c.city, '')) = lower(btrim(p_city)))
      )) AS explicit_loc_ok
    FROM candidates c
  ),
  has_exact AS (SELECT EXISTS(SELECT 1 FROM with_loc w WHERE w.explicit_loc_ok) AS any_exact),
  scored AS (
    SELECT
      w.*, (NOT w.explicit_loc_ok) AS expanded_flag,
      (
        CASE WHEN nq IS NULL THEN 10.0 + (w.active_listings_count * 0.5)
        ELSE
          (CASE WHEN lower(w.display_name) = nq OR lower(w.display_name) = cleaned_q THEN 35.0 ELSE 0.0 END) +
          (CASE WHEN position(cleaned_q IN lower(w.display_name)) > 0 THEN 20.0 ELSE 0.0 END) +
          (extensions.word_similarity(cleaned_q, w.corpus) * 22.0) +
          (least(w.active_listings_count, 20) * 0.5)
        END +
        (CASE WHEN w.is_verified THEN 2.0 ELSE 0.0 END) +
        (CASE w.loc_tier WHEN 1 THEN 22.0 WHEN 2 THEN 16.0 WHEN 3 THEN 12.0 WHEN 4 THEN 8.0 WHEN 5 THEN 3.0 ELSE 0.0 END) +
        (CASE WHEN w.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (w.calc_distance_km / 15.0))) ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN lower(w.display_name) = nq OR lower(w.display_name) = cleaned_q THEN 'exact_name'
        WHEN position(cleaned_q IN lower(w.display_name)) > 0 THEN 'phrase_name'
        WHEN position(cleaned_q IN w.corpus) > 0 THEN 'inventory_match'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE (NOT v_has_explicit) OR w.explicit_loc_ok OR (p_expand_global AND NOT he.any_exact)
  )
  SELECT x.storefront_id, x.seller_id, x.display_name, x.slug, x.tagline, x.bio, x.city, x.state, x.eff_country, x.is_verified, x.active_listings_count, x.sample_categories, x.avatar_path, x.cover_path, x.sc, x.reason, x.calc_distance_km, x.loc_precision, count(*) OVER () AS total_count, x.loc_tier, x.expanded_flag
  FROM scored x
  ORDER BY x.expanded_flag ASC, x.sc DESC, x.is_verified DESC, x.updated_at DESC, x.storefront_id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$function$;

-- =====================================================================
-- 10. INITIAL DETERMINISTIC BACKFILL & GEO STATS REFRESH
-- =====================================================================
DO $$
DECLARE
  v_sid uuid;
BEGIN
  FOR v_sid IN SELECT id FROM public.sellers LOOP
    PERFORM public.reconcile_seller_quota_states(v_sid);
  END LOOP;
  PERFORM public.refresh_geo_seo_landing_stats();
END $$;
