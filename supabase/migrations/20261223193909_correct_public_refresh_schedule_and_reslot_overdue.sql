CREATE OR REPLACE FUNCTION public.sync_item_refresh_schedule()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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

  IF NEW.status = 'published' AND NEW.quota_paused_at IS NULL AND coalesce(v_seller_active, false) THEN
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
              OR public.listing_refresh_schedules.next_refresh_at <= now()
            THEN now() + make_interval(hours => EXCLUDED.interval_hours, mins => v_stagger_minutes)
            ELSE public.listing_refresh_schedules.next_refresh_at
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
              OR public.listing_refresh_schedules.next_refresh_at <= now()
            THEN now() + make_interval(hours => EXCLUDED.interval_hours, mins => v_stagger_minutes)
            ELSE public.listing_refresh_schedules.next_refresh_at
          END,
          updated_at = now();
    END IF;
  ELSE
    -- Pause existing schedule if listing/service is no longer published or seller is suspended
    IF v_kind = 'product' THEN
      UPDATE public.listing_refresh_schedules
      SET refresh_status = 'paused',
          pause_reason = CASE
            WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive'
            WHEN NEW.status <> 'published' THEN 'item_' || NEW.status::text
            ELSE 'item_not_public'
          END,
          updated_at = now()
      WHERE listing_id = NEW.id AND refresh_status = 'active';
    ELSE
      UPDATE public.listing_refresh_schedules
      SET refresh_status = 'paused',
          pause_reason = CASE
            WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive'
            WHEN NEW.status <> 'published' THEN 'item_' || NEW.status::text
            ELSE 'item_not_public'
          END,
          updated_at = now()
      WHERE service_id = NEW.id AND refresh_status = 'active';
    END IF;
  END IF;

  RETURN NEW;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.process_due_listing_refreshes(p_batch_size integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  rec RECORD;
  v_now timestamptz := now();
  v_interval integer;
  v_sub_id uuid;
  v_stagger_minutes integer;
  v_next timestamptz;
  v_seller_active boolean;
  v_item_published boolean;
  v_item_public boolean;
  v_quota integer;
  v_refreshed_products integer := 0;
  v_refreshed_services integer := 0;
  v_paused integer := 0;
BEGIN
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
      SELECT (status = 'published'), (quota_paused_at IS NULL)
      INTO v_item_published, v_item_public
      FROM public.listings WHERE id = rec.listing_id;
      v_quota := public.seller_entitlement(rec.seller_id, 'max_active_listings');
    ELSE
      SELECT (status = 'published'), (quota_paused_at IS NULL)
      INTO v_item_published, v_item_public
      FROM public.services WHERE id = rec.service_id;
      v_quota := public.seller_entitlement(rec.seller_id, 'max_active_services');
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

    v_interval := GREATEST(1, public.seller_refresh_interval_hours(rec.seller_id));
    v_sub_id := public.active_seller_subscription_id(rec.seller_id);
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
$function$
;

CREATE OR REPLACE FUNCTION public.recalculate_seller_refresh_schedules(p_seller_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
  v_interval integer;
  v_sub_id uuid;
  v_seller_active boolean;
  v_mode public.seller_mode;
  v_quota integer;
BEGIN
  SELECT (status = 'active'), mode INTO v_seller_active, v_mode FROM public.sellers WHERE id = p_seller_id;
  v_interval := GREATEST(1, public.seller_refresh_interval_hours(p_seller_id));
  v_sub_id := public.active_seller_subscription_id(p_seller_id);
  v_quota := public.seller_entitlement(p_seller_id, CASE WHEN v_mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END);

  IF NOT coalesce(v_seller_active, false) OR coalesce(v_quota, 0) <= 0 THEN
    UPDATE public.listing_refresh_schedules
    SET refresh_status = 'paused',
        pause_reason = CASE WHEN NOT coalesce(v_seller_active, false) THEN 'seller_inactive' ELSE 'entitlement_exhausted' END,
        updated_at = now()
    WHERE seller_id = p_seller_id AND refresh_status = 'active';
    RETURN;
  END IF;

  -- Reactivate eligible paused items AND align all schedules to effective interval
  UPDATE public.listing_refresh_schedules s
  SET interval_hours = v_interval,
      subscription_id = v_sub_id,
      refresh_status = CASE
        WHEN s.refresh_status = 'paused' AND s.pause_reason IN ('seller_inactive', 'entitlement_exhausted', 'item_not_published', 'item_not_public')
             AND (
               (s.item_kind = 'product' AND EXISTS (SELECT 1 FROM public.listings l WHERE l.id = s.listing_id AND l.status = 'published' AND l.quota_paused_at IS NULL))
               OR
               (s.item_kind = 'service' AND EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = s.service_id AND sv.status = 'published' AND sv.quota_paused_at IS NULL))
             )
        THEN 'active'
        ELSE s.refresh_status
      END,
      pause_reason = CASE
        WHEN s.refresh_status = 'paused' AND s.pause_reason IN ('seller_inactive', 'entitlement_exhausted', 'item_not_published', 'item_not_public')
             AND (
               (s.item_kind = 'product' AND EXISTS (SELECT 1 FROM public.listings l WHERE l.id = s.listing_id AND l.status = 'published' AND l.quota_paused_at IS NULL))
               OR
               (s.item_kind = 'service' AND EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = s.service_id AND sv.status = 'published' AND sv.quota_paused_at IS NULL))
             )
        THEN NULL
        ELSE s.pause_reason
      END,
      next_refresh_at = CASE
        WHEN s.refresh_status = 'paused' OR s.next_refresh_at <= now()
        THEN now() + make_interval(
          hours => v_interval,
          mins => abs(('x' || substr(md5(coalesce(s.listing_id, s.service_id)::text), 1, 6))::bit(24)::integer) % 45
        )
        ELSE s.next_refresh_at
      END,
      updated_at = now()
  WHERE s.seller_id = p_seller_id;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.zitro_assign_refresh_slot()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  h integer;
  p bigint;
  o bigint;
  e bigint;
