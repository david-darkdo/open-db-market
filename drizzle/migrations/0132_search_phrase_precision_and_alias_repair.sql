-- 0132_search_phrase_precision_and_alias_repair.sql
-- 1. Fix whitespace normalization regex ([[:space:]]+ instead of escaped string) and repair alias normalized_term rows
-- 2. Add phrase-grouped public.expand_search_query_tsquery(text) so multi-word synonyms remain conjunctive (&)
--    with remaining unmatched query tokens instead of flat OR word-soup false positives
-- 3. Tighten ambiguous single-word synonyms and integrate phrase precision into search_products_v2() and search_listings()
-- 4. Re-enrich listings search vectors with repaired normalized taxonomy aliases

BEGIN;
SET LOCAL app.admin_taxonomy_repair = 'true';

-- 1. Fix regex functions and re-normalize existing aliases
CREATE OR REPLACE FUNCTION public.normalize_taxonomy_alias_term(p_term text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path TO 'public', 'extensions'
AS $function$
  SELECT btrim(regexp_replace(lower(coalesce(extensions.unaccent(p_term), coalesce(p_term, ''))), '[[:space:]]+', ' ', 'g'));
$function$;

CREATE OR REPLACE FUNCTION public.trg_normalize_catalogue_taxonomy_alias()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public', 'extensions'
AS $function$
BEGIN
  NEW.term := btrim(regexp_replace(coalesce(NEW.term, ''), '[[:space:]]+', ' ', 'g'));
  NEW.normalized_term := public.normalize_taxonomy_alias_term(NEW.term);
  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

UPDATE public.catalogue_taxonomy_aliases
SET term = term;

-- 2. Refine high-precision synonyms so Nigerian/international terms stay scoped to the right concept
INSERT INTO public.search_synonyms (term, expansions) VALUES
  ('cast door', ARRAY['cast armored door', 'caster security door', 'cast aluminum door', 'israeli security door']),
  ('caster door', ARRAY['cast door', 'cast armored door', 'cast aluminum door', 'caster security door']),
  ('iron rod', ARRAY['tmt deformed rebar', 'reinforcement bar', 'rebar', 'deformed bar', 'high yield rebar']),
  ('rebar', ARRAY['iron rod', 'tmt bar', 'reinforcement bar', 'deformed bar']),
  ('uk used', ARRAY['foreign used', 'london used', 'tokunbo', 'certified pre owned']),
  ('tokunbo', ARRAY['uk used', 'foreign used', 'london used', 'certified pre owned'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;

-- 3. Update flat expand_search_query(text) with fixed regex & clean output
CREATE OR REPLACE FUNCTION public.expand_search_query(p_query text)
RETURNS text
LANGUAGE plpgsql
STABLE
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_clean text;
  v_padded text;
  v_dims text;
  v_syns text;
  v_alias_siblings text;
BEGIN
  v_clean := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), coalesce(p_query, '')), '[[:space:]]+', ' ', 'g')));
  IF v_clean = '' THEN
    RETURN '';
  END IF;

  v_padded := ' ' || regexp_replace(v_clean, '[^a-z0-9]+', ' ', 'g') || ' ';
  v_dims := public.extract_normalized_dimensions(v_clean);

  SELECT string_agg(exp_term, ' ')
  INTO v_syns
  FROM (
    SELECT DISTINCT e AS exp_term
    FROM public.search_synonyms s, unnest(s.expansions) AS e
    WHERE position(' ' || s.term || ' ' IN v_padded) > 0
       OR (char_length(s.term) >= 5 AND extensions.word_similarity(s.term, v_clean) >= 0.82)
    LIMIT 18
  ) q;

  SELECT string_agg(sib_term, ' ')
  INTO v_alias_siblings
  FROM (
    SELECT DISTINCT sib.normalized_term AS sib_term
    FROM public.catalogue_taxonomy_aliases m
    JOIN public.catalogue_taxonomy_aliases sib
      ON sib.entity_type = m.entity_type AND sib.entity_id = m.entity_id AND sib.is_active = true
    WHERE m.is_active = true
      AND position(' ' || m.normalized_term || ' ' IN v_padded) > 0
      AND char_length(m.normalized_term) >= 4
    LIMIT 12
  ) sq;

  RETURN trim(both ' ' FROM concat_ws(' ', v_clean, v_dims, v_syns, v_alias_siblings));
END;
$function$;

