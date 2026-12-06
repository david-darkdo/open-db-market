-- 0075: Tighten access to geography helpers and remove a redundant spatial index.
DROP INDEX IF EXISTS public.cities_lat_lng_idx;
REVOKE ALL ON FUNCTION public.create_default_seller_location() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.inherit_listing_seller_location() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.inherit_service_seller_location() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.validate_marketplace_location_hierarchy() FROM PUBLIC,anon,authenticated;
DROP POLICY IF EXISTS seller_locations_owner_all ON public.seller_locations;
DROP POLICY IF EXISTS seller_locations_public_select ON public.seller_locations;
CREATE POLICY seller_locations_read ON public.seller_locations FOR SELECT TO anon,authenticated
USING((is_active AND is_public) OR EXISTS(SELECT 1 FROM public.sellers s WHERE s.id=seller_id AND s.owner_id=(select auth.uid())));
DROP POLICY IF EXISTS seller_locations_owner_insert ON public.seller_locations;
CREATE POLICY seller_locations_owner_insert ON public.seller_locations FOR INSERT TO authenticated WITH CHECK(EXISTS(SELECT 1 FROM public.sellers s WHERE s.id=seller_id AND s.owner_id=(select auth.uid())));
DROP POLICY IF EXISTS seller_locations_owner_update ON public.seller_locations;
CREATE POLICY seller_locations_owner_update ON public.seller_locations FOR UPDATE TO authenticated
USING(EXISTS(SELECT 1 FROM public.sellers s WHERE s.id=seller_id AND s.owner_id=(select auth.uid())))
WITH CHECK(EXISTS(SELECT 1 FROM public.sellers s WHERE s.id=seller_id AND s.owner_id=(select auth.uid())));
DROP POLICY IF EXISTS seller_locations_owner_delete ON public.seller_locations;
CREATE POLICY seller_locations_owner_delete ON public.seller_locations FOR DELETE TO authenticated USING(EXISTS(SELECT 1 FROM public.sellers s WHERE s.id=seller_id AND s.owner_id=(select auth.uid())));
DROP POLICY IF EXISTS geo_localities_public_select ON public.geo_localities;
DROP POLICY IF EXISTS geo_localities_admin_write ON public.geo_localities;
CREATE POLICY geo_localities_read ON public.geo_localities FOR SELECT TO anon,authenticated USING(is_active OR public.is_admin());
CREATE POLICY geo_localities_admin_insert ON public.geo_localities FOR INSERT TO authenticated WITH CHECK(public.is_admin());
CREATE POLICY geo_localities_admin_update ON public.geo_localities FOR UPDATE TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE POLICY geo_localities_admin_delete ON public.geo_localities FOR DELETE TO authenticated USING(public.is_admin());
DROP POLICY IF EXISTS geo_streets_public_select ON public.geo_streets;
DROP POLICY IF EXISTS geo_streets_admin_write ON public.geo_streets;
CREATE POLICY geo_streets_read ON public.geo_streets FOR SELECT TO anon,authenticated USING(true);
CREATE POLICY geo_streets_admin_insert ON public.geo_streets FOR INSERT TO authenticated WITH CHECK(public.is_admin());
CREATE POLICY geo_streets_admin_update ON public.geo_streets FOR UPDATE TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE POLICY geo_streets_admin_delete ON public.geo_streets FOR DELETE TO authenticated USING(public.is_admin());