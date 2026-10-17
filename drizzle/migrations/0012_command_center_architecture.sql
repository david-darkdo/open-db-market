ALTER TYPE public.attr_type ADD VALUE IF NOT EXISTS 'decimal';
ALTER TYPE public.attr_type ADD VALUE IF NOT EXISTS 'multiselect';
ALTER TYPE public.attr_type ADD VALUE IF NOT EXISTS 'measurement';
ALTER TYPE public.attr_type ADD VALUE IF NOT EXISTS 'date';

ALTER TABLE public.attribute_definitions
  ADD COLUMN IF NOT EXISTS description text,
  ADD COLUMN IF NOT EXISTS family_id uuid REFERENCES public.catalogue_families(id),
  ADD COLUMN IF NOT EXISTS is_searchable boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS validation jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.services ADD COLUMN IF NOT EXISTS moderation_note text;
ALTER TABLE public.plans ADD COLUMN IF NOT EXISTS benefits text[] NOT NULL DEFAULT '{}';
ALTER TABLE public.plans ADD COLUMN IF NOT EXISTS features jsonb NOT NULL DEFAULT '{}'::jsonb;

-- Service attribute values (separate vertical from listing_attribute_values)
CREATE TABLE IF NOT EXISTS public.service_attribute_values (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  service_id uuid NOT NULL REFERENCES public.services(id) ON DELETE CASCADE,
  attribute_id uuid NOT NULL REFERENCES public.attribute_definitions(id),
  value_text text, value_number numeric, value_bool boolean,
  UNIQUE (service_id, attribute_id)
);
GRANT SELECT ON public.service_attribute_values TO anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.service_attribute_values TO authenticated;
GRANT ALL ON public.service_attribute_values TO service_role;
ALTER TABLE public.service_attribute_values ENABLE ROW LEVEL SECURITY;
CREATE POLICY "service attrs visible" ON public.service_attribute_values FOR SELECT USING (EXISTS (SELECT 1 FROM public.services sv WHERE sv.id=service_id AND ((sv.status='published' AND public.seller_is_public(sv.seller_id)) OR public.owns_seller(sv.seller_id) OR public.is_admin())));
CREATE POLICY "owner manages service attrs" ON public.service_attribute_values FOR ALL TO authenticated USING (EXISTS (SELECT 1 FROM public.services sv WHERE sv.id=service_id AND public.owns_seller(sv.seller_id))) WITH CHECK (EXISTS (SELECT 1 FROM public.services sv WHERE sv.id=service_id AND public.owns_seller(sv.seller_id)));

-- Admin-only system settings
CREATE TABLE IF NOT EXISTS public.app_settings (
  key text PRIMARY KEY, value jsonb NOT NULL DEFAULT '{}'::jsonb, description text,
  updated_at timestamptz NOT NULL DEFAULT now(), updated_by uuid
);
GRANT SELECT, INSERT, UPDATE, DELETE ON public.app_settings TO authenticated;
GRANT ALL ON public.app_settings TO service_role;
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;
CREATE POLICY "admin manages settings" ON public.app_settings FOR ALL TO authenticated USING (public.is_admin()) WITH CHECK (public.is_admin());
CREATE TRIGGER audit_app_settings AFTER INSERT OR UPDATE OR DELETE ON public.app_settings FOR EACH ROW EXECUTE FUNCTION public.admin_audit_guard();