-- 4. Structured phrase-grouped tsquery builder for synonyms + aliases
-- Prevents "uk used iphone" matching "Foreign Door" or "home titer" matching "Sound Tile"
CREATE OR REPLACE FUNCTION public.expand_search_query_tsquery(p_query text)
RETURNS tsquery
LANGUAGE plpgsql
STABLE
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_clean text;
  v_padded text;
  v_clauses text[] := ARRAY[]::text[];
  v_exp_clause text;
  v_rem_text text;
  v_rem_clause text;
  v_full_clause text;
  rec record;
BEGIN
  v_clean := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), coalesce(p_query, '')), '[^a-z0-9]+', ' ', 'g')));
  IF v_clean = '' THEN
    RETURN NULL;
  END IF;
  v_padded := ' ' || v_clean || ' ';

  -- A. Synonyms table (keeps multi-word expansions conjunctive, combined with unmatched remaining tokens)
  FOR rec IN (
    SELECT DISTINCT
      s.term,
      e AS exp_phrase
    FROM public.search_synonyms s, unnest(s.expansions) AS e
    WHERE position(' ' || s.term || ' ' IN v_padded) > 0
       OR (char_length(s.term) >= 5 AND extensions.word_similarity(s.term, v_clean) >= 0.82)
    LIMIT 18
  ) LOOP
    SELECT string_agg(quote_literal(w) || ':*', ' & ')
    INTO v_exp_clause
    FROM unnest(regexp_split_to_array(regexp_replace(lower(rec.exp_phrase), '[^a-z0-9]+', ' ', 'g'), '[[:space:]]+')) AS w
    WHERE char_length(w) >= 2;

    IF v_exp_clause IS NULL OR v_exp_clause = '' THEN
      CONTINUE;
    END IF;

    -- Remove matched synonym term words from v_padded if it was a literal substring match
    IF position(' ' || rec.term || ' ' IN v_padded) > 0 THEN
      v_rem_text := btrim(replace(v_padded, ' ' || rec.term || ' ', ' '));
    ELSE
      -- Similarity match replaced the whole phrase (e.g. typo "home titer") -> no leftover constraints
      v_rem_text := '';
    END IF;

    v_rem_clause := NULL;
    IF v_rem_text <> '' THEN
      SELECT string_agg(quote_literal(w) || ':*', ' & ')
      INTO v_rem_clause
      FROM unnest(regexp_split_to_array(v_rem_text, '[[:space:]]+')) AS w
      WHERE char_length(w) >= 2;
    END IF;

    IF v_rem_clause IS NOT NULL AND v_rem_clause <> '' THEN
      v_full_clause := '((' || v_exp_clause || ') & (' || v_rem_clause || '))';
    ELSE
      v_full_clause := '(' || v_exp_clause || ')';
    END IF;

    v_clauses := array_append(v_clauses, v_full_clause);
  END LOOP;

  -- B. Exact entity-scoped alias sibling bridge
  FOR rec IN (
    SELECT DISTINCT
      m.normalized_term AS matched_term,
      sib.normalized_term AS exp_phrase
    FROM public.catalogue_taxonomy_aliases m
    JOIN public.catalogue_taxonomy_aliases sib
      ON sib.entity_type = m.entity_type AND sib.entity_id = m.entity_id AND sib.is_active = true
    WHERE m.is_active = true
      AND position(' ' || m.normalized_term || ' ' IN v_padded) > 0
      AND char_length(m.normalized_term) >= 4
    LIMIT 12
  ) LOOP
    SELECT string_agg(quote_literal(w) || ':*', ' & ')
    INTO v_exp_clause
    FROM unnest(regexp_split_to_array(regexp_replace(lower(rec.exp_phrase), '[^a-z0-9]+', ' ', 'g'), '[[:space:]]+')) AS w
    WHERE char_length(w) >= 2;

    IF v_exp_clause IS NULL OR v_exp_clause = '' THEN
      CONTINUE;
    END IF;

    v_rem_text := btrim(replace(v_padded, ' ' || rec.matched_term || ' ', ' '));
    v_rem_clause := NULL;
    IF v_rem_text <> '' THEN
      SELECT string_agg(quote_literal(w) || ':*', ' & ')
      INTO v_rem_clause
      FROM unnest(regexp_split_to_array(v_rem_text, '[[:space:]]+')) AS w
      WHERE char_length(w) >= 2;
    END IF;

    IF v_rem_clause IS NOT NULL AND v_rem_clause <> '' THEN
      v_full_clause := '((' || v_exp_clause || ') & (' || v_rem_clause || '))';
    ELSE
      v_full_clause := '(' || v_exp_clause || ')';
    END IF;

    v_clauses := array_append(v_clauses, v_full_clause);
  END LOOP;

  IF array_length(v_clauses, 1) IS NULL OR array_length(v_clauses, 1) = 0 THEN
    RETURN NULL;
  END IF;

  RETURN to_tsquery('english', array_to_string(v_clauses, ' | '));
