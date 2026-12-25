-- 0131_catalogue_search_aliases_and_inheritance.sql
-- 1. Structured canonical-to-synonym taxonomy alias registry (public.catalogue_taxonomy_aliases)
-- 2. Aligned attribute inheritance in public.listings_guard() (matching applicableAttributes)
-- 3. Integrated taxonomy aliases into public.catalogue_search_enrichment()
-- 4. Expanded Nigeria & Worldwide search synonyms with tightened false-positive precision
-- 5. Safe re-enrichment backfill of existing listings search vectors

BEGIN;
SET LOCAL app.admin_taxonomy_repair = 'true';

CREATE TABLE IF NOT EXISTS public.catalogue_taxonomy_aliases (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  entity_type text NOT NULL CHECK (entity_type IN ('niche', 'category', 'subcategory', 'catalogue_family')),
  entity_id uuid NOT NULL,
  term text NOT NULL,
  normalized_term text NOT NULL,
  locale text NOT NULL DEFAULT 'global' CHECK (locale IN ('ng', 'global', 'uk', 'us')),
  term_type text NOT NULL DEFAULT 'synonym' CHECK (term_type IN ('canonical', 'synonym', 'local_name', 'trade_name', 'abbreviation', 'spelling_variant', 'material_type', 'technical')),
  is_active boolean NOT NULL DEFAULT true,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (entity_type, entity_id, normalized_term)
);

CREATE INDEX IF NOT EXISTS idx_catalogue_taxonomy_aliases_lookup ON public.catalogue_taxonomy_aliases (entity_type, entity_id) WHERE is_active = true;
CREATE INDEX IF NOT EXISTS idx_catalogue_taxonomy_aliases_norm ON public.catalogue_taxonomy_aliases (normalized_term) WHERE is_active = true;

ALTER TABLE public.catalogue_taxonomy_aliases ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Public read active taxonomy aliases" ON public.catalogue_taxonomy_aliases;
CREATE POLICY "Public read active taxonomy aliases" ON public.catalogue_taxonomy_aliases FOR SELECT USING (is_active = true);
DROP POLICY IF EXISTS "Admins manage taxonomy aliases" ON public.catalogue_taxonomy_aliases;
CREATE POLICY "Admins manage taxonomy aliases" ON public.catalogue_taxonomy_aliases FOR ALL USING (public.is_admin()) WITH CHECK (public.is_admin());

