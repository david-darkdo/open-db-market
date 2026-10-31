-- 0033_search_discovery_engine.sql
-- Zitro Market Search Discovery Engine: Complete Scalability, Lifecycle & Security Architecture
--
-- 1. Automatic Search Discovery Outbox (seo_discovery_outbox) with 15-minute window deduplication
-- 2. Canonical Seller & Showroom Eligibility evaluation functions
-- 3. Comprehensive, non-blocking lifecycle triggers on:
--    - listings (publish, update, unpublish, delete, slug change, category change)
--    - services (publish, update, unpublish, delete, slug change, category change)
--    - storefronts (create, profile update, slug change, eligibility gating)
--    - sellers (suspension, reactivation, mode changes)
--    - categories (create, update, deactivate, slug change)
--    - subcategories (create, update, deactivate, slug change, parent category change)
--    - seller_subscriptions (activation, expiry, cancellation)
-- 4. Safe concurrent queue claiming (FOR UPDATE SKIP LOCKED) and bounded exponential backoff
-- 5. Strict SECURITY DEFINER search_path, explicit grants and admin-only RLS policies

-- ============================================================================
-- 1. Discovery Outbox Table
-- ============================================================================

create table if not exists public.seo_discovery_outbox (
  id uuid primary key default gen_random_uuid(),
  canonical_url text not null,
  entity_type text not null check (entity_type in ('product', 'service', 'showroom', 'category', 'subcategory')),
  entity_id uuid,
  event_type text not null check (event_type in ('published', 'updated', 'unpublished', 'deleted', 'visibility_changed')),
  status text not null default 'pending' check (status in ('pending', 'processing', 'submitted', 'failed', 'dead_letter', 'skipped')),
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
  where status in ('pending', 'failed', 'processing');

create index if not exists idx_seo_discovery_outbox_created_at
  on public.seo_discovery_outbox (created_at desc);

create index if not exists idx_seo_discovery_outbox_updated_at
  on public.seo_discovery_outbox (updated_at desc);

-- ============================================================================
-- 2. Row Level Security & Access Privileges
-- ============================================================================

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

drop policy if exists "seo_discovery_outbox_admin_delete" on public.seo_discovery_outbox;
create policy "seo_discovery_outbox_admin_delete"
  on public.seo_discovery_outbox
  for delete
  to authenticated
  using (public.is_admin());

revoke all on table public.seo_discovery_outbox from public, anon;
grant select, update, delete on table public.seo_discovery_outbox to authenticated;
grant all on table public.seo_discovery_outbox to service_role;

-- ============================================================================
-- 3. Canonical Discovery Eligibility Helpers
-- ============================================================================

-- Check if a seller is active and entitled for a given product/service quota
create or replace function public.is_seller_discovery_eligible(
  p_seller_id uuid,
  p_key text default 'max_active_listings'
)
returns boolean
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_quota int;
begin
  if p_seller_id is null then
    return false;
  end if;

  v_quota := public.seller_entitlement(p_seller_id, p_key);
  return coalesce(v_quota, 0) > 0;
exception
  when others then
    return false;
end;
$$;

revoke all on function public.is_seller_discovery_eligible(uuid, text) from public;
grant execute on function public.is_seller_discovery_eligible(uuid, text) to authenticated, service_role;

-- Check if a showroom (/s/:slug) is eligible for public discovery indexing:
-- 1. Seller is active
-- 2. Seller has active listings quota > 0 OR services quota > 0
-- 3. Seller has at least 1 currently published product OR service
-- 4. Storefront row exists with valid slug
create or replace function public.is_showroom_discovery_eligible(
  p_seller_id uuid
)
returns boolean
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_active boolean;
  v_has_quota boolean;
  v_has_inventory boolean;
begin
  if p_seller_id is null then
    return false;
  end if;

  -- 1. Seller must be active
  select (status = 'active') into v_active
  from public.sellers
  where id = p_seller_id;

  if not coalesce(v_active, false) then
    return false;
  end if;

  -- 2. Entitlement check
  v_has_quota := (
    coalesce(public.seller_entitlement(p_seller_id, 'max_active_listings'), 0) > 0 or
    coalesce(public.seller_entitlement(p_seller_id, 'max_active_services'), 0) > 0
  );

  if not v_has_quota then
    return false;
  end if;

  -- 3. Must have genuinely public inventory
  select (
    exists(select 1 from public.listings where seller_id = p_seller_id and status = 'published') or
    exists(select 1 from public.services where seller_id = p_seller_id and status = 'published')
  ) into v_has_inventory;

  return coalesce(v_has_inventory, false);
exception
  when others then
    return false;
end;
$$;

revoke all on function public.is_showroom_discovery_eligible(uuid) from public;
grant execute on function public.is_showroom_discovery_eligible(uuid) to authenticated, service_role;

-- ============================================================================
-- 4. Non-Blocking URL Enqueue Helper
-- ============================================================================

create or replace function public.enqueue_seo_discovery_url(
  p_path text,
  p_entity_type text,
  p_entity_id uuid,
  p_event_type text
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_clean_path text;
  v_url text;
  v_bucket bigint;
begin
  if p_path is null or btrim(p_path) = '' then
    return;
  end if;

  -- Sanitize path: strip query/fragment, enforce leading slash, trim trailing slash
  v_clean_path := regexp_replace(btrim(p_path), '[?#].*$', '');
  if left(v_clean_path, 1) <> '/' then
    v_clean_path := '/' || v_clean_path;
  end if;
  if length(v_clean_path) > 1 then
    v_clean_path := regexp_replace(v_clean_path, '/+$', '');
  end if;

  -- Disallow private and non-indexable routes
  if v_clean_path in ('/admin', '/sell', '/cart', '/auth', '/settings', '/subscription', '/saved', '/profile', '/create', '/search') or
     v_clean_path like '/admin/%' or
     v_clean_path like '/sell/%' or
     v_clean_path like '/cart/%' or
     v_clean_path like '/auth/%' or
     v_clean_path like '/settings/%' or
     v_clean_path like '/search/%' then
    return;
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
        -- If an event re-occurs, reset terminal or submitted states back to pending
        status = case
          when public.seo_discovery_outbox.status in ('submitted', 'skipped', 'dead_letter') then 'pending'
          else public.seo_discovery_outbox.status
        end,
        attempts = case
          when public.seo_discovery_outbox.status in ('dead_letter', 'submitted') then 0
          else public.seo_discovery_outbox.attempts
        end,
        next_attempt_at = now(),
        updated_at = now();
exception
  when others then
    -- Never fail seller or buyer operations if outbox enqueue encounters an unexpected error
    null;
end;
$$;

revoke all on function public.enqueue_seo_discovery_url(text, text, uuid, text) from public;
grant execute on function public.enqueue_seo_discovery_url(text, text, uuid, text) to authenticated, service_role;

-- ============================================================================
-- 5. Entity Lifecycle Triggers
-- ============================================================================

-- Trigger 1: Product Listings
create or replace function public.trg_seo_discovery_listings()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cat_slug text;
  v_sub_slug text;
  v_store_slug text;
  v_seller_eligible boolean;
begin
  if tg_op = 'DELETE' then
    if old.status = 'published' and old.slug is not null and btrim(old.slug) <> '' then
      perform public.enqueue_seo_discovery_url('/p/' || old.slug, 'product', old.id, 'deleted');
      -- Check if seller still has public showroom inventory
      select slug into v_store_slug from public.storefronts where seller_id = old.seller_id;
      if v_store_slug is not null and not public.is_showroom_discovery_eligible(old.seller_id) then
        perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', old.seller_id, 'unpublished');
      end if;
    end if;
    return old;
  end if;

  if tg_op = 'INSERT' then
    if new.status = 'published' and new.slug is not null and btrim(new.slug) <> '' then
      v_seller_eligible := public.is_seller_discovery_eligible(new.seller_id, 'max_active_listings');
      if v_seller_eligible then
        perform public.enqueue_seo_discovery_url('/p/' || new.slug, 'product', new.id, 'published');
        -- Showroom now has published inventory: ensure showroom is enqueued
        select slug into v_store_slug from public.storefronts where seller_id = new.seller_id;
        if v_store_slug is not null and public.is_showroom_discovery_eligible(new.seller_id) then
          perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'published');
        end if;
      end if;

      if new.category_id is not null then
        select slug into v_cat_slug from public.categories where id = new.category_id;
        if v_cat_slug is not null then
          perform public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', new.category_id, 'updated');
          if new.subcategory_id is not null then
            select slug into v_sub_slug from public.subcategories where id = new.subcategory_id;
            if v_sub_slug is not null then
              perform public.enqueue_seo_discovery_url('/c/' || v_cat_slug || '/' || v_sub_slug, 'subcategory', new.subcategory_id, 'updated');
            end if;
          end if;
        end if;
      end if;
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    -- Draft -> Published
    if old.status <> 'published' and new.status = 'published' and new.slug is not null then
      v_seller_eligible := public.is_seller_discovery_eligible(new.seller_id, 'max_active_listings');
      if v_seller_eligible then
        perform public.enqueue_seo_discovery_url('/p/' || new.slug, 'product', new.id, 'published');
        select slug into v_store_slug from public.storefronts where seller_id = new.seller_id;
        if v_store_slug is not null and public.is_showroom_discovery_eligible(new.seller_id) then
          perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'published');
        end if;
      end if;
    -- Published -> Non-published
    elsif old.status = 'published' and new.status <> 'published' and old.slug is not null then
      perform public.enqueue_seo_discovery_url('/p/' || old.slug, 'product', new.id, 'unpublished');
      select slug into v_store_slug from public.storefronts where seller_id = old.seller_id;
      if v_store_slug is not null and not public.is_showroom_discovery_eligible(old.seller_id) then
        perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', old.seller_id, 'unpublished');
      end if;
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

      -- If category or subcategory changed, re-enqueue affected taxonomy landing pages
      if old.category_id is distinct from new.category_id then
        select slug into v_cat_slug from public.categories where id = old.category_id;
        if v_cat_slug is not null then
          perform public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', old.category_id, 'updated');
        end if;
        select slug into v_cat_slug from public.categories where id = new.category_id;
        if v_cat_slug is not null then
          perform public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', new.category_id, 'updated');
        end if;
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

