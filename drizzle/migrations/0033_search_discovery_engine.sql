-- 0033_search_discovery_engine.sql
-- Zitro Market Search Discovery Engine:
-- 1. Automatic Search Discovery Outbox (seo_discovery_outbox) with 15-minute window deduplication
-- 2. Non-blocking lifecycle triggers on listings, services, storefronts, categories, and seller subscriptions
-- 3. Admin-only RLS and overview/queue management RPCs

create table if not exists public.seo_discovery_outbox (
  id uuid primary key default gen_random_uuid(),
  canonical_url text not null,
  entity_type text not null check (entity_type in ('product', 'service', 'showroom', 'category', 'subcategory')),
  entity_id uuid,
  event_type text not null check (event_type in ('published', 'updated', 'unpublished', 'deleted', 'visibility_changed')),
  status text not null default 'pending' check (status in ('pending', 'submitted', 'failed', 'skipped')),
  attempts integer not null default 0,
  last_error text,
  next_attempt_at timestamptz not null default now(),
  submitted_at timestamptz,
  dedupe_bucket bigint not null default (floor(extract(epoch from now()) / 900)::bigint),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint seo_discovery_outbox_url_bucket_uniq unique (canonical_url, dedupe_bucket)
);

create index if not exists idx_seo_discovery_outbox_status_next
  on public.seo_discovery_outbox (status, next_attempt_at)
  where status in ('pending', 'failed');

create index if not exists idx_seo_discovery_outbox_created_at
  on public.seo_discovery_outbox (created_at desc);

alter table public.seo_discovery_outbox enable row level security;

drop policy if exists "seo_discovery_outbox_admin_select" on public.seo_discovery_outbox;
create policy "seo_discovery_outbox_admin_select"
  on public.seo_discovery_outbox
  for select
  to authenticated
  using (public.is_admin());

drop policy if exists "seo_discovery_outbox_admin_update" on public.seo_discovery_outbox;
create policy "seo_discovery_outbox_admin_update"
  on public.seo_discovery_outbox
  for update
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());

