-- Close UPDATE paths sharing the already protected DELETE invariants.
CREATE FUNCTION public.published_mutation_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE l public.listings; required boolean; BEGIN
 IF TG_TABLE_NAME='listing_media' THEN
  SELECT * INTO l FROM public.listings WHERE id=OLD.listing_id;
  IF l.status='published' AND OLD.role='primary' AND (NEW.listing_id IS DISTINCT FROM OLD.listing_id OR NEW.media_id IS DISTINCT FROM OLD.media_id OR NEW.role IS DISTINCT FROM OLD.role) THEN RAISE EXCEPTION 'PUBLISHED_INTEGRITY: save as draft before changing primary media'; END IF;
 ELSIF TG_TABLE_NAME='listing_attribute_values' THEN
  SELECT * INTO l FROM public.listings WHERE id=OLD.listing_id;
  SELECT is_required INTO required FROM public.attribute_definitions WHERE id=OLD.attribute_id;
  IF l.status='published' AND required AND (NEW.listing_id IS DISTINCT FROM OLD.listing_id OR NEW.attribute_id IS DISTINCT FROM OLD.attribute_id) THEN RAISE EXCEPTION 'PUBLISHED_INTEGRITY: required attribute cannot be moved'; END IF;
 END IF; RETURN NEW; END $$;
CREATE TRIGGER a00_media_mutation BEFORE UPDATE ON public.listing_media FOR EACH ROW EXECUTE FUNCTION public.published_mutation_guard();
CREATE TRIGGER a00_attribute_mutation BEFORE UPDATE ON public.listing_attribute_values FOR EACH ROW EXECUTE FUNCTION public.published_mutation_guard();
CREATE FUNCTION public.attribute_definition_integrity() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN
 IF EXISTS(SELECT 1 FROM public.listings l WHERE l.status='published' AND (l.category_id=OLD.category_id OR (TG_OP='UPDATE' AND l.category_id=NEW.category_id))) THEN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'PUBLISHED_INTEGRITY: archive affected products before deleting specifications'; END IF;
  IF (to_jsonb(NEW)-'label'-'help_text'-'sort_order'-'updated_at'-'is_filterable') IS DISTINCT FROM (to_jsonb(OLD)-'label'-'help_text'-'sort_order'-'updated_at'-'is_filterable') THEN RAISE EXCEPTION 'PUBLISHED_INTEGRITY: archive affected products before changing specification rules'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;
CREATE TRIGGER a00_attribute_definition_integrity BEFORE UPDATE OR DELETE ON public.attribute_definitions FOR EACH ROW EXECUTE FUNCTION public.attribute_definition_integrity();
CREATE FUNCTION public.service_identity_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE s public.sellers; BEGIN
 SELECT * INTO s FROM public.sellers WHERE id=NEW.seller_id;
 IF s.mode IS DISTINCT FROM 'service'::public.seller_mode THEN RAISE EXCEPTION 'SERVICE_MODE_REQUIRED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.categories WHERE id=NEW.category_id AND niche_id=s.niche_id) THEN RAISE EXCEPTION 'CATEGORY_OUTSIDE_NICHE'; END IF;
 IF NEW.subcategory_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.subcategories WHERE id=NEW.subcategory_id AND category_id=NEW.category_id) THEN RAISE EXCEPTION 'SUBCATEGORY_MISMATCH'; END IF;
 IF TG_OP='UPDATE' AND (NEW.id<>OLD.id OR NEW.seller_id<>OLD.seller_id OR NEW.created_at<>OLD.created_at) THEN RAISE EXCEPTION 'SERVICE_IDENTITY_LOCKED'; END IF;
 IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
  IF s.owner_id<>auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN_SERVICE'; END IF;
  IF NEW.status='rejected' AND (TG_OP='INSERT' OR OLD.status<>'rejected') THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF TG_OP='UPDATE' AND OLD.status='rejected' AND NEW.status='published' THEN RAISE EXCEPTION 'RESUBMIT_DRAFT_FIRST'; END IF;
 END IF;
 IF NEW.status='published' THEN
  IF s.status<>'active' THEN RAISE EXCEPTION 'SELLER_SUSPENDED'; END IF;
  IF btrim(NEW.title)='' OR btrim(NEW.description)='' THEN RAISE EXCEPTION 'MISSING_SERVICE_FIELDS'; END IF;
  IF TG_OP='INSERT' OR OLD.status<>'published' THEN NEW.published_at:=now(); END IF;
 ELSE NEW.published_at:=NULL; END IF; RETURN NEW; END $$;
CREATE TRIGGER a01_service_identity BEFORE INSERT OR UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION public.service_identity_guard();
ALTER TABLE public.verification_history ADD COLUMN evidence_snapshot jsonb;
CREATE FUNCTION public.verification_evidence_snapshot() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN
 SELECT evidence INTO NEW.evidence_snapshot FROM public.verification_requests WHERE id=NEW.request_id; RETURN NEW; END $$;
CREATE TRIGGER verification_history_evidence BEFORE INSERT ON public.verification_history FOR EACH ROW EXECUTE FUNCTION public.verification_evidence_snapshot();
GRANT INSERT,UPDATE,DELETE ON public.countries,public.currencies TO authenticated;
CREATE POLICY countries_admin ON public.countries FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE POLICY currencies_admin ON public.currencies FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE FUNCTION public.create_global_seller_identity(p_mode public.seller_mode,p_niche_id uuid,p_identity text,p_display_name text,p_slug text,p_whatsapp text,p_city text,p_state text,p_country text,p_tagline text DEFAULT NULL,p_bio text DEFAULT NULL) RETURNS uuid LANGUAGE plpgsql SET search_path=public AS $$ DECLARE sid uuid; BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.countries WHERE code=p_country AND is_active) THEN RAISE EXCEPTION 'INVALID_COUNTRY'; END IF;
 sid:=public.create_seller_identity(p_mode,p_niche_id,p_identity,p_display_name,p_slug,p_whatsapp,p_city,p_state,p_tagline,p_bio);
 UPDATE public.sellers SET country_code=p_country WHERE id=sid;
 UPDATE public.storefronts SET country_code=p_country WHERE seller_id=sid;
 RETURN sid; END $$;
REVOKE ALL ON FUNCTION public.create_global_seller_identity(public.seller_mode,uuid,text,text,text,text,text,text,text,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_global_seller_identity(public.seller_mode,uuid,text,text,text,text,text,text,text,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public.published_mutation_guard(),public.attribute_definition_integrity(),public.service_identity_guard(),public.verification_evidence_snapshot() FROM PUBLIC,anon,authenticated;
