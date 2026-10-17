ALTER TABLE public.profiles ADD COLUMN timezone text NOT NULL DEFAULT 'UTC';
CREATE FUNCTION public.localization_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$ BEGIN
 IF NEW.locale !~ '^[a-z]{2,3}(-[A-Za-z0-9]{2,8})*$' THEN RAISE EXCEPTION 'INVALID_LOCALE'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=NEW.timezone) THEN RAISE EXCEPTION 'INVALID_TIMEZONE'; END IF;
 RETURN NEW; END $$;
CREATE TRIGGER profile_localization BEFORE INSERT OR UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.localization_guard();
CREATE TABLE public.regions(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),country_code text NOT NULL REFERENCES public.countries(code),code text NOT NULL,name text NOT NULL,UNIQUE(country_code,code));
GRANT SELECT ON public.regions TO anon,authenticated; GRANT INSERT,UPDATE,DELETE ON public.regions TO authenticated; GRANT ALL ON public.regions TO service_role;
ALTER TABLE public.regions ENABLE ROW LEVEL SECURITY;
CREATE POLICY regions_read ON public.regions FOR SELECT TO anon,authenticated USING(true);
CREATE POLICY regions_admin ON public.regions FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE TABLE public.cities(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),region_id uuid NOT NULL REFERENCES public.regions(id),name text NOT NULL,UNIQUE(region_id,name));
GRANT SELECT ON public.cities TO anon,authenticated; GRANT INSERT,UPDATE,DELETE ON public.cities TO authenticated; GRANT ALL ON public.cities TO service_role;
ALTER TABLE public.cities ENABLE ROW LEVEL SECURITY;
CREATE POLICY cities_read ON public.cities FOR SELECT TO anon,authenticated USING(true);
CREATE POLICY cities_admin ON public.cities FOR ALL TO authenticated USING(public.is_admin()) WITH CHECK(public.is_admin());
CREATE TABLE public.addresses(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),user_id uuid NOT NULL REFERENCES public.profiles(id),city_id uuid NOT NULL REFERENCES public.cities(id),address_line_1 text NOT NULL,address_line_2 text,postal_code text,created_at timestamptz NOT NULL DEFAULT now());
GRANT SELECT,INSERT,UPDATE,DELETE ON public.addresses TO authenticated; GRANT ALL ON public.addresses TO service_role;
ALTER TABLE public.addresses ENABLE ROW LEVEL SECURITY;
CREATE POLICY address_owner ON public.addresses FOR ALL TO authenticated USING(user_id=auth.uid()) WITH CHECK(user_id=auth.uid());
ALTER TABLE public.listings ADD COLUMN location_city_id uuid REFERENCES public.cities(id), ADD COLUMN fulfilment_note text;
ALTER TABLE public.storefronts ADD COLUMN city_id uuid REFERENCES public.cities(id);
CREATE FUNCTION public.destination_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$ BEGIN
 IF NEW.ships_to IS NOT NULL AND EXISTS(SELECT 1 FROM unnest(NEW.ships_to) AS d(code) WHERE d.code IS NULL OR NOT EXISTS(SELECT 1 FROM public.countries c WHERE c.code=d.code)) THEN RAISE EXCEPTION 'INVALID_DESTINATION'; END IF;
 RETURN NEW; END $$;
CREATE TRIGGER a02_destination BEFORE INSERT OR UPDATE ON public.listings FOR EACH ROW EXECUTE FUNCTION public.destination_guard();
-- Subscription entitlements are time-aware, with active assigned plans retained for compatibility.
CREATE OR REPLACE FUNCTION public.seller_entitlement(_seller uuid,_key text) RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM public.sellers WHERE id=_seller AND status='active') THEN 0 ELSE coalesce(
 (SELECT e.int_value FROM public.seller_subscriptions ss JOIN public.plans p ON p.id=ss.plan_id AND p.is_active JOIN public.plan_entitlements e ON e.plan_id=p.id AND e.key=_key WHERE ss.seller_id=_seller AND ss.status='active' AND ss.starts_at<=now() AND ss.expires_at>now() ORDER BY ss.starts_at DESC,ss.created_at DESC LIMIT 1),
 (SELECT e.int_value FROM public.sellers s JOIN public.plans p ON p.id=s.plan_id AND p.is_active JOIN public.plan_entitlements e ON e.plan_id=p.id AND e.key=_key WHERE s.id=_seller AND NOT EXISTS(SELECT 1 FROM public.seller_subscriptions ss WHERE ss.seller_id=_seller)),
 (SELECT e.int_value FROM public.plans p JOIN public.plan_entitlements e ON e.plan_id=p.id WHERE p.is_default AND p.is_active AND e.key=_key),0) END
