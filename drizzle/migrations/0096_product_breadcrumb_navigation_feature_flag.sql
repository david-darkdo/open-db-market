-- Migration 0096: Dedicated Product Breadcrumb & Location Links Rollout Flag
-- Additive, non-destructive migration introducing ff_geo_product_breadcrumb_navigation
-- separate from the 7 existing ff_geo_* flags. Defaults OFF until tests and verification complete.

INSERT INTO public.app_settings (key, value, description)
VALUES (
  'ff_geo_product_breadcrumb_navigation',
  '{"enabled": false, "category_slugs": ["doors"]}'::jsonb,
  'Controls 6-step geographic product breadcrumb and independent location/country links under product location. Supports staged rollout via category_slugs.'
)
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public.get_public_feature_flags()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $$
  SELECT COALESCE(
    jsonb_object_agg(key, value),
    '{}'::jsonb
  )
  FROM public.app_settings
  WHERE key IN (
    'ff_geo_product_seo_titles',
    'ff_geo_location_seo_pages',
    'ff_geo_location_sitemaps',
    'ff_geo_local_first_feed',
    'ff_geo_location_search_v3',
    'ff_geo_map_v2',
    'ff_geo_seller_precision_pins',
    'ff_geo_product_breadcrumb_navigation',
    'geo_seo_eligibility_config'
  );
$$;

GRANT EXECUTE ON FUNCTION public.get_public_feature_flags() TO anon, authenticated;