-- Trigger 2: Services
create or replace function public.trg_seo_discovery_services()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_cat_slug text;
  v_sub_slug text;
  v_store_slug text;
  v_seller_eligible boolean;
begin
  if tg_op = 'DELETE' then
    if old.status = 'published' and old.slug is not null and btrim(old.slug) <> '' then
      perform public.enqueue_seo_discovery_url('/service/' || old.slug, 'service', old.id, 'deleted');
      select slug into v_store_slug from public.storefronts where seller_id = old.seller_id;
      if v_store_slug is not null and not public.is_showroom_discovery_eligible(old.seller_id) then
        perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', old.seller_id, 'unpublished');
      end if;
    end if;
    return old;
  end if;

  if tg_op = 'INSERT' then
    if new.status = 'published' and new.slug is not null and btrim(new.slug) <> '' then
      v_seller_eligible := public.is_seller_discovery_eligible(new.seller_id, 'max_active_services');
      if v_seller_eligible then
        perform public.enqueue_seo_discovery_url('/service/' || new.slug, 'service', new.id, 'published');
        select slug into v_store_slug from public.storefronts where seller_id = new.seller_id;
        if v_store_slug is not null and public.is_showroom_discovery_eligible(new.seller_id) then
          perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'published');
        end if;
      end if;

      if new.category_id is not null then
        select slug into v_cat_slug from public.categories where id = new.category_id;
        if v_cat_slug is not null then
          perform public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', new.category_id, 'updated');
          if new.subcategory_id is not null then
            select slug into v_sub_slug from public.subcategories where id = new.subcategory_id;
            if v_sub_slug is not null then
              perform public.enqueue_seo_discovery_url('/c/' || v_cat_slug || '/' || v_sub_slug, 'subcategory', new.subcategory_id, 'updated');
            end if;
          end if;
        end if;
      end if;
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if old.status <> 'published' and new.status = 'published' and new.slug is not null then
      v_seller_eligible := public.is_seller_discovery_eligible(new.seller_id, 'max_active_services');
      if v_seller_eligible then
        perform public.enqueue_seo_discovery_url('/service/' || new.slug, 'service', new.id, 'published');
        select slug into v_store_slug from public.storefronts where seller_id = new.seller_id;
        if v_store_slug is not null and public.is_showroom_discovery_eligible(new.seller_id) then
          perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'published');
        end if;
      end if;
    elsif old.status = 'published' and new.status <> 'published' and old.slug is not null then
      perform public.enqueue_seo_discovery_url('/service/' || old.slug, 'service', new.id, 'unpublished');
      select slug into v_store_slug from public.storefronts where seller_id = old.seller_id;
      if v_store_slug is not null and not public.is_showroom_discovery_eligible(old.seller_id) then
        perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', old.seller_id, 'unpublished');
      end if;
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

      if old.category_id is distinct from new.category_id then
        select slug into v_cat_slug from public.categories where id = old.category_id;
        if v_cat_slug is not null then
          perform public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', old.category_id, 'updated');
        end if;
        select slug into v_cat_slug from public.categories where id = new.category_id;
        if v_cat_slug is not null then
          perform public.enqueue_seo_discovery_url('/c/' || v_cat_slug, 'category', new.category_id, 'updated');
        end if;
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