-- Non-blocking helper that enqueues a canonical path under https://zitromarket.com
create or replace function public.enqueue_seo_discovery_url(
  p_path text,
  p_entity_type text,
  p_entity_id uuid,
  p_event_type text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_clean_path text;
  v_url text;
  v_bucket bigint;
begin
  if p_path is null or btrim(p_path) = '' then
    return;
  end if;

  v_clean_path := regexp_replace(btrim(p_path), '[?#].*$', '');
  if left(v_clean_path, 1) <> '/' then
    v_clean_path := '/' || v_clean_path;
  end if;
  if length(v_clean_path) > 1 then
    v_clean_path := regexp_replace(v_clean_path, '/+$', '');
  end if;

  v_url := 'https://zitromarket.com' || v_clean_path;
  v_bucket := floor(extract(epoch from now()) / 900)::bigint;

  insert into public.seo_discovery_outbox (
    canonical_url,
    entity_type,
    entity_id,
    event_type,
    status,
    dedupe_bucket,
    next_attempt_at,
    updated_at
  )
  values (
    v_url,
    p_entity_type,
    p_entity_id,
    p_event_type,
    'pending',
    v_bucket,
    now(),
    now()
  )
  on conflict (canonical_url, dedupe_bucket) do update
    set event_type = excluded.event_type,
        entity_id = coalesce(excluded.entity_id, public.seo_discovery_outbox.entity_id),
        status = case
          when public.seo_discovery_outbox.status = 'submitted' then 'pending'
          else public.seo_discovery_outbox.status
        end,
        updated_at = now();
exception
  when others then
    -- Never fail seller or admin operations if discovery outbox encounters an unexpected error
    null;
end;
$$;

-- Trigger 1: Product listings lifecycle
create or replace function public.trg_seo_discovery_listings()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_cat_slug text;
begin
  if tg_op = 'DELETE' then
    if old.status = 'published' and old.slug is not null and btrim(old.slug) <> '' then
      perform public.enqueue_seo_discovery_url('/p/' || old.slug, 'product', old.id, 'deleted');
    end if;
    return old;
  end if;

  if tg_op = 'INSERT' then
    if new.status = 'published' and new.slug is not null and btrim(new.slug) <> '' then
      perform public.enqueue_seo_discovery_url('/p/' || new.slug, 'product', new.id, 'published');
      if new.category_id is not null then
        select slug into v_cat_slug from public.categories where id = new.category_id;
        if v_cat_slug is not null then
          perform public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', new.category_id, 'updated');
        end if;
      end if;
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    -- Draft -> Published
    if old.status <> 'published' and new.status = 'published' and new.slug is not null then
      perform public.enqueue_seo_discovery_url('/p/' || new.slug, 'product', new.id, 'published');
    -- Published -> Non-published
    elsif old.status = 'published' and new.status <> 'published' and old.slug is not null then
      perform public.enqueue_seo_discovery_url('/p/' || old.slug, 'product', new.id, 'unpublished');
    -- Meaningful update while published
    elsif new.status = 'published' and (
      old.slug is distinct from new.slug or
      old.title is distinct from new.title or
      old.description is distinct from new.description or
      old.amount is distinct from new.amount or
      old.currency_code is distinct from new.currency_code or
      old.category_id is distinct from new.category_id or
      old.subcategory_id is distinct from new.subcategory_id
    ) then
      if old.slug is distinct from new.slug and old.slug is not null then
        perform public.enqueue_seo_discovery_url('/p/' || old.slug, 'product', new.id, 'unpublished');
      end if;
      if new.slug is not null then
        perform public.enqueue_seo_discovery_url('/p/' || new.slug, 'product', new.id, 'updated');
      end if;
    end if;
    return new;
  end if;

  return new;
end;
$$;

drop trigger if exists seo_discovery_listings_trg on public.listings;
create trigger seo_discovery_listings_trg
  after insert or update or delete on public.listings
  for each row execute function public.trg_seo_discovery_listings();

-- Trigger 2: Services lifecycle
create or replace function public.trg_seo_discovery_services()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    if old.status = 'published' and old.slug is not null and btrim(old.slug) <> '' then
      perform public.enqueue_seo_discovery_url('/service/' || old.slug, 'service', old.id, 'deleted');
    end if;
    return old;
  end if;

  if tg_op = 'INSERT' then
    if new.status = 'published' and new.slug is not null and btrim(new.slug) <> '' then
      perform public.enqueue_seo_discovery_url('/service/' || new.slug, 'service', new.id, 'published');
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if old.status <> 'published' and new.status = 'published' and new.slug is not null then
      perform public.enqueue_seo_discovery_url('/service/' || new.slug, 'service', new.id, 'published');
    elsif old.status = 'published' and new.status <> 'published' and old.slug is not null then
      perform public.enqueue_seo_discovery_url('/service/' || old.slug, 'service', new.id, 'unpublished');
    elsif new.status = 'published' and (
      old.slug is distinct from new.slug or
      old.title is distinct from new.title or
      old.description is distinct from new.description or
      old.amount is distinct from new.amount or
      old.currency_code is distinct from new.currency_code or
      old.category_id is distinct from new.category_id or
      old.subcategory_id is distinct from new.subcategory_id
    ) then
      if old.slug is distinct from new.slug and old.slug is not null then
        perform public.enqueue_seo_discovery_url('/service/' || old.slug, 'service', new.id, 'unpublished');
      end if;
      if new.slug is not null then
        perform public.enqueue_seo_discovery_url('/service/' || new.slug, 'service', new.id, 'updated');
      end if;
    end if;
    return new;
  end if;

  return new;
end;
$$;

drop trigger if exists seo_discovery_services_trg on public.services;
create trigger seo_discovery_services_trg
  after insert or update or delete on public.services
  for each row execute function public.trg_seo_discovery_services();

-- Trigger 3: Storefronts lifecycle
create or replace function public.trg_seo_discovery_storefronts()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' and new.slug is not null and btrim(new.slug) <> '' then
    perform public.enqueue_seo_discovery_url('/s/' || new.slug, 'showroom', new.seller_id, 'published');
  elsif tg_op = 'UPDATE' and (
    old.slug is distinct from new.slug or
    old.display_name is distinct from new.display_name or
    old.bio is distinct from new.bio or
    old.tagline is distinct from new.tagline or
    old.avatar_media_id is distinct from new.avatar_media_id or
    old.cover_media_id is distinct from new.cover_media_id
  ) then
    if old.slug is distinct from new.slug and old.slug is not null then
      perform public.enqueue_seo_discovery_url('/s/' || old.slug, 'showroom', new.seller_id, 'unpublished');
    end if;
    if new.slug is not null then
      perform public.enqueue_seo_discovery_url('/s/' || new.slug, 'showroom', new.seller_id, 'updated');
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists seo_discovery_storefronts_trg on public.storefronts;
create trigger seo_discovery_storefronts_trg
  after insert or update on public.storefronts
  for each row execute function public.trg_seo_discovery_storefronts();

-- Trigger 4: Categories & Subcategories lifecycle
create or replace function public.trg_seo_discovery_categories()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'INSERT' and new.is_active and new.slug is not null then
    perform public.enqueue_seo_discovery_url('/c/' || new.slug, 'category', new.id, 'published');
  elsif tg_op = 'UPDATE' and (
    old.slug is distinct from new.slug or
    old.name is distinct from new.name or
    old.is_active is distinct from new.is_active
  ) then
    if old.slug is not null and (old.slug is distinct from new.slug or not new.is_active) then
      perform public.enqueue_seo_discovery_url('/c/' || old.slug, 'category', new.id, 'unpublished');
    end if;
    if new.is_active and new.slug is not null then
      perform public.enqueue_seo_discovery_url('/c/' || new.slug, 'category', new.id, 'updated');
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists seo_discovery_categories_trg on public.categories;
create trigger seo_discovery_categories_trg
  after insert or update on public.categories
  for each row execute function public.trg_seo_discovery_categories();

-- Trigger 5: Seller subscription visibility transitions (on public.seller_subscriptions)
create or replace function public.trg_seo_discovery_subscriptions()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_store_slug text;
begin
  if tg_op = 'INSERT' or (tg_op = 'UPDATE' and old.status is distinct from new.status) then
    select slug into v_store_slug from public.storefronts where seller_id = new.seller_id;
    if v_store_slug is not null then
      perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'visibility_changed');
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists seo_discovery_subscriptions_trg on public.seller_subscriptions;
create trigger seo_discovery_subscriptions_trg
  after insert or update on public.seller_subscriptions
  for each row execute function public.trg_seo_discovery_subscriptions();
