-- ===== 0031_discovery_intelligent_search_and_refresh.sql =====
-- 1. Enable unaccent extension for international/accent-insensitive search normalization
CREATE EXTENSION IF NOT EXISTS unaccent WITH SCHEMA extensions;

-- 2. Extend plan_entitlements check constraint to include auto_refresh_interval_hours
ALTER TABLE public.plan_entitlements DROP CONSTRAINT IF EXISTS plan_entitlements_key_check;
ALTER TABLE public.plan_entitlements ADD CONSTRAINT plan_entitlements_key_check CHECK (
  key = ANY (ARRAY[
    'max_active_listings',
    'max_images_per_listing',
    'max_videos_per_listing',
    'max_families',
    'max_active_services',
    'max_service_images',
    'max_service_videos',
    'featured_slots',
    'max_categories',
    'max_service_categories',
    'auto_refresh_interval_hours'
  ]::text[])
);

-- 3. Seed default auto_refresh_interval_hours across all Product and Service plans
DO $$
DECLARE
  rec RECORD;
  v_hours integer;
BEGIN
  FOR rec IN SELECT id, code, target_mode, is_default FROM public.plans LOOP
    v_hours := CASE rec.code
      WHEN 'free' THEN 48
      WHEN 'pro' THEN 24
      WHEN 'gold' THEN 18
      WHEN 'platinum' THEN 12
      WHEN 'diamond' THEN 8
      WHEN 'sovereign' THEN 6
      WHEN 'free_service' THEN 48
      WHEN 'pro_service' THEN 24
      WHEN 'master_service' THEN 18
      WHEN 'elite_service' THEN 12
      WHEN 'prestige_service' THEN 8
      WHEN 'royal_service' THEN 6
      ELSE CASE WHEN rec.is_default THEN 48 ELSE 24 END
    END;

    INSERT INTO public.plan_entitlements (plan_id, key, int_value)
    VALUES (rec.id, 'auto_refresh_interval_hours', v_hours)
    ON CONFLICT (plan_id, key) DO UPDATE
      SET int_value = CASE
        WHEN public.plan_entitlements.int_value IS NULL OR public.plan_entitlements.int_value <= 0
        THEN EXCLUDED.int_value
        ELSE public.plan_entitlements.int_value
      END;
  END LOOP;
END $$;

-- 4. Helper function: Resolve effective auto_refresh_interval_hours for a seller
CREATE OR REPLACE FUNCTION public.seller_refresh_interval_hours(_seller uuid)
RETURNS integer
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT CASE
    WHEN NOT EXISTS (
      SELECT 1 FROM public.sellers WHERE id = _seller AND status = 'active'
    ) THEN 0
    ELSE GREATEST(
      1,
      COALESCE(
        NULLIF(public.seller_entitlement(_seller, 'auto_refresh_interval_hours'), 0),
        (
          SELECT e.int_value
          FROM public.sellers s
          JOIN public.plans p ON p.is_default AND p.is_active AND p.target_mode = s.mode
          JOIN public.plan_entitlements e ON e.plan_id = p.id AND e.key = 'auto_refresh_interval_hours'
          WHERE s.id = _seller
          LIMIT 1
        ),
        48
      )
    )
  END;
$$;

GRANT EXECUTE ON FUNCTION public.seller_refresh_interval_hours(uuid) TO anon, authenticated, service_role;

-- 5. Preserve updated_at when executing background discovery refreshes
CREATE OR REPLACE FUNCTION public.touch_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public'
AS $$
BEGIN
  IF coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true' THEN
    RETURN NEW;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

-- 6. Add discovery refresh and search columns to listings and services
ALTER TABLE public.listings
  ADD COLUMN IF NOT EXISTS last_discovery_refresh_at timestamptz,
  ADD COLUMN IF NOT EXISTS refresh_count integer NOT NULL DEFAULT 0;

ALTER TABLE public.services
  ADD COLUMN IF NOT EXISTS last_discovery_refresh_at timestamptz,
  ADD COLUMN IF NOT EXISTS refresh_count integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS quality_score integer NOT NULL DEFAULT 5,
  ADD COLUMN IF NOT EXISTS search_text text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS search_tsv tsvector;

CREATE INDEX IF NOT EXISTS listings_discovery_refresh_idx
  ON public.listings (status, last_discovery_refresh_at DESC, id)
  WHERE status = 'published';

CREATE INDEX IF NOT EXISTS services_discovery_refresh_idx
  ON public.services (status, last_discovery_refresh_at DESC, id)
  WHERE status = 'published';

CREATE INDEX IF NOT EXISTS services_tsv_idx
  ON public.services USING gin (search_tsv);

CREATE INDEX IF NOT EXISTS services_text_trgm_idx
  ON public.services USING gin (search_text extensions.gin_trgm_ops);

-- 7. Measurement & Dimension Normalizer in SQL
CREATE OR REPLACE FUNCTION public.extract_normalized_dimensions(p_text text)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
SET search_path TO 'public'
AS $$
DECLARE
  m text[];
  d1 integer;
  d2 integer;
  u text;
  tokens text[] := ARRAY[]::text[];
BEGIN
  IF p_text IS NULL OR btrim(p_text) = '' THEN
    RETURN '';
  END IF;

  FOR m IN
    SELECT regexp_matches(
      lower(p_text),
      '(\d{1,4})\s*(?:x|by|\*|×)\s*(\d{1,4})\s*(cm|mm|m|inch|in|ft)?',
      'g'
    )
  LOOP
    BEGIN
      d1 := m[1]::integer;
      d2 := m[2]::integer;
      u := coalesce(m[3], '');
      IF d1 > 0 AND d2 > 0 THEN
        tokens := array_append(tokens, d1::text || 'x' || d2::text);
        tokens := array_append(tokens, d2::text || 'x' || d1::text);
        tokens := array_append(tokens, d1::text || ' x ' || d2::text);
        IF u <> '' THEN
          tokens := array_append(tokens, d1::text || 'x' || d2::text || u);
          tokens := array_append(tokens, d2::text || 'x' || d1::text || u);
        END IF;
        -- Cross-convert common tile/material dimensions between cm, mm, and feet shorthand (2x2 -> 60x60, 2x4 -> 60x120)
        IF (d1 = 2 AND d2 = 2) AND u IN ('', 'ft') THEN
          tokens := array_append(tokens, '60x60');
          tokens := array_append(tokens, '60 x 60');
          tokens := array_append(tokens, '60x60cm');
          tokens := array_append(tokens, '600x600');
          tokens := array_append(tokens, '600x600mm');
        ELSIF ((d1 = 2 AND d2 = 4) OR (d1 = 4 AND d2 = 2)) AND u IN ('', 'ft') THEN
          tokens := array_append(tokens, '60x120');
          tokens := array_append(tokens, '60 x 120');
          tokens := array_append(tokens, '60x120cm');
          tokens := array_append(tokens, '600x1200');
          tokens := array_append(tokens, '600x1200mm');
        ELSIF u = 'cm' OR (u = '' AND d1 BETWEEN 10 AND 300 AND d2 BETWEEN 10 AND 300) THEN
          tokens := array_append(tokens, d1::text || 'x' || d2::text || 'cm');
          tokens := array_append(tokens, (d1 * 10)::text || 'x' || (d2 * 10)::text);
          tokens := array_append(tokens, (d1 * 10)::text || 'x' || (d2 * 10)::text || 'mm');
        ELSIF u = 'mm' OR (u = '' AND d1 >= 100 AND d2 >= 100 AND d1 % 10 = 0 AND d2 % 10 = 0) THEN
          tokens := array_append(tokens, d1::text || 'x' || d2::text || 'mm');
          tokens := array_append(tokens, (d1 / 10)::text || 'x' || (d2 / 10)::text);
          tokens := array_append(tokens, (d1 / 10)::text || 'x' || (d2 / 10)::text || 'cm');
        END IF;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      CONTINUE;
    END;
  END LOOP;

  IF array_length(tokens, 1) IS NULL THEN
    RETURN '';
  END IF;

  SELECT string_agg(DISTINCT tok, ' ') INTO u FROM unnest(tokens) AS tok;
  RETURN coalesce(u, '');
END;
$$;

GRANT EXECUTE ON FUNCTION public.extract_normalized_dimensions(text) TO anon, authenticated, service_role;

