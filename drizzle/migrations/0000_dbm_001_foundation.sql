-- DB MARKET foundation schema v001
create extension if not exists pg_trgm with schema extensions;

create type public.app_role as enum ('admin','moderator');
create type public.seller_mode as enum ('product','service');
create type public.seller_status as enum ('active','suspended');
create type public.listing_status as enum ('draft','published','archived','rejected');
create type public.attr_type as enum ('text','number','select','boolean');
create type public.media_kind as enum ('image','video');
create type public.media_role as enum ('primary','gallery','installation','portfolio');

create or replace function public.slugify(t text) returns text
language sql immutable set search_path = public as $$
  select trim(both '-' from regexp_replace(lower(coalesce(t,'')), '[^a-z0-9]+', '-', 'g'))
$$;

create or replace function public.touch_updated_at() returns trigger
language plpgsql set search_path = public as $$
begin new.updated_at := now(); return new; end $$;

-- ===== Accounts =====
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  phone text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
grant select, insert, update on public.profiles to authenticated;
grant all on public.profiles to service_role;
alter table public.profiles enable row level security;
create policy "own profile read" on public.profiles for select to authenticated using (id = auth.uid());
create policy "own profile update" on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
create policy "own profile insert" on public.profiles for insert to authenticated with check (id = auth.uid());
create trigger profiles_touch before update on public.profiles for each row execute function public.touch_updated_at();

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data->>'display_name', split_part(new.email,'@',1)))
  on conflict (id) do nothing;
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function public.handle_new_user();

create table public.user_roles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade not null,
  role public.app_role not null,
  created_at timestamptz not null default now(),
  unique (user_id, role)
);
grant select on public.user_roles to authenticated;
grant all on public.user_roles to service_role;
alter table public.user_roles enable row level security;
create policy "own roles read" on public.user_roles for select to authenticated using (user_id = auth.uid());

create or replace function public.has_role(_user_id uuid, _role public.app_role) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.user_roles where user_id = _user_id and role = _role)
$$;
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.has_role(auth.uid(), 'admin'), false)
$$;

