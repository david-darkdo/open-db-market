-- Migration: 0101_seo_monitoring_and_backlog_cleanup
-- Purpose:
--   1. Add seo_reconciliation_runs monitoring table + run_seo_reconciliation_snapshot() RPC.
--   2. Safely classify and triage historical/duplicate/superseded seo_discovery_outbox rows
--      while preserving genuinely active published/updated URLs and genuine unpublished/deleted removals.
--   3. Register a 6-hourly pg_cron maintenance job for ongoing entitlement/SEO state reconciliation.

CREATE TABLE IF NOT EXISTS public.seo_reconciliation_runs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  run_source text NOT NULL DEFAULT 'manual',
  expired_subscriptions_processed integer NOT NULL DEFAULT 0,
  active_products integer NOT NULL DEFAULT 0,
  paused_quota_products integer NOT NULL DEFAULT 0,
  active_services integer NOT NULL DEFAULT 0,
  paused_quota_services integer NOT NULL DEFAULT 0,
  eligible_showrooms integer NOT NULL DEFAULT 0,
  empty_or_ineligible_showrooms integer NOT NULL DEFAULT 0,
  indexable_location_pages integer NOT NULL DEFAULT 0,
  outbox_pending integer NOT NULL DEFAULT 0,
  outbox_submitted integer NOT NULL DEFAULT 0,
  outbox_failed integer NOT NULL DEFAULT 0,
  outbox_skipped integer NOT NULL DEFAULT 0,
  redirect_registry_count integer NOT NULL DEFAULT 0,
  notes jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS seo_reconciliation_runs_created_idx
  ON public.seo_reconciliation_runs (created_at DESC);

ALTER TABLE public.seo_reconciliation_runs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS seo_reconciliation_runs_admin_select ON public.seo_reconciliation_runs;
CREATE POLICY seo_reconciliation_runs_admin_select
  ON public.seo_reconciliation_runs
  FOR SELECT
  TO authenticated
  USING (public.is_admin());

GRANT SELECT ON public.seo_reconciliation_runs TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.triage_seo_discovery_outbox()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_superseded integer := 0;
  v_ineligible_pub integer := 0;
  v_stale_unpub integer := 0;
