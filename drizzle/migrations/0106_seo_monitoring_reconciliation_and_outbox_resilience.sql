-- Migration: 0106_seo_monitoring_reconciliation_and_outbox_resilience
-- Purpose:
--   1. Create permanent per-URL discovery state ledger (public.seo_url_discovery_ledger) tracking
--      eligibility, IndexNow submission state, outbox failures, and Bing/GSC inspection evidence.
--   2. Extend public.seo_reconciliation_runs with structured alerts and per-type ledger_summary.
--   3. Upgrade claim_seo_discovery_queue & report_seo_discovery_batch for HTTP 429 resilience:
--      - Pre-claim duplicate URL collapsing so duplicate events never waste IndexNow rate limits.
--      - Adaptive HTTP 429 backoff honoring Retry-After (15m..12h) and raising transient cap to 12 attempts.
--      - Fast failure (3 attempts) only on permanent 4xx payload/auth rejections (400/401/403/422).
--   4. Add sync_seo_url_discovery_ledger(), get_seo_discovery_monitoring_summary(), and
--      update_ledger_bing_inspections() for durable reconciliation & admin alerting.
--   5. Requeue transient HTTP 429 dead-letter events cleanly with staggered next_attempt_at so
--      the updated Cloudflare Worker drains them cleanly without triggering burst 429 throttling.

