-- 0134: Unify subcategory-in-location SEO eligibility by active product threshold (>= 3 active products, 1+ seller),
--       fix ambiguous "id" in claim_seo_discovery_queue, support 'location'/'static' IndexNow outbox queueing,
--       automate IndexNow queue population on geo landing refresh, and re-enable reconciliation cron.

-- 1. Unify geo_seo_eligibility_config: min_distinct_sellers_location_subcategory = 1 (keeping min_listings = 3)
UPDATE public.app_settings
SET value = jsonb_set(
      coalesce(value, '{}'::jsonb),
      '{min_distinct_sellers_location_subcategory}',
      '1'::jsonb,
      true
    ),
    updated_at = now()
WHERE key = 'geo_seo_eligibility_config';

-- 2. Allow 'location' and 'static' entity types in seo_discovery_outbox so IndexNow can index all sitemap partitions
ALTER TABLE public.seo_discovery_outbox
  DROP CONSTRAINT IF EXISTS seo_discovery_outbox_entity_type_check;

ALTER TABLE public.seo_discovery_outbox
  ADD CONSTRAINT seo_discovery_outbox_entity_type_check
  CHECK (
    entity_type = ANY (
      ARRAY[
        'static'::text,
        'product'::text,
        'service'::text,
        'showroom'::text,
        'category'::text,
        'subcategory'::text,
        'location'::text
      ]
    )
  );

-- 3. Align refresh_geo_seo_landing_stats() fallback default for min_distinct_sellers_location_subcategory to 1
CREATE OR REPLACE FUNCTION public.refresh_geo_seo_landing_stats()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg jsonb;
  v_min_listings int := 3;
  v_min_sellers int := 1;
  v_min_sellers_loc_sub int := 1;
  v_inc_country_cat boolean := true;
  v_inc_loc_cat boolean := true;
  v_inc_loc_sub boolean := true;
  v_upserted int := 0;
  v_deactivated int := 0;
  v_indexable_total int := 0;
