-- 0034_search_discovery_hardening.sql
-- Zitro Market Phase 1.1: Search Discovery Security & Reliability Hardening
--
-- 1. Secure Enqueue Function:
--    - Revoke direct execution from PUBLIC, anon, authenticated
--    - Grant execution to service_role
--    - Enforce internal authorization guard (postgres, service_role, is_admin)
-- 2. Hardened Worker & Diagnostic RPC Permissions:
--    - Revoke direct execution from PUBLIC and anon for:
--      * claim_seo_discovery_queue
--      * report_seo_discovery_batch
--      * get_seo_discovery_queue_stats
--      * retry_failed_seo_discovery_events
--      * is_seller_discovery_eligible
--      * is_showroom_discovery_eligible
--    - Preserve authenticated (admin-checked) and service_role execution
-- 3. Pre-Submission Queue Eligibility Rechecking:
--    - Atomically verify entity existence and discovery eligibility before submission
--    - Safely transition obsolete or ineligible records to 'skipped' with diagnostic reason
-- 4. Bounded & Targeted Retry Controls:
--    - Support single-event retry (p_event_id) and bounded bulk retry (p_limit)
-- 5. Discovery Worker Execution Log:
--    - Create public.seo_discovery_run_log for auditability and failure diagnosis

-- ============================================================================
-- 1. Secure Discovery Enqueue Function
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
  -- 1. Authorization Guard:
  -- Allowed callers:
  -- - Database triggers running under postgres (current_user = 'postgres')
  -- - Server-side background jobs / cron (auth.role() = 'service_role')
  -- - Authenticated administrators (public.is_admin() = true)
  if not (
    current_user = 'postgres' or
    session_user = 'postgres' or
    auth.role() = 'service_role' or
    public.is_admin()
  ) then
    raise exception 'UNAUTHORIZED: Discovery enqueue requires admin or service role privileges'
      using errcode = '42501';
  end if;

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
    -- Re-throw authorization exceptions so unauthorized attempts fail explicitly
    if sqlstate = '42501' then
      raise;
    end if;
    -- Non-fatal for other unexpected database errors to protect triggering transaction
    null;
end;
$$;

-- Revoke direct RPC execution from untrusted roles
revoke all on function public.enqueue_seo_discovery_url(text, text, uuid, text) from public, anon, authenticated;
-- Grant execution strictly to service_role
grant execute on function public.enqueue_seo_discovery_url(text, text, uuid, text) to service_role;

-- ============================================================================
-- 2. Revoke Anonymous Execution on Worker & Helper RPCs
-- ============================================================================

-- A. Eligibility helpers
revoke all on function public.is_seller_discovery_eligible(uuid, text) from public, anon;
grant execute on function public.is_seller_discovery_eligible(uuid, text) to authenticated, service_role;

revoke all on function public.is_showroom_discovery_eligible(uuid) from public, anon;
grant execute on function public.is_showroom_discovery_eligible(uuid) to authenticated, service_role;

-- B. Queue worker RPCs
revoke all on function public.claim_seo_discovery_queue(integer, integer) from public, anon;
grant execute on function public.claim_seo_discovery_queue(integer, integer) to authenticated, service_role;

revoke all on function public.report_seo_discovery_batch(jsonb) from public, anon;
grant execute on function public.report_seo_discovery_batch(jsonb) to authenticated, service_role;

revoke all on function public.retry_failed_seo_discovery_events() from public, anon;
grant execute on function public.retry_failed_seo_discovery_events() to authenticated, service_role;

revoke all on function public.get_seo_discovery_queue_stats() from public, anon;
grant execute on function public.get_seo_discovery_queue_stats() to authenticated, service_role;

-- ============================================================================
-- 3. Hardened Queue Claiming with Pre-Submission Eligibility Rechecking
-- ============================================================================

drop function if exists public.claim_seo_discovery_queue(integer, integer);

create or replace function public.claim_seo_discovery_queue(
  p_batch_size integer default 200,
  p_lock_seconds integer default 300
)
returns table (
  id uuid,
  canonical_url text,
  entity_type text,
  entity_id uuid,
  event_type text,
  attempts integer
)
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_candidate_id uuid;
  v_entity_type text;
  v_entity_id uuid;
  v_event_type text;
  v_canonical_url text;
  v_is_eligible boolean;
  v_skip_reason text;
