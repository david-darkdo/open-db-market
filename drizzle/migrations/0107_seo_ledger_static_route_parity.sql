-- Migration: 0107_seo_ledger_static_route_parity
-- Purpose:
--   1. Align sync_seo_url_discovery_ledger() static routes with src/lib/sitemap.server.ts
--      (/, /services, /support rather than noindex /search).
--   2. Remove non-sitemap /search row from seo_url_discovery_ledger.
--   3. Clear next_attempt_at backoff wait on pre-deploy 429 retry item(s) so the
--      deployed Worker #164+ multi-gateway IndexNow dispatcher drains them immediately.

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

  DELETE FROM public.seo_url_discovery_ledger
  WHERE canonical_url = 'https://zitromarket.com/search';

  v_inv := public.get_sitemap_eligible_inventory_v1();

  WITH eligible_urls AS (
    SELECT
      u.canonical_url,
      u.entity_type,
      u.entity_id,
      u.sitemap_partition,
      u.lastmod_at
    FROM (
      -- Static indexable routes matching src/lib/sitemap.server.ts staticEntries
      SELECT 'https://zitromarket.com/'::text AS canonical_url, 'static'::text AS entity_type, NULL::uuid AS entity_id, 'static.xml'::text AS sitemap_partition, NULL::timestamptz AS lastmod_at
      UNION ALL
      SELECT 'https://zitromarket.com/services', 'static', NULL::uuid, 'static.xml', NULL::timestamptz
      UNION ALL
      SELECT 'https://zitromarket.com/support', 'static', NULL::uuid, 'static.xml', NULL::timestamptz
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

UPDATE public.seo_discovery_outbox
SET status = 'pending',
    attempts = 0,
    next_attempt_at = now(),
    last_error = null,
    updated_at = now()
WHERE status = 'failed'
  AND updated_at < '2026-12-18T12:28:34Z';

SELECT public.run_seo_reconciliation_snapshot('migration_0107');
