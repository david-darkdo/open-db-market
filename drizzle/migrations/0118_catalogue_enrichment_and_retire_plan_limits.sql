-- ============================================================
-- Zitro Market — Final Economy Activation (Part 1)
-- Migration 0118:
--   1. Retire old subscription active-listing / category / subcategory
--      blocks on draft creation and catalogue publishing.
--   2. Enforce backend-authoritative progressive enrichment thresholds
--      with seller row concurrency locking:
--      - Categories: >= 6 qualifying published items per activated category
--        before activating a new distinct category.
--      - Subcategories (within parent category): first 4 subcategories freely
--        activatable; >= 3 qualifying published items in each active
--        subcategory before activating a 5th+ distinct subcategory.
--      - Product families (catalogue_families): zero activation-count limit.
--   3. Expose get_seller_enrichment_progress and updated usage RPCs.
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0117)
-- ============================================================

-- Ensure services have the same transactional seller row lock before category/subcategory guards
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid = 'public.services'::regclass
      AND tgname = 'a01_service_quota_lock'
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER a01_service_quota_lock
      BEFORE INSERT OR UPDATE ON public.services
      FOR EACH ROW EXECUTE FUNCTION public.listing_quota_lock();
  END IF;
END $$;

-- 1. Retire subscription active-listing count block from listings_guard()
--    Preserves ownership, niche/category/subcategory/family integrity, moderation,
--    primary-image, and 6-attribute specification protections.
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

-- Retire subscription active-service count block from service_quota_guard()
CREATE OR REPLACE FUNCTION public.service_quota_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  becoming_published boolean;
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
  IF becoming_published THEN
    PERFORM 1 FROM public.sellers WHERE id = NEW.seller_id FOR UPDATE;
    NEW.quota_paused_at := NULL;
    NEW.quota_pause_reason := NULL;
    NEW.published_at := coalesce(NEW.published_at, now());
    NEW.last_discovery_refresh_at := coalesce(NEW.last_discovery_refresh_at, NEW.published_at, now());
  END IF;
  RETURN NEW;
END;
$function$;

-- Ensure media_entitlement_guard uses clean generic caps (minimum 6 images / 2 videos)
-- and never surfaces obsolete subscription upgrade messaging
CREATE OR REPLACE FUNCTION public.media_entitlement_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  sid uuid;
  k public.media_kind;
  n int;
  lim int;
  key text;
BEGIN
  SELECT kind INTO k FROM public.media_assets WHERE id = NEW.media_id;
  IF TG_TABLE_NAME = 'listing_media' THEN
    SELECT seller_id INTO sid FROM public.listings WHERE id = NEW.listing_id;
    SELECT count(*) INTO n FROM public.listing_media lm JOIN public.media_assets m ON m.id=lm.media_id WHERE lm.listing_id=NEW.listing_id AND m.kind=k AND lm.id<>NEW.id;
    key := CASE WHEN k='video' THEN 'max_videos_per_listing' ELSE 'max_images_per_listing' END;
  ELSE
    SELECT seller_id INTO sid FROM public.services WHERE id = NEW.service_id;
    SELECT count(*) INTO n FROM public.service_media sm JOIN public.media_assets m ON m.id=sm.media_id WHERE sm.service_id=NEW.service_id AND m.kind=k AND sm.id<>NEW.id;
    key := CASE WHEN k='video' THEN 'max_service_videos' ELSE 'max_service_images' END;
  END IF;

  lim := greatest(
    coalesce(public.seller_entitlement(sid, key), 0),
    CASE WHEN k = 'video' THEN 2 ELSE 8 END
  );

  IF n >= lim THEN
    RAISE EXCEPTION 'MEDIA_LIMIT_REACHED: maximum % % allowed per item', lim, CASE WHEN k='video' THEN 'videos' ELSE 'images' END;
  END IF;
  RETURN NEW;
END $function$;

