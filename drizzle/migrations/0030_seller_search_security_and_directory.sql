-- 0030_seller_search_security_and_directory.sql
-- Enforces privacy and security at the database boundary for search_directory:
-- 1. Seller results are NEVER returned unless a meaningful search query is provided (length >= 2).
-- 2. Sellers must be active (s.status = 'active').
-- 3. Sellers must have a verified published marketplace presence (at least one published product or published service).
-- 4. Never exposes private emails, phones, or internal auth metadata.

CREATE OR REPLACE FUNCTION public.search_directory(
  p_query text DEFAULT ''::text,
  p_kind text DEFAULT 'all'::text,
  p_category text DEFAULT ''::text,
  p_niche text DEFAULT ''::text,
  p_city text DEFAULT ''::text,
  p_limit integer DEFAULT 20,
  p_offset integer DEFAULT 0
) RETURNS TABLE(
  kind text,
  id uuid,
  title text,
  slug text,
  seller_slug text,
  description text,
  city text,
  state text,
  amount numeric,
  currency_code text,
  score real,
  total_count bigint
) LANGUAGE sql STABLE SET search_path = public, extensions AS $$
 WITH candidates AS (
   SELECT
     'seller'::text AS kind,
     s.id,
     st.display_name AS title,
     st.slug,
     st.slug AS seller_slug,
     coalesce(st.bio, st.tagline, '') AS description,
     st.city,
     st.state,
     NULL::numeric AS amount,
     NULL::text AS currency_code,
     n.slug AS niche,
     ''::text AS category,
     lower(concat_ws(' ', st.display_name, st.bio, st.city, st.state, st.country_code, n.name)) AS corpus,
     lower(st.display_name) AS key
   FROM public.storefronts st
   JOIN public.sellers s ON s.id = st.seller_id
   JOIN public.niches n ON n.id = s.niche_id
   WHERE s.status = 'active'
     AND length(btrim(p_query)) >= 2
     AND (
       EXISTS (SELECT 1 FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published')
       OR
       EXISTS (SELECT 1 FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'published')
     )
   UNION ALL
   SELECT
     'service'::text AS kind,
     sv.id,
     sv.title,
     sv.slug,
     st.slug AS seller_slug,
     sv.description,
     sv.city,
     sv.state,
     sv.amount,
     sv.currency_code,
     n.slug AS niche,
     c.slug AS category,
     lower(concat_ws(' ', sv.title, sv.description, st.display_name, sv.city, sv.state, sv.country_code, c.name, n.name)) AS corpus,
     lower(sv.title) AS key
   FROM public.services sv
   JOIN public.sellers s ON s.id = sv.seller_id
   JOIN public.storefronts st ON st.seller_id = s.id
   JOIN public.categories c ON c.id = sv.category_id
   JOIN public.niches n ON n.id = c.niche_id
   WHERE sv.status = 'published'
     AND s.status = 'active'
 ), ranked AS (
   SELECT
     *,
     (
       CASE WHEN key = lower(btrim(p_query)) THEN 100 ELSE 0 END +
       CASE WHEN key LIKE lower(btrim(p_query)) || '%' THEN 30 ELSE 0 END +
       20 * word_similarity(lower(btrim(p_query)), corpus)
     )::real AS ranking
   FROM candidates
   WHERE (p_kind = 'all' OR kind = p_kind)
     AND (p_category = '' OR category = p_category)
     AND (p_niche = '' OR niche = p_niche)
     AND (p_city = '' OR lower(city) = lower(p_city))
     AND (
       btrim(p_query) = ''
       OR corpus LIKE '%' || lower(btrim(p_query)) || '%'
       OR lower(btrim(p_query)) <% corpus
       OR to_tsvector('simple', corpus) @@ websearch_to_tsquery('simple', p_query)
     )
 )
 SELECT
   kind,
   id,
   title,
   slug,
   seller_slug,
   description,
   city,
   state,
   amount,
   currency_code,
   ranking,
   count(*) OVER() AS total_count
 FROM ranked
 ORDER BY ranking DESC, title, id
 LIMIT greatest(1, least(p_limit, 50))
 OFFSET greatest(0, p_offset);
$$;
