
-- Open Markets: global foundations + services, subscriptions, verification, saved items, notifications, product safeguards.

-- 1. Global geography, currencies, locales
CREATE TABLE public.countries (
  code text PRIMARY KEY, -- ISO 3166-1 alpha-2
  name text NOT NULL,
  currency_code text NOT NULL, -- ISO 4217
  phone_code text NOT NULL,    -- e.g. +234
  is_active boolean NOT NULL DEFAULT true
);
GRANT SELECT ON public.countries TO anon, authenticated;
GRANT ALL ON public.countries TO service_role;
ALTER TABLE public.countries ENABLE ROW LEVEL SECURITY;
CREATE POLICY "public read countries" ON public.countries FOR SELECT TO anon, authenticated USING (true);

CREATE TABLE public.currencies (
  code text PRIMARY KEY, -- ISO 4217
  name text NOT NULL,
  symbol text,
  decimals smallint NOT NULL DEFAULT 2
);
GRANT SELECT ON public.currencies TO anon, authenticated;
GRANT ALL ON public.currencies TO service_role;
ALTER TABLE public.currencies ENABLE ROW LEVEL SECURITY;
CREATE POLICY "public read currencies" ON public.currencies FOR SELECT TO anon, authenticated USING (true);

INSERT INTO public.currencies (code, name, symbol, decimals) VALUES
  ('NGN','Nigerian naira','₦',2),('CNY','Chinese yuan','¥',2),('USD','US dollar','$',2),
  ('EUR','Euro','€',2),('GBP','Pound sterling','£',2),('GHS','Ghanaian cedi','₵',2),('KES','Kenyan shilling','KSh',2);
INSERT INTO public.countries (code, name, currency_code, phone_code) VALUES
  ('NG','Nigeria','NGN','+234'),('CN','China','CNY','+86'),('GH','Ghana','GHS','+233'),
  ('KE','Kenya','KES','+254'),('US','United States','USD','+1'),('GB','United Kingdom','GBP','+44');

-- Currency-aware money + origin/location on existing tables (additive, defaulted)
ALTER TABLE public.listings ADD COLUMN currency_code text NOT NULL DEFAULT 'NGN' REFERENCES public.currencies(code);
ALTER TABLE public.listings ADD COLUMN origin_country text REFERENCES public.countries(code);
ALTER TABLE public.listings ADD COLUMN ships_to text[]; -- destination market country codes; null = not specified
ALTER TABLE public.sellers ADD COLUMN country_code text NOT NULL DEFAULT 'NG' REFERENCES public.countries(code);
ALTER TABLE public.storefronts ADD COLUMN country_code text NOT NULL DEFAULT 'NG' REFERENCES public.countries(code);
ALTER TABLE public.profiles ADD COLUMN locale text NOT NULL DEFAULT 'en'; -- e.g. en, zh-CN
COMMENT ON COLUMN public.listings.price_ngn IS 'DEPRECATED: use price_ngn with currency_code; canonical amount column retained for compatibility, always read with currency_code.';

-- 2. Services vertical (service sellers reuse storefronts; portfolio uses media_assets/listing_media pattern)
CREATE TABLE public.services (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  seller_id uuid NOT NULL REFERENCES public.sellers(id),
  category_id uuid NOT NULL REFERENCES public.categories(id),
  subcategory_id uuid REFERENCES public.subcategories(id),
  title text NOT NULL,
  slug text NOT NULL,
  description text NOT NULL DEFAULT '',
  price numeric(14,2),
  currency_code text NOT NULL DEFAULT 'NGN' REFERENCES public.currencies(code),
  price_unit text,
  is_starting_price boolean NOT NULL DEFAULT true,
  status listing_status NOT NULL DEFAULT 'draft',
  city text, state text, country_code text REFERENCES public.countries(code),
  published_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (seller_id, slug)
);
GRANT SELECT ON public.services TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.services TO authenticated;
GRANT ALL ON public.services TO service_role;
ALTER TABLE public.services ENABLE ROW LEVEL SECURITY;
CREATE POLICY "published or own services" ON public.services FOR SELECT TO anon, authenticated
  USING ((status = 'published' AND seller_is_public(seller_id)) OR owns_seller(seller_id) OR is_admin());
