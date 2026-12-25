-- Migration 0133: Feed/Search Latency & Egress Optimization, Geo Index Repair,
-- Paid Distribution Lifecycle Parity, Search Relevance-Before-Paid Ordering,
-- Background Cron/Trigger Hardening, and 4-Niche Catalogue Close-Out.

BEGIN;

-- ============================================================================
-- 1. Functional Geo Indexes (Eliminate 25,381-row Seq Scans in feed/search/edge)
-- ============================================================================
CREATE INDEX IF NOT EXISTS idx_cities_geo_slug_active
  ON public.cities (public.geo_slugify(name))
  WHERE is_active = true;

CREATE INDEX IF NOT EXISTS idx_regions_geo_slug_active
  ON public.regions (public.geo_slugify(name))
  WHERE is_active = true;

CREATE INDEX IF NOT EXISTS idx_geo_localities_geo_slug_active
  ON public.geo_localities (public.geo_slugify(name))
  WHERE is_active = true;

CREATE INDEX IF NOT EXISTS idx_listing_likes_listing_id
  ON public.listing_likes (listing_id);

CREATE INDEX IF NOT EXISTS idx_promotion_click_events_session_entity_recent
  ON public.promotion_click_events (session_id, status, created_at DESC)
  WHERE status = 'charged';

-- ============================================================================
-- 2. Tighten Integrity Guard + Clean 4-Niche Null-Sub Family Assignments
-- ============================================================================
CREATE OR REPLACE FUNCTION public.attribute_definition_integrity()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_widening_numeric boolean := false;
  v_relaxing_required boolean := false;
  v_migration_repair boolean := (
    auth.uid() IS NULL
    AND (current_user IN ('postgres', 'supabase_admin') OR coalesce(auth.role(), '') = 'service_role')
    AND coalesce(current_setting('app.admin_taxonomy_repair', true), '') = 'true'
  );
BEGIN
  IF TG_OP = 'DELETE' AND EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.attribute_id = OLD.id) THEN
    RAISE EXCEPTION 'PUBLISHED_INTEGRITY: archive affected products before deleting specifications in use';
  END IF;

  IF v_migration_repair THEN
    IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
    RETURN NEW;
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.listings l
    WHERE l.status = 'published'
      AND (l.category_id = OLD.category_id OR (TG_OP = 'UPDATE' AND l.category_id = NEW.category_id))
  ) THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'PUBLISHED_INTEGRITY: archive affected products before deleting specifications';
    END IF;

    v_widening_numeric := (
      OLD.data_type IN ('number', 'decimal', 'measurement')
      AND NEW.data_type IN ('decimal', 'measurement')
    );
    v_relaxing_required := (OLD.is_required = true AND NEW.is_required = false);

    IF (
      (
        to_jsonb(NEW)
        - 'label'
        - 'description'
        - 'help_text'
        - 'sort_order'
        - 'updated_at'
        - 'is_filterable'
        - 'is_searchable'
        - 'min_value'
        - 'max_value'
        - 'validation'
        - 'options'
        - CASE WHEN v_relaxing_required THEN 'is_required' ELSE '' END
        - CASE WHEN v_widening_numeric THEN 'data_type' ELSE '' END
        - CASE WHEN v_widening_numeric THEN 'unit' ELSE '' END
      )
      IS DISTINCT FROM
      (
        to_jsonb(OLD)
        - 'label'
        - 'description'
        - 'help_text'
        - 'sort_order'
        - 'updated_at'
        - 'is_filterable'
        - 'is_searchable'
        - 'min_value'
        - 'max_value'
        - 'validation'
        - 'options'
        - CASE WHEN v_relaxing_required THEN 'is_required' ELSE '' END
        - CASE WHEN v_widening_numeric THEN 'data_type' ELSE '' END
        - CASE WHEN v_widening_numeric THEN 'unit' ELSE '' END
      )
    ) OR NOT (
      (OLD.min_value IS NULL OR NEW.min_value IS NULL OR NEW.min_value <= OLD.min_value)
      AND (OLD.max_value IS NULL OR NEW.max_value IS NULL OR NEW.max_value >= OLD.max_value)
      AND (NEW.validation = OLD.validation OR NEW.validation = '{}'::jsonb)
      AND (
        NEW.options IS NOT DISTINCT FROM OLD.options
        OR (OLD.options IS NOT NULL AND to_jsonb(NEW.options) @> to_jsonb(OLD.options))
      )
    ) THEN
      RAISE EXCEPTION 'PUBLISHED_INTEGRITY: archive affected products before changing specification rules';
    END IF;
  END IF;

  IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
  RETURN NEW;
END $function$;

-- Attach the 3 unambiguous single-subcategory families (preserving IDs & all listing references);
-- intentionally cross-subcategory families (Double Leaf, Flush & Panel, Single Leaf, Interior Emulsion,
-- Basin Mixers & Accessories, Monarch Bespoke Senator Line, Ankara/Lace/George) & legacy compat rows remain NULL.
UPDATE public.catalogue_families
SET subcategory_id = 'd1560e38-3fc3-4097-904a-560891bb7b16' -- Floor Tiles
WHERE id IN (
  '621ace70-b7d5-4f23-a0fb-438ac644ae4e', -- Royal Carrara Marble Collection (all listings in Floor Tiles)
  'f7f90c88-1fdb-40e6-9bc1-563891254273'  -- Spanish Travertine Series (all listings in Floor Tiles)
) AND subcategory_id IS NULL;

UPDATE public.catalogue_families
SET subcategory_id = '91c6e0d0-2544-475f-b831-289ee3bdb1a5' -- Wash Basins & Vanities
WHERE id = '18923a2d-a140-4462-bbd8-59a68519bf53' -- Executive Matte Black Bath Suite (all listings in Wash Basins & Vanities)
  AND subcategory_id IS NULL;

-- ============================================================================
-- 3. Search Vector Weight Separation (Demote Storefront Names from 'B' -> 'D')
-- ============================================================================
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
  missing text; img_count int; attrs_txt text;
  becoming_published boolean;
BEGIN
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

  IF tg_op = 'UPDATE'
     AND coalesce(current_setting('app.in_media_touch', true), '') = 'true'
     AND new.status = old.status
     AND new.title = old.title
     AND new.seller_id = old.seller_id THEN
    SELECT count(*) INTO img_count FROM public.listing_media WHERE listing_id = new.id;
    new.quality_score := least(
      10,
      (CASE WHEN char_length(coalesce(new.description, '')) >= 80 THEN 3 ELSE 0 END)
      + least(img_count, 4)
      + (CASE WHEN EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.listing_id = new.id) THEN 3 ELSE 0 END)
    );
    new.updated_at := now();
    RETURN new;
  END IF;

  IF tg_op = 'UPDATE'
     AND NOT admin
     AND coalesce(current_setting('app.in_quota_reconciliation', true), '') <> 'true'
     AND coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true'
     AND (
       new.quota_paused_at IS DISTINCT FROM old.quota_paused_at
       OR new.quota_pause_reason IS DISTINCT FROM old.quota_pause_reason
     ) THEN
    RAISE EXCEPTION 'FORBIDDEN: listing visibility state is system-managed.';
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

  IF new.status <> 'published' THEN
    new.quota_paused_at := NULL;
    new.quota_pause_reason := NULL;
  END IF;

  IF coalesce(current_setting('app.in_atomic_listing_save', true), '') = 'true' THEN
    new.updated_at := now();
    RETURN new;
  END IF;

  IF new.status = 'published' THEN
    IF tg_op = 'INSERT' THEN RAISE EXCEPTION 'PUBLISH_REQUIRES_DRAFT: save as draft and add media first'; END IF;
    IF s.status <> 'active' THEN RAISE EXCEPTION 'SELLER_SUSPENDED: seller is not active'; END IF;
    IF s.mode = 'product' AND new.price_ngn IS NULL THEN RAISE EXCEPTION 'MISSING_FIELDS: price'; END IF;
    IF (coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true')
       AND (becoming_published OR (auth.uid() IS NOT NULL AND (new.category_id IS DISTINCT FROM old.category_id OR new.subcategory_id IS DISTINCT FROM old.subcategory_id OR new.catalogue_family_id IS DISTINCT FROM old.catalogue_family_id))) THEN
      SELECT string_agg(a.key, ',' ORDER BY a.sort_order) INTO missing
        FROM public.attribute_definitions a
        WHERE a.is_required AND a.is_active
          AND (
            (new.catalogue_family_id IS NOT NULL AND a.family_id = new.catalogue_family_id AND (a.category_id IS NULL OR a.category_id = new.category_id))
            OR (
              a.family_id IS NULL
              AND a.category_id = new.category_id
              AND (a.subcategory_id IS NULL OR a.subcategory_id = new.subcategory_id)
              AND (
                new.catalogue_family_id IS NULL
                OR NOT EXISTS (
                  SELECT 1 FROM public.attribute_definitions ov
                  WHERE ov.family_id = new.catalogue_family_id AND ov.is_active AND ov.key = a.key
                )
              )
            )
          )
          AND NOT EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.listing_id = new.id AND v.attribute_id = a.id);
      IF missing IS NOT NULL THEN RAISE EXCEPTION 'MISSING_ATTRIBUTES: %', missing; END IF;
      IF NOT EXISTS (SELECT 1 FROM public.listing_media lm JOIN public.media_assets m ON m.id = lm.media_id WHERE lm.listing_id = new.id AND lm.role = 'primary' AND m.kind = 'image') THEN
        RAISE EXCEPTION 'MISSING_PRIMARY_IMAGE: a primary image is required';
      END IF;
    END IF;

    IF becoming_published THEN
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
  -- Index storefront name at weight 'D' so seller branding remains searchable without hijacking product relevance.
  new.search_tsv :=
      setweight(to_tsvector('english', coalesce(new.title,'')), 'A')
   || setweight(to_tsvector('english', concat_ws(' ', cat_name, sub_name, niche_name)), 'B')
   || setweight(to_tsvector('english', concat_ws(' ', attrs_txt, new.city, new.state)), 'C')
   || setweight(to_tsvector('simple', coalesce(store_name,'')), 'D')
   || setweight(to_tsvector('english', coalesce(new.description,'')), 'D');
  new.updated_at := now();

  IF tg_op = 'UPDATE' AND new.status <> old.status AND auth.uid() IS NOT NULL AND s.owner_id <> auth.uid() THEN
    PERFORM public.write_audit('listing.status', 'listing', new.id, jsonb_build_object('from', old.status, 'to', new.status, 'note', new.moderation_note));
  END IF;
  RETURN new;
END;
$function$;

CREATE OR REPLACE FUNCTION public.catalogue_search_enrichment()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_cat_family text;
  v_prod_family text;
  v_store_slug text;
  v_cat_slug text;
  v_sub_slug text;
  v_dims text;
  v_aliases text;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
    OR coalesce(current_setting('app.in_media_touch', true), '') = 'true'
    OR coalesce(current_setting('app.in_atomic_listing_save', true), '') = 'true'
  ) THEN
    RETURN NEW;
  END IF;

  SELECT name INTO v_cat_family FROM public.catalogue_families WHERE id = NEW.catalogue_family_id;
  SELECT name INTO v_prod_family FROM public.product_families WHERE id = NEW.family_id;
  SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = NEW.seller_id;
  SELECT slug INTO v_cat_slug FROM public.categories WHERE id = NEW.category_id;
  IF NEW.subcategory_id IS NOT NULL THEN
    SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = NEW.subcategory_id;
  END IF;

  v_aliases := public.resolve_catalogue_entity_aliases(NEW.category_id, NEW.subcategory_id, NEW.catalogue_family_id);
  v_dims := public.extract_normalized_dimensions(concat_ws(' ', NEW.title, NEW.description, NEW.search_text));

  NEW.search_text := lower(concat_ws(
    ' ',
    NEW.search_text,
    NEW.description,
    v_cat_family,
    v_prod_family,
    v_aliases,
    v_store_slug,
    replace(coalesce(v_store_slug, ''), '-', ' '),
    replace(coalesce(v_cat_slug, ''), '-', ' '),
    replace(coalesce(v_sub_slug, ''), '-', ' '),
    NEW.origin_country,
    array_to_string(NEW.ships_to, ' '),
    v_dims
  ));

  NEW.search_tsv := NEW.search_tsv
    || setweight(to_tsvector('simple', coalesce(v_dims, '')), 'A')
    || setweight(to_tsvector('english', concat_ws(' ', v_cat_family, v_prod_family)), 'B')
    || setweight(to_tsvector('english', coalesce(v_aliases, '')), 'C')
    || setweight(to_tsvector('simple', concat_ws(' ', NEW.description, replace(coalesce(v_store_slug, ''), '-', ' '), NEW.origin_country, array_to_string(NEW.ships_to, ' '))), 'D');

  RETURN NEW;
END;
$function$;

-- Rebuild search_tsv on all listings cleanly under admin repair flag so storefront tokens are weight 'D'
DO $$
BEGIN
  PERFORM set_config('app.admin_taxonomy_repair', 'true', true);
  UPDATE public.listings SET updated_at = updated_at WHERE status = 'published';
  PERFORM set_config('app.admin_taxonomy_repair', 'false', true);
END $$;

-- ============================================================================
-- 4. Index-First Canonical Location Resolution (<2ms vs 94–501ms)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.resolve_canonical_location_v1(
  p_country_slug text DEFAULT NULL::text,
  p_location_slug text DEFAULT NULL::text,
  p_query text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_entity_type text DEFAULT NULL::text
)
 RETURNS TABLE(
   entity_type text, entity_id text, country_code text, country_name text, country_slug text,
   region_id uuid, region_name text, region_slug text,
   city_id uuid, city_name text, city_slug text,
   metro_city_id uuid, metro_city_name text, metro_city_slug text,
   locality_id uuid, locality_name text, locality_slug text,
   display_label text, latitude double precision, longitude double precision,
   location_precision text, aliases text[]
 )
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_country_code text := NULL;
  v_country_name text := NULL;
  v_country_slug text := NULL;
  v_country_lat double precision := NULL;
  v_country_lng double precision := NULL;
  v_country_aliases text[] := ARRAY[]::text[];
  v_has_country boolean := false;
  v_norm_country text := NULLIF(public.geo_slugify(COALESCE(p_country_slug, '')), '');
  v_norm_loc text := NULLIF(public.geo_slugify(COALESCE(p_location_slug, p_query, '')), '');
  v_cc text := NULLIF(upper(trim(COALESCE(p_country_code, ''))), '');
  v_rec RECORD;
  v_found boolean := false;
