-- 0081: Cover geographic foreign keys and campaign-preference lookups.
CREATE INDEX IF NOT EXISTS geo_streets_locality_idx ON public.geo_streets(locality_id);
CREATE INDEX IF NOT EXISTS seller_locations_country_idx ON public.seller_locations(country_code);
CREATE INDEX IF NOT EXISTS seller_locations_region_idx ON public.seller_locations(region_id);
CREATE INDEX IF NOT EXISTS seller_locations_city_fk_idx ON public.seller_locations(city_id);
CREATE INDEX IF NOT EXISTS seller_locations_locality_idx ON public.seller_locations(locality_id);
CREATE INDEX IF NOT EXISTS seller_locations_street_idx ON public.seller_locations(street_id);

CREATE INDEX IF NOT EXISTS listing_locations_country_idx ON public.listing_locations(country_code);
CREATE INDEX IF NOT EXISTS listing_locations_region_fk_idx ON public.listing_locations(region_id);
CREATE INDEX IF NOT EXISTS listing_locations_locality_idx ON public.listing_locations(locality_id);
CREATE INDEX IF NOT EXISTS listing_locations_seller_location_idx ON public.listing_locations(seller_location_id);

CREATE INDEX IF NOT EXISTS service_locations_country_idx ON public.service_locations(country_code);
CREATE INDEX IF NOT EXISTS service_locations_region_fk_idx ON public.service_locations(region_id);
CREATE INDEX IF NOT EXISTS service_locations_locality_idx ON public.service_locations(locality_id);
CREATE INDEX IF NOT EXISTS service_locations_seller_location_idx ON public.service_locations(seller_location_id);

CREATE INDEX IF NOT EXISTS user_location_preferences_country_idx ON public.user_location_preferences(country_code);
CREATE INDEX IF NOT EXISTS user_location_preferences_region_idx ON public.user_location_preferences(region_id);
CREATE INDEX IF NOT EXISTS user_location_preferences_city_idx ON public.user_location_preferences(city_id);
CREATE INDEX IF NOT EXISTS user_location_preferences_locality_idx ON public.user_location_preferences(locality_id);

CREATE INDEX IF NOT EXISTS notification_preferences_region_idx ON public.notification_preferences(preferred_region_id);
CREATE INDEX IF NOT EXISTS notification_preferences_city_idx ON public.notification_preferences(preferred_city_id);
CREATE INDEX IF NOT EXISTS notification_preferences_locality_idx ON public.notification_preferences(preferred_locality_id);

CREATE INDEX IF NOT EXISTS listings_location_locality_idx ON public.listings(location_locality_id);
CREATE INDEX IF NOT EXISTS listings_seller_location_idx ON public.listings(seller_location_id);
CREATE INDEX IF NOT EXISTS services_region_idx ON public.services(region_id);
CREATE INDEX IF NOT EXISTS services_city_idx ON public.services(city_id);
CREATE INDEX IF NOT EXISTS services_locality_idx ON public.services(locality_id);
CREATE INDEX IF NOT EXISTS services_seller_location_idx ON public.services(seller_location_id);

CREATE INDEX IF NOT EXISTS push_campaigns_target_region_idx ON public.push_campaigns(target_region_id);
CREATE INDEX IF NOT EXISTS push_campaigns_target_city_idx ON public.push_campaigns(target_city_id);
CREATE INDEX IF NOT EXISTS push_campaigns_target_locality_idx ON public.push_campaigns(target_locality_id);