-- Trigger 3: Storefronts (Showrooms)
create or replace function public.trg_seo_discovery_storefronts()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_eligible boolean;
begin
  if tg_op = 'DELETE' then
    if old.slug is not null and btrim(old.slug) <> '' then
      perform public.enqueue_seo_discovery_url('/s/' || old.slug, 'showroom', old.seller_id, 'deleted');
    end if;
    return old;
  end if;

  v_eligible := public.is_showroom_discovery_eligible(new.seller_id);

  if tg_op = 'INSERT' then
    -- Strictly check eligibility before promoting showroom to search engines
    if v_eligible and new.slug is not null and btrim(new.slug) <> '' then
      perform public.enqueue_seo_discovery_url('/s/' || new.slug, 'showroom', new.seller_id, 'published');
    end if;
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if old.slug is distinct from new.slug and old.slug is not null then
      perform public.enqueue_seo_discovery_url('/s/' || old.slug, 'showroom', new.seller_id, 'unpublished');
    end if;

    if v_eligible and new.slug is not null and btrim(new.slug) <> '' then
      if old.slug is distinct from new.slug or
         old.display_name is distinct from new.display_name or
         old.bio is distinct from new.bio or
         old.tagline is distinct from new.tagline or
         old.avatar_media_id is distinct from new.avatar_media_id or
         old.cover_media_id is distinct from new.cover_media_id then
        perform public.enqueue_seo_discovery_url('/s/' || new.slug, 'showroom', new.seller_id, 'updated');
      end if;
    elsif not v_eligible and old.slug is not null then
      -- If showroom was previously eligible but now lost eligibility
      perform public.enqueue_seo_discovery_url('/s/' || old.slug, 'showroom', new.seller_id, 'unpublished');
    end if;
    return new;
  end if;

  return new;
