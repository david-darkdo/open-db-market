CREATE TABLE public.catalogue_families (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), category_id uuid NOT NULL REFERENCES public.categories(id), subcategory_id uuid REFERENCES public.subcategories(id), name text NOT NULL, slug text NOT NULL, is_active boolean NOT NULL DEFAULT true, sort_order integer NOT NULL DEFAULT 0, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(category_id,slug)
);
GRANT SELECT ON public.catalogue_families TO anon,authenticated;
GRANT INSERT,UPDATE,DELETE ON public.catalogue_families TO authenticated;
GRANT ALL ON public.catalogue_families TO service_role;
ALTER TABLE public.catalogue_families ENABLE ROW LEVEL SECURITY;
CREATE POLICY catalogue_read ON public.catalogue_families FOR SELECT TO anon,authenticated USING(is_active OR public.is_admin());
CREATE POLICY catalogue_admin ON public.catalogue_families FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
ALTER TABLE public.listings ADD COLUMN catalogue_family_id uuid REFERENCES public.catalogue_families(id);
COMMENT ON COLUMN public.listings.family_id IS 'Legacy seller collection; preserved. New catalogue assignment uses catalogue_family_id.';
ALTER TABLE public.storefronts ADD COLUMN avatar_media_id uuid REFERENCES public.media_assets(id), ADD COLUMN cover_media_id uuid REFERENCES public.media_assets(id);
ALTER TABLE public.categories ADD COLUMN image_media_id uuid REFERENCES public.media_assets(id);
ALTER TABLE public.attribute_definitions ADD COLUMN image_media_id uuid REFERENCES public.media_assets(id), ADD COLUMN is_active boolean NOT NULL DEFAULT true;
CREATE FUNCTION public.catalogue_relationship_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
BEGIN
 IF TG_TABLE_NAME='catalogue_families' THEN
  IF NEW.subcategory_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.subcategories WHERE id=NEW.subcategory_id AND category_id=NEW.category_id) THEN RAISE EXCEPTION 'SUBCATEGORY_MISMATCH'; END IF;
 ELSE
  IF NEW.catalogue_family_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.catalogue_families WHERE id=NEW.catalogue_family_id AND category_id=NEW.category_id AND (subcategory_id IS NULL OR subcategory_id=NEW.subcategory_id) AND (is_active OR (TG_OP='UPDATE' AND NEW.catalogue_family_id=OLD.catalogue_family_id))) THEN RAISE EXCEPTION 'CATALOGUE_FAMILY_MISMATCH'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER catalogue_relationship BEFORE INSERT OR UPDATE ON public.catalogue_families FOR EACH ROW EXECUTE FUNCTION public.catalogue_relationship_guard();
CREATE TRIGGER a02_catalogue_relationship BEFORE INSERT OR UPDATE ON public.listings FOR EACH ROW EXECUTE FUNCTION public.catalogue_relationship_guard();
CREATE TRIGGER catalogue_touch BEFORE UPDATE ON public.catalogue_families FOR EACH ROW EXECUTE FUNCTION public.touch_updated_at();
CREATE INDEX listings_catalogue_related ON public.listings(seller_id,catalogue_family_id) WHERE status='published';
CREATE FUNCTION public.showroom_media_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF TG_OP='UPDATE' AND NEW.seller_id IS DISTINCT FROM OLD.seller_id THEN RAISE EXCEPTION 'LOCKED_SELLER'; END IF;
 IF EXISTS(SELECT 1 FROM public.media_assets WHERE id IN(NEW.avatar_media_id,NEW.cover_media_id) AND (seller_id<>NEW.seller_id OR kind<>'image')) THEN RAISE EXCEPTION 'MEDIA_OWNER_MISMATCH'; END IF;
 IF NEW.city_id IS NOT NULL THEN
  SELECT c.name,r.name,r.country_code INTO NEW.city,NEW.state,NEW.country_code FROM public.cities c JOIN public.regions r ON r.id=c.region_id WHERE c.id=NEW.city_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_CITY'; END IF;
 END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER showroom_media_location BEFORE INSERT OR UPDATE ON public.storefronts FOR EACH ROW EXECUTE FUNCTION public.showroom_media_guard();