BEGIN
  IF v_cc IS NOT NULL THEN
    SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
    INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
    FROM public.countries c WHERE c.code = v_cc AND c.is_active = true LIMIT 1;
    v_has_country := FOUND;
  ELSIF v_norm_country IS NOT NULL THEN
    SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
    INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
    FROM public.countries c
    WHERE c.is_active = true
      AND (c.slug = v_norm_country OR lower(c.code) = v_norm_country)
    LIMIT 1;
    v_has_country := FOUND;

    IF NOT v_has_country THEN
      SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
      INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
      FROM public.geo_aliases ga
      JOIN public.countries c ON c.code = ga.country_code AND c.is_active = true
      WHERE ga.entity_type = 'country' AND ga.alias_norm = v_norm_country
      LIMIT 1;
      v_has_country := FOUND;
    END IF;
  END IF;

  IF (v_cc IS NOT NULL OR v_norm_country IS NOT NULL) AND NOT v_has_country THEN
    RETURN;
  END IF;

  IF v_norm_loc IS NULL THEN
    IF v_has_country THEN
      RETURN QUERY SELECT
        'country'::text, v_country_code, v_country_code, v_country_name, v_country_slug,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        v_country_name, v_country_lat, v_country_lng,
        'approximate_country'::text, v_country_aliases;
    END IF;
    RETURN;
  END IF;

  -- Case B: City resolution (split indexed probes avoid OR seq scans on 25k cities)
  IF p_entity_type IS NULL OR p_entity_type = 'city' THEN
    SELECT
      c.id AS cid, c.name AS cname, c.slug AS cslug, c.latitude AS clat, c.longitude AS clng, COALESCE(c.aliases, ARRAY[]::text[]) AS caliases,
      r.id AS rid, r.name AS rname, r.slug AS rslug,
      co.code AS cocode, co.name AS coname, co.slug AS coslug,
      mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug
    INTO v_rec
    FROM public.cities c
    JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    WHERE c.is_active = true
      AND c.slug = v_norm_loc
      AND (v_country_code IS NULL OR co.code = v_country_code)
    ORDER BY co.is_discovery_enabled DESC, c.is_major_hub DESC, COALESCE(c.population, 0) DESC, c.id ASC
    LIMIT 1;
    v_found := FOUND;

    IF NOT v_found THEN
      SELECT
        c.id AS cid, c.name AS cname, c.slug AS cslug, c.latitude AS clat, c.longitude AS clng, COALESCE(c.aliases, ARRAY[]::text[]) AS caliases,
        r.id AS rid, r.name AS rname, r.slug AS rslug,
        co.code AS cocode, co.name AS coname, co.slug AS coslug,
        mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug
      INTO v_rec
      FROM public.cities c
      JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
      WHERE c.is_active = true
        AND public.geo_slugify(c.name) = v_norm_loc
        AND (v_country_code IS NULL OR co.code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC, c.is_major_hub DESC, COALESCE(c.population, 0) DESC, c.id ASC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF NOT v_found THEN
      SELECT
        c.id AS cid, c.name AS cname, c.slug AS cslug, c.latitude AS clat, c.longitude AS clng, COALESCE(c.aliases, ARRAY[]::text[]) AS caliases,
        r.id AS rid, r.name AS rname, r.slug AS rslug,
        co.code AS cocode, co.name AS coname, co.slug AS coslug,
        mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug
      INTO v_rec
      FROM public.geo_aliases ga
      JOIN public.cities c ON c.id::text = ga.entity_id AND c.is_active = true
      JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
      WHERE ga.entity_type = 'city'
        AND ga.alias_norm = v_norm_loc
        AND (v_country_code IS NULL OR ga.country_code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC, c.is_major_hub DESC, COALESCE(c.population, 0) DESC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF v_found THEN
      RETURN QUERY SELECT
        'city'::text, v_rec.cid::text, v_rec.cocode::text, v_rec.coname::text, v_rec.coslug::text,
        v_rec.rid, v_rec.rname::text, v_rec.rslug::text,
        v_rec.cid, v_rec.cname::text, v_rec.cslug::text,
        v_rec.mcid, v_rec.mcname::text, v_rec.mcslug::text,
        NULL::uuid, NULL::text, NULL::text,
        CASE
          WHEN v_rec.mcname IS NOT NULL AND lower(v_rec.mcname) <> lower(v_rec.cname)
            THEN v_rec.cname || ', ' || v_rec.mcname
          ELSE v_rec.cname || ', ' || v_rec.coname
        END::text,
        v_rec.clat::double precision, v_rec.clng::double precision,
        'approximate_city'::text, v_rec.caliases;
      RETURN;
    END IF;
  END IF;

  -- Case C: Locality resolution
  IF p_entity_type IS NULL OR p_entity_type = 'locality' THEN
    SELECT
      gl.id AS lid, gl.name AS lname, gl.slug AS lslug, COALESCE(gl.latitude, c.latitude) AS llat, COALESCE(gl.longitude, c.longitude) AS llng, COALESCE(gl.aliases, ARRAY[]::text[]) AS laliases,
      c.id AS cid, c.name AS cname, c.slug AS cslug,
      mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug,
      r.id AS rid, r.name AS rname, r.slug AS rslug,
      co.code AS cocode, co.name AS coname, co.slug AS coslug
    INTO v_rec
    FROM public.geo_localities gl
    JOIN public.cities c ON c.id = gl.city_id AND c.is_active = true
    JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    WHERE gl.is_active = true
      AND gl.slug = v_norm_loc
      AND (v_country_code IS NULL OR co.code = v_country_code)
    ORDER BY co.is_discovery_enabled DESC
    LIMIT 1;
    v_found := FOUND;

    IF NOT v_found THEN
      SELECT
        gl.id AS lid, gl.name AS lname, gl.slug AS lslug, COALESCE(gl.latitude, c.latitude) AS llat, COALESCE(gl.longitude, c.longitude) AS llng, COALESCE(gl.aliases, ARRAY[]::text[]) AS laliases,
        c.id AS cid, c.name AS cname, c.slug AS cslug,
        mc.id AS mcid, mc.name AS mcname, mc.slug AS mcslug,
        r.id AS rid, r.name AS rname, r.slug AS rslug,
        co.code AS cocode, co.name AS coname, co.slug AS coslug
      INTO v_rec
      FROM public.geo_localities gl
      JOIN public.cities c ON c.id = gl.city_id AND c.is_active = true
      JOIN public.regions r ON r.id = c.region_id AND r.is_active = true
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
      WHERE gl.is_active = true
        AND public.geo_slugify(gl.name) = v_norm_loc
        AND (v_country_code IS NULL OR co.code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF v_found THEN
      RETURN QUERY SELECT
        'locality'::text, v_rec.lid::text, v_rec.cocode::text, v_rec.coname::text, v_rec.coslug::text,
        v_rec.rid, v_rec.rname::text, v_rec.rslug::text,
        v_rec.cid, v_rec.cname::text, v_rec.cslug::text,
        v_rec.mcid, v_rec.mcname::text, v_rec.mcslug::text,
        v_rec.lid, v_rec.lname::text, v_rec.lslug::text,
        (v_rec.lname || ', ' || v_rec.cname)::text,
        v_rec.llat::double precision, v_rec.llng::double precision,
        'approximate_locality'::text, v_rec.laliases;
      RETURN;
    END IF;
  END IF;

  -- Case D: Region resolution
  IF p_entity_type IS NULL OR p_entity_type = 'region' THEN
    SELECT
      r.id AS rid, r.name AS rname, r.slug AS rslug, r.latitude AS rlat, r.longitude AS rlng, COALESCE(r.aliases, ARRAY[]::text[]) AS raliases,
      co.code AS cocode, co.name AS coname, co.slug AS coslug
    INTO v_rec
    FROM public.regions r
    JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
    WHERE r.is_active = true
      AND r.slug = v_norm_loc
      AND (v_country_code IS NULL OR co.code = v_country_code)
    ORDER BY co.is_discovery_enabled DESC
    LIMIT 1;
    v_found := FOUND;

    IF NOT v_found THEN
      SELECT
        r.id AS rid, r.name AS rname, r.slug AS rslug, r.latitude AS rlat, r.longitude AS rlng, COALESCE(r.aliases, ARRAY[]::text[]) AS raliases,
        co.code AS cocode, co.name AS coname, co.slug AS coslug
      INTO v_rec
      FROM public.regions r
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      WHERE r.is_active = true
        AND public.geo_slugify(r.name) = v_norm_loc
        AND (v_country_code IS NULL OR co.code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF NOT v_found THEN
      SELECT
        r.id AS rid, r.name AS rname, r.slug AS rslug, r.latitude AS rlat, r.longitude AS rlng, COALESCE(r.aliases, ARRAY[]::text[]) AS raliases,
        co.code AS cocode, co.name AS coname, co.slug AS coslug
      INTO v_rec
      FROM public.geo_aliases ga
      JOIN public.regions r ON r.id::text = ga.entity_id AND r.is_active = true
      JOIN public.countries co ON co.code = r.country_code AND co.is_active = true
      WHERE ga.entity_type = 'region'
        AND ga.alias_norm = v_norm_loc
        AND (v_country_code IS NULL OR ga.country_code = v_country_code)
      ORDER BY co.is_discovery_enabled DESC
      LIMIT 1;
      v_found := FOUND;
    END IF;

    IF v_found THEN
      RETURN QUERY SELECT
        'region'::text, v_rec.rid::text, v_rec.cocode::text, v_rec.coname::text, v_rec.coslug::text,
        v_rec.rid, v_rec.rname::text, v_rec.rslug::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        (v_rec.rname || ', ' || v_rec.coname)::text,
        v_rec.rlat::double precision, v_rec.rlng::double precision,
        'approximate_region'::text, v_rec.raliases;
      RETURN;
    END IF;
  END IF;

  -- Case E: Standalone country match
  IF NOT v_has_country AND (p_entity_type IS NULL OR p_entity_type = 'country') THEN
    SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
    INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
    FROM public.countries c
    WHERE c.is_active = true
      AND (c.slug = v_norm_loc OR lower(c.code) = v_norm_loc)
    LIMIT 1;
    v_has_country := FOUND;

    IF NOT v_has_country THEN
      SELECT c.code, c.name, c.slug, c.latitude::double precision, c.longitude::double precision, COALESCE(c.aliases, ARRAY[]::text[])
      INTO v_country_code, v_country_name, v_country_slug, v_country_lat, v_country_lng, v_country_aliases
      FROM public.geo_aliases ga
      JOIN public.countries c ON c.code = ga.country_code AND c.is_active = true
      WHERE ga.entity_type = 'country' AND ga.alias_norm = v_norm_loc
      LIMIT 1;
      v_has_country := FOUND;
    END IF;

    IF v_has_country THEN
      RETURN QUERY SELECT
        'country'::text, v_country_code, v_country_code, v_country_name, v_country_slug,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        NULL::uuid, NULL::text, NULL::text,
        v_country_name, v_country_lat, v_country_lng,
        'approximate_country'::text, v_country_aliases;
    END IF;
  END IF;
END;
$function$;

-- ============================================================================
-- 5. Optimize get_discovery_feed_candidates_v2 & v3 (980ms city scan -> <2ms + expose paid signals + slim JSON)
-- ============================================================================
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
 RETURNS TABLE(
   entity_type text, id uuid, slug text, title text, description text,
   amount numeric, currency_code text, price_unit text, is_starting_price boolean,
   city text, state text, location_country text,
   category_id uuid, category_name text, category_slug text,
   subcategory_id uuid, subcategory_name text, subcategory_slug text,
   seller_id uuid, seller_name text, seller_slug text, seller_verified boolean,
   seller_avatar_path text, seller_plan_name text, seller_plan_icon_key text,
   primary_path text, quality_score integer, published_at timestamp with time zone,
   last_discovery_refresh_at timestamp with time zone, distance_km numeric,
   location_precision text, location_tier integer, is_explicit_match boolean
 )
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_target_city text := nullif(btrim(coalesce(nullif(btrim(p_city), ''), p_viewer_city, '')), '');
  v_target_city_lower text := lower(coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''), ''));
  v_target_city_slug text := nullif(public.geo_slugify(coalesce(nullif(btrim(p_city), ''), p_viewer_city, '')), '');
  v_seed_city_ids uuid[];
  v_target_city_ids uuid[];
  v_explicit_city text := nullif(btrim(coalesce(p_city, '')), '');
  v_explicit_city_slug text := nullif(public.geo_slugify(coalesce(p_city, '')), '');
  v_seed_explicit_ids uuid[];
  v_explicit_city_ids uuid[];
  v_target_state text := nullif(btrim(coalesce(nullif(btrim(p_state), ''), p_viewer_state, '')), '');
  v_target_state_norm text := public.normalize_state_key(coalesce(nullif(btrim(p_state), ''), p_viewer_state, ''));
  v_explicit_state_norm text := public.normalize_state_key(p_state);
  v_target_country text := nullif(upper(btrim(coalesce(nullif(btrim(p_country_code), ''), p_viewer_country_code, ''))), '');
  v_explicit_country text := nullif(upper(btrim(coalesce(p_country_code, ''))), '');
  v_target_continent text;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_safe_limit integer := least(greatest(coalesce(p_limit, 1500), 1), 3000);
BEGIN
  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country LIMIT 1;
  END IF;

  -- Indexed UNION resolution of seed city IDs + metro child cities (~0.5ms vs 980ms full scan)
  IF v_target_city_slug IS NOT NULL THEN
    SELECT coalesce(array_agg(DISTINCT cid), ARRAY[]::uuid[])
    INTO v_seed_city_ids
    FROM (
      SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND c.slug = v_target_city_slug
      UNION
      SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND public.geo_slugify(c.name) = v_target_city_slug
      UNION
      SELECT ga.entity_id::uuid AS cid FROM public.geo_aliases ga
      WHERE ga.entity_type = 'city' AND ga.alias_norm = v_target_city_slug AND ga.entity_id ~ '^[0-9a-f-]{36}$'
    ) seeds;

    IF cardinality(v_seed_city_ids) > 0 THEN
      SELECT coalesce(array_agg(DISTINCT cid), ARRAY[]::uuid[])
      INTO v_target_city_ids
      FROM (
        SELECT unnest(v_seed_city_ids) AS cid
        UNION
        SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND c.metro_city_id = ANY(v_seed_city_ids)
      ) expanded;
    ELSE
      v_target_city_ids := ARRAY[]::uuid[];
    END IF;
  ELSE
    v_target_city_ids := ARRAY[]::uuid[];
  END IF;

  IF v_explicit_city_slug IS NOT NULL THEN
    IF v_explicit_city_slug = v_target_city_slug THEN
      v_explicit_city_ids := v_target_city_ids;
    ELSE
      SELECT coalesce(array_agg(DISTINCT cid), ARRAY[]::uuid[])
      INTO v_seed_explicit_ids
      FROM (
        SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND c.slug = v_explicit_city_slug
        UNION
        SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND public.geo_slugify(c.name) = v_explicit_city_slug
        UNION
        SELECT ga.entity_id::uuid AS cid FROM public.geo_aliases ga
        WHERE ga.entity_type = 'city' AND ga.alias_norm = v_explicit_city_slug AND ga.entity_id ~ '^[0-9a-f-]{36}$'
      ) seeds;

      IF cardinality(v_seed_explicit_ids) > 0 THEN
        SELECT coalesce(array_agg(DISTINCT cid), ARRAY[]::uuid[])
        INTO v_explicit_city_ids
        FROM (
          SELECT unnest(v_seed_explicit_ids) AS cid
          UNION
          SELECT c.id AS cid FROM public.cities c WHERE c.is_active = true AND c.metro_city_id = ANY(v_seed_explicit_ids)
        ) expanded;
      ELSE
        v_explicit_city_ids := ARRAY[]::uuid[];
      END IF;
    END IF;
  ELSE
    v_explicit_city_ids := ARRAY[]::uuid[];
  END IF;

  IF lower(coalesce(p_mode, 'product')) = 'service' THEN
    RETURN QUERY
    WITH svc_base AS (
      SELECT
        sv.id, sv.slug, sv.title, sv.description, sv.amount,
        coalesce(sv.currency_code, 'NGN') AS currency_code, sv.price_unit, true AS is_starting_price,
        coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), ''), item_city.name, st_city.name) AS eff_city,
        coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        sv.category_id, c.name AS category_name, c.slug AS category_slug,
        sv.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        st.avatar_media_id,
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
        co.continent AS item_continent,
        least(3.5000, greatest(0.1000, coalesce(sv.visibility_multiplier, 0.1000))) AS vis_mult,
        sv.is_promoted
      FROM public.services sv
      JOIN public.sellers s ON s.id = sv.seller_id AND s.status = 'active'
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = sv.category_id
      LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = sv.city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE sv.status = 'published'
        AND sv.quota_paused_at IS NULL
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    svc_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE
          WHEN v_target_city_slug IS NOT NULL AND (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_target_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = v_target_city_lower)
          ) THEN 1
          WHEN b.loc_precision = 'unspecified' OR (b.eff_country IS NULL AND b.eff_city IS NULL AND b.eff_lat IS NULL) THEN 6
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND (
            6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))
          ) <= 25 THEN 1
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND (
            6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))
          ) <= 85 THEN 2
          WHEN v_target_state_norm <> '' AND b.eff_state IS NOT NULL AND (v_target_country IS NULL OR b.eff_country = v_target_country)
               AND public.normalize_state_key(b.eff_state) = v_target_state_norm THEN 3
          WHEN v_target_country IS NOT NULL AND b.eff_country = v_target_country THEN 4
          WHEN v_target_continent IS NOT NULL AND lower(coalesce(b.item_continent, '')) = lower(v_target_continent) THEN 5
          ELSE 6
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (v_explicit_country IS NULL OR coalesce(b.eff_country, '') = v_explicit_country)
          AND (v_explicit_state_norm = '' OR public.normalize_state_key(b.eff_state) = v_explicit_state_norm)
          AND (v_explicit_city_slug IS NULL OR (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_explicit_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = lower(v_explicit_city))
          ))
        )) AS exp_match
      FROM svc_base b
    ),
    bounded AS (
      SELECT *
      FROM svc_ranked r
      ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
      LIMIT v_safe_limit
    ),
    active_promo_marks AS (
      SELECT DISTINCT ON (sap.seller_id)
        sap.seller_id,
        sap.tier_label AS plan_name,
        coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key
      FROM public.seller_account_promotions sap
      JOIN public.wallets w ON w.user_id = sap.user_id
      WHERE sap.seller_id IN (SELECT DISTINCT b.seller_id FROM bounded b)
        AND sap.status = 'active'
        AND w.status = 'active'
        AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
        AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
      ORDER BY sap.seller_id, sap.updated_at DESC
    )
    SELECT
      'service'::text, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit, r.is_starting_price,
      r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug,
      r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified,
      st_avatar.storage_path,
      apm.plan_name,
      apm.icon_key,
      pm.primary_path,
      r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM bounded r
    LEFT JOIN public.media_assets st_avatar ON st_avatar.id = r.avatar_media_id
    LEFT JOIN active_promo_marks apm ON apm.seller_id = r.seller_id
    LEFT JOIN LATERAL (
      SELECT ma.storage_path AS primary_path
      FROM public.service_media sm
      JOIN public.media_assets ma ON ma.id = sm.media_id
      WHERE sm.service_id = r.id
      ORDER BY sm.position ASC
      LIMIT 1
    ) pm ON true
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id;
  ELSE
    RETURN QUERY
    WITH prod_base AS (
      SELECT
        l.id, l.slug, l.title, l.amount,
        coalesce(l.currency_code, 'NGN') AS currency_code, l.price_unit, l.is_starting_price,
        coalesce(l.location_city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(l.city), ''), item_city.name, nullif(btrim(st.city), ''), st_city.name) AS eff_city,
        coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        l.category_id, c.name AS category_name, c.slug AS category_slug,
        l.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        st.avatar_media_id,
        l.quality_score, l.published_at, l.last_discovery_refresh_at,
        coalesce(l.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(l.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL AND coalesce(l.location_precision, 'approximate_city') = 'exact_entity' THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL AND coalesce(st.location_precision, 'approximate_city') = 'exact_storefront' THEN 'exact_storefront'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent,
        least(3.5000, greatest(0.1000, coalesce(l.visibility_multiplier, 0.1000))) AS vis_mult,
        l.is_promoted
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    prod_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE
          WHEN v_target_city_slug IS NOT NULL AND (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_target_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = v_target_city_lower)
          ) THEN 1
          WHEN b.loc_precision = 'unspecified' OR (b.eff_country IS NULL AND b.eff_city IS NULL AND b.eff_lat IS NULL) THEN 6
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND (
            6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))
          ) <= 25 THEN 1
          WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL AND (
            6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2))))
          ) <= 85 THEN 2
          WHEN v_target_state_norm <> '' AND b.eff_state IS NOT NULL AND (v_target_country IS NULL OR b.eff_country = v_target_country)
               AND public.normalize_state_key(b.eff_state) = v_target_state_norm THEN 3
          WHEN v_target_country IS NOT NULL AND b.eff_country = v_target_country THEN 4
          WHEN v_target_continent IS NOT NULL AND lower(coalesce(b.item_continent, '')) = lower(v_target_continent) THEN 5
          ELSE 6
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (v_explicit_country IS NULL OR coalesce(b.eff_country, '') = v_explicit_country)
          AND (v_explicit_state_norm = '' OR public.normalize_state_key(b.eff_state) = v_explicit_state_norm)
          AND (v_explicit_city_slug IS NULL OR (
            (b.eff_city_id IS NOT NULL AND b.eff_city_id = ANY(v_explicit_city_ids))
            OR (b.eff_city IS NOT NULL AND lower(btrim(b.eff_city)) = lower(v_explicit_city))
          ))
        )) AS exp_match
      FROM prod_base b
    ),
    bounded AS (
      SELECT *
      FROM prod_ranked r
      ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
      LIMIT v_safe_limit
    ),
    active_promo_marks AS (
      SELECT DISTINCT ON (sap.seller_id)
        sap.seller_id,
        sap.tier_label AS plan_name,
        coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key
      FROM public.seller_account_promotions sap
      JOIN public.wallets w ON w.user_id = sap.user_id
      WHERE sap.seller_id IN (SELECT DISTINCT b.seller_id FROM bounded b)
        AND sap.status = 'active'
        AND w.status = 'active'
        AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
        AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
      ORDER BY sap.seller_id, sap.updated_at DESC
    )
    SELECT
      'product'::text, r.id, r.slug, r.title, NULL::text AS description, r.amount, r.currency_code, r.price_unit, r.is_starting_price,
      r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug,
      r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified,
      st_avatar.storage_path,
      apm.plan_name,
      apm.icon_key,
      pm.primary_path,
      r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM bounded r
    LEFT JOIN public.media_assets st_avatar ON st_avatar.id = r.avatar_media_id
    LEFT JOIN active_promo_marks apm ON apm.seller_id = r.seller_id
    LEFT JOIN LATERAL (
      SELECT ma.storage_path AS primary_path
      FROM public.listing_media lm
      JOIN public.media_assets ma ON ma.id = lm.media_id
      WHERE lm.listing_id = r.id
      ORDER BY (lm.role = 'primary') DESC, lm.position ASC
      LIMIT 1
    ) pm ON true
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id;
  END IF;