$$;
ALTER TABLE public.seller_subscriptions ADD COLUMN change_reason text, ADD COLUMN ended_at timestamptz;
CREATE TABLE public.subscription_history(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),subscription_id uuid NOT NULL REFERENCES public.seller_subscriptions(id),seller_id uuid NOT NULL REFERENCES public.sellers(id),actor_id uuid NOT NULL,from_status public.subscription_status,to_status public.subscription_status NOT NULL,reason text NOT NULL,created_at timestamptz NOT NULL DEFAULT now());
GRANT SELECT ON public.subscription_history TO authenticated; GRANT ALL ON public.subscription_history TO service_role;
ALTER TABLE public.subscription_history ENABLE ROW LEVEL SECURITY;
CREATE POLICY subscription_history_read ON public.subscription_history FOR SELECT TO authenticated USING(public.owns_seller(seller_id) OR public.is_admin());
CREATE FUNCTION public.subscription_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
 PERFORM 1 FROM public.sellers WHERE id=NEW.seller_id FOR UPDATE;
 IF btrim(coalesce(NEW.change_reason,''))='' THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;
 IF NEW.expires_at IS NULL OR NEW.expires_at<=NEW.starts_at THEN RAISE EXCEPTION 'INVALID_SUBSCRIPTION_PERIOD'; END IF;
 IF TG_OP='INSERT' THEN
  IF NEW.status<>'active' OR NOT EXISTS(SELECT 1 FROM public.plans WHERE id=NEW.plan_id AND is_active) THEN RAISE EXCEPTION 'INVALID_SUBSCRIPTION'; END IF;
  IF EXISTS(SELECT 1 FROM public.seller_subscriptions WHERE seller_id=NEW.seller_id AND status='active' AND starts_at<NEW.expires_at AND expires_at>NEW.starts_at) THEN RAISE EXCEPTION 'OVERLAPPING_SUBSCRIPTION'; END IF;
  NEW.created_at:=now(); NEW.ended_at:=NULL;
 ELSE
  IF NEW.id<>OLD.id OR NEW.seller_id<>OLD.seller_id OR NEW.plan_id<>OLD.plan_id OR NEW.starts_at<>OLD.starts_at OR NEW.expires_at IS DISTINCT FROM OLD.expires_at OR NEW.created_at<>OLD.created_at THEN RAISE EXCEPTION 'SUBSCRIPTION_IMMUTABLE'; END IF;
  IF OLD.status<>'active' OR NEW.status NOT IN ('cancelled','expired') THEN RAISE EXCEPTION 'INVALID_SUBSCRIPTION_TRANSITION'; END IF;
  IF NEW.status='expired' AND NEW.expires_at>now() THEN RAISE EXCEPTION 'SUBSCRIPTION_NOT_EXPIRED'; END IF;
  NEW.ended_at:=now();
 END IF; RETURN NEW; END $$;
CREATE TRIGGER subscription_guard BEFORE INSERT OR UPDATE ON public.seller_subscriptions FOR EACH ROW EXECUTE FUNCTION public.subscription_guard();
CREATE FUNCTION public.admin_subscription_change(p_seller uuid,p_plan uuid,p_expires timestamptz,p_reason text,p_cancel uuid DEFAULT NULL) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE sid uuid; BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
 PERFORM 1 FROM public.sellers WHERE id=p_seller FOR UPDATE; IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_SELLER'; END IF;
 IF p_cancel IS NOT NULL THEN
  UPDATE public.seller_subscriptions SET status='cancelled',change_reason=p_reason WHERE id=p_cancel AND seller_id=p_seller AND status='active' RETURNING id INTO sid;
  IF sid IS NULL THEN RAISE EXCEPTION 'INVALID_SUBSCRIPTION'; END IF; RETURN sid;
 END IF;
 UPDATE public.seller_subscriptions SET status=CASE WHEN expires_at<=now() THEN 'expired'::public.subscription_status ELSE 'cancelled'::public.subscription_status END,change_reason=p_reason WHERE seller_id=p_seller AND status='active';
 INSERT INTO public.seller_subscriptions(seller_id,plan_id,expires_at,change_reason) VALUES(p_seller,p_plan,p_expires,p_reason) RETURNING id INTO sid; RETURN sid;
