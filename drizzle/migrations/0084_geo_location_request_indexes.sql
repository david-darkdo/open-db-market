-- 0084: Index geographic request queue parent and reviewer foreign keys.
CREATE INDEX IF NOT EXISTS geo_location_requests_requested_by_idx ON public.geo_location_requests(requested_by);
CREATE INDEX IF NOT EXISTS geo_location_requests_region_idx ON public.geo_location_requests(region_id);
CREATE INDEX IF NOT EXISTS geo_location_requests_city_idx ON public.geo_location_requests(city_id);
CREATE INDEX IF NOT EXISTS geo_location_requests_reviewed_by_idx ON public.geo_location_requests(reviewed_by);