END;
$function$;

-- Slimmer, visibility-aware get_discovery_feed_candidates_v3:
-- Avoids 2x over-fetch multiplier, enriches paid visibility_multiplier/is_promoted/visibility_tier
-- on bounded rows, and strips unused nulls/redundancy to slash Supabase egress.
CREATE OR REPLACE FUNCTION public.get_discovery_feed_candidates_v3(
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
  p_limit integer DEFAULT 240
)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
with total_eligible as (
  select case
    when lower(coalesce(p_mode, 'product')) = 'service' then (
      select count(*)::int
      from public.services sv
      join public.sellers s on s.id = sv.seller_id and s.status = 'active'
      join public.categories c on c.id = sv.category_id
      left join public.subcategories sub on sub.id = sv.subcategory_id
      where sv.status = 'published'
        and sv.quota_paused_at is null
        and (nullif(btrim(coalesce(p_category, '')), '') is null or c.slug = p_category)
        and (nullif(btrim(coalesce(p_subcategory, '')), '') is null or sub.slug = p_subcategory)
    )
    else (
      select count(*)::int
      from public.listings l
      join public.sellers s on s.id = l.seller_id and s.status = 'active'
      join public.categories c on c.id = l.category_id
      left join public.subcategories sub on sub.id = l.subcategory_id
      where l.status = 'published'
        and l.quota_paused_at is null
        and (nullif(btrim(coalesce(p_category, '')), '') is null or c.slug = p_category)
        and (nullif(btrim(coalesce(p_subcategory, '')), '') is null or sub.slug = p_subcategory)
    )
  end as cnt
),
base as (
  select
    (to_jsonb(t) - 'ordinality' - 'description' - 'location_precision' - 'is_explicit_match' - 'category_id' - 'subcategory_id') as j,
    t.ordinality as n,
    t.id as item_id,
    t.location_tier as tier,
    t.is_explicit_match as x,
    t.seller_id,
    t.category_id
  from public.get_discovery_feed_candidates_v2(
    p_mode, p_category, p_subcategory, p_city, p_state, p_country_code,
    p_viewer_city, p_viewer_state, p_viewer_country_code,
    p_viewer_lat, p_viewer_lng,
    least(least(greatest(coalesce(p_limit, 240), 1), 1500) + greatest(60, least(greatest(coalesce(p_limit, 240), 1), 1500) / 4), 1500)
  ) with ordinality t
),
a as (
  select *,
    row_number() over (
      partition by x, tier, seller_id, category_id
      order by n
    ) as category_seller_round
  from base
),
b as (
  select *,
    row_number() over (
      partition by x, tier, seller_id
      order by category_seller_round, n
    ) as seller_turn
  from a
),
top_rows as (
  select *
  from b
  order by x desc, tier, seller_turn, n
  limit least(greatest(coalesce(p_limit, 240), 1), 1500)
),
enriched as (
  select
    tr.x,
    tr.tier,
    tr.seller_turn,
    tr.n,
    jsonb_strip_nulls(
      tr.j
      || jsonb_build_object(
        'is_promoted', coalesce(vis.is_promoted, false),
        'visibility_tier', vis.visibility_tier,
        'visibility_multiplier', vis.visibility_multiplier,
        'total_candidates', te.cnt
      )
      || case when p_mode = 'service' then jsonb_build_object('description', svc_desc.description) else '{}'::jsonb end
    ) as payload
  from top_rows tr
  cross join total_eligible te
  left join lateral (
    select l.is_promoted, l.visibility_tier, l.visibility_multiplier
    from public.listings l where p_mode <> 'service' and l.id = tr.item_id
    union all
    select sv.is_promoted, sv.visibility_tier, sv.visibility_multiplier
    from public.services sv where p_mode = 'service' and sv.id = tr.item_id
    limit 1
  ) vis on true
  left join lateral (
    select sv.description from public.services sv where p_mode = 'service' and sv.id = tr.item_id
  ) svc_desc on true
)
select coalesce(
  jsonb_agg(e.payload order by e.x desc, e.tier, e.seller_turn, e.n),
  '[]'::jsonb
)
from enriched e;
$function$;