-- Attribute value validation for all field types (shared by products and services)
CREATE OR REPLACE FUNCTION public.validate_attribute_value(a public.attribute_definitions, v_text text, v_number numeric, v_bool boolean)
RETURNS void LANGUAGE plpgsql IMMUTABLE SET search_path TO 'public' AS $$
DECLARE t text := a.data_type::text; part text; BEGIN
  IF t IN ('number','decimal','measurement') THEN
    IF v_number IS NULL THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % must be a number', a.key; END IF;
    IF t='number' AND v_number <> trunc(v_number) THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % must be a whole number', a.key; END IF;
    IF (a.min_value IS NOT NULL AND v_number < a.min_value) OR (a.max_value IS NOT NULL AND v_number > a.max_value) THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % out of range', a.key; END IF;
  ELSIF t='boolean' THEN
    IF v_bool IS NULL THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % must be yes/no', a.key; END IF;
  ELSIF t='select' THEN
    IF v_text IS NULL OR NOT (v_text = ANY(a.options)) THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % must be one of the allowed options', a.key; END IF;
  ELSIF t='multiselect' THEN
    IF v_text IS NULL OR btrim(v_text)='' THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % needs at least one option', a.key; END IF;
    FOREACH part IN ARRAY string_to_array(v_text, '|') LOOP
      IF NOT (btrim(part) = ANY(a.options)) THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % contains an option that is not allowed', a.key; END IF;
    END LOOP;
  ELSIF t='date' THEN
    IF v_text IS NULL OR v_text !~ '^\d{4}-\d{2}-\d{2}$' THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % must be a date (YYYY-MM-DD)', a.key; END IF;
    PERFORM v_text::date;
  ELSE
    IF v_text IS NULL OR btrim(v_text)='' THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % cannot be empty', a.key; END IF;
    IF (a.validation->>'max_length') IS NOT NULL AND char_length(v_text) > (a.validation->>'max_length')::int THEN RAISE EXCEPTION 'INVALID_ATTRIBUTE: % is too long', a.key; END IF;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.attr_values_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE a public.attribute_definitions; l public.listings; BEGIN
  SELECT * INTO l FROM public.listings WHERE id = NEW.listing_id;
  SELECT * INTO a FROM public.attribute_definitions WHERE id = NEW.attribute_id;
  IF a.category_id <> l.category_id OR (a.subcategory_id IS NOT NULL AND a.subcategory_id IS DISTINCT FROM l.subcategory_id)
     OR (a.family_id IS NOT NULL AND a.family_id IS DISTINCT FROM l.catalogue_family_id) THEN
    RAISE EXCEPTION 'ATTRIBUTE_NOT_APPLICABLE: %', a.key; END IF;
  PERFORM public.validate_attribute_value(a, NEW.value_text, NEW.value_number, NEW.value_bool);
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.service_attr_values_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE a public.attribute_definitions; s public.services; BEGIN
  SELECT * INTO s FROM public.services WHERE id = NEW.service_id;
  SELECT * INTO a FROM public.attribute_definitions WHERE id = NEW.attribute_id;
  IF a.category_id <> s.category_id OR (a.subcategory_id IS NOT NULL AND a.subcategory_id IS DISTINCT FROM s.subcategory_id) OR a.family_id IS NOT NULL THEN
    RAISE EXCEPTION 'ATTRIBUTE_NOT_APPLICABLE: %', a.key; END IF;
  PERFORM public.validate_attribute_value(a, NEW.value_text, NEW.value_number, NEW.value_bool);
  RETURN NEW;
END $$;
CREATE TRIGGER service_attr_values_guard BEFORE INSERT OR UPDATE ON public.service_attribute_values FOR EACH ROW EXECUTE FUNCTION public.service_attr_values_guard();

-- Family-scoped and inactive required attributes: patch publication check in listings_guard in place
DO $$ DECLARE src text; BEGIN
  src := pg_get_functiondef('public.listings_guard()'::regprocedure);
  IF position('a.family_id is null' in src) = 0 THEN
    src := replace(src, 'and (a.subcategory_id is null or a.subcategory_id = new.subcategory_id)',
      'and (a.subcategory_id is null or a.subcategory_id = new.subcategory_id) and (a.family_id is null or a.family_id = new.catalogue_family_id) and a.is_active');
    EXECUTE src;
  END IF;
END $$;

-- Plan entitlement enforcement for media and services
CREATE OR REPLACE FUNCTION public.media_entitlement_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE sid uuid; k public.media_kind; n int; lim int; key text; BEGIN
  SELECT kind INTO k FROM public.media_assets WHERE id = NEW.media_id;
  IF TG_TABLE_NAME = 'listing_media' THEN
    SELECT seller_id INTO sid FROM public.listings WHERE id = NEW.listing_id;
    SELECT count(*) INTO n FROM public.listing_media lm JOIN public.media_assets m ON m.id=lm.media_id WHERE lm.listing_id=NEW.listing_id AND m.kind=k AND lm.id<>NEW.id;
    key := CASE WHEN k='video' THEN 'max_videos_per_listing' ELSE 'max_images_per_listing' END;
  ELSE
    SELECT seller_id INTO sid FROM public.services WHERE id = NEW.service_id;
    SELECT count(*) INTO n FROM public.service_media sm JOIN public.media_assets m ON m.id=sm.media_id WHERE sm.service_id=NEW.service_id AND m.kind=k AND sm.id<>NEW.id;
    key := CASE WHEN k='video' THEN 'max_service_videos' ELSE 'max_service_images' END;
  END IF;
  lim := public.seller_entitlement(sid, key);
  IF n >= lim THEN RAISE EXCEPTION 'PLAN_LIMIT: your plan allows % % per listing', lim, CASE WHEN k='video' THEN 'videos' ELSE 'images' END; END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER a03_media_entitlement BEFORE INSERT ON public.listing_media FOR EACH ROW EXECUTE FUNCTION public.media_entitlement_guard();