end;
$$;

drop trigger if exists seo_discovery_storefronts_trg on public.storefronts;
create trigger seo_discovery_storefronts_trg
  after insert or update or delete on public.storefronts
  for each row execute function public.trg_seo_discovery_storefronts();

-- Trigger 4: Categories
create or replace function public.trg_seo_discovery_categories()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    if old.slug is not null then
      perform public.enqueue_seo_discovery_url('/c/' || old.slug, 'category', old.id, 'deleted');
    end if;
    return old;
  end if;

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
  after insert or update or delete on public.categories
  for each row execute function public.trg_seo_discovery_categories();

-- Trigger 5: Subcategories
create or replace function public.trg_seo_discovery_subcategories()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_old_cat_slug text;
  v_new_cat_slug text;
begin
  if tg_op = 'DELETE' then
    select slug into v_old_cat_slug from public.categories where id = old.category_id;
    if v_old_cat_slug is not null and old.slug is not null then
      perform public.enqueue_seo_discovery_url('/c/' || v_old_cat_slug || '/' || old.slug, 'subcategory', old.id, 'deleted');
    end if;
    return old;
  end if;

  select slug into v_new_cat_slug from public.categories where id = new.category_id;

  if tg_op = 'INSERT' and new.is_active and new.slug is not null and v_new_cat_slug is not null then
    perform public.enqueue_seo_discovery_url('/c/' || v_new_cat_slug || '/' || new.slug, 'subcategory', new.id, 'published');
  elsif tg_op = 'UPDATE' and (
    old.slug is distinct from new.slug or
    old.category_id is distinct from new.category_id or
    old.name is distinct from new.name or
    old.is_active is distinct from new.is_active
  ) then
    select slug into v_old_cat_slug from public.categories where id = old.category_id;
    if v_old_cat_slug is not null and old.slug is not null and (
      old.slug is distinct from new.slug or
      old.category_id is distinct from new.category_id or
      not new.is_active
    ) then
      perform public.enqueue_seo_discovery_url('/c/' || v_old_cat_slug || '/' || old.slug, 'subcategory', new.id, 'unpublished');
    end if;

    if new.is_active and new.slug is not null and v_new_cat_slug is not null then
      perform public.enqueue_seo_discovery_url('/c/' || v_new_cat_slug || '/' || new.slug, 'subcategory', new.id, 'updated');
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists seo_discovery_subcategories_trg on public.subcategories;
create trigger seo_discovery_subcategories_trg
  after insert or update or delete on public.subcategories
  for each row execute function public.trg_seo_discovery_subcategories();

