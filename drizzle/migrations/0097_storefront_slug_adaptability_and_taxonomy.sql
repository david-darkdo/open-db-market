-- 0097: Storefront slug adaptability with SEO-first preservation + Zitro taxonomy gap resolution
-- 1. Permanent slug redirect history table so unindexed storefront renames adapt URLs without 404s or loops.
-- 2. Update onboarding & showroom profile RPCs cleanly (drop prior overloads so PostgREST resolves one signature).
-- 3. Add verified missing building-materials catalogue families & specification options without duplicates.

CREATE TABLE IF NOT EXISTS public.storefront_slug_redirects (
  old_slug text PRIMARY KEY,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT storefront_slug_redirects_slug_chk CHECK (
    old_slug = public.slugify(old_slug) AND char_length(old_slug) >= 1 AND char_length(old_slug) <= 80
  )
);

CREATE INDEX IF NOT EXISTS idx_storefront_slug_redirects_seller
  ON public.storefront_slug_redirects (seller_id);

ALTER TABLE public.storefront_slug_redirects ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS storefront_slug_redirects_public_read ON public.storefront_slug_redirects;
CREATE POLICY storefront_slug_redirects_public_read
  ON public.storefront_slug_redirects
  FOR SELECT
  TO anon, authenticated
  USING (true);

REVOKE ALL ON TABLE public.storefront_slug_redirects FROM PUBLIC;
GRANT SELECT ON TABLE public.storefront_slug_redirects TO anon, authenticated;
GRANT ALL ON TABLE public.storefront_slug_redirects TO service_role;

-- Generate a clean, unique storefront slug that avoids collisions with both active storefronts
-- and active historical redirects belonging to other sellers.
CREATE OR REPLACE FUNCTION public.generate_unique_storefront_slug(
  p_name text,
  p_exclude_seller uuid DEFAULT NULL
) RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_base text;
  v_candidate text;
  v_suffix int := 0;
BEGIN
  v_base := left(public.slugify(p_name), 60);
  IF v_base IS NULL OR char_length(v_base) < 2 THEN
    v_base := 'seller';
  END IF;
  v_candidate := v_base;
  WHILE EXISTS (
    SELECT 1 FROM public.storefronts st
    WHERE st.slug = v_candidate
      AND (p_exclude_seller IS NULL OR st.seller_id <> p_exclude_seller)
  ) OR EXISTS (
    SELECT 1 FROM public.storefront_slug_redirects r
    WHERE r.old_slug = v_candidate
      AND (p_exclude_seller IS NULL OR r.seller_id <> p_exclude_seller)
  ) LOOP
    v_suffix := v_suffix + 1;
    v_candidate := left(v_base, 60 - length('-' || v_suffix::text)) || '-' || v_suffix::text;
  END LOOP;
  RETURN v_candidate;
END $function$;

REVOKE ALL ON FUNCTION public.generate_unique_storefront_slug(text, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.generate_unique_storefront_slug(text, uuid) TO authenticated, service_role;

-- Determine whether an existing public storefront slug should be preserved to protect indexing & backlinks.
CREATE OR REPLACE FUNCTION public.is_storefront_slug_established(
  p_seller uuid,
  p_slug text
) RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_has_submitted_index boolean := false;
  v_is_eligible boolean := false;
  v_has_public_history boolean := false;
BEGIN
  IF p_seller IS NULL OR p_slug IS NULL OR btrim(p_slug) = '' THEN
    RETURN false;
  END IF;

  IF public.is_showroom_discovery_eligible(p_seller) THEN
    RETURN true;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.seo_discovery_outbox o
    WHERE o.status = 'submitted'
      AND o.event_type IN ('published', 'updated', 'visibility_changed')
      AND (
        o.entity_id = p_seller
        OR o.canonical_url LIKE '%/s/' || p_slug
        OR o.canonical_url LIKE '%/s/' || p_slug || '/%'
      )
  ) INTO v_has_submitted_index;

  IF v_has_submitted_index THEN
    RETURN true;
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.storefronts st
    WHERE st.seller_id = p_seller
      AND st.created_at <= now() - interval '7 days'
      AND (
        EXISTS (SELECT 1 FROM public.listings l WHERE l.seller_id = p_seller AND l.status IN ('published', 'archived'))
        OR EXISTS (SELECT 1 FROM public.services sv WHERE sv.seller_id = p_seller AND sv.status IN ('published', 'archived'))
      )
  ) INTO v_has_public_history;

  RETURN coalesce(v_has_public_history, false);