CREATE POLICY "owner inserts service" ON public.services FOR INSERT TO authenticated WITH CHECK (owns_seller(seller_id));
CREATE POLICY "owner or admin updates service" ON public.services FOR UPDATE TO authenticated
  USING (owns_seller(seller_id) OR is_admin()) WITH CHECK (owns_seller(seller_id) OR is_admin());
CREATE POLICY "owner deletes non-published service" ON public.services FOR DELETE TO authenticated
  USING (owns_seller(seller_id) AND status <> 'published');
CREATE TRIGGER services_touch BEFORE UPDATE ON public.services FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

CREATE TABLE public.service_media (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  service_id uuid NOT NULL REFERENCES public.services(id) ON DELETE CASCADE,
  media_id uuid NOT NULL REFERENCES public.media_assets(id),
  position integer NOT NULL DEFAULT 0,
  caption text,
  UNIQUE (service_id, media_id)
);
GRANT SELECT ON public.service_media TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.service_media TO authenticated;
GRANT ALL ON public.service_media TO service_role;
ALTER TABLE public.service_media ENABLE ROW LEVEL SECURITY;
CREATE POLICY "service media visible" ON public.service_media FOR SELECT TO anon, authenticated
  USING (EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = service_id
    AND ((sv.status = 'published' AND seller_is_public(sv.seller_id)) OR owns_seller(sv.seller_id) OR is_admin())));
CREATE POLICY "owner manages service media" ON public.service_media FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = service_id AND owns_seller(sv.seller_id)))
  WITH CHECK (EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = service_id AND owns_seller(sv.seller_id)));

CREATE TYPE public.request_status AS ENUM ('pending','accepted','declined','completed','cancelled');
CREATE TABLE public.service_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  service_id uuid NOT NULL REFERENCES public.services(id),
  buyer_id uuid NOT NULL,
  message text NOT NULL DEFAULT '',
  status public.request_status NOT NULL DEFAULT 'pending',
  scheduled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT, UPDATE ON public.service_requests TO authenticated;
GRANT ALL ON public.service_requests TO service_role;
ALTER TABLE public.service_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY "buyer or provider reads request" ON public.service_requests FOR SELECT TO authenticated
  USING (buyer_id = auth.uid() OR EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = service_id AND owns_seller(sv.seller_id)) OR is_admin());
CREATE POLICY "buyer creates request" ON public.service_requests FOR INSERT TO authenticated
  WITH CHECK (buyer_id = auth.uid() AND EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = service_id AND sv.status = 'published'));
CREATE POLICY "buyer or provider updates request" ON public.service_requests FOR UPDATE TO authenticated
  USING (buyer_id = auth.uid() OR EXISTS (SELECT 1 FROM public.services sv WHERE sv.id = service_id AND owns_seller(sv.seller_id)));
CREATE TRIGGER service_requests_touch BEFORE UPDATE ON public.service_requests FOR EACH ROW EXECUTE FUNCTION touch_updated_at();

-- 3. Subscription lifecycle
CREATE TYPE public.subscription_status AS ENUM ('active','expired','cancelled');
CREATE TABLE public.seller_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  seller_id uuid NOT NULL REFERENCES public.sellers(id),
  plan_id uuid NOT NULL REFERENCES public.plans(id),
  status public.subscription_status NOT NULL DEFAULT 'active',
  starts_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT ON public.seller_subscriptions TO authenticated;