CREATE OR REPLACE FUNCTION public.media_is_public(_path text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT EXISTS(SELECT 1 FROM public.media_assets m JOIN public.listing_media lm ON lm.media_id=m.id JOIN public.listings l ON l.id=lm.listing_id JOIN public.sellers s ON s.id=l.seller_id WHERE m.storage_path=_path AND l.status='published' AND s.status='active')
 OR EXISTS(SELECT 1 FROM public.media_assets m JOIN public.service_media sm ON sm.media_id=m.id JOIN public.services sv ON sv.id=sm.service_id JOIN public.sellers s ON s.id=sv.seller_id WHERE m.storage_path=_path AND sv.status='published' AND s.status='active')
 OR EXISTS(SELECT 1 FROM public.storefronts st JOIN public.sellers s ON s.id=st.seller_id LEFT JOIN public.media_assets m ON m.id IN(st.avatar_media_id,st.cover_media_id) WHERE s.status='active' AND (st.logo_path=_path OR m.storage_path=_path))
 OR EXISTS(SELECT 1 FROM public.categories c JOIN public.media_assets m ON m.id=c.image_media_id JOIN public.niches n ON n.id=c.niche_id WHERE m.storage_path=_path AND c.is_active AND n.is_active)
 OR EXISTS(SELECT 1 FROM public.attribute_definitions a JOIN public.media_assets m ON m.id=a.image_media_id JOIN public.categories c ON c.id=a.category_id WHERE m.storage_path=_path AND a.is_active AND c.is_active)
$$;
CREATE OR REPLACE FUNCTION public.media_reference_count(_media uuid) RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT (SELECT count(*) FROM public.listing_media WHERE media_id=_media)::int +(SELECT count(*) FROM public.service_media WHERE media_id=_media)::int +(SELECT count(*) FROM public.storefronts st JOIN public.media_assets m ON m.id=_media WHERE st.logo_path=m.storage_path OR st.avatar_media_id=_media OR st.cover_media_id=_media)::int +(SELECT count(*) FROM public.categories WHERE image_media_id=_media)::int +(SELECT count(*) FROM public.attribute_definitions WHERE image_media_id=_media)::int
$$;
CREATE FUNCTION public.update_showroom_profile(p_seller uuid,p_name text,p_bio text,p_whatsapp text,p_country text,p_city uuid DEFAULT NULL) RETURNS void LANGUAGE plpgsql SET search_path=public AS $$
BEGIN
 IF NOT public.owns_seller(p_seller) THEN RAISE EXCEPTION 'FORBIDDEN' USING ERRCODE='42501'; END IF;
 IF p_whatsapp !~ '^\+[1-9][0-9]{7,14}$' OR btrim(p_name)='' THEN RAISE EXCEPTION 'INVALID_PROFILE'; END IF;
 IF p_city IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.cities c JOIN public.regions r ON r.id=c.region_id WHERE c.id=p_city AND r.country_code=p_country) THEN RAISE EXCEPTION 'CITY_COUNTRY_MISMATCH'; END IF;
 UPDATE public.sellers SET whatsapp_e164=p_whatsapp,country_code=p_country WHERE id=p_seller;
 UPDATE public.storefronts SET display_name=btrim(p_name),bio=p_bio,country_code=p_country,city_id=p_city,city=CASE WHEN p_city IS NULL THEN NULL ELSE city END,state=CASE WHEN p_city IS NULL THEN NULL ELSE state END WHERE seller_id=p_seller;
END $$;
REVOKE ALL ON FUNCTION public.update_showroom_profile(uuid,text,text,text,text,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.update_showroom_profile(uuid,text,text,text,text,uuid) TO authenticated;
CREATE TABLE public.seller_follows(user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,created_at timestamptz NOT NULL DEFAULT now(),PRIMARY KEY(user_id,seller_id));
GRANT SELECT,INSERT,DELETE ON public.seller_follows TO authenticated;
GRANT ALL ON public.seller_follows TO service_role;
ALTER TABLE public.seller_follows ENABLE ROW LEVEL SECURITY;
CREATE POLICY follows_read ON public.seller_follows FOR SELECT TO authenticated USING(user_id=auth.uid() OR public.owns_seller(seller_id));
CREATE POLICY follows_insert ON public.seller_follows FOR INSERT TO authenticated WITH CHECK(user_id=auth.uid() AND public.seller_is_public(seller_id) AND NOT public.owns_seller(seller_id));
CREATE POLICY follows_delete ON public.seller_follows FOR DELETE TO authenticated USING(user_id=auth.uid());
CREATE TABLE public.listing_likes(user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,listing_id uuid NOT NULL REFERENCES public.listings(id) ON DELETE CASCADE,created_at timestamptz NOT NULL DEFAULT now(),PRIMARY KEY(user_id,listing_id));
GRANT SELECT,INSERT,DELETE ON public.listing_likes TO authenticated;
GRANT ALL ON public.listing_likes TO service_role;
ALTER TABLE public.listing_likes ENABLE ROW LEVEL SECURITY;
CREATE POLICY likes_read ON public.listing_likes FOR SELECT TO authenticated USING(user_id=auth.uid() OR public.owns_listing(listing_id));
CREATE POLICY likes_insert ON public.listing_likes FOR INSERT TO authenticated WITH CHECK(user_id=auth.uid() AND public.listing_is_public(listing_id));
CREATE POLICY likes_delete ON public.listing_likes FOR DELETE TO authenticated USING(user_id=auth.uid());
CREATE INDEX follows_seller_count ON public.seller_follows(seller_id);
CREATE INDEX likes_listing_count ON public.listing_likes(listing_id);
CREATE FUNCTION public.showroom_follower_count(p_seller uuid) RETURNS bigint LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$ SELECT count(*) FROM public.seller_follows WHERE seller_id=p_seller AND public.seller_is_public(p_seller) $$;
CREATE FUNCTION public.product_like_count(p_listing uuid) RETURNS bigint LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$ SELECT count(*) FROM public.listing_likes WHERE listing_id=p_listing AND public.listing_is_public(p_listing) $$;
REVOKE ALL ON FUNCTION public.showroom_follower_count(uuid),public.product_like_count(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.showroom_follower_count(uuid),public.product_like_count(uuid) TO anon,authenticated,service_role;