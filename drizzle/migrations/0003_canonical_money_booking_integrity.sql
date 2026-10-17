ALTER TABLE public.listings ADD COLUMN amount numeric(14,2);
UPDATE public.listings SET amount=price_ngn;
ALTER TABLE public.services ADD COLUMN amount numeric(14,2);
UPDATE public.services SET amount=price;
ALTER TABLE public.plans ADD COLUMN amount_monthly numeric(12,2), ADD COLUMN currency_code text NOT NULL DEFAULT 'NGN' REFERENCES public.currencies(code);
UPDATE public.plans SET amount_monthly=price_ngn_monthly;
ALTER TABLE public.listings ADD CONSTRAINT amount_valid CHECK(amount>=0 AND amount::text NOT IN ('NaN','Infinity','-Infinity'));
ALTER TABLE public.services ADD CONSTRAINT amount_valid CHECK(amount>=0 AND amount::text NOT IN ('NaN','Infinity','-Infinity'));
ALTER TABLE public.plans ADD CONSTRAINT amount_valid CHECK(amount_monthly IS NOT NULL AND amount_monthly>=0 AND amount_monthly::text NOT IN ('NaN','Infinity','-Infinity'));
COMMENT ON COLUMN public.listings.price_ngn IS 'DEPRECATED: replaced by amount; synchronized for legacy consumers, currency_code defines currency without FX.';
COMMENT ON COLUMN public.services.price IS 'DEPRECATED: replaced by amount; synchronized for legacy consumers.';
COMMENT ON COLUMN public.plans.price_ngn_monthly IS 'DEPRECATED: replaced by amount_monthly and currency_code; synchronized for legacy consumers.';
CREATE FUNCTION public.money_compatibility_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
DECLARE legacy text:=TG_ARGV[0]; canonical text:=TG_ARGV[1]; n jsonb:=to_jsonb(NEW); o jsonb; a numeric; b numeric;
BEGIN
 a:=(n->>canonical)::numeric; b:=(n->>legacy)::numeric;
 IF TG_OP='INSERT' THEN
  IF a IS NULL THEN a:=b;
  ELSIF b IS NOT NULL AND b<>a AND NOT (TG_TABLE_NAME='plans' AND b=0) THEN RAISE EXCEPTION 'AMOUNT_CONFLICT'; END IF;
 ELSE
  o:=to_jsonb(OLD);
  IF (n->canonical) IS DISTINCT FROM (o->canonical) AND (n->legacy) IS DISTINCT FROM (o->legacy) AND a IS DISTINCT FROM b THEN RAISE EXCEPTION 'AMOUNT_CONFLICT';
  ELSIF (n->legacy) IS DISTINCT FROM (o->legacy) THEN a:=b; END IF;
 END IF;
 IF a IS NOT NULL AND (a<0 OR a::text IN ('NaN','Infinity','-Infinity')) THEN RAISE EXCEPTION 'INVALID_AMOUNT'; END IF;
 NEW:=jsonb_populate_record(NEW,jsonb_build_object(canonical,a,legacy,a)); RETURN NEW;
