-- Align database publication & attribute value guards with family-specific specification schema precedence.
-- When a product belongs to a catalogue family that has active family-specific attribute definitions,
-- those family-specific attributes define the required specification schema for publication,
-- replacing generic category/subcategory fallback attributes.

CREATE OR REPLACE FUNCTION public.listings_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, extensions AS $$
declare
  s public.sellers; admin boolean := public.is_admin() or auth.uid() is null;
  cat_niche uuid; cat_name text; sub_name text; niche_name text; store_name text; st_city text; st_state text;
  missing text; img_count int; attrs_txt text; pub_count int; quota int; becoming_published boolean;
  has_family_schema boolean := false;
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
      if new.catalogue_family_id is not null then
        select exists (
          select 1 from public.attribute_definitions af
          where af.family_id = new.catalogue_family_id and af.is_active
        ) into has_family_schema;
      end if;

      select string_agg(a.key, ',' order by a.sort_order) into missing
        from public.attribute_definitions a
        where a.is_required and a.is_active
          and (
            case
              when has_family_schema then a.family_id = new.catalogue_family_id
              else a.family_id is null
                   and a.category_id = new.category_id
                   and (a.subcategory_id is null or a.subcategory_id = new.subcategory_id)
            end
          )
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
end $$;

CREATE OR REPLACE FUNCTION public.attr_values_guard() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE a public.attribute_definitions; l public.listings; BEGIN
  SELECT * INTO l FROM public.listings WHERE id = NEW.listing_id;
  SELECT * INTO a FROM public.attribute_definitions WHERE id = NEW.attribute_id;
  IF a.family_id IS NOT NULL THEN
    IF a.family_id IS DISTINCT FROM l.catalogue_family_id THEN
      RAISE EXCEPTION 'ATTRIBUTE_NOT_APPLICABLE: %', a.key;
    END IF;
  ELSE
    IF a.category_id <> l.category_id OR (a.subcategory_id IS NOT NULL AND a.subcategory_id IS DISTINCT FROM l.subcategory_id) THEN
      RAISE EXCEPTION 'ATTRIBUTE_NOT_APPLICABLE: %', a.key;
    END IF;
  END IF;
  PERFORM public.validate_attribute_value(a, NEW.value_text, NEW.value_number, NEW.value_bool);
  RETURN NEW;
END $$;