-- ============================================================================
-- 6. Search Products/Listings/Services/Providers/Location Ranking & Perf Fixes
-- ============================================================================
-- Relevance-band-first ordering prevents weak/storefront/fuzzy promoted items
-- from outranking exact product matches; eliminates redundant double-scan probe.
CREATE OR REPLACE FUNCTION public.search_products_v2(
  p_query text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_min_price numeric DEFAULT NULL::numeric,
  p_max_price numeric DEFAULT NULL::numeric,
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
 RETURNS TABLE(
   id uuid, slug text, title text, amount numeric, currency_code text,
   price_unit text, is_starting_price boolean, city text, state text, location_country text,
   category_name text, category_slug text, subcategory_name text, subcategory_slug text,
   seller_name text, seller_slug text, seller_verified boolean, primary_path text,
   score real, match_reason text, distance_km numeric, location_precision text,
   total_count bigint, location_tier integer, is_expanded_scope boolean
 )
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
  dims_q text;
  tok_arr text[];
  tok_count int := 0;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
  v_exclude_free boolean := true;
  v_strict_hits int := 0;
  v_use_trgm_fallback boolean := false;
BEGIN
  SELECT coalesce((value->>'exclude_free_from_search')::boolean, true)
  INTO v_exclude_free
  FROM public.app_settings WHERE key = 'discovery_visibility_weights';

  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country;
  END IF;

  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '[[:space:]]+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi'));
    cleaned_q := btrim(regexp_replace(cleaned_q, '[[:space:]]+', ' ', 'g'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;

    dims_q := public.extract_normalized_dimensions(cleaned_q);
    expanded_tsq := public.expand_search_query_tsquery(cleaned_q);

    BEGIN
      SELECT to_tsquery('english', string_agg(quote_literal(clean_w) || ':*', ' & '))
      INTO strict_tsq
      FROM (
        SELECT regexp_replace(w, '[^a-z0-9]', '', 'g') AS clean_w
        FROM unnest(regexp_split_to_array(cleaned_q, '[[:space:]]+')) AS w
      ) t
      WHERE char_length(clean_w) >= 2;
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := NULL;
    END;

    SELECT array_agg(clean_w) INTO tok_arr
    FROM (
      SELECT regexp_replace(w, '[^a-z0-9]', '', 'g') AS clean_w
      FROM unnest(regexp_split_to_array(cleaned_q, '[[:space:]]+')) AS w
    ) t
    WHERE char_length(clean_w) >= 2;
    tok_count := coalesce(array_length(tok_arr, 1), 0);

    -- Check strict index hits cleanly without expensive word_similarity scan unless needed
    SELECT count(*) INTO v_strict_hits
    FROM (
      SELECT 1
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
        AND (p_min_price IS NULL OR l.amount >= p_min_price)
        AND (p_max_price IS NULL OR l.amount <= p_max_price)
        AND (
          (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
          OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
          OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
          OR position(cleaned_q IN lower(l.title)) > 0
        )
      LIMIT 3
    ) probe;
    v_use_trgm_fallback := (v_strict_hits < 3);
  END IF;

  RETURN QUERY
  WITH base AS (
    SELECT
      l.id, l.slug, l.title, l.amount, l.currency_code, l.price_unit, l.is_starting_price,
      coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) AS eff_city,
      coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
      coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
      c.name AS category_name, c.slug AS category_slug,
      sub.name AS subcategory_name, sub.slug AS subcategory_slug,
      st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
      l.quality_score,
      coalesce(l.last_discovery_refresh_at, l.published_at, l.created_at) AS effective_refresh_at,
      l.published_at,
      coalesce(l.latitude, item_city.latitude, st.latitude, st_city.latitude) AS effective_lat,
      coalesce(l.longitude, item_city.longitude, st.longitude, st_city.longitude) AS effective_lng,
      CASE
        WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      l.search_tsv,
      l.is_promoted,
      least(3.5000, greatest(0.1000, coalesce(l.visibility_multiplier, 0.1000))) AS visibility_multiplier,
      lower(concat_ws(' ', l.title, c.name, coalesce(sub.name, ''), coalesce(cf.name, ''))) AS core_text,
      CASE
        WHEN tok_count > 0 THEN (
          SELECT count(*)::real / tok_count::real
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN lower(concat_ws(' ', l.title, c.name, coalesce(sub.name, ''), coalesce(cf.name, '')))) > 0
        )
        ELSE 1.0
      END AS core_token_coverage,
      CASE
        WHEN tok_count > 0 THEN (
          SELECT count(*)::real / tok_count::real
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN l.search_text) > 0
        )
        ELSE 1.0
      END AS token_coverage,
      CASE
        WHEN nq IS NULL THEN 0.0
        WHEN v_use_trgm_fallback THEN greatest(extensions.word_similarity(cleaned_q, lower(l.title)), extensions.word_similarity(cleaned_q, l.search_text) * 0.8)
        ELSE extensions.word_similarity(cleaned_q, lower(l.title))
      END AS trgm_sim,
      (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0) AS dim_matched
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
    LEFT JOIN public.catalogue_families cf ON cf.id = l.catalogue_family_id
    LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
    LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
      AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
      AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
      AND (p_min_price IS NULL OR l.amount >= p_min_price)
      AND (p_max_price IS NULL OR l.amount <= p_max_price)
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
        OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
        OR position(cleaned_q IN lower(l.title)) > 0
        OR (v_use_trgm_fallback AND (
          lower(l.title) % cleaned_q
          OR cleaned_q <% l.search_text
          OR EXISTS (
            SELECT 1 FROM unnest(tok_arr) AS tk
            WHERE char_length(tk) >= 4 AND tk <% l.search_text
          )
        ))
      )
  ),
  with_loc AS (
    SELECT
      b.*,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND b.effective_lat IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0,
            power(sin(radians(b.effective_lat - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(b.effective_lat)) *
            power(sin(radians(b.effective_lng - p_user_lng) / 2.0), 2)
          ))))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      public.compute_location_tier(
        v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent,
        b.eff_city, b.eff_state, b.eff_country, b.effective_lat, b.effective_lng, b.loc_precision, b.item_continent
      ) AS loc_tier,
      (
        NOT v_has_explicit
        OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(btrim(p_country_code)))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(b.eff_city, '')) = lower(btrim(p_city)))
        )
      ) AS explicit_loc_ok
    FROM base b
    WHERE nq IS NULL
       OR b.dim_matched
       OR (strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.core_token_coverage >= (CASE WHEN tok_count <= 2 THEN 0.99 ELSE 0.65 END)
       OR b.trgm_sim >= 0.52
  ),
  has_exact AS (
    SELECT EXISTS(SELECT 1 FROM with_loc w WHERE w.explicit_loc_ok) AS any_exact
  ),
  scored AS (
    SELECT
      w.*,
      (NOT w.explicit_loc_ok) AS expanded_flag,
      CASE
        WHEN nq IS NULL THEN 2
        WHEN lower(w.title) = nq
          OR lower(w.title) = cleaned_q
          OR position(cleaned_q IN lower(w.title)) > 0
          OR w.dim_matched
          OR w.core_token_coverage >= 0.99
          THEN 3
        WHEN (expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq)
          OR (strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq AND w.core_token_coverage >= 0.50)
          THEN 2
        ELSE 1
      END AS rel_band,
      (
        (
          CASE
            WHEN nq IS NULL THEN
              (w.quality_score * 0.35) +
              (4.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
            ELSE
              (CASE WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 40.0 ELSE 0.0 END) +
              (CASE WHEN position(cleaned_q IN lower(w.title)) > 0 THEN 22.0 ELSE 0.0 END) +
              (CASE WHEN w.dim_matched THEN 24.0 ELSE 0.0 END) +
              (CASE WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN ts_rank_cd(w.search_tsv, strict_tsq) * 20.0 + 12.0 ELSE 0.0 END) +
              (CASE WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN ts_rank_cd(w.search_tsv, expanded_tsq) * 10.0 + 6.0 ELSE 0.0 END) +
              (w.core_token_coverage * 24.0) +
              (w.token_coverage * 8.0) +
              (w.trgm_sim * 12.0) +
              (w.quality_score * 0.25) +
              (2.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
          END +
          (CASE WHEN w.seller_verified THEN 0.5 ELSE 0.0 END) +
          (CASE w.loc_tier
            WHEN 1 THEN 22.0
            WHEN 2 THEN 16.0
            WHEN 3 THEN 12.0
            WHEN 4 THEN 8.0
            WHEN 5 THEN 3.0
            ELSE 0.0
          END) +
          (CASE WHEN w.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (w.calc_distance_km / 15.0))) ELSE 0.0 END)
        ) * least(2.50, greatest(0.45, coalesce(w.visibility_multiplier, 0.45)))
        + (CASE WHEN w.is_promoted THEN 4.0 ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN w.dim_matched THEN 'exact_specs'
        WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 'exact_title'
        WHEN position(cleaned_q IN lower(w.title)) > 0 OR w.core_token_coverage >= 0.99 THEN 'exact_phrase'
        WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN 'synonym'
        WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN 'exact_phrase'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE
      (NOT v_has_explicit)
      OR w.explicit_loc_ok
      OR (p_expand_global AND NOT he.any_exact)
  ),
  paged AS (
    SELECT
      x.*,
      count(*) OVER () AS total_cnt
    FROM scored x
    ORDER BY x.expanded_flag ASC, x.rel_band DESC, x.sc DESC, x.loc_tier ASC, x.effective_refresh_at DESC NULLS LAST, x.published_at DESC NULLS LAST, x.id
    LIMIT least(greatest(p_limit, 1), 100)
    OFFSET greatest(p_offset, 0)
  )
  SELECT
    p.id, p.slug, p.title, p.amount, p.currency_code, p.price_unit, p.is_starting_price,
    p.eff_city, p.eff_state, p.eff_country,
    p.category_name, p.category_slug, p.subcategory_name, p.subcategory_slug,
    p.seller_name, p.seller_slug, p.seller_verified,
    (
      SELECT m.storage_path
      FROM public.listing_media lm
      JOIN public.media_assets m ON m.id = lm.media_id
      WHERE lm.listing_id = p.id
      ORDER BY (lm.role = 'primary') DESC, lm.position ASC
      LIMIT 1
    ) AS primary_path,
    p.sc, p.reason, p.calc_distance_km, p.loc_precision, p.total_cnt,
    p.loc_tier, p.expanded_flag
  FROM paged p
  ORDER BY p.expanded_flag ASC, p.rel_band DESC, p.sc DESC, p.loc_tier ASC, p.effective_refresh_at DESC NULLS LAST, p.published_at DESC NULLS LAST, p.id;
END;
$function$;

-- Close Part H item: upgrade legacy search_listings() to use expand_search_query_tsquery,
-- core_token_coverage, rel_band-first ordering, and avoid per-row listing_media correlated subqueries before LIMIT.
CREATE OR REPLACE FUNCTION public.search_listings(
  q text DEFAULT NULL::text,
  p_niche text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_min numeric DEFAULT NULL::numeric,
  p_max numeric DEFAULT NULL::numeric,
  p_kind seller_mode DEFAULT NULL::seller_mode,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
 RETURNS TABLE(
   listing_id uuid, slug text, title text, price_ngn numeric, price_unit text,
   is_starting_price boolean, city text, state text, category_name text, subcategory_name text,
   seller_name text, seller_slug text, seller_verified boolean, primary_path text,
   score real, match_reason text, total_count bigint
 )
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public', 'extensions'
 SET "pg_trgm.word_similarity_threshold" TO '0.42'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  dims_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
  tok_arr text[];
  tok_count integer := 0;
  v_exclude_free boolean := true;
  v_strict_hits integer := 0;
  v_use_trgm boolean := false;
BEGIN
  SELECT coalesce((value->>'exclude_free_from_search')::boolean, true)
  INTO v_exclude_free
  FROM public.app_settings WHERE key = 'discovery_visibility_weights';

  nq := nullif(lower(btrim(regexp_replace(coalesce(extensions.unaccent(q), coalesce(q, '')), '\s+', ' ', 'g'))), '');

  IF nq IS NOT NULL THEN
    dims_q := public.extract_normalized_dimensions(nq);
    cleaned_q := regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi');
    cleaned_q := btrim(regexp_replace(cleaned_q, '\s+', ' ', 'g'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;

    expanded_tsq := public.expand_search_query_tsquery(cleaned_q);

    SELECT array_agg(DISTINCT t)
    INTO tok_arr
    FROM unnest(regexp_split_to_array(regexp_replace(concat_ws(' ', cleaned_q, dims_q), '[^a-z0-9]+', ' ', 'g'), '\s+')) AS t
    WHERE char_length(t) >= 2 AND t NOT IN ('cm', 'mm', 'by');
    tok_count := coalesce(array_length(tok_arr, 1), 0);

    BEGIN
      SELECT to_tsquery('english', string_agg(quote_literal(t) || ':*', ' & '))
      INTO strict_tsq
      FROM unnest(tok_arr) AS t
      WHERE char_length(t) >= 2;
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := plainto_tsquery('english', cleaned_q);
    END;

    SELECT count(*) INTO v_strict_hits
    FROM (
      SELECT 1
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
      JOIN public.categories c ON c.id = l.category_id
      JOIN public.niches n ON n.id = c.niche_id
      LEFT JOIN public.subcategories sc ON sc.id = l.subcategory_id
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
        AND (p_kind IS NULL OR l.kind = p_kind)
        AND (p_niche IS NULL OR n.slug = p_niche)
        AND (p_category IS NULL OR c.slug = p_category)
        AND (p_subcategory IS NULL OR sc.slug = p_subcategory)
        AND (p_state IS NULL OR public.normalize_state_key(l.state) = public.normalize_state_key(p_state))
        AND (p_city IS NULL OR lower(l.city) = lower(p_city))
        AND (p_min IS NULL OR l.amount >= p_min)
        AND (p_max IS NULL OR l.amount <= p_max)
        AND (
          (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
          OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
          OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
          OR position(cleaned_q IN lower(l.title)) > 0
        )
      LIMIT 3
    ) probe;
    v_use_trgm := (v_strict_hits < 3);
  END IF;

  RETURN QUERY
  WITH base AS (
    SELECT
      l.id AS listing_id, l.slug, l.title, l.amount AS price_ngn, l.price_unit, l.is_starting_price,
      l.city, l.state, c.name AS category_name, sc.name AS subcategory_name,
      st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
      l.quality_score, l.search_text, l.search_tsv, l.published_at,
      coalesce(l.last_discovery_refresh_at, l.published_at, l.created_at) AS effective_refresh_at,
      l.is_promoted,
      least(3.5000, greatest(0.1000, coalesce(l.visibility_multiplier, 0.1000))) AS visibility_multiplier,
      CASE
        WHEN tok_count > 0 THEN (
          SELECT count(*)::real / tok_count::real
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN lower(concat_ws(' ', l.title, c.name, coalesce(sc.name, ''), coalesce(cf.name, '')))) > 0
        )
        ELSE 1.0
      END AS core_token_coverage,
      CASE
        WHEN tok_count > 0 THEN (
          SELECT count(*)::real / tok_count::real
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN l.search_text) > 0
        )
        ELSE 1.0
      END AS token_coverage,
      CASE
        WHEN nq IS NULL THEN 0.0
        WHEN v_use_trgm THEN greatest(extensions.word_similarity(cleaned_q, lower(l.title)), extensions.word_similarity(cleaned_q, l.search_text) * 0.8)
        ELSE extensions.word_similarity(cleaned_q, lower(l.title))
      END AS trgm_sim,
      (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0) AS dim_matched
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    JOIN public.niches n ON n.id = c.niche_id
    LEFT JOIN public.subcategories sc ON sc.id = l.subcategory_id
    LEFT JOIN public.catalogue_families cf ON cf.id = l.catalogue_family_id
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
      AND (p_kind IS NULL OR l.kind = p_kind)
      AND (p_niche IS NULL OR n.slug = p_niche)
      AND (p_category IS NULL OR c.slug = p_category)
      AND (p_subcategory IS NULL OR sc.slug = p_subcategory)
      AND (p_state IS NULL OR public.normalize_state_key(l.state) = public.normalize_state_key(p_state))
      AND (p_city IS NULL OR lower(l.city) = lower(p_city))
      AND (p_min IS NULL OR l.amount >= p_min)
      AND (p_max IS NULL OR l.amount <= p_max)
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
        OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
        OR position(cleaned_q IN lower(l.title)) > 0
        OR (v_use_trgm AND (cleaned_q <% l.search_text OR lower(l.title) % cleaned_q))
      )
  ),
  scored AS (
    SELECT
      b.*,
      CASE
        WHEN nq IS NULL THEN 2
        WHEN lower(b.title) = nq OR lower(b.title) = cleaned_q OR position(cleaned_q IN lower(b.title)) > 0 OR b.dim_matched OR b.core_token_coverage >= 0.99 THEN 3
        WHEN (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq) OR (strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq AND b.core_token_coverage >= 0.50) THEN 2
        ELSE 1
      END AS rel_band,
      (
        (
          CASE
            WHEN nq IS NULL THEN
              (b.quality_score * 0.35) +
              (4.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - b.effective_refresh_at)) / 43200.0)))
            ELSE
              (CASE WHEN lower(b.title) = nq OR lower(b.title) = cleaned_q THEN 40.0 ELSE 0.0 END) +
              (CASE WHEN position(cleaned_q IN lower(b.title)) > 0 THEN 22.0 ELSE 0.0 END) +
              (CASE WHEN b.dim_matched THEN 24.0 ELSE 0.0 END) +
              (CASE WHEN strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq THEN ts_rank_cd(b.search_tsv, strict_tsq) * 20.0 + 12.0 ELSE 0.0 END) +
              (CASE WHEN expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq THEN ts_rank_cd(b.search_tsv, expanded_tsq) * 10.0 + 6.0 ELSE 0.0 END) +
              (b.core_token_coverage * 24.0) +
              (b.token_coverage * 8.0) +
              (b.trgm_sim * 12.0) +
              (b.quality_score * 0.25) +
              (2.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - b.effective_refresh_at)) / 43200.0)))
          END +
          (CASE WHEN b.seller_verified THEN 0.5 ELSE 0.0 END)
        ) * least(2.50, greatest(0.45, coalesce(b.visibility_multiplier, 0.45)))
        + (CASE WHEN b.is_promoted THEN 4.0 ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN b.dim_matched THEN 'exact'
        WHEN strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq THEN 'exact'
        WHEN b.core_token_coverage >= 0.99 THEN 'exact'
        WHEN expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq THEN 'synonym'
        ELSE 'fuzzy'
      END AS reason
    FROM base b
    WHERE nq IS NULL
       OR b.dim_matched
       OR (strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.core_token_coverage >= (CASE WHEN tok_count <= 2 THEN 0.99 ELSE 0.50 END)
       OR b.trgm_sim >= 0.50
  ),
  paged AS (
    SELECT x.*, count(*) OVER () AS total_cnt
    FROM scored x
    ORDER BY x.rel_band DESC, x.sc DESC, x.effective_refresh_at DESC NULLS LAST, x.published_at DESC NULLS LAST, x.listing_id
    LIMIT least(greatest(p_limit, 1), 120)
    OFFSET greatest(p_offset, 0)
  )
  SELECT
    p.listing_id, p.slug, p.title, p.price_ngn, p.price_unit, p.is_starting_price,
    p.city, p.state, p.category_name, p.subcategory_name, p.seller_name, p.seller_slug, p.seller_verified,
    (
      SELECT m.storage_path
      FROM public.listing_media lm
      JOIN public.media_assets m ON m.id = lm.media_id
      WHERE lm.listing_id = p.listing_id
      ORDER BY (lm.role = 'primary') DESC, lm.position ASC
      LIMIT 1
    ) AS primary_path,
    p.sc, p.reason, p.total_cnt
  FROM paged p
  ORDER BY p.rel_band DESC, p.sc DESC, p.effective_refresh_at DESC NULLS LAST, p.published_at DESC NULLS LAST, p.listing_id;
END $function$;

-- Also apply rel_band-first ordering + phrase tsquery to search_services_v2
CREATE OR REPLACE FUNCTION public.search_services_v2(
  p_query text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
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
 RETURNS TABLE(
   id uuid, slug text, title text, description text, amount numeric, currency_code text,
   price_unit text, is_starting_price boolean, city text, state text, country_code text,
   category_name text, category_slug text, seller_name text, seller_slug text, seller_verified boolean,
   media_path text, score real, match_reason text, distance_km numeric, location_precision text,
   total_count bigint, location_tier integer, is_expanded_scope boolean
 )
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
  v_exclude_free boolean := true;
BEGIN
  SELECT coalesce((value->>'exclude_free_from_search')::boolean, true)
  INTO v_exclude_free
  FROM public.app_settings WHERE key = 'discovery_visibility_weights';

  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country;
  END IF;

  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi'));
    cleaned_q := btrim(regexp_replace(cleaned_q, '\s+', ' ', 'g'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;
    expanded_tsq := public.expand_search_query_tsquery(cleaned_q);

    BEGIN
      strict_tsq := to_tsquery('english', string_agg(quote_literal(w) || ':*', ' & '))
      FROM unnest(regexp_split_to_array(cleaned_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := NULL;
    END;
  END IF;

  RETURN QUERY
  WITH base AS (
    SELECT
      sv.id, sv.slug, sv.title, sv.description, sv.amount, sv.currency_code, sv.price_unit, sv.is_starting_price,
      coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
      coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), '')) AS eff_city,
      coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
      coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
      c.name AS category_name, c.slug AS category_slug,
      st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
      sv.quality_score,
      coalesce(sv.last_discovery_refresh_at, sv.published_at, sv.created_at) AS effective_refresh_at,
      sv.published_at,
      coalesce(sv.latitude, st.latitude, city_ref.latitude) AS effective_lat,
      coalesce(sv.longitude, st.longitude, city_ref.longitude) AS effective_lng,
      CASE
        WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      sv.search_tsv,
      sv.is_promoted,
      least(3.5000, greatest(0.1000, coalesce(sv.visibility_multiplier, 0.1000))) AS visibility_multiplier,
      CASE WHEN nq IS NOT NULL THEN greatest(extensions.word_similarity(cleaned_q, lower(sv.title)), extensions.word_similarity(cleaned_q, sv.search_text) * 0.8) ELSE 0.0 END AS trgm_sim
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id AND s.status = 'active'
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = sv.category_id
    LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(sv.city_id, st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
    WHERE sv.status = 'published'
      AND sv.quota_paused_at IS NULL
      AND (NOT v_exclude_free OR sv.visibility_tier <> 'free' OR sv.is_promoted = true)
      AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
      AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND sv.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND sv.search_tsv @@ expanded_tsq)
        OR cleaned_q <% sv.search_text
        OR extensions.word_similarity(cleaned_q, lower(sv.title)) >= 0.45
      )
  ),
  with_loc AS (
    SELECT
      b.*,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND b.effective_lat IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0,
            power(sin(radians(b.effective_lat - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(b.effective_lat)) *
            power(sin(radians(b.effective_lng - p_user_lng) / 2.0), 2)
          ))))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      public.compute_location_tier(
        v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent,
        b.eff_city, b.eff_state, b.eff_country, b.effective_lat, b.effective_lng, b.loc_precision, b.item_continent
      ) AS loc_tier,
      (
        NOT v_has_explicit
        OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(btrim(p_country_code)))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR public.geo_city_matches_target(b.eff_city_id, b.eff_city, p_city))
        )
      ) AS explicit_loc_ok
    FROM base b
    WHERE nq IS NULL
       OR (strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.trgm_sim >= 0.42
  ),
  has_exact AS (
    SELECT EXISTS(SELECT 1 FROM with_loc w WHERE w.explicit_loc_ok) AS any_exact
  ),
  scored AS (
    SELECT
      w.*,
      (NOT w.explicit_loc_ok) AS expanded_flag,
      CASE
        WHEN nq IS NULL THEN 2
        WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q OR position(cleaned_q IN lower(w.title)) > 0 THEN 3
        WHEN (strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq) OR (expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq) THEN 2
        ELSE 1
      END AS rel_band,
      (
        (
          CASE
            WHEN nq IS NULL THEN
              (w.quality_score * 0.35) +
              (4.0 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
            ELSE
              (CASE WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 40.0 ELSE 0.0 END) +
              (CASE WHEN position(cleaned_q IN lower(w.title)) > 0 THEN 22.0 ELSE 0.0 END) +
              (CASE WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN ts_rank_cd(w.search_tsv, strict_tsq) * 20.0 + 12.0 ELSE 0.0 END) +
              (CASE WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN ts_rank_cd(w.search_tsv, expanded_tsq) * 10.0 + 5.0 ELSE 0.0 END) +
              (w.trgm_sim * 14.0) +
              (w.quality_score * 0.25)
          END +
          (CASE WHEN w.seller_verified THEN 0.5 ELSE 0.0 END) +
          (CASE w.loc_tier WHEN 1 THEN 22.0 WHEN 2 THEN 16.0 WHEN 3 THEN 12.0 WHEN 4 THEN 8.0 WHEN 5 THEN 3.0 ELSE 0.0 END) +
          (CASE WHEN w.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (w.calc_distance_km / 15.0))) ELSE 0.0 END)
        ) * least(2.50, greatest(0.45, coalesce(w.visibility_multiplier, 0.45)))
        + (CASE WHEN w.is_promoted THEN 4.0 ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 'exact_title'
        WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN 'exact_phrase'
        WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN 'synonym'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE (NOT v_has_explicit) OR w.explicit_loc_ok OR (p_expand_global AND NOT he.any_exact)
  ),
  paged AS (
    SELECT x.*, count(*) OVER () AS total_cnt
    FROM scored x
    ORDER BY x.expanded_flag ASC, x.rel_band DESC, x.sc DESC, x.loc_tier ASC, x.effective_refresh_at DESC NULLS LAST, x.published_at DESC NULLS LAST, x.id
    LIMIT least(greatest(p_limit, 1), 100)
    OFFSET greatest(p_offset, 0)
  )
  SELECT
    x.id, x.slug, x.title, x.description, x.amount, x.currency_code, x.price_unit, x.is_starting_price,
    x.eff_city, x.eff_state, x.eff_country, x.category_name, x.category_slug,
    x.seller_name, x.seller_slug, x.seller_verified,
    (
      SELECT ma.storage_path
      FROM public.service_media sm
      JOIN public.media_assets ma ON ma.id = sm.media_id
      WHERE sm.service_id = x.id
      ORDER BY sm.position ASC LIMIT 1
    ) AS media_path,
    x.sc, x.reason, x.calc_distance_km, x.loc_precision,
    x.total_cnt, x.loc_tier, x.expanded_flag
  FROM paged x
  ORDER BY x.expanded_flag ASC, x.rel_band DESC, x.sc DESC, x.loc_tier ASC, x.effective_refresh_at DESC NULLS LAST, x.published_at DESC NULLS LAST, x.id;
END;
$function$;

-- Remove per-row seller_entitlement() PL/pgSQL calls in search_location_feed_nearby_v3 & search_providers_v2
CREATE OR REPLACE FUNCTION public.search_providers_v2(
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
 RETURNS TABLE(
   seller_id uuid, display_name text, slug text, tagline text, bio text,
   city text, state text, country_code text, is_verified boolean,
   active_services_count bigint, sample_service_titles text[], avatar_path text,
   score real, match_reason text, distance_km numeric, location_precision text,
   total_count bigint, location_tier integer, is_expanded_scope boolean
 )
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
  WITH provider_services AS (
    SELECT
      sv.seller_id,
      count(*) AS svc_count,
      array_agg(sv.title ORDER BY sv.published_at DESC) AS titles,
      string_agg(lower(sv.title || ' ' || coalesce(sv.description, '') || ' ' || c.name), ' ') AS services_corpus
    FROM public.services sv
    JOIN public.categories c ON c.id = sv.category_id
    WHERE sv.status = 'published' AND sv.quota_paused_at IS NULL
    GROUP BY sv.seller_id
  ),
  candidates AS (
    SELECT
      s.id AS seller_id, st.display_name, st.slug, st.tagline, st.bio, st.city, st.state,
      coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code))) AS eff_country,
      s.is_verified,
      coalesce(ps.svc_count, 0) AS active_services_count,
      (coalesce(ps.titles, ARRAY[]::text[]))[1:3] AS sample_service_titles,
      (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS avatar_path,
      coalesce(st.latitude, city_ref.latitude) AS effective_lat,
      coalesce(st.longitude, city_ref.longitude) AS effective_lng,
      CASE
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      lower(concat_ws(' ', st.display_name, st.tagline, st.bio, st.city, st.state, n.name, coalesce(ps.services_corpus, ''))) AS corpus,
      st.updated_at
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.niches n ON n.id = s.niche_id
    LEFT JOIN provider_services ps ON ps.seller_id = s.id
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(st.country_code)), ''), upper(btrim(s.country_code)))
    WHERE s.status = 'active'
      AND (coalesce(ps.svc_count, 0) > 0 OR s.mode = 'service')
      AND (
        nq IS NULL
        OR lower(st.display_name) = nq
        OR position(cleaned_q IN lower(st.display_name)) > 0
        OR cleaned_q <% lower(st.display_name)
        OR position(cleaned_q IN lower(n.name)) > 0
        OR (ps.services_corpus IS NOT NULL AND position(cleaned_q IN ps.services_corpus) > 0)
        OR (ps.services_corpus IS NOT NULL AND cleaned_q <% ps.services_corpus)
      )
  ),
  with_loc AS (
    SELECT
      c.*,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND c.effective_lat IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0,
            power(sin(radians(c.effective_lat - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(c.effective_lat)) *
            power(sin(radians(c.effective_lng - p_user_lng) / 2.0), 2)
          ))))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      public.compute_location_tier(
        v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent,
        c.city, c.state, c.eff_country, c.effective_lat, c.effective_lng, c.loc_precision, c.item_continent
      ) AS loc_tier,
      (
        NOT v_has_explicit
        OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(c.eff_country, '')) = upper(btrim(p_country_code)))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(c.state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(c.city, '')) = lower(btrim(p_city)))
        )
      ) AS explicit_loc_ok
    FROM candidates c
  ),
  has_exact AS (
    SELECT EXISTS(SELECT 1 FROM with_loc w WHERE w.explicit_loc_ok) AS any_exact
  ),
  scored AS (
    SELECT
      w.*,
      (NOT w.explicit_loc_ok) AS expanded_flag,
      (
        CASE
          WHEN nq IS NULL THEN 10.0 + (w.active_services_count * 2.0)
          ELSE
            (CASE WHEN lower(w.display_name) = nq OR lower(w.display_name) = cleaned_q THEN 35.0 ELSE 0.0 END) +
            (CASE WHEN position(cleaned_q IN lower(w.display_name)) > 0 THEN 20.0 ELSE 0.0 END) +
            (extensions.word_similarity(cleaned_q, w.corpus) * 22.0) +
            (least(w.active_services_count, 5) * 1.5)
        END +
        (CASE WHEN w.is_verified THEN 2.0 ELSE 0.0 END) +
        (CASE w.loc_tier WHEN 1 THEN 22.0 WHEN 2 THEN 16.0 WHEN 3 THEN 12.0 WHEN 4 THEN 8.0 WHEN 5 THEN 3.0 ELSE 0.0 END) +
        (CASE WHEN w.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (w.calc_distance_km / 15.0))) ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN lower(w.display_name) = nq OR lower(w.display_name) = cleaned_q THEN 'exact_name'
        WHEN position(cleaned_q IN lower(w.display_name)) > 0 THEN 'phrase_name'
        WHEN position(cleaned_q IN w.corpus) > 0 THEN 'service_match'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE (NOT v_has_explicit) OR w.explicit_loc_ok OR (p_expand_global AND NOT he.any_exact)
  )
  SELECT
    x.seller_id, x.display_name, x.slug, x.tagline, x.bio, x.city, x.state, x.eff_country,
    x.is_verified, x.active_services_count, x.sample_service_titles, x.avatar_path,
    x.sc, x.reason, x.calc_distance_km, x.loc_precision, count(*) OVER () AS total_count,
    x.loc_tier, x.expanded_flag
  FROM scored x
  ORDER BY x.expanded_flag ASC, x.sc DESC, x.is_verified DESC, x.updated_at DESC, x.seller_id
  LIMIT least(greatest(p_limit, 1), 100)
  OFFSET greatest(p_offset, 0);