CREATE TRIGGER a03_media_entitlement BEFORE INSERT ON public.service_media FOR EACH ROW EXECUTE FUNCTION public.media_entitlement_guard();

CREATE OR REPLACE FUNCTION public.service_quota_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE n int; lim int; BEGIN
  IF NEW.status='published' AND (TG_OP='INSERT' OR OLD.status<>'published') THEN
    PERFORM 1 FROM public.sellers WHERE id=NEW.seller_id FOR UPDATE;
    SELECT count(*) INTO n FROM public.services WHERE seller_id=NEW.seller_id AND status='published' AND id<>NEW.id;
    lim := public.seller_entitlement(NEW.seller_id, 'max_active_services');
    IF n >= lim THEN RAISE EXCEPTION 'PLAN_LIMIT: your plan allows % active services', lim; END IF;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER a02_service_quota BEFORE INSERT OR UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION public.service_quota_guard();

-- Activity trail for marketplace events (non-admin actors; admin changes are covered by admin_audit_guard)
CREATE OR REPLACE FUNCTION public.activity_events()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF TG_TABLE_NAME='profiles' THEN
    INSERT INTO public.audit_log(actor_id,action,entity_type,entity_id,details) VALUES (NEW.id,'account.created','profile',NEW.id,'{}');
  ELSIF TG_TABLE_NAME='sellers' THEN
    INSERT INTO public.audit_log(actor_id,action,entity_type,entity_id,details) VALUES (NEW.owner_id,'seller.onboarded','seller',NEW.id,jsonb_build_object('mode',NEW.mode));
  ELSIF TG_OP='INSERT' THEN
    INSERT INTO public.audit_log(actor_id,action,entity_type,entity_id,details) VALUES (auth.uid(),TG_TABLE_NAME||'.created',TG_TABLE_NAME,NEW.id,jsonb_build_object('title',NEW.title,'status',NEW.status));
  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    INSERT INTO public.audit_log(actor_id,action,entity_type,entity_id,details) VALUES (auth.uid(),TG_TABLE_NAME||'.'||CASE WHEN NEW.status='published' THEN 'published' ELSE 'status' END,TG_TABLE_NAME,NEW.id,jsonb_build_object('from',OLD.status,'to',NEW.status,'title',NEW.title));
  ELSIF NEW.title IS DISTINCT FROM OLD.title OR NEW.description IS DISTINCT FROM OLD.description OR NEW.amount IS DISTINCT FROM OLD.amount THEN
    INSERT INTO public.audit_log(actor_id,action,entity_type,entity_id,details) VALUES (auth.uid(),TG_TABLE_NAME||'.edited',TG_TABLE_NAME,NEW.id,jsonb_build_object('title',NEW.title));
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER zz_activity AFTER INSERT ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.activity_events();
CREATE TRIGGER zz_activity AFTER INSERT ON public.sellers FOR EACH ROW EXECUTE FUNCTION public.activity_events();
CREATE TRIGGER zz_activity AFTER INSERT OR UPDATE ON public.listings FOR EACH ROW EXECUTE FUNCTION public.activity_events();
CREATE TRIGGER zz_activity AFTER INSERT OR UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION public.activity_events();