begin
  if new.refresh_status <> 'active' then
    return new;
  end if;

  select refresh_interval_hours
    into h
  from public.seller_account_promotions
  where seller_id = new.seller_id
    and status = 'active'
    and refresh_interval_hours > 0;

  if h is null then
    return new;
  end if;

  new.interval_hours := h;

  if tg_op = 'UPDATE'
     and old.refresh_status = 'active'
     and old.next_refresh_at <= now()
     and new.last_refresh_at is not distinct from old.last_refresh_at
     and new.next_refresh_at is not distinct from old.next_refresh_at then
    new.next_refresh_at := old.next_refresh_at;
    return new;
  end if;

  p := h::bigint * 3600;
  o := (('x' || substr(md5(coalesce(new.listing_id, new.service_id)::text), 1, 8))::bit(32)::bigint % p);
  e := floor(extract(epoch from now()))::bigint;
  new.next_refresh_at := to_timestamp(((e - o) / p + 1) * p + o);
  return new;
end;
$function$
;

DROP TRIGGER IF EXISTS zz_sync_listing_refresh_schedule ON public.listings;
CREATE TRIGGER zz_sync_listing_refresh_schedule
AFTER INSERT OR UPDATE OF status, seller_id, published_at, quota_paused_at
ON public.listings FOR EACH ROW EXECUTE FUNCTION public.sync_item_refresh_schedule();

DROP TRIGGER IF EXISTS zz_sync_service_refresh_schedule ON public.services;
CREATE TRIGGER zz_sync_service_refresh_schedule
AFTER INSERT OR UPDATE OF status, seller_id, published_at, quota_paused_at
ON public.services FOR EACH ROW EXECUTE FUNCTION public.sync_item_refresh_schedule();

UPDATE public.listing_refresh_schedules rs
SET refresh_status='paused', pause_reason='item_not_public', updated_at=now()
FROM public.listings l
WHERE rs.item_kind='product' AND rs.listing_id=l.id AND rs.refresh_status='active'
  AND l.status='published' AND l.quota_paused_at IS NOT NULL;

UPDATE public.listing_refresh_schedules rs
SET refresh_status='paused', pause_reason='item_not_public', updated_at=now()
FROM public.services sv
WHERE rs.item_kind='service' AND rs.service_id=sv.id AND rs.refresh_status='active'
  AND sv.status='published' AND sv.quota_paused_at IS NOT NULL;

WITH due_sellers AS MATERIALIZED (
  SELECT DISTINCT seller_id FROM public.listing_refresh_schedules
  WHERE refresh_status='active' AND next_refresh_at<=now()
),
seller_intervals AS MATERIALIZED (
  SELECT seller_id, GREATEST(1, public.seller_refresh_interval_hours(seller_id)) interval_hours
  FROM due_sellers
),
eligible AS MATERIALIZED (
  SELECT rs.id, si.interval_hours,
    abs(('x' || substr(md5(coalesce(rs.listing_id,rs.service_id)::text),1,6))::bit(24)::integer)%45 stagger_minutes
  FROM public.listing_refresh_schedules rs
  JOIN seller_intervals si ON si.seller_id=rs.seller_id
  JOIN public.sellers s ON s.id=rs.seller_id AND s.status='active'
  WHERE rs.refresh_status='active' AND rs.next_refresh_at<=now()
    AND (
      (rs.item_kind='product' AND EXISTS(SELECT 1 FROM public.listings l WHERE l.id=rs.listing_id AND l.status='published' AND l.quota_paused_at IS NULL)
       AND coalesce(public.seller_entitlement(rs.seller_id,'max_active_listings'),0)>0)
      OR
      (rs.item_kind='service' AND EXISTS(SELECT 1 FROM public.services sv WHERE sv.id=rs.service_id AND sv.status='published' AND sv.quota_paused_at IS NULL)
       AND coalesce(public.seller_entitlement(rs.seller_id,'max_active_services'),0)>0)
    )
)
UPDATE public.listing_refresh_schedules rs
SET interval_hours=e.interval_hours,
    next_refresh_at=now()+make_interval(hours=>e.interval_hours,mins=>e.stagger_minutes),
    updated_at=now()
FROM eligible e WHERE rs.id=e.id;

SELECT cron.alter_job(jobid, active := true)
FROM cron.job
WHERE jobname = 'zitro-listing-refresh-worker';