EXCEPTION WHEN OTHERS THEN
  RETURN NULL;
END;
$function$;

GRANT EXECUTE ON FUNCTION public.expand_search_query_tsquery(text) TO anon, authenticated, service_role;

-- 5. Update search_products_v2 to consume phrase-grouped expand_search_query_tsquery + clean strict tokens + precise coverage gate
CREATE OR REPLACE FUNCTION public.search_products_v2(
  p_query text DEFAULT NULL::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_min_price numeric DEFAULT NULL::numeric,
  p_max_price numeric DEFAULT NULL::numeric,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_user_lat numeric DEFAULT NULL::numeric,
  p_user_lng numeric DEFAULT NULL::numeric,
  p_limit integer DEFAULT 24,
  p_offset integer DEFAULT 0,
  p_viewer_city text DEFAULT NULL::text,
  p_viewer_state text DEFAULT NULL::text,
  p_viewer_country_code text DEFAULT NULL::text,
  p_expand_global boolean DEFAULT true
)
RETURNS TABLE(
  id uuid, slug text, title text, amount numeric, currency_code text, price_unit text,
  is_starting_price boolean, city text, state text, location_country text,
  category_name text, category_slug text, subcategory_name text, subcategory_slug text,
  seller_name text, seller_slug text, seller_verified boolean, primary_path text,
  score real, match_reason text, distance_km numeric, location_precision text,
  total_count bigint, location_tier integer, is_expanded_scope boolean
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  nq text;
  cleaned_q text;
  strict_tsq tsquery;
  expanded_tsq tsquery;
  dims_q text;
  tok_arr text[];
  tok_count int := 0;
  v_use_trgm_fallback boolean := false;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
  v_exclude_free boolean := true;
BEGIN
  SELECT coalesce((value->>'exclude_free_from_search')::boolean, true)
  INTO v_exclude_free
  FROM public.app_settings WHERE key = 'discovery_visibility_weights';

  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country;
  END IF;

  IF p_query IS NOT NULL AND btrim(p_query) <> '' THEN
    nq := lower(btrim(regexp_replace(coalesce(extensions.unaccent(p_query), p_query), '[[:space:]]+', ' ', 'g')));
    cleaned_q := btrim(regexp_replace(nq, '\m(in|at|near|around|from|for|with|and|or|the|a|an|of|to)\M', ' ', 'gi'));
    cleaned_q := btrim(regexp_replace(cleaned_q, '[[:space:]]+', ' ', 'g'));
    IF cleaned_q = '' THEN cleaned_q := nq; END IF;

    dims_q := public.extract_normalized_dimensions(cleaned_q);
    expanded_tsq := public.expand_search_query_tsquery(cleaned_q);

    BEGIN
      SELECT to_tsquery('english', string_agg(quote_literal(clean_w) || ':*', ' & '))
      INTO strict_tsq
      FROM (
        SELECT regexp_replace(w, '[^a-z0-9]', '', 'g') AS clean_w
        FROM unnest(regexp_split_to_array(cleaned_q, '[[:space:]]+')) AS w
      ) t
      WHERE char_length(clean_w) >= 2;
    EXCEPTION WHEN OTHERS THEN
      strict_tsq := NULL;
    END;

    SELECT array_agg(clean_w) INTO tok_arr
    FROM (
      SELECT regexp_replace(w, '[^a-z0-9]', '', 'g') AS clean_w
      FROM unnest(regexp_split_to_array(cleaned_q, '[[:space:]]+')) AS w
    ) t
    WHERE char_length(clean_w) >= 2;
    tok_count := coalesce(array_length(tok_arr, 1), 0);

    SELECT count(*) < 3 INTO v_use_trgm_fallback
    FROM (
      SELECT 1
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND s.status = 'active'
        AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
        AND (p_min_price IS NULL OR l.amount >= p_min_price)
        AND (p_max_price IS NULL OR l.amount <= p_max_price)
        AND (
          (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
          OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
          OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
          OR lower(l.title) % cleaned_q
          OR position(cleaned_q IN lower(l.title)) > 0
        )
      LIMIT 3
    ) fast_probe;
  END IF;

  RETURN QUERY
  WITH base AS (
    SELECT
      l.id, l.slug, l.title, l.amount, l.currency_code, l.price_unit, l.is_starting_price,
      coalesce(nullif(btrim(l.city), ''), nullif(btrim(st.city), '')) AS eff_city,
      coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
      coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
      c.name AS category_name, c.slug AS category_slug,
      sub.name AS subcategory_name, sub.slug AS subcategory_slug,
      st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
      l.quality_score,
      coalesce(l.last_discovery_refresh_at, l.published_at, l.created_at) AS effective_refresh_at,
      l.published_at,
      coalesce(l.latitude, item_city.latitude, st.latitude, st_city.latitude) AS effective_lat,
      coalesce(l.longitude, item_city.longitude, st.longitude, st_city.longitude) AS effective_lng,
      CASE
        WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL THEN 'exact_entity'
        WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL THEN 'exact_storefront'
        WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
        ELSE 'unspecified'
      END AS loc_precision,
      co.continent AS item_continent,
      l.search_tsv,
      l.is_promoted,
      coalesce(l.visibility_multiplier, 0.1000) AS visibility_multiplier,
      CASE
        WHEN tok_count > 0 THEN
          (SELECT count(*)::real / tok_count::real FROM unnest(tok_arr) AS tk WHERE position(tk IN l.search_text) > 0)
        ELSE 1.0
      END AS token_coverage,
      CASE
        WHEN nq IS NULL THEN 0.0
        WHEN v_use_trgm_fallback THEN extensions.word_similarity(cleaned_q, l.search_text)
        ELSE extensions.word_similarity(cleaned_q, lower(l.title))
      END AS trgm_sim,
      (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0) AS dim_matched
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    JOIN public.storefronts st ON st.seller_id = s.id
    JOIN public.categories c ON c.id = l.category_id
    LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
    LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
    LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
    LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
    WHERE l.status = 'published'
      AND l.quota_paused_at IS NULL
      AND s.status = 'active'
      AND (NOT v_exclude_free OR l.visibility_tier <> 'free' OR l.is_promoted = true)
      AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
      AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
      AND (p_min_price IS NULL OR l.amount >= p_min_price)
      AND (p_max_price IS NULL OR l.amount <= p_max_price)
      AND (
        nq IS NULL
        OR (strict_tsq IS NOT NULL AND l.search_tsv @@ strict_tsq)
        OR (expanded_tsq IS NOT NULL AND l.search_tsv @@ expanded_tsq)
        OR (dims_q <> '' AND position(split_part(dims_q, ' ', 1) IN l.search_text) > 0)
        OR lower(l.title) % cleaned_q
        OR position(cleaned_q IN lower(l.title)) > 0
        OR (v_use_trgm_fallback AND (
          cleaned_q <% l.search_text
          OR EXISTS (
            SELECT 1 FROM unnest(tok_arr) AS tk
            WHERE char_length(tk) >= 4 AND tk <% l.search_text
          )
        ))
      )
  ),
  with_loc AS (
    SELECT
      b.*,
      CASE
        WHEN p_user_lat IS NOT NULL AND p_user_lng IS NOT NULL AND b.effective_lat IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0,
            power(sin(radians(b.effective_lat - p_user_lat) / 2.0), 2) +
            cos(radians(p_user_lat)) * cos(radians(b.effective_lat)) *
            power(sin(radians(b.effective_lng - p_user_lng) / 2.0), 2)
          ))))::numeric, 2)
        ELSE NULL
      END AS calc_distance_km,
      public.compute_location_tier(
        v_target_city, v_target_state, v_target_country, p_user_lat, p_user_lng, v_target_continent,
        b.eff_city, b.eff_state, b.eff_country, b.effective_lat, b.effective_lng, b.loc_precision, b.item_continent
      ) AS loc_tier,
      (
        NOT v_has_explicit
        OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(btrim(p_country_code)))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR lower(coalesce(b.eff_city, '')) = lower(btrim(p_city)))
        )
      ) AS explicit_loc_ok
    FROM base b
    WHERE nq IS NULL
       OR b.dim_matched
       OR (strict_tsq IS NOT NULL AND b.search_tsv @@ strict_tsq)
       OR (expanded_tsq IS NOT NULL AND b.search_tsv @@ expanded_tsq)
       OR b.token_coverage >= (CASE WHEN tok_count <= 2 THEN 0.99 ELSE 0.65 END)
       OR b.trgm_sim >= 0.52
  ),
  has_exact AS (
    SELECT EXISTS(SELECT 1 FROM with_loc w WHERE w.explicit_loc_ok) AS any_exact
  ),
  scored AS (
    SELECT
      w.*,
      (NOT w.explicit_loc_ok) AS expanded_flag,
      (
        (
          CASE
            WHEN nq IS NULL THEN
              (w.quality_score * 0.35) +
              (4.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
            ELSE
              (CASE WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 35.0 ELSE 0.0 END) +
              (CASE WHEN position(cleaned_q IN lower(w.title)) > 0 THEN 18.0 ELSE 0.0 END) +
              (CASE WHEN w.dim_matched THEN 24.0 ELSE 0.0 END) +
              (CASE WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN ts_rank_cd(w.search_tsv, strict_tsq) * 22.0 + 14.0 ELSE 0.0 END) +
              (CASE WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN ts_rank_cd(w.search_tsv, expanded_tsq) * 10.0 + 6.0 ELSE 0.0 END) +
              (w.token_coverage * 20.0) +
              (w.trgm_sim * 12.0) +
              (w.quality_score * 0.25) +
              (2.5 / (1.0 + greatest(0.0, extract(epoch FROM (now() - w.effective_refresh_at)) / 43200.0)))
          END +
          (CASE WHEN w.seller_verified THEN 0.5 ELSE 0.0 END) +
          (CASE w.loc_tier
            WHEN 1 THEN 22.0
            WHEN 2 THEN 16.0
            WHEN 3 THEN 12.0
            WHEN 4 THEN 8.0
            WHEN 5 THEN 3.0
            ELSE 0.0
          END) +
          (CASE WHEN w.calc_distance_km IS NOT NULL THEN (5.0 / (1.0 + (w.calc_distance_km / 15.0))) ELSE 0.0 END)
        ) * greatest(0.10, coalesce(w.visibility_multiplier, 0.10))
      )::real AS sc,
      CASE
        WHEN nq IS NULL THEN 'browse'
        WHEN w.dim_matched THEN 'exact_specs'
        WHEN lower(w.title) = nq OR lower(w.title) = cleaned_q THEN 'exact_title'
        WHEN strict_tsq IS NOT NULL AND w.search_tsv @@ strict_tsq THEN 'exact_phrase'
        WHEN expanded_tsq IS NOT NULL AND w.search_tsv @@ expanded_tsq THEN 'synonym'
        ELSE 'fuzzy'
      END AS reason
    FROM with_loc w, has_exact he
    WHERE
      (NOT v_has_explicit)
      OR w.explicit_loc_ok
      OR (p_expand_global AND NOT he.any_exact)
  ),
  paged AS (
    SELECT
      x.*,
      count(*) OVER () AS total_cnt
    FROM scored x
    ORDER BY x.expanded_flag ASC, x.is_promoted DESC, x.sc DESC, x.effective_refresh_at DESC, x.published_at DESC NULLS LAST, x.id
    LIMIT least(greatest(p_limit, 1), 100)
    OFFSET greatest(p_offset, 0)
  )
  SELECT
    p.id, p.slug, p.title, p.amount, p.currency_code, p.price_unit, p.is_starting_price,
    p.eff_city, p.eff_state, p.eff_country,
    p.category_name, p.category_slug, p.subcategory_name, p.subcategory_slug,
    p.seller_name, p.seller_slug, p.seller_verified,
    (
      SELECT ma.storage_path
      FROM public.listing_media lm
      JOIN public.media_assets ma ON ma.id = lm.media_id
      WHERE lm.listing_id = p.id
      ORDER BY (lm.role = 'primary') DESC, lm.position ASC
      LIMIT 1
    ) AS primary_path,
    p.sc, p.reason, p.calc_distance_km, p.loc_precision,
    p.total_cnt,
    p.loc_tier,
    p.expanded_flag
  FROM paged p
  ORDER BY p.expanded_flag ASC, p.is_promoted DESC, p.sc DESC, p.effective_refresh_at DESC, p.published_at DESC NULLS LAST, p.id;
END;
$function$;

-- 6. Re-enrich listings with cleanly normalized aliases (now preserving 's' characters!)
UPDATE public.listings SET description = description;

COMMIT;