begin
  -- Only administrators or service role may claim queue batches
  if not (public.is_admin() or auth.role() = 'service_role') then
    raise exception 'ADMIN_REQUIRED';
  end if;

  -- 1. Recheck eligibility and skip obsolete/ineligible records
  -- Candidates due for processing
  for v_candidate_id, v_canonical_url, v_entity_type, v_entity_id, v_event_type in
    select o.id, o.canonical_url, o.entity_type, o.entity_id, o.event_type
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
  loop
    v_is_eligible := true;
    v_skip_reason := null;

    -- For published/updated events, verify target entity is still active and public
    if v_event_type in ('published', 'updated', 'visibility_changed') then
      if v_entity_type = 'product' and v_entity_id is not null then
        select (
          l.status = 'published' and
          l.slug is not null and
          public.is_seller_discovery_eligible(l.seller_id, 'max_active_listings')
        )
        into v_is_eligible
        from public.listings l
        where l.id = v_entity_id;

        if not coalesce(v_is_eligible, false) then
          v_skip_reason := 'SKIPPED_INELIGIBLE: Product is no longer published or seller is inactive/unentitled';
        end if;

      elsif v_entity_type = 'service' and v_entity_id is not null then
        select (
          s.status = 'published' and
          s.slug is not null and
          public.is_seller_discovery_eligible(s.seller_id, 'max_active_services')
        )
        into v_is_eligible
        from public.services s
        where s.id = v_entity_id;

        if not coalesce(v_is_eligible, false) then
          v_skip_reason := 'SKIPPED_INELIGIBLE: Service is no longer published or seller is inactive/unentitled';
        end if;

      elsif v_entity_type = 'showroom' and v_entity_id is not null then
        v_is_eligible := public.is_showroom_discovery_eligible(v_entity_id);
        if not coalesce(v_is_eligible, false) then
          v_skip_reason := 'SKIPPED_INELIGIBLE: Showroom no longer satisfies active inventory or seller entitlement criteria';
        end if;

      elsif v_entity_type = 'category' and v_entity_id is not null then
        select c.is_active into v_is_eligible
        from public.categories c
        where c.id = v_entity_id;

        if not coalesce(v_is_eligible, false) then
          v_skip_reason := 'SKIPPED_INELIGIBLE: Category is inactive or has been deleted';
        end if;

      elsif v_entity_type = 'subcategory' and v_entity_id is not null then
        select (sub.is_active and c.is_active) into v_is_eligible
        from public.subcategories sub
        join public.categories c on c.id = sub.category_id
        where sub.id = v_entity_id;

        if not coalesce(v_is_eligible, false) then
          v_skip_reason := 'SKIPPED_INELIGIBLE: Subcategory or parent category is inactive';
        end if;
      end if;
    end if;

    -- If ineligible, mark skipped immediately and do not return for submission
    if not coalesce(v_is_eligible, true) then
      update public.seo_discovery_outbox
      set status = 'skipped',
          last_error = v_skip_reason,
          updated_at = now()
      where id = v_candidate_id;
    end if;
  end loop;

  -- 2. Claim remaining eligible records with row lock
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
  returning u.id, u.canonical_url, u.entity_type, u.entity_id, u.event_type, u.attempts;
end;
$$;

revoke all on function public.claim_seo_discovery_queue(integer, integer) from public, anon;
grant execute on function public.claim_seo_discovery_queue(integer, integer) to authenticated, service_role;

-- ============================================================================
-- 4. Bounded & Targeted Retry Controls
-- ============================================================================

drop function if exists public.retry_failed_seo_discovery_events();
drop function if exists public.retry_failed_seo_discovery_events(integer, uuid);

create or replace function public.retry_failed_seo_discovery_events(
  p_limit integer default 100,
  p_event_id uuid default null
)
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_count int;
  v_safe_limit int;
begin
  if not (public.is_admin() or auth.role() = 'service_role') then
    raise exception 'ADMIN_REQUIRED';
  end if;

  v_safe_limit := least(greatest(coalesce(p_limit, 100), 1), 1000);

  if p_event_id is not null then
    -- Safe single-event retry
    with updated as (
      update public.seo_discovery_outbox
      set status = 'pending',
          attempts = 0,
          next_attempt_at = now(),
          last_error = null,
          updated_at = now()
      where id = p_event_id
        and status in ('failed', 'dead_letter', 'skipped')
      returning id
    )
    select count(*) into v_count from updated;
  else
    -- Safe bounded bulk retry
    with candidates as (
      select id
      from public.seo_discovery_outbox
      where status in ('failed', 'dead_letter')
      order by updated_at desc
      limit v_safe_limit
      for update skip locked
    ),
    updated as (
      update public.seo_discovery_outbox u
      set status = 'pending',
          attempts = 0,
          next_attempt_at = now(),
          last_error = null,
          updated_at = now()
      from candidates c
      where u.id = c.id
      returning u.id
    )
    select count(*) into v_count from updated;
  end if;

  return coalesce(v_count, 0);
end;
$$;

revoke all on function public.retry_failed_seo_discovery_events(integer, uuid) from public, anon;
grant execute on function public.retry_failed_seo_discovery_events(integer, uuid) to authenticated, service_role;

-- Ensure no ambiguous zero-arg overload exists that confuses PostgREST (PGRST203)
drop function if exists public.retry_failed_seo_discovery_events();

-- ============================================================================
-- 5. Discovery Worker Execution Log Table
-- ============================================================================

create table if not exists public.seo_discovery_run_log (
  id uuid primary key default gen_random_uuid(),
  run_source text not null check (run_source in ('scheduled_cron', 'admin_manual', 'cli_backfill')),
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  claimed_count integer not null default 0,
  submitted_count integer not null default 0,
  failed_count integer not null default 0,
  skipped_count integer not null default 0,
  http_status integer,
  duration_ms integer,
  error_message text,
  created_at timestamptz not null default now()
);

create index if not exists idx_seo_discovery_run_log_created_at
  on public.seo_discovery_run_log (created_at desc);

alter table public.seo_discovery_run_log enable row level security;

drop policy if exists "seo_discovery_run_log_admin_select" on public.seo_discovery_run_log;
create policy "seo_discovery_run_log_admin_select"
  on public.seo_discovery_run_log
  for select
  to authenticated
  using (public.is_admin());

drop policy if exists "seo_discovery_run_log_admin_insert" on public.seo_discovery_run_log;
create policy "seo_discovery_run_log_admin_insert"
  on public.seo_discovery_run_log
  for insert
  to authenticated
  with check (public.is_admin());

revoke all on table public.seo_discovery_run_log from public, anon;
grant select, insert on table public.seo_discovery_run_log to authenticated;
grant all on table public.seo_discovery_run_log to service_role;