BEGIN
  SELECT value INTO v_cfg
  FROM public.app_settings
  WHERE key = 'geo_seo_eligibility_config';

  IF v_cfg IS NOT NULL THEN
    v_min_listings := GREATEST(1, COALESCE((v_cfg->>'min_listings')::int, 3));
    v_min_sellers := GREATEST(1, COALESCE((v_cfg->>'min_distinct_sellers')::int, 1));
    v_min_sellers_loc_sub := GREATEST(v_min_sellers, COALESCE((v_cfg->>'min_distinct_sellers_location_subcategory')::int, 1));
    v_inc_country_cat := COALESCE((v_cfg->>'include_country_category')::boolean, true);
    v_inc_loc_cat := COALESCE((v_cfg->>'include_location_category')::boolean, true);
    v_inc_loc_sub := COALESCE((v_cfg->>'include_location_subcategory')::boolean, true);
  END IF;

  DROP TABLE IF EXISTS pg_temp._fresh_landing_stats;
  CREATE TEMP TABLE _fresh_landing_stats ON COMMIT DROP AS
  WITH eligible_sellers AS (
    SELECT s.id AS seller_id
    FROM public.sellers s
    WHERE s.status = 'active'
      AND public.is_seller_discovery_eligible(s.id, 'max_active_listings')
  ),
  base_listings AS (
    SELECT
      l.id AS listing_id,
      l.seller_id,
      l.amount,
      l.currency_code,
      COALESCE(l.updated_at, l.published_at, l.created_at) AS updated_at,
      cat.id AS category_id,
      cat.slug AS category_slug,
      cat.name AS category_name,
      sub.id AS subcategory_id,
      sub.slug AS subcategory_slug,
      sub.name AS subcategory_name,
      co.code AS country_code,
      co.slug AS country_slug,
      co.name AS country_name,
      co.is_discovery_enabled,
      c.id AS city_id,
      c.slug AS city_slug,
      c.name AS city_name,
      mc.id AS metro_city_id,
      mc.slug AS metro_city_slug,
      mc.name AS metro_city_name,
      r.id AS region_id,
      r.slug AS region_slug,
      r.name AS region_name
    FROM public.listings l
    JOIN eligible_sellers es ON es.seller_id = l.seller_id
    JOIN public.categories cat ON cat.id = l.category_id AND cat.is_active = true
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id AND sub.is_active = true
    LEFT JOIN public.cities c ON c.id = l.location_city_id AND c.is_active = true
    LEFT JOIN public.cities mc ON mc.id = c.metro_city_id AND mc.is_active = true
    LEFT JOIN public.regions r ON r.id = COALESCE(c.region_id, l.location_region_id) AND r.is_active = true
    JOIN public.countries co ON co.code = COALESCE(r.country_code, l.location_country) AND co.is_active = true
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND co.slug IS NOT NULL
  ),
  buckets AS (
    SELECT
      '/l/' || bl.country_slug || '/' || bl.category_slug AS canonical_path,
      'country_category'::text AS page_level,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      NULL::text AS location_entity_type, NULL::uuid AS location_entity_id,
      NULL::text AS location_slug, NULL::text AS location_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid AS subcategory_id, NULL::text AS subcategory_slug, NULL::text AS subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.city_slug || '/' || bl.category_slug,
      'location_category'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.city_id, bl.city_slug, bl.city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid, NULL::text, NULL::text,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.city_id IS NOT NULL AND bl.city_slug IS NOT NULL
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.metro_city_slug || '/' || bl.category_slug,
      'location_category'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.metro_city_id, bl.metro_city_slug, bl.metro_city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid, NULL::text, NULL::text,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.metro_city_id IS NOT NULL AND bl.metro_city_slug IS NOT NULL AND bl.metro_city_id <> bl.city_id
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.region_slug || '/' || bl.category_slug,
      'location_category'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'region'::text, bl.region_id, bl.region_slug, bl.region_name,
      bl.category_id, bl.category_slug, bl.category_name,
      NULL::uuid, NULL::text, NULL::text,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.region_id IS NOT NULL
      AND bl.region_slug IS NOT NULL
      AND bl.region_slug <> COALESCE(bl.city_slug, '')
      AND bl.region_slug <> COALESCE(bl.metro_city_slug, '')
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.city_slug || '/' || bl.category_slug || '/' || bl.subcategory_slug,
      'location_subcategory'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.city_id, bl.city_slug, bl.city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      bl.subcategory_id, bl.subcategory_slug, bl.subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.city_id IS NOT NULL AND bl.city_slug IS NOT NULL AND bl.subcategory_id IS NOT NULL AND bl.subcategory_slug IS NOT NULL
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.metro_city_slug || '/' || bl.category_slug || '/' || bl.subcategory_slug,
      'location_subcategory'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'city'::text, bl.metro_city_id, bl.metro_city_slug, bl.metro_city_name,
      bl.category_id, bl.category_slug, bl.category_name,
      bl.subcategory_id, bl.subcategory_slug, bl.subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.metro_city_id IS NOT NULL AND bl.metro_city_slug IS NOT NULL AND bl.metro_city_id <> bl.city_id
      AND bl.subcategory_id IS NOT NULL AND bl.subcategory_slug IS NOT NULL
    UNION
    SELECT
      '/l/' || bl.country_slug || '/' || bl.region_slug || '/' || bl.category_slug || '/' || bl.subcategory_slug,
      'location_subcategory'::text,
      bl.country_code, bl.country_slug, bl.country_name, bl.is_discovery_enabled,
      'region'::text, bl.region_id, bl.region_slug, bl.region_name,
      bl.category_id, bl.category_slug, bl.category_name,
      bl.subcategory_id, bl.subcategory_slug, bl.subcategory_name,
      bl.listing_id, bl.seller_id, bl.amount, bl.currency_code, bl.updated_at
    FROM base_listings bl
    WHERE bl.region_id IS NOT NULL
      AND bl.region_slug IS NOT NULL
      AND bl.subcategory_id IS NOT NULL
      AND bl.subcategory_slug IS NOT NULL
      AND bl.region_slug <> COALESCE(bl.city_slug, '')
      AND bl.region_slug <> COALESCE(bl.metro_city_slug, '')
  ),
  agg AS (
    SELECT
      b.canonical_path, b.page_level, b.country_code, b.country_slug, b.country_name, b.is_discovery_enabled,
      b.location_entity_type, b.location_entity_id, b.location_slug, b.location_name,
      b.category_id, b.category_slug, b.category_name,
      b.subcategory_id, b.subcategory_slug, b.subcategory_name,
      COUNT(DISTINCT b.listing_id)::int AS eligible_listing_count,
      COUNT(DISTINCT b.seller_id)::int AS distinct_seller_count,
      MIN(b.amount) FILTER (WHERE b.amount IS NOT NULL AND b.amount > 0) AS min_amount,
      MAX(b.amount) FILTER (WHERE b.amount IS NOT NULL AND b.amount > 0) AS max_amount,
      (ARRAY_AGG(b.currency_code ORDER BY b.updated_at DESC) FILTER (WHERE b.currency_code IS NOT NULL))[1] AS primary_currency_code,
      MAX(b.updated_at) AS last_listing_updated_at
    FROM buckets b
    GROUP BY
      b.canonical_path, b.page_level, b.country_code, b.country_slug, b.country_name, b.is_discovery_enabled,
      b.location_entity_type, b.location_entity_id, b.location_slug, b.location_name,
      b.category_id, b.category_slug, b.category_name,
      b.subcategory_id, b.subcategory_slug, b.subcategory_name
  ),
  evaluated AS (
    SELECT
      a.*,
      CASE WHEN a.page_level = 'location_subcategory' THEN v_min_sellers_loc_sub ELSE v_min_sellers END AS required_sellers,
      (
        a.location_entity_type = 'region'
        AND EXISTS (
          SELECT 1
          FROM agg city_agg
          JOIN public.cities c ON c.id = city_agg.location_entity_id
          WHERE city_agg.location_entity_type = 'city'
            AND c.region_id = a.location_entity_id
            AND city_agg.category_id = a.category_id
            AND city_agg.subcategory_id IS NOT DISTINCT FROM a.subcategory_id
            AND city_agg.eligible_listing_count = a.eligible_listing_count
        )
      ) AS is_redundant_region
    FROM agg a
  )
  SELECT
    e.canonical_path, e.page_level, e.country_code, e.country_slug, e.country_name,
    e.location_entity_type, e.location_entity_id, e.location_slug, e.location_name,
    e.category_id, e.category_slug, e.category_name,
    e.subcategory_id, e.subcategory_slug, e.subcategory_name,
    e.eligible_listing_count, e.distinct_seller_count, e.min_amount, e.max_amount, e.primary_currency_code,
    (
      e.is_discovery_enabled = true
      AND e.eligible_listing_count >= v_min_listings
      AND e.distinct_seller_count >= e.required_sellers
      AND NOT e.is_redundant_region
      AND (
        (e.page_level = 'country_category' AND v_inc_country_cat)
        OR (e.page_level = 'location_category' AND v_inc_loc_cat)
        OR (e.page_level = 'location_subcategory' AND v_inc_loc_sub)
      )
    ) AS is_indexable,
    CASE
      WHEN e.is_discovery_enabled <> true THEN 'country_not_enabled'
      WHEN e.eligible_listing_count < v_min_listings THEN 'below_listing_threshold'
      WHEN e.distinct_seller_count < e.required_sellers THEN 'below_seller_threshold'
      WHEN e.is_redundant_region THEN 'redundant_with_city_or_metro'
      WHEN (e.page_level = 'country_category' AND NOT v_inc_country_cat)
        OR (e.page_level = 'location_category' AND NOT v_inc_loc_cat)
        OR (e.page_level = 'location_subcategory' AND NOT v_inc_loc_sub) THEN 'page_level_disabled'
      ELSE NULL
    END AS ineligible_reason,
    e.last_listing_updated_at
  FROM evaluated e;

  INSERT INTO public.geo_seo_landing_stats (
    canonical_path, page_level, country_code, country_slug, country_name,
    location_entity_type, location_entity_id, location_slug, location_name,
    category_id, category_slug, category_name,
    subcategory_id, subcategory_slug, subcategory_name,
    eligible_listing_count, distinct_seller_count, min_amount, max_amount,
    primary_currency_code, is_indexable, ineligible_reason, last_listing_updated_at, refreshed_at
  )
  SELECT
    canonical_path, page_level, country_code, country_slug, country_name,
    location_entity_type, location_entity_id, location_slug, location_name,
    category_id, category_slug, category_name,
    subcategory_id, subcategory_slug, subcategory_name,
    eligible_listing_count, distinct_seller_count, min_amount, max_amount,
    primary_currency_code, is_indexable, ineligible_reason, last_listing_updated_at, now()
  FROM _fresh_landing_stats
  ON CONFLICT (canonical_path) DO UPDATE SET
    page_level = EXCLUDED.page_level,
    country_code = EXCLUDED.country_code,
    country_slug = EXCLUDED.country_slug,
    country_name = EXCLUDED.country_name,
    location_entity_type = EXCLUDED.location_entity_type,
    location_entity_id = EXCLUDED.location_entity_id,
    location_slug = EXCLUDED.location_slug,
    location_name = EXCLUDED.location_name,
    category_id = EXCLUDED.category_id,
    category_slug = EXCLUDED.category_slug,
    category_name = EXCLUDED.category_name,
    subcategory_id = EXCLUDED.subcategory_id,
    subcategory_slug = EXCLUDED.subcategory_slug,
    subcategory_name = EXCLUDED.subcategory_name,
    eligible_listing_count = EXCLUDED.eligible_listing_count,
    distinct_seller_count = EXCLUDED.distinct_seller_count,
    min_amount = EXCLUDED.min_amount,
    max_amount = EXCLUDED.max_amount,
    primary_currency_code = EXCLUDED.primary_currency_code,
    is_indexable = EXCLUDED.is_indexable,
    ineligible_reason = EXCLUDED.ineligible_reason,
    last_listing_updated_at = EXCLUDED.last_listing_updated_at,
    refreshed_at = now();
  GET DIAGNOSTICS v_upserted = ROW_COUNT;

  UPDATE public.geo_seo_landing_stats s
  SET eligible_listing_count = 0,
      distinct_seller_count = 0,
      min_amount = NULL,
      max_amount = NULL,
      is_indexable = false,
      ineligible_reason = 'no_eligible_inventory',
      refreshed_at = now()
  WHERE NOT EXISTS (
    SELECT 1 FROM _fresh_landing_stats f WHERE f.canonical_path = s.canonical_path
  )
    AND (s.is_indexable = true OR s.eligible_listing_count > 0);
  GET DIAGNOSTICS v_deactivated = ROW_COUNT;

  DROP TABLE IF EXISTS pg_temp._fresh_landing_stats;

  SELECT count(*)::int INTO v_indexable_total
  FROM public.geo_seo_landing_stats
  WHERE is_indexable = true;

  RETURN jsonb_build_object(
    'upserted', v_upserted,
    'deactivated', v_deactivated,
    'indexable_total', v_indexable_total,
    'min_listings', v_min_listings,
    'min_distinct_sellers', v_min_sellers,
    'min_distinct_sellers_location_subcategory', v_min_sellers_loc_sub,
    'refreshed_at', now()
  );