-- 2. Progressive Category Enrichment Guard (6 qualifying published items per category)
CREATE OR REPLACE FUNCTION public.listing_category_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_is_already_activated boolean;
  v_incomplete_count int;
  v_incomplete_cat text;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
    OR coalesce(current_setting('app.admin_taxonomy_repair', true), '') = 'true'
    OR (OLD.status = 'published' AND NEW.status = 'published' AND NEW.category_id IS NOT DISTINCT FROM OLD.category_id)
  ) THEN
    RETURN NEW;
  END IF;

  -- Lock seller row to serialize concurrent publishes
  PERFORM 1 FROM public.sellers WHERE id = NEW.seller_id FOR UPDATE;

  IF NEW.status = 'published' AND NEW.category_id IS NOT NULL THEN
    -- Category is already activated if seller already has >= 1 qualifying published item in it
    SELECT EXISTS (
      SELECT 1 FROM public.listings
      WHERE seller_id = NEW.seller_id
        AND status = 'published'
        AND id <> NEW.id
        AND category_id = NEW.category_id
    ) INTO v_is_already_activated;

    IF NOT v_is_already_activated THEN
      -- Check if every previously activated category has reached >= 6 qualifying published items
      SELECT count(*), min(cat_name)
      INTO v_incomplete_count, v_incomplete_cat
      FROM (
        SELECT l.category_id, c.name AS cat_name, count(*) AS cnt
        FROM public.listings l
        JOIN public.categories c ON c.id = l.category_id
        WHERE l.seller_id = NEW.seller_id
          AND l.status = 'published'
          AND l.id <> NEW.id
          AND l.category_id IS NOT NULL
        GROUP BY l.category_id, c.name
        HAVING count(*) < 6
      ) sub;

      IF coalesce(v_incomplete_count, 0) > 0 THEN
        RAISE EXCEPTION 'ENRICHMENT_CATEGORY_THRESHOLD: Publish at least 6 qualifying products in "%" (and all % active categor% below 6) before activating another category',
          coalesce(v_incomplete_cat, 'your current category'),
          v_incomplete_count,
          CASE WHEN v_incomplete_count = 1 THEN 'y' ELSE 'ies' END;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.service_category_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_is_already_activated boolean;
  v_incomplete_count int;
  v_incomplete_cat text;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
    OR coalesce(current_setting('app.admin_taxonomy_repair', true), '') = 'true'
    OR (OLD.status = 'published' AND NEW.status = 'published' AND NEW.category_id IS NOT DISTINCT FROM OLD.category_id)
  ) THEN
    RETURN NEW;
  END IF;

  PERFORM 1 FROM public.sellers WHERE id = NEW.seller_id FOR UPDATE;

  IF NEW.status = 'published' AND NEW.category_id IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM public.services
      WHERE seller_id = NEW.seller_id
        AND status = 'published'
        AND id <> NEW.id
        AND category_id = NEW.category_id
    ) INTO v_is_already_activated;

    IF NOT v_is_already_activated THEN
      SELECT count(*), min(cat_name)
      INTO v_incomplete_count, v_incomplete_cat
      FROM (
        SELECT sv.category_id, c.name AS cat_name, count(*) AS cnt
        FROM public.services sv
        JOIN public.categories c ON c.id = sv.category_id
        WHERE sv.seller_id = NEW.seller_id
          AND sv.status = 'published'
          AND sv.id <> NEW.id
          AND sv.category_id IS NOT NULL
        GROUP BY sv.category_id, c.name
        HAVING count(*) < 6
      ) sub;

      IF coalesce(v_incomplete_count, 0) > 0 THEN
        RAISE EXCEPTION 'ENRICHMENT_CATEGORY_THRESHOLD: Publish at least 6 qualifying services in "%" before activating another category',
          coalesce(v_incomplete_cat, 'your current category');
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