-- 8. Seed Comprehensive Marketplace Synonym & Alternative-Name Vocabulary
INSERT INTO public.search_synonyms (term, expansions)
VALUES
  ('wc', ARRAY['water closet', 'toilet', 'commode', 'sanitary ware', 'lavatory', 'cistern', 'restroom', 'bathroom']),
  ('water closet', ARRAY['wc', 'toilet', 'commode', 'one piece toilet', 'two piece toilet', 'wall hung toilet', 'sanitary ware']),
  ('toilet', ARRAY['water closet', 'wc', 'commode', 'sanitary ware', 'lavatory', 'smart toilet', 'bidet', 'cistern']),
  ('toilets', ARRAY['toilet', 'water closet', 'wc', 'commode', 'sanitary ware', 'lavatory']),
  ('commode', ARRAY['toilet', 'water closet', 'wc', 'sanitary ware', 'lavatory']),
  ('lavatory', ARRAY['toilet', 'water closet', 'wc', 'wash basin', 'basin', 'sanitary ware']),
  ('bidet', ARRAY['toilet', 'water closet', 'smart toilet', 'sanitary ware', 'bathroom']),
  ('basin', ARRAY['wash hand basin', 'washbasin', 'wash basin', 'sink', 'vanity basin', 'countertop basin', 'pedestal basin', 'sanitary ware']),
  ('basins', ARRAY['basin', 'wash hand basin', 'washbasin', 'wash basin', 'vanity basin', 'countertop basin', 'pedestal basin']),
  ('washbasin', ARRAY['wash basin', 'wash hand basin', 'basin', 'countertop basin', 'pedestal basin', 'vanity', 'sanitary ware']),
  ('wash hand basin', ARRAY['washbasin', 'wash basin', 'basin', 'countertop basin', 'pedestal basin', 'vanity basin', 'sanitary ware']),
  ('vanity', ARRAY['vanity basin', 'cabinet basin', 'wash basin', 'bathroom cabinet', 'countertop basin']),
  ('pedestal', ARRAY['pedestal basin', 'wash hand basin', 'wash basin', 'standing basin', 'sanitary ware']),
  ('sink', ARRAY['kitchen sink', 'wash basin', 'washbasin', 'workstation sink', 'nano sink', 'double bowl', 'single bowl', 'culinary']),
  ('sinks', ARRAY['sink', 'kitchen sink', 'wash basin', 'workstation sink', 'nano sink', 'stainless sink']),
  ('kitchen sink', ARRAY['sink', 'workstation sink', 'nano sink', 'double bowl', 'single bowl', 'waterfall sink', 'stainless steel sink']),
  ('faucet', ARRAY['tap', 'mixer', 'water tap', 'pillar tap', 'kitchen mixer', 'basin mixer', 'shower mixer']),
  ('tap', ARRAY['faucet', 'mixer', 'water tap', 'pillar tap', 'basin mixer', 'kitchen tap']),
  ('mixer', ARRAY['faucet', 'tap', 'basin mixer', 'kitchen mixer', 'shower mixer']),
  ('tile', ARRAY['tiles', 'porcelain', 'ceramic', 'vitrified', 'floor tile', 'wall tile', 'marble', 'slab', 'granite']),
  ('tiles', ARRAY['tile', 'porcelain', 'ceramic', 'vitrified', 'floor tile', 'wall tile', 'marble', 'slab', 'granite']),
  ('porcelain', ARRAY['tile', 'tiles', 'vitrified', 'ceramic', 'glazed', 'polished', 'matt', 'marble', 'floor tile']),
  ('ceramic', ARRAY['tile', 'tiles', 'porcelain', 'wall tile', 'floor tile', 'glazed', 'vitrified']),
  ('vitrified', ARRAY['porcelain', 'tile', 'tiles', 'floor tile', 'polished tile', 'ceramic']),
  ('marble', ARRAY['tile', 'tiles', 'porcelain', 'granite', 'onyx', 'carrara', 'calacatta', 'stone', 'slab']),
  ('granite', ARRAY['marble', 'stone', 'tile', 'tiles', 'porcelain', 'slab']),
  ('2x2', ARRAY['60x60', '60 x 60 cm', '600x600', 'floor tile', 'tiles']),
  ('60by60', ARRAY['60x60', '60 x 60 cm', '600x600', 'tiles']),
  ('60by120', ARRAY['60x120', '60 x 120 cm', '600x1200', 'tiles']),
  ('40by40', ARRAY['40x40', '40 x 40 cm', '400x400', 'tiles']),
  ('30by60', ARRAY['30x60', '30 x 60 cm', '300x600', 'tiles']),
  ('door', ARRAY['doors', 'security door', 'pivot door', 'wooden door', 'flush door', 'steel door', 'armored door', 'turkey door', 'entrance door', 'wpc door']),
  ('doors', ARRAY['door', 'security door', 'pivot door', 'wooden door', 'flush door', 'steel door', 'armored door', 'turkey door', 'entrance door']),
  ('turkey door', ARRAY['security door', 'armored door', 'steel door', 'pivot door', 'luxury door', 'entrance door', 'doors']),
  ('turkish door', ARRAY['security door', 'turkey door', 'armored door', 'steel door', 'pivot door', 'doors']),
  ('security door', ARRAY['armored door', 'steel door', 'turkey door', 'pivot door', 'entrance door', 'external door', 'doors']),
  ('armored door', ARRAY['security door', 'steel door', 'turkey door', 'pivot door', 'bulletproof door', 'doors']),
  ('pivot door', ARRAY['security door', 'entrance door', 'luxury door', 'turkey door', 'armored door', 'doors']),
  ('interior door', ARRAY['room door', 'wooden door', 'wpc door', 'flush door', 'panel door', 'mdf door', 'hdf door', 'doors']),
  ('room door', ARRAY['interior door', 'wooden door', 'wpc door', 'flush door', 'panel door', 'doors']),
  ('flush door', ARRAY['interior door', 'wooden door', 'wpc door', 'room door', 'mdf door', 'doors']),
  ('wpc', ARRAY['wood plastic composite', 'waterproof door', 'interior door', 'flush door', 'wooden door', 'fluted panel']),
  ('pop', ARRAY['plaster of paris', 'gypsum', 'ceiling', 'suspended ceiling', 'drywall', 'screeding']),
  ('plumber', ARRAY['plumbing', 'pipe fitting', 'sanitary installation', 'water heater', 'drainage', 'leak repair']),
  ('plumbing', ARRAY['plumber', 'pipe fitting', 'sanitary installation', 'bathroom installation', 'water system']),
  ('tiler', ARRAY['tiling', 'tile installation', 'flooring', 'marble installation', 'floor laying']),
  ('tiling', ARRAY['tiler', 'tile installation', 'flooring', 'marble laying', 'wall tiling']),
  ('electrician', ARRAY['electrical', 'wiring', 'inverter', 'solar installation', 'lighting', 'conduit']),
  ('electrical', ARRAY['electrician', 'wiring', 'inverter', 'solar', 'power installation', 'lighting']),
  ('painter', ARRAY['painting', 'screeding', 'wall finishing', 'wallpaper', 'interior decoration']),
  ('painting', ARRAY['painter', 'screeding', 'wall finishing', 'emulsion', 'satin', 'texcote']),
  ('carpenter', ARRAY['carpentry', 'woodwork', 'cabinetry', 'wardrobe', 'kitchen cabinet', 'door installation', 'roofing']),
  ('solar', ARRAY['inverter', 'solar panel', 'lithium battery', 'renewable energy', 'backup power', 'electrical']),
  ('cctv', ARRAY['security camera', 'surveillance', 'access control', 'smart lock', 'automation', 'intercom']),
  ('ac', ARRAY['air conditioner', 'hvac', 'cooling', 'split unit', 'ventilation']),
  ('oniks', ARRAY['oniks365', 'onyx', 'sanitary ware', 'toilet', 'sink', 'basin']),
  ('onyx', ARRAY['oniks365', 'oniks', 'marble', 'sanitary ware', 'toilet', 'sink', 'basin']),
  ('solidas', ARRAY['solidas tiles and marble', 'tiles', 'marble', 'doors', 'security door'])
ON CONFLICT (term) DO UPDATE
SET expansions = (
  SELECT array_agg(DISTINCT x)
  FROM unnest(public.search_synonyms.expansions || EXCLUDED.expansions) AS x
);