END;
$function$;

CREATE OR REPLACE FUNCTION public.search_location_feed_nearby_v3(
  p_query text DEFAULT NULL::text,
  p_min_lat numeric DEFAULT NULL::numeric,
  p_max_lat numeric DEFAULT NULL::numeric,
  p_min_lng numeric DEFAULT NULL::numeric,
  p_max_lng numeric DEFAULT NULL::numeric,
  p_category text DEFAULT NULL::text,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_viewer_lat numeric DEFAULT NULL::numeric,
  p_viewer_lng numeric DEFAULT NULL::numeric,
  p_radius_km numeric DEFAULT NULL::numeric
)
 RETURNS TABLE(
   entity_type text, id uuid, slug text, title text, description text,
   amount numeric, currency_code text, price_unit text, is_starting_price boolean,
   city text, state text, lat numeric, lng numeric, location_precision text,
   primary_media_path text, seller_name text, seller_slug text, seller_verified boolean,
   score real, total_count bigint, distance_km numeric
 )
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
BEGIN
  IF p_radius_km IS NOT NULL AND (p_radius_km <= 0 OR p_radius_km > 1000 OR p_viewer_lat IS NULL OR p_viewer_lng IS NULL OR p_viewer_lat NOT BETWEEN -90 AND 90 OR p_viewer_lng NOT BETWEEN -180 AND 180) THEN
    RAISE EXCEPTION 'INVALID_DISCOVERY_RADIUS';
  END IF;
  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '\s+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;
    expanded_tsq := public.expand_search_query_tsquery(cleaned_q);

    BEGIN
      strict_tsq := to_tsquery('english', string_agg(quote_literal(w) || ':*', ' & '))
      FROM unnest(regexp_split_to_array(cleaned_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := NULL;
    END;
  END IF;

  RETURN QUERY
  WITH product_candidates AS (
    SELECT
      'product'::text AS entity_type,
      l.id, l.slug, l.title, l.description, l.amount, l.currency_code, l.price_unit, l.is_starting_price,
      coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) AS city,
      coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS state,
      coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) AS lat,
      coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) AS lng,
      CASE
        WHEN l.location_precision IN ('approximate_city','exact_storefront','exact_entity') THEN l.location_precision
        WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) IS NOT NULL AND coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) IS NOT NULL THEN (6371 * acos(least(1,greatest(-1,cos(radians(p_viewer_lat::double precision))*cos(radians((coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude))::double precision))*cos(radians((coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude))::double precision)-radians(p_viewer_lng::double precision))+sin(radians(p_viewer_lat::double precision))*sin(radians((coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude))::double precision))))))::numeric ELSE NULL::numeric END AS distance_km,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        CASE WHEN nq IS NULL THEN (l.quality_score * 0.35)
        ELSE
          (CASE WHEN lower(l.title) = nq OR lower(l.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
          (CASE WHEN position(cleaned_q IN lower(l.title)) > 0 THEN 18.0 ELSE 0.0 END) +
          (CASE WHEN strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq THEN ts_rank_cd(l.search_tsv, strict_tsq) * 20.0 + 10.0 ELSE 0.0 END) +
          (CASE WHEN expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq THEN ts_rank_cd(l.search_tsv, expanded_tsq) * 10.0 + 5.0 ELSE 0.0 END)
        END + (CASE WHEN s.is_verified THEN 0.5 ELSE 0.0 END)
      )::real AS score,
      l.published_at
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.cities city_ref ON city_ref.id = l.location_city_id
    LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
    WHERE l.status = 'published' AND l.quota_paused_at IS NULL
      AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
      AND (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(l.location_country, st.country_code, s.country_code, '')) = upper(btrim(p_country_code)))
      AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(coalesce(l.state, st.state)) = public.normalize_state_key(p_state))
      AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(l.city, st.city, '')) = lower(btrim(p_city)))
      AND (
        (p_min_lat IS NULL OR coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) >= p_min_lat) AND
        (p_max_lat IS NULL OR coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) <= p_max_lat) AND
        (
          p_min_lng IS NULL OR p_max_lng IS NULL OR
          (p_min_lng <= p_max_lng AND coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) BETWEEN p_min_lng AND p_max_lng) OR
          (p_min_lng > p_max_lng AND (coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) >= p_min_lng OR coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) <= p_max_lng))
        )
      )
      AND (p_radius_km IS NULL OR (p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude) IS NOT NULL AND coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude) IS NOT NULL AND (6371 * acos(least(1,greatest(-1,cos(radians(p_viewer_lat::double precision))*cos(radians((coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude))::double precision))*cos(radians((coalesce(l.longitude, city_ref.longitude, st.longitude, st_city.longitude))::double precision)-radians(p_viewer_lng::double precision))+sin(radians(p_viewer_lat::double precision))*sin(radians((coalesce(l.latitude, city_ref.latitude, st.latitude, st_city.latitude))::double precision)))))) <= p_radius_km))
      AND (nq IS NULL OR (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq) OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq) OR cleaned_q <% l.search_text)
  ),
  service_candidates AS (
    SELECT
      'service'::text AS entity_type,
      sv.id, sv.slug, sv.title, sv.description, sv.amount, sv.currency_code, sv.price_unit, sv.is_starting_price,
      coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), '')) AS city,
      coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS state,
      coalesce(sv.latitude, st.latitude, city_ref.latitude) AS lat,
      coalesce(sv.longitude, st.longitude, city_ref.longitude) AS lng,
      CASE
        WHEN sv.location_precision IN ('approximate_city','exact_storefront','exact_entity') THEN sv.location_precision
        WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN city_ref.latitude IS NOT NULL AND city_ref.longitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND coalesce(sv.latitude, st.latitude, city_ref.latitude) IS NOT NULL AND coalesce(sv.longitude, st.longitude, city_ref.longitude) IS NOT NULL THEN (6371 * acos(least(1,greatest(-1,cos(radians(p_viewer_lat::double precision))*cos(radians((coalesce(sv.latitude, st.latitude, city_ref.latitude))::double precision))*cos(radians((coalesce(sv.longitude, st.longitude, city_ref.longitude))::double precision)-radians(p_viewer_lng::double precision))+sin(radians(p_viewer_lat::double precision))*sin(radians((coalesce(sv.latitude, st.latitude, city_ref.latitude))::double precision))))))::numeric ELSE NULL::numeric END AS distance_km,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        CASE WHEN nq IS NULL THEN (sv.quality_score * 0.35)
        ELSE
          (CASE WHEN lower(sv.title) = nq OR lower(sv.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
          (CASE WHEN position(cleaned_q IN lower(sv.title)) > 0 THEN 18.0 ELSE 0.0 END) +
          (CASE WHEN strict_tsq IS NOT NULL AND sv.search_tsv @@ strict_tsq THEN ts_rank_cd(sv.search_tsv, strict_tsq) * 20.0 + 10.0 ELSE 0.0 END) +
          (CASE WHEN expanded_tsq IS NOT NULL AND sv.search_tsv @@ expanded_tsq THEN ts_rank_cd(sv.search_tsv, expanded_tsq) * 10.0 + 5.0 ELSE 0.0 END)
        END + (CASE WHEN s.is_verified THEN 0.5 ELSE 0.0 END)
      )::real AS score,
      sv.published_at
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id AND s.status = 'active'
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = sv.category_id
    LEFT JOIN public.cities city_ref ON city_ref.id = coalesce(sv.city_id, st.city_id, s.city_id)
    WHERE sv.status = 'published' AND sv.quota_paused_at IS NULL
      AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
      AND (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(sv.country_code, st.country_code, s.country_code, '')) = upper(btrim(p_country_code)))
      AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(coalesce(sv.state, st.state)) = public.normalize_state_key(p_state))
      AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(sv.city, st.city, '')) = lower(btrim(p_city)))
      AND (
        (p_min_lat IS NULL OR coalesce(sv.latitude, st.latitude, city_ref.latitude) >= p_min_lat) AND
        (p_max_lat IS NULL OR coalesce(sv.latitude, st.latitude, city_ref.latitude) <= p_max_lat) AND
        (
          p_min_lng IS NULL OR p_max_lng IS NULL OR
          (p_min_lng <= p_max_lng AND coalesce(sv.longitude, st.longitude, city_ref.longitude) BETWEEN p_min_lng AND p_max_lng) OR
          (p_min_lng > p_max_lng AND (coalesce(sv.longitude, st.longitude, city_ref.longitude) >= p_min_lng OR coalesce(sv.longitude, st.longitude, city_ref.longitude) <= p_max_lng))
        )
      )
      AND (p_radius_km IS NULL OR (p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND coalesce(sv.latitude, st.latitude, city_ref.latitude) IS NOT NULL AND coalesce(sv.longitude, st.longitude, city_ref.longitude) IS NOT NULL AND (6371 * acos(least(1,greatest(-1,cos(radians(p_viewer_lat::double precision))*cos(radians((coalesce(sv.latitude, st.latitude, city_ref.latitude))::double precision))*cos(radians((coalesce(sv.longitude, st.longitude, city_ref.longitude))::double precision)-radians(p_viewer_lng::double precision))+sin(radians(p_viewer_lat::double precision))*sin(radians((coalesce(sv.latitude, st.latitude, city_ref.latitude))::double precision)))))) <= p_radius_km))
      AND (nq IS NULL OR (strict_tsq IS NOT NULL AND sv.search_tsv @@ strict_tsq) OR (expanded_tsq IS NOT NULL AND sv.search_tsv @@ expanded_tsq) OR cleaned_q <% sv.search_text)
  ),
  combined AS (
    SELECT * FROM product_candidates
    UNION ALL
    SELECT * FROM service_candidates
  ),
  paged AS (
    SELECT cb.*, count(*) OVER () AS total_cnt
    FROM combined cb
    ORDER BY cb.score DESC, cb.distance_km ASC NULLS LAST, cb.published_at DESC NULLS LAST, cb.id
    LIMIT least(greatest(p_limit, 1), 100)
    OFFSET greatest(p_offset, 0)
  )
  SELECT
    p.entity_type, p.id, p.slug, p.title, p.description, p.amount, p.currency_code, p.price_unit,
    p.is_starting_price, p.city, p.state, p.lat, p.lng, p.loc_precision,
    CASE WHEN p.entity_type = 'product' THEN (
      SELECT ma.storage_path FROM public.listing_media lm JOIN public.media_assets ma ON ma.id = lm.media_id
      WHERE lm.listing_id = p.id ORDER BY (lm.role = 'primary') DESC, lm.position ASC LIMIT 1
    ) ELSE (
      SELECT ma.storage_path FROM public.service_media sm JOIN public.media_assets ma ON ma.id = sm.media_id
      WHERE sm.service_id = p.id ORDER BY sm.position ASC LIMIT 1
    ) END AS primary_media_path,
    p.seller_name, p.seller_slug, p.seller_verified, p.score, p.total_cnt, p.distance_km
  FROM paged p
  ORDER BY p.score DESC, p.distance_km ASC NULLS LAST, p.published_at DESC NULLS LAST, p.id;