-- ===== Audit =====
create table public.audit_log (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid,
  action text not null,
  entity_type text not null,
  entity_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index audit_log_entity_idx on public.audit_log (entity_type, entity_id, created_at desc);
grant select on public.audit_log to authenticated;
grant all on public.audit_log to service_role;
alter table public.audit_log enable row level security;
create policy "admins read audit" on public.audit_log for select to authenticated using (public.is_admin());

create or replace function public.write_audit(_action text, _entity text, _id uuid, _details jsonb) returns void
language sql security definer set search_path = public as $$
  insert into public.audit_log (actor_id, action, entity_type, entity_id, details) values (auth.uid(), _action, _entity, _id, coalesce(_details,'{}'::jsonb))
$$;
revoke execute on function public.write_audit(text,text,uuid,jsonb) from public, anon, authenticated;

-- ===== Taxonomy =====
create table public.niches (
  id uuid primary key default gen_random_uuid(),
  mode public.seller_mode not null,
  name text not null,
  slug text not null unique check (slug ~ '^[a-z0-9-]+$'),
  description text,
  is_active boolean not null default true,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table public.categories (
  id uuid primary key default gen_random_uuid(),
  niche_id uuid not null references public.niches(id) on delete restrict,
  name text not null,
  slug text not null check (slug ~ '^[a-z0-9-]+$'),
  is_active boolean not null default true,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (niche_id, slug)
);
create table public.subcategories (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.categories(id) on delete restrict,
  name text not null,
  slug text not null check (slug ~ '^[a-z0-9-]+$'),
  is_active boolean not null default true,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (category_id, slug)
);
create table public.attribute_definitions (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.categories(id) on delete restrict,
  subcategory_id uuid references public.subcategories(id) on delete restrict,
  key text not null check (key ~ '^[a-z][a-z0-9_]*$'),
  label text not null,
  data_type public.attr_type not null,
  is_required boolean not null default false,
  options text[],
  unit text,
  min_value numeric,
  max_value numeric,
  is_filterable boolean not null default false,
  sort_order int not null default 0,
  help_text text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (category_id, key),
  check (data_type <> 'select' or coalesce(array_length(options,1),0) > 0),
  check (min_value is null or max_value is null or min_value <= max_value)
);
create table public.search_synonyms (
  id uuid primary key default gen_random_uuid(),
  term text not null unique check (term = lower(term)),
  expansions text[] not null,
  created_at timestamptz not null default now()
);

-- ===== Plans =====
create table public.plans (
  id uuid primary key default gen_random_uuid(),
  code text not null unique check (code ~ '^[a-z0-9_]+$'),
  name text not null,
  description text,
  price_ngn_monthly numeric(12,2) not null default 0 check (price_ngn_monthly >= 0),
  is_default boolean not null default false,
  is_active boolean not null default true,
  sort_order int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index plans_one_default on public.plans (is_default) where is_default;
create table public.plan_entitlements (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.plans(id) on delete cascade,
  key text not null check (key in ('max_active_listings','max_images_per_listing','max_videos_per_listing','max_families')),
  int_value int not null check (int_value >= 0),
  unique (plan_id, key)
);

do $$ declare t text; begin
  foreach t in array array['niches','categories','subcategories','attribute_definitions','search_synonyms','plans','plan_entitlements'] loop
    execute format('grant select on public.%I to anon, authenticated', t);
    execute format('grant insert, update, delete on public.%I to authenticated', t);
    execute format('grant all on public.%I to service_role', t);
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy "public read" on public.%I for select to anon, authenticated using (true)', t);
    execute format('create policy "admin write" on public.%I for all to authenticated using (public.is_admin()) with check (public.is_admin())', t);
  end loop;
end $$;
create trigger niches_touch before update on public.niches for each row execute function public.touch_updated_at();
create trigger categories_touch before update on public.categories for each row execute function public.touch_updated_at();
create trigger subcategories_touch before update on public.subcategories for each row execute function public.touch_updated_at();
create trigger attrdefs_touch before update on public.attribute_definitions for each row execute function public.touch_updated_at();
create trigger plans_touch before update on public.plans for each row execute function public.touch_updated_at();

-- ===== Seller identity & storefront =====
create table public.sellers (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique,
  mode public.seller_mode not null,
  niche_id uuid not null references public.niches(id) on delete restrict,
  whatsapp_e164 text not null check (whatsapp_e164 ~ '^\+[1-9][0-9]{7,14}$'),
  status public.seller_status not null default 'active',
  is_verified boolean not null default false,
  plan_id uuid references public.plans(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table public.storefronts (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null unique references public.sellers(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 2 and 80),
  slug text not null unique check (slug ~ '^[a-z0-9-]+$'),
  tagline text check (char_length(tagline) <= 140),
  bio text check (char_length(bio) <= 1500),
  city text,
  state text,
  logo_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index storefronts_name_trgm on public.storefronts using gin (lower(display_name) extensions.gin_trgm_ops);

create or replace function public.owns_seller(_seller uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.sellers where id = _seller and owner_id = auth.uid())
$$;
create or replace function public.seller_is_public(_seller uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.sellers where id = _seller and status = 'active')
$$;
create or replace function public.seller_entitlement(_seller uuid, _key text) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select e.int_value from public.sellers s join public.plan_entitlements e on e.plan_id = s.plan_id where s.id = _seller and e.key = _key),
    (select e.int_value from public.plans p join public.plan_entitlements e on e.plan_id = p.id where p.is_default and e.key = _key),
    0)
$$;

create or replace function public.sellers_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare nm public.seller_mode; admin boolean := public.is_admin() or auth.uid() is null;
begin
  select mode into nm from public.niches where id = new.niche_id and is_active;
  if nm is null then raise exception 'INVALID_NICHE: niche not found or inactive'; end if;
  if nm <> new.mode then raise exception 'NICHE_MODE_MISMATCH: niche does not match seller mode'; end if;
  if tg_op = 'INSERT' then
    if not admin then
      if new.owner_id <> auth.uid() then raise exception 'FORBIDDEN: owner mismatch'; end if;
      new.status := 'active'; new.is_verified := false; new.plan_id := null;
    end if;
    if new.plan_id is null then select id into new.plan_id from public.plans where is_default; end if;
  else
    if not admin and (new.owner_id <> old.owner_id or new.mode <> old.mode or new.niche_id <> old.niche_id
        or new.status <> old.status or new.is_verified <> old.is_verified or new.plan_id is distinct from old.plan_id) then
      raise exception 'LOCKED: seller mode, niche, status, verification and plan can only be changed by an admin';
    end if;
    if new.owner_id <> old.owner_id then raise exception 'LOCKED: owner cannot change'; end if;
    new.updated_at := now();
    if admin and auth.uid() is not null and (new.status <> old.status or new.is_verified <> old.is_verified or new.plan_id is distinct from old.plan_id or new.niche_id <> old.niche_id) then
      perform public.write_audit('seller.update', 'seller', new.id, jsonb_build_object(
        'status', jsonb_build_array(old.status, new.status), 'verified', jsonb_build_array(old.is_verified, new.is_verified),
        'plan', jsonb_build_array(old.plan_id, new.plan_id), 'niche', jsonb_build_array(old.niche_id, new.niche_id)));
    end if;
  end if;
  return new;
end $$;
create trigger sellers_guard before insert or update on public.sellers for each row execute function public.sellers_guard();
create trigger storefronts_touch before update on public.storefronts for each row execute function public.touch_updated_at();

grant select on public.sellers to anon, authenticated;
grant insert, update on public.sellers to authenticated;
grant all on public.sellers to service_role;
alter table public.sellers enable row level security;
create policy "public active sellers" on public.sellers for select to anon, authenticated using (status = 'active' or owner_id = auth.uid() or public.is_admin());
create policy "owner creates seller" on public.sellers for insert to authenticated with check (owner_id = auth.uid());
create policy "owner or admin updates seller" on public.sellers for update to authenticated using (owner_id = auth.uid() or public.is_admin()) with check (owner_id = auth.uid() or public.is_admin());

grant select on public.storefronts to anon, authenticated;
grant insert, update on public.storefronts to authenticated;
grant all on public.storefronts to service_role;
alter table public.storefronts enable row level security;
create policy "public storefronts" on public.storefronts for select to anon, authenticated using (public.seller_is_public(seller_id) or public.owns_seller(seller_id) or public.is_admin());
create policy "owner inserts storefront" on public.storefronts for insert to authenticated with check (public.owns_seller(seller_id));
create policy "owner updates storefront" on public.storefronts for update to authenticated using (public.owns_seller(seller_id) or public.is_admin()) with check (public.owns_seller(seller_id) or public.is_admin());

-- ===== Families =====
create table public.product_families (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.sellers(id) on delete cascade,
  name text not null check (char_length(name) between 2 and 60),
  slug text not null check (slug ~ '^[a-z0-9-]+$'),
  created_at timestamptz not null default now(),
  unique (seller_id, slug)
);
grant select on public.product_families to anon, authenticated;
grant insert, update, delete on public.product_families to authenticated;
grant all on public.product_families to service_role;
alter table public.product_families enable row level security;
create policy "families visible" on public.product_families for select to anon, authenticated using (public.seller_is_public(seller_id) or public.owns_seller(seller_id) or public.is_admin());
create policy "owner manages families" on public.product_families for all to authenticated using (public.owns_seller(seller_id) or public.is_admin()) with check (public.owns_seller(seller_id) or public.is_admin());

-- ===== Listings =====
create table public.listings (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.sellers(id) on delete cascade,
  kind public.seller_mode not null default 'product',
  category_id uuid not null references public.categories(id) on delete restrict,
  subcategory_id uuid references public.subcategories(id) on delete restrict,
  family_id uuid references public.product_families(id) on delete set null,
  title text not null check (char_length(title) between 3 and 120),
  slug text not null unique check (slug ~ '^[a-z0-9-]+$'),
  description text not null default '' check (char_length(description) <= 5000),
  price_ngn numeric(14,2) check (price_ngn >= 0),
  price_unit text check (char_length(price_unit) <= 30),
  is_starting_price boolean not null default false,
  status public.listing_status not null default 'draft',
  published_at timestamptz,
  city text,
  state text,
  moderation_note text,
  quality_score int not null default 0,
  search_text text not null default '',
  search_tsv tsvector,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index listings_seller_status_idx on public.listings (seller_id, status);
create index listings_pub_cat_idx on public.listings (category_id, subcategory_id) where status = 'published';
create index listings_pub_loc_idx on public.listings (state, city) where status = 'published';
create index listings_family_idx on public.listings (seller_id, family_id) where status = 'published';
create index listings_tsv_idx on public.listings using gin (search_tsv);
create index listings_text_trgm_idx on public.listings using gin (search_text extensions.gin_trgm_ops);
create index listings_title_trgm_idx on public.listings using gin (lower(title) extensions.gin_trgm_ops);

create table public.listing_attribute_values (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings(id) on delete cascade,
  attribute_id uuid not null references public.attribute_definitions(id) on delete restrict,
  value_text text check (char_length(value_text) <= 200),
  value_number numeric,
  value_bool boolean,
  unique (listing_id, attribute_id),
  check (num_nonnulls(value_text, value_number, value_bool) = 1)
);
create index lav_attr_idx on public.listing_attribute_values (attribute_id, value_text, value_number);

create table public.media_assets (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.sellers(id) on delete cascade,
  storage_path text not null unique,
  kind public.media_kind not null,
  mime_type text not null,
  size_bytes bigint check (size_bytes >= 0),
  created_at timestamptz not null default now(),
  check (storage_path like seller_id::text || '/%')
);
create table public.listing_media (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings(id) on delete cascade,
  media_id uuid not null references public.media_assets(id) on delete cascade,
  role public.media_role not null,
  position int not null default 0,
  caption text check (char_length(caption) <= 300),
  unique (listing_id, media_id)
);
create unique index listing_media_one_primary on public.listing_media (listing_id) where role = 'primary';
create index listing_media_order_idx on public.listing_media (listing_id, role, position);

create or replace function public.listing_is_public(_listing uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.listings l join public.sellers s on s.id = l.seller_id
    where l.id = _listing and l.status = 'published' and s.status = 'active')
$$;
create or replace function public.owns_listing(_listing uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.listings l join public.sellers s on s.id = l.seller_id where l.id = _listing and s.owner_id = auth.uid())
$$;
create or replace function public.media_is_public(_path text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.media_assets m join public.listing_media lm on lm.media_id = m.id
    join public.listings l on l.id = lm.listing_id join public.sellers s on s.id = l.seller_id
    where m.storage_path = _path and l.status = 'published' and s.status = 'active')
  or exists (select 1 from public.storefronts st join public.sellers s on s.id = st.seller_id where st.logo_path = _path and s.status = 'active')
$$;

-- Listing guard: ownership, niche compatibility, publish validation, quota, search document
create or replace function public.listings_guard() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
declare
  s public.sellers; admin boolean := public.is_admin() or auth.uid() is null;
  cat_niche uuid; cat_name text; sub_name text; niche_name text; store_name text; st_city text; st_state text;
  missing text; img_count int; attrs_txt text; pub_count int; quota int; becoming_published boolean;
begin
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
    select string_agg(a.key, ',' order by a.sort_order) into missing
      from public.attribute_definitions a
      where a.category_id = new.category_id and a.is_required
        and (a.subcategory_id is null or a.subcategory_id = new.subcategory_id)
        and not exists (select 1 from public.listing_attribute_values v where v.listing_id = new.id and v.attribute_id = a.id);
    if missing is not null then raise exception 'MISSING_ATTRIBUTES: %', missing; end if;
    if not exists (select 1 from public.listing_media lm join public.media_assets m on m.id = lm.media_id where lm.listing_id = new.id and lm.role = 'primary' and m.kind = 'image') then
      raise exception 'MISSING_PRIMARY_IMAGE: a primary image is required';
    end if;
    if becoming_published then
      select count(*) into pub_count from public.listings where seller_id = new.seller_id and status = 'published' and id <> new.id;
      quota := public.seller_entitlement(new.seller_id, 'max_active_listings');
      if pub_count >= quota then raise exception 'PLAN_LIMIT: your plan allows % active listings', quota; end if;
      new.published_at := now();
    end if;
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
create trigger listings_guard before insert or update on public.listings for each row execute function public.listings_guard();

create or replace function public.attr_values_guard() returns trigger
language plpgsql security definer set search_path = public as $$
declare a public.attribute_definitions; l public.listings;
begin
  select * into l from public.listings where id = new.listing_id;
  select * into a from public.attribute_definitions where id = new.attribute_id;
  if a.category_id <> l.category_id or (a.subcategory_id is not null and a.subcategory_id is distinct from l.subcategory_id) then
    raise exception 'ATTRIBUTE_NOT_APPLICABLE: %', a.key;
  end if;
  if a.data_type = 'number' then
    if new.value_number is null then raise exception 'INVALID_ATTRIBUTE: % must be a number', a.key; end if;
    if (a.min_value is not null and new.value_number < a.min_value) or (a.max_value is not null and new.value_number > a.max_value) then
      raise exception 'INVALID_ATTRIBUTE: % out of range', a.key; end if;
  elsif a.data_type = 'boolean' then
    if new.value_bool is null then raise exception 'INVALID_ATTRIBUTE: % must be yes/no', a.key; end if;
  elsif a.data_type = 'select' then
    if new.value_text is null or not (new.value_text = any(a.options)) then raise exception 'INVALID_ATTRIBUTE: % must be one of the allowed options', a.key; end if;
  else
    if new.value_text is null or btrim(new.value_text) = '' then raise exception 'INVALID_ATTRIBUTE: % cannot be empty', a.key; end if;
  end if;
  return new;
end $$;
create trigger attr_values_guard before insert or update on public.listing_attribute_values for each row execute function public.attr_values_guard();

-- Recompute listing search document / re-validate when children change
create or replace function public.touch_parent_listing() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.listings set updated_at = now() where id = coalesce(new.listing_id, old.listing_id);
  return null;
end $$;
create trigger lav_touch after insert or update or delete on public.listing_attribute_values for each row execute function public.touch_parent_listing();
create trigger lm_touch after insert or update or delete on public.listing_media for each row execute function public.touch_parent_listing();

create or replace function public.storefront_reindex() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.display_name is distinct from old.display_name or new.city is distinct from old.city or new.state is distinct from old.state then
    update public.listings set updated_at = now() where seller_id = new.seller_id;
  end if;
  return null;
end $$;
create trigger storefront_reindex after update on public.storefronts for each row execute function public.storefront_reindex();

grant select on public.listings to anon, authenticated;
grant insert, update, delete on public.listings to authenticated;
grant all on public.listings to service_role;
alter table public.listings enable row level security;
create policy "published or own listings" on public.listings for select to anon, authenticated
  using ((status = 'published' and public.seller_is_public(seller_id)) or public.owns_seller(seller_id) or public.is_admin());
create policy "owner inserts listing" on public.listings for insert to authenticated with check (public.owns_seller(seller_id));
create policy "owner or admin updates listing" on public.listings for update to authenticated
  using (public.owns_seller(seller_id) or public.is_admin()) with check (public.owns_seller(seller_id) or public.is_admin());
create policy "owner deletes non-published listing" on public.listings for delete to authenticated using (public.owns_seller(seller_id) and status <> 'published');

grant select on public.listing_attribute_values to anon, authenticated;
grant insert, update, delete on public.listing_attribute_values to authenticated;
grant all on public.listing_attribute_values to service_role;
alter table public.listing_attribute_values enable row level security;
create policy "attr values visible" on public.listing_attribute_values for select to anon, authenticated using (public.listing_is_public(listing_id) or public.owns_listing(listing_id) or public.is_admin());
create policy "owner manages attr values" on public.listing_attribute_values for all to authenticated using (public.owns_listing(listing_id)) with check (public.owns_listing(listing_id));

grant select on public.media_assets to anon, authenticated;
grant insert, delete on public.media_assets to authenticated;
grant all on public.media_assets to service_role;
alter table public.media_assets enable row level security;
create policy "media visible" on public.media_assets for select to anon, authenticated using (public.media_is_public(storage_path) or public.owns_seller(seller_id) or public.is_admin());
create policy "owner inserts media" on public.media_assets for insert to authenticated with check (public.owns_seller(seller_id));
create policy "owner deletes media" on public.media_assets for delete to authenticated using (public.owns_seller(seller_id));

grant select on public.listing_media to anon, authenticated;
grant insert, update, delete on public.listing_media to authenticated;
grant all on public.listing_media to service_role;
alter table public.listing_media enable row level security;
create policy "listing media visible" on public.listing_media for select to anon, authenticated using (public.listing_is_public(listing_id) or public.owns_listing(listing_id) or public.is_admin());
create policy "owner manages listing media" on public.listing_media for all to authenticated
  using (public.owns_listing(listing_id))
  with check (public.owns_listing(listing_id) and exists (select 1 from public.media_assets m join public.listings l on l.id = listing_id where m.id = media_id and m.seller_id = l.seller_id));

-- ===== Cart (persisted, buyer-owned) =====
create table public.cart_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  listing_id uuid not null references public.listings(id) on delete cascade,
  quantity int not null default 1 check (quantity between 1 and 999),
  created_at timestamptz not null default now(),
  unique (user_id, listing_id)
);
grant select, insert, update, delete on public.cart_items to authenticated;
grant all on public.cart_items to service_role;
alter table public.cart_items enable row level security;
create policy "own cart" on public.cart_items for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid() and public.listing_is_public(listing_id));

-- ===== Storage policies (private bucket; public only via published linkage) =====
create policy "dbm owner upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'listing-media' and public.owns_seller(((storage.foldername(name))[1])::uuid));
create policy "dbm owner or published read" on storage.objects for select to anon, authenticated
  using (bucket_id = 'listing-media' and (public.media_is_public(name) or public.owns_seller(((storage.foldername(name))[1])::uuid)));
create policy "dbm owner delete" on storage.objects for delete to authenticated
  using (bucket_id = 'listing-media' and public.owns_seller(((storage.foldername(name))[1])::uuid));

-- ===== Onboarding RPC (atomic seller identity + storefront) =====
create or replace function public.onboard_seller(p_mode public.seller_mode, p_niche_id uuid, p_display_name text, p_whatsapp text, p_city text, p_state text, p_tagline text default null)
returns uuid language plpgsql security invoker set search_path = public as $$
declare sid uuid; base text; candidate text; n int := 0;
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if exists (select 1 from public.sellers where owner_id = auth.uid()) then raise exception 'ALREADY_SELLER: this account already has a seller identity'; end if;
  insert into public.sellers (owner_id, mode, niche_id, whatsapp_e164) values (auth.uid(), p_mode, p_niche_id, p_whatsapp) returning id into sid;
  base := left(public.slugify(p_display_name), 60);
  if base = '' then base := 'seller'; end if;
  candidate := base;
  while exists (select 1 from public.storefronts where slug = candidate) loop
    n := n + 1; candidate := base || '-' || n;
  end loop;
  insert into public.storefronts (seller_id, display_name, slug, city, state, tagline) values (sid, p_display_name, candidate, p_city, p_state, p_tagline);
  return sid;
end $$;
grant execute on function public.onboard_seller(public.seller_mode, uuid, text, text, text, text, text) to authenticated;

-- ===== Search =====
create or replace function public.search_listings(
  q text default null, p_niche text default null, p_category text default null, p_subcategory text default null,
  p_state text default null, p_city text default null, p_min numeric default null, p_max numeric default null,
  p_kind public.seller_mode default null, p_limit int default 24, p_offset int default 0)
returns table (listing_id uuid, slug text, title text, price_ngn numeric, price_unit text, is_starting_price boolean,
  city text, state text, category_name text, subcategory_name text, seller_name text, seller_slug text, seller_verified boolean,
  primary_path text, score real, match_reason text, total_count bigint)
language plpgsql stable set search_path = public, extensions
set pg_trgm.word_similarity_threshold = '0.45'
as $$
declare nq text; expanded text; tsq tsquery; pq tsquery; ptxt text;
begin
  nq := nullif(lower(btrim(regexp_replace(coalesce(q,''), '\s+', ' ', 'g'))), '');
  if nq is not null then
    select nq || coalesce(' ' || string_agg(array_to_string(s.expansions, ' '), ' '), '') into expanded
      from public.search_synonyms s where position(' ' || s.term || ' ' in ' ' || nq || ' ') > 0;
    tsq := websearch_to_tsquery('english', nq);
    select string_agg(w || ':*', ' | ') into ptxt from (
      select distinct w from regexp_split_to_table(regexp_replace(expanded, '[^a-z0-9 ]', ' ', 'g'), ' ') w where length(w) >= 2) x;
    if ptxt is not null then pq := to_tsquery('english', ptxt); end if;
  end if;
  return query
  with base as (
    select l.id, l.slug, l.title, l.price_ngn, l.price_unit, l.is_starting_price, l.city, l.state, l.search_tsv, l.search_text,
           l.quality_score, l.published_at, c.name cname, sc.name scname, st.display_name sname, st.slug sslug, s.is_verified
    from public.listings l
    join public.sellers s on s.id = l.seller_id and s.status = 'active'
    join public.storefronts st on st.seller_id = s.id
    join public.categories c on c.id = l.category_id
    join public.niches n on n.id = c.niche_id
    left join public.subcategories sc on sc.id = l.subcategory_id
    where l.status = 'published'
      and (p_kind is null or l.kind = p_kind)
      and (p_niche is null or n.slug = p_niche)
      and (p_category is null or c.slug = p_category)
      and (p_subcategory is null or sc.slug = p_subcategory)
      and (p_state is null or lower(l.state) = lower(p_state))
      and (p_city is null or lower(l.city) = lower(p_city))
      and (p_min is null or l.price_ngn >= p_min)
      and (p_max is null or l.price_ngn <= p_max)
      and (nq is null
           or (tsq is not null and l.search_tsv @@ tsq)
           or (pq is not null and l.search_tsv @@ pq)
           or nq <% l.search_text
           or similarity(lower(l.title), nq) >= 0.3)
  ), scored as (
    select b.*,
      (case when nq is null then 0 else
          (case when lower(b.title) = nq then 100 else 0 end)
        + (case when lower(b.title) like nq || '%' then 40 when lower(b.title) like '%' || nq || '%' then 25 else 0 end)
        + (case when tsq is not null then 30 * ts_rank_cd(b.search_tsv, tsq) else 0 end)
        + (case when pq is not null then 10 * ts_rank(b.search_tsv, pq) else 0 end)
        + (case when lower(b.cname) = nq or lower(coalesce(b.scname,'')) = nq then 20 else 0 end)
        + (case when lower(b.sname) = nq then 30 when lower(b.sname) like '%' || nq || '%' then 15 else 0 end)
        + 15 * word_similarity(nq, b.search_text)
        + (case when b.city is not null and position(' ' || lower(b.city) || ' ' in ' ' || nq || ' ') > 0 then 12 else 0 end)
        + (case when b.state is not null and position(' ' || lower(b.state) || ' ' in ' ' || nq || ' ') > 0 then 8 else 0 end)
       end + 0.3 * b.quality_score)::real as sc,
      (case when nq is null then 'browse'
            when lower(b.title) = nq then 'exact_title'
            when lower(b.title) like '%' || nq || '%' then 'title_phrase'
            when lower(b.sname) like '%' || nq || '%' then 'seller'
            when tsq is not null and b.search_tsv @@ tsq then 'full_text'
            when pq is not null and b.search_tsv @@ pq then 'prefix'
            else 'fuzzy' end) as reason
    from base b
  )
  select x.id, x.slug, x.title, x.price_ngn, x.price_unit, x.is_starting_price, x.city, x.state, x.cname, x.scname, x.sname, x.sslug, x.is_verified,
    (select m.storage_path from public.listing_media lm join public.media_assets m on m.id = lm.media_id where lm.listing_id = x.id and lm.role = 'primary' limit 1),
    x.sc, x.reason, count(*) over ()
  from scored x
  order by x.sc desc, x.published_at desc nulls last
  limit least(greatest(p_limit, 1), 60) offset greatest(p_offset, 0);
end $$;
grant execute on function public.search_listings(text, text, text, text, text, text, numeric, numeric, public.seller_mode, int, int) to anon, authenticated;

-- ===== Seed: plans =====
insert into public.plans (code, name, description, price_ngn_monthly, is_default, sort_order) values
  ('free', 'Free', 'Start selling: up to 3 active listings in your niche', 0, true, 0),
  ('pro', 'Pro', 'Growing sellers: up to 50 active listings', 15000, false, 1);
insert into public.plan_entitlements (plan_id, key, int_value)
  select id, k, v from public.plans p, (values ('max_active_listings', 3), ('max_images_per_listing', 6), ('max_videos_per_listing', 0), ('max_families', 5)) e(k, v) where p.code = 'free';
insert into public.plan_entitlements (plan_id, key, int_value)
  select id, k, v from public.plans p, (values ('max_active_listings', 50), ('max_images_per_listing', 12), ('max_videos_per_listing', 4), ('max_families', 50)) e(k, v) where p.code = 'pro';

-- ===== Seed: taxonomy =====
insert into public.niches (mode, name, slug, description, sort_order) values
  ('product', 'Building Materials', 'building-materials', 'Tiles, doors, sanitary ware, paints, cement and windows', 0),
  ('product', 'Fashion', 'fashion', 'Clothing, fabrics and accessories', 1),
  ('product', 'Electronics', 'electronics', 'Phones, appliances and gadgets', 2),
  ('service', 'Construction & Finishing', 'construction-finishing', 'Tiling, POP, painting and installation services', 3),
  ('service', 'Interior Design', 'interior-design', 'Interior design and decoration', 4);

insert into public.categories (niche_id, name, slug, sort_order)
  select n.id, c.name, c.slug, c.ord from public.niches n,
  (values ('Tiles','tiles',0),('Doors','doors',1),('Sanitary Ware','sanitary-ware',2),('Paints','paints',3),('Cement','cement',4),('Windows','windows',5)) c(name, slug, ord)
  where n.slug = 'building-materials';
insert into public.categories (niche_id, name, slug, sort_order)
  select n.id, c.name, c.slug, c.ord from public.niches n, (values ('Clothing','clothing',0),('Fabrics','fabrics',1),('Shoes','shoes',2)) c(name, slug, ord) where n.slug = 'fashion';
insert into public.categories (niche_id, name, slug, sort_order)
  select n.id, c.name, c.slug, c.ord from public.niches n, (values ('Phones','phones',0),('Home Appliances','home-appliances',1)) c(name, slug, ord) where n.slug = 'electronics';
insert into public.categories (niche_id, name, slug, sort_order)
  select n.id, c.name, c.slug, c.ord from public.niches n, (values ('Tiling Services','tiling-services',0),('POP Ceilings','pop-ceilings',1),('Painting Services','painting-services',2)) c(name, slug, ord) where n.slug = 'construction-finishing';
insert into public.categories (niche_id, name, slug, sort_order)
  select n.id, c.name, c.slug, c.ord from public.niches n, (values ('Residential Interiors','residential-interiors',0)) c(name, slug, ord) where n.slug = 'interior-design';

insert into public.subcategories (category_id, name, slug, sort_order)
  select c.id, s.name, s.slug, s.ord from public.categories c join public.niches n on n.id = c.niche_id and n.slug = 'building-materials',
  (values
    ('tiles','Floor Tiles','floor-tiles',0),('tiles','Wall Tiles','wall-tiles',1),('tiles','Outdoor Tiles','outdoor-tiles',2),
    ('doors','Security Doors','security-doors',0),('doors','Interior Doors','interior-doors',1),('doors','Wooden Doors','wooden-doors',2),
    ('sanitary-ware','WC / Toilets','toilets',0),('sanitary-ware','Wash Hand Basins','basins',1),('sanitary-ware','Shower Systems','showers',2),
    ('paints','Emulsion','emulsion',0),('paints','Gloss','gloss',1),('paints','Textured','textured',2),
    ('cement','Portland Cement','portland',0),
    ('windows','Aluminium Windows','aluminium-windows',0),('windows','Casement Windows','casement-windows',1)
  ) s(cat, name, slug, ord) where c.slug = s.cat;

insert into public.attribute_definitions (category_id, key, label, data_type, is_required, options, unit, min_value, max_value, is_filterable, sort_order, help_text)
  select c.id, a.key, a.label, a.dt::public.attr_type, a.req, a.opts, a.unit, a.minv, a.maxv, a.filt, a.ord, a.help
  from public.categories c join public.niches n on n.id = c.niche_id and n.slug = 'building-materials',
  (values
    ('tiles','size','Tile size','select',true, array['30x30','40x40','60x60','60x120','30x60','20x20'], 'cm', null::numeric, null::numeric, true, 0, 'Nominal tile size'),
    ('tiles','material','Material','select',true, array['Ceramic','Porcelain','Granite','Marble','Vitrified'], null, null, null, true, 1, null),
    ('tiles','finish','Finish','select',false, array['Glossy','Matte','Satin','Rustic'], null, null, null, true, 2, null),
    ('tiles','pieces_per_carton','Pieces per carton','number',false, null, 'pcs', 1, 200, false, 3, null),
    ('tiles','coverage_sqm','Coverage per carton','number',false, null, 'sqm', 0.1, 10, false, 4, null),
    ('doors','material','Material','select',true, array['Steel','Wood','Aluminium','uPVC','Glass'], null, null, null, true, 0, null),
    ('doors','width_cm','Width','number',true, null, 'cm', 40, 300, false, 1, null),
    ('doors','height_cm','Height','number',true, null, 'cm', 150, 400, false, 2, null),
    ('doors','is_fireproof','Fire rated','boolean',false, null, null, null, null, true, 3, null),
    ('sanitary-ware','brand','Brand','text',true, null, null, null, null, true, 0, null),
    ('sanitary-ware','colour','Colour','select',false, array['White','Ivory','Black','Grey'], null, null, null, true, 1, null),
    ('paints','finish','Finish','select',true, array['Matt','Silk','Gloss','Satin','Textured'], null, null, null, true, 0, null),
    ('paints','volume_litres','Volume','number',true, null, 'L', 0.5, 50, true, 1, null),
    ('paints','brand','Brand','text',false, null, null, null, null, true, 2, null),
    ('cement','grade','Grade','select',true, array['32.5R','42.5N','42.5R','52.5N'], null, null, null, true, 0, null),
    ('cement','bag_weight_kg','Bag weight','number',true, null, 'kg', 1, 100, false, 1, null),
    ('cement','brand','Brand','text',true, null, null, null, null, true, 2, null),
    ('windows','frame_material','Frame material','select',true, array['Aluminium','uPVC','Wood','Steel'], null, null, null, true, 0, null),
    ('windows','glass_type','Glass type','select',false, array['Clear','Tinted','Frosted','Reflective'], null, null, null, true, 1, null)
  ) a(cat, key, label, dt, req, opts, unit, minv, maxv, filt, ord, help) where c.slug = a.cat;

insert into public.search_synonyms (term, expansions) values
  ('wc', array['toilet','water closet']),
  ('toilet', array['wc']),
  ('pop', array['ceiling','plaster']),
  ('emulsion', array['paint']),
  ('door', array['doors']),
  ('aluminum', array['aluminium']),
  ('alu', array['aluminium']);