-- 9. Helper function: Expand a search query with synonyms, typo-matched concepts, and normalized dimensions
CREATE OR REPLACE FUNCTION public.expand_search_query(p_query text)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path TO 'public', 'extensions'
AS $$
DECLARE
  v_clean text;
  v_dims text;
  v_syns text;
BEGIN
  v_clean := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), coalesce(p_query, '')), '\s+', ' ', 'g')));
  IF v_clean = '' THEN
    RETURN '';
  END IF;

  v_dims := public.extract_normalized_dimensions(v_clean);

  SELECT string_agg(array_to_string(s.expansions, ' '), ' ')
  INTO v_syns
  FROM public.search_synonyms s
  WHERE position(' ' || s.term || ' ' IN ' ' || regexp_replace(v_clean, '[^a-z0-9]+', ' ', 'g') || ' ') > 0
     OR (char_length(s.term) >= 4 AND extensions.word_similarity(s.term, v_clean) >= 0.72);

  RETURN trim(both ' ' FROM concat_ws(' ', v_clean, v_dims, v_syns));
END;
$$;

GRANT EXECUTE ON FUNCTION public.expand_search_query(text) TO anon, authenticated, service_role;

-- 10. Update listing_category_guard, service_category_guard, listings_guard, and catalogue_search_enrichment
CREATE OR REPLACE FUNCTION public.listing_category_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_limit int;
  v_used_count int;
  v_is_already_used boolean;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR (OLD.status = 'published' AND NEW.status = 'published' AND NEW.category_id IS NOT DISTINCT FROM OLD.category_id)
  ) THEN
    RETURN NEW;
  END IF;

  IF NEW.status = 'published' AND NEW.category_id IS NOT NULL THEN
    v_limit := public.seller_entitlement(NEW.seller_id, 'max_categories');
    IF v_limit IS NOT NULL AND v_limit > 0 THEN
      SELECT EXISTS (
        SELECT 1 FROM public.listings
        WHERE seller_id = NEW.seller_id
          AND status = 'published'
          AND id <> NEW.id
          AND category_id = NEW.category_id
      ) INTO v_is_already_used;

      IF NOT v_is_already_used THEN
        SELECT count(DISTINCT category_id) INTO v_used_count
        FROM public.listings
        WHERE seller_id = NEW.seller_id
          AND status = 'published'
          AND id <> NEW.id
          AND category_id IS NOT NULL;

        IF v_used_count >= v_limit THEN
          RAISE EXCEPTION 'PLAN_LIMIT: your subscription plan allows up to % distinct product categories (currently using %)', v_limit, v_used_count;
        END IF;
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.service_category_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_limit int;
  v_used_count int;
  v_is_already_used boolean;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR (OLD.status = 'published' AND NEW.status = 'published' AND NEW.category_id IS NOT DISTINCT FROM OLD.category_id)
  ) THEN
    RETURN NEW;
  END IF;

  IF NEW.status = 'published' AND NEW.category_id IS NOT NULL THEN
    v_limit := public.seller_entitlement(NEW.seller_id, 'max_service_categories');
    IF v_limit IS NOT NULL AND v_limit > 0 THEN
      SELECT EXISTS (
        SELECT 1 FROM public.services
        WHERE seller_id = NEW.seller_id
          AND status = 'published'
          AND id <> NEW.id
          AND category_id = NEW.category_id
      ) INTO v_is_already_used;

      IF NOT v_is_already_used THEN
        SELECT count(DISTINCT category_id) INTO v_used_count
        FROM public.services
        WHERE seller_id = NEW.seller_id
          AND status = 'published'
          AND id <> NEW.id
          AND category_id IS NOT NULL;

        IF v_used_count >= v_limit THEN
          RAISE EXCEPTION 'PLAN_LIMIT: your subscription plan allows up to % distinct service categories (currently using %)', v_limit, v_used_count;
        END IF;
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.listings_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
declare
  s public.sellers; admin boolean := public.is_admin() or auth.uid() is null;
  cat_niche uuid; cat_name text; sub_name text; niche_name text; store_name text; st_city text; st_state text;
  missing text; img_count int; attrs_txt text; pub_count int; quota int; becoming_published boolean;
begin
  -- Fast-path for automated discovery refresh: preserve updated_at, published_at, created_at, and skip heavy re-index
  if tg_op = 'UPDATE'
     and coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
     and new.status = old.status
     and new.title = old.title
     and new.seller_id = old.seller_id then
    return new;
  end if;

  select * into s from public.sellers where id = new.seller_id;
  if s.id is null then raise exception 'INVALID_SELLER'; end if;
  if not admin and s.owner_id <> auth.uid() then raise exception 'FORBIDDEN: not your listing'; end if;
  if tg_op = 'UPDATE' and new.seller_id <> old.seller_id then raise exception 'LOCKED: listing seller cannot change'; end if;
  new.kind := s.mode;

  select c.niche_id, c.name, n.name into cat_niche, cat_name, niche_name from public.categories c join public.niches n on n.id = c.niche_id where c.id = new.category_id;
  if cat_niche is distinct from s.niche_id then raise exception 'CATEGORY_OUTSIDE_NICHE: category is not in your seller niche'; end if;
  if new.subcategory_id is not null then
    select name into sub_name from public.subcategories where id = new.subcategory_id and category_id = new.category_id;
    if sub_name is null then raise exception 'SUBCATEGORY_MISMATCH: subcategory does not belong to category'; end if;
  end if;
  if new.family_id is not null and not exists (select 1 from public.product_families where id = new.family_id and seller_id = new.seller_id) then
    raise exception 'FAMILY_MISMATCH: family belongs to another seller';
  end if;

  if not admin then
    if new.status = 'rejected' and (tg_op = 'INSERT' or old.status <> 'rejected') then raise exception 'FORBIDDEN: only admins can reject'; end if;
    if tg_op = 'UPDATE' and old.status = 'rejected' and new.status = 'published' then raise exception 'REJECTED: edit and resubmit as draft first'; end if;
    if tg_op = 'UPDATE' and new.moderation_note is distinct from old.moderation_note then raise exception 'FORBIDDEN: moderation note is admin-only'; end if;
  end if;

  if tg_op = 'INSERT' and (new.slug is null or new.slug = '') then
    new.slug := left(public.slugify(new.title), 80) || '-' || substr(replace(new.id::text,'-',''), 1, 6);
  end if;

  select display_name, city, state into store_name, st_city, st_state from public.storefronts where seller_id = new.seller_id;
  new.city := coalesce(nullif(new.city,''), st_city);
  new.state := coalesce(nullif(new.state,''), st_state);

  becoming_published := new.status = 'published' and (tg_op = 'INSERT' or old.status <> 'published');
  if new.status = 'published' then
    if tg_op = 'INSERT' then raise exception 'PUBLISH_REQUIRES_DRAFT: save as draft and add media first'; end if;
    if s.status <> 'active' then raise exception 'SELLER_SUSPENDED: seller is not active'; end if;
    if s.mode = 'product' and new.price_ngn is null then raise exception 'MISSING_FIELDS: price'; end if;
    if becoming_published or auth.uid() is not null then
      select string_agg(a.key, ',' order by a.sort_order) into missing
        from public.attribute_definitions a
        where a.category_id = new.category_id and a.is_required
          and (a.subcategory_id is null or a.subcategory_id = new.subcategory_id) and (a.family_id is null or a.family_id = new.catalogue_family_id) and a.is_active
          and not exists (select 1 from public.listing_attribute_values v where v.listing_id = new.id and v.attribute_id = a.id);
      if missing is not null then raise exception 'MISSING_ATTRIBUTES: %', missing; end if;
      if not exists (select 1 from public.listing_media lm join public.media_assets m on m.id = lm.media_id where lm.listing_id = new.id and lm.role = 'primary' and m.kind = 'image') then
        raise exception 'MISSING_PRIMARY_IMAGE: a primary image is required';
      end if;
    end if;
    if becoming_published then
      select count(*) into pub_count from public.listings where seller_id = new.seller_id and status = 'published' and id <> new.id;
      quota := public.seller_entitlement(new.seller_id, 'max_active_listings');
      if pub_count >= quota then raise exception 'PLAN_LIMIT: your plan allows % active listings', quota; end if;
      new.published_at := coalesce(new.published_at, now());
      new.last_discovery_refresh_at := coalesce(new.last_discovery_refresh_at, new.published_at, now());
    end if;
  end if;

  if new.last_discovery_refresh_at is null then
    new.last_discovery_refresh_at := coalesce(new.published_at, new.created_at, now());
  end if;

  select string_agg(coalesce(v.value_text, v.value_number::text || coalesce(' ' || a.unit, ''), case when v.value_bool then a.label end), ' ')
    into attrs_txt from public.listing_attribute_values v join public.attribute_definitions a on a.id = v.attribute_id where v.listing_id = new.id;
  select count(*) into img_count from public.listing_media where listing_id = new.id;

  new.quality_score := least(10, (case when char_length(new.description) >= 80 then 3 else 0 end) + least(img_count, 4) + (case when attrs_txt is not null then 3 else 0 end));
  new.search_text := lower(concat_ws(' ', new.title, cat_name, sub_name, niche_name, store_name, new.city, new.state, attrs_txt));
  new.search_tsv :=
      setweight(to_tsvector('english', coalesce(new.title,'')), 'A')
   || setweight(to_tsvector('english', concat_ws(' ', cat_name, sub_name, niche_name)), 'B')
   || setweight(to_tsvector('simple', coalesce(store_name,'')), 'B')
   || setweight(to_tsvector('english', concat_ws(' ', attrs_txt, new.city, new.state)), 'C')
   || setweight(to_tsvector('english', coalesce(new.description,'')), 'D');
  new.updated_at := now();

  if tg_op = 'UPDATE' and new.status <> old.status and auth.uid() is not null and s.owner_id <> auth.uid() then
    perform public.write_audit('listing.status', 'listing', new.id, jsonb_build_object('from', old.status, 'to', new.status, 'note', new.moderation_note));
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.catalogue_search_enrichment()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'extensions'
AS $$
DECLARE
  v_cat_family text;
  v_prod_family text;
  v_store_slug text;
  v_cat_slug text;
  v_sub_slug text;
  v_dims text;