END $$;
REVOKE ALL ON FUNCTION public.admin_subscription_change(uuid,uuid,timestamptz,text,uuid) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.admin_subscription_change(uuid,uuid,timestamptz,text,uuid) TO authenticated;
ALTER TABLE public.verification_requests ADD COLUMN workflow_state text NOT NULL DEFAULT 'pending' CHECK(workflow_state IN ('pending','approved','rejected','changes_requested'));
UPDATE public.verification_requests SET workflow_state=status::text;
CREATE TABLE public.verification_history(id uuid PRIMARY KEY DEFAULT gen_random_uuid(),request_id uuid NOT NULL REFERENCES public.verification_requests(id),seller_id uuid NOT NULL REFERENCES public.sellers(id),reviewer_id uuid NOT NULL,decision text NOT NULL CHECK(decision IN ('approved','rejected','changes_requested')),reason text NOT NULL,created_at timestamptz NOT NULL DEFAULT now());
GRANT SELECT ON public.verification_history TO authenticated; GRANT ALL ON public.verification_history TO service_role;
ALTER TABLE public.verification_history ENABLE ROW LEVEL SECURITY;
CREATE POLICY verification_history_read ON public.verification_history FOR SELECT TO authenticated USING(public.owns_seller(seller_id) OR public.is_admin());
GRANT UPDATE ON public.verification_requests TO authenticated;
CREATE POLICY verification_updates ON public.verification_requests FOR UPDATE TO authenticated USING(public.owns_seller(seller_id) OR public.is_admin()) WITH CHECK(public.owns_seller(seller_id) OR public.is_admin());
CREATE FUNCTION public.verification_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
 PERFORM 1 FROM public.sellers WHERE id=NEW.seller_id FOR UPDATE;
 IF TG_OP='INSERT' THEN
  IF NOT public.owns_seller(NEW.seller_id) OR NEW.status<>'pending' OR NEW.workflow_state<>'pending' OR NEW.reviewed_by IS NOT NULL OR NEW.reviewed_at IS NOT NULL OR NEW.review_note IS NOT NULL THEN RAISE EXCEPTION 'FORBIDDEN_VERIFICATION'; END IF;
  IF EXISTS(SELECT 1 FROM public.verification_requests WHERE seller_id=NEW.seller_id AND workflow_state='pending') THEN RAISE EXCEPTION 'VERIFICATION_ALREADY_PENDING'; END IF;
  NEW.created_at:=now();
 ELSE
  IF NEW.id<>OLD.id OR NEW.seller_id<>OLD.seller_id OR NEW.created_at<>OLD.created_at THEN RAISE EXCEPTION 'PROTECTED_VERIFICATION_FIELD'; END IF;
  IF public.is_admin() THEN
   IF OLD.workflow_state<>'pending' OR NEW.workflow_state NOT IN ('approved','rejected','changes_requested') OR NEW.evidence IS DISTINCT FROM OLD.evidence OR btrim(coalesce(NEW.review_note,''))='' THEN RAISE EXCEPTION 'INVALID_VERIFICATION_REVIEW'; END IF;
   NEW.reviewed_by:=auth.uid(); NEW.reviewed_at:=now(); NEW.status:=CASE WHEN NEW.workflow_state='approved' THEN 'approved'::public.verification_status ELSE 'rejected'::public.verification_status END;
  ELSIF public.owns_seller(OLD.seller_id) THEN
   IF OLD.workflow_state NOT IN ('changes_requested','rejected') OR NEW.workflow_state<>'pending' OR NEW.status<>'pending' OR NEW.review_note IS NOT NULL OR NEW.reviewed_by IS NOT NULL OR NEW.reviewed_at IS NOT NULL THEN RAISE EXCEPTION 'INVALID_VERIFICATION_RESUBMISSION'; END IF;
  ELSE RAISE EXCEPTION 'FORBIDDEN_VERIFICATION'; END IF;
 END IF;
 IF NEW.evidence IS NULL OR jsonb_typeof(NEW.evidence)<>'object' OR NEW.evidence='{}'::jsonb THEN RAISE EXCEPTION 'INVALID_EVIDENCE'; END IF;
 RETURN NEW; END $$;
CREATE TRIGGER verification_guard BEFORE INSERT OR UPDATE ON public.verification_requests FOR EACH ROW EXECUTE FUNCTION public.verification_guard();
CREATE FUNCTION public.review_verification(p_request uuid,p_decision text,p_reason text) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
 UPDATE public.verification_requests SET workflow_state=p_decision,review_note=p_reason WHERE id=p_request;
 IF NOT FOUND THEN RAISE EXCEPTION 'REQUEST_NOT_FOUND'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.review_verification(uuid,text,text) FROM PUBLIC,anon; GRANT EXECUTE ON FUNCTION public.review_verification(uuid,text,text) TO authenticated;