END $function$;

REVOKE ALL ON FUNCTION public.is_storefront_slug_established(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_storefront_slug_established(uuid, text) TO authenticated, service_role;

-- Internal guarded helper to record non-looping 301 slug redirects when a storefront slug changes.
CREATE OR REPLACE FUNCTION public._record_storefront_slug_redirect(
  p_seller uuid,
  p_old_slug text,
  p_new_slug text
) RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_old text := public.slugify(p_old_slug);
  v_new text := public.slugify(p_new_slug);
BEGIN
  IF NOT (public.owns_seller(p_seller) OR public.is_admin() OR auth.uid() IS NULL) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;

  IF v_old IS NULL OR v_new IS NULL OR v_old = '' OR v_new = '' OR v_old = v_new THEN
    RETURN false;
  END IF;

  -- Prevent redirect loops if a seller reverts to an older slug or moves through chain targets.
  DELETE FROM public.storefront_slug_redirects
  WHERE old_slug = v_new AND seller_id = p_seller;

  INSERT INTO public.storefront_slug_redirects (old_slug, seller_id)
  VALUES (v_old, p_seller)
  ON CONFLICT (old_slug) DO NOTHING;

  RETURN FOUND;
END $function$;

REVOKE ALL ON FUNCTION public._record_storefront_slug_redirect(uuid, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._record_storefront_slug_redirect(uuid, text, text) TO service_role;

-- Ensure listings reindex when storefront slug changes in addition to display_name/location changes.
CREATE OR REPLACE FUNCTION public.storefront_reindex()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF new.display_name IS DISTINCT FROM old.display_name
     OR new.slug IS DISTINCT FROM old.slug
     OR new.city IS DISTINCT FROM old.city
     OR new.state IS DISTINCT FROM old.state THEN
    UPDATE public.listings SET updated_at = now() WHERE seller_id = new.seller_id;
  END IF;
  RETURN NULL;
END $function$;

-- Reserve historical redirected slugs during seller onboarding and custom slug registration.
CREATE OR REPLACE FUNCTION public.onboard_seller(
  p_mode public.seller_mode,
  p_niche_id uuid,
  p_display_name text,
  p_whatsapp text,
  p_city text,
  p_state text,
  p_tagline text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $function$
DECLARE
  sid uuid;
  candidate text;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF EXISTS (SELECT 1 FROM public.sellers WHERE owner_id = auth.uid()) THEN
    RAISE EXCEPTION 'ALREADY_SELLER: this account already has a seller identity';
  END IF;
  INSERT INTO public.sellers (owner_id, mode, niche_id, whatsapp_e164)
  VALUES (auth.uid(), p_mode, p_niche_id, p_whatsapp)
  RETURNING id INTO sid;

  candidate := public.generate_unique_storefront_slug(p_display_name, NULL);

  INSERT INTO public.storefronts (seller_id, display_name, slug, city, state, tagline)
  VALUES (sid, p_display_name, candidate, p_city, p_state, p_tagline);
  RETURN sid;
END $function$;

CREATE OR REPLACE FUNCTION public.create_seller_identity(
  p_mode public.seller_mode,
  p_niche_id uuid,
  p_identity text,
  p_display_name text,
  p_slug text,
  p_whatsapp text,
  p_city text,
  p_state text,
  p_tagline text DEFAULT NULL,
  p_bio text DEFAULT NULL
) RETURNS uuid
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  sid uuid;
  s text := public.slugify(p_slug);
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
  IF EXISTS (SELECT 1 FROM public.sellers WHERE owner_id = auth.uid()) THEN
    RAISE EXCEPTION 'ALREADY_SELLER: this account already has a seller identity';
  END IF;
  IF p_identity NOT IN ('personal', 'business') THEN RAISE EXCEPTION 'INVALID_FIELD: identity'; END IF;
  IF char_length(btrim(coalesce(p_display_name, ''))) < 2 OR char_length(p_display_name) > 80 THEN
    RAISE EXCEPTION 'INVALID_FIELD: display_name';
  END IF;
  IF s IS NULL OR char_length(s) < 3 OR char_length(s) > 60 THEN
    RAISE EXCEPTION 'INVALID_FIELD: slug';
  END IF;
  IF EXISTS (SELECT 1 FROM public.storefronts WHERE slug = s)
     OR EXISTS (SELECT 1 FROM public.storefront_slug_redirects WHERE old_slug = s) THEN
    RAISE EXCEPTION 'SLUG_TAKEN: that showroom link is taken';
  END IF;
  IF p_whatsapp !~ '^\+[1-9][0-9]{7,14}$' THEN RAISE EXCEPTION 'INVALID_FIELD: whatsapp'; END IF;
  IF btrim(coalesce(p_city, '')) = '' OR btrim(coalesce(p_state, '')) = '' THEN
    RAISE EXCEPTION 'INVALID_FIELD: location';
  END IF;

  INSERT INTO public.sellers (owner_id, mode, niche_id, whatsapp_e164)
  VALUES (auth.uid(), p_mode, p_niche_id, p_whatsapp)
  RETURNING id INTO sid;

  INSERT INTO public.storefronts (seller_id, display_name, slug, city, state, tagline, bio, identity_type)
  VALUES (
    sid,
    btrim(p_display_name),
    s,
    btrim(p_city),
    p_state,
    nullif(btrim(coalesce(p_tagline, '')), ''),
    nullif(btrim(coalesce(p_bio, '')), ''),
    p_identity
  );
  RETURN sid;
END $function$;

-- Drop prior ambiguous overloads of update_showroom_profile before creating single canonical RPC.
DROP FUNCTION IF EXISTS public.update_showroom_profile(uuid, text, text, text, text, uuid, uuid);
DROP FUNCTION IF EXISTS public.update_showroom_profile(uuid, text, text, text, text, uuid, uuid, text);

CREATE OR REPLACE FUNCTION public.update_showroom_profile(
  p_seller uuid,
  p_name text,
  p_bio text,
  p_whatsapp text,
  p_country text,
  p_city uuid DEFAULT NULL,
  p_region uuid DEFAULT NULL,
  p_call_phone text DEFAULT NULL,
  p_adapt_slug boolean DEFAULT true
) RETURNS jsonb
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_region_id uuid;
  v_city_region_id uuid;
  v_city_country text;
  v_clean_name text := btrim(coalesce(p_name, ''));
  v_prev_name text;
  v_prev_slug text;
  v_next_slug text;
  v_established boolean := false;
  v_slug_changed boolean := false;
  v_slug_preserved boolean := false;
  v_redirect_created boolean := false;
BEGIN
  IF NOT public.owns_seller(p_seller) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;
  IF p_whatsapp !~ '^\+[1-9][0-9]{7,14}$' OR v_clean_name = '' THEN
    RAISE EXCEPTION 'INVALID_PROFILE';
  END IF;
  IF p_call_phone IS NOT NULL AND p_call_phone !~ '^\+[1-9][0-9]{7,14}$' THEN
    RAISE EXCEPTION 'INVALID_CALL_PHONE';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.countries WHERE code = p_country AND is_active) THEN
    RAISE EXCEPTION 'INVALID_COUNTRY';
  END IF;
  IF p_region IS NOT NULL THEN
    SELECT r.id INTO v_region_id FROM public.regions r WHERE r.id = p_region AND r.country_code = p_country;
    IF NOT FOUND THEN RAISE EXCEPTION 'REGION_COUNTRY_MISMATCH'; END IF;
  END IF;
  IF p_city IS NOT NULL THEN
    SELECT c.region_id, r.country_code INTO v_city_region_id, v_city_country
    FROM public.cities c JOIN public.regions r ON r.id = c.region_id WHERE c.id = p_city;
    IF NOT FOUND OR v_city_country <> p_country THEN RAISE EXCEPTION 'CITY_COUNTRY_MISMATCH'; END IF;
    IF v_region_id IS NOT NULL AND v_city_region_id <> v_region_id THEN RAISE EXCEPTION 'CITY_REGION_MISMATCH'; END IF;
    v_region_id := v_city_region_id;
  END IF;

  SELECT st.display_name, st.slug
  INTO v_prev_name, v_prev_slug
  FROM public.storefronts st
  WHERE st.seller_id = p_seller
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'STOREFRONT_NOT_FOUND';
  END IF;

  v_next_slug := v_prev_slug;

  IF coalesce(p_adapt_slug, true) AND lower(v_clean_name) IS DISTINCT FROM lower(btrim(coalesce(v_prev_name, ''))) THEN
    v_established := public.is_storefront_slug_established(p_seller, v_prev_slug);
    IF v_established THEN
      v_slug_preserved := true;
    ELSE
      v_next_slug := public.generate_unique_storefront_slug(v_clean_name, p_seller);
      IF v_next_slug IS DISTINCT FROM v_prev_slug THEN
        v_redirect_created := public._record_storefront_slug_redirect(p_seller, v_prev_slug, v_next_slug);
        v_slug_changed := true;
      END IF;
    END IF;
  END IF;

  UPDATE public.sellers
  SET whatsapp_e164 = p_whatsapp,
      call_phone_e164 = p_call_phone,
      country_code = p_country,
      region_id = COALESCE(v_region_id, CASE WHEN p_city IS NULL AND p_region IS NULL THEN region_id ELSE v_region_id END),
      city_id = COALESCE(p_city, city_id)
  WHERE id = p_seller;

  UPDATE public.storefronts
  SET display_name = v_clean_name,
      slug = v_next_slug,
      bio = p_bio,
      country_code = p_country,
      region_id = v_region_id,
      city_id = p_city,
      city = CASE WHEN p_city IS NULL THEN NULL ELSE city END,
      state = CASE WHEN p_city IS NULL AND v_region_id IS NULL THEN NULL ELSE state END
  WHERE seller_id = p_seller;

  RETURN jsonb_build_object(
    'seller_id', p_seller,
    'display_name', v_clean_name,
    'previous_slug', v_prev_slug,
    'slug', v_next_slug,
    'slug_changed', v_slug_changed,
    'slug_preserved_for_seo', v_slug_preserved,
    'redirect_created', v_redirect_created
  );
END $function$;

REVOKE ALL ON FUNCTION public.update_showroom_profile(uuid, text, text, text, text, uuid, uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_showroom_profile(uuid, text, text, text, text, uuid, uuid, text, boolean) TO authenticated;

-- Explicit slug migration helper for owners/admins: preserves existing indexed URL via permanent redirect
-- unless SEO preservation is requested without override.
CREATE OR REPLACE FUNCTION public.rename_storefront_slug_with_redirect(
  p_seller uuid,
  p_new_slug_source text,
  p_force_established boolean DEFAULT false
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_prev_slug text;
  v_next_slug text;
  v_established boolean;
  v_redirect_created boolean := false;
BEGIN
  IF NOT (public.owns_seller(p_seller) OR public.is_admin() OR auth.uid() IS NULL) THEN
    RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE = '42501';
  END IF;

  SELECT st.slug INTO v_prev_slug
  FROM public.storefronts st
  WHERE st.seller_id = p_seller
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'STOREFRONT_NOT_FOUND';
  END IF;

  v_established := public.is_storefront_slug_established(p_seller, v_prev_slug);
  IF v_established AND NOT coalesce(p_force_established, false) THEN
    RETURN jsonb_build_object(
      'seller_id', p_seller,
      'previous_slug', v_prev_slug,
      'slug', v_prev_slug,
      'slug_changed', false,
      'slug_preserved_for_seo', true,
      'redirect_created', false
    );
  END IF;

  v_next_slug := public.generate_unique_storefront_slug(p_new_slug_source, p_seller);
  IF v_next_slug = v_prev_slug THEN
    RETURN jsonb_build_object(
      'seller_id', p_seller,
      'previous_slug', v_prev_slug,
      'slug', v_prev_slug,
      'slug_changed', false,
      'slug_preserved_for_seo', false,
      'redirect_created', false
    );
  END IF;

  v_redirect_created := public._record_storefront_slug_redirect(p_seller, v_prev_slug, v_next_slug);

  UPDATE public.storefronts
  SET slug = v_next_slug
  WHERE seller_id = p_seller;

  RETURN jsonb_build_object(
    'seller_id', p_seller,
    'previous_slug', v_prev_slug,
    'slug', v_next_slug,
    'slug_changed', true,
    'slug_preserved_for_seo', false,
    'redirect_created', v_redirect_created
  );
END $function$;

REVOKE ALL ON FUNCTION public.rename_storefront_slug_with_redirect(uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rename_storefront_slug_with_redirect(uuid, text, boolean) TO authenticated, service_role;

-- =====================================================================
-- 2. Verified Zitro Taxonomy Gaps & Naming Fixes (non-duplicative)
-- =====================================================================

-- Add Wall-Mounted Wash Basins under Sanitary Ware & Bathrooms -> Wash Basins & Vanities
INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, is_active, sort_order)
SELECT
  '70db7f5e-f0eb-4599-a790-135c63ea69b5'::uuid,
  '91c6e0d0-2544-475f-b831-289ee3bdb1a5'::uuid,
  'Wall-Mounted Wash Basins',
  'wall-mounted-wash-basins',
  true,
  35
WHERE NOT EXISTS (
  SELECT 1 FROM public.catalogue_families
  WHERE category_id = '70db7f5e-f0eb-4599-a790-135c63ea69b5'::uuid
    AND slug = 'wall-mounted-wash-basins'
);

-- Add Exposed & Concealed Shower Mixers under Sanitary Ware & Bathrooms -> Rain Showers & Mixers
INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, is_active, sort_order)
SELECT
  '70db7f5e-f0eb-4599-a790-135c63ea69b5'::uuid,
  '02c97ed3-e877-4f7c-9780-bea5aa782ba7'::uuid,
  'Exposed & Concealed Shower Mixers',
  'exposed-concealed-shower-mixers',
  true,
  42
WHERE NOT EXISTS (
  SELECT 1 FROM public.catalogue_families
  WHERE category_id = '70db7f5e-f0eb-4599-a790-135c63ea69b5'::uuid
    AND slug = 'exposed-concealed-shower-mixers'
);

-- Add Bulletproof & Armored Security Doors under Doors & Entryways -> Armored Security Doors
INSERT INTO public.catalogue_families (category_id, subcategory_id, name, slug, is_active, sort_order)
SELECT
  '54b20531-ec59-4dfd-a329-d42e690ae717'::uuid,
  '5c58e6ca-69c5-4644-9a5e-5bd32161ebcb'::uuid,
  'Bulletproof & Armored Security Doors',
  'bulletproof-armored-security-doors',
  true,
  15
WHERE NOT EXISTS (
  SELECT 1 FROM public.catalogue_families
  WHERE category_id = '54b20531-ec59-4dfd-a329-d42e690ae717'::uuid
    AND slug = 'bulletproof-armored-security-doors'
);

-- Fix human-readable display typos while preserving existing URL slugs
UPDATE public.catalogue_families
SET name = 'Single Bowl Sink'
WHERE id = '23e98b32-a11b-43f9-a54b-78bb6138eade'::uuid
  AND name IS DISTINCT FROM 'Single Bowl Sink';

UPDATE public.catalogue_families
SET name = 'Triple Bowl Sink'
WHERE id = '136a8c62-1dfd-4445-bae6-25224635f8a5'::uuid
  AND name IS DISTINCT FROM 'Triple Bowl Sink';

-- Add missing 70 x 140 cm tile options cleanly as supersets (preserving existing options)
UPDATE public.attribute_definitions
SET options = array_append(options, '70x140')
WHERE id = '6082572d-23b0-4884-ae08-7546b812bffb'::uuid
  AND NOT ('70x140' = ANY(coalesce(options, ARRAY[]::text[])));

UPDATE public.attribute_definitions
SET options = array_append(options, '70 x 140 cm')
WHERE id = 'ed1f520b-b456-4f0c-b5ab-c0a0d0eee041'::uuid
  AND NOT ('70 x 140 cm' = ANY(coalesce(options, ARRAY[]::text[])));

-- Add missing >1500mm door width options cleanly as supersets
UPDATE public.attribute_definitions
SET options = options || ARRAY['6 ft Double Leaf (1800mm)']::text[]
WHERE id = '0f956544-1fe5-46f1-b9f6-8ecba6140ab0'::uuid
  AND NOT ('6 ft Double Leaf (1800mm)' = ANY(coalesce(options, ARRAY[]::text[])));

UPDATE public.attribute_definitions
SET options = options || ARRAY['7 ft Double Leaf (2100mm)']::text[]
WHERE id = '0f956544-1fe5-46f1-b9f6-8ecba6140ab0'::uuid
  AND NOT ('7 ft Double Leaf (2100mm)' = ANY(coalesce(options, ARRAY[]::text[])));

UPDATE public.attribute_definitions
SET options = options || ARRAY['Custom / Oversized (>1500mm)']::text[]
WHERE id = '0f956544-1fe5-46f1-b9f6-8ecba6140ab0'::uuid
  AND NOT ('Custom / Oversized (>1500mm)' = ANY(coalesce(options, ARRAY[]::text[])));