BEGIN
  IF TG_OP = 'UPDATE' AND coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true' THEN
    RETURN NEW;
  END IF;

  SELECT name INTO v_cat_family FROM public.catalogue_families WHERE id = NEW.catalogue_family_id;
  SELECT name INTO v_prod_family FROM public.product_families WHERE id = NEW.family_id;
  SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = NEW.seller_id;
  SELECT slug INTO v_cat_slug FROM public.categories WHERE id = NEW.category_id;
  IF NEW.subcategory_id IS NOT NULL THEN
    SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = NEW.subcategory_id;
  END IF;

  v_dims := public.extract_normalized_dimensions(concat_ws(' ', NEW.title, NEW.description, NEW.search_text));

  NEW.search_text := lower(concat_ws(
    ' ',
    NEW.search_text,
    NEW.description,
    v_cat_family,
    v_prod_family,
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
    || setweight(to_tsvector('english', concat_ws(' ', v_cat_family, v_prod_family, replace(coalesce(v_store_slug, ''), '-', ' '))), 'B')
    || setweight(to_tsvector('simple', concat_ws(' ', NEW.description, NEW.origin_country, array_to_string(NEW.ships_to, ' '))), 'D');

  RETURN NEW;
END;
$$;

-- 11. Add Service Search Enrichment Trigger & Helpers
CREATE OR REPLACE FUNCTION public.service_search_enrichment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $$
DECLARE
  v_cat_name text;
  v_cat_slug text;
  v_sub_name text;
  v_sub_slug text;
  v_niche_name text;
  v_store_name text;
  v_store_slug text;
  v_st_city text;
  v_st_state text;
  v_attrs_txt text;
  v_media_count integer;
  v_dims text;
BEGIN
  IF TG_OP = 'UPDATE' AND coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true' THEN
    RETURN NEW;
  END IF;

  SELECT c.name, c.slug, n.name
  INTO v_cat_name, v_cat_slug, v_niche_name
  FROM public.categories c
  JOIN public.niches n ON n.id = c.niche_id
  WHERE c.id = NEW.category_id;

  IF NEW.subcategory_id IS NOT NULL THEN
    SELECT name, slug INTO v_sub_name, v_sub_slug
    FROM public.subcategories
    WHERE id = NEW.subcategory_id;
  END IF;

  SELECT display_name, slug, city, state
  INTO v_store_name, v_store_slug, v_st_city, v_st_state
  FROM public.storefronts
  WHERE seller_id = NEW.seller_id;

  NEW.city := coalesce(nullif(NEW.city, ''), v_st_city);
  NEW.state := coalesce(nullif(NEW.state, ''), v_st_state);

  IF NEW.last_discovery_refresh_at IS NULL THEN
    NEW.last_discovery_refresh_at := coalesce(NEW.published_at, NEW.created_at, now());
  END IF;

  SELECT string_agg(
    coalesce(
      v.value_text,
      v.value_number::text || coalesce(' ' || a.unit, ''),
      CASE WHEN v.value_bool THEN a.label END
    ),
    ' '
  )
  INTO v_attrs_txt
  FROM public.service_attribute_values v
  JOIN public.attribute_definitions a ON a.id = v.attribute_id
  WHERE v.service_id = NEW.id;

  SELECT count(*) INTO v_media_count
  FROM public.service_media
  WHERE service_id = NEW.id;

  v_dims := public.extract_normalized_dimensions(concat_ws(' ', NEW.title, NEW.description, v_attrs_txt));

  NEW.quality_score := least(
    10,
    (CASE WHEN char_length(coalesce(NEW.description, '')) >= 80 THEN 3 ELSE 1 END) +
    least(coalesce(v_media_count, 0), 4) +
    (CASE WHEN v_attrs_txt IS NOT NULL THEN 3 ELSE 0 END)
  );

  NEW.search_text := lower(concat_ws(
    ' ',
    NEW.title,
    v_cat_name,
    replace(coalesce(v_cat_slug, ''), '-', ' '),
    v_sub_name,
    replace(coalesce(v_sub_slug, ''), '-', ' '),
    v_niche_name,
    v_store_name,
    v_store_slug,
    replace(coalesce(v_store_slug, ''), '-', ' '),
    NEW.city,
    NEW.state,
    v_attrs_txt,
    NEW.description,
    v_dims
  ));

  NEW.search_tsv :=
      setweight(to_tsvector('english', coalesce(NEW.title, '')), 'A')
   || setweight(to_tsvector('simple', coalesce(v_dims, '')), 'A')
   || setweight(to_tsvector('english', concat_ws(' ', v_cat_name, v_sub_name, v_niche_name)), 'B')
   || setweight(to_tsvector('simple', concat_ws(' ', v_store_name, replace(coalesce(v_store_slug, ''), '-', ' '))), 'B')
   || setweight(to_tsvector('english', concat_ws(' ', v_attrs_txt, NEW.city, NEW.state)), 'C')
   || setweight(to_tsvector('english', coalesce(NEW.description, '')), 'D');

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS z_service_search ON public.services;
CREATE TRIGGER z_service_search
  BEFORE INSERT OR UPDATE ON public.services
  FOR EACH ROW EXECUTE FUNCTION public.service_search_enrichment();

CREATE OR REPLACE FUNCTION public.touch_parent_service()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  UPDATE public.services
  SET updated_at = now()
  WHERE id = coalesce(NEW.service_id, OLD.service_id);
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS sav_touch ON public.service_attribute_values;
CREATE TRIGGER sav_touch
  AFTER INSERT OR UPDATE OR DELETE ON public.service_attribute_values
  FOR EACH ROW EXECUTE FUNCTION public.touch_parent_service();

DROP TRIGGER IF EXISTS sm_touch ON public.service_media;
CREATE TRIGGER sm_touch
  AFTER INSERT OR UPDATE OR DELETE ON public.service_media
  FOR EACH ROW EXECUTE FUNCTION public.touch_parent_service();

-- Backfill enriched search_text and search_tsv for all existing listings and services
UPDATE public.listings SET updated_at = updated_at WHERE status = 'published';
UPDATE public.services SET updated_at = updated_at;

-- 12. Per-Listing & Per-Service Refresh Schedules and Audit Events
CREATE TABLE IF NOT EXISTS public.listing_refresh_schedules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  item_kind public.seller_mode NOT NULL,
  listing_id uuid REFERENCES public.listings(id) ON DELETE CASCADE,
  service_id uuid REFERENCES public.services(id) ON DELETE CASCADE,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  subscription_id uuid REFERENCES public.seller_subscriptions(id) ON DELETE SET NULL,
  interval_hours integer NOT NULL CHECK (interval_hours > 0),
  last_refresh_at timestamptz NOT NULL DEFAULT now(),
  next_refresh_at timestamptz NOT NULL,
  refresh_status text NOT NULL DEFAULT 'active' CHECK (refresh_status IN ('active', 'paused', 'disabled')),
  refresh_count integer NOT NULL DEFAULT 0,
  pause_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (item_kind = 'product' AND listing_id IS NOT NULL AND service_id IS NULL) OR
    (item_kind = 'service' AND service_id IS NOT NULL AND listing_id IS NULL)
  ),
  UNIQUE (listing_id),
  UNIQUE (service_id)
);