-- Trigger 6: Sellers (Status transitions)
create or replace function public.trg_seo_discovery_sellers()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_store_slug text;
  v_eligible boolean;
begin
  if tg_op = 'UPDATE' and old.status is distinct from new.status then
    select slug into v_store_slug from public.storefronts where seller_id = new.id;
    v_eligible := public.is_showroom_discovery_eligible(new.id);

    if v_store_slug is not null then
      if new.status = 'active' and v_eligible then
        perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.id, 'visibility_changed');
      elsif new.status <> 'active' then
        perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.id, 'unpublished');
      end if;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists seo_discovery_sellers_trg on public.sellers;
create trigger seo_discovery_sellers_trg
  after update on public.sellers
  for each row execute function public.trg_seo_discovery_sellers();

-- Trigger 7: Seller Subscriptions (Visibility transitions)
create or replace function public.trg_seo_discovery_subscriptions()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_store_slug text;
  v_eligible boolean;
begin
  if tg_op = 'INSERT' or (tg_op = 'UPDATE' and old.status is distinct from new.status) then
    select slug into v_store_slug from public.storefronts where seller_id = new.seller_id;
    v_eligible := public.is_showroom_discovery_eligible(new.seller_id);

    if v_store_slug is not null then
      if v_eligible then
        perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'visibility_changed');
      else
        perform public.enqueue_seo_discovery_url('/s/' || v_store_slug, 'showroom', new.seller_id, 'unpublished');
      end if;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists seo_discovery_subscriptions_trg on public.seller_subscriptions;
create trigger seo_discovery_subscriptions_trg
  after insert or update on public.seller_subscriptions
  for each row execute function public.trg_seo_discovery_subscriptions();

-- ============================================================================
-- 6. Concurrent Queue Worker RPCs
-- ============================================================================

-- Claim a batch of due events atomically using FOR UPDATE SKIP LOCKED
create or replace function public.claim_seo_discovery_queue(
  p_batch_size integer default 200,
  p_lock_seconds integer default 300
)
returns table (
  id uuid,
  canonical_url text,
  entity_type text,
  event_type text,
  attempts integer
)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  -- Only administrators or service role may claim queue batches
  if not (public.is_admin() or auth.role() = 'service_role') then
    raise exception 'ADMIN_REQUIRED';
  end if;

  return query
  with claimed as (
    select o.id
    from public.seo_discovery_outbox o
    where (
      (o.status in ('pending', 'failed') and o.next_attempt_at <= now())
      or
      (o.status = 'processing' and o.next_attempt_at <= now())
    )
      and o.attempts < 6
    order by o.next_attempt_at asc, o.created_at asc
    limit least(greatest(coalesce(p_batch_size, 200), 1), 1000)
    for update skip locked
  )
  update public.seo_discovery_outbox u
  set status = 'processing',
      next_attempt_at = now() + (least(greatest(coalesce(p_lock_seconds, 300), 60), 3600) || ' seconds')::interval,
      updated_at = now()
  from claimed
  where u.id = claimed.id
  returning u.id, u.canonical_url, u.entity_type, u.event_type, u.attempts;
end;
$$;

revoke all on function public.claim_seo_discovery_queue(integer, integer) from public;
grant execute on function public.claim_seo_discovery_queue(integer, integer) to authenticated, service_role;