GRANT ALL ON public.seller_subscriptions TO service_role;
ALTER TABLE public.seller_subscriptions ENABLE ROW LEVEL SECURITY;
CREATE POLICY "owner or admin reads subscriptions" ON public.seller_subscriptions FOR SELECT TO authenticated
  USING (owns_seller(seller_id) OR is_admin());

-- 4. Verification workflow
CREATE TYPE public.verification_status AS ENUM ('pending','approved','rejected');
CREATE TABLE public.verification_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  seller_id uuid NOT NULL REFERENCES public.sellers(id),
  evidence jsonb NOT NULL DEFAULT '{}',
  status public.verification_status NOT NULL DEFAULT 'pending',
  review_note text,
  reviewed_by uuid,
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, INSERT ON public.verification_requests TO authenticated;
GRANT ALL ON public.verification_requests TO service_role;
ALTER TABLE public.verification_requests ENABLE ROW LEVEL SECURITY;
CREATE POLICY "owner or admin reads verification" ON public.verification_requests FOR SELECT TO authenticated
  USING (owns_seller(seller_id) OR is_admin());
CREATE POLICY "owner submits verification" ON public.verification_requests FOR INSERT TO authenticated
  WITH CHECK (owns_seller(seller_id) AND status = 'pending');

-- 5. Saved items
CREATE TABLE public.saved_items (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  listing_id uuid NOT NULL REFERENCES public.listings(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, listing_id)
);
GRANT SELECT, INSERT, DELETE ON public.saved_items TO authenticated;
GRANT ALL ON public.saved_items TO service_role;
ALTER TABLE public.saved_items ENABLE ROW LEVEL SECURITY;
CREATE POLICY "own saved items" ON public.saved_items FOR ALL TO authenticated
  USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid() AND listing_is_public(listing_id));

-- 6. Notifications
CREATE TABLE public.notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL,
  type text NOT NULL,
  title text NOT NULL,
  body text NOT NULL DEFAULT '',
  entity_type text, entity_id uuid,
  read_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);
GRANT SELECT, UPDATE ON public.notifications TO authenticated;
GRANT ALL ON public.notifications TO service_role;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
CREATE POLICY "own notifications read" ON public.notifications FOR SELECT TO authenticated USING (user_id = auth.uid());
CREATE POLICY "own notifications mark read" ON public.notifications FOR UPDATE TO authenticated
  USING (user_id = auth.uid()) WITH CHECK (user_id = auth.uid());
CREATE INDEX notifications_user_unread ON public.notifications (user_id) WHERE read_at IS NULL;

-- 7. Product-domain safeguards: a published listing must not lose its primary image or a required attribute
CREATE OR REPLACE FUNCTION public.published_listing_integrity() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
declare l public.listings; a public.attribute_definitions;
begin
  if tg_table_name = 'listing_media' then
    select * into l from public.listings where id = old.listing_id;
    if l.status = 'published' and old.role = 'primary' then
      raise exception 'PUBLISHED_INTEGRITY: replace the primary image before removing it';
    end if;
  elsif tg_table_name = 'listing_attribute_values' then
    select * into l from public.listings where id = old.listing_id;
    select * into a from public.attribute_definitions where id = old.attribute_id;
    if l.status = 'published' and a.is_required then
      raise exception 'PUBLISHED_INTEGRITY: required attribute % cannot be removed from a published listing', a.key;
    end if;
  end if;
  return old;
end $$;
CREATE TRIGGER lm_integrity BEFORE DELETE ON public.listing_media FOR EACH ROW EXECUTE FUNCTION published_listing_integrity();
CREATE TRIGGER lav_integrity BEFORE DELETE ON public.listing_attribute_values FOR EACH ROW EXECUTE FUNCTION published_listing_integrity();

-- Helpful indexes
CREATE INDEX listings_currency ON public.listings (currency_code);
CREATE INDEX services_seller_status ON public.services (seller_id, status);
CREATE INDEX service_requests_service ON public.service_requests (service_id, status);
CREATE INDEX saved_items_user ON public.saved_items (user_id);