CREATE INDEX IF NOT EXISTS idx_refresh_schedules_due
  ON public.listing_refresh_schedules (refresh_status, next_refresh_at ASC)
  WHERE refresh_status = 'active';

CREATE INDEX IF NOT EXISTS idx_refresh_schedules_seller
  ON public.listing_refresh_schedules (seller_id, item_kind);

GRANT SELECT ON public.listing_refresh_schedules TO authenticated;
GRANT ALL ON public.listing_refresh_schedules TO service_role;
ALTER TABLE public.listing_refresh_schedules ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "owner or admin reads refresh schedules" ON public.listing_refresh_schedules;
CREATE POLICY "owner or admin reads refresh schedules"
  ON public.listing_refresh_schedules
  FOR SELECT TO authenticated
  USING (public.owns_seller(seller_id) OR public.is_admin());

CREATE TABLE IF NOT EXISTS public.listing_refresh_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  schedule_id uuid REFERENCES public.listing_refresh_schedules(id) ON DELETE CASCADE,
  item_kind public.seller_mode NOT NULL,
  listing_id uuid REFERENCES public.listings(id) ON DELETE CASCADE,
  service_id uuid REFERENCES public.services(id) ON DELETE CASCADE,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  interval_hours integer NOT NULL,
  refreshed_at timestamptz NOT NULL DEFAULT now(),
  next_refresh_at timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_refresh_events_item
  ON public.listing_refresh_events (listing_id, service_id, refreshed_at DESC);

GRANT SELECT ON public.listing_refresh_events TO authenticated;
GRANT ALL ON public.listing_refresh_events TO service_role;
ALTER TABLE public.listing_refresh_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "owner or admin reads refresh events" ON public.listing_refresh_events;
CREATE POLICY "owner or admin reads refresh events"
  ON public.listing_refresh_events
  FOR SELECT TO authenticated
  USING (public.owns_seller(seller_id) OR public.is_admin());

-- 13. Functions & Triggers to Synchronize Per-Item Refresh Schedules
CREATE OR REPLACE FUNCTION public.active_seller_subscription_id(_seller uuid)
RETURNS uuid
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT ss.id
  FROM public.seller_subscriptions ss
  JOIN public.sellers s ON s.id = ss.seller_id
  JOIN public.plans p ON p.id = ss.plan_id AND p.is_active AND p.target_mode = s.mode
  WHERE ss.seller_id = _seller
    AND ss.status = 'active'
    AND ss.starts_at <= now()
    AND ss.expires_at > now()
  ORDER BY ss.starts_at DESC, ss.created_at DESC
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.sync_item_refresh_schedule()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_kind public.seller_mode;
  v_interval integer;
  v_sub_id uuid;
  v_seller_active boolean;
  v_base_time timestamptz;
  v_stagger_minutes integer;
BEGIN
  IF coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true' THEN
    RETURN NEW;
  END IF;

  v_kind := CASE WHEN TG_TABLE_NAME = 'services' THEN 'service'::public.seller_mode ELSE 'product'::public.seller_mode END;

  SELECT (status = 'active') INTO v_seller_active FROM public.sellers WHERE id = NEW.seller_id;
  v_interval := GREATEST(1, public.seller_refresh_interval_hours(NEW.seller_id));
  v_sub_id := public.active_seller_subscription_id(NEW.seller_id);

  -- Deterministic per-item stagger (0..45 mins) when multiple items share identical batch publish timestamps
  v_stagger_minutes := abs(('x' || substr(md5(NEW.id::text), 1, 6))::bit(24)::integer) % 45;
  v_base_time := coalesce(NEW.last_discovery_refresh_at, NEW.published_at, NEW.created_at, now());

  IF NEW.status = 'published' AND coalesce(v_seller_active, false) THEN
    IF v_kind = 'product' THEN
      INSERT INTO public.listing_refresh_schedules (
        item_kind, listing_id, seller_id, subscription_id, interval_hours,
        last_refresh_at, next_refresh_at, refresh_status, pause_reason, updated_at
      )
      VALUES (
        'product', NEW.id, NEW.seller_id, v_sub_id, v_interval,
        v_base_time,
        v_base_time + make_interval(hours => v_interval, mins => v_stagger_minutes),
        'active', NULL, now()
      )
      ON CONFLICT (listing_id) DO UPDATE
      SET interval_hours = EXCLUDED.interval_hours,
          subscription_id = EXCLUDED.subscription_id,
          refresh_status = 'active',
          pause_reason = NULL,
          next_refresh_at = CASE
            WHEN public.listing_refresh_schedules.refresh_status <> 'active'
            THEN now() + make_interval(hours => EXCLUDED.interval_hours, mins => v_stagger_minutes)
            ELSE public.listing_refresh_schedules.last_refresh_at + make_interval(hours => EXCLUDED.interval_hours, mins => v_stagger_minutes)
          END,
          updated_at = now();
    ELSE
      INSERT INTO public.listing_refresh_schedules (
        item_kind, service_id, seller_id, subscription_id, interval_hours,
        last_refresh_at, next_refresh_at, refresh_status, pause_reason, updated_at
      )
      VALUES (
        'service', NEW.id, NEW.seller_id, v_sub_id, v_interval,
        v_base_time,
        v_base_time + make_interval(hours => v_interval, mins => v_stagger_minutes),
        'active', NULL, now()
      )
      ON CONFLICT (service_id) DO UPDATE
      SET interval_hours = EXCLUDED.interval_hours,
          subscription_id = EXCLUDED.subscription_id,
          refresh_status = 'active',
          pause_reason = NULL,
          next_refresh_at = CASE
            WHEN public.listing_refresh_schedules.refresh_status <> 'active'
            THEN now() + make_interval(hours => EXCLUDED.interval_hours, mins => v_stagger_minutes)
            ELSE public.listing_refresh_schedules.last_refresh_at + make_interval(hours => EXCLUDED.interval_hours, mins => v_stagger_minutes)
          END,
          updated_at = now();
    END IF;
  ELSE
    -- Pause existing schedule if listing/service is no longer published or seller is suspended
    IF v_kind = 'product' THEN
      UPDATE public.listing_refresh_schedules
      SET refresh_status = 'paused',
          pause_reason = CASE WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive' ELSE 'item_' || NEW.status::text END,
          updated_at = now()
      WHERE listing_id = NEW.id AND refresh_status = 'active';
    ELSE
      UPDATE public.listing_refresh_schedules
      SET refresh_status = 'paused',
          pause_reason = CASE WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive' ELSE 'item_' || NEW.status::text END,
          updated_at = now()
      WHERE service_id = NEW.id AND refresh_status = 'active';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS zz_sync_listing_refresh_schedule ON public.listings;
CREATE TRIGGER zz_sync_listing_refresh_schedule
  AFTER INSERT OR UPDATE OF status, seller_id, published_at ON public.listings
  FOR EACH ROW EXECUTE FUNCTION public.sync_item_refresh_schedule();

DROP TRIGGER IF EXISTS zz_sync_service_refresh_schedule ON public.services;
CREATE TRIGGER zz_sync_service_refresh_schedule
  AFTER INSERT OR UPDATE OF status, seller_id, published_at ON public.services
  FOR EACH ROW EXECUTE FUNCTION public.sync_item_refresh_schedule();