-- 3. Progressive Subcategory Enrichment Guard (within parent category: 4 subcategories freely
--    activatable; >= 3 qualifying published items in each active subcategory before activating 5th+)
CREATE OR REPLACE FUNCTION public.listing_subcategory_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_is_already_activated boolean;
  v_active_subcat_count int;
  v_incomplete_count int;
  v_incomplete_sub text;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
    OR coalesce(current_setting('app.admin_taxonomy_repair', true), '') = 'true'
    OR (
      OLD.status = 'published'
      AND NEW.status = 'published'
      AND NEW.category_id IS NOT DISTINCT FROM OLD.category_id
      AND NEW.subcategory_id IS NOT DISTINCT FROM OLD.subcategory_id
    )
  ) THEN
    RETURN NEW;
  END IF;

  PERFORM 1 FROM public.sellers WHERE id = NEW.seller_id FOR UPDATE;

  IF NEW.status = 'published' AND NEW.category_id IS NOT NULL AND NEW.subcategory_id IS NOT NULL THEN
    -- Must scope strictly within parent category_id
    SELECT EXISTS (
      SELECT 1 FROM public.listings
      WHERE seller_id = NEW.seller_id
        AND status = 'published'
        AND id <> NEW.id
        AND category_id = NEW.category_id
        AND subcategory_id = NEW.subcategory_id
    ) INTO v_is_already_activated;

    IF NOT v_is_already_activated THEN
      SELECT count(DISTINCT subcategory_id) INTO v_active_subcat_count
      FROM public.listings
      WHERE seller_id = NEW.seller_id
        AND status = 'published'
        AND id <> NEW.id
        AND category_id = NEW.category_id
        AND subcategory_id IS NOT NULL;

      IF coalesce(v_active_subcat_count, 0) >= 4 THEN
        SELECT count(*), min(sub_name)
        INTO v_incomplete_count, v_incomplete_sub
        FROM (
          SELECT l.subcategory_id, sc.name AS sub_name, count(*) AS cnt
          FROM public.listings l
          JOIN public.subcategories sc ON sc.id = l.subcategory_id
          WHERE l.seller_id = NEW.seller_id
            AND l.status = 'published'
            AND l.id <> NEW.id
            AND l.category_id = NEW.category_id
            AND l.subcategory_id IS NOT NULL
          GROUP BY l.subcategory_id, sc.name
          HAVING count(*) < 3
        ) sub;

        IF coalesce(v_incomplete_count, 0) > 0 THEN
          RAISE EXCEPTION 'ENRICHMENT_SUBCATEGORY_THRESHOLD: Publish at least 3 qualifying products in "%" (and each active subcategory in this category) before unlocking a 5th subcategory',
            coalesce(v_incomplete_sub, 'your active subcategories');
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.service_subcategory_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_is_already_activated boolean;
  v_active_subcat_count int;
  v_incomplete_count int;
  v_incomplete_sub text;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
    OR coalesce(current_setting('app.admin_taxonomy_repair', true), '') = 'true'
    OR (
      OLD.status = 'published'
      AND NEW.status = 'published'
      AND NEW.category_id IS NOT DISTINCT FROM OLD.category_id
      AND NEW.subcategory_id IS NOT DISTINCT FROM OLD.subcategory_id
    )
  ) THEN
    RETURN NEW;
  END IF;

  PERFORM 1 FROM public.sellers WHERE id = NEW.seller_id FOR UPDATE;

  IF NEW.status = 'published' AND NEW.category_id IS NOT NULL AND NEW.subcategory_id IS NOT NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM public.services
      WHERE seller_id = NEW.seller_id
        AND status = 'published'
        AND id <> NEW.id
        AND category_id = NEW.category_id
        AND subcategory_id = NEW.subcategory_id
    ) INTO v_is_already_activated;

    IF NOT v_is_already_activated THEN
      SELECT count(DISTINCT subcategory_id) INTO v_active_subcat_count
      FROM public.services
      WHERE seller_id = NEW.seller_id
        AND status = 'published'
        AND id <> NEW.id
        AND category_id = NEW.category_id
        AND subcategory_id IS NOT NULL;

      IF coalesce(v_active_subcat_count, 0) >= 4 THEN
        SELECT count(*), min(sub_name)
        INTO v_incomplete_count, v_incomplete_sub
        FROM (
          SELECT sv.subcategory_id, sc.name AS sub_name, count(*) AS cnt
          FROM public.services sv
          JOIN public.subcategories sc ON sc.id = sv.subcategory_id
          WHERE sv.seller_id = NEW.seller_id
            AND sv.status = 'published'
            AND sv.id <> NEW.id
            AND sv.category_id = NEW.category_id
            AND sv.subcategory_id IS NOT NULL
          GROUP BY sv.subcategory_id, sc.name
          HAVING count(*) < 3
        ) sub;

        IF coalesce(v_incomplete_count, 0) > 0 THEN
          RAISE EXCEPTION 'ENRICHMENT_SUBCATEGORY_THRESHOLD: Publish at least 3 qualifying services in "%" before unlocking another subcategory in this category',
            coalesce(v_incomplete_sub, 'your active subcategories');
        END IF;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