BEGIN
  IF NOT (
    current_user = 'postgres' OR
    session_user = 'postgres' OR
    auth.role() = 'service_role' OR
    public.is_admin()
  ) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  -- 1. Skip older pending/failed events superseded by a newer event for the exact same canonical_url
  WITH ranked AS (
    SELECT
      id,
      row_number() OVER (PARTITION BY canonical_url ORDER BY created_at DESC, id DESC) AS rn
    FROM public.seo_discovery_outbox
    WHERE status IN ('pending', 'failed')
  ),
  upd AS (
    UPDATE public.seo_discovery_outbox o
    SET status = 'skipped',
        last_error = 'SKIPPED_SUPERSEDED: Replaced by newer outbox event for same canonical URL',
        updated_at = now()
    FROM ranked r
    WHERE o.id = r.id
      AND r.rn > 1
    RETURNING o.id
  )
  SELECT count(*) INTO v_superseded FROM upd;

  -- 2. Skip pending/failed publish/update events whose entity is currently ineligible (paused/draft/deleted/empty showroom)
  WITH upd AS (
    UPDATE public.seo_discovery_outbox o
    SET status = 'skipped',
        last_error = 'SKIPPED_INELIGIBLE: Entity is not currently active or eligible for discovery',
        updated_at = now()
    WHERE o.status IN ('pending', 'failed')
      AND o.event_type IN ('published', 'updated', 'visibility_changed')
      AND (
        (o.entity_type = 'product' AND (
          o.entity_id IS NULL OR NOT EXISTS (
            SELECT 1 FROM public.listings l
            WHERE l.id = o.entity_id
              AND l.status = 'published'
              AND l.quota_paused_at IS NULL
              AND public.is_seller_discovery_eligible(l.seller_id, 'max_active_listings')
          )
        ))
        OR (o.entity_type = 'service' AND (
          o.entity_id IS NULL OR NOT EXISTS (
            SELECT 1 FROM public.services sv
            WHERE sv.id = o.entity_id
              AND sv.status = 'published'
              AND sv.quota_paused_at IS NULL
              AND public.is_seller_discovery_eligible(sv.seller_id, 'max_active_services')
          )
        ))
        OR (o.entity_type = 'showroom' AND (
          o.entity_id IS NULL OR NOT public.is_showroom_discovery_eligible(o.entity_id)
        ))
        OR (o.entity_type = 'category' AND (
          o.entity_id IS NULL OR NOT EXISTS (
            SELECT 1 FROM public.categories c
            WHERE c.id = o.entity_id AND c.is_active = true
              AND (
                EXISTS (SELECT 1 FROM public.listings l JOIN public.sellers sel ON sel.id = l.seller_id WHERE l.category_id = c.id AND l.status = 'published' AND l.quota_paused_at IS NULL AND sel.status = 'active')
                OR EXISTS (SELECT 1 FROM public.services sv JOIN public.sellers sel ON sel.id = sv.seller_id WHERE sv.category_id = c.id AND sv.status = 'published' AND sv.quota_paused_at IS NULL AND sel.status = 'active')
              )
          )
        ))
        OR (o.entity_type = 'subcategory' AND (
          o.entity_id IS NULL OR NOT EXISTS (
            SELECT 1 FROM public.subcategories sub
            JOIN public.categories c ON c.id = sub.category_id
            WHERE sub.id = o.entity_id AND sub.is_active = true AND c.is_active = true
              AND (
                EXISTS (SELECT 1 FROM public.listings l JOIN public.sellers sel ON sel.id = l.seller_id WHERE l.subcategory_id = sub.id AND l.status = 'published' AND l.quota_paused_at IS NULL AND sel.status = 'active')
                OR EXISTS (SELECT 1 FROM public.services sv JOIN public.sellers sel ON sel.id = sv.seller_id WHERE sv.subcategory_id = sub.id AND sv.status = 'published' AND sv.quota_paused_at IS NULL AND sel.status = 'active')
              )
          )
        ))
      )
    RETURNING o.id
  )
  SELECT count(*) INTO v_ineligible_pub FROM upd;

  -- 3. Skip pending/failed 'unpublished' events for entities that are currently ACTIVE again (e.g. renewed or retired plan restored)
  WITH upd AS (
    UPDATE public.seo_discovery_outbox o
    SET status = 'skipped',
        last_error = 'SKIPPED_SUPERSEDED: Entity is currently active and eligible',
        updated_at = now()
    WHERE o.status IN ('pending', 'failed')
      AND o.event_type = 'unpublished'
      AND (
        (o.entity_type = 'product' AND EXISTS (
          SELECT 1 FROM public.listings l
          WHERE l.id = o.entity_id
            AND l.status = 'published'
            AND l.quota_paused_at IS NULL
            AND public.is_seller_discovery_eligible(l.seller_id, 'max_active_listings')
        ))
        OR (o.entity_type = 'service' AND EXISTS (
          SELECT 1 FROM public.services sv
          WHERE sv.id = o.entity_id
            AND sv.status = 'published'
            AND sv.quota_paused_at IS NULL
            AND public.is_seller_discovery_eligible(sv.seller_id, 'max_active_services')
        ))
        OR (o.entity_type = 'showroom' AND public.is_showroom_discovery_eligible(o.entity_id))
      )
    RETURNING o.id
  )
  SELECT count(*) INTO v_stale_unpub FROM upd;

  RETURN jsonb_build_object(
    'superseded_skipped', v_superseded,
    'ineligible_publish_skipped', v_ineligible_pub,
    'reactivated_unpublish_skipped', v_stale_unpub
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.run_seo_reconciliation_snapshot(p_run_source text DEFAULT 'cron')
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_expired integer := 0;
  v_triage jsonb;
  v_geo jsonb;
  v_row public.seo_reconciliation_runs%ROWTYPE;
BEGIN
  IF NOT (
    current_user = 'postgres' OR
    session_user = 'postgres' OR
    auth.role() = 'service_role' OR
    public.is_admin()
  ) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  v_expired := coalesce(public.expire_due_seller_subscriptions(), 0);
  v_geo := public.refresh_geo_seo_landing_stats();
  v_triage := public.triage_seo_discovery_outbox();

  SELECT count(*)::int INTO v_row.active_products
  FROM public.listings l
  WHERE l.status = 'published'
    AND l.quota_paused_at IS NULL
    AND public.is_seller_discovery_eligible(l.seller_id, 'max_active_listings');

  SELECT count(*)::int INTO v_row.paused_quota_products
  FROM public.listings l
  WHERE l.status = 'published'
    AND l.quota_paused_at IS NOT NULL;

  SELECT count(*)::int INTO v_row.active_services
  FROM public.services sv
  WHERE sv.status = 'published'
    AND sv.quota_paused_at IS NULL
    AND public.is_seller_discovery_eligible(sv.seller_id, 'max_active_services');

  SELECT count(*)::int INTO v_row.paused_quota_services
  FROM public.services sv
  WHERE sv.status = 'published'
    AND sv.quota_paused_at IS NOT NULL;

  SELECT
    count(*) FILTER (WHERE public.is_showroom_discovery_eligible(sf.seller_id))::int,
    count(*) FILTER (WHERE NOT public.is_showroom_discovery_eligible(sf.seller_id))::int
  INTO v_row.eligible_showrooms, v_row.empty_or_ineligible_showrooms
  FROM public.storefronts sf;

  SELECT count(*)::int INTO v_row.indexable_location_pages
  FROM public.geo_seo_landing_stats
  WHERE is_indexable = true;

  SELECT
    count(*) FILTER (WHERE status = 'pending')::int,
    count(*) FILTER (WHERE status = 'submitted')::int,
    count(*) FILTER (WHERE status IN ('failed', 'dead_letter'))::int,
    count(*) FILTER (WHERE status = 'skipped')::int
  INTO v_row.outbox_pending, v_row.outbox_submitted, v_row.outbox_failed, v_row.outbox_skipped
  FROM public.seo_discovery_outbox;

  SELECT count(*)::int INTO v_row.redirect_registry_count
  FROM public.seo_url_redirects;

  INSERT INTO public.seo_reconciliation_runs (
    run_source,
    expired_subscriptions_processed,
    active_products,
    paused_quota_products,
    active_services,
    paused_quota_services,
    eligible_showrooms,
    empty_or_ineligible_showrooms,
    indexable_location_pages,
    outbox_pending,
    outbox_submitted,
    outbox_failed,
    outbox_skipped,
    redirect_registry_count,
    notes
  )
  VALUES (
    coalesce(nullif(btrim(p_run_source), ''), 'cron'),
    v_expired,
    v_row.active_products,
    v_row.paused_quota_products,
    v_row.active_services,
    v_row.paused_quota_services,
    v_row.eligible_showrooms,
    v_row.empty_or_ineligible_showrooms,
    v_row.indexable_location_pages,
    v_row.outbox_pending,
    v_row.outbox_submitted,
    v_row.outbox_failed,
    v_row.outbox_skipped,
    v_row.redirect_registry_count,
    jsonb_build_object('triage', v_triage, 'geo', v_geo)
  )
  RETURNING * INTO v_row;

  RETURN to_jsonb(v_row);
END;
$function$;

GRANT EXECUTE ON FUNCTION public.run_seo_reconciliation_snapshot(text) TO authenticated, service_role;

-- Schedule 6-hourly automated reconciliation snapshot safely (idempotent)
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    IF NOT EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'zitro-seo-reconciliation-snapshot') THEN
      PERFORM cron.schedule(
        'zitro-seo-reconciliation-snapshot',
        '15 */6 * * *',
        'SELECT public.run_seo_reconciliation_snapshot(''pg_cron'');'
      );
    END IF;
  END IF;
END $$;

-- Execute initial backlog triage and snapshot now
SELECT public.run_seo_reconciliation_snapshot('migration_0101');