-- Recalculate schedules for a seller when their subscription or plan entitlements change
CREATE OR REPLACE FUNCTION public.recalculate_seller_refresh_schedules(p_seller_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  v_interval integer;
  v_sub_id uuid;
  v_seller_active boolean;
BEGIN
  SELECT (status = 'active') INTO v_seller_active FROM public.sellers WHERE id = p_seller_id;
  v_interval := GREATEST(1, public.seller_refresh_interval_hours(p_seller_id));
  v_sub_id := public.active_seller_subscription_id(p_seller_id);

  IF NOT coalesce(v_seller_active, false) THEN
    UPDATE public.listing_refresh_schedules
    SET refresh_status = 'paused',
        pause_reason = 'seller_inactive',
        updated_at = now()
    WHERE seller_id = p_seller_id AND refresh_status = 'active';
    RETURN;
  END IF;

  UPDATE public.listing_refresh_schedules s
  SET interval_hours = v_interval,
      subscription_id = v_sub_id,
      next_refresh_at = s.last_refresh_at + make_interval(
        hours => v_interval,
        mins => abs(('x' || substr(md5(coalesce(s.listing_id, s.service_id)::text), 1, 6))::bit(24)::integer) % 45
      ),
      updated_at = now()
  WHERE s.seller_id = p_seller_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.on_subscription_or_seller_refresh_sync()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
BEGIN
  IF TG_TABLE_NAME = 'sellers' THEN
    PERFORM public.recalculate_seller_refresh_schedules(NEW.id);
  ELSIF TG_TABLE_NAME = 'seller_subscriptions' THEN
    PERFORM public.recalculate_seller_refresh_schedules(NEW.seller_id);
  ELSIF TG_TABLE_NAME = 'plan_entitlements' THEN
    IF NEW.key = 'auto_refresh_interval_hours' THEN
      UPDATE public.listing_refresh_schedules s
      SET interval_hours = GREATEST(1, NEW.int_value),
          next_refresh_at = s.last_refresh_at + make_interval(
            hours => GREATEST(1, NEW.int_value),
            mins => abs(('x' || substr(md5(coalesce(s.listing_id, s.service_id)::text), 1, 6))::bit(24)::integer) % 45
          ),
          updated_at = now()
      FROM public.sellers sel
      WHERE s.seller_id = sel.id
        AND public.seller_refresh_interval_hours(sel.id) = GREATEST(1, NEW.int_value);
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS zz_seller_refresh_sync ON public.sellers;
CREATE TRIGGER zz_seller_refresh_sync
  AFTER UPDATE OF status, plan_id ON public.sellers
  FOR EACH ROW EXECUTE FUNCTION public.on_subscription_or_seller_refresh_sync();

DROP TRIGGER IF EXISTS zz_subscription_refresh_sync ON public.seller_subscriptions;
CREATE TRIGGER zz_subscription_refresh_sync
  AFTER INSERT OR UPDATE OF status, plan_id, starts_at, expires_at ON public.seller_subscriptions
  FOR EACH ROW EXECUTE FUNCTION public.on_subscription_or_seller_refresh_sync();

DROP TRIGGER IF EXISTS zz_entitlement_refresh_sync ON public.plan_entitlements;
CREATE TRIGGER zz_entitlement_refresh_sync
  AFTER INSERT OR UPDATE OF int_value ON public.plan_entitlements
  FOR EACH ROW EXECUTE FUNCTION public.on_subscription_or_seller_refresh_sync();

-- Backfill refresh schedules for all existing published listings and services with staggered per-item clocks
DO $$
DECLARE
  r RECORD;
  v_interval integer;
  v_sub_id uuid;
  v_stagger_mins integer;
  v_base timestamptz;
BEGIN
  PERFORM set_config('app.in_discovery_refresh', 'true', true);

  FOR r IN
    SELECT
      l.id,
      l.seller_id,
      l.published_at,
      l.created_at,
      (row_number() OVER (PARTITION BY l.seller_id ORDER BY coalesce(l.published_at, l.created_at), l.id))::integer AS seq
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    WHERE l.status = 'published' AND s.status = 'active'
  LOOP
    v_interval := GREATEST(1, public.seller_refresh_interval_hours(r.seller_id));
    v_sub_id := public.active_seller_subscription_id(r.seller_id);
    -- Stagger items per sequence item so every product has an independent future refresh clock
    v_stagger_mins := ((r.seq - 1) * 23) % GREATEST(60, v_interval * 60);
    v_base := coalesce(r.published_at, r.created_at, now());
    IF v_base + make_interval(hours => v_interval) <= now() THEN
      v_base := now() - make_interval(mins => v_stagger_mins);
    ELSE
      v_base := v_base - make_interval(mins => ((r.seq - 1) * 17) % GREATEST(30, (v_interval * 30)));
    END IF;

    UPDATE public.listings
    SET last_discovery_refresh_at = v_base
    WHERE id = r.id;

    INSERT INTO public.listing_refresh_schedules (
      item_kind, listing_id, seller_id, subscription_id, interval_hours,
      last_refresh_at, next_refresh_at, refresh_status, refresh_count, updated_at
    )
    VALUES (
      'product', r.id, r.seller_id, v_sub_id, v_interval,
      v_base,
      v_base + make_interval(hours => v_interval),
      'active', 0, now()
    )
    ON CONFLICT (listing_id) DO UPDATE
    SET interval_hours = EXCLUDED.interval_hours,
        subscription_id = EXCLUDED.subscription_id,
        last_refresh_at = EXCLUDED.last_refresh_at,
        next_refresh_at = EXCLUDED.next_refresh_at,
        refresh_status = 'active',
        updated_at = now();
  END LOOP;

  FOR r IN
    SELECT
      sv.id,
      sv.seller_id,
      sv.published_at,
      sv.created_at,
      (row_number() OVER (PARTITION BY sv.seller_id ORDER BY coalesce(sv.published_at, sv.created_at), sv.id))::integer AS seq
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    WHERE sv.status = 'published' AND s.status = 'active'
  LOOP
    v_interval := GREATEST(1, public.seller_refresh_interval_hours(r.seller_id));
    v_sub_id := public.active_seller_subscription_id(r.seller_id);
    v_stagger_mins := ((r.seq - 1) * 29) % GREATEST(60, v_interval * 60);
    v_base := coalesce(r.published_at, r.created_at, now());
    IF v_base + make_interval(hours => v_interval) <= now() THEN
      v_base := now() - make_interval(mins => v_stagger_mins);
    ELSE
      v_base := v_base - make_interval(mins => ((r.seq - 1) * 19) % GREATEST(30, (v_interval * 30)));
    END IF;

    UPDATE public.services
    SET last_discovery_refresh_at = v_base
    WHERE id = r.id;

    INSERT INTO public.listing_refresh_schedules (
      item_kind, service_id, seller_id, subscription_id, interval_hours,
      last_refresh_at, next_refresh_at, refresh_status, refresh_count, updated_at
    )
    VALUES (
      'service', r.id, r.seller_id, v_sub_id, v_interval,
      v_base,
      v_base + make_interval(hours => v_interval),
      'active', 0, now()
    )
    ON CONFLICT (service_id) DO UPDATE
    SET interval_hours = EXCLUDED.interval_hours,
        subscription_id = EXCLUDED.subscription_id,
        last_refresh_at = EXCLUDED.last_refresh_at,
        next_refresh_at = EXCLUDED.next_refresh_at,
        refresh_status = 'active',
        updated_at = now();
  END LOOP;
END $$;

-- 14. Concurrency-Safe Batch Refresh Processor (FOR UPDATE SKIP LOCKED)
CREATE OR REPLACE FUNCTION public.process_due_listing_refreshes(p_batch_size integer DEFAULT 100)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $$
DECLARE
  rec RECORD;
  v_now timestamptz := now();
  v_interval integer;
  v_sub_id uuid;
  v_next timestamptz;
  v_seller_active boolean;
  v_item_published boolean;
  v_quota integer;
  v_refreshed_products integer := 0;
  v_refreshed_services integer := 0;
  v_paused integer := 0;
BEGIN
  -- Set transaction-local flag so triggers know this is a non-destructive discovery refresh
  PERFORM set_config('app.in_discovery_refresh', 'true', true);

  FOR rec IN
    SELECT *
    FROM public.listing_refresh_schedules
    WHERE refresh_status = 'active'
      AND next_refresh_at <= v_now
    ORDER BY next_refresh_at ASC
    LIMIT greatest(1, least(coalesce(p_batch_size, 100), 500))
    FOR UPDATE SKIP LOCKED
  LOOP
    SELECT (status = 'active') INTO v_seller_active FROM public.sellers WHERE id = rec.seller_id;

    IF rec.item_kind = 'product' THEN
      SELECT (status = 'published') INTO v_item_published FROM public.listings WHERE id = rec.listing_id;
      v_quota := public.seller_entitlement(rec.seller_id, 'max_active_listings');
    ELSE
      SELECT (status = 'published') INTO v_item_published FROM public.services WHERE id = rec.service_id;
      v_quota := public.seller_entitlement(rec.seller_id, 'max_active_services');
    END IF;

    IF NOT coalesce(v_seller_active, false) OR NOT coalesce(v_item_published, false) OR coalesce(v_quota, 0) <= 0 THEN
      UPDATE public.listing_refresh_schedules
      SET refresh_status = 'paused',
          pause_reason = CASE
            WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive'
            WHEN NOT coalesce(v_item_published, false) THEN 'item_not_published'
            ELSE 'entitlement_exhausted'
          END,
          updated_at = v_now
      WHERE id = rec.id;
      v_paused := v_paused + 1;
      CONTINUE;
    END IF;

    v_interval := GREATEST(1, public.seller_refresh_interval_hours(rec.seller_id));
    v_sub_id := public.active_seller_subscription_id(rec.seller_id);
    v_next := v_now + make_interval(hours => v_interval);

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
$$;

GRANT EXECUTE ON FUNCTION public.process_due_listing_refreshes(integer) TO service_role;

-- Schedule automatic refresh worker every 5 minutes via pg_cron if available
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    BEGIN
      PERFORM cron.unschedule('zitro-listing-refresh-worker');
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
    PERFORM cron.schedule(
      'zitro-listing-refresh-worker',
      '*/5 * * * *',
      'SELECT public.process_due_listing_refreshes(100);'
    );
  END IF;
END $$;

-- 15. Upgrade search_listings and search_listings_active with Multi-Stage Intelligent Search & Freshness
CREATE OR REPLACE FUNCTION public.search_listings(
  q text DEFAULT NULL::text,
  p_niche text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_min numeric DEFAULT NULL::numeric,
  p_max numeric DEFAULT NULL::numeric,
  p_kind public.seller_mode DEFAULT NULL::public.seller_mode,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  listing_id uuid,
  slug text,
  title text,
  price_ngn numeric,
  price_unit text,
  is_starting_price boolean,
  city text,
  state text,
  category_name text,
  subcategory_name text,
  seller_name text,
  seller_slug text,
  seller_verified boolean,
  primary_path text,
  score real,
  match_reason text,
  total_count bigint
)
LANGUAGE plpgsql
STABLE
SET search_path TO 'public', 'extensions'
SET "pg_trgm.word_similarity_threshold" TO '0.38'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  dims_q text;
  expanded_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
  any_tok_tsq tsquery;
  tok_arr text[];
  tok_count integer := 0;
BEGIN
  nq := nullif(lower(btrim(regexp_replace(coalesce(extensions.unaccent(q), coalesce(q, '')), '\s+', ' ', 'g'))), '');

  IF nq IS NOT NULL THEN
    dims_q := public.extract_normalized_dimensions(nq);
    -- Remove conversational filler prepositions (e.g. "tiles in abuja", "doors at dei-dei", "sink from oniks")
    cleaned_q := regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|the|a|an)\M', ' ', 'gi');
    cleaned_q := btrim(regexp_replace(cleaned_q, '\s+', ' ', 'g'));
    IF cleaned_q = '' THEN
      cleaned_q := nq;
    END IF;

    expanded_q := public.expand_search_query(cleaned_q);

    SELECT array_agg(DISTINCT t)
    INTO tok_arr
    FROM unnest(regexp_split_to_array(regexp_replace(concat_ws(' ', cleaned_q, dims_q), '[^a-z0-9]+', ' ', 'g'), '\s+')) AS t
    WHERE char_length(t) >= 2
      AND t NOT IN ('cm', 'mm', 'by');

    tok_count := coalesce(array_length(tok_arr, 1), 0);

    BEGIN
      strict_tsq := websearch_to_tsquery('english', concat_ws(' ', cleaned_q, dims_q));
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := plainto_tsquery('english', cleaned_q);
    END;

    BEGIN
      SELECT to_tsquery(
        'english',
        string_agg(
          regexp_replace(w, '[^a-z0-9]', '', 'g') || ':*',
          ' | '
        )
      )
      INTO expanded_tsq
      FROM unnest(regexp_split_to_array(expanded_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      expanded_tsq := strict_tsq;
    END;

    IF tok_count > 0 THEN
      BEGIN
        SELECT to_tsquery(
          'simple',
          string_agg(t || ':*', ' | ')
        )
        INTO any_tok_tsq
        FROM unnest(tok_arr) AS t;
      EXCEPTION WHEN OTHERS THEN
        any_tok_tsq := NULL;
      END;
    END IF;
  END IF;

  RETURN QUERY
  WITH base AS (
    SELECT
      l.id AS listing_id,
      l.slug,
      l.title,
      l.price_ngn,
      l.price_unit,
      l.is_starting_price,
      l.city,
      l.state,
      c.name AS category_name,
      sc.name AS subcategory_name,
      st.display_name AS seller_name,
      st.slug AS seller_slug,
      s.is_verified AS seller_verified,
      (
        SELECT m.storage_path
        FROM public.listing_media lm
        JOIN public.media_assets m ON m.id = lm.media_id
        WHERE lm.listing_id = l.id AND lm.role = 'primary'
        LIMIT 1
      ) AS primary_path,
      l.search_tsv,
      l.search_text,
      l.quality_score,
      l.published_at,
      coalesce(l.last_discovery_refresh_at, l.published_at, l.created_at) AS effective_refresh_at,
      CASE
        WHEN nq IS NULL THEN 1.0
        WHEN strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq THEN 1.0
        WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0 THEN 1.0
        WHEN tok_count > 0 THEN (
          SELECT count(*)::real / tok_count::real
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN l.search_text) > 0
             OR (char_length(tk) >= 4 AND extensions.word_similarity(tk, l.search_text) >= 0.62)
        )
        ELSE 0.0
      END AS token_coverage,
      CASE
        WHEN nq IS NULL THEN 0.0
        ELSE greatest(
          extensions.word_similarity(cleaned_q, lower(l.title)),
          extensions.word_similarity(cleaned_q, l.search_text),
          CASE WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0 THEN 0.95 ELSE 0.0 END
        )
      END AS trgm_sim
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id AND s.status = 'active'
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    JOIN public.niches n ON n.id = c.niche_id
    LEFT JOIN public.subcategories sc ON sc.id = l.subcategory_id
    WHERE l.status = 'published'
      AND public.seller_entitlement(
        s.id,
        CASE WHEN s.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END
      ) > 0
      AND (p_kind IS NULL OR l.kind = p_kind)
      AND (p_niche IS NULL OR n.slug = p_niche)
      AND (p_category IS NULL OR c.slug = p_category)
      AND (p_subcategory IS NULL OR sc.slug = p_subcategory)
      AND (p_state IS NULL OR lower(l.state) = lower(p_state))
      AND (p_city IS NULL OR lower(l.city) = lower(p_city))
      AND (p_min IS NULL OR l.price_ngn >= p_min)
      AND (p_max IS NULL OR l.price_ngn <= p_max)
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
        OR (any_tok_tsq IS NOT NULL AND l.search_tsv @@ any_tok_tsq)
        OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
        OR cleaned_q <% l.search_text
        OR EXISTS (
          SELECT 1
          FROM unnest(tok_arr) AS tk
          WHERE position(tk IN l.search_text) > 0
             OR (char_length(tk) >= 4 AND extensions.word_similarity(tk, l.search_text) >= 0.58)
        )
      )
  ),
  scored AS (
    SELECT
      b.*,
      (
        CASE
          WHEN nq IS NULL THEN
            (b.quality_score * 0.35) +
            (4.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - b.effective_refresh_at)) / 43200.0)))
          ELSE
            (CASE WHEN lower(b.title) = nq OR lower(b.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
            (CASE WHEN position(cleaned_q IN lower(b.title)) > 0 THEN 18.0 ELSE 0.0 END) +
            (CASE WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN b.search_text) > 0 THEN 24.0 ELSE 0.0 END) +
            (CASE WHEN strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq THEN ts_rank_cd(b.search_tsv, strict_tsq) * 22.0 + 14.0 ELSE 0.0 END) +
            (CASE WHEN expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq THEN ts_rank_cd(b.search_tsv, expanded_tsq) * 10.0 + 6.0 ELSE 0.0 END) +
            (b.token_coverage * 20.0) +
            (b.trgm_sim * 12.0) +
            (b.quality_score * 0.25) +
            (2.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - b.effective_refresh_at)) / 43200.0)))
        END +
        (CASE WHEN b.seller_verified THEN 0.5 ELSE 0.0 END)
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN b.search_text) > 0 THEN 'exact'
        WHEN strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq THEN 'exact'
        WHEN b.token_coverage >= 0.99 THEN 'exact'
        WHEN expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq THEN 'synonym'
        ELSE 'fuzzy'
      END AS reason
    FROM base b
    WHERE nq IS NULL
       OR b.token_coverage >= (CASE WHEN tok_count >= 2 THEN 0.5 ELSE 0.34 END)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.trgm_sim >= 0.42
  )
  SELECT
    x.listing_id,
    x.slug,
    x.title,
    x.price_ngn,
    x.price_unit,
    x.is_starting_price,
    x.city,
    x.state,
    x.category_name,
    x.subcategory_name,
    x.seller_name,
    x.seller_slug,
    x.seller_verified,
    x.primary_path,
    x.sc,
    x.reason,
    count(*) OVER () AS total_count
  FROM scored x
  ORDER BY x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.listing_id
  LIMIT least(greatest(p_limit, 1), 120)
  OFFSET greatest(p_offset, 0);