END $$;
CREATE TRIGGER a00_listing_money BEFORE INSERT OR UPDATE ON public.listings FOR EACH ROW EXECUTE FUNCTION public.money_compatibility_guard('price_ngn','amount');
CREATE TRIGGER a00_service_money BEFORE INSERT OR UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION public.money_compatibility_guard('price','amount');
CREATE TRIGGER a00_plan_money BEFORE INSERT OR UPDATE ON public.plans FOR EACH ROW EXECUTE FUNCTION public.money_compatibility_guard('price_ngn_monthly','amount_monthly');
ALTER TABLE public.cart_items ADD CONSTRAINT cart_owner_profile_fk FOREIGN KEY(user_id) REFERENCES public.profiles(id) ON DELETE CASCADE NOT VALID;
ALTER TABLE public.cart_items VALIDATE CONSTRAINT cart_owner_profile_fk;
CREATE FUNCTION public.service_request_guard() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE provider uuid; active boolean;
BEGIN
 SELECT s.owner_id,(sv.status='published' AND s.status='active') INTO provider,active FROM public.services sv JOIN public.sellers s ON s.id=sv.seller_id WHERE sv.id=NEW.service_id;
 IF TG_OP='INSERT' THEN
  IF auth.uid() IS NULL OR NEW.buyer_id IS DISTINCT FROM auth.uid() OR NOT coalesce(active,false) OR provider=auth.uid() OR NEW.status<>'pending' THEN RAISE EXCEPTION 'FORBIDDEN_REQUEST'; END IF;
  IF btrim(NEW.message)='' THEN RAISE EXCEPTION 'MESSAGE_REQUIRED'; END IF;
  NEW.created_at:=now(); NEW.updated_at:=now(); RETURN NEW;
 END IF;
 IF NEW.id IS DISTINCT FROM OLD.id OR NEW.buyer_id IS DISTINCT FROM OLD.buyer_id OR NEW.service_id IS DISTINCT FROM OLD.service_id OR NEW.created_at IS DISTINCT FROM OLD.created_at OR NEW.updated_at IS DISTINCT FROM OLD.updated_at THEN RAISE EXCEPTION 'PROTECTED_REQUEST_FIELD'; END IF;
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'AUTH_REQUIRED'; END IF;
 IF OLD.status IN ('completed','cancelled','declined') THEN RAISE EXCEPTION 'REQUEST_TERMINAL'; END IF;
 IF auth.uid()=OLD.buyer_id THEN
  IF NEW.status IS DISTINCT FROM OLD.status AND NOT (OLD.status IN ('pending','accepted') AND NEW.status='cancelled') THEN RAISE EXCEPTION 'INVALID_BUYER_TRANSITION'; END IF;
  IF (NEW.message IS DISTINCT FROM OLD.message OR NEW.scheduled_at IS DISTINCT FROM OLD.scheduled_at) AND OLD.status<>'pending' THEN RAISE EXCEPTION 'REQUEST_LOCKED'; END IF;
 ELSIF auth.uid()=provider THEN
  IF NEW.message IS DISTINCT FROM OLD.message THEN RAISE EXCEPTION 'PROTECTED_REQUEST_FIELD'; END IF;
  IF NEW.status IS DISTINCT FROM OLD.status AND NOT ((OLD.status='pending' AND NEW.status IN ('accepted','declined')) OR (OLD.status='accepted' AND NEW.status IN ('completed','cancelled'))) THEN RAISE EXCEPTION 'INVALID_PROVIDER_TRANSITION'; END IF;
  IF NEW.scheduled_at IS DISTINCT FROM OLD.scheduled_at AND NEW.status<>'accepted' THEN RAISE EXCEPTION 'REQUEST_LOCKED'; END IF;
 ELSE RAISE EXCEPTION 'FORBIDDEN_REQUEST'; END IF;
 IF btrim(NEW.message)='' THEN RAISE EXCEPTION 'MESSAGE_REQUIRED'; END IF;
 NEW.updated_at:=now(); RETURN NEW;
END $$;
CREATE TRIGGER a00_request_guard BEFORE INSERT OR UPDATE ON public.service_requests FOR EACH ROW EXECUTE FUNCTION public.service_request_guard();
REVOKE UPDATE ON public.notifications FROM authenticated;
GRANT UPDATE(read_at) ON public.notifications TO authenticated;
CREATE FUNCTION public.notification_guard() RETURNS trigger LANGUAGE plpgsql SET search_path=public AS $$
BEGIN
 IF (to_jsonb(NEW)-'read_at') IS DISTINCT FROM (to_jsonb(OLD)-'read_at') THEN RAISE EXCEPTION 'PROTECTED_NOTIFICATION'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER notifications_read_only BEFORE UPDATE ON public.notifications FOR EACH ROW EXECUTE FUNCTION public.notification_guard();
CREATE FUNCTION public.request_notifications() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE owner uuid; changed boolean;
BEGIN
 IF TG_OP='INSERT' THEN changed:=true; ELSE changed:=NEW.status IS DISTINCT FROM OLD.status OR NEW.scheduled_at IS DISTINCT FROM OLD.scheduled_at; END IF;
 IF changed THEN
  SELECT s.owner_id INTO owner FROM public.services sv JOIN public.sellers s ON s.id=sv.seller_id WHERE sv.id=NEW.service_id;
  INSERT INTO public.notifications(user_id,type,title,body,entity_type,entity_id) SELECT u,'service_request','Service request '||NEW.status::text,'','service_request',NEW.id FROM (SELECT NEW.buyer_id u UNION SELECT owner) users WHERE u IS NOT NULL;
 END IF; RETURN NEW;
END $$;
CREATE TRIGGER request_events AFTER INSERT OR UPDATE ON public.service_requests FOR EACH ROW EXECUTE FUNCTION public.request_notifications();
CREATE FUNCTION public.listing_quota_lock() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN PERFORM 1 FROM public.sellers WHERE id=NEW.seller_id FOR UPDATE; RETURN NEW; END $$;
CREATE TRIGGER a01_quota_lock BEFORE INSERT OR UPDATE ON public.listings FOR EACH ROW EXECUTE FUNCTION public.listing_quota_lock();
REVOKE ALL ON FUNCTION public.service_request_guard(),public.request_notifications(),public.listing_quota_lock() FROM PUBLIC,anon,authenticated;