END;
$function$;

-- 4. Fix ambiguous "id" inside claim_seo_discovery_queue() and add 'location' & 'static' eligibility verification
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

      ELSIF v_entity_type = 'location' THEN
        SELECT EXISTS (
          SELECT 1 FROM public.geo_seo_landing_stats g
          WHERE ('https://zitromarket.com' || g.canonical_path) = v_canonical_url
            AND g.is_indexable = true
            AND g.eligible_listing_count > 0
        ) INTO v_is_eligible;

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Location SEO page is currently not indexable';
        END IF;

      ELSIF v_entity_type = 'static' THEN
        v_is_eligible := v_canonical_url IN (
          'https://zitromarket.com/',
          'https://zitromarket.com/services',
          'https://zitromarket.com/support'
        );

        IF NOT coalesce(v_is_eligible, false) THEN
          v_skip_reason := 'SKIPPED_INELIGIBLE: Static route is not in indexable allowlist';
        END IF;
      END IF;
    END IF;

    IF NOT coalesce(v_is_eligible, true) THEN
      UPDATE public.seo_discovery_outbox u_skip
      SET status = 'skipped',
          last_error = v_skip_reason,
          updated_at = now()
      WHERE u_skip.id = v_candidate_id;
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

-- 5. Update triage_seo_discovery_outbox() to verify 'location' and 'static' candidates consistently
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
      o.id,
      row_number() OVER (PARTITION BY o.canonical_url ORDER BY o.created_at DESC, o.id DESC) AS rn
    FROM public.seo_discovery_outbox o
    WHERE o.status IN ('pending', 'failed')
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

  -- 2. Skip pending/failed publish/update events whose entity is currently ineligible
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
        OR (o.entity_type = 'location' AND NOT EXISTS (
          SELECT 1 FROM public.geo_seo_landing_stats g
          WHERE ('https://zitromarket.com' || g.canonical_path) = o.canonical_url
            AND g.is_indexable = true
            AND g.eligible_listing_count > 0
        ))
        OR (o.entity_type = 'static' AND o.canonical_url NOT IN (
          'https://zitromarket.com/',
          'https://zitromarket.com/services',
          'https://zitromarket.com/support'
        ))
      )
    RETURNING o.id
  )
  SELECT count(*) INTO v_ineligible_pub FROM upd;

  -- 3. Skip pending/failed 'unpublished' events for entities that are currently ACTIVE again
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
        OR (o.entity_type = 'location' AND EXISTS (
          SELECT 1 FROM public.geo_seo_landing_stats g
          WHERE ('https://zitromarket.com' || g.canonical_path) = o.canonical_url
            AND g.is_indexable = true
            AND g.eligible_listing_count > 0
        ))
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