END $function$;

CREATE OR REPLACE FUNCTION public.search_listings_active(
  q text DEFAULT NULL::text,
  p_niche text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_min numeric DEFAULT NULL::numeric,
  p_max numeric DEFAULT NULL::numeric,
  p_kind public.seller_mode DEFAULT NULL::public.seller_mode,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  listing_id uuid,
  slug text,
  title text,
  price_ngn numeric,
  price_unit text,
  is_starting_price boolean,
  city text,
  state text,
  category_name text,
  subcategory_name text,
  seller_name text,
  seller_slug text,
  seller_verified boolean,
  primary_path text,
  score real,
  match_reason text,
  total_count bigint
)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
  SELECT *
  FROM public.search_listings(
    q, p_niche, p_category, p_subcategory, p_state, p_city,
    p_min, p_max, p_kind, p_limit, p_offset
  );
$function$;

GRANT EXECUTE ON FUNCTION public.search_listings(text, text, text, text, text, text, numeric, numeric, public.seller_mode, integer, integer) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.search_listings_active(text, text, text, text, text, text, numeric, numeric, public.seller_mode, integer, integer) TO anon, authenticated, service_role;

-- 16. Upgrade search_directory to use Enriched Service Search & Synonym Expansion
CREATE OR REPLACE FUNCTION public.search_directory(
  p_query text DEFAULT ''::text,
  p_kind text DEFAULT 'all'::text,
  p_category text DEFAULT ''::text,
  p_niche text DEFAULT ''::text,
  p_city text DEFAULT ''::text,
  p_limit integer DEFAULT 20,
  p_offset integer DEFAULT 0
)
RETURNS TABLE(
  kind text,
  id uuid,
  title text,
  slug text,
  seller_slug text,
  description text,
  city text,
  state text,
  amount numeric,
  currency_code text,
  score real,
  total_count bigint
)
LANGUAGE plpgsql
STABLE
SET search_path TO 'public', 'extensions'
SET "pg_trgm.word_similarity_threshold" TO '0.36'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  expanded_q text;
  expanded_tsq tsquery;