-- Indexes for admin and discovery queries
CREATE INDEX IF NOT EXISTS idx_listings_status_created ON public.listings(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_listings_seller_status ON public.listings(seller_id, status);
CREATE INDEX IF NOT EXISTS idx_listings_catalogue_family ON public.listings(catalogue_family_id) WHERE catalogue_family_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_listings_subcategory ON public.listings(subcategory_id);
CREATE INDEX IF NOT EXISTS idx_services_status_created ON public.services(status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_created ON public.audit_log(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_audit_entity ON public.audit_log(entity_type, entity_id);
CREATE INDEX IF NOT EXISTS idx_listing_likes_listing ON public.listing_likes(listing_id);
CREATE INDEX IF NOT EXISTS idx_attrdefs_family ON public.attribute_definitions(family_id) WHERE family_id IS NOT NULL;

-- Admin moderation
CREATE OR REPLACE FUNCTION public.admin_moderate(p_kind text, p_id uuid, p_action text, p_note text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE target public.listing_status; BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF coalesce(btrim(p_note),'')='' AND p_action IN ('reject','suspend') THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;
  target := CASE p_action WHEN 'approve' THEN 'published' WHEN 'restore' THEN 'published' WHEN 'reject' THEN 'rejected' WHEN 'suspend' THEN 'archived' WHEN 'revert_draft' THEN 'draft' END;
  IF target IS NULL THEN RAISE EXCEPTION 'INVALID_ACTION'; END IF;
  IF p_kind='listing' THEN UPDATE public.listings SET status=target, moderation_note=p_note WHERE id=p_id;
  ELSIF p_kind='service' THEN UPDATE public.services SET status=target, moderation_note=p_note WHERE id=p_id;
  ELSE RAISE EXCEPTION 'INVALID_KIND'; END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'NOT_FOUND'; END IF;
  PERFORM public.write_audit('admin.moderate.'||p_action, p_kind, p_id, jsonb_build_object('to',target,'note',p_note));
  RETURN target::text;
END $$;

CREATE OR REPLACE FUNCTION public.admin_set_seller_status(p_seller uuid, p_status public.seller_status, p_reason text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF coalesce(btrim(p_reason),'')='' THEN RAISE EXCEPTION 'REASON_REQUIRED'; END IF;
  UPDATE public.sellers SET status=p_status WHERE id=p_seller;
  IF NOT FOUND THEN RAISE EXCEPTION 'INVALID_SELLER'; END IF;
  PERFORM public.write_audit('admin.seller.'||p_status::text, 'seller', p_seller, jsonb_build_object('reason',p_reason));
END $$;

CREATE OR REPLACE FUNCTION public.admin_overview(p_days int DEFAULT 14)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE r jsonb; BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  SELECT jsonb_build_object(
    'accounts', (SELECT count(*) FROM public.profiles),
    'accounts_new_7d', (SELECT count(*) FROM public.profiles WHERE created_at > now()-interval '7 days'),
    'product_sellers', (SELECT count(*) FROM public.sellers WHERE mode='product'),
    'service_providers', (SELECT count(*) FROM public.sellers WHERE mode='service'),
    'suspended_sellers', (SELECT count(*) FROM public.sellers WHERE status='suspended'),
    'listings', (SELECT jsonb_object_agg(status, c) FROM (SELECT status, count(*) c FROM public.listings GROUP BY status) x),
    'services', (SELECT jsonb_object_agg(status, c) FROM (SELECT status, count(*) c FROM public.services GROUP BY status) x),
    'pending_verifications', (SELECT count(*) FROM public.verification_requests WHERE status='pending' AND workflow_state NOT IN ('approved','rejected')),
    'by_category', (SELECT coalesce(jsonb_agg(jsonb_build_object('name',c.name,'mode',n.mode,'count',x.cnt) ORDER BY x.cnt DESC),'[]') FROM (
        SELECT category_id, count(*) cnt FROM (SELECT category_id FROM public.listings WHERE status='published' UNION ALL SELECT category_id FROM public.services WHERE status='published') u GROUP BY category_id) x
        JOIN public.categories c ON c.id=x.category_id JOIN public.niches n ON n.id=c.niche_id),
    'daily', (SELECT jsonb_agg(jsonb_build_object('day',d::date,
        'registrations',(SELECT count(*) FROM public.profiles WHERE created_at::date=d::date),
        'publications',(SELECT count(*) FROM public.audit_log WHERE action IN ('listings.published','services.published') AND created_at::date=d::date)) ORDER BY d)
      FROM generate_series(current_date - (greatest(1,least(p_days,90))-1), current_date, interval '1 day') d)
  ) INTO r;
  RETURN r;
END $$;

CREATE OR REPLACE FUNCTION public.admin_list_accounts(p_q text DEFAULT '', p_limit int DEFAULT 25, p_offset int DEFAULT 0)
RETURNS TABLE(user_id uuid, email text, display_name text, created_at timestamptz, seller_id uuid, mode public.seller_mode, seller_status public.seller_status, store_name text, store_slug text, plan_name text, is_admin boolean, total_count bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  RETURN QUERY
  SELECT p.id, u.email::text, p.display_name, p.created_at, s.id, s.mode, s.status, st.display_name, st.slug,
    (SELECT pl.name FROM public.seller_subscriptions ss JOIN public.plans pl ON pl.id=ss.plan_id WHERE ss.seller_id=s.id AND ss.status='active' ORDER BY ss.starts_at DESC LIMIT 1),
    public.has_role(p.id,'admin'), count(*) OVER()
  FROM public.profiles p JOIN auth.users u ON u.id=p.id
  LEFT JOIN public.sellers s ON s.owner_id=p.id LEFT JOIN public.storefronts st ON st.seller_id=s.id
  WHERE coalesce(p_q,'')='' OR u.email ILIKE '%'||p_q||'%' OR p.display_name ILIKE '%'||p_q||'%' OR st.display_name ILIKE '%'||p_q||'%'
  ORDER BY p.created_at DESC LIMIT least(greatest(p_limit,1),100) OFFSET greatest(p_offset,0);
END $$;

CREATE OR REPLACE FUNCTION public.admin_taxonomy_usage()
RETURNS TABLE(entity_id uuid, listings bigint, services bigint)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  RETURN QUERY
  WITH refs AS (
    SELECT c.niche_id e, 1 l, 0 s FROM public.listings x JOIN public.categories c ON c.id=x.category_id
    UNION ALL SELECT x.category_id, 1, 0 FROM public.listings x
    UNION ALL SELECT x.subcategory_id, 1, 0 FROM public.listings x WHERE x.subcategory_id IS NOT NULL
    UNION ALL SELECT x.catalogue_family_id, 1, 0 FROM public.listings x WHERE x.catalogue_family_id IS NOT NULL
    UNION ALL SELECT v.attribute_id, 1, 0 FROM public.listing_attribute_values v
    UNION ALL SELECT c.niche_id, 0, 1 FROM public.services x JOIN public.categories c ON c.id=x.category_id
    UNION ALL SELECT x.category_id, 0, 1 FROM public.services x
    UNION ALL SELECT x.subcategory_id, 0, 1 FROM public.services x WHERE x.subcategory_id IS NOT NULL
    UNION ALL SELECT v.attribute_id, 0, 1 FROM public.service_attribute_values v
  ) SELECT e, sum(l)::bigint, sum(s)::bigint FROM refs GROUP BY e;
END $$;

-- Recommendations: discovery signals, published only, excludes the related (same seller + family) set
CREATE OR REPLACE FUNCTION public.recommend_listings(p_listing uuid DEFAULT NULL, p_city text DEFAULT NULL, p_limit int DEFAULT 8)
RETURNS TABLE(listing_id uuid, score numeric)
LANGUAGE sql STABLE SET search_path TO 'public' AS $$
  WITH src AS (SELECT * FROM public.listings WHERE id = p_listing AND status='published')
  SELECT l.id,
    ( CASE WHEN l.catalogue_family_id IS NOT NULL AND l.catalogue_family_id = (SELECT catalogue_family_id FROM src) THEN 4 ELSE 0 END
    + CASE WHEN l.subcategory_id = (SELECT subcategory_id FROM src) THEN 2 ELSE 0 END
    + CASE WHEN l.category_id = (SELECT category_id FROM src) THEN 2 ELSE 0 END
    + CASE WHEN coalesce(p_city,(SELECT city FROM src)) IS NOT NULL AND l.city = coalesce(p_city,(SELECT city FROM src)) THEN 1 ELSE 0 END
    + ln(1 + (SELECT count(*) FROM public.listing_likes k WHERE k.listing_id=l.id))
    + l.quality_score / 10.0
    + greatest(0, 1 - extract(epoch FROM now() - coalesce(l.published_at,l.created_at)) / (86400*60)) )::numeric AS score
  FROM public.listings l
  WHERE l.status='published' AND public.seller_is_public(l.seller_id)
    AND l.id IS DISTINCT FROM p_listing
    AND NOT EXISTS (SELECT 1 FROM src WHERE src.seller_id=l.seller_id AND src.catalogue_family_id IS NOT NULL AND src.catalogue_family_id=l.catalogue_family_id)
    AND (p_listing IS NULL OR EXISTS (SELECT 1 FROM src))
  ORDER BY score DESC, l.published_at DESC NULLS LAST
  LIMIT least(greatest(p_limit,1),24)
$$;

REVOKE EXECUTE ON FUNCTION public.admin_moderate(text,uuid,text,text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.admin_set_seller_status(uuid,public.seller_status,text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.admin_overview(int) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.admin_list_accounts(text,int,int) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.admin_taxonomy_usage() FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.activity_events() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.admin_moderate(text,uuid,text,text), public.admin_set_seller_status(uuid,public.seller_status,text), public.admin_overview(int), public.admin_list_accounts(text,int,int), public.admin_taxonomy_usage() TO authenticated;
GRANT EXECUTE ON FUNCTION public.recommend_listings(uuid,text,int) TO anon, authenticated;