CREATE OR REPLACE FUNCTION public.normalize_taxonomy_alias_term(p_term text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO 'public', 'extensions' AS $function$
  SELECT btrim(regexp_replace(lower(coalesce(extensions.unaccent(p_term), coalesce(p_term, ''))), '[[:space:]]+', ' ', 'g'));
$function$;

CREATE OR REPLACE FUNCTION public.trg_normalize_catalogue_taxonomy_alias()
RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public', 'extensions' AS $function$
BEGIN
  NEW.term := btrim(regexp_replace(coalesce(NEW.term, ''), '[[:space:]]+', ' ', 'g'));
  NEW.normalized_term := public.normalize_taxonomy_alias_term(NEW.term);
  NEW.updated_at := now();
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS normalize_catalogue_taxonomy_alias_trg ON public.catalogue_taxonomy_aliases;
CREATE TRIGGER normalize_catalogue_taxonomy_alias_trg BEFORE INSERT OR UPDATE ON public.catalogue_taxonomy_aliases FOR EACH ROW EXECUTE FUNCTION public.trg_normalize_catalogue_taxonomy_alias();

CREATE OR REPLACE FUNCTION public.resolve_catalogue_entity_aliases(p_category_id uuid, p_subcategory_id uuid, p_catalogue_family_id uuid)
RETURNS text LANGUAGE sql STABLE SET search_path TO 'public' AS $function$
  WITH niche_ref AS (SELECT niche_id FROM public.categories WHERE id = p_category_id LIMIT 1)
  SELECT nullif(string_agg(DISTINCT a.normalized_term, ' ' ORDER BY a.normalized_term), '')
  FROM public.catalogue_taxonomy_aliases a
  WHERE a.is_active = true
    AND (
      (a.entity_type = 'category' AND a.entity_id = p_category_id)
      OR (p_subcategory_id IS NOT NULL AND a.entity_type = 'subcategory' AND a.entity_id = p_subcategory_id)
      OR (p_catalogue_family_id IS NOT NULL AND a.entity_type = 'catalogue_family' AND a.entity_id = p_catalogue_family_id)
      OR (a.entity_type = 'niche' AND a.entity_id = (SELECT niche_id FROM niche_ref))
    );
$function$;

-- === 2. POPULATE ENTITY-SCOPED CANONICAL ALIASES ===
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'floor and wall tiles', public.normalize_taxonomy_alias_term('floor and wall tiles'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'ceramic tiles', public.normalize_taxonomy_alias_term('ceramic tiles'), 'global', 'material_type', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'porcelain slabs', public.normalize_taxonomy_alias_term('porcelain slabs'), 'global', 'material_type', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'vitrified tiles', public.normalize_taxonomy_alias_term('vitrified tiles'), 'global', 'technical', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '2x2 tile', public.normalize_taxonomy_alias_term('2x2 tile'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'floor-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '60x60 floor tile', public.normalize_taxonomy_alias_term('60x60 floor tile'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'floor-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '60x120 porcelain tile', public.normalize_taxonomy_alias_term('60x120 porcelain tile'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'floor-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'spanish floor tiles', public.normalize_taxonomy_alias_term('spanish floor tiles'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'floor-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'italian tiles', public.normalize_taxonomy_alias_term('italian tiles'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'floor-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'sitting room tiles', public.normalize_taxonomy_alias_term('sitting room tiles'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'floor-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '25x40 wall tile', public.normalize_taxonomy_alias_term('25x40 wall tile'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'wall-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '30x60 wall tile', public.normalize_taxonomy_alias_term('30x60 wall tile'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'wall-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'kitchen wall tiles', public.normalize_taxonomy_alias_term('kitchen wall tiles'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'wall-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'bathroom wall tiles', public.normalize_taxonomy_alias_term('bathroom wall tiles'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'wall-tiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'natural marble slab', public.normalize_taxonomy_alias_term('natural marble slab'), 'global', 'material_type', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'marble-granite' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'granite countertop slab', public.normalize_taxonomy_alias_term('granite countertop slab'), 'global', 'material_type', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'marble-granite' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'carrara marble', public.normalize_taxonomy_alias_term('carrara marble'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'marble-granite' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'kitchen slab stone', public.normalize_taxonomy_alias_term('kitchen slab stone'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'tiles' AND s.slug = 'marble-granite' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'entrance doors', public.normalize_taxonomy_alias_term('entrance doors'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'front door', public.normalize_taxonomy_alias_term('front door'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'external doors', public.normalize_taxonomy_alias_term('external doors'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'turkey door', public.normalize_taxonomy_alias_term('turkey door'), 'ng', 'local_name', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'turkish-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'turkey security door', public.normalize_taxonomy_alias_term('turkey security door'), 'ng', 'local_name', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'turkish-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'turkish armored door', public.normalize_taxonomy_alias_term('turkish armored door'), 'global', 'trade_name', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'turkish-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'turkish bulletproof door', public.normalize_taxonomy_alias_term('turkish bulletproof door'), 'ng', 'local_name', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'turkish-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'galvanized steel security door', public.normalize_taxonomy_alias_term('galvanized steel security door'), 'global', 'material_type', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'turkish-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'israel door', public.normalize_taxonomy_alias_term('israel door'), 'ng', 'local_name', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'israeli-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'israeli armored door', public.normalize_taxonomy_alias_term('israeli armored door'), 'global', 'trade_name', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'israeli-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'rav bariach style door', public.normalize_taxonomy_alias_term('rav bariach style door'), 'ng', 'trade_name', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'israeli-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'heavy gauge security door', public.normalize_taxonomy_alias_term('heavy gauge security door'), 'global', 'synonym', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'israeli-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'cast door', public.normalize_taxonomy_alias_term('cast door'), 'ng', 'local_name', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'bulletproof-armored-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'caster door', public.normalize_taxonomy_alias_term('caster door'), 'ng', 'spelling_variant', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'bulletproof-armored-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'cast aluminum door', public.normalize_taxonomy_alias_term('cast aluminum door'), 'ng', 'material_type', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'bulletproof-armored-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'catalogue_family', eid, 'armoured security door', public.normalize_taxonomy_alias_term('armoured security door'), 'uk', 'spelling_variant', true
FROM (SELECT (SELECT f.id FROM public.catalogue_families f JOIN public.categories c ON c.id = f.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND f.slug = 'bulletproof-armored-security-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'room door', public.normalize_taxonomy_alias_term('room door'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'interior-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'bedroom door', public.normalize_taxonomy_alias_term('bedroom door'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'interior-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'hdf door', public.normalize_taxonomy_alias_term('hdf door'), 'global', 'abbreviation', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'interior-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'mdf panel door', public.normalize_taxonomy_alias_term('mdf panel door'), 'global', 'material_type', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'interior-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'waterproof toilet door', public.normalize_taxonomy_alias_term('waterproof toilet door'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'wpc-glass-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'bathroom door', public.normalize_taxonomy_alias_term('bathroom door'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'wpc-glass-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'glass interior door', public.normalize_taxonomy_alias_term('glass interior door'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'wpc-glass-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'wood plastic composite door', public.normalize_taxonomy_alias_term('wood plastic composite door'), 'global', 'material_type', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'wpc-glass-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'architectural pivot door', public.normalize_taxonomy_alias_term('architectural pivot door'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'pivot-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'oversized entrance door', public.normalize_taxonomy_alias_term('oversized entrance door'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'pivot-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'luxury villa front door', public.normalize_taxonomy_alias_term('luxury villa front door'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'pivot-doors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'door handle', public.normalize_taxonomy_alias_term('door handle'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'door-locks-hardware' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'mortise lockset', public.normalize_taxonomy_alias_term('mortise lockset'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'door-locks-hardware' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'union lock', public.normalize_taxonomy_alias_term('union lock'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'door-locks-hardware' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'heavy duty hinge', public.normalize_taxonomy_alias_term('heavy duty hinge'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'doors' AND s.slug = 'door-locks-hardware' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'water closet', public.normalize_taxonomy_alias_term('water closet'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'toilets' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'wc', public.normalize_taxonomy_alias_term('wc'), 'ng', 'abbreviation', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'toilets' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'commode', public.normalize_taxonomy_alias_term('commode'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'toilets' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'toilet bowl', public.normalize_taxonomy_alias_term('toilet bowl'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'toilets' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'smart toilet', public.normalize_taxonomy_alias_term('smart toilet'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'toilets' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'concealed cistern', public.normalize_taxonomy_alias_term('concealed cistern'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'toilets' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'wash hand basin', public.normalize_taxonomy_alias_term('wash hand basin'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'basins' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'whb', public.normalize_taxonomy_alias_term('whb'), 'ng', 'abbreviation', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'basins' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'bathroom vanity unit', public.normalize_taxonomy_alias_term('bathroom vanity unit'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'basins' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'countertop sink', public.normalize_taxonomy_alias_term('countertop sink'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'basins' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'pedestal sink', public.normalize_taxonomy_alias_term('pedestal sink'), 'us', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'basins' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'kitchen sink', public.normalize_taxonomy_alias_term('kitchen sink'), 'global', 'canonical', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'kitchen-sink' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'nano workstation sink', public.normalize_taxonomy_alias_term('nano workstation sink'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'kitchen-sink' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'waterfall kitchen sink', public.normalize_taxonomy_alias_term('waterfall kitchen sink'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'kitchen-sink' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'double bowl stainless sink', public.normalize_taxonomy_alias_term('double bowl stainless sink'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'kitchen-sink' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'jacuzzi tub', public.normalize_taxonomy_alias_term('jacuzzi tub'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'bathtubs-jacuzzis' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'whirlpool bath', public.normalize_taxonomy_alias_term('whirlpool bath'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'bathtubs-jacuzzis' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'freestanding soaking tub', public.normalize_taxonomy_alias_term('freestanding soaking tub'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'sanitary-ware' AND s.slug = 'bathtubs-jacuzzis' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'dangote cement', public.normalize_taxonomy_alias_term('dangote cement'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'portland' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'bua cement', public.normalize_taxonomy_alias_term('bua cement'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'portland' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'lafarge elephant cement', public.normalize_taxonomy_alias_term('lafarge elephant cement'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'portland' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '50kg cement bag', public.normalize_taxonomy_alias_term('50kg cement bag'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'portland' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '42.5n cement', public.normalize_taxonomy_alias_term('42.5n cement'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'portland' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '42.5r cement', public.normalize_taxonomy_alias_term('42.5r cement'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'portland' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'pop cement', public.normalize_taxonomy_alias_term('pop cement'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'white-cement-pop' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'plaster of paris powder', public.normalize_taxonomy_alias_term('plaster of paris powder'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'white-cement-pop' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'white portland cement', public.normalize_taxonomy_alias_term('white portland cement'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'white-cement-pop' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'abspop gypsum', public.normalize_taxonomy_alias_term('abspop gypsum'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'white-cement-pop' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'tile gum', public.normalize_taxonomy_alias_term('tile gum'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'tile-adhesives-grouts' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'tile fix adhesive', public.normalize_taxonomy_alias_term('tile fix adhesive'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'tile-adhesives-grouts' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'ceramic tile grout', public.normalize_taxonomy_alias_term('ceramic tile grout'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'tile-adhesives-grouts' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '9 inch block', public.normalize_taxonomy_alias_term('9 inch block'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'blocks-bricks-pavers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '6 inch block', public.normalize_taxonomy_alias_term('6 inch block'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'blocks-bricks-pavers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'vibrated sandcrete block', public.normalize_taxonomy_alias_term('vibrated sandcrete block'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'blocks-bricks-pavers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'interlocking paving stones', public.normalize_taxonomy_alias_term('interlocking paving stones'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'blocks-bricks-pavers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'driveway pavers', public.normalize_taxonomy_alias_term('driveway pavers'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'blocks-bricks-pavers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'granite chippings', public.normalize_taxonomy_alias_term('granite chippings'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'aggregates-sand' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '3/4 inch granite', public.normalize_taxonomy_alias_term('3/4 inch granite'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'aggregates-sand' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'sharp sand tipper', public.normalize_taxonomy_alias_term('sharp sand tipper'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'aggregates-sand' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'stone dust', public.normalize_taxonomy_alias_term('stone dust'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'aggregates-sand' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'plaster sand', public.normalize_taxonomy_alias_term('plaster sand'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'cement' AND s.slug = 'aggregates-sand' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'stone coated roof tiles', public.normalize_taxonomy_alias_term('stone coated roof tiles'), 'global', 'canonical', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'stone-coated-metrotiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'gerard roof', public.normalize_taxonomy_alias_term('gerard roof'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'stone-coated-metrotiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'metrotile shingle', public.normalize_taxonomy_alias_term('metrotile shingle'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'stone-coated-metrotiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'bond milano roof', public.normalize_taxonomy_alias_term('bond milano roof'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'stone-coated-metrotiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'step tile stone coated', public.normalize_taxonomy_alias_term('step tile stone coated'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'stone-coated-metrotiles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'aluminum longspan roofing sheet', public.normalize_taxonomy_alias_term('aluminum longspan roofing sheet'), 'global', 'spelling_variant', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'aluminium-longspan' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'nigeria longspan zinc', public.normalize_taxonomy_alias_term('nigeria longspan zinc'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'aluminium-longspan' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'step tile aluminum sheet', public.normalize_taxonomy_alias_term('step tile aluminum sheet'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'aluminium-longspan' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'gauge 0.45 0.55 roofing', public.normalize_taxonomy_alias_term('gauge 0.45 0.55 roofing'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'aluminium-longspan' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'aluzinc coil', public.normalize_taxonomy_alias_term('aluzinc coil'), 'global', 'material_type', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'galvanized-aluzinc-roofing-sheets' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'galvalume roofing', public.normalize_taxonomy_alias_term('galvalume roofing'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'galvanized-aluzinc-roofing-sheets' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'corrugated zinc sheet', public.normalize_taxonomy_alias_term('corrugated zinc sheet'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'roofing-materials' AND s.slug = 'galvanized-aluzinc-roofing-sheets' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'iron rod', public.normalize_taxonomy_alias_term('iron rod'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'steel-iron-reinforcement' AND s.slug = 'tmt-deformed-rebars' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '12mm iron rod', public.normalize_taxonomy_alias_term('12mm iron rod'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'steel-iron-reinforcement' AND s.slug = 'tmt-deformed-rebars' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '16mm y16 rebar', public.normalize_taxonomy_alias_term('16mm y16 rebar'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'steel-iron-reinforcement' AND s.slug = 'tmt-deformed-rebars' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '10mm y10 rod', public.normalize_taxonomy_alias_term('10mm y10 rod'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'steel-iron-reinforcement' AND s.slug = 'tmt-deformed-rebars' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'high yield steel bar', public.normalize_taxonomy_alias_term('high yield steel bar'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'steel-iron-reinforcement' AND s.slug = 'tmt-deformed-rebars' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'stainless staircase railing', public.normalize_taxonomy_alias_term('stainless staircase railing'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'stainless-steel' AND s.slug = 'stainless-steel-handrail-tubes-rails' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'round stainless steel pipe', public.normalize_taxonomy_alias_term('round stainless steel pipe'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'stainless-steel' AND s.slug = 'stainless-steel-handrail-tubes-rails' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'square stainless tube', public.normalize_taxonomy_alias_term('square stainless tube'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'stainless-steel' AND s.slug = 'stainless-steel-handrail-tubes-rails' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '304 balcony rail', public.normalize_taxonomy_alias_term('304 balcony rail'), 'global', 'material_type', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'stainless-steel' AND s.slug = 'stainless-steel-handrail-tubes-rails' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'glass staircase balustrade', public.normalize_taxonomy_alias_term('glass staircase balustrade'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'stainless-steel' AND s.slug = 'complete-stainless-steel-handrail-balustrade-systems' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'stainless glass railing', public.normalize_taxonomy_alias_term('stainless glass railing'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'stainless-steel' AND s.slug = 'complete-stainless-steel-handrail-balustrade-systems' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'frameless glass stair rail', public.normalize_taxonomy_alias_term('frameless glass stair rail'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'stainless-steel' AND s.slug = 'complete-stainless-steel-handrail-balustrade-systems' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'emulsion paint', public.normalize_taxonomy_alias_term('emulsion paint'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'paints' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'texcote textured paint', public.normalize_taxonomy_alias_term('texcote textured paint'), 'ng', 'trade_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'paints' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'dulux berger satin', public.normalize_taxonomy_alias_term('dulux berger satin'), 'ng', 'trade_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'paints' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'weatherguard facade paint', public.normalize_taxonomy_alias_term('weatherguard facade paint'), 'ng', 'trade_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'paints' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'pop screeding putty', public.normalize_taxonomy_alias_term('pop screeding putty'), 'ng', 'local_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'paints' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'marine plywood', public.normalize_taxonomy_alias_term('marine plywood'), 'global', 'material_type', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'timber-boards' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'hdf mdf glossy board', public.normalize_taxonomy_alias_term('hdf mdf glossy board'), 'ng', 'local_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'timber-boards' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'cabinet edge tape', public.normalize_taxonomy_alias_term('cabinet edge tape'), 'ng', 'local_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'timber-boards' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, '2x4 hardwood timber', public.normalize_taxonomy_alias_term('2x4 hardwood timber'), 'ng', 'local_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'timber-boards' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'tabletop gas cooker', public.normalize_taxonomy_alias_term('tabletop gas cooker'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'built-in-kitchen-appliances' AND s.slug = 'built-in-hobs' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'built in 4 burner gas hob', public.normalize_taxonomy_alias_term('built in 4 burner gas hob'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'built-in-kitchen-appliances' AND s.slug = 'built-in-hobs' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'induction cooktop', public.normalize_taxonomy_alias_term('induction cooktop'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'built-in-kitchen-appliances' AND s.slug = 'built-in-hobs' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'kitchen heat extractor', public.normalize_taxonomy_alias_term('kitchen heat extractor'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'built-in-kitchen-appliances' AND s.slug = 'range-hoods-extractors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'smoke extractor hood', public.normalize_taxonomy_alias_term('smoke extractor hood'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'built-in-kitchen-appliances' AND s.slug = 'range-hoods-extractors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'chimney cooker hood', public.normalize_taxonomy_alias_term('chimney cooker hood'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Building Materials' AND c.slug = 'built-in-kitchen-appliances' AND s.slug = 'range-hoods-extractors' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'sitting room settee', public.normalize_taxonomy_alias_term('sitting room settee'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'sofas-sectional-seating' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'l shaped sofa', public.normalize_taxonomy_alias_term('l shaped sofa'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'sofas-sectional-seating' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'chesterfield sofa', public.normalize_taxonomy_alias_term('chesterfield sofa'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'sofas-sectional-seating' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'couch', public.normalize_taxonomy_alias_term('couch'), 'us', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'sofas-sectional-seating' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'center table', public.normalize_taxonomy_alias_term('center table'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'coffee-centre-tables' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'marble center table', public.normalize_taxonomy_alias_term('marble center table'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'coffee-centre-tables' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'coffee table', public.normalize_taxonomy_alias_term('coffee table'), 'global', 'canonical', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'coffee-centre-tables' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'tv stand', public.normalize_taxonomy_alias_term('tv stand'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'tv-media-consoles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'floating tv console', public.normalize_taxonomy_alias_term('floating tv console'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'tv-media-consoles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'carbon slate tv wall', public.normalize_taxonomy_alias_term('carbon slate tv wall'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'tv-media-consoles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'media console', public.normalize_taxonomy_alias_term('media console'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'living-room-furniture' AND s.slug = 'tv-media-consoles' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'orthopedic mattress', public.normalize_taxonomy_alias_term('orthopedic mattress'), 'us', 'spelling_variant', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'bedroom-furniture' AND s.slug = 'orthopaedic-mattresses' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '6x6 orthopaedic foam', public.normalize_taxonomy_alias_term('6x6 orthopaedic foam'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'bedroom-furniture' AND s.slug = 'orthopaedic-mattresses' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '4.5x6 bed foam', public.normalize_taxonomy_alias_term('4.5x6 bed foam'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'bedroom-furniture' AND s.slug = 'orthopaedic-mattresses' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'mouka vitafoam style mattress', public.normalize_taxonomy_alias_term('mouka vitafoam style mattress'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'bedroom-furniture' AND s.slug = 'orthopaedic-mattresses' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'memory foam mattress', public.normalize_taxonomy_alias_term('memory foam mattress'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'bedroom-furniture' AND s.slug = 'orthopaedic-mattresses' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'uv marble sheet', public.normalize_taxonomy_alias_term('uv marble sheet'), 'ng', 'trade_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'decorative-wall-materials' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'carbon slate board', public.normalize_taxonomy_alias_term('carbon slate board'), 'ng', 'trade_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'decorative-wall-materials' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, '3d wall panel', public.normalize_taxonomy_alias_term('3d wall panel'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'decorative-wall-materials' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'wpc fluted panel', public.normalize_taxonomy_alias_term('wpc fluted panel'), 'global', 'trade_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'decorative-wall-materials' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'ps fluted wall cladding', public.normalize_taxonomy_alias_term('ps fluted wall cladding'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'decorative-wall-materials' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, '3d wallpaper', public.normalize_taxonomy_alias_term('3d wallpaper'), 'ng', 'local_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'wallpapers-wall-coverings' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'self adhesive peel and stick wallpaper', public.normalize_taxonomy_alias_term('self adhesive peel and stick wallpaper'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'wallpapers-wall-coverings' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'korean wallpaper roll', public.normalize_taxonomy_alias_term('korean wallpaper roll'), 'ng', 'trade_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'wallpapers-wall-coverings' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'spc vinyl flooring', public.normalize_taxonomy_alias_term('spc vinyl flooring'), 'global', 'trade_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'flooring-floor-finishes' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'click lock wooden floor', public.normalize_taxonomy_alias_term('click lock wooden floor'), 'ng', 'local_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'flooring-floor-finishes' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'laminate parquet floor', public.normalize_taxonomy_alias_term('laminate parquet floor'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'flooring-floor-finishes' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'eyelet blackout curtain', public.normalize_taxonomy_alias_term('eyelet blackout curtain'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'windows-curtains-blinds' AND s.slug = 'blackout-curtains' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'thermal room darkening drapes', public.normalize_taxonomy_alias_term('thermal room darkening drapes'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'windows-curtains-blinds' AND s.slug = 'blackout-curtains' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'sitting room curtain', public.normalize_taxonomy_alias_term('sitting room curtain'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'windows-curtains-blinds' AND s.slug = 'blackout-curtains' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'day and night window blind', public.normalize_taxonomy_alias_term('day and night window blind'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'windows-curtains-blinds' AND s.slug = 'window-blinds' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'zebra roller blind', public.normalize_taxonomy_alias_term('zebra roller blind'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'windows-curtains-blinds' AND s.slug = 'window-blinds' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'venetian slats blind', public.normalize_taxonomy_alias_term('venetian slats blind'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'windows-curtains-blinds' AND s.slug = 'window-blinds' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'complete bedsheet and duvet set', public.normalize_taxonomy_alias_term('complete bedsheet and duvet set'), 'ng', 'local_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'bedding-bed-linen' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'american polish duvet cover', public.normalize_taxonomy_alias_term('american polish duvet cover'), 'ng', 'trade_name', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'bedding-bed-linen' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, '100 percent cotton bedlinen', public.normalize_taxonomy_alias_term('100 percent cotton bedlinen'), 'global', 'material_type', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'bedding-bed-linen' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'category', eid, 'king size comforter', public.normalize_taxonomy_alias_term('king size comforter'), 'global', 'synonym', true
FROM (SELECT (SELECT c.id FROM public.categories c JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Furniture & Home Decor' AND c.slug = 'bedding-bed-linen' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'senator suit', public.normalize_taxonomy_alias_term('senator suit'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'mens-clothing' AND s.slug = 'kaftans-agbada' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'tailored senator wear', public.normalize_taxonomy_alias_term('tailored senator wear'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'mens-clothing' AND s.slug = 'kaftans-agbada' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'kaftan native wear', public.normalize_taxonomy_alias_term('kaftan native wear'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'mens-clothing' AND s.slug = 'kaftans-agbada' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'grand agbada 3 piece', public.normalize_taxonomy_alias_term('grand agbada 3 piece'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'mens-clothing' AND s.slug = 'kaftans-agbada' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'babanriga', public.normalize_taxonomy_alias_term('babanriga'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'mens-clothing' AND s.slug = 'kaftans-agbada' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'bubu gown', public.normalize_taxonomy_alias_term('bubu gown'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'womens-clothing' AND s.slug = 'ankara-dresses' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'ankara boubou', public.normalize_taxonomy_alias_term('ankara boubou'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'womens-clothing' AND s.slug = 'ankara-dresses' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'aso ebi dress', public.normalize_taxonomy_alias_term('aso ebi dress'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'womens-clothing' AND s.slug = 'ankara-dresses' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'ready to wear native gown', public.normalize_taxonomy_alias_term('ready to wear native gown'), 'ng', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'womens-clothing' AND s.slug = 'ankara-dresses' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'auto gele', public.normalize_taxonomy_alias_term('auto gele'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'womens-clothing' AND s.slug = 'gele-headties-fascinators' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'pre tied headtie', public.normalize_taxonomy_alias_term('pre tied headtie'), 'ng', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'womens-clothing' AND s.slug = 'gele-headties-fascinators' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'bridal aso oke gele', public.normalize_taxonomy_alias_term('bridal aso oke gele'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'womens-clothing' AND s.slug = 'gele-headties-fascinators' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'vlisco hollandais', public.normalize_taxonomy_alias_term('vlisco hollandais'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'fabrics' AND s.slug = 'ankara-prints' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '6 yards wax print', public.normalize_taxonomy_alias_term('6 yards wax print'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'fabrics' AND s.slug = 'ankara-prints' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'super wax ankara', public.normalize_taxonomy_alias_term('super wax ankara'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'fabrics' AND s.slug = 'ankara-prints' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'cord lace', public.normalize_taxonomy_alias_term('cord lace'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'fabrics' AND s.slug = 'swiss-voile-laces' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'guipure sequence lace', public.normalize_taxonomy_alias_term('guipure sequence lace'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'fabrics' AND s.slug = 'swiss-voile-laces' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '5 yards dry lace', public.normalize_taxonomy_alias_term('5 yards dry lace'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'fabrics' AND s.slug = 'swiss-voile-laces' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'bone straight wig', public.normalize_taxonomy_alias_term('bone straight wig'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'wigs-hair-extensions' AND s.slug = 'human-hair-wigs' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'super double drawn wig', public.normalize_taxonomy_alias_term('super double drawn wig'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'wigs-hair-extensions' AND s.slug = 'human-hair-wigs' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'virgin human hair', public.normalize_taxonomy_alias_term('virgin human hair'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'wigs-hair-extensions' AND s.slug = 'human-hair-wigs' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'hd lace frontal wig', public.normalize_taxonomy_alias_term('hd lace frontal wig'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'wigs-hair-extensions' AND s.slug = 'lace-front-full-lace-wigs' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'transparent closure wig', public.normalize_taxonomy_alias_term('transparent closure wig'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'wigs-hair-extensions' AND s.slug = 'lace-front-full-lace-wigs' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '360 lace wig', public.normalize_taxonomy_alias_term('360 lace wig'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'wigs-hair-extensions' AND s.slug = 'lace-front-full-lace-wigs' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'pam slippers', public.normalize_taxonomy_alias_term('pam slippers'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'shoes' AND s.slug = 'traditional-leather-slippers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'palm leather slippers', public.normalize_taxonomy_alias_term('palm leather slippers'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'shoes' AND s.slug = 'traditional-leather-slippers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'half shoe babouche', public.normalize_taxonomy_alias_term('half shoe babouche'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'shoes' AND s.slug = 'traditional-leather-slippers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'travelling box', public.normalize_taxonomy_alias_term('travelling box'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'bags-leather-goods' AND s.slug = 'travel-luggage' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '3 piece luggage set', public.normalize_taxonomy_alias_term('3 piece luggage set'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'bags-leather-goods' AND s.slug = 'travel-luggage' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'spinner trolley suitcase', public.normalize_taxonomy_alias_term('spinner trolley suitcase'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Fashion & Apparel' AND c.slug = 'bags-leather-goods' AND s.slug = 'travel-luggage' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'uk used iphone', public.normalize_taxonomy_alias_term('uk used iphone'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phones' AND s.slug = 'flagship-smartphones' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'brand new iphone pro max', public.normalize_taxonomy_alias_term('brand new iphone pro max'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phones' AND s.slug = 'flagship-smartphones' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'samsung galaxy ultra', public.normalize_taxonomy_alias_term('samsung galaxy ultra'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phones' AND s.slug = 'flagship-smartphones' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'tokunbo smartphone', public.normalize_taxonomy_alias_term('tokunbo smartphone'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phones' AND s.slug = 'flagship-smartphones' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'redmi xiaomi phone', public.normalize_taxonomy_alias_term('redmi xiaomi phone'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phones' AND s.slug = 'mid-range-budget-smartphones' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'tecno camon spark', public.normalize_taxonomy_alias_term('tecno camon spark'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phones' AND s.slug = 'mid-range-budget-smartphones' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'infinix hot note', public.normalize_taxonomy_alias_term('infinix hot note'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phones' AND s.slug = 'mid-range-budget-smartphones' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'affordable android smartphone', public.normalize_taxonomy_alias_term('affordable android smartphone'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phones' AND s.slug = 'mid-range-budget-smartphones' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'portable solar generator', public.normalize_taxonomy_alias_term('portable solar generator'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phone-accessories' AND s.slug = 'power-stations-ups-stabilizers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'ecoflow bluetti power station', public.normalize_taxonomy_alias_term('ecoflow bluetti power station'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phone-accessories' AND s.slug = 'power-stations-ups-stabilizers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'router mini ups', public.normalize_taxonomy_alias_term('router mini ups'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phone-accessories' AND s.slug = 'power-stations-ups-stabilizers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'avr voltage stabilizer', public.normalize_taxonomy_alias_term('avr voltage stabilizer'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phone-accessories' AND s.slug = 'power-stations-ups-stabilizers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'oraimo 27000mah power bank', public.normalize_taxonomy_alias_term('oraimo 27000mah power bank'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phone-accessories' AND s.slug = 'heavy-power-banks' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'fast charging powerbank', public.normalize_taxonomy_alias_term('fast charging powerbank'), 'global', 'spelling_variant', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'phone-accessories' AND s.slug = 'heavy-power-banks' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'home theater system', public.normalize_taxonomy_alias_term('home theater system'), 'us', 'spelling_variant', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'tvs-home-audio' AND s.slug = 'home-theatre-speakers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'home titer', public.normalize_taxonomy_alias_term('home titer'), 'ng', 'spelling_variant', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'tvs-home-audio' AND s.slug = 'home-theatre-speakers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'zealot bluetooth speaker', public.normalize_taxonomy_alias_term('zealot bluetooth speaker'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'tvs-home-audio' AND s.slug = 'home-theatre-speakers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'jbl party speaker', public.normalize_taxonomy_alias_term('jbl party speaker'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'tvs-home-audio' AND s.slug = 'home-theatre-speakers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'solar rechargeable fan', public.normalize_taxonomy_alias_term('solar rechargeable fan'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'home-appliances' AND s.slug = 'fans-ventilation' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'ac dc standing fan', public.normalize_taxonomy_alias_term('ac dc standing fan'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'home-appliances' AND s.slug = 'fans-ventilation' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'ox standing fan', public.normalize_taxonomy_alias_term('ox standing fan'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'home-appliances' AND s.slug = 'fans-ventilation' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'chest deep freezer', public.normalize_taxonomy_alias_term('chest deep freezer'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'home-appliances' AND s.slug = 'refrigerators-freezers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'thermocool hisense fridge', public.normalize_taxonomy_alias_term('thermocool hisense fridge'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'home-appliances' AND s.slug = 'refrigerators-freezers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'double door refrigerator', public.normalize_taxonomy_alias_term('double door refrigerator'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'home-appliances' AND s.slug = 'refrigerators-freezers' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'starlink standard kit', public.normalize_taxonomy_alias_term('starlink standard kit'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'computer-accessories' AND s.slug = 'networking-routers-switches' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '4g 5g pocket mifi', public.normalize_taxonomy_alias_term('4g 5g pocket mifi'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'computer-accessories' AND s.slug = 'networking-routers-switches' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'mtn airtel 5g router', public.normalize_taxonomy_alias_term('mtn airtel 5g router'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'computer-accessories' AND s.slug = 'networking-routers-switches' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'wifi mesh router', public.normalize_taxonomy_alias_term('wifi mesh router'), 'global', 'synonym', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'computer-accessories' AND s.slug = 'networking-routers-switches' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'uk used laptop', public.normalize_taxonomy_alias_term('uk used laptop'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'computers-laptops' AND s.slug = 'business-laptops' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'hp elitebook dell latitude', public.normalize_taxonomy_alias_term('hp elitebook dell latitude'), 'ng', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'computers-laptops' AND s.slug = 'business-laptops' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'macbook pro air', public.normalize_taxonomy_alias_term('macbook pro air'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'computers-laptops' AND s.slug = 'business-laptops' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'lenovo thinkpad', public.normalize_taxonomy_alias_term('lenovo thinkpad'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'computers-laptops' AND s.slug = 'business-laptops' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'solar cctv camera', public.normalize_taxonomy_alias_term('solar cctv camera'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'cameras-photography' AND s.slug = 'cctv-surveillance-cameras' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, 'hikvision dahua nvr kit', public.normalize_taxonomy_alias_term('hikvision dahua nvr kit'), 'global', 'trade_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'cameras-photography' AND s.slug = 'cctv-surveillance-cameras' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;
INSERT INTO public.catalogue_taxonomy_aliases (entity_type, entity_id, term, normalized_term, locale, term_type, is_active)
SELECT 'subcategory', eid, '4g sim security camera', public.normalize_taxonomy_alias_term('4g sim security camera'), 'ng', 'local_name', true
FROM (SELECT (SELECT s.id FROM public.subcategories s JOIN public.categories c ON c.id = s.category_id JOIN public.niches n ON n.id = c.niche_id WHERE n.name = 'Electronics & Gadgets' AND c.slug = 'cameras-photography' AND s.slug = 'cctv-surveillance-cameras' LIMIT 1) AS eid) q WHERE q.eid IS NOT NULL
ON CONFLICT (entity_type, entity_id, normalized_term) DO UPDATE SET locale = EXCLUDED.locale, term_type = EXCLUDED.term_type, is_active = true;

-- === 3. REFINE & EXPAND QUERY-SIDE SEARCH SYNONYMS ===
DELETE FROM public.search_synonyms WHERE term IN ('electrical', 'tiles', 'tile', 'doors', 'marble', 'granite');
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('toilet', ARRAY['water closet', 'wc', 'commode', 'smart toilet', 'bidet', 'toilet bowl', 'sanitary ware'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('wc', ARRAY['water closet', 'toilet', 'commode', 'cistern', 'toilet bowl'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('commode', ARRAY['water closet', 'toilet', 'wc', 'toilet bowl'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('lavatory', ARRAY['water closet', 'toilet', 'wash hand basin', 'washbasin'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('bidet', ARRAY['shattaf', 'bidet sprayer', 'smart toilet', 'wc', 'toilet'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('shattaf', ARRAY['bidet sprayer', 'toilet spray', 'hand spray', 'bidet'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('wash hand basin', ARRAY['washbasin', 'wash basin', 'hand basin', 'pedestal basin', 'countertop basin', 'vanity basin'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('washbasin', ARRAY['wash hand basin', 'wash basin', 'pedestal basin', 'countertop basin', 'vanity basin'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('basins', ARRAY['wash hand basin', 'washbasin', 'wash basin', 'countertop basin', 'pedestal basin'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('basin', ARRAY['wash hand basin', 'washbasin', 'wash basin', 'countertop basin', 'pedestal basin'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('sink', ARRAY['kitchen sink', 'workstation sink', 'nano sink', 'double bowl sink', 'single bowl sink'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('kitchen sink', ARRAY['workstation sink', 'nano sink', 'double bowl sink', 'single bowl sink', 'stainless sink'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('faucet', ARRAY['tap', 'mixer tap', 'basin mixer', 'kitchen mixer', 'water tap'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('tap', ARRAY['faucet', 'mixer tap', 'basin mixer', 'pillar tap', 'water tap'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('mixer', ARRAY['mixer tap', 'faucet', 'basin mixer', 'kitchen mixer', 'shower mixer'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('jacuzzi', ARRAY['whirlpool bathtub', 'spa bath', 'freestanding bathtub', 'bathtub'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('bathtub', ARRAY['freestanding tub', 'jacuzzi', 'whirlpool bath', 'soaking tub'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('turkey door', ARRAY['turkish security door', 'armored door', 'armoured door', 'bulletproof door', 'security door', 'steel door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('turkish door', ARRAY['turkish security door', 'turkey door', 'armored door', 'bulletproof door', 'security door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('armored door', ARRAY['armoured door', 'security door', 'turkish security door', 'turkey door', 'bulletproof door', 'steel security door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('armoured door', ARRAY['armored door', 'security door', 'turkish security door', 'turkey door', 'bulletproof door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('cast door', ARRAY['caster security door', 'cast aluminum door', 'heavy security door', 'israeli security door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('caster door', ARRAY['cast door', 'cast aluminum door', 'security door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('israel door', ARRAY['israeli security door', 'armored door', 'cast security door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('israeli door', ARRAY['israeli security door', 'israel door', 'armored door', 'cast security door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('security door', ARRAY['armored door', 'armoured door', 'turkish security door', 'israeli security door', 'steel door', 'bulletproof door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('pivot door', ARRAY['luxury entrance door', 'double pivot door', 'architectural pivot door', 'entrance door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('flush door', ARRAY['interior door', 'hdf door', 'mdf door', 'panel door', 'room door', 'wooden door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('wpc door', ARRAY['waterproof door', 'wood plastic composite door', 'flush interior door', 'room door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('king and queen door', ARRAY['double leaf door', '1.5 leaf door', 'mother and child door', 'double door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('mother and child door', ARRAY['1.5 leaf door', 'double leaf door', 'king and queen door'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('smart lock', ARRAY['fingerprint door lock', 'biometric lock', 'digital door lock', 'keyless smart lock'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('tile', ARRAY['floor tiles', 'wall tiles', 'porcelain tile', 'ceramic tile', 'vitrified tile'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('tiles', ARRAY['floor tiles', 'wall tiles', 'porcelain tiles', 'ceramic tiles', 'vitrified tiles'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('porcelain', ARRAY['vitrified tile', 'glazed porcelain', 'full body porcelain', 'floor tiles'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('2x2', ARRAY['60x60', '60 x 60 cm', '600x600', 'floor tiles'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('60by60', ARRAY['60x60', '60 x 60 cm', '600x600', '2x2'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('60by120', ARRAY['60x120', '60 x 120 cm', '600x1200'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('30by60', ARRAY['30x60', '30 x 60 cm', '300x600'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('interlocking', ARRAY['interlocking paving stone', 'cobblestone paver', 'kerb stone', 'paving stone'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('pop', ARRAY['plaster of paris', 'gypsum board', 'pop ceiling', 'gypsum powder', 'pop cornice', 'screeding'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('tile gum', ARRAY['tile adhesive', 'tile cement', 'ceramic adhesive', 'tile grout'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('metrotile', ARRAY['stone coated roof', 'stone coated roofing', 'gerard roof', 'bond shingle'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('stone coated', ARRAY['metrotile', 'gerard roofing', 'stone coated metal tile', 'shingle roof'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('aluzinc', ARRAY['galvalume', 'galvanized roofing sheet', 'longspan sheet', 'corrugated roof'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('longspan', ARRAY['aluminium roofing sheet', 'aluminum longspan', 'step tile', 'roofing coil'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('rebar', ARRAY['iron rod', 'tmt bar', 'reinforcement bar', 'deformed bar', 'y12', 'y16'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('iron rod', ARRAY['tmt deformed rebar', 'reinforcement bar', 'rebar', 'steel rod'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('stainless handrail', ARRAY['staircase railing', 'glass balustrade', 'balustrade rail', 'stainless pipe', 'staircase pipe'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('balustrade', ARRAY['staircase railing', 'stainless handrail', 'glass railing', 'handrail post'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('texcote', ARRAY['textured paint', 'stucco paint', 'exterior weatherguard', 'textured coating'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('weatherguard', ARRAY['exterior emulsion', 'weatherproof paint', 'facade paint', 'acrylic paint'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('ppr', ARRAY['ppr pipe', 'hot and cold water pipe', 'fusion pipe', 'ppr fitting'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('swa cable', ARRAY['armoured cable', 'underground power cable', 'armored wire'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('db box', ARRAY['distribution board', 'consumer unit', 'breaker panel', 'mcb box'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('sandcrete', ARRAY['hollow block', '9 inch block', '6 inch block', 'cement block', 'concrete block'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('marine board', ARRAY['marine plywood', 'waterproof plywood', 'plywood sheet', 'hdf board'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('settee', ARRAY['sofa', 'couch', 'sectional sofa', 'living room sofa', 'l shaped sofa'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('couch', ARRAY['sofa', 'settee', 'sectional', 'lounge chair'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('center table', ARRAY['coffee table', 'centre table', 'living room table'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('centre table', ARRAY['coffee table', 'center table', 'living room table'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('tv stand', ARRAY['tv console', 'media wall', 'entertainment unit', 'tv cabinet'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('orthopaedic', ARRAY['orthopedic', 'orthopaedic mattress', 'high density foam', 'mouka', 'vitafoam'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('orthopedic', ARRAY['orthopaedic', 'orthopaedic mattress', 'memory foam mattress', 'pocket spring'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('6x6 mattress', ARRAY['king size mattress', '180x200 mattress', 'orthopaedic mattress'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('4.5x6 mattress', ARRAY['double mattress', 'semi double mattress', 'orthopaedic mattress'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('duvet', ARRAY['comforter', 'quilt', 'bedspread', 'duvet cover'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('comforter', ARRAY['duvet', 'bed cover', 'quilt', 'bedding set'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('uv marble', ARRAY['marble sheet', 'pvc marble', 'carbon slate', 'wall panel'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('carbon slate', ARRAY['bamboo charcoal board', 'uv marble sheet', 'decorative wall panel'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('fluted panel', ARRAY['wpc wall panel', 'wood slat panel', 'acoustic slat wall', 'pvc wall panel'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('spc flooring', ARRAY['click lock vinyl', 'waterproof vinyl plank', 'lvt flooring', 'laminate wood floor'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('blackout curtain', ARRAY['thermal curtain', 'eyelet curtain', 'dim out drape', 'room darkening curtain'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('zebra blind', ARRAY['day and night blind', 'roller blind', 'window blind'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('non stick pot', ARRAY['granite cookware', 'ceramic pot set', 'cookware set', 'cooking pots'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('senator', ARRAY['senator wear', 'kaftan', 'caftan', 'tailored native suit', 'nigerian native attire'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('kaftan', ARRAY['senator wear', 'caftan', 'mens native wear', 'agbada'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('agbada', ARRAY['grand agbada', 'babanriga', '3 piece native wear', 'kaftan'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('bubu', ARRAY['boubou gown', 'iro and buba', 'ankara gown', 'kaftan dress'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('boubou', ARRAY['bubu gown', 'kaftan dress', 'maxidress', 'abayas'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('aso oke', ARRAY['aso-oke', 'ashoke', 'handwoven native textile', 'gele and ipele', 'fila cap'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('ashoke', ARRAY['aso oke', 'aso-oke', 'gele', 'ipele', 'fila'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('gele', ARRAY['auto gele', 'pre-tied headtie', 'aso oke headtie', 'bridal headgear'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('ankara', ARRAY['african wax print', 'hollandais', 'vlisco', 'cotton wax fabric'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('bone straight', ARRAY['virgin human hair', 'super double drawn', 'straight human hair wig'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('frontal wig', ARRAY['lace front wig', 'hd lace wig', '360 lace wig', 'closure wig'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('pam slippers', ARRAY['palm slippers', 'leather slides', 'mens leather slippers', 'babouche'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('travel box', ARRAY['travelling box', 'spinner suitcase', 'hardside luggage', 'trolley suitcase'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('tokunbo', ARRAY['uk used', 'foreign used', 'london used', 'refurbished'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('uk used', ARRAY['foreign used', 'london used', 'tokunbo', 'certified pre owned'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('london used', ARRAY['uk used', 'foreign used', 'tokunbo'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('home titer', ARRAY['home theatre', 'home theater', 'soundbar', 'bluetooth speaker', 'surround sound'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('home theatre', ARRAY['home theater', 'home titer', 'soundbar', 'surround speaker system'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('home theater', ARRAY['home theatre', 'home titer', 'soundbar', 'surround speaker system'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('airpods', ARRAY['earbuds', 'tws earbuds', 'wireless earphones', 'bluetooth earbuds'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('earpods', ARRAY['earbuds', 'airpods', 'tws wireless earbuds', 'bluetooth earphones'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('mifi', ARRAY['pocket wifi', '4g router', '5g modem', 'portable modem'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('starlink', ARRAY['satellite internet kit', 'starlink router', 'broadband kit'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('power station', ARRAY['portable lithium power station', 'solar generator', 'ecoflow', 'bluetti', 'lifepo4 backup'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('mini ups', ARRAY['router ups', 'dc backup battery', 'wifi backup ups'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('stabilizer', ARRAY['automatic voltage regulator', 'avr stabilizer', 'surge protector'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('deep freezer', ARRAY['chest freezer', 'upright freezer', 'commercial freezer'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('inverter ac', ARRAY['split air conditioner', 'energy saving ac', 'dc inverter cooling'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('rechargeable fan', ARRAY['solar fan', 'ac dc standing fan', 'battery fan'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;
INSERT INTO public.search_synonyms (term, expansions)
VALUES ('cctv', ARRAY['security camera', 'surveillance camera', 'ip camera', 'nvr', 'dvr', 'solar camera'])
ON CONFLICT (term) DO UPDATE SET expansions = EXCLUDED.expansions;

-- === 4. INTEGRATE TAXONOMY ALIASES INTO catalogue_search_enrichment() ===
CREATE OR REPLACE FUNCTION public.catalogue_search_enrichment()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  v_cat_family text;
  v_prod_family text;
  v_store_slug text;
  v_cat_slug text;
  v_sub_slug text;
  v_dims text;
  v_aliases text;
BEGIN
  IF TG_OP = 'UPDATE' AND (
    coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
    OR coalesce(current_setting('app.in_media_touch', true), '') = 'true'
    OR coalesce(current_setting('app.in_atomic_listing_save', true), '') = 'true'
  ) THEN
    RETURN NEW;
  END IF;

  SELECT name INTO v_cat_family FROM public.catalogue_families WHERE id = NEW.catalogue_family_id;
  SELECT name INTO v_prod_family FROM public.product_families WHERE id = NEW.family_id;
  SELECT slug INTO v_store_slug FROM public.storefronts WHERE seller_id = NEW.seller_id;
  SELECT slug INTO v_cat_slug FROM public.categories WHERE id = NEW.category_id;
  IF NEW.subcategory_id IS NOT NULL THEN
    SELECT slug INTO v_sub_slug FROM public.subcategories WHERE id = NEW.subcategory_id;
  END IF;

  v_aliases := public.resolve_catalogue_entity_aliases(NEW.category_id, NEW.subcategory_id, NEW.catalogue_family_id);
  v_dims := public.extract_normalized_dimensions(concat_ws(' ', NEW.title, NEW.description, NEW.search_text));

  NEW.search_text := lower(concat_ws(
    ' ',
    NEW.search_text,
    NEW.description,
    v_cat_family,
    v_prod_family,
    v_aliases,
    v_store_slug,
    replace(coalesce(v_store_slug, ''), '-', ' '),
    replace(coalesce(v_cat_slug, ''), '-', ' '),
    replace(coalesce(v_sub_slug, ''), '-', ' '),
    NEW.origin_country,
    array_to_string(NEW.ships_to, ' '),
    v_dims
  ));

  NEW.search_tsv := NEW.search_tsv
    || setweight(to_tsvector('simple', coalesce(v_dims, '')), 'A')
    || setweight(to_tsvector('english', concat_ws(' ', v_cat_family, v_prod_family, replace(coalesce(v_store_slug, ''), '-', ' '))), 'B')
    || setweight(to_tsvector('english', coalesce(v_aliases, '')), 'C')
    || setweight(to_tsvector('simple', concat_ws(' ', NEW.description, NEW.origin_country, array_to_string(NEW.ships_to, ' '))), 'D');

  RETURN NEW;
END;
$function$;

-- === 5. UPDATE expand_search_query() FOR PRECISION & ENTITY ALIAS RESOLUTION ===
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

-- === 6. ALIGN listings_guard() REQUIRED ATTRIBUTE INHERITANCE WITH applicableAttributes() ===
CREATE OR REPLACE FUNCTION public.listings_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  s public.sellers;
  admin boolean := public.is_admin() OR auth.uid() IS NULL;
  cat_niche uuid; cat_name text; sub_name text; niche_name text; store_name text; st_city text; st_state text;
  missing text; img_count int; attrs_txt text;
  becoming_published boolean;
BEGIN
  IF tg_op = 'UPDATE'
     AND (
       coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
       OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
     )
     AND new.status = old.status
     AND new.title = old.title
     AND new.seller_id = old.seller_id THEN
    RETURN new;
  END IF;

  IF tg_op = 'UPDATE'
     AND coalesce(current_setting('app.in_media_touch', true), '') = 'true'
     AND new.status = old.status
     AND new.title = old.title
     AND new.seller_id = old.seller_id THEN
    SELECT count(*) INTO img_count FROM public.listing_media WHERE listing_id = new.id;
    new.quality_score := least(
      10,
      (CASE WHEN char_length(coalesce(new.description, '')) >= 80 THEN 3 ELSE 0 END)
      + least(img_count, 4)
      + (CASE WHEN EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.listing_id = new.id) THEN 3 ELSE 0 END)
    );
    new.updated_at := now();
    RETURN new;
  END IF;

  IF tg_op = 'UPDATE'
     AND NOT admin
     AND coalesce(current_setting('app.in_quota_reconciliation', true), '') <> 'true'
     AND coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true'
     AND (
       new.quota_paused_at IS DISTINCT FROM old.quota_paused_at
       OR new.quota_pause_reason IS DISTINCT FROM old.quota_pause_reason
     ) THEN
    RAISE EXCEPTION 'FORBIDDEN: listing visibility state is system-managed.';
  END IF;

  SELECT * INTO s FROM public.sellers WHERE id = new.seller_id;
  IF s.id IS NULL THEN RAISE EXCEPTION 'INVALID_SELLER'; END IF;
  IF NOT admin AND s.owner_id <> auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN: not your listing'; END IF;
  IF tg_op = 'UPDATE' AND new.seller_id <> old.seller_id THEN RAISE EXCEPTION 'LOCKED: listing seller cannot change'; END IF;
  new.kind := s.mode;

  SELECT c.niche_id, c.name, n.name INTO cat_niche, cat_name, niche_name
  FROM public.categories c JOIN public.niches n ON n.id = c.niche_id
  WHERE c.id = new.category_id;
  IF cat_niche IS DISTINCT FROM s.niche_id THEN RAISE EXCEPTION 'CATEGORY_OUTSIDE_NICHE: category is not in your seller niche'; END IF;
  IF new.subcategory_id IS NOT NULL THEN
    SELECT name INTO sub_name FROM public.subcategories WHERE id = new.subcategory_id AND category_id = new.category_id;
    IF sub_name IS NULL THEN RAISE EXCEPTION 'SUBCATEGORY_MISMATCH: subcategory does not belong to category'; END IF;
  END IF;
  IF new.family_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.product_families WHERE id = new.family_id AND seller_id = new.seller_id) THEN
    RAISE EXCEPTION 'FAMILY_MISMATCH: family belongs to another seller';
  END IF;

  IF NOT admin THEN
    IF new.status = 'rejected' AND (tg_op = 'INSERT' OR old.status <> 'rejected') THEN RAISE EXCEPTION 'FORBIDDEN: only admins can reject'; END IF;
    IF tg_op = 'UPDATE' AND old.status = 'rejected' AND new.status = 'published' THEN RAISE EXCEPTION 'REJECTED: edit and resubmit as draft first'; END IF;
    IF tg_op = 'UPDATE' AND new.moderation_note IS DISTINCT FROM old.moderation_note THEN RAISE EXCEPTION 'FORBIDDEN: moderation note is admin-only'; END IF;
  END IF;

  IF tg_op = 'INSERT' AND (new.slug IS NULL OR new.slug = '') THEN
    new.slug := left(public.slugify(new.title), 80) || '-' || substr(replace(new.id::text,'-',''), 1, 6);
  END IF;

  SELECT display_name, city, state INTO store_name, st_city, st_state FROM public.storefronts WHERE seller_id = new.seller_id;
  new.city := coalesce(nullif(new.city,''), st_city);
  new.state := coalesce(nullif(new.state,''), st_state);

  becoming_published := new.status = 'published' AND (tg_op = 'INSERT' OR old.status <> 'published');

  IF new.status <> 'published' THEN
    new.quota_paused_at := NULL;
    new.quota_pause_reason := NULL;
  END IF;

  IF coalesce(current_setting('app.in_atomic_listing_save', true), '') = 'true' THEN
    new.updated_at := now();
    RETURN new;
  END IF;

  IF new.status = 'published' THEN
    IF tg_op = 'INSERT' THEN RAISE EXCEPTION 'PUBLISH_REQUIRES_DRAFT: save as draft and add media first'; END IF;
    IF s.status <> 'active' THEN RAISE EXCEPTION 'SELLER_SUSPENDED: seller is not active'; END IF;
    IF s.mode = 'product' AND new.price_ngn IS NULL THEN RAISE EXCEPTION 'MISSING_FIELDS: price'; END IF;
    IF (coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true')
       AND (becoming_published OR (auth.uid() IS NOT NULL AND (new.category_id IS DISTINCT FROM old.category_id OR new.subcategory_id IS DISTINCT FROM old.subcategory_id OR new.catalogue_family_id IS DISTINCT FROM old.catalogue_family_id))) THEN
      SELECT string_agg(a.key, ',' ORDER BY a.sort_order) INTO missing
        FROM public.attribute_definitions a
        WHERE a.is_required AND a.is_active
          AND (
            (new.catalogue_family_id IS NOT NULL AND a.family_id = new.catalogue_family_id AND (a.category_id IS NULL OR a.category_id = new.category_id))
            OR (
              a.family_id IS NULL
              AND a.category_id = new.category_id
              AND (a.subcategory_id IS NULL OR a.subcategory_id = new.subcategory_id)
              AND (
                new.catalogue_family_id IS NULL
                OR NOT EXISTS (
                  SELECT 1 FROM public.attribute_definitions ov
                  WHERE ov.family_id = new.catalogue_family_id AND ov.is_active AND ov.key = a.key
                )
              )
            )
          )
          AND NOT EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.listing_id = new.id AND v.attribute_id = a.id);
      IF missing IS NOT NULL THEN RAISE EXCEPTION 'MISSING_ATTRIBUTES: %', missing; END IF;
      IF NOT EXISTS (SELECT 1 FROM public.listing_media lm JOIN public.media_assets m ON m.id = lm.media_id WHERE lm.listing_id = new.id AND lm.role = 'primary' AND m.kind = 'image') THEN
        RAISE EXCEPTION 'MISSING_PRIMARY_IMAGE: a primary image is required';
      END IF;
    END IF;

    IF becoming_published THEN
      new.quota_paused_at := NULL;
      new.quota_pause_reason := NULL;
      new.published_at := coalesce(new.published_at, now());
      new.last_discovery_refresh_at := coalesce(new.last_discovery_refresh_at, new.published_at, now());
    END IF;
  END IF;

  IF new.last_discovery_refresh_at IS NULL THEN
    new.last_discovery_refresh_at := coalesce(new.published_at, new.created_at, now());
  END IF;

  SELECT string_agg(coalesce(v.value_text, v.value_number::text || coalesce(' ' || a.unit, ''), CASE WHEN v.value_bool THEN a.label END), ' ')
    INTO attrs_txt FROM public.listing_attribute_values v JOIN public.attribute_definitions a ON a.id = v.attribute_id WHERE v.listing_id = new.id;
  SELECT count(*) INTO img_count FROM public.listing_media WHERE listing_id = new.id;

  new.quality_score := least(10, (CASE WHEN char_length(new.description) >= 80 THEN 3 ELSE 0 END) + least(img_count, 4) + (CASE WHEN attrs_txt IS NOT NULL THEN 3 ELSE 0 END));
  new.search_text := lower(concat_ws(' ', new.title, cat_name, sub_name, niche_name, store_name, new.city, new.state, attrs_txt));
  new.search_tsv :=
      setweight(to_tsvector('english', coalesce(new.title,'')), 'A')
   || setweight(to_tsvector('english', concat_ws(' ', cat_name, sub_name, niche_name)), 'B')
   || setweight(to_tsvector('simple', coalesce(store_name,'')), 'B')
   || setweight(to_tsvector('english', concat_ws(' ', attrs_txt, new.city, new.state)), 'C')
   || setweight(to_tsvector('english', coalesce(new.description,'')), 'D');
  new.updated_at := now();

  IF tg_op = 'UPDATE' AND new.status <> old.status AND auth.uid() IS NOT NULL AND s.owner_id <> auth.uid() THEN
    PERFORM public.write_audit('listing.status', 'listing', new.id, jsonb_build_object('from', old.status, 'to', new.status, 'note', new.moderation_note));
  END IF;
  RETURN new;
END;
$function$;

-- === 7. SAFE RE-ENRICHMENT OF EXISTING LISTINGS WITH CANONICAL TAXONOMY ALIASES ===
UPDATE public.listings SET description = description;

COMMIT;