-- 6. Queue eligible sitemap URLs missing any recorded IndexNow submission (including unlocked /l/... pages)
CREATE OR REPLACE FUNCTION public.queue_missing_indexnow_urls(p_limit integer DEFAULT 500)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_rec RECORD;
  v_queued integer := 0;
  v_path text;
BEGIN
  IF NOT (
    current_user = 'postgres' OR
    session_user = 'postgres' OR
    auth.role() = 'service_role' OR
    public.is_admin()
  ) THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  PERFORM public.sync_seo_url_discovery_ledger();

  FOR v_rec IN
    SELECT
      l.canonical_url,
      l.entity_type,
      l.entity_id
    FROM public.seo_url_discovery_ledger l
    WHERE l.is_currently_eligible = true
      AND l.last_indexnow_submitted_at IS NULL
      AND NOT EXISTS (
        SELECT 1
        FROM public.seo_discovery_outbox o
        WHERE o.canonical_url = l.canonical_url
          AND o.status IN ('pending', 'processing')
      )
    ORDER BY
      CASE l.entity_type
        WHEN 'location' THEN 1
        WHEN 'category' THEN 2
        WHEN 'subcategory' THEN 3
        WHEN 'product' THEN 4
        WHEN 'service' THEN 5
        WHEN 'showroom' THEN 6
        ELSE 7
      END,
      l.last_entity_updated_at DESC NULLS LAST,
      l.canonical_url ASC
    LIMIT least(greatest(coalesce(p_limit, 500), 1), 2000)
  LOOP
    v_path := regexp_replace(v_rec.canonical_url, '^https://zitromarket\.com', '');
    IF v_path = '' THEN
      v_path := '/';
    END IF;
    PERFORM public.enqueue_seo_discovery_url(v_path, v_rec.entity_type, v_rec.entity_id, 'published');
    v_queued := v_queued + 1;
  END LOOP;

  RETURN jsonb_build_object(
    'queued_count', v_queued,
    'queued_at', now()
  );