CREATE FUNCTION public.lifecycle_events() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE owner uuid; previous public.subscription_status; BEGIN
 SELECT owner_id INTO owner FROM public.sellers WHERE id=NEW.seller_id;
 IF TG_TABLE_NAME='verification_requests' THEN
  IF NEW.workflow_state IN ('approved','rejected','changes_requested') THEN
   INSERT INTO public.verification_history(request_id,seller_id,reviewer_id,decision,reason) VALUES(NEW.id,NEW.seller_id,auth.uid(),NEW.workflow_state,NEW.review_note);
   UPDATE public.sellers SET is_verified=(NEW.workflow_state='approved') WHERE id=NEW.seller_id;
   INSERT INTO public.notifications(user_id,type,title,body,entity_type,entity_id) VALUES(owner,'verification','Verification '||NEW.workflow_state,NEW.review_note,'verification',NEW.id);
  END IF;
 ELSIF TG_TABLE_NAME='seller_subscriptions' THEN
  IF TG_OP='UPDATE' THEN previous:=OLD.status; END IF;
  INSERT INTO public.subscription_history(subscription_id,seller_id,actor_id,from_status,to_status,reason) VALUES(NEW.id,NEW.seller_id,auth.uid(),previous,NEW.status,NEW.change_reason);
  INSERT INTO public.notifications(user_id,type,title,body,entity_type,entity_id) VALUES(owner,'subscription','Subscription '||NEW.status::text,NEW.change_reason,'subscription',NEW.id);
 ELSE
  IF NEW.status IS DISTINCT FROM OLD.status AND public.is_admin() THEN
   INSERT INTO public.notifications(user_id,type,title,body,entity_type,entity_id) VALUES(owner,'moderation','Publication status: '||NEW.status::text,'','moderation',NEW.id);
  END IF;
 END IF; RETURN NEW; END $$;
CREATE TRIGGER verification_events AFTER UPDATE ON public.verification_requests FOR EACH ROW EXECUTE FUNCTION public.lifecycle_events();
CREATE TRIGGER subscription_events AFTER INSERT OR UPDATE ON public.seller_subscriptions FOR EACH ROW EXECUTE FUNCTION public.lifecycle_events();
CREATE TRIGGER listing_moderation_events AFTER UPDATE ON public.listings FOR EACH ROW EXECUTE FUNCTION public.lifecycle_events();
CREATE TRIGGER service_moderation_events AFTER UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION public.lifecycle_events();
CREATE FUNCTION public.admin_audit_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$ DECLARE r jsonb; entity uuid; BEGIN
 IF TG_OP='DELETE' THEN r:=to_jsonb(OLD); ELSE r:=to_jsonb(NEW); END IF;
 IF auth.uid() IS NOT NULL AND public.is_admin() THEN
  entity:=nullif(r->>'id','')::uuid;
  PERFORM public.write_audit('admin.'||TG_TABLE_NAME||'.'||lower(TG_OP),TG_TABLE_NAME,entity,jsonb_build_object('operation',TG_OP,'key',coalesce(r->>'code',r->>'slug')));
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW; END $$;
CREATE TRIGGER audit_services AFTER INSERT OR UPDATE OR DELETE ON public.services FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_sellers AFTER INSERT OR UPDATE OR DELETE ON public.sellers FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_listings AFTER INSERT OR UPDATE OR DELETE ON public.listings FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_niches AFTER INSERT OR UPDATE OR DELETE ON public.niches FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_categories AFTER INSERT OR UPDATE OR DELETE ON public.categories FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_subcategories AFTER INSERT OR UPDATE OR DELETE ON public.subcategories FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_attributes AFTER INSERT OR UPDATE OR DELETE ON public.attribute_definitions FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_families AFTER INSERT OR UPDATE OR DELETE ON public.product_families FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_plans AFTER INSERT OR UPDATE OR DELETE ON public.plans FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_entitlements AFTER INSERT OR UPDATE OR DELETE ON public.plan_entitlements FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_subscriptions AFTER INSERT OR UPDATE OR DELETE ON public.seller_subscriptions FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_verification AFTER INSERT OR UPDATE OR DELETE ON public.verification_requests FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_regions AFTER INSERT OR UPDATE OR DELETE ON public.regions FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_cities AFTER INSERT OR UPDATE OR DELETE ON public.cities FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_countries AFTER INSERT OR UPDATE OR DELETE ON public.countries FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
CREATE TRIGGER audit_currencies AFTER INSERT OR UPDATE OR DELETE ON public.currencies FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();
REVOKE ALL ON FUNCTION public.subscription_guard(),public.verification_guard(),public.lifecycle_events(),public.admin_audit_guard() FROM PUBLIC,anon,authenticated;
