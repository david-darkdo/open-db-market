ALTER TABLE public.cities ADD COLUMN IF NOT EXISTS latitude numeric, ADD COLUMN IF NOT EXISTS longitude numeric;
ALTER TABLE public.storefronts ADD COLUMN IF NOT EXISTS address_line text;
ALTER TABLE public.listings ADD COLUMN IF NOT EXISTS address_line text;
CREATE UNIQUE INDEX IF NOT EXISTS regions_country_code_uidx ON public.regions(country_code, code);
CREATE UNIQUE INDEX IF NOT EXISTS cities_region_name_uidx ON public.cities(region_id, name);
CREATE INDEX IF NOT EXISTS idx_listings_seller_pub ON public.listings(seller_id, published_at DESC) WHERE status='published';

-- Nearest known city to device coordinates (device location is optional; nothing is stored unless the user saves)
CREATE OR REPLACE FUNCTION public.nearest_city(p_lat numeric, p_lng numeric)
RETURNS TABLE(city_id uuid, region_id uuid, country_code text, name text, km numeric)
LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT c.id, r.id, r.country_code, c.name,
    round((6371 * acos(least(1, cos(radians(p_lat))*cos(radians(c.latitude))*cos(radians(c.longitude)-radians(p_lng)) + sin(radians(p_lat))*sin(radians(c.latitude)))))::numeric, 1)
  FROM public.cities c JOIN public.regions r ON r.id=c.region_id
  WHERE c.latitude IS NOT NULL AND p_lat BETWEEN -90 AND 90 AND p_lng BETWEEN -180 AND 180
  ORDER BY 5 LIMIT 1
$$;
GRANT EXECUTE ON FUNCTION public.nearest_city(numeric,numeric) TO anon, authenticated;

-- Showroom navigation facets: categories/subcategories among a seller's published listings
CREATE OR REPLACE FUNCTION public.showroom_facets(p_seller uuid)
RETURNS TABLE(category_id uuid, category_name text, category_slug text, subcategory_id uuid, subcategory_name text, subcategory_slug text, listings bigint)
LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  SELECT c.id, c.name, c.slug, s.id, s.name, s.slug, count(*)
  FROM public.listings l JOIN public.categories c ON c.id=l.category_id LEFT JOIN public.subcategories s ON s.id=l.subcategory_id
  WHERE l.seller_id=p_seller AND l.status='published' AND public.seller_is_public(l.seller_id)
  GROUP BY c.id, c.name, c.slug, c.sort_order, s.id, s.name, s.slug, s.sort_order
  ORDER BY c.sort_order, c.name, s.sort_order NULLS FIRST, s.name
$$;
GRANT EXECUTE ON FUNCTION public.showroom_facets(uuid) TO anon, authenticated;