END;
$function$;

-- Optimize recommend_listings (eliminate 146M buffer hits & per-row seller_is_public + listing_likes scans)
CREATE OR REPLACE FUNCTION public.recommend_listings(
  p_listing uuid DEFAULT NULL::uuid,
  p_city text DEFAULT NULL::text,
  p_limit integer DEFAULT 8
)
 RETURNS TABLE(listing_id uuid, score numeric)
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  WITH src AS (
    SELECT id, seller_id, catalogue_family_id, subcategory_id, category_id, city
    FROM public.listings
    WHERE id = p_listing AND status = 'published' AND quota_paused_at IS NULL
  ),
  prefiltered AS (
    SELECT
      l.id,
      l.published_at,
      l.created_at,
      ( CASE WHEN l.catalogue_family_id IS NOT NULL AND l.catalogue_family_id = s_src.catalogue_family_id THEN 4.0 ELSE 0.0 END
      + CASE WHEN l.subcategory_id = s_src.subcategory_id THEN 2.0 ELSE 0.0 END
      + CASE WHEN l.category_id = s_src.category_id THEN 2.0 ELSE 0.0 END
      + CASE WHEN coalesce(p_city, s_src.city) IS NOT NULL AND l.city = coalesce(p_city, s_src.city) THEN 1.0 ELSE 0.0 END
      + l.quality_score / 10.0
      + greatest(0.0, 1.0 - extract(epoch FROM now() - coalesce(l.published_at, l.created_at)) / (86400.0 * 60.0)) ) AS base_score
    FROM public.listings l
    JOIN src s_src ON true
    JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND l.id IS DISTINCT FROM p_listing
      AND NOT (
        s_src.seller_id = l.seller_id
        AND s_src.catalogue_family_id IS NOT NULL
        AND s_src.catalogue_family_id = l.catalogue_family_id
      )
    ORDER BY base_score DESC, l.published_at DESC NULLS LAST
    LIMIT 48
  )
  SELECT
    p.id,
    (p.base_score + ln(1.0 + coalesce(lk.cnt, 0)))::numeric AS score
  FROM prefiltered p
  LEFT JOIN LATERAL (
    SELECT count(*) AS cnt FROM public.listing_likes k WHERE k.listing_id = p.id
  ) lk ON true
  ORDER BY score DESC, p.published_at DESC NULLS LAST
  LIMIT least(greatest(p_limit, 1), 24);
$function$;