-- Report the result of a dispatched batch
create or replace function public.report_seo_discovery_batch(
  p_results jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_item jsonb;
  v_id uuid;
  v_accepted boolean;
  v_status_code int;
  v_error text;
  v_curr_attempts int;
  v_next_attempts int;
  v_backoff_sec int;
begin
  if not (public.is_admin() or auth.role() = 'service_role') then
    raise exception 'ADMIN_REQUIRED';
  end if;

  for v_item in select * from jsonb_array_elements(p_results)
  loop
    v_id := (v_item->>'id')::uuid;
    v_accepted := coalesce((v_item->>'accepted')::boolean, false);
    v_status_code := (v_item->>'http_status')::int;
    v_error := v_item->>'error';

    select attempts into v_curr_attempts from public.seo_discovery_outbox where id = v_id;
    v_next_attempts := coalesce(v_curr_attempts, 0) + 1;

    if v_accepted then
      update public.seo_discovery_outbox
      set status = 'submitted',
          attempts = v_next_attempts,
          submitted_at = now(),
          last_error = null,
          updated_at = now()
      where id = v_id
        and status = 'processing';
    else
      -- Compute bounded exponential backoff (1m, 2m, 4m, 8m, 16m, max 6h)
      v_backoff_sec := least(21600, 60 * power(2, least(v_next_attempts - 1, 8)));

      update public.seo_discovery_outbox
      set status = case when v_next_attempts >= 6 then 'dead_letter' else 'failed' end,
          attempts = v_next_attempts,
          last_error = coalesce(v_error, 'HTTP ' || coalesce(v_status_code::text, 'unknown')),
          next_attempt_at = now() + (v_backoff_sec || ' seconds')::interval,
          updated_at = now()
      where id = v_id
        and status = 'processing';
    end if;
  end loop;
end;
$$;

revoke all on function public.report_seo_discovery_batch(jsonb) from public;
grant execute on function public.report_seo_discovery_batch(jsonb) to authenticated, service_role;

-- Retry all failed and dead_letter events
create or replace function public.retry_failed_seo_discovery_events()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_count int;
begin
  if not (public.is_admin() or auth.role() = 'service_role') then
    raise exception 'ADMIN_REQUIRED';
  end if;

  with updated as (
    update public.seo_discovery_outbox
    set status = 'pending',
        attempts = 0,
        next_attempt_at = now(),
        last_error = null,
        updated_at = now()
    where status in ('failed', 'dead_letter')
    returning id
  )
  select count(*) into v_count from updated;

  return v_count;
end;
$$;

revoke all on function public.retry_failed_seo_discovery_events() from public;
grant execute on function public.retry_failed_seo_discovery_events() to authenticated, service_role;

-- Get live queue statistics
create or replace function public.get_seo_discovery_queue_stats()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  v_pending int;
  v_processing int;
  v_submitted int;
  v_failed int;
  v_dead_letter int;
  v_skipped int;
begin
  if not (public.is_admin() or auth.role() = 'service_role') then
    raise exception 'ADMIN_REQUIRED';
  end if;

  select
    count(*) filter (where status = 'pending'),
    count(*) filter (where status = 'processing'),
    count(*) filter (where status = 'submitted'),
    count(*) filter (where status = 'failed'),
    count(*) filter (where status = 'dead_letter'),
    count(*) filter (where status = 'skipped')
  into
    v_pending,
    v_processing,
    v_submitted,
    v_failed,
    v_dead_letter,
    v_skipped
  from public.seo_discovery_outbox;

  return jsonb_build_object(
    'pending', coalesce(v_pending, 0),
    'processing', coalesce(v_processing, 0),
    'submitted', coalesce(v_submitted, 0),
    'failed', coalesce(v_failed, 0),
    'dead_letter', coalesce(v_dead_letter, 0),
    'skipped', coalesce(v_skipped, 0),
    'total', coalesce(v_pending, 0) + coalesce(v_processing, 0) + coalesce(v_submitted, 0) + coalesce(v_failed, 0) + coalesce(v_dead_letter, 0) + coalesce(v_skipped, 0)
  );
end;
$$;

revoke all on function public.get_seo_discovery_queue_stats() from public;
grant execute on function public.get_seo_discovery_queue_stats() to authenticated, service_role;