END;
$function$;

-- 7. Ensure incremental geo SEO refresh also queues newly unlocked or newly updated indexable /l/... pages
CREATE OR REPLACE FUNCTION public.process_pending_geo_seo_refresh()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_max_id bigint;
  v_res jsonb;
  v_rec RECORD;
  v_enqueued integer := 0;
BEGIN
  IF NOT pg_try_advisory_xact_lock(hashtext('zitro_process_pending_geo_seo_refresh')) THEN
    RETURN jsonb_build_object('ok', true, 'skipped_concurrent', true);
  END IF;

  SELECT max(id) INTO v_max_id
  FROM public.geo_seo_refresh_signals
  WHERE processed_at IS NULL;

  IF v_max_id IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'pending', 0, 'refreshed', false);
  END IF;

  v_res := public.refresh_geo_seo_landing_stats();

  FOR v_rec IN
    SELECT g.canonical_path
    FROM public.geo_seo_landing_stats g
    LEFT JOIN public.seo_url_discovery_ledger l
      ON l.canonical_url = ('https://zitromarket.com' || g.canonical_path)
    WHERE g.is_indexable = true
      AND g.eligible_listing_count > 0
      AND (
        l.last_indexnow_submitted_at IS NULL
        OR (
          g.last_listing_updated_at IS NOT NULL
          AND g.last_listing_updated_at > l.last_indexnow_submitted_at + interval '1 hour'
        )
      )
      AND NOT EXISTS (
        SELECT 1
        FROM public.seo_discovery_outbox o
        WHERE o.canonical_url = ('https://zitromarket.com' || g.canonical_path)
          AND o.status IN ('pending', 'processing')
      )
    LIMIT 100
  LOOP
    PERFORM public.enqueue_seo_discovery_url(v_rec.canonical_path, 'location', NULL::uuid, 'updated');
    v_enqueued := v_enqueued + 1;
  END LOOP;

  UPDATE public.geo_seo_refresh_signals
  SET processed_at = now()
  WHERE id <= v_max_id AND processed_at IS NULL;

  DELETE FROM public.geo_seo_refresh_signals
  WHERE processed_at IS NOT NULL
    AND processed_at < now() - interval '24 hours';

  RETURN jsonb_build_object(
    'ok', true,
    'refreshed', true,
    'signal_high_water_id', v_max_id,
    'locations_enqueued', v_enqueued,
    'stats', v_res
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.queue_missing_indexnow_urls(integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.queue_missing_indexnow_urls(integer) TO service_role;

-- 8. Re-enable recurring SEO reconciliation cron job (#12) when pg_cron is present
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron')
     AND EXISTS (SELECT 1 FROM cron.job WHERE jobid = 12) THEN
    PERFORM cron.alter_job(12, active => true);
  END IF;
END $$;

-- 9. Recompute geo landing stats immediately, clean up outbox, sync ledger, and enqueue missing IndexNow URLs
SELECT public.refresh_geo_seo_landing_stats();
SELECT public.triage_seo_discovery_outbox();
SELECT public.queue_missing_indexnow_urls(1000);
SELECT public.run_seo_reconciliation_snapshot('migration_0134_recovery');