-- ============================================================================
-- 7. Background Refresh & Paid Distribution Lifecycle Integrity
-- ============================================================================
-- Skip redundant downstream triggers when only discovery refresh timestamps update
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
  IF tg_op = 'UPDATE'
     AND coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
     AND new.status = old.status AND new.slug = old.slug AND new.quota_paused_at IS NOT DISTINCT FROM old.quota_paused_at THEN
    RETURN new;
  END IF;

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
      END IF;
      IF new.category_id IS NOT NULL THEN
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
  IF tg_op = 'UPDATE'
     AND (
       coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
       OR (OLD.status = NEW.status AND OLD.slug IS NOT DISTINCT FROM NEW.slug AND OLD.quota_paused_at IS NOT DISTINCT FROM NEW.quota_paused_at)
     ) THEN
    RETURN NEW;
  END IF;

  IF tg_op = 'DELETE' THEN
    IF (OLD.status = 'published' OR OLD.published_at IS NOT NULL) AND OLD.slug IS NOT NULL AND btrim(OLD.slug) <> '' THEN
      SELECT slug INTO v_cat_slug FROM public.categories WHERE id = OLD.category_id;
      SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = OLD.subcategory_id;
      SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = OLD.seller_id;
      PERFORM public._record_seo_url_redirect(
        '/p/' || OLD.slug, NULL, 'product', OLD.id, 410, 'permanently_deleted',
        OLD.title, v_cat_slug, v_sub_slug, v_store_slug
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
        '/p/' || OLD.slug, '/p/' || NEW.slug, 'product', NEW.id, 301, 'slug_renamed',
        NEW.title, v_cat_slug, v_sub_slug, v_store_slug
      );
    END IF;

    IF (OLD.status = 'published' OR OLD.published_at IS NOT NULL) AND NEW.status IN ('archived', 'rejected') AND OLD.status <> NEW.status AND NEW.slug IS NOT NULL THEN
      PERFORM public._record_seo_url_redirect(
        '/p/' || NEW.slug, NULL, 'product', NEW.id, 410,
        CASE WHEN NEW.status = 'rejected' THEN 'moderation_removed' ELSE 'permanently_archived' END,
        NEW.title, v_cat_slug, v_sub_slug, v_store_slug
      );
    END IF;
  END IF;

  IF NEW.status = 'published' AND NEW.quota_paused_at IS NULL AND NEW.slug IS NOT NULL THEN
    DELETE FROM public.seo_url_redirects WHERE old_path = public._normalize_seo_path('/p/' || NEW.slug);
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_marketer_on_listing_change()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller_id uuid;
BEGIN
  IF TG_OP = 'UPDATE' AND coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true' THEN
    RETURN coalesce(NEW, OLD);
  END IF;
  v_seller_id := coalesce(NEW.seller_id, OLD.seller_id);
  IF v_seller_id IS NOT NULL THEN
    BEGIN
      PERFORM public._evaluate_marketer_milestones_for_seller(v_seller_id);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;
  RETURN coalesce(NEW, OLD);
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_referral_listing_milestone()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF TG_OP = 'UPDATE' AND coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true' THEN
    RETURN NEW;
  END IF;
  IF NEW.seller_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.status = 'published' OR OLD.status IS DISTINCT FROM NEW.status) THEN
    BEGIN
      PERFORM set_config('app.trusted_referral_engine', 'true', true);
      PERFORM public.evaluate_product_onboarding_milestone(NEW.seller_id);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;
  RETURN NEW;
END;
$function$;

