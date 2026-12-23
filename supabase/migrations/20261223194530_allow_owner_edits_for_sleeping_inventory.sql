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
$function$
;

CREATE OR REPLACE FUNCTION public.service_quota_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  becoming_published boolean;
  admin boolean := public.is_admin() OR auth.uid() IS NULL;
BEGIN
  IF tg_op = 'UPDATE'
     AND (
       coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
       OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
     )
     AND NEW.status = OLD.status
     AND NEW.seller_id = OLD.seller_id THEN
    RETURN NEW;
  END IF;

  IF tg_op = 'UPDATE'
     AND NOT admin
     AND coalesce(current_setting('app.in_quota_reconciliation', true), '') <> 'true'
     AND coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true'
     AND (
       NEW.quota_paused_at IS DISTINCT FROM OLD.quota_paused_at
       OR NEW.quota_pause_reason IS DISTINCT FROM OLD.quota_pause_reason
     ) THEN
    RAISE EXCEPTION 'FORBIDDEN: service visibility state is system-managed.';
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
$function$
;

CREATE OR REPLACE FUNCTION public.enforce_dimmed_item_readonly_child()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  -- Parent-row RLS policies enforce seller ownership. Sleeping inventory is
  -- private to non-owners, but its owner may still edit media and attributes.
  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.save_listing_with_attributes(p_listing_id uuid, p_payload jsonb, p_attributes jsonb DEFAULT '[]'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
DECLARE
  v_listing public.listings;
  v_original_status public.listing_status;
  v_seller_id uuid;
BEGIN
  IF jsonb_typeof(coalesce(p_attributes, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_ATTRIBUTES_PAYLOAD';
  END IF;
  v_seller_id := nullif(p_payload->>'seller_id', '')::uuid;
  IF v_seller_id IS NULL OR NOT public.owns_seller(v_seller_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: not your listing';
  END IF;

  IF p_listing_id IS NULL THEN
    INSERT INTO public.listings (
      seller_id, title, description, category_id, subcategory_id, catalogue_family_id,
      location_country, location_city_id, city, state, address_line, origin_country,
      currency_code, amount, price_unit, is_starting_price, slug, status
    ) VALUES (
      v_seller_id, coalesce(p_payload->>'title', ''), coalesce(p_payload->>'description', ''),
      (p_payload->>'category_id')::uuid, nullif(p_payload->>'subcategory_id', '')::uuid,
      nullif(p_payload->>'catalogue_family_id', '')::uuid, nullif(p_payload->>'location_country', ''),
      nullif(p_payload->>'location_city_id', '')::uuid, nullif(p_payload->>'city', ''),
      nullif(p_payload->>'state', ''), nullif(p_payload->>'address_line', ''),
      nullif(p_payload->>'origin_country', ''), nullif(p_payload->>'currency_code', ''),
      nullif(p_payload->>'amount', '')::numeric, nullif(p_payload->>'price_unit', ''),
      coalesce((p_payload->>'is_starting_price')::boolean, false), '', 'draft'
    ) RETURNING * INTO v_listing;
    v_original_status := 'draft';
  ELSE
    SELECT * INTO v_listing FROM public.listings WHERE id = p_listing_id FOR UPDATE;
    IF NOT FOUND OR v_listing.seller_id <> v_seller_id THEN
      RAISE EXCEPTION 'FORBIDDEN: listing does not belong to this seller';
    END IF;

    v_original_status := v_listing.status;
    IF v_original_status = 'published' THEN
      UPDATE public.listings SET status = 'draft' WHERE id = p_listing_id;
    END IF;
    UPDATE public.listings
    SET title = coalesce(p_payload->>'title', title),
        description = coalesce(p_payload->>'description', description),
        category_id = (p_payload->>'category_id')::uuid,
        subcategory_id = nullif(p_payload->>'subcategory_id', '')::uuid,
        catalogue_family_id = nullif(p_payload->>'catalogue_family_id', '')::uuid,
        location_country = nullif(p_payload->>'location_country', ''),
        location_city_id = nullif(p_payload->>'location_city_id', '')::uuid,
        city = nullif(p_payload->>'city', ''),
        state = nullif(p_payload->>'state', ''),
        address_line = nullif(p_payload->>'address_line', ''),
        origin_country = nullif(p_payload->>'origin_country', ''),
        currency_code = nullif(p_payload->>'currency_code', ''),
        amount = nullif(p_payload->>'amount', '')::numeric,
        price_unit = nullif(p_payload->>'price_unit', ''),
        is_starting_price = coalesce((p_payload->>'is_starting_price')::boolean, false)
    WHERE id = p_listing_id
    RETURNING * INTO v_listing;
  END IF;

  DELETE FROM public.listing_attribute_values lav
  WHERE lav.listing_id = v_listing.id
    AND NOT EXISTS (
      SELECT 1 FROM jsonb_to_recordset(coalesce(p_attributes, '[]'::jsonb)) AS x(attribute_id uuid)
      WHERE x.attribute_id = lav.attribute_id
    );

  INSERT INTO public.listing_attribute_values (listing_id, attribute_id, value_text, value_number, value_bool)
  SELECT v_listing.id, x.attribute_id, x.value_text, x.value_number, x.value_bool
  FROM jsonb_to_recordset(coalesce(p_attributes, '[]'::jsonb))
    AS x(attribute_id uuid, value_text text, value_number numeric, value_bool boolean)
  ON CONFLICT (listing_id, attribute_id) DO UPDATE
  SET value_text = EXCLUDED.value_text,
      value_number = EXCLUDED.value_number,
      value_bool = EXCLUDED.value_bool;

  IF v_original_status = 'published' THEN
    UPDATE public.listings SET status = 'published' WHERE id = v_listing.id;
  END IF;
  SELECT * INTO v_listing FROM public.listings WHERE id = v_listing.id;
  RETURN to_jsonb(v_listing);
END;
$function$
;