-- =====================================================================
-- 1. PERMANENT PER-URL DISCOVERY LEDGER & RECONCILIATION ALERT COLUMNS
-- =====================================================================
CREATE TABLE IF NOT EXISTS public.seo_url_discovery_ledger (
  canonical_url text PRIMARY KEY,
  entity_type text NOT NULL CHECK (
    entity_type IN ('static', 'product', 'service', 'showroom', 'category', 'subcategory', 'location')
  ),
  entity_id uuid,
  sitemap_partition text NOT NULL,
  is_currently_eligible boolean NOT NULL DEFAULT false,
  excluded_reason text,
  last_entity_updated_at timestamptz,
  outbox_status text,
  outbox_last_event_at timestamptz,
  last_indexnow_submitted_at timestamptz,
  last_indexnow_http_status integer,
  last_indexnow_error text,
  bing_crawl_state text,
  bing_last_crawled_at timestamptz,
  bing_discovery_date timestamptz,
  bing_is_page boolean,
  bing_inspected_at timestamptz,
  gsc_verdict text,
  gsc_coverage_state text,
  gsc_last_crawled_at timestamptz,
  gsc_inspected_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS seo_url_discovery_ledger_type_elig_idx
  ON public.seo_url_discovery_ledger (entity_type, is_currently_eligible);

CREATE INDEX IF NOT EXISTS seo_url_discovery_ledger_outbox_status_idx
  ON public.seo_url_discovery_ledger (outbox_status);

CREATE INDEX IF NOT EXISTS seo_url_discovery_ledger_indexnow_idx
  ON public.seo_url_discovery_ledger (last_indexnow_submitted_at);

ALTER TABLE public.seo_url_discovery_ledger ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS seo_url_discovery_ledger_admin_select ON public.seo_url_discovery_ledger;
CREATE POLICY seo_url_discovery_ledger_admin_select
  ON public.seo_url_discovery_ledger
  FOR SELECT
  TO authenticated
  USING (public.is_admin());

REVOKE ALL ON TABLE public.seo_url_discovery_ledger FROM public, anon;
GRANT SELECT ON TABLE public.seo_url_discovery_ledger TO authenticated;
GRANT ALL ON TABLE public.seo_url_discovery_ledger TO service_role;

ALTER TABLE public.seo_reconciliation_runs
  ADD COLUMN IF NOT EXISTS alerts jsonb NOT NULL DEFAULT '[]'::jsonb;

ALTER TABLE public.seo_reconciliation_runs
  ADD COLUMN IF NOT EXISTS ledger_summary jsonb NOT NULL DEFAULT '{}'::jsonb;

-- =====================================================================
-- 2. OUTBOX RESILIENCE: DEDUPING CLAIM + 429-AWARE ADAPTIVE BACKOFF
-- =====================================================================
CREATE OR REPLACE FUNCTION public.claim_seo_discovery_queue(
  p_batch_size integer DEFAULT 200,
  p_lock_seconds integer DEFAULT 300
)
RETURNS TABLE(id uuid, canonical_url text, entity_type text, entity_id uuid, event_type text, attempts integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_candidate_id uuid;
  v_entity_type text;
  v_entity_id uuid;
  v_event_type text;
  v_canonical_url text;
  v_is_eligible boolean;
  v_skip_reason text;
BEGIN
  IF NOT (
    current_user = 'postgres' OR
    session_user = 'postgres' OR
    auth.role() = 'service_role' OR
    public.is_admin()
  ) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  -- Collapse older duplicate due events sharing the same canonical_url before claiming
  WITH ranked AS (
    SELECT
      o.id,
      row_number() OVER (PARTITION BY o.canonical_url ORDER BY o.created_at DESC, o.id DESC) AS rn
    FROM public.seo_discovery_outbox o
    WHERE (
      (o.status IN ('pending', 'failed') AND o.next_attempt_at <= now())
      OR
      (o.status = 'processing' AND o.next_attempt_at <= now())
    )
      AND o.attempts < 12
  )
  UPDATE public.seo_discovery_outbox u
  SET status = 'skipped',
      last_error = 'SKIPPED_SUPERSEDED: Superseded by newer queued event for same URL',
      updated_at = now()
  FROM ranked r
  WHERE u.id = r.id
    AND r.rn > 1;

  -- Re-check live entity eligibility for due publish/update candidates
  FOR v_candidate_id, v_canonical_url, v_entity_type, v_entity_id, v_event_type IN
    SELECT o.id, o.canonical_url, o.entity_type, o.entity_id, o.event_type
    FROM public.seo_discovery_outbox o
    WHERE (
      (o.status IN ('pending', 'failed') AND o.next_attempt_at <= now())
      OR
      (o.status = 'processing' AND o.next_attempt_at <= now())
    )
      AND o.attempts < 12
    ORDER BY o.next_attempt_at ASC, o.created_at ASC
    LIMIT least(greatest(coalesce(p_batch_size, 200), 1), 1000)
    FOR UPDATE SKIP LOCKED
  LOOP
    v_is_eligible := true;
    v_skip_reason := null;

    IF v_event_type IN ('published', 'updated', 'visibility_changed') THEN
      IF v_entity_type = 'product' AND v_entity_id IS NOT NULL THEN
        SELECT (
          l.status = 'published' AND
          l.quota_paused_at IS NULL AND
          l.slug IS NOT NULL AND
          public.is_seller_discovery_eligible(l.seller_id, 'max_active_listings')
        )
        INTO v_is_eligible
        FROM public.listings l
        WHERE l.id = v_entity_id;

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Product is not active/published or seller quota exceeded';
        END IF;

      ELSIF v_entity_type = 'service' AND v_entity_id IS NOT NULL THEN
        SELECT (
          s.status = 'published' AND
          s.quota_paused_at IS NULL AND
          s.slug IS NOT NULL AND
          public.is_seller_discovery_eligible(s.seller_id, 'max_active_services')
        )
        INTO v_is_eligible
        FROM public.services s
        WHERE s.id = v_entity_id;

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Service is not active/published or seller quota exceeded';
        END IF;

      ELSIF v_entity_type = 'showroom' AND v_entity_id IS NOT NULL THEN
        v_is_eligible := public.is_showroom_discovery_eligible(v_entity_id);
        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Showroom no longer satisfies active inventory or seller entitlement criteria';
        END IF;

      ELSIF v_entity_type = 'category' AND v_entity_id IS NOT NULL THEN
        SELECT (
          c.is_active AND (
            EXISTS (
              SELECT 1 FROM public.listings l
              WHERE l.category_id = c.id AND l.status = 'published' AND l.quota_paused_at IS NULL
                AND public.is_seller_discovery_eligible(l.seller_id, 'max_active_listings')
            )
            OR EXISTS (
              SELECT 1 FROM public.services sv
              WHERE sv.category_id = c.id AND sv.status = 'published' AND sv.quota_paused_at IS NULL
                AND public.is_seller_discovery_eligible(sv.seller_id, 'max_active_services')
            )
          )
        ) INTO v_is_eligible
        FROM public.categories c
        WHERE c.id = v_entity_id;

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Category is inactive or has zero active eligible inventory';
        END IF;

      ELSIF v_entity_type = 'subcategory' AND v_entity_id IS NOT NULL THEN
        SELECT (
          sub.is_active AND c.is_active AND (
            EXISTS (
              SELECT 1 FROM public.listings l
              WHERE l.subcategory_id = sub.id AND l.status = 'published' AND l.quota_paused_at IS NULL
                AND public.is_seller_discovery_eligible(l.seller_id, 'max_active_listings')
            )
            OR EXISTS (
              SELECT 1 FROM public.services sv
              WHERE sv.subcategory_id = sub.id AND sv.status = 'published' AND sv.quota_paused_at IS NULL
                AND public.is_seller_discovery_eligible(sv.seller_id, 'max_active_services')
            )
          )
        ) INTO v_is_eligible
        FROM public.subcategories sub
        JOIN public.categories c ON c.id = sub.category_id
        WHERE sub.id = v_entity_id;

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Subcategory is inactive or has zero active eligible inventory';
        END IF;
      END IF;
    END IF;

    IF NOT coalesce(v_is_eligible, true) THEN
      UPDATE public.seo_discovery_outbox
      SET status = 'skipped',
          last_error = v_skip_reason,
          updated_at = now()
      WHERE id = v_candidate_id;
    END IF;
  END LOOP;

  RETURN QUERY
  WITH claimed AS (
    SELECT o.id
    FROM public.seo_discovery_outbox o
    WHERE (
      (o.status IN ('pending', 'failed') AND o.next_attempt_at <= now())
      OR
      (o.status = 'processing' AND o.next_attempt_at <= now())
    )
      AND o.attempts < 12
    ORDER BY o.next_attempt_at ASC, o.created_at ASC
    LIMIT least(greatest(coalesce(p_batch_size, 200), 1), 1000)
    FOR UPDATE SKIP LOCKED
  )
  UPDATE public.seo_discovery_outbox u
  SET status = 'processing',
      next_attempt_at = now() + (least(greatest(coalesce(p_lock_seconds, 300), 60), 3600) || ' seconds')::interval,
      updated_at = now()
  FROM claimed
  WHERE u.id = claimed.id
  RETURNING u.id, u.canonical_url, u.entity_type, u.entity_id, u.event_type, u.attempts;
END;
$function$;

REVOKE ALL ON FUNCTION public.claim_seo_discovery_queue(integer, integer) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.claim_seo_discovery_queue(integer, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.report_seo_discovery_batch(
  p_results jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_item jsonb;
  v_id uuid;
  v_accepted boolean;
  v_status_code int;
  v_error text;
  v_retry_after int;
  v_curr_attempts int;
  v_next_attempts int;
  v_backoff_sec int;
  v_max_attempts int;
  v_new_status text;
  v_row public.seo_discovery_outbox%ROWTYPE;
BEGIN
  IF NOT (
    current_user = 'postgres' OR
    session_user = 'postgres' OR
    auth.role() = 'service_role' OR
    public.is_admin()
  ) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(coalesce(p_results, '[]'::jsonb))
  LOOP
    v_id := (v_item->>'id')::uuid;
    v_accepted := coalesce((v_item->>'accepted')::boolean, false);
    v_status_code := NULLIF(v_item->>'http_status', '')::int;
    v_error := v_item->>'error';
    v_retry_after := NULLIF(v_item->>'retry_after_seconds', '')::int;

    SELECT * INTO v_row FROM public.seo_discovery_outbox WHERE id = v_id;
    CONTINUE WHEN NOT FOUND;

    v_curr_attempts := coalesce(v_row.attempts, 0);
    v_next_attempts := v_curr_attempts + 1;

    IF v_accepted THEN
      UPDATE public.seo_discovery_outbox
      SET status = 'submitted',
          attempts = v_next_attempts,
          submitted_at = now(),
          last_error = null,
          updated_at = now()
      WHERE id = v_id
        AND status = 'processing';

      -- Reflect immediate IndexNow submission inside the durable URL ledger if row already exists
      UPDATE public.seo_url_discovery_ledger
      SET outbox_status = 'submitted',
          last_indexnow_submitted_at = now(),
          last_indexnow_http_status = v_status_code,
          last_indexnow_error = null,
          updated_at = now()
      WHERE canonical_url = v_row.canonical_url;
    ELSE
      -- Permanent 4xx rejections (400, 401, 403, 422) move to dead_letter after 3 attempts;
      -- HTTP 429 rate limits and 5xx/network transients retry up to 12 attempts (~24h window).
      v_max_attempts := CASE
        WHEN v_status_code IN (400, 401, 403, 422) THEN 3
        ELSE 12
      END;

      IF v_status_code = 429 THEN
        v_backoff_sec := greatest(
          coalesce(v_retry_after, 0),
          least(43200, (900 * power(2, least(greatest(v_next_attempts - 1, 0), 5)))::int)
        );
      ELSE
        v_backoff_sec := greatest(
          coalesce(v_retry_after, 0),
          least(21600, (60 * power(2, least(greatest(v_next_attempts - 1, 0), 8)))::int)
        );
      END IF;

      v_new_status := CASE WHEN v_next_attempts >= v_max_attempts THEN 'dead_letter' ELSE 'failed' END;

      UPDATE public.seo_discovery_outbox
      SET status = v_new_status,
          attempts = v_next_attempts,
          last_error = coalesce(v_error, 'HTTP ' || coalesce(v_status_code::text, 'unknown')),
          next_attempt_at = now() + (v_backoff_sec || ' seconds')::interval,
          updated_at = now()
      WHERE id = v_id
        AND status = 'processing';

      UPDATE public.seo_url_discovery_ledger
      SET outbox_status = v_new_status,
          last_indexnow_http_status = v_status_code,
          last_indexnow_error = coalesce(v_error, 'HTTP ' || coalesce(v_status_code::text, 'unknown')),
          updated_at = now()
      WHERE canonical_url = v_row.canonical_url;
    END IF;
  END LOOP;
END;
$function$;

REVOKE ALL ON FUNCTION public.report_seo_discovery_batch(jsonb) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.report_seo_discovery_batch(jsonb) TO authenticated, service_role;

-- =====================================================================
-- 3. LEDGER SYNCHRONIZATION & BING INSPECTION PERSISTENCE RPCS
-- =====================================================================
CREATE OR REPLACE FUNCTION public.sync_seo_url_discovery_ledger()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_inv jsonb;
  v_eligible_upserted integer := 0;
  v_marked_ineligible integer := 0;
BEGIN
  IF NOT (
    current_user = 'postgres' OR
    session_user = 'postgres' OR
    auth.role() = 'service_role' OR
    public.is_admin()
  ) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  v_inv := public.get_sitemap_eligible_inventory_v1();

  WITH eligible_urls AS (
    SELECT
      u.canonical_url,
      u.entity_type,
      u.entity_id,
      u.sitemap_partition,
      u.lastmod_at
    FROM (
      -- Static indexable routes
      SELECT 'https://zitromarket.com/'::text AS canonical_url, 'static'::text AS entity_type, NULL::uuid AS entity_id, 'static.xml'::text AS sitemap_partition, NULL::timestamptz AS lastmod_at
      UNION ALL
      SELECT 'https://zitromarket.com/search', 'static', NULL::uuid, 'static.xml', NULL::timestamptz
      UNION ALL
      SELECT 'https://zitromarket.com/services', 'static', NULL::uuid, 'static.xml', NULL::timestamptz
      UNION ALL
      -- Eligible products
      SELECT
        'https://zitromarket.com/p/' || (p->>'slug'),
        'product',
        (SELECT l.id FROM public.listings l WHERE lower(l.slug) = lower(p->>'slug') LIMIT 1),
        'products-1.xml',
        NULLIF(p->>'lastmod_at', '')::timestamptz
      FROM jsonb_array_elements(coalesce(v_inv->'products', '[]'::jsonb)) p
      UNION ALL
      -- Eligible services
      SELECT
        'https://zitromarket.com/service/' || (sv->>'slug'),
        'service',
        (SELECT s.id FROM public.services s WHERE lower(s.slug) = lower(sv->>'slug') LIMIT 1),
        'services-1.xml',
        NULLIF(sv->>'lastmod_at', '')::timestamptz
      FROM jsonb_array_elements(coalesce(v_inv->'services', '[]'::jsonb)) sv
      UNION ALL
      -- Eligible showrooms
      SELECT
        'https://zitromarket.com/s/' || (sh->>'slug'),
        'showroom',
        (SELECT sf.seller_id FROM public.storefronts sf WHERE lower(sf.slug) = lower(sh->>'slug') LIMIT 1),
        'showrooms-1.xml',
        NULLIF(sh->>'lastmod_at', '')::timestamptz
      FROM jsonb_array_elements(coalesce(v_inv->'showrooms', '[]'::jsonb)) sh
      UNION ALL
      -- Eligible categories
      SELECT
        'https://zitromarket.com/c/' || (c->>'slug'),
        'category',
        (SELECT cat.id FROM public.categories cat WHERE lower(cat.slug) = lower(c->>'slug') LIMIT 1),
        'categories.xml',
        NULLIF(c->>'lastmod_at', '')::timestamptz
      FROM jsonb_array_elements(coalesce(v_inv->'categories', '[]'::jsonb)) c
      UNION ALL
      -- Eligible subcategories
      SELECT
        'https://zitromarket.com/c/' || (sub->>'category_slug') || '/' || (sub->>'slug'),
        'subcategory',
        (
          SELECT sb.id
          FROM public.subcategories sb
          JOIN public.categories cat ON cat.id = sb.category_id
          WHERE lower(sb.slug) = lower(sub->>'slug') AND lower(cat.slug) = lower(sub->>'category_slug')
          LIMIT 1
        ),
        'categories.xml',
        NULLIF(sub->>'lastmod_at', '')::timestamptz
      FROM jsonb_array_elements(coalesce(v_inv->'subcategories', '[]'::jsonb)) sub
      UNION ALL
      -- Eligible locations
      SELECT
        'https://zitromarket.com' || (loc->>'canonical_path'),
        'location',
        NULL::uuid,
        'locations-1.xml',
        NULLIF(loc->>'lastmod_at', '')::timestamptz
      FROM jsonb_array_elements(coalesce(v_inv->'locations', '[]'::jsonb)) loc
    ) u
  ),
  latest_outbox AS (
    SELECT DISTINCT ON (canonical_url)
      canonical_url,
      status AS outbox_status,
      updated_at AS outbox_last_event_at,
      last_error AS last_outbox_error
    FROM public.seo_discovery_outbox
    ORDER BY canonical_url, updated_at DESC, created_at DESC, id DESC
  ),
  latest_submitted AS (
    SELECT
      canonical_url,
      max(coalesce(submitted_at, updated_at)) AS last_indexnow_submitted_at
    FROM public.seo_discovery_outbox
    WHERE status = 'submitted'
    GROUP BY canonical_url
  ),
  demoted AS (
    UPDATE public.seo_url_discovery_ledger l
    SET is_currently_eligible = false,
        excluded_reason = coalesce(l.excluded_reason, 'no_longer_sitemap_eligible'),
        outbox_status = lo.outbox_status,
        outbox_last_event_at = lo.outbox_last_event_at,
        updated_at = now()
    FROM (
      SELECT l2.canonical_url
      FROM public.seo_url_discovery_ledger l2
      WHERE NOT EXISTS (SELECT 1 FROM eligible_urls eu WHERE eu.canonical_url = l2.canonical_url)
        AND l2.is_currently_eligible = true
    ) stale
    LEFT JOIN latest_outbox lo ON lo.canonical_url = stale.canonical_url
    WHERE l.canonical_url = stale.canonical_url
    RETURNING l.canonical_url
  ),
  upserted AS (
    INSERT INTO public.seo_url_discovery_ledger (
      canonical_url,
      entity_type,
      entity_id,
      sitemap_partition,
      is_currently_eligible,
      excluded_reason,
      last_entity_updated_at,
      outbox_status,
      outbox_last_event_at,
      last_indexnow_submitted_at,
      last_indexnow_http_status,
      last_indexnow_error,
      updated_at
    )
    SELECT
      eu.canonical_url,
      eu.entity_type,
      eu.entity_id,
      eu.sitemap_partition,
      true,
      NULL,
      eu.lastmod_at,
      lo.outbox_status,
      lo.outbox_last_event_at,
      ls.last_indexnow_submitted_at,
      CASE WHEN lo.outbox_status = 'submitted' THEN 200 ELSE NULL END,
      CASE WHEN lo.outbox_status IN ('failed', 'dead_letter') THEN lo.last_outbox_error ELSE NULL END,
      now()
    FROM eligible_urls eu
    LEFT JOIN latest_outbox lo ON lo.canonical_url = eu.canonical_url
    LEFT JOIN latest_submitted ls ON ls.canonical_url = eu.canonical_url
    ON CONFLICT (canonical_url) DO UPDATE SET
      entity_type = EXCLUDED.entity_type,
      entity_id = coalesce(EXCLUDED.entity_id, public.seo_url_discovery_ledger.entity_id),
      sitemap_partition = EXCLUDED.sitemap_partition,
      is_currently_eligible = true,
      excluded_reason = NULL,
      last_entity_updated_at = coalesce(EXCLUDED.last_entity_updated_at, public.seo_url_discovery_ledger.last_entity_updated_at),
      outbox_status = coalesce(EXCLUDED.outbox_status, public.seo_url_discovery_ledger.outbox_status),
      outbox_last_event_at = coalesce(EXCLUDED.outbox_last_event_at, public.seo_url_discovery_ledger.outbox_last_event_at),
      last_indexnow_submitted_at = greatest(
        coalesce(public.seo_url_discovery_ledger.last_indexnow_submitted_at, '-infinity'::timestamptz),
        coalesce(EXCLUDED.last_indexnow_submitted_at, '-infinity'::timestamptz)
      ),
      last_indexnow_http_status = CASE
        WHEN EXCLUDED.outbox_status = 'submitted' THEN coalesce(EXCLUDED.last_indexnow_http_status, public.seo_url_discovery_ledger.last_indexnow_http_status, 200)
        WHEN EXCLUDED.outbox_status IN ('failed', 'dead_letter') THEN public.seo_url_discovery_ledger.last_indexnow_http_status
        ELSE public.seo_url_discovery_ledger.last_indexnow_http_status
      END,
      last_indexnow_error = CASE
        WHEN EXCLUDED.outbox_status IN ('failed', 'dead_letter') THEN EXCLUDED.last_indexnow_error
        WHEN EXCLUDED.outbox_status = 'submitted' THEN NULL
        ELSE public.seo_url_discovery_ledger.last_indexnow_error
      END,
      updated_at = now()
    RETURNING canonical_url
  )
  SELECT
    (SELECT count(*)::int FROM upserted),
    (SELECT count(*)::int FROM demoted)
  INTO v_eligible_upserted, v_marked_ineligible;

  -- Clean sentinel '-infinity' timestamps back to NULL where never submitted
  UPDATE public.seo_url_discovery_ledger
  SET last_indexnow_submitted_at = NULL
  WHERE last_indexnow_submitted_at = '-infinity'::timestamptz;

  RETURN jsonb_build_object(
    'eligible_upserted', v_eligible_upserted,
    'marked_ineligible', v_marked_ineligible,
    'synced_at', now()
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.sync_seo_url_discovery_ledger() FROM public, anon;
GRANT EXECUTE ON FUNCTION public.sync_seo_url_discovery_ledger() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.update_ledger_bing_inspections(p_items jsonb)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_item jsonb;
  v_url text;
  v_updated integer := 0;
BEGIN
  IF NOT (
    current_user = 'postgres' OR
    session_user = 'postgres' OR
    auth.role() = 'service_role' OR
    public.is_admin()
  ) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(coalesce(p_items, '[]'::jsonb))
  LOOP
    v_url := rtrim(coalesce(v_item->>'canonical_url', ''), '/');
    IF v_url = 'https://zitromarket.com' THEN
      v_url := 'https://zitromarket.com/';
    END IF;

    UPDATE public.seo_url_discovery_ledger
    SET bing_crawl_state = NULLIF(v_item->>'crawl_state', ''),
        bing_last_crawled_at = CASE
          WHEN coalesce(v_item->>'last_crawled_date', '') LIKE '0001-%' THEN NULL
          ELSE NULLIF(v_item->>'last_crawled_date', '')::timestamptz
        END,
        bing_discovery_date = CASE
          WHEN coalesce(v_item->>'discovery_date', '') LIKE '0001-%' THEN NULL
          ELSE NULLIF(v_item->>'discovery_date', '')::timestamptz
        END,
        bing_is_page = CASE
          WHEN v_item ? 'is_page' THEN (v_item->>'is_page')::boolean
          ELSE bing_is_page
        END,
        bing_inspected_at = now(),
        updated_at = now()
    WHERE canonical_url = v_url;

    IF FOUND THEN
      v_updated := v_updated + 1;
    END IF;
  END LOOP;

  RETURN v_updated;
END;
$function$;

REVOKE ALL ON FUNCTION public.update_ledger_bing_inspections(jsonb) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.update_ledger_bing_inspections(jsonb) TO authenticated, service_role;

-- =====================================================================
-- 4. UPGRADED RECONCILIATION SNAPSHOT + STRUCTURED HEALTH ALERTS
-- =====================================================================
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
  v_ledger jsonb;
  v_row public.seo_reconciliation_runs%ROWTYPE;
  v_alerts jsonb := '[]'::jsonb;
  v_ledger_summary jsonb := '{}'::jsonb;
  v_dead_letter_cnt integer := 0;
  v_failed_cnt integer := 0;
  v_stale_pending_cnt integer := 0;
  v_never_submitted_eligible integer := 0;
  v_last_dispatch_at timestamptz;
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
  v_ledger := public.sync_seo_url_discovery_ledger();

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
    count(*) FILTER (WHERE status = 'skipped')::int,
    count(*) FILTER (WHERE status = 'dead_letter')::int,
    count(*) FILTER (WHERE status = 'failed')::int,
    count(*) FILTER (WHERE status = 'pending' AND created_at < now() - interval '30 minutes')::int
  INTO v_row.outbox_pending, v_row.outbox_submitted, v_row.outbox_failed, v_row.outbox_skipped,
       v_dead_letter_cnt, v_failed_cnt, v_stale_pending_cnt
  FROM public.seo_discovery_outbox;

  SELECT count(*)::int INTO v_row.redirect_registry_count
  FROM public.seo_url_redirects;

  SELECT max(completed_at) INTO v_last_dispatch_at
  FROM public.seo_discovery_run_log;

  SELECT count(*)::int INTO v_never_submitted_eligible
  FROM public.seo_url_discovery_ledger
  WHERE is_currently_eligible = true
    AND entity_type IN ('product', 'service', 'showroom')
    AND last_indexnow_submitted_at IS NULL
    AND coalesce(outbox_status, '') <> 'pending';

  SELECT jsonb_build_object(
    'total_eligible', count(*) FILTER (WHERE is_currently_eligible),
    'total_ineligible_historical', count(*) FILTER (WHERE NOT is_currently_eligible),
    'never_submitted_indexnow', count(*) FILTER (WHERE is_currently_eligible AND last_indexnow_submitted_at IS NULL),
    'submitted_indexnow', count(*) FILTER (WHERE is_currently_eligible AND last_indexnow_submitted_at IS NOT NULL),
    'bing_inspected', count(*) FILTER (WHERE is_currently_eligible AND bing_inspected_at IS NOT NULL),
    'bing_crawled', count(*) FILTER (WHERE is_currently_eligible AND bing_last_crawled_at IS NOT NULL),
    'by_type', coalesce((
      SELECT jsonb_object_agg(t.entity_type, jsonb_build_object(
        'eligible', t.elig,
        'submitted_indexnow', t.sub_cnt,
        'never_submitted', t.never_cnt,
        'outbox_error', t.err_cnt,
        'bing_crawled', t.bing_cnt
      ))
      FROM (
        SELECT
          entity_type,
          count(*) FILTER (WHERE is_currently_eligible)::int AS elig,
          count(*) FILTER (WHERE is_currently_eligible AND last_indexnow_submitted_at IS NOT NULL)::int AS sub_cnt,
          count(*) FILTER (WHERE is_currently_eligible AND last_indexnow_submitted_at IS NULL)::int AS never_cnt,
          count(*) FILTER (WHERE outbox_status IN ('failed', 'dead_letter'))::int AS err_cnt,
          count(*) FILTER (WHERE is_currently_eligible AND bing_last_crawled_at IS NOT NULL)::int AS bing_cnt
        FROM public.seo_url_discovery_ledger
        GROUP BY entity_type
      ) t
    ), '{}'::jsonb)
  )
  INTO v_ledger_summary
  FROM public.seo_url_discovery_ledger;

  IF v_dead_letter_cnt > 0 THEN
    v_alerts := v_alerts || jsonb_build_array(jsonb_build_object(
      'code', 'OUTBOX_DEAD_LETTER',
      'severity', 'critical',
      'count', v_dead_letter_cnt,
      'message', format('%s outbox URLs reached dead_letter and were NOT delivered to IndexNow.', v_dead_letter_cnt)
    ));
  END IF;

  IF v_failed_cnt > 0 THEN
    v_alerts := v_alerts || jsonb_build_array(jsonb_build_object(
      'code', 'OUTBOX_RETRYING',
      'severity', 'warning',
      'count', v_failed_cnt,
      'message', format('%s outbox URLs hit transient IndexNow errors and are scheduled for backoff retry.', v_failed_cnt)
    ));
  END IF;

  IF v_stale_pending_cnt > 0 THEN
    v_alerts := v_alerts || jsonb_build_array(jsonb_build_object(
      'code', 'OUTBOX_STALE_PENDING',
      'severity', 'warning',
      'count', v_stale_pending_cnt,
      'message', format('%s pending outbox URLs are older than 30 minutes without dispatch.', v_stale_pending_cnt)
    ));
  END IF;

  IF v_last_dispatch_at IS NOT NULL AND v_last_dispatch_at < now() - interval '30 minutes' THEN
    v_alerts := v_alerts || jsonb_build_array(jsonb_build_object(
      'code', 'DISCOVERY_CRON_STALE',
      'severity', 'warning',
      'last_dispatch_at', v_last_dispatch_at,
      'message', 'Scheduled Cloudflare SEO cron dispatcher has not logged a run in over 30 minutes.'
    ));
  END IF;

  IF v_never_submitted_eligible > 0 THEN
    v_alerts := v_alerts || jsonb_build_array(jsonb_build_object(
      'code', 'URLS_NEVER_SUBMITTED_INDEXNOW',
      'severity', 'info',
      'count', v_never_submitted_eligible,
      'message', format('%s eligible core URLs (products/services/showrooms) have no recorded IndexNow submission yet (covered via XML sitemaps).', v_never_submitted_eligible)
    ));
  END IF;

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
    notes,
    alerts,
    ledger_summary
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
    jsonb_build_object('triage', v_triage, 'geo', v_geo, 'ledger', v_ledger),
    v_alerts,
    v_ledger_summary
  )
  RETURNING * INTO v_row;

  RETURN to_jsonb(v_row);
END;
$function$;

REVOKE ALL ON FUNCTION public.run_seo_reconciliation_snapshot(text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.run_seo_reconciliation_snapshot(text) TO authenticated, service_role;

-- =====================================================================
-- 5. ADMIN DISCOVERY MONITORING SUMMARY RPC (§7 ANSWER ENGINE)
-- =====================================================================
CREATE OR REPLACE FUNCTION public.get_seo_discovery_monitoring_summary()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_latest_run jsonb;
  v_latest_dispatch jsonb;
  v_outbox jsonb;
  v_ledger jsonb;
  v_alerts jsonb;
  v_error_urls jsonb;
  v_never_submitted_samples jsonb;
BEGIN
  IF NOT (
    current_user = 'postgres' OR
    session_user = 'postgres' OR
    auth.role() = 'service_role' OR
    public.is_admin()
  ) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  SELECT to_jsonb(r) INTO v_latest_run
  FROM public.seo_reconciliation_runs r
  ORDER BY r.created_at DESC
  LIMIT 1;

  SELECT to_jsonb(d) INTO v_latest_dispatch
  FROM public.seo_discovery_run_log d
  ORDER BY d.completed_at DESC
  LIMIT 1;

  SELECT jsonb_build_object(
    'pending', count(*) FILTER (WHERE status = 'pending')::int,
    'processing', count(*) FILTER (WHERE status = 'processing')::int,
    'submitted', count(*) FILTER (WHERE status = 'submitted')::int,
    'failed', count(*) FILTER (WHERE status = 'failed')::int,
    'dead_letter', count(*) FILTER (WHERE status = 'dead_letter')::int,
    'skipped', count(*) FILTER (WHERE status = 'skipped')::int,
    'total', count(*)::int
  )
  INTO v_outbox
  FROM public.seo_discovery_outbox;

  SELECT jsonb_build_object(
    'total_eligible', count(*) FILTER (WHERE is_currently_eligible)::int,
    'total_excluded_or_historical', count(*) FILTER (WHERE NOT is_currently_eligible)::int,
    'never_submitted_indexnow', count(*) FILTER (WHERE is_currently_eligible AND last_indexnow_submitted_at IS NULL)::int,
    'submitted_indexnow', count(*) FILTER (WHERE is_currently_eligible AND last_indexnow_submitted_at IS NOT NULL)::int,
    'bing_inspected', count(*) FILTER (WHERE is_currently_eligible AND bing_inspected_at IS NOT NULL)::int,
    'bing_crawled', count(*) FILTER (WHERE is_currently_eligible AND bing_last_crawled_at IS NOT NULL)::int,
    'by_type', coalesce((
      SELECT jsonb_object_agg(t.entity_type, jsonb_build_object(
        'eligible', t.elig,
        'submitted_indexnow', t.sub_cnt,
        'never_submitted', t.never_cnt,
        'outbox_error', t.err_cnt,
        'bing_crawled', t.bing_cnt
      ))
      FROM (
        SELECT
          entity_type,
          count(*) FILTER (WHERE is_currently_eligible)::int AS elig,
          count(*) FILTER (WHERE is_currently_eligible AND last_indexnow_submitted_at IS NOT NULL)::int AS sub_cnt,
          count(*) FILTER (WHERE is_currently_eligible AND last_indexnow_submitted_at IS NULL)::int AS never_cnt,
          count(*) FILTER (WHERE outbox_status IN ('failed', 'dead_letter'))::int AS err_cnt,
          count(*) FILTER (WHERE is_currently_eligible AND bing_last_crawled_at IS NOT NULL)::int AS bing_cnt
        FROM public.seo_url_discovery_ledger
        GROUP BY entity_type
      ) t
    ), '{}'::jsonb)
  )
  INTO v_ledger
  FROM public.seo_url_discovery_ledger;

  v_alerts := coalesce(v_latest_run->'alerts', '[]'::jsonb);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', o.id,
    'canonical_url', o.canonical_url,
    'entity_type', o.entity_type,
    'status', o.status,
    'attempts', o.attempts,
    'last_error', o.last_error,
    'updated_at', o.updated_at
  )), '[]'::jsonb)
  INTO v_error_urls
  FROM (
    SELECT id, canonical_url, entity_type, status, attempts, last_error, updated_at
    FROM public.seo_discovery_outbox
    WHERE status IN ('failed', 'dead_letter')
    ORDER BY updated_at DESC
    LIMIT 25
  ) o;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'canonical_url', l.canonical_url,
    'entity_type', l.entity_type,
    'sitemap_partition', l.sitemap_partition,
    'last_entity_updated_at', l.last_entity_updated_at
  )), '[]'::jsonb)
  INTO v_never_submitted_samples
  FROM (
    SELECT canonical_url, entity_type, sitemap_partition, last_entity_updated_at
    FROM public.seo_url_discovery_ledger
    WHERE is_currently_eligible = true
      AND entity_type IN ('product', 'service', 'showroom')
      AND last_indexnow_submitted_at IS NULL
    ORDER BY last_entity_updated_at DESC NULLS LAST, canonical_url ASC
    LIMIT 25
  ) l;

  RETURN jsonb_build_object(
    'latest_reconciliation_run', v_latest_run,
    'latest_dispatch_run', v_latest_dispatch,
    'outbox', v_outbox,
    'ledger', v_ledger,
    'alerts', v_alerts,
    'error_urls', v_error_urls,
    'never_submitted_samples', v_never_submitted_samples
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_seo_discovery_monitoring_summary() FROM public, anon;
GRANT EXECUTE ON FUNCTION public.get_seo_discovery_monitoring_summary() TO authenticated, service_role;

-- =====================================================================
-- 6. SAFE RECOVERY OF TRANSIENT HTTP 429 DEAD-LETTER EVENTS + SYNC
-- =====================================================================
UPDATE public.seo_discovery_outbox
SET status = 'pending',
    attempts = 0,
    next_attempt_at = now() + interval '5 minutes',
    last_error = 'REQUEUED_0106: Transient HTTP 429 rate-limit recovery pending upgraded worker',
    updated_at = now()
WHERE status = 'dead_letter'
  AND coalesce(last_error, '') ILIKE '%429%';

SELECT public.run_seo_reconciliation_snapshot('migration_0106');