-- Reconcile quota + BOTH account-level AND per-item listing_promotions cleanly without clobbering active item promos
CREATE OR REPLACE FUNCTION public.reconcile_seller_quota_states(p_seller_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller public.sellers%ROWTYPE;
  v_acct_promo public.seller_account_promotions%ROWTYPE;
  v_wallet public.wallets%ROWTYPE;
  v_spendable bigint := 0;
  v_has_active_account_promo boolean := false;
  v_has_active_sub boolean := false;
  v_weights jsonb;
  v_free_mult numeric(8,4) := 0.1000;
  v_prot_mult numeric(8,4) := 0.5000;
  v_paid_mult numeric(8,4) := 1.0000;
  v_step_inc numeric(8,4) := 0.2500;
  v_promo_mult numeric(8,4);
  v_prod_quota integer := 0;
  v_svc_quota integer := 0;
  v_listings_paused integer := 0;
  v_listings_restored integer := 0;
  v_services_paused integer := 0;
  v_services_restored integer := 0;
  v_pause_reason text;
  v_designated_listing uuid;
  v_designated_service uuid;
  v_use_free_single boolean := false;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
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

  SELECT value INTO v_weights FROM public.app_settings WHERE key = 'discovery_visibility_weights';
  IF v_weights IS NOT NULL THEN
    v_free_mult := coalesce((v_weights->>'free_multiplier')::numeric, 0.1000);
    v_prot_mult := coalesce((v_weights->>'protected_multiplier')::numeric, 0.5000);
    v_paid_mult := coalesce((v_weights->>'paid_baseline')::numeric, 1.0000);
    v_step_inc := coalesce((v_weights->>'promoted_step_increment')::numeric, 0.2500);
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.seller_subscriptions ss
    WHERE ss.seller_id = p_seller_id
      AND ss.status = 'active'
      AND ss.starts_at <= now()
      AND ss.expires_at > now()
  ) INTO v_has_active_sub;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_seller.owner_id;
  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);

  -- Exhaust/pause any underfunded or over-budget per-item listing_promotions
  UPDATE public.listing_promotions lp
  SET status = CASE WHEN lp.spent_coins + lp.click_coin_cost > lp.budget_coins THEN 'exhausted' ELSE 'paused' END,
      exhausted_at = CASE WHEN lp.spent_coins + lp.click_coin_cost > lp.budget_coins THEN coalesce(lp.exhausted_at, now()) ELSE lp.exhausted_at END,
      paused_at = CASE WHEN lp.spent_coins + lp.click_coin_cost <= lp.budget_coins THEN coalesce(lp.paused_at, now()) ELSE lp.paused_at END,
      updated_at = now()
  WHERE lp.seller_id = p_seller_id
    AND lp.status = 'active'
    AND (
      v_seller.status <> 'active'
      OR v_wallet.id IS NULL
      OR v_wallet.status <> 'active'
      OR lp.spent_coins + lp.click_coin_cost > lp.budget_coins
      OR v_spendable < lp.click_coin_cost
    );

  SELECT * INTO v_acct_promo
  FROM public.seller_account_promotions
  WHERE seller_id = p_seller_id
  FOR UPDATE;

  IF v_acct_promo.id IS NOT NULL AND v_acct_promo.status = 'active' THEN
    IF v_seller.status = 'active'
       AND v_wallet.id IS NOT NULL
       AND v_wallet.status = 'active'
       AND v_spendable >= v_acct_promo.click_coin_cost THEN
      v_has_active_account_promo := true;
    ELSE
      UPDATE public.seller_account_promotions
      SET status = 'paused',
          pause_reason = CASE WHEN v_seller.status <> 'active' THEN 'seller_inactive' ELSE 'insufficient_balance' END,
          paused_at = now(),
          updated_at = now()
      WHERE id = v_acct_promo.id
      RETURNING * INTO v_acct_promo;
      v_has_active_account_promo := false;
    END IF;
  END IF;

  IF v_seller.keep_showroom_active = false
     AND NOT v_has_active_sub
     AND NOT v_has_active_account_promo
     AND v_seller.visibility_mode IN ('paid_active', 'protected') THEN
    UPDATE public.sellers
    SET visibility_mode = 'free'
    WHERE id = p_seller_id
      AND visibility_mode = 'paid_active';
    v_seller.visibility_mode := 'free';
  END IF;

  v_use_free_single := (
    v_seller.keep_showroom_active = false
    AND NOT v_has_active_sub
    AND v_seller.visibility_mode = 'free'
    AND NOT v_has_active_account_promo
  );

  BEGIN
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);

    IF v_seller.status <> 'active' THEN
      UPDATE public.listings
      SET quota_paused_at = coalesce(quota_paused_at, now()),
          quota_pause_reason = 'seller_inactive',
          is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id AND status = 'published' AND (quota_paused_at IS NULL OR is_promoted = true);
      GET DIAGNOSTICS v_listings_paused = ROW_COUNT;

      UPDATE public.services
      SET quota_paused_at = coalesce(quota_paused_at, now()),
          quota_pause_reason = 'seller_inactive',
          is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id AND status = 'published' AND (quota_paused_at IS NULL OR is_promoted = true);
      GET DIAGNOSTICS v_services_paused = ROW_COUNT;

      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      IF (v_listings_paused + v_services_paused) > 0 THEN
        PERFORM public.enqueue_geo_seo_refresh_signal();
      END IF;
      RETURN jsonb_build_object('ok', true, 'seller_id', p_seller_id, 'mode', 'seller_inactive', 'listings_paused', v_listings_paused, 'services_paused', v_services_paused);
    END IF;

    IF v_has_active_account_promo THEN
      v_promo_mult := round((v_paid_mult + v_acct_promo.tuner_step_order * v_step_inc)::numeric, 4);

      WITH promoted_l AS (
        UPDATE public.listings l
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            is_promoted = true,
            active_promotion_id = coalesce(lp_best.id, v_acct_promo.id),
            promotion_tier_step = greatest(v_acct_promo.tuner_step_order, coalesce(lp_best.tuner_step_order, 0)),
            visibility_tier = 'promoted',
            visibility_multiplier = round((v_paid_mult + greatest(v_acct_promo.tuner_step_order, coalesce(lp_best.tuner_step_order, 0)) * v_step_inc)::numeric, 4)
        FROM (SELECT 1) _dummy
        LEFT JOIN LATERAL (
          SELECT lp.id, lp.tuner_step_order
          FROM public.listing_promotions lp
          WHERE lp.item_kind = 'product' AND lp.status = 'active'
            AND lp.tuner_step_order > v_acct_promo.tuner_step_order
            AND lp.seller_id = p_seller_id
            AND lp.spent_coins + lp.click_coin_cost <= lp.budget_coins
          ORDER BY lp.tuner_step_order DESC
          LIMIT 1
        ) lp_best ON false
        WHERE l.seller_id = p_seller_id
          AND l.status = 'published'
          AND (
            l.quota_paused_at IS NOT NULL
            OR l.is_promoted = false
            OR l.visibility_tier IS DISTINCT FROM 'promoted'
            OR l.visibility_multiplier < v_promo_mult
          )
        RETURNING l.id
      )
      SELECT count(*) INTO v_listings_restored FROM promoted_l;

      WITH promoted_s AS (
        UPDATE public.services sv
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            is_promoted = true,
            active_promotion_id = v_acct_promo.id,
            promotion_tier_step = v_acct_promo.tuner_step_order,
            visibility_tier = 'promoted',
            visibility_multiplier = v_promo_mult
        WHERE sv.seller_id = p_seller_id
          AND sv.status = 'published'
          AND (
            sv.quota_paused_at IS NOT NULL
            OR sv.is_promoted = false
            OR sv.visibility_tier IS DISTINCT FROM 'promoted'
            OR sv.visibility_multiplier < v_promo_mult
          )
        RETURNING sv.id
      )
      SELECT count(*) INTO v_services_restored FROM promoted_s;

      INSERT INTO public.listing_refresh_schedules (
        item_kind, listing_id, seller_id, interval_hours, last_refresh_at, next_refresh_at, refresh_status, pause_reason
      )
      SELECT
        'product'::public.seller_mode, l.id, l.seller_id, v_acct_promo.refresh_interval_hours,
        coalesce(l.last_discovery_refresh_at, l.published_at, now()),
        now() + make_interval(hours => v_acct_promo.refresh_interval_hours), 'active', NULL
      FROM public.listings l
      WHERE l.seller_id = p_seller_id AND l.status = 'published'
      ON CONFLICT (listing_id) DO UPDATE
      SET interval_hours = EXCLUDED.interval_hours,
          next_refresh_at = now() + make_interval(hours => EXCLUDED.interval_hours),
          refresh_status = 'active', pause_reason = NULL, updated_at = now();

      INSERT INTO public.listing_refresh_schedules (
        item_kind, service_id, seller_id, interval_hours, last_refresh_at, next_refresh_at, refresh_status, pause_reason
      )
      SELECT
        'service'::public.seller_mode, sv.id, sv.seller_id, v_acct_promo.refresh_interval_hours,
        coalesce(sv.last_discovery_refresh_at, sv.published_at, now()),
        now() + make_interval(hours => v_acct_promo.refresh_interval_hours), 'active', NULL
      FROM public.services sv
      WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
      ON CONFLICT (service_id) DO UPDATE
      SET interval_hours = EXCLUDED.interval_hours,
          next_refresh_at = now() + make_interval(hours => EXCLUDED.interval_hours),
          refresh_status = 'active', pause_reason = NULL, updated_at = now();

    ELSE
      -- Apply active funded per-item promotions if present; clear promotion state on all other items
      WITH active_item_lp AS (
        SELECT DISTINCT ON (lp.listing_id) lp.id, lp.listing_id, lp.tuner_step_order
        FROM public.listing_promotions lp
        WHERE lp.seller_id = p_seller_id AND lp.item_kind = 'product' AND lp.status = 'active'
          AND lp.listing_id IS NOT NULL
        ORDER BY lp.listing_id, lp.tuner_step_order DESC
      )
      UPDATE public.listings l
      SET is_promoted = (ailp.id IS NOT NULL),
          active_promotion_id = ailp.id,
          promotion_tier_step = ailp.tuner_step_order,
          visibility_tier = CASE WHEN ailp.id IS NOT NULL THEN 'promoted' ELSE l.visibility_tier END,
          visibility_multiplier = CASE WHEN ailp.id IS NOT NULL THEN round((v_paid_mult + ailp.tuner_step_order * v_step_inc)::numeric, 4) ELSE l.visibility_multiplier END,
          quota_paused_at = CASE WHEN ailp.id IS NOT NULL THEN NULL ELSE l.quota_paused_at END,
          quota_pause_reason = CASE WHEN ailp.id IS NOT NULL THEN NULL ELSE l.quota_pause_reason END
      FROM (SELECT id, listing_id, tuner_step_order FROM active_item_lp) ailp
      WHERE l.seller_id = p_seller_id AND l.id = ailp.listing_id AND l.status = 'published';

      UPDATE public.listings l
      SET is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE l.seller_id = p_seller_id
        AND (l.is_promoted = true OR l.active_promotion_id IS NOT NULL OR l.promotion_tier_step IS NOT NULL)
        AND NOT EXISTS (
          SELECT 1 FROM public.listing_promotions lp
          WHERE lp.listing_id = l.id AND lp.status = 'active' AND lp.item_kind = 'product'
        );

      WITH active_item_sp AS (
        SELECT DISTINCT ON (lp.service_id) lp.id, lp.service_id, lp.tuner_step_order
        FROM public.listing_promotions lp
        WHERE lp.seller_id = p_seller_id AND lp.item_kind = 'service' AND lp.status = 'active'
          AND lp.service_id IS NOT NULL
        ORDER BY lp.service_id, lp.tuner_step_order DESC
      )
      UPDATE public.services sv
      SET is_promoted = (aisp.id IS NOT NULL),
          active_promotion_id = aisp.id,
          promotion_tier_step = aisp.tuner_step_order,
          visibility_tier = CASE WHEN aisp.id IS NOT NULL THEN 'promoted' ELSE sv.visibility_tier END,
          visibility_multiplier = CASE WHEN aisp.id IS NOT NULL THEN round((v_paid_mult + aisp.tuner_step_order * v_step_inc)::numeric, 4) ELSE sv.visibility_multiplier END,
          quota_paused_at = CASE WHEN aisp.id IS NOT NULL THEN NULL ELSE sv.quota_paused_at END,
          quota_pause_reason = CASE WHEN aisp.id IS NOT NULL THEN NULL ELSE sv.quota_pause_reason END
      FROM (SELECT id, service_id, tuner_step_order FROM active_item_sp) aisp
      WHERE sv.seller_id = p_seller_id AND sv.id = aisp.service_id AND sv.status = 'published';

      UPDATE public.services sv
      SET is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE sv.seller_id = p_seller_id
        AND (sv.is_promoted = true OR sv.active_promotion_id IS NOT NULL OR sv.promotion_tier_step IS NOT NULL)
        AND NOT EXISTS (
          SELECT 1 FROM public.listing_promotions lp
          WHERE lp.service_id = sv.id AND lp.status = 'active' AND lp.item_kind = 'service'
        );

      IF NOT v_has_active_sub AND v_seller.keep_showroom_active = false THEN
        UPDATE public.listing_refresh_schedules lrs
        SET refresh_status = 'paused',
            pause_reason = 'promotion_inactive',
            updated_at = now()
        WHERE lrs.seller_id = p_seller_id AND lrs.refresh_status = 'active'
          AND NOT EXISTS (
            SELECT 1 FROM public.listing_promotions lp
            WHERE lp.status = 'active' AND (lp.listing_id = lrs.listing_id OR lp.service_id = lrs.service_id)
          );
      END IF;

      IF v_use_free_single THEN
        SELECT l.id INTO v_designated_listing
        FROM public.listings l
        WHERE l.id = v_seller.free_active_listing_id AND l.seller_id = p_seller_id AND l.status = 'published'
        LIMIT 1;

        IF v_designated_listing IS NULL THEN
          SELECT l.id INTO v_designated_listing
          FROM public.listings l
          WHERE l.seller_id = p_seller_id AND l.status = 'published'
          ORDER BY coalesce(l.published_at, l.created_at) ASC, l.created_at ASC, l.id ASC
          LIMIT 1;

          UPDATE public.sellers SET free_active_listing_id = v_designated_listing
          WHERE id = p_seller_id AND free_active_listing_id IS DISTINCT FROM v_designated_listing;
        END IF;

        SELECT sv.id INTO v_designated_service
        FROM public.services sv
        WHERE sv.id = v_seller.free_active_service_id AND sv.seller_id = p_seller_id AND sv.status = 'published'
        LIMIT 1;

        IF v_designated_service IS NULL THEN
          SELECT sv.id INTO v_designated_service
          FROM public.services sv
          WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
          ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.created_at ASC, sv.id ASC
          LIMIT 1;

          UPDATE public.sellers SET free_active_service_id = v_designated_service
          WHERE id = p_seller_id AND free_active_service_id IS DISTINCT FROM v_designated_service;
        END IF;

        WITH paused AS (
          UPDATE public.listings
          SET quota_paused_at = coalesce(quota_paused_at, now()),
              quota_pause_reason = 'free_visibility_entitlement',
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND is_promoted = false
            AND id IS DISTINCT FROM v_designated_listing
            AND (quota_paused_at IS NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        ),
        restored AS (
          UPDATE public.listings
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND is_promoted = false
            AND id = v_designated_listing
            AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        )
        SELECT (SELECT count(*) FROM paused), (SELECT count(*) FROM restored)
        INTO v_listings_paused, v_listings_restored;

        WITH paused_s AS (
          UPDATE public.services
          SET quota_paused_at = coalesce(quota_paused_at, now()),
              quota_pause_reason = 'free_visibility_entitlement',
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND is_promoted = false
            AND id IS DISTINCT FROM v_designated_service
            AND (quota_paused_at IS NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        ),
        restored_s AS (
          UPDATE public.services
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND is_promoted = false
            AND id = v_designated_service
            AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        )
        SELECT (SELECT count(*) FROM paused_s), (SELECT count(*) FROM restored_s)
        INTO v_services_paused, v_services_restored;
      ELSE
        IF v_has_active_sub AND v_seller.visibility_mode = 'free' AND v_seller.keep_showroom_active = false THEN
          UPDATE public.sellers SET visibility_mode = 'paid_active' WHERE id = p_seller_id;
          v_seller.visibility_mode := 'paid_active';
        END IF;

        v_prod_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_listings'), 1));
        v_svc_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_services'), 1));
        v_pause_reason := 'plan_quota_exceeded';

        WITH ranked AS (
          SELECT l.id, row_number() OVER (ORDER BY coalesce(l.published_at, l.created_at) ASC, l.id ASC) AS rn
          FROM public.listings l
          WHERE l.seller_id = p_seller_id AND l.status = 'published'
        ),
        to_pause AS (
          UPDATE public.listings l
          SET quota_paused_at = coalesce(l.quota_paused_at, now()),
              quota_pause_reason = v_pause_reason,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked r
          WHERE l.id = r.id AND r.rn > v_prod_quota AND l.is_promoted = false AND l.quota_paused_at IS NULL
          RETURNING l.id
        ),
        to_restore AS (
          UPDATE public.listings l
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked r
          WHERE l.id = r.id AND r.rn <= v_prod_quota AND l.is_promoted = false
            AND (
              l.quota_paused_at IS NOT NULL
              OR l.visibility_tier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END
              OR l.visibility_multiplier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
            )
          RETURNING l.id
        )
        SELECT (SELECT count(*) FROM to_pause), (SELECT count(*) FROM to_restore)
        INTO v_listings_paused, v_listings_restored;

        WITH ranked_s AS (
          SELECT sv.id, row_number() OVER (ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.id ASC) AS rn
          FROM public.services sv
          WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
        ),
        to_pause_s AS (
          UPDATE public.services sv
          SET quota_paused_at = coalesce(sv.quota_paused_at, now()),
              quota_pause_reason = v_pause_reason,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked_s r
          WHERE sv.id = r.id AND r.rn > v_svc_quota AND sv.is_promoted = false AND sv.quota_paused_at IS NULL
          RETURNING sv.id
        ),
        to_restore_s AS (
          UPDATE public.services sv
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked_s r
          WHERE sv.id = r.id AND r.rn <= v_svc_quota AND sv.is_promoted = false
            AND (
              sv.quota_paused_at IS NOT NULL
              OR sv.visibility_tier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END
              OR sv.visibility_multiplier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
            )
          RETURNING sv.id
        )
        SELECT (SELECT count(*) FROM to_pause_s), (SELECT count(*) FROM to_restore_s)
        INTO v_services_paused, v_services_restored;
      END IF;
    END IF;

    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    RAISE;
  END;

  IF (v_listings_paused + v_listings_restored + v_services_paused + v_services_restored) > 0 THEN
    PERFORM public.enqueue_geo_seo_refresh_signal();
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'seller_id', p_seller_id,
    'account_promotion_active', v_has_active_account_promo,
    'free_single_mode', v_use_free_single,
    'designated_free_listing_id', v_designated_listing,
    'designated_free_service_id', v_designated_service,
    'listings_paused', v_listings_paused,
    'listings_restored', v_listings_restored,
    'services_paused', v_services_paused,
    'services_restored', v_services_restored
  );
END;
$function$;

-- Fast early-exit subscription + promotion reconciliation worker
CREATE OR REPLACE FUNCTION public.expire_due_seller_subscriptions()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_count integer := 0;
  v_seller_ids uuid[];
  v_promo_seller_ids uuid[];
  v_sid uuid;
  v_default_plan uuid;
  v_mode public.seller_mode;
  v_has_due_subs boolean := false;
  v_has_underfunded_promos boolean := false;
BEGIN
  SELECT EXISTS (
    SELECT 1 FROM public.seller_subscriptions WHERE status = 'active' AND expires_at <= now()
  ) INTO v_has_due_subs;

  SELECT EXISTS (
    SELECT 1 FROM public.seller_account_promotions sap
    LEFT JOIN public.wallets w ON w.user_id = sap.user_id
    WHERE sap.status = 'active'
      AND (w.id IS NULL OR w.status <> 'active' OR (w.balance - w.reserved_balance) < sap.click_coin_cost)
    UNION ALL
    SELECT 1 FROM public.listing_promotions lp
    LEFT JOIN public.wallets w ON w.user_id = lp.user_id
    WHERE lp.status = 'active'
      AND (
        lp.spent_coins + lp.click_coin_cost > lp.budget_coins
        OR w.id IS NULL OR w.status <> 'active' OR (w.balance - w.reserved_balance) < lp.click_coin_cost
      )
  ) INTO v_has_underfunded_promos;

  IF NOT v_has_due_subs AND NOT v_has_underfunded_promos THEN
    RETURN 0;
  END IF;

  PERFORM set_config('app.subscription_activation', 'true', true);

  IF v_has_due_subs THEN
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
      WHERE status = 'active' AND expires_at <= now()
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
  END IF;

  IF v_has_underfunded_promos THEN
    SELECT array_agg(DISTINCT sid) INTO v_promo_seller_ids
    FROM (
      SELECT sap.seller_id AS sid
      FROM public.seller_account_promotions sap
      LEFT JOIN public.wallets w ON w.user_id = sap.user_id
      WHERE sap.status = 'active'
        AND (w.id IS NULL OR w.status <> 'active' OR (w.balance - w.reserved_balance) < sap.click_coin_cost)
      UNION
      SELECT lp.seller_id AS sid
      FROM public.listing_promotions lp
      LEFT JOIN public.wallets w ON w.user_id = lp.user_id
      WHERE lp.status = 'active'
        AND (
          lp.spent_coins + lp.click_coin_cost > lp.budget_coins
          OR w.id IS NULL OR w.status <> 'active' OR (w.balance - w.reserved_balance) < lp.click_coin_cost
        )
    ) sids;

    IF v_promo_seller_ids IS NOT NULL THEN
      FOREACH v_sid IN ARRAY v_promo_seller_ids LOOP
        PERFORM public.reconcile_seller_quota_states(v_sid);
      END LOOP;
    END IF;
  END IF;

  RETURN coalesce(v_count, 0);
END;
$function$;

-- Re-enable openmarket-expire-subscriptions on a lightweight 5-minute schedule
SELECT cron.alter_job(
  job_id := 2,
  schedule := '*/5 * * * *',
  command := 'SELECT public.expire_due_seller_subscriptions();',
  active := true
);

-- Cache per-seller state inside process_due_listing_refreshes to cut repeated entitlement lookups per batch
CREATE OR REPLACE FUNCTION public.process_due_listing_refreshes(p_batch_size integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  rec RECORD;
  v_now timestamptz := now();
  v_prev_seller uuid := NULL;
  v_prev_kind public.seller_mode := NULL;
  v_interval integer := 48;
  v_sub_id uuid := NULL;
  v_seller_active boolean := false;
  v_quota integer := 0;
  v_stagger_minutes integer;
  v_next timestamptz;
  v_item_published boolean;
  v_item_public boolean;
  v_refreshed_products integer := 0;
  v_refreshed_services integer := 0;
  v_paused integer := 0;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('zitro_process_due_listing_refreshes')) THEN
    RETURN jsonb_build_object(
      'processed_count', 0, 'refreshed_products', 0, 'refreshed_services', 0,
      'paused_count', 0, 'skipped_concurrent', true, 'executed_at', v_now
    );
  END IF;

  PERFORM set_config('app.in_discovery_refresh', 'true', true);

  FOR rec IN
    SELECT *
    FROM public.listing_refresh_schedules
    WHERE refresh_status = 'active'
      AND next_refresh_at <= v_now
    ORDER BY seller_id, item_kind, next_refresh_at ASC
    LIMIT greatest(1, least(coalesce(p_batch_size, 100), 500))
    FOR UPDATE SKIP LOCKED
  LOOP
    IF v_prev_seller IS DISTINCT FROM rec.seller_id OR v_prev_kind IS DISTINCT FROM rec.item_kind THEN
      SELECT (status = 'active') INTO v_seller_active FROM public.sellers WHERE id = rec.seller_id;
      v_quota := public.seller_entitlement(
        rec.seller_id,
        CASE WHEN rec.item_kind = 'product' THEN 'max_active_listings' ELSE 'max_active_services' END
      );
      v_interval := GREATEST(1, public.seller_refresh_interval_hours(rec.seller_id));
      v_sub_id := public.active_seller_subscription_id(rec.seller_id);
      v_prev_seller := rec.seller_id;
      v_prev_kind := rec.item_kind;
    END IF;

    IF rec.item_kind = 'product' THEN
      SELECT (status = 'published'), (quota_paused_at IS NULL)
      INTO v_item_published, v_item_public
      FROM public.listings WHERE id = rec.listing_id;
    ELSE
      SELECT (status = 'published'), (quota_paused_at IS NULL)
      INTO v_item_published, v_item_public
      FROM public.services WHERE id = rec.service_id;
    END IF;

    IF NOT coalesce(v_seller_active, false)
       OR NOT coalesce(v_item_published, false)
       OR NOT coalesce(v_item_public, false)
       OR coalesce(v_quota, 0) <= 0 THEN
      UPDATE public.listing_refresh_schedules
      SET refresh_status = 'paused',
          pause_reason = CASE
            WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive'
            WHEN NOT coalesce(v_item_published, false) THEN 'item_not_published'
            WHEN NOT coalesce(v_item_public, false) THEN 'item_not_public'
            ELSE 'entitlement_exhausted'
          END,
          updated_at = v_now
      WHERE id = rec.id;
      v_paused := v_paused + 1;
      CONTINUE;
    END IF;

    v_stagger_minutes := abs(('x' || substr(md5(coalesce(rec.listing_id, rec.service_id)::text), 1, 6))::bit(24)::integer) % 45;
    v_next := v_now + make_interval(hours => v_interval, mins => v_stagger_minutes);

    IF rec.item_kind = 'product' THEN
      UPDATE public.listings
      SET last_discovery_refresh_at = v_now,
          refresh_count = refresh_count + 1
      WHERE id = rec.listing_id AND status = 'published';
      v_refreshed_products := v_refreshed_products + 1;
    ELSE
      UPDATE public.services
      SET last_discovery_refresh_at = v_now,
          refresh_count = refresh_count + 1
      WHERE id = rec.service_id AND status = 'published';
      v_refreshed_services := v_refreshed_services + 1;
    END IF;

    UPDATE public.listing_refresh_schedules
    SET last_refresh_at = v_now,
        next_refresh_at = v_next,
        interval_hours = v_interval,
        subscription_id = v_sub_id,
        refresh_count = refresh_count + 1,
        updated_at = v_now
    WHERE id = rec.id;

    INSERT INTO public.listing_refresh_events (
      schedule_id, item_kind, listing_id, service_id, seller_id,
      interval_hours, refreshed_at, next_refresh_at
    )
    VALUES (
      rec.id, rec.item_kind, rec.listing_id, rec.service_id, rec.seller_id,
      v_interval, v_now, v_next
    );
  END LOOP;

  RETURN jsonb_build_object(
    'processed_count', v_refreshed_products + v_refreshed_services + v_paused,
    'refreshed_products', v_refreshed_products,
    'refreshed_services', v_refreshed_services,
    'paused_count', v_paused,
    'executed_at', v_now
  );
END;
$function$;

COMMIT;
