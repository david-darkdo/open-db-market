-- 0083: Store country-level Natural Earth reference geometry, extent and approximate label point.
ALTER TABLE public.countries
  ADD COLUMN IF NOT EXISTS bbox jsonb,
  ADD COLUMN IF NOT EXISTS boundary_geojson jsonb,
  ADD COLUMN IF NOT EXISTS boundary_source text,
  ADD COLUMN IF NOT EXISTS boundary_source_id text,
  ADD COLUMN IF NOT EXISTS boundary_updated_at timestamptz;
CREATE INDEX IF NOT EXISTS countries_boundary_source_idx ON public.countries(boundary_source,boundary_source_id);