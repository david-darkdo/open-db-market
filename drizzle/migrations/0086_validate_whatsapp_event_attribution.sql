CREATE OR REPLACE FUNCTION public.validate_whatsapp_marketplace_event()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,pg_temp AS $$
DECLARE v_seller uuid; v_phone text;
BEGIN
 IF NEW.event_type<>'whatsapp_inquiry' THEN RETURN NEW; END IF;
 IF NEW.entity_type IN ('product','cart') THEN
   SELECT seller_id INTO v_seller FROM public.listings WHERE id=NEW.entity_id;
 ELSIF NEW.entity_type='service' THEN
   SELECT seller_id INTO v_seller FROM public.services WHERE id=NEW.entity_id;
 ELSIF NEW.entity_type='showroom' THEN
   SELECT id INTO v_seller FROM public.sellers WHERE id=NEW.entity_id;
   IF v_seller IS NULL THEN
     SELECT seller_id INTO v_seller FROM public.storefronts WHERE id=NEW.entity_id;
   END IF;
 END IF;
 IF v_seller IS NULL OR NOT EXISTS(SELECT 1 FROM public.sellers WHERE id=v_seller AND status='active') THEN
   RAISE EXCEPTION 'INVALID_WHATSAPP_SELLER_OR_ENTITY';
 END IF;
 IF NEW.seller_id IS NOT NULL AND NEW.seller_id<>v_seller THEN
   RAISE EXCEPTION 'WHATSAPP_SELLER_ATTRIBUTION_MISMATCH';
 END IF;
 SELECT whatsapp_e164 INTO v_phone FROM public.sellers WHERE id=v_seller;
 NEW.seller_id:=v_seller;
 NEW.metadata:=coalesce(NEW.metadata,'{}'::jsonb) || jsonb_build_object('destination_number',coalesce(v_phone,''));
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.validate_whatsapp_marketplace_event() FROM PUBLIC,anon,authenticated;
DROP TRIGGER IF EXISTS marketplace_events_validate_whatsapp ON public.marketplace_events;
CREATE TRIGGER marketplace_events_validate_whatsapp
BEFORE INSERT ON public.marketplace_events
FOR EACH ROW EXECUTE FUNCTION public.validate_whatsapp_marketplace_event();