-- 4. Authoritative Catalogue Enrichment Progress RPC
CREATE OR REPLACE FUNCTION public.get_seller_enrichment_progress(p_seller_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller public.sellers;
  v_mode text;
  v_cats jsonb := '[]'::jsonb;
  v_subcats jsonb := '[]'::jsonb;
  v_can_unlock_cat boolean := true;
  v_incomplete_cat_count int := 0;
  v_active_cat_count int := 0;
  v_draft_count int := 0;
  v_published_count int := 0;
BEGIN
  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id;
  IF v_seller.id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'error', 'SELLER_NOT_FOUND');
  END IF;

  IF auth.uid() IS NOT NULL AND NOT public._is_trusted_backend() AND NOT public.is_admin() AND v_seller.owner_id <> auth.uid() THEN
    RETURN jsonb_build_object('ok', false, 'error', 'FORBIDDEN');
  END IF;

  v_mode := v_seller.mode::text;

  IF v_mode = 'service' THEN
    SELECT count(*) FILTER (WHERE status = 'draft'), count(*) FILTER (WHERE status = 'published')
    INTO v_draft_count, v_published_count
    FROM public.services WHERE seller_id = p_seller_id;

    WITH cat_counts AS (
      SELECT sv.category_id, c.name, c.slug, count(*)::int AS qualifying_count
      FROM public.services sv
      JOIN public.categories c ON c.id = sv.category_id
      WHERE sv.seller_id = p_seller_id AND sv.status = 'published' AND sv.category_id IS NOT NULL
      GROUP BY sv.category_id, c.name, c.slug
      ORDER BY min(coalesce(sv.published_at, sv.created_at)) ASC
    )
    SELECT
      coalesce(jsonb_agg(jsonb_build_object(
        'category_id', category_id,
        'name', name,
        'slug', slug,
        'qualifying_count', qualifying_count,
        'threshold', 6,
        'remaining', greatest(0, 6 - qualifying_count),
        'qualified', qualifying_count >= 6
      )), '[]'::jsonb),
      count(*)::int,
      count(*) FILTER (WHERE qualifying_count < 6)::int
    INTO v_cats, v_active_cat_count, v_incomplete_cat_count
    FROM cat_counts;

    WITH sub_counts AS (
      SELECT sv.category_id, c.name AS category_name, sv.subcategory_id, sc.name, sc.slug, count(*)::int AS qualifying_count
      FROM public.services sv
      JOIN public.categories c ON c.id = sv.category_id
      JOIN public.subcategories sc ON sc.id = sv.subcategory_id
      WHERE sv.seller_id = p_seller_id AND sv.status = 'published' AND sv.subcategory_id IS NOT NULL
      GROUP BY sv.category_id, c.name, sv.subcategory_id, sc.name, sc.slug
      ORDER BY min(coalesce(sv.published_at, sv.created_at)) ASC
    )
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'category_id', category_id,
      'category_name', category_name,
      'subcategory_id', subcategory_id,
      'name', name,
      'slug', slug,
      'qualifying_count', qualifying_count,
      'threshold', 3,
      'remaining', greatest(0, 3 - qualifying_count),
      'qualified', qualifying_count >= 3
    )), '[]'::jsonb)
    INTO v_subcats
    FROM sub_counts;
  ELSE
    SELECT count(*) FILTER (WHERE status = 'draft'), count(*) FILTER (WHERE status = 'published')
    INTO v_draft_count, v_published_count
    FROM public.listings WHERE seller_id = p_seller_id;

    WITH cat_counts AS (
      SELECT l.category_id, c.name, c.slug, count(*)::int AS qualifying_count
      FROM public.listings l
      JOIN public.categories c ON c.id = l.category_id
      WHERE l.seller_id = p_seller_id AND l.status = 'published' AND l.category_id IS NOT NULL
      GROUP BY l.category_id, c.name, c.slug
      ORDER BY min(coalesce(l.published_at, l.created_at)) ASC
    )
    SELECT
      coalesce(jsonb_agg(jsonb_build_object(
        'category_id', category_id,
        'name', name,
        'slug', slug,
        'qualifying_count', qualifying_count,
        'threshold', 6,
        'remaining', greatest(0, 6 - qualifying_count),
        'qualified', qualifying_count >= 6
      )), '[]'::jsonb),
      count(*)::int,
      count(*) FILTER (WHERE qualifying_count < 6)::int
    INTO v_cats, v_active_cat_count, v_incomplete_cat_count
    FROM cat_counts;

    WITH sub_counts AS (
      SELECT l.category_id, c.name AS category_name, l.subcategory_id, sc.name, sc.slug, count(*)::int AS qualifying_count
      FROM public.listings l
      JOIN public.categories c ON c.id = l.category_id
      JOIN public.subcategories sc ON sc.id = l.subcategory_id
      WHERE l.seller_id = p_seller_id AND l.status = 'published' AND l.subcategory_id IS NOT NULL
      GROUP BY l.category_id, c.name, l.subcategory_id, sc.name, sc.slug
      ORDER BY min(coalesce(l.published_at, l.created_at)) ASC
    )
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'category_id', category_id,
      'category_name', category_name,
      'subcategory_id', subcategory_id,
      'name', name,
      'slug', slug,
      'qualifying_count', qualifying_count,
      'threshold', 3,
      'remaining', greatest(0, 3 - qualifying_count),
      'qualified', qualifying_count >= 3
    )), '[]'::jsonb)
    INTO v_subcats
    FROM sub_counts;
  END IF;

  v_can_unlock_cat := (v_incomplete_cat_count = 0);

  RETURN jsonb_build_object(
    'ok', true,
    'seller_id', p_seller_id,
    'mode', v_mode,
    'draft_count', v_draft_count,
    'published_count', v_published_count,
    'category_threshold', 6,
    'subcategory_threshold', 3,
    'subcategory_free_slots_per_category', 4,
    'active_categories_count', v_active_cat_count,
    'can_activate_new_category', v_can_unlock_cat,
    'incomplete_categories_count', v_incomplete_cat_count,
    'categories', v_cats,
    'subcategories', v_subcats
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_seller_enrichment_progress(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_seller_enrichment_progress(uuid) TO authenticated;

-- Update legacy category/subcategory usage helpers so ListingWizard/ServiceStudio consume
-- the new progressive enrichment policy seamlessly without old Plan Limit locks
CREATE OR REPLACE FUNCTION public.get_seller_category_usage(p_seller_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_prog jsonb;
  v_used_cats uuid[];
  v_can_unlock boolean;
BEGIN
  v_prog := public.get_seller_enrichment_progress(p_seller_id);
  IF NOT coalesce((v_prog->>'ok')::boolean, false) THEN
    RETURN v_prog;
  END IF;

  SELECT coalesce(array_agg((elem->>'category_id')::uuid), ARRAY[]::uuid[])
  INTO v_used_cats
  FROM jsonb_array_elements(coalesce(v_prog->'categories', '[]'::jsonb)) elem;

  v_can_unlock := coalesce((v_prog->>'can_activate_new_category')::boolean, true);

  RETURN jsonb_build_object(
    'mode', v_prog->>'mode',
    'key', 'enrichment_category_threshold',
    'limit', 6,
    'used_count', coalesce((v_prog->>'active_categories_count')::int, 0),
    'used_category_ids', v_used_cats,
    'remaining', CASE WHEN v_can_unlock THEN 1 ELSE 0 END,
    'is_at_limit', NOT v_can_unlock,
    'enrichment', v_prog
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_seller_subcategory_usage(p_seller_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_prog jsonb;
  v_used_subcats uuid[];
BEGIN
  v_prog := public.get_seller_enrichment_progress(p_seller_id);
  IF NOT coalesce((v_prog->>'ok')::boolean, false) THEN
    RETURN v_prog;
  END IF;

  SELECT coalesce(array_agg((elem->>'subcategory_id')::uuid), ARRAY[]::uuid[])
  INTO v_used_subcats
  FROM jsonb_array_elements(coalesce(v_prog->'subcategories', '[]'::jsonb)) elem;

  RETURN jsonb_build_object(
    'mode', v_prog->>'mode',
    'key', 'enrichment_subcategory_threshold',
    'limit', 3,
    'used_count', coalesce(array_length(v_used_subcats, 1), 0),
    'used_subcategory_ids', v_used_subcats,
    'remaining', 4,
    'is_at_limit', false,
    'enrichment', v_prog
  );
END;
$function$;