BEGIN
  nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), coalesce(p_query, '')), '\s+', ' ', 'g')));
  cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|the|a|an)\M', ' ', 'gi'));
  IF cleaned_q = '' THEN
    cleaned_q := nq;
  END IF;

  IF nq <> '' THEN
    expanded_q := public.expand_search_query(cleaned_q);
    BEGIN
      SELECT to_tsquery(
        'english',
        string_agg(
          regexp_replace(w, '[^a-z0-9]', '', 'g') || ':*',
          ' | '
        )
      )
      INTO expanded_tsq
      FROM unnest(regexp_split_to_array(expanded_q, '\s+')) AS w
      WHERE char_length(regexp_replace(w, '[^a-z0-9]', '', 'g')) >= 2;
    EXCEPTION WHEN OTHERS THEN
      expanded_tsq := NULL;
    END;
  END IF;

  RETURN QUERY
  WITH candidates AS (
    SELECT
      'seller'::text AS kind,
      s.id,
      st.display_name AS title,
      st.slug,
      st.slug AS seller_slug,
      coalesce(st.bio, st.tagline, '') AS description,
      st.city,
      st.state,
      NULL::numeric AS amount,
      NULL::text AS currency_code,
      n.slug AS niche,
      ''::text AS category,
      lower(concat_ws(' ', st.display_name, st.slug, replace(st.slug, '-', ' '), st.bio, st.tagline, st.city, st.state, st.country_code, n.name)) AS corpus,
      lower(st.display_name) AS key,
      NULL::tsvector AS tsv,
      st.updated_at AS freshness_at
    FROM public.storefronts st
    JOIN public.sellers s ON s.id = st.seller_id
    JOIN public.niches n ON n.id = s.niche_id
    WHERE s.status = 'active'
      AND length(nq) >= 2
      AND (
        EXISTS (SELECT 1 FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published')
        OR
        EXISTS (SELECT 1 FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'published')
      )
    UNION ALL
    SELECT
      'service'::text AS kind,
      sv.id,
      sv.title,
      sv.slug,
      st.slug AS seller_slug,
      sv.description,
      sv.city,
      sv.state,
      sv.amount,
      sv.currency_code,
      n.slug AS niche,
      c.slug AS category,
      coalesce(nullif(sv.search_text, ''), lower(concat_ws(' ', sv.title, sv.description, st.display_name, sv.city, sv.state, sv.country_code, c.name, n.name))) AS corpus,
      lower(sv.title) AS key,
      sv.search_tsv AS tsv,
      coalesce(sv.last_discovery_refresh_at, sv.published_at, sv.created_at) AS freshness_at
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = sv.category_id
    JOIN public.niches n ON n.id = c.niche_id
    WHERE sv.status = 'published'
      AND s.status = 'active'
      AND public.seller_entitlement(s.id, 'max_active_services') > 0
  ),
  ranked AS (
    SELECT
      c.*,
      (
        CASE WHEN nq = '' THEN
          4.0 / (1.0 + greatest(0.0, extract(epoch FROM (now() - coalesce(c.freshness_at, now()))) / 43200.0))
        ELSE
          (CASE WHEN c.key = nq OR c.key = cleaned_q THEN 100.0 ELSE 0.0 END) +
          (CASE WHEN c.key LIKE cleaned_q || '%' THEN 35.0 ELSE 0.0 END) +
          (CASE WHEN c.corpus LIKE '%' || cleaned_q || '%' THEN 22.0 ELSE 0.0 END) +
          (CASE WHEN expanded_tsq IS NOT NULL AND c.tsv IS NOT NULL AND c.tsv @@ expanded_tsq THEN ts_rank_cd(c.tsv, expanded_tsq) * 20.0 + 12.0 ELSE 0.0 END) +
          (25.0 * extensions.word_similarity(cleaned_q, c.corpus)) +
          (2.0 / (1.0 + greatest(0.0, extract(epoch FROM (now() - coalesce(c.freshness_at, now()))) / 43200.0)))
        END
      )::real AS ranking
    FROM candidates c
    WHERE (p_kind = 'all' OR c.kind = p_kind)
      AND (p_category = '' OR c.category = p_category)
      AND (p_niche = '' OR c.niche = p_niche)
      AND (p_city = '' OR lower(c.city) = lower(p_city))
      AND (
        nq = ''
        OR c.corpus LIKE '%' || cleaned_q || '%'
        OR cleaned_q <% c.corpus
        OR (expanded_tsq IS NOT NULL AND c.tsv IS NOT NULL AND c.tsv @@ expanded_tsq)
        OR to_tsvector('simple', c.corpus) @@ websearch_to_tsquery('simple', cleaned_q)
      )
  )
  SELECT
    r.kind,
    r.id,
    r.title,
    r.slug,
    r.seller_slug,
    r.description,
    r.city,
    r.state,
    r.amount,
    r.currency_code,
    r.ranking,
    count(*) OVER () AS total_count
  FROM ranked r
  ORDER BY r.ranking DESC, r.freshness_at DESC NULLS LAST, r.title, r.id
  LIMIT greatest(1, least(p_limit, 100))
  OFFSET greatest(0, p_offset);
END $function$;

GRANT EXECUTE ON FUNCTION public.search_directory(text, text, text, text, text, integer, integer) TO anon, authenticated, service_role;
