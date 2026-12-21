-- ============================================================
-- Zitro Market — Final Economy Activation Correction Specification
-- Migration 0124 (Baseline: 0123):
--   Part A: Enforce service_attribute_values visibility & backend
--           FREE_ENTITLEMENT_READONLY edit locks across dimmed listings,
--           services, media, attributes, and save_listing_with_attributes.
--   Parts B/C/D: Account-wide Promote Listing (seller_account_promotions),
--           0-coin Save & Activate, Pause/Resume, tier icon propagation
--           across Feed/Search/Showroom/Details, low-balance auto-pause,
--           and account-wide product+service CPC billing.
--   Part E: Coin purchase auto-approval hardening (unique settled bank
--           reference, currency/amount/replay guards, sub-minute worker,
--           and service_role confirm_coin_settlement_webhook).
--   Part F: Protect keep_showroom_active AND active seller_subscriptions
--           (including paid_active subscriber V.I.N) during transition.
-- ============================================================

-- 1. Helper: Resolve canonical PlanIcon icon_key from coin_promotion_tiers.tier_code
--    Steps 1-5 (entry_promotion) -> NULL (no icon)
--    Steps 6-10 (engraved_gold_priority) -> 'boxes'
--    Steps 11-15 (rose_gold_featured) -> 'package-check'
--    Steps 16-19 (imperial_gold_spotlight) -> 'gem'
--    Step 20 (imperial_crown_sovereign) -> 'crown'
CREATE OR REPLACE FUNCTION public._resolve_promotion_icon_key(p_tier_code text)
RETURNS text
LANGUAGE sql
IMMUTABLE
AS $function$
  SELECT CASE p_tier_code
    WHEN 'engraved_gold_priority' THEN 'boxes'
    WHEN 'rose_gold_featured' THEN 'package-check'
    WHEN 'imperial_gold_spotlight' THEN 'gem'
    WHEN 'imperial_crown_sovereign' THEN 'crown'
    ELSE NULL
  END;
$function$;

-- 2. Part A: Tighten service_attribute_values RLS so unprivileged visitors never
--    read attributes of quota-paused (dimmed) services.
DROP POLICY IF EXISTS "service attrs visible" ON public.service_attribute_values;
CREATE POLICY "service attrs visible"
  ON public.service_attribute_values
  FOR SELECT
  USING (
    EXISTS (
      SELECT 1
      FROM public.services sv
      WHERE sv.id = service_attribute_values.service_id
        AND (
          (sv.status = 'published' AND sv.quota_paused_at IS NULL AND public.seller_is_public(sv.seller_id))
          OR public.owns_seller(sv.seller_id)
          OR public.is_admin()
        )
    )
  );

-- 3. Part A: Backend Read-Only Lock for Dimmed Free-Plan Items & Child Tables
CREATE OR REPLACE FUNCTION public.enforce_dimmed_item_readonly_child()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_status public.listing_status;
  v_paused_at timestamptz;
BEGIN
  IF coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
     OR coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
     OR coalesce(current_setting('app.admin_taxonomy_repair', true), '') = 'true'
     OR public.is_admin()
     OR auth.uid() IS NULL THEN
    RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
  END IF;

  IF TG_TABLE_NAME IN ('listing_media', 'listing_attribute_values') THEN
    SELECT l.status, l.quota_paused_at
    INTO v_status, v_paused_at
    FROM public.listings l
    WHERE l.id = coalesce(
      CASE WHEN TG_OP = 'DELETE' THEN OLD.listing_id ELSE NEW.listing_id END,
      OLD.listing_id
    );

    IF v_status = 'published' AND v_paused_at IS NOT NULL THEN
      RAISE EXCEPTION 'FREE_ENTITLEMENT_READONLY: Dimmed free-plan products cannot be edited until promoted or covered by an active entitlement.';
    END IF;
  ELSIF TG_TABLE_NAME IN ('service_media', 'service_attribute_values') THEN
    SELECT sv.status, sv.quota_paused_at
    INTO v_status, v_paused_at
    FROM public.services sv
    WHERE sv.id = coalesce(
      CASE WHEN TG_OP = 'DELETE' THEN OLD.service_id ELSE NEW.service_id END,
      OLD.service_id
    );

    IF v_status = 'published' AND v_paused_at IS NOT NULL THEN
      RAISE EXCEPTION 'FREE_ENTITLEMENT_READONLY: Dimmed free-plan services cannot be edited until promoted or covered by an active entitlement.';
    END IF;
  END IF;

  RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
END;
$function$;

DROP TRIGGER IF EXISTS a00_dimmed_readonly_guard ON public.listing_media;
CREATE TRIGGER a00_dimmed_readonly_guard
  BEFORE INSERT OR UPDATE OR DELETE ON public.listing_media
  FOR EACH ROW EXECUTE FUNCTION public.enforce_dimmed_item_readonly_child();

DROP TRIGGER IF EXISTS a00_dimmed_readonly_guard ON public.listing_attribute_values;
CREATE TRIGGER a00_dimmed_readonly_guard
  BEFORE INSERT OR UPDATE OR DELETE ON public.listing_attribute_values
  FOR EACH ROW EXECUTE FUNCTION public.enforce_dimmed_item_readonly_child();

DROP TRIGGER IF EXISTS a00_dimmed_readonly_guard ON public.service_media;
CREATE TRIGGER a00_dimmed_readonly_guard
  BEFORE INSERT OR UPDATE OR DELETE ON public.service_media
  FOR EACH ROW EXECUTE FUNCTION public.enforce_dimmed_item_readonly_child();

DROP TRIGGER IF EXISTS a00_dimmed_readonly_guard ON public.service_attribute_values;
CREATE TRIGGER a00_dimmed_readonly_guard
  BEFORE INSERT OR UPDATE OR DELETE ON public.service_attribute_values
  FOR EACH ROW EXECUTE FUNCTION public.enforce_dimmed_item_readonly_child();

CREATE OR REPLACE FUNCTION public.listings_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  s public.sellers;
  admin boolean := public.is_admin() OR auth.uid() IS NULL;
  cat_niche uuid; cat_name text; sub_name text; niche_name text; store_name text; st_city text; st_state text;
  missing text; img_count int; attrs_txt text;
  becoming_published boolean;
  has_family_schema boolean := false;
BEGIN
  IF tg_op = 'UPDATE'
     AND (
       coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
       OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
     )
     AND new.status = old.status
     AND new.title = old.title
     AND new.seller_id = old.seller_id THEN
    RETURN new;
  END IF;

  IF tg_op = 'UPDATE'
     AND old.status = 'published'
     AND old.quota_paused_at IS NOT NULL
     AND NOT admin
     AND coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true' THEN
    RAISE EXCEPTION 'FREE_ENTITLEMENT_READONLY: Dimmed free-plan products cannot be edited until promoted or covered by an active entitlement.';
  END IF;

  SELECT * INTO s FROM public.sellers WHERE id = new.seller_id;
  IF s.id IS NULL THEN RAISE EXCEPTION 'INVALID_SELLER'; END IF;
  IF NOT admin AND s.owner_id <> auth.uid() THEN RAISE EXCEPTION 'FORBIDDEN: not your listing'; END IF;
  IF tg_op = 'UPDATE' AND new.seller_id <> old.seller_id THEN RAISE EXCEPTION 'LOCKED: listing seller cannot change'; END IF;
  new.kind := s.mode;

  SELECT c.niche_id, c.name, n.name INTO cat_niche, cat_name, niche_name
  FROM public.categories c JOIN public.niches n ON n.id = c.niche_id
  WHERE c.id = new.category_id;
  IF cat_niche IS DISTINCT FROM s.niche_id THEN RAISE EXCEPTION 'CATEGORY_OUTSIDE_NICHE: category is not in your seller niche'; END IF;
  IF new.subcategory_id IS NOT NULL THEN
    SELECT name INTO sub_name FROM public.subcategories WHERE id = new.subcategory_id AND category_id = new.category_id;
    IF sub_name IS NULL THEN RAISE EXCEPTION 'SUBCATEGORY_MISMATCH: subcategory does not belong to category'; END IF;
  END IF;
  IF new.family_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.product_families WHERE id = new.family_id AND seller_id = new.seller_id) THEN
    RAISE EXCEPTION 'FAMILY_MISMATCH: family belongs to another seller';
  END IF;

  IF NOT admin THEN
    IF new.status = 'rejected' AND (tg_op = 'INSERT' OR old.status <> 'rejected') THEN RAISE EXCEPTION 'FORBIDDEN: only admins can reject'; END IF;
    IF tg_op = 'UPDATE' AND old.status = 'rejected' AND new.status = 'published' THEN RAISE EXCEPTION 'REJECTED: edit and resubmit as draft first'; END IF;
    IF tg_op = 'UPDATE' AND new.moderation_note IS DISTINCT FROM old.moderation_note THEN RAISE EXCEPTION 'FORBIDDEN: moderation note is admin-only'; END IF;
  END IF;

  IF tg_op = 'INSERT' AND (new.slug IS NULL OR new.slug = '') THEN
    new.slug := left(public.slugify(new.title), 80) || '-' || substr(replace(new.id::text,'-',''), 1, 6);
  END IF;

  SELECT display_name, city, state INTO store_name, st_city, st_state FROM public.storefronts WHERE seller_id = new.seller_id;
  new.city := coalesce(nullif(new.city,''), st_city);
  new.state := coalesce(nullif(new.state,''), st_state);

  becoming_published := new.status = 'published' AND (tg_op = 'INSERT' OR old.status <> 'published');

  IF new.status <> 'published' THEN
    new.quota_paused_at := NULL;
    new.quota_pause_reason := NULL;
  END IF;

  IF new.status = 'published' THEN
    IF tg_op = 'INSERT' THEN RAISE EXCEPTION 'PUBLISH_REQUIRES_DRAFT: save as draft and add media first'; END IF;
    IF s.status <> 'active' THEN RAISE EXCEPTION 'SELLER_SUSPENDED: seller is not active'; END IF;
    IF s.mode = 'product' AND new.price_ngn IS NULL THEN RAISE EXCEPTION 'MISSING_FIELDS: price'; END IF;
    IF (coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true')
       AND (becoming_published OR (auth.uid() IS NOT NULL AND (new.category_id IS DISTINCT FROM old.category_id OR new.subcategory_id IS DISTINCT FROM old.subcategory_id OR new.catalogue_family_id IS DISTINCT FROM old.catalogue_family_id))) THEN
      IF new.catalogue_family_id IS NOT NULL THEN
        SELECT EXISTS (
          SELECT 1 FROM public.attribute_definitions af
          WHERE af.family_id = new.catalogue_family_id AND af.is_active
        ) INTO has_family_schema;
      END IF;

      SELECT string_agg(a.key, ',' ORDER BY a.sort_order) INTO missing
        FROM public.attribute_definitions a
        WHERE a.is_required AND a.is_active
          AND (
            CASE
              WHEN has_family_schema THEN a.family_id = new.catalogue_family_id
              ELSE a.family_id IS NULL
                   AND a.category_id = new.category_id
                   AND (a.subcategory_id IS NULL OR a.subcategory_id = new.subcategory_id)
            END
          )
          AND NOT EXISTS (SELECT 1 FROM public.listing_attribute_values v WHERE v.listing_id = new.id AND v.attribute_id = a.id);
      IF missing IS NOT NULL THEN RAISE EXCEPTION 'MISSING_ATTRIBUTES: %', missing; END IF;
      IF NOT EXISTS (SELECT 1 FROM public.listing_media lm JOIN public.media_assets m ON m.id = lm.media_id WHERE lm.listing_id = new.id AND lm.role = 'primary' AND m.kind = 'image') THEN
        RAISE EXCEPTION 'MISSING_PRIMARY_IMAGE: a primary image is required';
      END IF;
    END IF;

    IF becoming_published THEN
      new.quota_paused_at := NULL;
      new.quota_pause_reason := NULL;
      new.published_at := coalesce(new.published_at, now());
      new.last_discovery_refresh_at := coalesce(new.last_discovery_refresh_at, new.published_at, now());
    END IF;
  END IF;

  IF new.last_discovery_refresh_at IS NULL THEN
    new.last_discovery_refresh_at := coalesce(new.published_at, new.created_at, now());
  END IF;

  SELECT string_agg(coalesce(v.value_text, v.value_number::text || coalesce(' ' || a.unit, ''), CASE WHEN v.value_bool THEN a.label END), ' ')
    INTO attrs_txt FROM public.listing_attribute_values v JOIN public.attribute_definitions a ON a.id = v.attribute_id WHERE v.listing_id = new.id;
  SELECT count(*) INTO img_count FROM public.listing_media WHERE listing_id = new.id;

  new.quality_score := least(10, (CASE WHEN char_length(new.description) >= 80 THEN 3 ELSE 0 END) + least(img_count, 4) + (CASE WHEN attrs_txt IS NOT NULL THEN 3 ELSE 0 END));
  new.search_text := lower(concat_ws(' ', new.title, cat_name, sub_name, niche_name, store_name, new.city, new.state, attrs_txt));
  new.search_tsv :=
      setweight(to_tsvector('english', coalesce(new.title,'')), 'A')
   || setweight(to_tsvector('english', concat_ws(' ', cat_name, sub_name, niche_name)), 'B')
   || setweight(to_tsvector('simple', coalesce(store_name,'')), 'B')
   || setweight(to_tsvector('english', concat_ws(' ', attrs_txt, new.city, new.state)), 'C')
   || setweight(to_tsvector('english', coalesce(new.description,'')), 'D');
  new.updated_at := now();

  IF tg_op = 'UPDATE' AND new.status <> old.status AND auth.uid() IS NOT NULL AND s.owner_id <> auth.uid() THEN
    PERFORM public.write_audit('listing.status', 'listing', new.id, jsonb_build_object('from', old.status, 'to', new.status, 'note', new.moderation_note));
  END IF;
  RETURN new;
END;
$function$;

CREATE OR REPLACE FUNCTION public.service_quota_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  becoming_published boolean;
  admin boolean := public.is_admin() OR auth.uid() IS NULL;
BEGIN
  IF tg_op = 'UPDATE'
     AND (
       coalesce(current_setting('app.in_discovery_refresh', true), '') = 'true'
       OR coalesce(current_setting('app.in_quota_reconciliation', true), '') = 'true'
     )
     AND NEW.status = OLD.status
     AND NEW.seller_id = OLD.seller_id THEN
    RETURN NEW;
  END IF;

  IF tg_op = 'UPDATE'
     AND OLD.status = 'published'
     AND OLD.quota_paused_at IS NOT NULL
     AND NOT admin
     AND coalesce(current_setting('app.admin_taxonomy_repair', true), '') <> 'true' THEN
    RAISE EXCEPTION 'FREE_ENTITLEMENT_READONLY: Dimmed free-plan services cannot be edited until promoted or covered by an active entitlement.';
  END IF;

  IF NEW.status <> 'published' THEN
    NEW.quota_paused_at := NULL;
    NEW.quota_pause_reason := NULL;
    RETURN NEW;
  END IF;

  becoming_published := (TG_OP = 'INSERT' OR OLD.status <> 'published');
  IF becoming_published THEN
    PERFORM 1 FROM public.sellers WHERE id = NEW.seller_id FOR UPDATE;
    NEW.quota_paused_at := NULL;
    NEW.quota_pause_reason := NULL;
    NEW.published_at := coalesce(NEW.published_at, now());
    NEW.last_discovery_refresh_at := coalesce(NEW.last_discovery_refresh_at, NEW.published_at, now());
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.save_listing_with_attributes(
  p_listing_id uuid,
  p_payload jsonb,
  p_attributes jsonb DEFAULT '[]'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
DECLARE
  v_listing public.listings;
  v_original_status public.listing_status;
  v_seller_id uuid;
BEGIN
  IF jsonb_typeof(coalesce(p_attributes, '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'INVALID_ATTRIBUTES_PAYLOAD';
  END IF;
  v_seller_id := nullif(p_payload->>'seller_id', '')::uuid;
  IF v_seller_id IS NULL OR NOT public.owns_seller(v_seller_id) THEN
    RAISE EXCEPTION 'FORBIDDEN: not your listing';
  END IF;

  IF p_listing_id IS NULL THEN
    INSERT INTO public.listings (
      seller_id, title, description, category_id, subcategory_id, catalogue_family_id,
      location_country, location_city_id, city, state, address_line, origin_country,
      currency_code, amount, price_unit, is_starting_price, slug, status
    ) VALUES (
      v_seller_id, coalesce(p_payload->>'title', ''), coalesce(p_payload->>'description', ''),
      (p_payload->>'category_id')::uuid, nullif(p_payload->>'subcategory_id', '')::uuid,
      nullif(p_payload->>'catalogue_family_id', '')::uuid, nullif(p_payload->>'location_country', ''),
      nullif(p_payload->>'location_city_id', '')::uuid, nullif(p_payload->>'city', ''),
      nullif(p_payload->>'state', ''), nullif(p_payload->>'address_line', ''),
      nullif(p_payload->>'origin_country', ''), nullif(p_payload->>'currency_code', ''),
      nullif(p_payload->>'amount', '')::numeric, nullif(p_payload->>'price_unit', ''),
      coalesce((p_payload->>'is_starting_price')::boolean, false), '', 'draft'
    ) RETURNING * INTO v_listing;
    v_original_status := 'draft';
  ELSE
    SELECT * INTO v_listing FROM public.listings WHERE id = p_listing_id FOR UPDATE;
    IF NOT FOUND OR v_listing.seller_id <> v_seller_id THEN
      RAISE EXCEPTION 'FORBIDDEN: listing does not belong to this seller';
    END IF;
    IF v_listing.status = 'published'
       AND v_listing.quota_paused_at IS NOT NULL
       AND NOT public.is_admin()
       AND auth.uid() IS NOT NULL THEN
      RAISE EXCEPTION 'FREE_ENTITLEMENT_READONLY: Dimmed free-plan products cannot be edited until promoted or covered by an active entitlement.';
    END IF;
    v_original_status := v_listing.status;
    IF v_original_status = 'published' THEN
      UPDATE public.listings SET status = 'draft' WHERE id = p_listing_id;
    END IF;
    UPDATE public.listings
    SET title = coalesce(p_payload->>'title', title),
        description = coalesce(p_payload->>'description', description),
        category_id = (p_payload->>'category_id')::uuid,
        subcategory_id = nullif(p_payload->>'subcategory_id', '')::uuid,
        catalogue_family_id = nullif(p_payload->>'catalogue_family_id', '')::uuid,
        location_country = nullif(p_payload->>'location_country', ''),
        location_city_id = nullif(p_payload->>'location_city_id', '')::uuid,
        city = nullif(p_payload->>'city', ''),
        state = nullif(p_payload->>'state', ''),
        address_line = nullif(p_payload->>'address_line', ''),
        origin_country = nullif(p_payload->>'origin_country', ''),
        currency_code = nullif(p_payload->>'currency_code', ''),
        amount = nullif(p_payload->>'amount', '')::numeric,
        price_unit = nullif(p_payload->>'price_unit', ''),
        is_starting_price = coalesce((p_payload->>'is_starting_price')::boolean, false)
    WHERE id = p_listing_id
    RETURNING * INTO v_listing;
  END IF;

  DELETE FROM public.listing_attribute_values lav
  WHERE lav.listing_id = v_listing.id
    AND NOT EXISTS (
      SELECT 1 FROM jsonb_to_recordset(coalesce(p_attributes, '[]'::jsonb)) AS x(attribute_id uuid)
      WHERE x.attribute_id = lav.attribute_id
    );

  INSERT INTO public.listing_attribute_values (listing_id, attribute_id, value_text, value_number, value_bool)
  SELECT v_listing.id, x.attribute_id, x.value_text, x.value_number, x.value_bool
  FROM jsonb_to_recordset(coalesce(p_attributes, '[]'::jsonb))
    AS x(attribute_id uuid, value_text text, value_number numeric, value_bool boolean)
  ON CONFLICT (listing_id, attribute_id) DO UPDATE
  SET value_text = EXCLUDED.value_text,
      value_number = EXCLUDED.value_number,
      value_bool = EXCLUDED.value_bool;

  IF v_original_status = 'published' THEN
    UPDATE public.listings SET status = 'published' WHERE id = v_listing.id;
  END IF;
  SELECT * INTO v_listing FROM public.listings WHERE id = v_listing.id;
  RETURN to_jsonb(v_listing);
END;
$function$;

-- 4. Parts B/C/D: Account-Wide Promotion Table & Click Events Extension
CREATE TABLE IF NOT EXISTS public.seller_account_promotions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  tier_id uuid NOT NULL REFERENCES public.coin_promotion_tiers(id),
  country_code text NOT NULL,
  tuner_step_order integer NOT NULL CHECK (tuner_step_order BETWEEN 1 AND 20),
  click_price_fiat numeric(12, 2) NOT NULL CHECK (click_price_fiat > 0),
  click_coin_cost integer NOT NULL CHECK (click_coin_cost > 0),
  refresh_interval_hours integer NOT NULL CHECK (refresh_interval_hours >= 1 AND refresh_interval_hours <= 720),
  tier_code text NOT NULL,
  tier_label text NOT NULL,
  ring_key text NOT NULL,
  icon_key text NULL,
  banner_label text NOT NULL DEFAULT '',
  status text NOT NULL DEFAULT 'saved' CHECK (status IN ('saved', 'active', 'paused')),
  pause_reason text NULL,
  budget_coins integer NOT NULL DEFAULT 0 CHECK (budget_coins >= 0),
  spent_coins integer NOT NULL DEFAULT 0 CHECK (spent_coins >= 0),
  clicks_charged_count integer NOT NULL DEFAULT 0 CHECK (clicks_charged_count >= 0),
  pricing_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  last_saved_at timestamptz NULL,
  activated_at timestamptz NULL,
  paused_at timestamptz NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_seller_account_promotions_seller UNIQUE (seller_id)
);

CREATE INDEX IF NOT EXISTS idx_seller_account_promotions_status
  ON public.seller_account_promotions (status, seller_id);

ALTER TABLE public.seller_account_promotions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Seller or owner can view account promotion" ON public.seller_account_promotions;
CREATE POLICY "Seller or owner can view account promotion"
  ON public.seller_account_promotions
  FOR SELECT
  USING (user_id = auth.uid() OR public.owns_seller(seller_id) OR public.is_owner() OR public.is_support_reader());

-- Extend promotion_click_events safely so clicks can attach to seller_account_promotions
-- while preserving all historical listing_promotions rows intact.
ALTER TABLE public.promotion_click_events
  ALTER COLUMN promotion_id DROP NOT NULL,
  ADD COLUMN IF NOT EXISTS account_promotion_id uuid NULL REFERENCES public.seller_account_promotions(id) ON DELETE CASCADE;

DO $$
BEGIN
  ALTER TABLE public.promotion_click_events DROP CONSTRAINT IF EXISTS promotion_click_events_promo_ref_check;
  ALTER TABLE public.promotion_click_events
    ADD CONSTRAINT promotion_click_events_promo_ref_check
    CHECK (promotion_id IS NOT NULL OR account_promotion_id IS NOT NULL);
EXCEPTION WHEN OTHERS THEN
  NULL;
END $$;

CREATE INDEX IF NOT EXISTS idx_promotion_click_acct_dedupe
  ON public.promotion_click_events (account_promotion_id, coalesce(listing_id, service_id), session_id, status, created_at DESC)
  WHERE account_promotion_id IS NOT NULL AND session_id IS NOT NULL;

-- Migrate existing open listing_promotions (e.g. D&O Phones Step 10) into seller_account_promotions
-- without deleting historical listing_promotions records.
INSERT INTO public.seller_account_promotions (
  seller_id, user_id, tier_id, country_code, tuner_step_order, click_price_fiat,
  click_coin_cost, refresh_interval_hours, tier_code, tier_label, ring_key, icon_key,
  banner_label, status, pause_reason, budget_coins, spent_coins, clicks_charged_count,
  pricing_snapshot, last_saved_at, activated_at, paused_at, created_at, updated_at
)
SELECT DISTINCT ON (lp.seller_id)
  lp.seller_id,
  lp.user_id,
  lp.tier_id,
  lp.country_code,
  lp.tuner_step_order,
  lp.click_price_fiat,
  lp.click_coin_cost,
  lp.refresh_interval_hours,
  lp.tier_code,
  lp.tier_label,
  lp.ring_key,
  public._resolve_promotion_icon_key(lp.tier_code),
  lp.banner_label,
  CASE
    WHEN lp.status = 'active'
     AND EXISTS (
       SELECT 1 FROM public.wallets w
       WHERE w.user_id = lp.user_id AND w.status = 'active' AND (w.balance - w.reserved_balance) >= lp.click_coin_cost
     )
    THEN 'active'
    ELSE 'paused'
  END,
  CASE
    WHEN lp.status = 'active'
     AND NOT EXISTS (
       SELECT 1 FROM public.wallets w
       WHERE w.user_id = lp.user_id AND w.status = 'active' AND (w.balance - w.reserved_balance) >= lp.click_coin_cost
     )
    THEN 'insufficient_balance'
    WHEN lp.status <> 'active' THEN 'seller_paused'
    ELSE NULL
  END,
  coalesce(lp.budget_coins, 0),
  coalesce(lp.spent_coins, 0),
  coalesce(lp.clicks_charged_count, 0),
  lp.pricing_snapshot,
  lp.updated_at,
  lp.activated_at,
  lp.paused_at,
  lp.created_at,
  now()
FROM public.listing_promotions lp
WHERE lp.status IN ('active', 'saved', 'paused')
ORDER BY lp.seller_id, (lp.status = 'active') DESC, lp.tuner_step_order DESC, lp.updated_at DESC
ON CONFLICT (seller_id) DO NOTHING;

-- 5. Update reconcile_seller_quota_states to enforce account-wide promotion,
--    low-balance auto-pause, paid subscriber protection, and deterministic free 1-active entitlement.
CREATE OR REPLACE FUNCTION public.reconcile_seller_quota_states(p_seller_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_seller public.sellers%ROWTYPE;
  v_acct_promo public.seller_account_promotions%ROWTYPE;
  v_wallet public.wallets%ROWTYPE;
  v_spendable bigint := 0;
  v_has_active_account_promo boolean := false;
  v_has_active_sub boolean := false;
  v_weights jsonb;
  v_free_mult numeric(8,4) := 0.1000;
  v_prot_mult numeric(8,4) := 0.5000;
  v_paid_mult numeric(8,4) := 1.0000;
  v_step_inc numeric(8,4) := 0.2500;
  v_promo_mult numeric(8,4);
  v_prod_quota integer := 0;
  v_svc_quota integer := 0;
  v_listings_paused integer := 0;
  v_listings_restored integer := 0;
  v_services_paused integer := 0;
  v_services_restored integer := 0;
  v_pause_reason text;
  v_designated_listing uuid;
  v_designated_service uuid;
  v_use_free_single boolean := false;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
BEGIN
  IF p_seller_id IS NULL THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'missing_seller_id');
  END IF;

  SELECT * INTO v_seller
  FROM public.sellers
  WHERE id = p_seller_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN jsonb_build_object('ok', false, 'reason', 'seller_not_found');
  END IF;

  SELECT value INTO v_weights FROM public.app_settings WHERE key = 'discovery_visibility_weights';
  IF v_weights IS NOT NULL THEN
    v_free_mult := coalesce((v_weights->>'free_multiplier')::numeric, 0.1000);
    v_prot_mult := coalesce((v_weights->>'protected_multiplier')::numeric, 0.5000);
    v_paid_mult := coalesce((v_weights->>'paid_baseline')::numeric, 1.0000);
    v_step_inc := coalesce((v_weights->>'promoted_step_increment')::numeric, 0.2500);
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM public.seller_subscriptions ss
    WHERE ss.seller_id = p_seller_id
      AND ss.status = 'active'
      AND ss.starts_at <= now()
      AND ss.expires_at > now()
  ) INTO v_has_active_sub;

  SELECT * INTO v_acct_promo
  FROM public.seller_account_promotions
  WHERE seller_id = p_seller_id
  FOR UPDATE;

  IF v_acct_promo.id IS NOT NULL AND v_acct_promo.status = 'active' THEN
    SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_acct_promo.user_id;
    v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);
    IF v_seller.status = 'active'
       AND v_wallet.id IS NOT NULL
       AND v_wallet.status = 'active'
       AND v_spendable >= v_acct_promo.click_coin_cost THEN
      v_has_active_account_promo := true;
    ELSE
      UPDATE public.seller_account_promotions
      SET status = 'paused',
          pause_reason = CASE WHEN v_seller.status <> 'active' THEN 'seller_inactive' ELSE 'insufficient_balance' END,
          paused_at = now(),
          updated_at = now()
      WHERE id = v_acct_promo.id
      RETURNING * INTO v_acct_promo;
      v_has_active_account_promo := false;
    END IF;
  END IF;

  v_use_free_single := (
    v_seller.keep_showroom_active = false
    AND NOT v_has_active_sub
    AND v_seller.visibility_mode = 'free'
    AND NOT v_has_active_account_promo
  );

  BEGIN
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);

    IF v_seller.status <> 'active' THEN
      UPDATE public.listings
      SET quota_paused_at = coalesce(quota_paused_at, now()),
          quota_pause_reason = 'seller_inactive',
          is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id AND status = 'published' AND (quota_paused_at IS NULL OR is_promoted = true);
      GET DIAGNOSTICS v_listings_paused = ROW_COUNT;

      UPDATE public.services
      SET quota_paused_at = coalesce(quota_paused_at, now()),
          quota_pause_reason = 'seller_inactive',
          is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id AND status = 'published' AND (quota_paused_at IS NULL OR is_promoted = true);
      GET DIAGNOSTICS v_services_paused = ROW_COUNT;

      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      RETURN jsonb_build_object('ok', true, 'seller_id', p_seller_id, 'mode', 'seller_inactive', 'listings_paused', v_listings_paused, 'services_paused', v_services_paused);
    END IF;

    IF v_has_active_account_promo THEN
      v_promo_mult := round((v_paid_mult + v_acct_promo.tuner_step_order * v_step_inc)::numeric, 4);

      WITH promoted_l AS (
        UPDATE public.listings
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            is_promoted = true,
            active_promotion_id = v_acct_promo.id,
            promotion_tier_step = v_acct_promo.tuner_step_order,
            visibility_tier = 'promoted',
            visibility_multiplier = v_promo_mult
        WHERE seller_id = p_seller_id
          AND status = 'published'
          AND (
            quota_paused_at IS NOT NULL
            OR is_promoted = false
            OR active_promotion_id IS DISTINCT FROM v_acct_promo.id
            OR promotion_tier_step IS DISTINCT FROM v_acct_promo.tuner_step_order
            OR visibility_tier IS DISTINCT FROM 'promoted'
            OR visibility_multiplier IS DISTINCT FROM v_promo_mult
          )
        RETURNING id
      )
      SELECT count(*) INTO v_listings_restored FROM promoted_l;

      WITH promoted_s AS (
        UPDATE public.services
        SET quota_paused_at = NULL,
            quota_pause_reason = NULL,
            is_promoted = true,
            active_promotion_id = v_acct_promo.id,
            promotion_tier_step = v_acct_promo.tuner_step_order,
            visibility_tier = 'promoted',
            visibility_multiplier = v_promo_mult
        WHERE seller_id = p_seller_id
          AND status = 'published'
          AND (
            quota_paused_at IS NOT NULL
            OR is_promoted = false
            OR active_promotion_id IS DISTINCT FROM v_acct_promo.id
            OR promotion_tier_step IS DISTINCT FROM v_acct_promo.tuner_step_order
            OR visibility_tier IS DISTINCT FROM 'promoted'
            OR visibility_multiplier IS DISTINCT FROM v_promo_mult
          )
        RETURNING id
      )
      SELECT count(*) INTO v_services_restored FROM promoted_s;

      -- Keep refresh schedules synced with account-wide promotion refresh interval
      INSERT INTO public.listing_refresh_schedules (
        item_kind, listing_id, seller_id, interval_hours, last_refresh_at, next_refresh_at, refresh_status, pause_reason
      )
      SELECT
        'product'::public.seller_mode,
        l.id,
        l.seller_id,
        v_acct_promo.refresh_interval_hours,
        coalesce(l.last_discovery_refresh_at, l.published_at, now()),
        now() + make_interval(hours => v_acct_promo.refresh_interval_hours),
        'active',
        NULL
      FROM public.listings l
      WHERE l.seller_id = p_seller_id AND l.status = 'published'
      ON CONFLICT (listing_id) DO UPDATE
      SET interval_hours = EXCLUDED.interval_hours,
          next_refresh_at = now() + make_interval(hours => EXCLUDED.interval_hours),
          refresh_status = 'active',
          pause_reason = NULL,
          updated_at = now();

      INSERT INTO public.listing_refresh_schedules (
        item_kind, service_id, seller_id, interval_hours, last_refresh_at, next_refresh_at, refresh_status, pause_reason
      )
      SELECT
        'service'::public.seller_mode,
        sv.id,
        sv.seller_id,
        v_acct_promo.refresh_interval_hours,
        coalesce(sv.last_discovery_refresh_at, sv.published_at, now()),
        now() + make_interval(hours => v_acct_promo.refresh_interval_hours),
        'active',
        NULL
      FROM public.services sv
      WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
      ON CONFLICT (service_id) DO UPDATE
      SET interval_hours = EXCLUDED.interval_hours,
          next_refresh_at = now() + make_interval(hours => EXCLUDED.interval_hours),
          refresh_status = 'active',
          pause_reason = NULL,
          updated_at = now();

    ELSE
      -- Clear any active promotion metadata cleanly when account promotion is paused/inactive
      UPDATE public.listings
      SET is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id
        AND (is_promoted = true OR active_promotion_id IS NOT NULL OR promotion_tier_step IS NOT NULL);

      UPDATE public.services
      SET is_promoted = false,
          active_promotion_id = NULL,
          promotion_tier_step = NULL
      WHERE seller_id = p_seller_id
        AND (is_promoted = true OR active_promotion_id IS NOT NULL OR promotion_tier_step IS NOT NULL);

      IF NOT v_has_active_sub AND v_seller.keep_showroom_active = false THEN
        UPDATE public.listing_refresh_schedules
        SET refresh_status = 'paused',
            pause_reason = 'promotion_inactive',
            updated_at = now()
        WHERE seller_id = p_seller_id AND refresh_status = 'active';
      END IF;

      IF v_use_free_single THEN
        SELECT l.id INTO v_designated_listing
        FROM public.listings l
        WHERE l.id = v_seller.free_active_listing_id
          AND l.seller_id = p_seller_id
          AND l.status = 'published'
        LIMIT 1;

        IF v_designated_listing IS NULL THEN
          SELECT l.id INTO v_designated_listing
          FROM public.listings l
          WHERE l.seller_id = p_seller_id
            AND l.status = 'published'
          ORDER BY coalesce(l.published_at, l.created_at) ASC, l.created_at ASC, l.id ASC
          LIMIT 1;

          UPDATE public.sellers
          SET free_active_listing_id = v_designated_listing
          WHERE id = p_seller_id AND free_active_listing_id IS DISTINCT FROM v_designated_listing;
        END IF;

        SELECT sv.id INTO v_designated_service
        FROM public.services sv
        WHERE sv.id = v_seller.free_active_service_id
          AND sv.seller_id = p_seller_id
          AND sv.status = 'published'
        LIMIT 1;

        IF v_designated_service IS NULL THEN
          SELECT sv.id INTO v_designated_service
          FROM public.services sv
          WHERE sv.seller_id = p_seller_id
            AND sv.status = 'published'
          ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.created_at ASC, sv.id ASC
          LIMIT 1;

          UPDATE public.sellers
          SET free_active_service_id = v_designated_service
          WHERE id = p_seller_id AND free_active_service_id IS DISTINCT FROM v_designated_service;
        END IF;

        WITH paused AS (
          UPDATE public.listings
          SET quota_paused_at = coalesce(quota_paused_at, now()),
              quota_pause_reason = 'free_visibility_entitlement',
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND id IS DISTINCT FROM v_designated_listing
            AND (quota_paused_at IS NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        ),
        restored AS (
          UPDATE public.listings
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND id = v_designated_listing
            AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        )
        SELECT (SELECT count(*) FROM paused), (SELECT count(*) FROM restored)
        INTO v_listings_paused, v_listings_restored;

        WITH paused_s AS (
          UPDATE public.services
          SET quota_paused_at = coalesce(quota_paused_at, now()),
              quota_pause_reason = 'free_visibility_entitlement',
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND id IS DISTINCT FROM v_designated_service
            AND (quota_paused_at IS NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        ),
        restored_s AS (
          UPDATE public.services
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = 'free',
              visibility_multiplier = v_free_mult
          WHERE seller_id = p_seller_id
            AND status = 'published'
            AND id = v_designated_service
            AND (quota_paused_at IS NOT NULL OR visibility_tier IS DISTINCT FROM 'free' OR visibility_multiplier IS DISTINCT FROM v_free_mult)
          RETURNING id
        )
        SELECT (SELECT count(*) FROM paused_s), (SELECT count(*) FROM restored_s)
        INTO v_services_paused, v_services_restored;
      ELSE
        -- Protected / active subscription / pre-transition legacy continuity preservation
        IF v_has_active_sub AND v_seller.visibility_mode = 'free' AND v_seller.keep_showroom_active = false THEN
          UPDATE public.sellers
          SET visibility_mode = 'paid_active'
          WHERE id = p_seller_id;
          v_seller.visibility_mode := 'paid_active';
        END IF;

        v_prod_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_listings'), 1));
        v_svc_quota := greatest(1, coalesce(public.seller_entitlement(p_seller_id, 'max_active_services'), 1));
        v_pause_reason := CASE WHEN v_seller.keep_showroom_active THEN 'plan_quota_exceeded' ELSE 'plan_quota_exceeded' END;

        WITH ranked AS (
          SELECT
            l.id,
            row_number() OVER (ORDER BY coalesce(l.published_at, l.created_at) ASC, l.id ASC) AS rn
          FROM public.listings l
          WHERE l.seller_id = p_seller_id AND l.status = 'published'
        ),
        to_pause AS (
          UPDATE public.listings l
          SET quota_paused_at = coalesce(l.quota_paused_at, now()),
              quota_pause_reason = v_pause_reason,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked r
          WHERE l.id = r.id
            AND r.rn > v_prod_quota
            AND l.quota_paused_at IS NULL
          RETURNING l.id
        ),
        to_restore AS (
          UPDATE public.listings l
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked r
          WHERE l.id = r.id
            AND r.rn <= v_prod_quota
            AND (
              l.quota_paused_at IS NOT NULL
              OR l.visibility_tier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END
              OR l.visibility_multiplier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
            )
          RETURNING l.id
        )
        SELECT (SELECT count(*) FROM to_pause), (SELECT count(*) FROM to_restore)
        INTO v_listings_paused, v_listings_restored;

        WITH ranked_s AS (
          SELECT
            sv.id,
            row_number() OVER (ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.id ASC) AS rn
          FROM public.services sv
          WHERE sv.seller_id = p_seller_id AND sv.status = 'published'
        ),
        to_pause_s AS (
          UPDATE public.services sv
          SET quota_paused_at = coalesce(sv.quota_paused_at, now()),
              quota_pause_reason = v_pause_reason,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked_s r
          WHERE sv.id = r.id
            AND r.rn > v_svc_quota
            AND sv.quota_paused_at IS NULL
          RETURNING sv.id
        ),
        to_restore_s AS (
          UPDATE public.services sv
          SET quota_paused_at = NULL,
              quota_pause_reason = NULL,
              visibility_tier = CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END,
              visibility_multiplier = CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
          FROM ranked_s r
          WHERE sv.id = r.id
            AND r.rn <= v_svc_quota
            AND (
              sv.quota_paused_at IS NOT NULL
              OR sv.visibility_tier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN 'protected' ELSE 'paid_active' END
              OR sv.visibility_multiplier IS DISTINCT FROM CASE WHEN v_seller.keep_showroom_active THEN v_prot_mult ELSE v_paid_mult END
            )
          RETURNING sv.id
        )
        SELECT (SELECT count(*) FROM to_pause_s), (SELECT count(*) FROM to_restore_s)
        INTO v_services_paused, v_services_restored;
      END IF;
    END IF;

    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    RAISE;
  END;

  IF (v_listings_paused + v_listings_restored + v_services_paused + v_services_restored) > 0 THEN
    BEGIN
      PERFORM public.refresh_geo_seo_landing_stats();
    EXCEPTION WHEN OTHERS THEN
      RAISE WARNING '[reconcile_seller_quota_states] geo_seo refresh skipped: %', SQLERRM;
    END;
  END IF;

  RETURN jsonb_build_object(
    'ok', true,
    'seller_id', p_seller_id,
    'account_promotion_active', v_has_active_account_promo,
    'free_single_mode', v_use_free_single,
    'designated_free_listing_id', v_designated_listing,
    'designated_free_service_id', v_designated_service,
    'listings_paused', v_listings_paused,
    'listings_restored', v_listings_restored,
    'services_paused', v_services_paused,
    'services_restored', v_services_restored
  );
END;
$function$;

-- Sync any sellers with migrated seller_account_promotions right away
DO $$
DECLARE
  v_rec RECORD;
BEGIN
  FOR v_rec IN SELECT seller_id FROM public.seller_account_promotions LOOP
    PERFORM public.reconcile_seller_quota_states(v_rec.seller_id);
  END LOOP;
END $$;

-- 6. Parts B & D: Badge/Icon Propagation Across Feed, Search, Showroom, and Detail Pages
CREATE OR REPLACE FUNCTION public.public_active_seller_plan_marks(p_seller_ids uuid[])
RETURNS TABLE(seller_id uuid, plan_name text, icon_key text)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  WITH target_ids AS (
    SELECT DISTINCT unnest(coalesce(p_seller_ids, ARRAY[]::uuid[])) AS seller_id
  ),
  promo_badges AS (
    SELECT
      sap.seller_id,
      sap.tier_label AS plan_name,
      coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) AS icon_key,
      1 AS prio,
      sap.updated_at AS sort_at
    FROM public.seller_account_promotions sap
    JOIN public.sellers s ON s.id = sap.seller_id
    JOIN public.wallets w ON w.user_id = sap.user_id
    WHERE sap.seller_id IN (SELECT seller_id FROM target_ids)
      AND s.status = 'active'
      AND sap.status = 'active'
      AND w.status = 'active'
      AND (w.balance - w.reserved_balance) >= sap.click_coin_cost
      AND coalesce(sap.icon_key, public._resolve_promotion_icon_key(sap.tier_code)) IS NOT NULL
  ),
  sub_badges AS (
    SELECT
      ss.seller_id,
      p.name AS plan_name,
      p.icon_key,
      2 AS prio,
      ss.expires_at AS sort_at
    FROM public.seller_subscriptions ss
    JOIN public.plans p ON p.id = ss.plan_id
    WHERE ss.seller_id IN (SELECT seller_id FROM target_ids)
      AND ss.status = 'active'
      AND ss.starts_at <= now()
      AND ss.expires_at > now()
      AND p.is_active = true
      AND p.icon_key IS NOT NULL
  ),
  combined AS (
    SELECT * FROM promo_badges
    UNION ALL
    SELECT * FROM sub_badges
  )
  SELECT DISTINCT ON (c.seller_id)
    c.seller_id, c.plan_name, c.icon_key
  FROM combined c
  ORDER BY c.seller_id, c.prio ASC, c.sort_at DESC;
$function$;

GRANT EXECUTE ON FUNCTION public.public_active_seller_plan_marks(uuid[]) TO anon, authenticated;

-- Update get_discovery_feed_candidates_v2 to resolve active account promotion icons first,
-- then active subscription plan icons, clearing cleanly when paused or balance insufficient.
CREATE OR REPLACE FUNCTION public.get_discovery_feed_candidates_v2(
  p_mode text DEFAULT 'product'::text,
  p_category text DEFAULT NULL::text,
  p_subcategory text DEFAULT NULL::text,
  p_city text DEFAULT NULL::text,
  p_state text DEFAULT NULL::text,
  p_country_code text DEFAULT NULL::text,
  p_viewer_city text DEFAULT NULL::text,
  p_viewer_state text DEFAULT NULL::text,
  p_viewer_country_code text DEFAULT NULL::text,
  p_viewer_lat numeric DEFAULT NULL::numeric,
  p_viewer_lng numeric DEFAULT NULL::numeric,
  p_limit integer DEFAULT 1500
)
RETURNS TABLE(
  entity_type text, id uuid, slug text, title text, description text,
  amount numeric, currency_code text, price_unit text, is_starting_price boolean,
  city text, state text, location_country text,
  category_id uuid, category_name text, category_slug text,
  subcategory_id uuid, subcategory_name text, subcategory_slug text,
  seller_id uuid, seller_name text, seller_slug text, seller_verified boolean,
  seller_avatar_path text, seller_plan_name text, seller_plan_icon_key text,
  primary_path text, quality_score integer, published_at timestamptz,
  last_discovery_refresh_at timestamptz, distance_km numeric, location_precision text,
  location_tier integer, is_explicit_match boolean
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_target_city text := coalesce(nullif(btrim(p_city), ''), nullif(btrim(p_viewer_city), ''));
  v_target_state text := coalesce(nullif(btrim(p_state), ''), nullif(btrim(p_viewer_state), ''));
  v_target_country text := coalesce(nullif(upper(btrim(p_country_code)), ''), nullif(upper(btrim(p_viewer_country_code)), ''));
  v_target_continent text;
  v_has_explicit boolean := (
    nullif(btrim(coalesce(p_city, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_state, '')), '') IS NOT NULL OR
    nullif(btrim(coalesce(p_country_code, '')), '') IS NOT NULL
  );
BEGIN
  IF v_target_country IS NOT NULL THEN
    SELECT co.continent INTO v_target_continent FROM public.countries co WHERE co.code = v_target_country LIMIT 1;
  END IF;

  IF lower(coalesce(p_mode, 'product')) = 'service' THEN
    RETURN QUERY
    WITH svc_base AS (
      SELECT
        'service'::text AS entity_type,
        sv.id, sv.slug, sv.title, sv.description, sv.starting_price AS amount,
        coalesce(sv.currency_code, 'NGN') AS currency_code, sv.price_unit, true AS is_starting_price,
        coalesce(sv.city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(sv.city), ''), nullif(btrim(st.city), ''), item_city.name, st_city.name) AS eff_city,
        coalesce(nullif(btrim(sv.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        sv.category_id, c.name AS category_name, c.slug AS category_slug,
        sv.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS seller_avatar_path,
        coalesce(
          (SELECT pm.plan_name FROM public.public_active_seller_plan_marks(ARRAY[s.id]) pm LIMIT 1),
          NULL
        ) AS seller_plan_name,
        coalesce(
          (SELECT pm.icon_key FROM public.public_active_seller_plan_marks(ARRAY[s.id]) pm LIMIT 1),
          NULL
        ) AS seller_plan_icon_key,
        (SELECT ma.storage_path FROM public.service_media sm JOIN public.media_assets ma ON ma.id = sm.media_id WHERE sm.service_id = sv.id ORDER BY sm.position ASC LIMIT 1) AS primary_path,
        coalesce(sv.quality_score, 6)::int AS quality_score,
        sv.published_at, sv.last_discovery_refresh_at,
        coalesce(sv.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(sv.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN sv.latitude IS NOT NULL AND sv.longitude IS NOT NULL AND coalesce(sv.location_precision, 'approximate_city') = 'exact_entity' THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL AND coalesce(st.location_precision, 'approximate_city') = 'exact_storefront' THEN 'exact_storefront'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent,
        coalesce(sv.visibility_multiplier, 0.1000) AS vis_mult,
        sv.is_promoted
      FROM public.services sv
      JOIN public.sellers s ON s.id = sv.seller_id
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = sv.category_id
      LEFT JOIN public.subcategories sub ON sub.id = sv.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = sv.city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(sv.country_code)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE sv.status = 'published'
        AND sv.quota_paused_at IS NULL
        AND s.status = 'active'
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    svc_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE WHEN v_target_city IS NOT NULL AND public.geo_city_matches_target(b.eff_city_id, b.eff_city, v_target_city) THEN 1
        ELSE public.compute_location_tier(v_target_city, v_target_state, v_target_country, p_viewer_lat, p_viewer_lng, v_target_continent, b.eff_city, b.eff_state, b.eff_country, b.eff_lat, b.eff_lng, b.loc_precision, b.item_continent)
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(p_country_code))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR public.geo_city_matches_target(b.eff_city_id, b.eff_city, p_city))
        )) AS exp_match
      FROM svc_base b
    )
    SELECT r.entity_type, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit, r.is_starting_price, r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug, r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified, r.seller_avatar_path, r.seller_plan_name, r.seller_plan_icon_key, r.primary_path, r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM svc_ranked r
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
    LIMIT least(greatest(coalesce(p_limit, 1500), 1), 3000);
  ELSE
    RETURN QUERY
    WITH prod_base AS (
      SELECT
        'product'::text AS entity_type,
        l.id, l.slug, l.title, l.description, l.amount,
        coalesce(l.currency_code, 'NGN') AS currency_code, l.price_unit, l.is_starting_price,
        coalesce(l.location_city_id, st.city_id, s.city_id) AS eff_city_id,
        coalesce(nullif(btrim(l.city), ''), item_city.name, nullif(btrim(st.city), ''), st_city.name) AS eff_city,
        coalesce(nullif(btrim(l.state), ''), nullif(btrim(st.state), '')) AS eff_state,
        coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), '')) AS eff_country,
        l.category_id, c.name AS category_name, c.slug AS category_slug,
        l.subcategory_id, sub.name AS subcategory_name, sub.slug AS subcategory_slug,
        s.id AS seller_id, st.display_name AS seller_name, st.slug AS seller_slug, s.is_verified AS seller_verified,
        (SELECT ma.storage_path FROM public.media_assets ma WHERE ma.id = st.avatar_media_id) AS seller_avatar_path,
        coalesce(
          (SELECT pm.plan_name FROM public.public_active_seller_plan_marks(ARRAY[s.id]) pm LIMIT 1),
          NULL
        ) AS seller_plan_name,
        coalesce(
          (SELECT pm.icon_key FROM public.public_active_seller_plan_marks(ARRAY[s.id]) pm LIMIT 1),
          NULL
        ) AS seller_plan_icon_key,
        (SELECT ma.storage_path FROM public.listing_media lm JOIN public.media_assets ma ON ma.id = lm.media_id WHERE lm.listing_id = l.id ORDER BY (lm.role = 'primary') DESC, lm.position ASC LIMIT 1) AS primary_path,
        l.quality_score, l.published_at, l.last_discovery_refresh_at,
        coalesce(l.latitude, item_city.latitude, st.latitude, st_city.latitude) AS eff_lat,
        coalesce(l.longitude, item_city.longitude, st.longitude, st_city.longitude) AS eff_lng,
        CASE
          WHEN l.latitude IS NOT NULL AND l.longitude IS NOT NULL AND coalesce(l.location_precision, 'approximate_city') = 'exact_entity' THEN 'exact_entity'
          WHEN st.latitude IS NOT NULL AND st.longitude IS NOT NULL AND coalesce(st.location_precision, 'approximate_city') = 'exact_storefront' THEN 'exact_storefront'
          WHEN item_city.latitude IS NOT NULL OR st_city.latitude IS NOT NULL THEN 'approximate_city'
          ELSE 'unspecified'
        END AS loc_precision,
        co.continent AS item_continent,
        coalesce(l.visibility_multiplier, 0.1000) AS vis_mult,
        l.is_promoted
      FROM public.listings l
      JOIN public.sellers s ON s.id = l.seller_id
      JOIN public.storefronts st ON st.seller_id = s.id
      JOIN public.categories c ON c.id = l.category_id
      LEFT JOIN public.subcategories sub ON sub.id = l.subcategory_id
      LEFT JOIN public.cities item_city ON item_city.id = l.location_city_id
      LEFT JOIN public.cities st_city ON st_city.id = coalesce(st.city_id, s.city_id)
      LEFT JOIN public.countries co ON co.code = coalesce(nullif(upper(btrim(l.location_country)), ''), nullif(upper(btrim(st.country_code)), ''), nullif(upper(btrim(s.country_code)), ''))
      WHERE l.status = 'published'
        AND l.quota_paused_at IS NULL
        AND s.status = 'active'
        AND (nullif(btrim(coalesce(p_category, '')), '') IS NULL OR c.slug = p_category)
        AND (nullif(btrim(coalesce(p_subcategory, '')), '') IS NULL OR sub.slug = p_subcategory)
    ),
    prod_ranked AS (
      SELECT
        b.*,
        CASE WHEN p_viewer_lat IS NOT NULL AND p_viewer_lng IS NOT NULL AND b.eff_lat IS NOT NULL AND b.eff_lng IS NOT NULL THEN
          round((6371.0 * 2.0 * asin(sqrt(least(1.0, power(sin(radians(b.eff_lat - p_viewer_lat) / 2.0), 2) + cos(radians(p_viewer_lat)) * cos(radians(b.eff_lat)) * power(sin(radians(b.eff_lng - p_viewer_lng) / 2.0), 2)))))::numeric, 1)
        ELSE NULL END AS calc_distance_km,
        CASE WHEN v_target_city IS NOT NULL AND public.geo_city_matches_target(b.eff_city_id, b.eff_city, v_target_city) THEN 1
        ELSE public.compute_location_tier(v_target_city, v_target_state, v_target_country, p_viewer_lat, p_viewer_lng, v_target_continent, b.eff_city, b.eff_state, b.eff_country, b.eff_lat, b.eff_lng, b.loc_precision, b.item_continent)
        END AS calc_tier,
        (NOT v_has_explicit OR (
          (nullif(btrim(coalesce(p_country_code, '')), '') IS NULL OR upper(coalesce(b.eff_country, '')) = upper(p_country_code))
          AND (nullif(btrim(coalesce(p_state, '')), '') IS NULL OR public.normalize_state_key(b.eff_state) = public.normalize_state_key(p_state))
          AND (nullif(btrim(coalesce(p_city, '')), '') IS NULL OR public.geo_city_matches_target(b.eff_city_id, b.eff_city, p_city))
        )) AS exp_match
      FROM prod_base b
    )
    SELECT r.entity_type, r.id, r.slug, r.title, r.description, r.amount, r.currency_code, r.price_unit, r.is_starting_price, r.eff_city, r.eff_state, r.eff_country, r.category_id, r.category_name, r.category_slug, r.subcategory_id, r.subcategory_name, r.subcategory_slug, r.seller_id, r.seller_name, r.seller_slug, r.seller_verified, r.seller_avatar_path, r.seller_plan_name, r.seller_plan_icon_key, r.primary_path, r.quality_score, r.published_at, r.last_discovery_refresh_at, r.calc_distance_km, r.loc_precision, r.calc_tier, r.exp_match
    FROM prod_ranked r
    ORDER BY r.exp_match DESC, r.calc_tier ASC, r.is_promoted DESC, r.vis_mult DESC, coalesce(r.last_discovery_refresh_at, r.published_at) DESC NULLS LAST, r.id
    LIMIT least(greatest(coalesce(p_limit, 1500), 1), 3000);
  END IF;
END;
$function$;

-- 7. Parts B & C: Account-Wide Promote Listing RPCs (0-Coin Save & Activate)
CREATE OR REPLACE FUNCTION public.get_my_account_promotion()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_seller public.sellers;
  v_wallet public.wallets;
  v_promo public.seller_account_promotions;
  v_spendable bigint := 0;
  v_pub_prod int := 0;
  v_act_prod int := 0;
  v_paused_prod int := 0;
  v_pub_svc int := 0;
  v_act_svc int := 0;
  v_paused_svc int := 0;
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id LIMIT 1;
  IF v_seller.id IS NULL THEN
    RETURN jsonb_build_object(
      'has_seller', false,
      'seller_id', NULL,
      'mode', NULL,
      'wallet_spendable', 0,
      'promotion', NULL,
      'counts', jsonb_build_object(
        'published_products', 0, 'active_products', 0, 'paused_products', 0,
        'published_services', 0, 'active_services', 0, 'paused_services', 0
      )
    );
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_user_id;
  v_spendable := greatest(0, coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0));

  SELECT * INTO v_promo
  FROM public.seller_account_promotions
  WHERE seller_id = v_seller.id;

  IF v_promo.id IS NOT NULL
     AND v_promo.status = 'active'
     AND (v_wallet.id IS NULL OR v_wallet.status <> 'active' OR v_spendable < v_promo.click_coin_cost) THEN
    PERFORM public.reconcile_seller_quota_states(v_seller.id);
    SELECT * INTO v_promo FROM public.seller_account_promotions WHERE seller_id = v_seller.id;
  END IF;

  SELECT
    count(*) FILTER (WHERE status = 'published')::int,
    count(*) FILTER (WHERE status = 'published' AND quota_paused_at IS NULL)::int,
    count(*) FILTER (WHERE status = 'published' AND quota_paused_at IS NOT NULL)::int
  INTO v_pub_prod, v_act_prod, v_paused_prod
  FROM public.listings
  WHERE seller_id = v_seller.id;

  SELECT
    count(*) FILTER (WHERE status = 'published')::int,
    count(*) FILTER (WHERE status = 'published' AND quota_paused_at IS NULL)::int,
    count(*) FILTER (WHERE status = 'published' AND quota_paused_at IS NOT NULL)::int
  INTO v_pub_svc, v_act_svc, v_paused_svc
  FROM public.services
  WHERE seller_id = v_seller.id;

  RETURN jsonb_build_object(
    'has_seller', true,
    'seller_id', v_seller.id,
    'mode', v_seller.mode::text,
    'wallet_spendable', v_spendable,
    'promotion', CASE WHEN v_promo.id IS NULL THEN NULL ELSE to_jsonb(v_promo) END,
    'counts', jsonb_build_object(
      'published_products', v_pub_prod,
      'active_products', v_act_prod,
      'paused_products', v_paused_prod,
      'published_services', v_pub_svc,
      'active_services', v_act_svc,
      'paused_services', v_paused_svc
    )
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_account_promotion() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_account_promotion() TO authenticated;

CREATE OR REPLACE FUNCTION public.save_and_activate_account_promotion(
  p_tuner_step_order integer,
  p_country_code text DEFAULT 'NG'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_seller public.sellers;
  v_wallet public.wallets;
  v_rate public.coin_currency_rates;
  v_tier public.coin_promotion_tiers;
  v_promo public.seller_account_promotions;
  v_spendable bigint := 0;
  v_country text := upper(coalesce(nullif(btrim(p_country_code), ''), 'NG'));
  v_icon text;
  v_reconcile jsonb;
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id FOR UPDATE;
  IF v_seller.id IS NULL THEN
    RAISE EXCEPTION 'SELLER_REQUIRED: Open Seller Centre first before promoting your account listings.';
  END IF;
  IF v_seller.status <> 'active' THEN
    RAISE EXCEPTION 'SELLER_SUSPENDED: Your seller account must be active to promote listings.';
  END IF;

  IF p_tuner_step_order IS NULL OR p_tuner_step_order < 1 OR p_tuner_step_order > 20 THEN
    RAISE EXCEPTION 'INVALID_TUNER_STEP: Promotion step must be between 1 and 20';
  END IF;

  PERFORM public.get_or_create_wallet(v_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_user_id FOR UPDATE;
  IF v_wallet.id IS NULL OR v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE: Your wallet is not active.';
  END IF;

  v_country := upper(coalesce(nullif(v_wallet.billing_country_code, ''), v_country, 'NG'));

  SELECT * INTO v_rate
  FROM public.coin_currency_rates r
  WHERE upper(r.country_code) = v_country
    AND r.is_active = true
    AND r.effective_from <= now()
    AND (r.effective_to IS NULL OR r.effective_to > now())
  ORDER BY r.effective_from DESC
  LIMIT 1;

  IF v_rate.id IS NULL OR NOT coalesce(v_rate.promotions_enabled, false) THEN
    RAISE EXCEPTION 'PROMOTIONS_DISABLED_IN_REGION: Listing promotions are not enabled for country %', v_country;
  END IF;

  SELECT * INTO v_tier
  FROM public.coin_promotion_tiers t
  WHERE upper(t.country_code) = v_country
    AND t.tuner_step_order = p_tuner_step_order
    AND t.effective_from <= now()
    AND (t.effective_to IS NULL OR t.effective_to > now())
  ORDER BY t.effective_from DESC
  LIMIT 1;

  IF v_tier.id IS NULL OR NOT v_tier.is_active OR v_tier.click_coin_cost IS NULL OR v_tier.refresh_interval_hours IS NULL THEN
    RAISE EXCEPTION 'TIER_UNAVAILABLE: Promotion Step % is not commercially active in %', p_tuner_step_order, v_country;
  END IF;

  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);
  IF v_spendable < v_tier.click_coin_cost THEN
    RAISE EXCEPTION 'INSUFFICIENT_COINS: You need at least % spendable Zitro Coins to activate Step % (Available: %). Top up your wallet or select a lower step.',
      v_tier.click_coin_cost, v_tier.tuner_step_order, v_spendable;
  END IF;

  v_icon := public._resolve_promotion_icon_key(v_tier.tier_code);

  -- Save & activate account-wide promotion immediately while deducting 0 Coins!
  INSERT INTO public.seller_account_promotions (
    seller_id, user_id, tier_id, country_code, tuner_step_order, click_price_fiat,
    click_coin_cost, refresh_interval_hours, tier_code, tier_label, ring_key, icon_key,
    banner_label, status, pause_reason, budget_coins, pricing_snapshot,
    last_saved_at, activated_at, paused_at, updated_at
  ) VALUES (
    v_seller.id, v_user_id, v_tier.id, v_country, v_tier.tuner_step_order, v_tier.click_price_fiat,
    v_tier.click_coin_cost, v_tier.refresh_interval_hours, v_tier.tier_code, v_tier.tier_label, v_tier.ring_key, v_icon,
    v_tier.banner_label, 'active', NULL, 0, to_jsonb(v_tier),
    now(), now(), NULL, now()
  )
  ON CONFLICT (seller_id) DO UPDATE
  SET user_id = EXCLUDED.user_id,
      tier_id = EXCLUDED.tier_id,
      country_code = EXCLUDED.country_code,
      tuner_step_order = EXCLUDED.tuner_step_order,
      click_price_fiat = EXCLUDED.click_price_fiat,
      click_coin_cost = EXCLUDED.click_coin_cost,
      refresh_interval_hours = EXCLUDED.refresh_interval_hours,
      tier_code = EXCLUDED.tier_code,
      tier_label = EXCLUDED.tier_label,
      ring_key = EXCLUDED.ring_key,
      icon_key = EXCLUDED.icon_key,
      banner_label = EXCLUDED.banner_label,
      status = 'active',
      pause_reason = NULL,
      pricing_snapshot = EXCLUDED.pricing_snapshot,
      last_saved_at = now(),
      activated_at = coalesce(public.seller_account_promotions.activated_at, now()),
      paused_at = NULL,
      updated_at = now()
  RETURNING * INTO v_promo;

  v_reconcile := public.reconcile_seller_quota_states(v_seller.id);

  RETURN jsonb_build_object(
    'success', true,
    'coins_deducted', 0,
    'promotion', to_jsonb(v_promo),
    'reconciliation', v_reconcile
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.save_and_activate_account_promotion(integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_and_activate_account_promotion(integer, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.pause_account_promotion()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_seller public.sellers;
  v_promo public.seller_account_promotions;
  v_reconcile jsonb;
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id FOR UPDATE;
  IF v_seller.id IS NULL THEN
    RAISE EXCEPTION 'SELLER_REQUIRED';
  END IF;

  SELECT * INTO v_promo FROM public.seller_account_promotions WHERE seller_id = v_seller.id FOR UPDATE;
  IF v_promo.id IS NULL THEN
    RAISE EXCEPTION 'PROMOTION_NOT_FOUND';
  END IF;

  UPDATE public.seller_account_promotions
  SET status = 'paused',
      pause_reason = 'seller_paused',
      paused_at = now(),
      updated_at = now()
  WHERE id = v_promo.id
  RETURNING * INTO v_promo;

  v_reconcile := public.reconcile_seller_quota_states(v_seller.id);

  RETURN jsonb_build_object(
    'success', true,
    'promotion', to_jsonb(v_promo),
    'reconciliation', v_reconcile
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.pause_account_promotion() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.pause_account_promotion() TO authenticated;

CREATE OR REPLACE FUNCTION public.resume_account_promotion()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_seller public.sellers;
  v_promo public.seller_account_promotions;
  v_wallet public.wallets;
  v_spendable bigint := 0;
  v_reconcile jsonb;
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id FOR UPDATE;
  IF v_seller.id IS NULL THEN
    RAISE EXCEPTION 'SELLER_REQUIRED';
  END IF;
  IF v_seller.status <> 'active' THEN
    RAISE EXCEPTION 'SELLER_SUSPENDED';
  END IF;

  SELECT * INTO v_promo FROM public.seller_account_promotions WHERE seller_id = v_seller.id FOR UPDATE;
  IF v_promo.id IS NULL THEN
    RAISE EXCEPTION 'PROMOTION_NOT_FOUND: Save a promotion step on the tuner first.';
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_user_id FOR UPDATE;
  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);
  IF v_wallet.id IS NULL OR v_wallet.status <> 'active' OR v_spendable < v_promo.click_coin_cost THEN
    RAISE EXCEPTION 'INSUFFICIENT_COINS: You need at least % spendable Zitro Coins to resume Step %.', v_promo.click_coin_cost, v_promo.tuner_step_order;
  END IF;

  UPDATE public.seller_account_promotions
  SET status = 'active',
      pause_reason = NULL,
      activated_at = coalesce(activated_at, now()),
      paused_at = NULL,
      updated_at = now()
  WHERE id = v_promo.id
  RETURNING * INTO v_promo;

  v_reconcile := public.reconcile_seller_quota_states(v_seller.id);

  RETURN jsonb_build_object(
    'success', true,
    'coins_deducted', 0,
    'promotion', to_jsonb(v_promo),
    'reconciliation', v_reconcile
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.resume_account_promotion() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.resume_account_promotion() TO authenticated;

-- 8. Part D: Account-Wide + Product/Service Click Billing Engine (FIFO + Auto-Pause)
DROP FUNCTION IF EXISTS public.record_qualifying_promotion_click(uuid, text, text, text, boolean);

CREATE OR REPLACE FUNCTION public.record_qualifying_promotion_click(
  p_listing_id uuid DEFAULT NULL,
  p_session_id text DEFAULT NULL,
  p_click_kind text DEFAULT 'card_click'::text,
  p_idempotency_key text DEFAULT NULL::text,
  p_is_bot boolean DEFAULT false,
  p_service_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_item_kind text;
  v_entity_id uuid;
  v_seller_id uuid;
  v_is_promoted_item boolean := false;
  v_item_status public.listing_status;
  v_item_paused timestamptz;
  v_acct_promo public.seller_account_promotions;
  v_legacy_promo public.listing_promotions;
  v_promo_id uuid;
  v_promo_user_id uuid;
  v_tuner_step integer;
  v_click_cost integer;
  v_tier_code text;
  v_use_acct boolean := false;
  v_seller public.sellers;
  v_wallet public.wallets;
  v_tx public.coin_transactions;
  v_event public.promotion_click_events;
  v_clean_session text := nullif(btrim(coalesce(p_session_id, '')), '');
  v_idem text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_spendable bigint;
  v_remaining_after bigint;
  v_next_spent integer;
  v_exhausted boolean := false;
  v_auto_paused boolean := false;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
BEGIN
  IF p_listing_id IS NOT NULL THEN
    v_item_kind := 'product';
    v_entity_id := p_listing_id;
    SELECT l.seller_id, l.is_promoted, l.status, l.quota_paused_at
    INTO v_seller_id, v_is_promoted_item, v_item_status, v_item_paused
    FROM public.listings l
    WHERE l.id = p_listing_id;
  ELSIF p_service_id IS NOT NULL THEN
    v_item_kind := 'service';
    v_entity_id := p_service_id;
    SELECT sv.seller_id, sv.is_promoted, sv.status, sv.quota_paused_at
    INTO v_seller_id, v_is_promoted_item, v_item_status, v_item_paused
    FROM public.services sv
    WHERE sv.id = p_service_id;
  ELSE
    RETURN jsonb_build_object('charged', false, 'status', 'no_listing');
  END IF;

  IF v_seller_id IS NULL OR v_item_status <> 'published' OR v_item_paused IS NOT NULL OR NOT v_is_promoted_item THEN
    RETURN jsonb_build_object('charged', false, 'status', 'no_active_promotion');
  END IF;

  IF v_idem IS NOT NULL THEN
    SELECT * INTO v_event FROM public.promotion_click_events WHERE idempotency_key = v_idem;
    IF v_event.id IS NOT NULL THEN
      RETURN jsonb_build_object(
        'charged', (v_event.status = 'charged'),
        'status', 'deduped',
        'coins_charged', v_event.coins_charged,
        'event_id', v_event.id,
        'idempotent_replay', true
      );
    END IF;
  END IF;

  SELECT * INTO v_acct_promo
  FROM public.seller_account_promotions
  WHERE seller_id = v_seller_id AND status = 'active'
  FOR UPDATE;

  IF v_acct_promo.id IS NOT NULL THEN
    v_use_acct := true;
    v_promo_id := v_acct_promo.id;
    v_promo_user_id := v_acct_promo.user_id;
    v_tuner_step := v_acct_promo.tuner_step_order;
    v_click_cost := v_acct_promo.click_coin_cost;
    v_tier_code := v_acct_promo.tier_code;
  ELSE
    -- Legacy per-item compatibility fallback
    SELECT * INTO v_legacy_promo
    FROM public.listing_promotions
    WHERE status = 'active'
      AND (
        (v_item_kind = 'product' AND listing_id = p_listing_id)
        OR (v_item_kind = 'service' AND service_id = p_service_id)
      )
    ORDER BY updated_at DESC
    LIMIT 1
    FOR UPDATE;

    IF v_legacy_promo.id IS NULL THEN
      RETURN jsonb_build_object('charged', false, 'status', 'no_active_promotion');
    END IF;
    v_promo_id := v_legacy_promo.id;
    v_promo_user_id := v_legacy_promo.user_id;
    v_tuner_step := v_legacy_promo.tuner_step_order;
    v_click_cost := v_legacy_promo.click_coin_cost;
    v_tier_code := v_legacy_promo.tier_code;
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = v_seller_id;

  IF coalesce(p_is_bot, false) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, account_promotion_id, seller_id, item_kind, listing_id, service_id,
      actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      CASE WHEN v_use_acct THEN NULL ELSE v_promo_id END,
      CASE WHEN v_use_acct THEN v_promo_id ELSE NULL END,
      v_seller_id, v_item_kind, p_listing_id, p_service_id,
      v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'bot_filtered', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'bot_filtered', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_actor IS NOT NULL AND v_seller.owner_id = v_actor THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, account_promotion_id, seller_id, item_kind, listing_id, service_id,
      actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      CASE WHEN v_use_acct THEN NULL ELSE v_promo_id END,
      CASE WHEN v_use_acct THEN v_promo_id ELSE NULL END,
      v_seller_id, v_item_kind, p_listing_id, p_service_id,
      v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'owner_excluded', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'owner_excluded', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_clean_session IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.promotion_click_events e
    WHERE e.session_id = v_clean_session
      AND e.status = 'charged'
      AND e.created_at >= now() - interval '30 minutes'
      AND coalesce(e.listing_id, e.service_id) = v_entity_id
      AND (
        (v_use_acct AND e.account_promotion_id = v_promo_id)
        OR (NOT v_use_acct AND e.promotion_id = v_promo_id)
      )
  ) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, account_promotion_id, seller_id, item_kind, listing_id, service_id,
      actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      CASE WHEN v_use_acct THEN NULL ELSE v_promo_id END,
      CASE WHEN v_use_acct THEN v_promo_id ELSE NULL END,
      v_seller_id, v_item_kind, p_listing_id, p_service_id,
      v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'deduped', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'deduped', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF NOT v_use_acct AND v_legacy_promo.spent_coins + v_click_cost > v_legacy_promo.budget_coins THEN
    UPDATE public.listing_promotions SET status = 'exhausted', exhausted_at = now(), updated_at = now() WHERE id = v_promo_id;
    PERFORM set_config('app.in_quota_reconciliation', 'true', true);
    IF v_item_kind = 'product' THEN
      UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
    ELSE
      UPDATE public.services SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_service_id;
    END IF;
    PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    PERFORM public.reconcile_seller_quota_states(v_seller_id);

    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, service_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo_id, v_seller_id, v_item_kind, p_listing_id, p_service_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'budget_exhausted', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'budget_exhausted', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_promo_user_id FOR UPDATE;
  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);

  IF v_wallet.id IS NULL OR v_wallet.status <> 'active' OR v_spendable < v_click_cost THEN
    IF v_use_acct THEN
      UPDATE public.seller_account_promotions
      SET status = 'paused', pause_reason = 'insufficient_balance', paused_at = now(), updated_at = now()
      WHERE id = v_promo_id;
    ELSE
      UPDATE public.listing_promotions SET status = 'paused', paused_at = now(), updated_at = now() WHERE id = v_promo_id;
    END IF;
    PERFORM public.reconcile_seller_quota_states(v_seller_id);

    INSERT INTO public.promotion_click_events (
      promotion_id, account_promotion_id, seller_id, item_kind, listing_id, service_id,
      actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      CASE WHEN v_use_acct THEN NULL ELSE v_promo_id END,
      CASE WHEN v_use_acct THEN v_promo_id ELSE NULL END,
      v_seller_id, v_item_kind, p_listing_id, p_service_id,
      v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, 0, 'insufficient_balance', v_idem
    ) RETURNING * INTO v_event;

    RETURN jsonb_build_object('charged', false, 'status', 'insufficient_balance', 'coins_charged', 0, 'promotion_paused', true, 'event_id', v_event.id);
  END IF;

  IF v_idem IS NULL THEN
    v_idem := 'promo_clk_' || v_promo_id::text || '_' || coalesce(v_clean_session, gen_random_uuid()::text) || '_' || floor(extract(epoch FROM now()))::text;
  END IF;

  v_tx := internal.debit_coins_core(
    v_promo_user_id,
    v_click_cost,
    'promotion_spend',
    v_idem,
    'Account Promotion Click: Step ' || v_tuner_step::text,
    jsonb_build_object(
      'account_promotion_id', CASE WHEN v_use_acct THEN v_promo_id ELSE NULL END,
      'promotion_id', CASE WHEN v_use_acct THEN NULL ELSE v_promo_id END,
      'item_kind', v_item_kind,
      'listing_id', p_listing_id,
      'service_id', p_service_id,
      'tier_code', v_tier_code,
      'click_kind', coalesce(p_click_kind, 'card_click'),
      'session_id', v_clean_session
    ),
    'system_revenue'
  );

  v_remaining_after := v_spendable - v_click_cost;

  IF v_use_acct THEN
    v_auto_paused := (v_remaining_after < v_click_cost);
    UPDATE public.seller_account_promotions
    SET spent_coins = spent_coins + v_click_cost,
        clicks_charged_count = clicks_charged_count + 1,
        status = CASE WHEN v_auto_paused THEN 'paused' ELSE 'active' END,
        pause_reason = CASE WHEN v_auto_paused THEN 'insufficient_balance' ELSE NULL END,
        paused_at = CASE WHEN v_auto_paused THEN now() ELSE NULL END,
        updated_at = now()
    WHERE id = v_promo_id;

    IF v_auto_paused THEN
      PERFORM public.reconcile_seller_quota_states(v_seller_id);
    END IF;
  ELSE
    v_next_spent := v_legacy_promo.spent_coins + v_click_cost;
    v_exhausted := (v_next_spent + v_click_cost > v_legacy_promo.budget_coins);
    UPDATE public.listing_promotions
    SET spent_coins = v_next_spent,
        clicks_charged_count = clicks_charged_count + 1,
        status = CASE WHEN v_exhausted THEN 'exhausted' ELSE 'active' END,
        exhausted_at = CASE WHEN v_exhausted THEN now() ELSE NULL END,
        updated_at = now()
    WHERE id = v_promo_id;

    IF v_exhausted THEN
      PERFORM set_config('app.in_quota_reconciliation', 'true', true);
      IF v_item_kind = 'product' THEN
        UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
      ELSE
        UPDATE public.services SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_service_id;
      END IF;
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      PERFORM public.reconcile_seller_quota_states(v_seller_id);
    END IF;
  END IF;

  INSERT INTO public.promotion_click_events (
    promotion_id, account_promotion_id, seller_id, item_kind, listing_id, service_id,
    actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, coin_transaction_id, idempotency_key
  ) VALUES (
    CASE WHEN v_use_acct THEN NULL ELSE v_promo_id END,
    CASE WHEN v_use_acct THEN v_promo_id ELSE NULL END,
    v_seller_id, v_item_kind, p_listing_id, p_service_id,
    v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_click_cost, v_click_cost, 'charged', v_tx.id, v_idem
  ) RETURNING * INTO v_event;

  RETURN jsonb_build_object(
    'charged', true,
    'status', 'charged',
    'coins_charged', v_click_cost,
    'transaction_id', v_tx.id,
    'event_id', v_event.id,
    'remaining_spendable', v_remaining_after,
    'promotion_paused', v_auto_paused,
    'promotion_exhausted', v_exhausted
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.record_qualifying_promotion_click(uuid, text, text, text, boolean, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_qualifying_promotion_click(uuid, text, text, text, boolean, uuid) TO anon, authenticated;

-- 9. Part F: Protect BOTH keep_showroom_active AND active seller_subscriptions in Transition Preview & Apply
CREATE OR REPLACE FUNCTION public.admin_preview_marketplace_transition()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_summary jsonb;
  v_sellers jsonb;
  v_config jsonb;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() AND NOT public.is_support_reader() THEN
    RAISE EXCEPTION 'OWNER_OR_SUPPORT_REQUIRED';
  END IF;

  SELECT value INTO v_config FROM public.app_settings WHERE key = 'marketplace_entitlement_v2';

  WITH seller_stats AS (
    SELECT
      s.id AS seller_id,
      st.display_name AS storefront_name,
      st.slug AS storefront_slug,
      s.mode::text AS mode,
      s.status::text AS status,
      s.keep_showroom_active,
      EXISTS (
        SELECT 1 FROM public.seller_subscriptions sub
        WHERE sub.seller_id = s.id AND sub.status = 'active' AND sub.starts_at <= now() AND sub.expires_at > now()
      ) AS has_active_subscription,
      s.visibility_mode,
      s.free_active_listing_id,
      s.free_active_service_id,
      (SELECT count(*)::int FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published') AS published_products,
      (SELECT count(*)::int FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'published') AS published_services,
      (SELECT count(*)::int FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'draft') AS draft_products,
      (SELECT count(*)::int FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'draft') AS draft_services,
      (SELECT l.id FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published' ORDER BY coalesce(l.published_at, l.created_at) ASC, l.created_at ASC, l.id ASC LIMIT 1) AS oldest_listing_id,
      (SELECT l.title FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published' ORDER BY coalesce(l.published_at, l.created_at) ASC, l.created_at ASC, l.id ASC LIMIT 1) AS oldest_listing_title,
      (SELECT sv.id FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'published' ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.created_at ASC, sv.id ASC LIMIT 1) AS oldest_service_id,
      (SELECT sv.title FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'published' ORDER BY coalesce(sv.published_at, sv.created_at) ASC, sv.created_at ASC, sv.id ASC LIMIT 1) AS oldest_service_title
    FROM public.sellers s
    LEFT JOIN public.storefronts st ON st.seller_id = s.id
  ),
  classified AS (
    SELECT
      ss.*,
      CASE
        WHEN ss.keep_showroom_active THEN 'protected_existing_seller'
        WHEN ss.has_active_subscription THEN 'paid_active_subscriber'
        WHEN ss.mode = 'service' AND ss.published_services = 0 THEN 'seller_with_no_inventory'
        WHEN ss.mode = 'product' AND ss.published_products = 0 THEN 'seller_with_no_inventory'
        WHEN ss.mode = 'service' AND ss.published_services > 1 THEN 'service_seller_multi_published'
        WHEN ss.mode = 'service' THEN 'service_seller'
        WHEN ss.published_products > 1 THEN 'seller_with_multiple_published_products'
        ELSE 'normal_seller'
      END AS classification,
      CASE
        WHEN ss.keep_showroom_active THEN 'keep_showroom_active_continuity_preserved'
        WHEN ss.has_active_subscription THEN 'active_paid_subscription_preserved'
        WHEN (ss.mode = 'product' AND ss.published_products > 0) OR (ss.mode = 'service' AND ss.published_services > 0)
          THEN 'oldest_eligible_published_listing_preserved_free_1_active'
        ELSE 'no_published_inventory_free_tier'
      END AS proposed_selection_reason
    FROM seller_stats ss
  )
  SELECT
    jsonb_build_object(
      'total_sellers', count(*)::int,
      'protected_sellers', count(*) FILTER (WHERE keep_showroom_active = true OR has_active_subscription = true)::int,
      'unprotected_sellers', count(*) FILTER (WHERE keep_showroom_active = false AND has_active_subscription = false)::int,
      'product_sellers', count(*) FILTER (WHERE mode = 'product')::int,
      'service_sellers', count(*) FILTER (WHERE mode = 'service')::int,
      'sellers_with_no_inventory', count(*) FILTER (WHERE published_products = 0 AND published_services = 0)::int,
      'sellers_with_multiple_published_products', count(*) FILTER (WHERE published_products > 1)::int,
      'sellers_with_multiple_published_services', count(*) FILTER (WHERE published_services > 1)::int,
      'unprotected_sellers_to_trim_to_one', count(*) FILTER (WHERE keep_showroom_active = false AND has_active_subscription = false AND (published_products > 1 OR published_services > 1))::int
    ),
    coalesce(jsonb_agg(jsonb_build_object(
      'seller_id', seller_id,
      'storefront_name', storefront_name,
      'storefront_slug', storefront_slug,
      'mode', mode,
      'keep_showroom_active', keep_showroom_active,
      'has_active_subscription', has_active_subscription,
      'visibility_mode', visibility_mode,
      'classification', classification,
      'published_products', published_products,
      'published_services', published_services,
      'proposed_active_item_id', CASE WHEN mode = 'service' THEN coalesce(free_active_service_id, oldest_service_id) ELSE coalesce(free_active_listing_id, oldest_listing_id) END,
      'proposed_active_item_title', CASE WHEN mode = 'service' THEN oldest_service_title ELSE oldest_listing_title END,
      'proposed_selection_reason', proposed_selection_reason
    ) ORDER BY keep_showroom_active DESC, has_active_subscription DESC, published_products DESC, published_services DESC), '[]'::jsonb)
  INTO v_summary, v_sellers
  FROM classified;

  RETURN jsonb_build_object(
    'transition_config', v_config,
    'summary', v_summary,
    'sellers', v_sellers
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_apply_marketplace_transition(
  p_dry_run boolean DEFAULT true,
  p_reason text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_actor_resolved uuid;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_preview jsonb;
  v_run_id uuid;
  v_snap_sellers jsonb;
  v_snap_listings jsonb;
  v_snap_services jsonb;
  v_rec RECORD;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only platform owner can apply entitlement transition';
  END IF;
  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Provide an audit reason (>= 5 chars)';
  END IF;

  v_preview := public.admin_preview_marketplace_transition();
  IF coalesce(p_dry_run, true) THEN
    RETURN jsonb_build_object(
      'dry_run', true,
      'applied', false,
      'preview', v_preview
    );
  END IF;

  v_actor_resolved := coalesce(
    v_actor,
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1),
    (SELECT user_id FROM public.user_roles WHERE role = 'admin' LIMIT 1)
  );

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'keep_showroom_active', keep_showroom_active, 'visibility_mode', visibility_mode,
    'free_active_listing_id', free_active_listing_id, 'free_active_service_id', free_active_service_id,
    'entitlement_transitioned_at', entitlement_transitioned_at
  )), '[]'::jsonb) INTO v_snap_sellers FROM public.sellers;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'quota_paused_at', quota_paused_at, 'quota_pause_reason', quota_pause_reason,
    'visibility_tier', visibility_tier, 'visibility_multiplier', visibility_multiplier
  )), '[]'::jsonb) INTO v_snap_listings FROM public.listings WHERE status = 'published';

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'quota_paused_at', quota_paused_at, 'quota_pause_reason', quota_pause_reason,
    'visibility_tier', visibility_tier, 'visibility_multiplier', visibility_multiplier
  )), '[]'::jsonb) INTO v_snap_services FROM public.services WHERE status = 'published';

  INSERT INTO public.entitlement_transition_runs (
    initiated_by, status, reason, preview_summary, snapshot_sellers, snapshot_listings, snapshot_services
  ) VALUES (
    v_actor_resolved, 'applied', v_reason, v_preview->'summary', v_snap_sellers, v_snap_listings, v_snap_services
  ) RETURNING id INTO v_run_id;

  -- Preserve Keep Showroom Active sellers AND active paid subscribers cleanly;
  -- transition all other unprotected sellers to deterministic free 1-active entitlement.
  UPDATE public.sellers s
  SET visibility_mode = CASE
        WHEN s.keep_showroom_active THEN 'protected'
        WHEN EXISTS (
          SELECT 1 FROM public.seller_subscriptions ss
          WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.starts_at <= now() AND ss.expires_at > now()
        ) THEN 'paid_active'
        ELSE 'free'
      END,
      entitlement_transitioned_at = coalesce(s.entitlement_transitioned_at, now())
  WHERE s.keep_showroom_active = false OR s.visibility_mode = 'legacy';

  FOR v_rec IN SELECT id FROM public.sellers ORDER BY created_at ASC LOOP
    PERFORM public.reconcile_seller_quota_states(v_rec.id);
  END LOOP;

  INSERT INTO public.app_settings (key, value)
  VALUES (
    'marketplace_entitlement_v2',
    jsonb_build_object('enabled', true, 'rolled_out_at', now(), 'last_transition_run_id', v_run_id)
  )
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  IF v_actor_resolved IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (v_actor_resolved, 'apply_marketplace_entitlement_transition', 'entitlement_transition_runs', v_run_id::text, NULL, v_preview->'summary', v_reason);
  END IF;

  RETURN jsonb_build_object(
    'dry_run', false,
    'applied', true,
    'run_id', v_run_id,
    'summary', v_preview->'summary'
  );
END;
$function$;

-- 10. Part E: Coin Purchase Automatic Approval, Settlement Webhook & Replay Hardening
CREATE UNIQUE INDEX IF NOT EXISTS uq_coin_orders_completed_bank_ref
  ON public.coin_purchase_orders (lower(btrim(bank_settlement_reference)))
  WHERE status = 'completed' AND nullif(btrim(bank_settlement_reference), '') IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.coin_settlement_webhook_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider text NOT NULL,
  event_key text NOT NULL,
  order_id uuid NULL REFERENCES public.coin_purchase_orders(id) ON DELETE SET NULL,
  payment_reference text NULL,
  bank_settlement_reference text NULL,
  verified_amount numeric(12, 2) NULL,
  verified_currency text NULL,
  processing_status text NOT NULL DEFAULT 'received'
    CHECK (processing_status IN ('received', 'verified', 'ignored_duplicate', 'rejected')),
  raw_payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  error_message text NULL,
  processed_at timestamptz NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_coin_settlement_webhook_provider_event UNIQUE (provider, event_key)
);

ALTER TABLE public.coin_settlement_webhook_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Owner views coin settlement webhooks" ON public.coin_settlement_webhook_events;
CREATE POLICY "Owner views coin settlement webhooks"
  ON public.coin_settlement_webhook_events
  FOR SELECT
  USING (public.is_owner() OR public.is_support_reader());

CREATE OR REPLACE FUNCTION public.mark_coin_order_bank_verified(
  p_order_id uuid,
  p_verified_amount numeric,
  p_verified_currency text,
  p_bank_settlement_reference text,
  p_verification_source text DEFAULT 'payment_reviewer_verified'::text,
  p_notes text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_clean_ref text := nullif(btrim(coalesce(p_bank_settlement_reference, '')), '');
  v_clean_src text := coalesce(nullif(btrim(coalesce(p_verification_source, '')), ''), 'payment_reviewer_verified');
  v_clean_curr text;
BEGIN
  IF NOT public._is_trusted_backend() AND NOT public.is_payment_reviewer() THEN
    RAISE EXCEPTION 'FORBIDDEN: Only an authorized payment reviewer, owner, or trusted bank service can confirm bank settlement';
  END IF;
  IF p_verified_amount IS NULL OR p_verified_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_VERIFIED_AMOUNT';
  END IF;
  IF v_clean_ref IS NULL OR char_length(v_clean_ref) < 3 THEN
    RAISE EXCEPTION 'BANK_SETTLEMENT_REFERENCE_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  v_clean_curr := upper(coalesce(nullif(btrim(coalesce(p_verified_currency, '')), ''), v_order.currency_code));
  IF v_clean_curr <> upper(v_order.currency_code) THEN
    RAISE EXCEPTION 'CURRENCY_MISMATCH: Verified currency (%) does not match order currency (%)', v_clean_curr, v_order.currency_code;
  END IF;

  IF v_order.status = 'completed' THEN
    RETURN jsonb_build_object('success', true, 'already_completed', true, 'order_id', v_order.id);
  END IF;
  IF v_order.status NOT IN ('awaiting_payment', 'proof_submitted', 'under_review', 'processing') THEN
    RAISE EXCEPTION 'ORDER_NOT_ELIGIBLE_FOR_BANK_VERIFICATION: Status is %', v_order.status;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.coin_purchase_orders o
    WHERE o.id <> v_order.id
      AND (o.status = 'completed' OR o.bank_verified = true)
      AND lower(btrim(coalesce(o.bank_settlement_reference, ''))) = lower(btrim(v_clean_ref))
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE: Bank settlement reference % is already verified on another order', v_clean_ref;
  END IF;

  UPDATE public.coin_purchase_orders
  SET bank_verified = true,
      bank_verification_source = v_clean_src,
      bank_verified_at = now(),
      bank_verified_amount = p_verified_amount,
      bank_verified_currency = v_clean_curr,
      bank_verified_by = v_actor,
      bank_settlement_reference = v_clean_ref,
      verified_amount = p_verified_amount,
      verified_currency = v_clean_curr,
      status = CASE WHEN status = 'proof_submitted' THEN 'processing' ELSE status END,
      auto_approval_error = NULL,
      updated_at = now()
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  IF v_actor IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (
      v_actor,
      'mark_coin_order_bank_verified',
      'coin_purchase_orders',
      v_order.id::text,
      jsonb_build_object('bank_verified', false),
      jsonb_build_object('bank_verified', true, 'bank_verified_amount', p_verified_amount, 'bank_verified_currency', v_clean_curr, 'bank_settlement_reference', v_clean_ref, 'source', v_clean_src),
      coalesce(nullif(btrim(p_notes), ''), 'Bank settlement confirmed')
    );
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'order_id', v_order.id,
    'bank_verified', true,
    'auto_approval_eligible_at', v_order.auto_approval_eligible_at,
    'approval_source', v_order.approval_source
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.verify_and_credit_purchase_order(
  p_order_id uuid,
  p_verified_amount numeric,
  p_verified_currency text,
  p_bank_settlement_reference text,
  p_verification_notes text DEFAULT NULL::text,
  p_is_system boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_tx public.coin_transactions;
  v_rate numeric(14, 4);
  v_calculated_coins bigint;
  v_uncredited_remainder numeric(12, 2);
  v_coin_diff bigint;
  v_discrepancy_flagged boolean := false;
  v_requires_second boolean := false;
  v_clean_bank_ref text := nullif(btrim(coalesce(p_bank_settlement_reference, '')), '');
  v_clean_notes text := coalesce(nullif(btrim(coalesce(p_verification_notes, '')), ''), 'Verified against bank settlement');
  v_clean_curr text;
  v_reviewer_rec RECORD;
  v_system_mode boolean := coalesce(p_is_system, false)
    AND (public._is_trusted_backend() OR coalesce(current_setting('app.coin_auto_approval', true), '') = 'true');
  v_audit_actor uuid;
  v_prev_pay_ctx text := coalesce(nullif(current_setting('app.trusted_payment_service', true), ''), 'false');
BEGIN
  IF NOT v_system_mode AND NOT public._is_trusted_backend() AND NOT public.is_payment_reviewer() THEN
    RAISE EXCEPTION 'FORBIDDEN: Authorized payment reviewer or owner required';
  END IF;

  IF p_verified_amount IS NULL OR p_verified_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_VERIFIED_AMOUNT';
  END IF;

  IF v_clean_bank_ref IS NULL OR char_length(v_clean_bank_ref) < 3 THEN
    RAISE EXCEPTION 'BANK_SETTLEMENT_REFERENCE_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  v_clean_curr := upper(coalesce(nullif(btrim(coalesce(p_verified_currency, '')), ''), v_order.currency_code));
  IF v_clean_curr <> upper(v_order.currency_code) THEN
    RAISE EXCEPTION 'CURRENCY_MISMATCH: Verified currency (%) does not match order currency (%)', v_clean_curr, v_order.currency_code;
  END IF;

  IF v_order.status = 'completed' THEN
    RETURN jsonb_build_object(
      'success', true,
      'already_completed', true,
      'status', 'completed',
      'order_id', v_order.id,
      'total_coins', coalesce(v_order.calculated_coins, v_order.total_coins)
    );
  END IF;

  IF v_order.status NOT IN ('proof_submitted', 'under_review', 'processing') THEN
    RAISE EXCEPTION 'ORDER_NOT_READY_FOR_VERIFICATION: Order status is %', v_order.status;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.coin_purchase_orders o
    WHERE o.id <> v_order.id
      AND o.status = 'completed'
      AND lower(btrim(coalesce(o.bank_settlement_reference, ''))) = lower(btrim(v_clean_bank_ref))
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE: Bank settlement reference % is already settled on another order', v_clean_bank_ref;
  END IF;

  IF v_system_mode AND (
    NOT coalesce(v_order.bank_verified, false)
    OR v_order.bank_verified_amount IS NULL
    OR v_order.bank_verified_amount <= 0
    OR upper(coalesce(v_order.bank_verified_currency, '')) <> upper(v_order.currency_code)
    OR p_verified_amount IS DISTINCT FROM v_order.bank_verified_amount
  ) THEN
    RAISE EXCEPTION 'BANK_SETTLEMENT_NOT_VERIFIED: Automatic approval requires matched bank-verified settlement before releasing coins';
  END IF;

  IF v_order.claimed_by IS NOT NULL AND NOT v_system_mode AND v_order.claimed_by <> v_actor AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'ORDER_CLAIMED_BY_OTHER_REVIEWER';
  END IF;

  v_rate := coalesce(v_order.locked_rate_per_coin, 50.0);
  IF v_rate <= 0 THEN
    RAISE EXCEPTION 'INVALID_LOCKED_RATE';
  END IF;

  v_calculated_coins := floor(p_verified_amount / v_rate)::bigint;
  IF v_calculated_coins < 1 THEN
    RAISE EXCEPTION 'INSUFFICIENT_VERIFIED_AMOUNT: Actual verified payment does not support at least 1 coin';
  END IF;

  v_uncredited_remainder := round((p_verified_amount - (v_calculated_coins * v_rate))::numeric, 2);
  v_coin_diff := v_calculated_coins - v_order.total_coins;
  v_discrepancy_flagged := abs(v_coin_diff) > 20;
  v_requires_second := upper(v_order.currency_code) = 'NGN' AND (v_order.price_amount >= 100000 OR p_verified_amount >= 100000);

  v_audit_actor := coalesce(
    v_actor,
    v_order.bank_verified_by,
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1)
  );

  IF v_requires_second THEN
    IF v_system_mode THEN
      RAISE EXCEPTION 'SECOND_REVIEW_REQUIRED: Large payments >= NGN 100,000 cannot be auto-credited without independent second review';
    END IF;

    UPDATE public.coin_purchase_orders
    SET status = 'awaiting_second_review',
        requires_second_review = true,
        first_reviewed_by = v_actor,
        first_reviewed_at = now(),
        first_review_notes = v_clean_notes,
        bank_verified = true,
        bank_verification_source = coalesce(bank_verification_source, 'payment_reviewer_verified'),
        bank_verified_at = coalesce(bank_verified_at, now()),
        bank_verified_amount = coalesce(bank_verified_amount, p_verified_amount),
        bank_verified_currency = coalesce(bank_verified_currency, v_clean_curr),
        bank_verified_by = coalesce(bank_verified_by, v_actor),
        bank_settlement_reference = v_clean_bank_ref,
        verified_amount = p_verified_amount,
        verified_currency = v_clean_curr,
        calculated_coins = v_calculated_coins,
        uncredited_fiat_remainder = v_uncredited_remainder,
        discrepancy_coins = v_coin_diff,
        discrepancy_review_required = v_discrepancy_flagged,
        discrepancy_status = CASE WHEN v_discrepancy_flagged THEN 'flagged' ELSE 'none' END,
        updated_at = now()
    WHERE id = v_order.id;

    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_actor,
      'first_review_coin_purchase',
      'coin_purchase_orders',
      v_order.id::text,
      jsonb_build_object('status', v_order.status),
      jsonb_build_object('status', 'awaiting_second_review', 'verified_amount', p_verified_amount, 'calculated_coins', v_calculated_coins, 'discrepancy_coins', v_coin_diff),
      v_clean_notes
    );

    FOR v_reviewer_rec IN
      SELECT DISTINCT g.user_id FROM public.staff_role_grants g
      WHERE g.is_active = true AND g.role IN ('owner', 'payment_reviewer') AND g.user_id <> v_actor
    LOOP
      PERFORM public.emit_user_notification(
        v_reviewer_rec.user_id, 'coin_second_review_required', 'zitro',
        'Second review required: ' || v_order.payment_reference,
        'Large coin order (' || v_order.currency_code || ' ' || round(p_verified_amount, 2)::text || ') passed first review and needs independent second confirmation.',
        v_actor, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/admin/coins?tab=orders', false,
        jsonb_build_object('order_id', v_order.id), 'notif_2nd_rev_' || v_order.id::text || '_' || v_reviewer_rec.user_id::text
      );
    END LOOP;

    RETURN jsonb_build_object(
      'success', true,
      'status', 'awaiting_second_review',
      'requires_second_review', true,
      'order_id', v_order.id,
      'calculated_coins', v_calculated_coins,
      'uncredited_fiat_remainder', v_uncredited_remainder,
      'discrepancy_coins', v_coin_diff,
      'discrepancy_review_required', v_discrepancy_flagged,
      'message', 'First verification recorded. An independent second reviewer must confirm before coins are credited.'
    );
  END IF;

  IF v_system_mode AND v_discrepancy_flagged THEN
    RAISE EXCEPTION 'DISCREPANCY_REVIEW_REQUIRED: Automatic approval paused due to >20 coin discrepancy';
  END IF;

  BEGIN
    PERFORM set_config('app.trusted_payment_service', 'true', true);
    v_tx := public.credit_coins(
      v_order.user_id,
      v_calculated_coins,
      'purchase',
      'credit_order_' || v_order.id::text,
      'Coin Purchase Order: ' || v_order.payment_reference,
      jsonb_build_object(
        'origin_type', 'purchased',
        'country_code', coalesce(v_order.country_code, 'NG'),
        'order_id', v_order.id,
        'package_id', v_order.package_id,
        'bank_settlement_reference', v_clean_bank_ref,
        'expected_amount', v_order.price_amount,
        'verified_amount', p_verified_amount,
        'verified_currency', v_clean_curr,
        'expected_coins', v_order.total_coins,
        'calculated_coins', v_calculated_coins,
        'uncredited_fiat_remainder', v_uncredited_remainder,
        'discrepancy_coins', v_coin_diff,
        'discrepancy_review_required', v_discrepancy_flagged,
        'approval_source', CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END,
        'verified_by', CASE WHEN v_system_mode THEN NULL ELSE v_actor END,
        'verification_notes', v_clean_notes
      ),
      'platform_purchase'
    );
    PERFORM set_config('app.trusted_payment_service', v_prev_pay_ctx, true);
  EXCEPTION WHEN OTHERS THEN
    PERFORM set_config('app.trusted_payment_service', v_prev_pay_ctx, true);
    RAISE;
  END;

  UPDATE public.coin_purchase_orders
  SET status = 'completed',
      approval_source = CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END,
      claimed_by = CASE WHEN v_system_mode THEN claimed_by ELSE coalesce(claimed_by, v_actor) END,
      claimed_at = CASE WHEN v_system_mode THEN claimed_at ELSE coalesce(claimed_at, now()) END,
      verified_at = now(),
      verified_by = CASE WHEN v_system_mode THEN NULL ELSE v_actor END,
      credited_at = now(),
      credit_transaction_id = v_tx.id,
      transaction_id = v_tx.id,
      bank_verified = true,
      bank_verification_source = coalesce(bank_verification_source, CASE WHEN v_system_mode THEN 'automated_verified_settlement' ELSE 'payment_reviewer_verified' END),
      bank_verified_at = coalesce(bank_verified_at, now()),
      bank_verified_amount = coalesce(bank_verified_amount, p_verified_amount),
      bank_verified_currency = coalesce(bank_verified_currency, v_clean_curr),
      bank_verified_by = coalesce(bank_verified_by, v_actor),
      bank_settlement_reference = v_clean_bank_ref,
      verified_amount = p_verified_amount,
      verified_currency = v_clean_curr,
      calculated_coins = v_calculated_coins,
      uncredited_fiat_remainder = v_uncredited_remainder,
      discrepancy_coins = v_coin_diff,
      discrepancy_review_required = v_discrepancy_flagged,
      discrepancy_status = CASE WHEN v_discrepancy_flagged THEN 'flagged' ELSE 'none' END,
      verification_notes = v_clean_notes,
      auto_approval_error = NULL,
      updated_at = now()
  WHERE id = v_order.id;

  IF v_audit_actor IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_audit_actor,
      CASE WHEN v_system_mode THEN 'auto_approve_coin_purchase' ELSE 'verify_coin_purchase' END,
      'coin_purchase_orders',
      v_order.id::text,
      jsonb_build_object('status', v_order.status, 'expected_amount', v_order.price_amount, 'expected_coins', v_order.total_coins),
      jsonb_build_object('status', 'completed', 'approval_source', CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END, 'credit_tx_id', v_tx.id, 'verified_amount', p_verified_amount, 'calculated_coins', v_calculated_coins),
      v_clean_notes
    );
  END IF;

  PERFORM public.emit_user_notification(
    v_order.user_id, 'coin_purchase_credited', 'zitro',
    v_calculated_coins::text || ' Zitro Coins credited',
    'Payment confirmed for order ' || v_order.payment_reference || '. Your wallet has been credited with ' || v_calculated_coins::text || ' purchased coins.',
    NULL, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/wallet', false,
    jsonb_build_object('order_id', v_order.id, 'coins', v_calculated_coins, 'approval_source', CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END),
    'notif_order_credited_' || v_order.id::text
  );

  RETURN jsonb_build_object(
    'success', true,
    'status', 'completed',
    'approval_source', CASE WHEN v_system_mode THEN 'automatic' ELSE 'manual' END,
    'order_id', v_order.id,
    'total_coins', v_calculated_coins,
    'uncredited_fiat_remainder', v_uncredited_remainder,
    'discrepancy_coins', v_coin_diff,
    'discrepancy_review_required', v_discrepancy_flagged,
    'transaction_id', v_tx.id
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.confirm_coin_settlement_webhook(
  p_provider text,
  p_event_key text,
  p_payment_reference text,
  p_bank_settlement_reference text,
  p_verified_amount numeric,
  p_verified_currency text,
  p_raw_payload jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_provider text := lower(btrim(coalesce(p_provider, 'webhook')));
  v_event_key text := nullif(btrim(coalesce(p_event_key, '')), '');
  v_pay_ref text := upper(nullif(btrim(coalesce(p_payment_reference, '')), ''));
  v_bank_ref text := nullif(btrim(coalesce(p_bank_settlement_reference, '')), '');
  v_curr text := upper(nullif(btrim(coalesce(p_verified_currency, '')), ''));
  v_event_id uuid;
  v_order public.coin_purchase_orders;
  v_res jsonb;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public._is_trusted_backend() THEN
    RAISE EXCEPTION 'SERVICE_ROLE_REQUIRED';
  END IF;

  IF v_event_key IS NULL OR v_pay_ref IS NULL OR v_bank_ref IS NULL OR p_verified_amount IS NULL OR p_verified_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_WEBHOOK_SETTLEMENT_PAYLOAD';
  END IF;

  INSERT INTO public.coin_settlement_webhook_events (
    provider, event_key, payment_reference, bank_settlement_reference, verified_amount, verified_currency, raw_payload, processing_status
  ) VALUES (
    v_provider, v_event_key, v_pay_ref, v_bank_ref, p_verified_amount, v_curr, coalesce(p_raw_payload, '{}'::jsonb), 'received'
  )
  ON CONFLICT (provider, event_key) DO NOTHING
  RETURNING id INTO v_event_id;

  IF v_event_id IS NULL THEN
    RETURN jsonb_build_object('ok', true, 'idempotent_replay', true, 'event_key', v_event_key);
  END IF;

  SELECT * INTO v_order
  FROM public.coin_purchase_orders
  WHERE upper(payment_reference) = v_pay_ref
  FOR UPDATE;

  IF v_order.id IS NULL THEN
    UPDATE public.coin_settlement_webhook_events
    SET processing_status = 'rejected', error_message = 'ORDER_NOT_FOUND', processed_at = now()
    WHERE id = v_event_id;
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  BEGIN
    v_res := public.mark_coin_order_bank_verified(
      v_order.id,
      p_verified_amount,
      coalesce(v_curr, v_order.currency_code),
      v_bank_ref,
      'webhook:' || v_provider,
      'Verified bank settlement event ' || v_event_key
    );

    UPDATE public.coin_settlement_webhook_events
    SET order_id = v_order.id,
        processing_status = 'verified',
        processed_at = now()
    WHERE id = v_event_id;

    RETURN jsonb_build_object(
      'ok', true,
      'idempotent_replay', false,
      'webhook_event_id', v_event_id,
      'verification', v_res
    );
  EXCEPTION WHEN OTHERS THEN
    UPDATE public.coin_settlement_webhook_events
    SET order_id = v_order.id,
        processing_status = 'rejected',
        error_message = SQLERRM,
        processed_at = now()
    WHERE id = v_event_id;
    RAISE;
  END;
END;
$function$;

REVOKE ALL ON FUNCTION public.confirm_coin_settlement_webhook(text, text, text, text, numeric, text, jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_coin_settlement_webhook(text, text, text, text, numeric, text, jsonb) TO service_role;

-- Sub-minute worker matching subscription timer precision (11 x 5s iterations = 55s per minute)
CREATE OR REPLACE FUNCTION public.run_coin_auto_approval_worker()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_cfg jsonb;
  v_enabled boolean;
  v_iter integer;
BEGIN
  v_cfg := public.get_coin_payment_auto_approval_config();
  v_enabled := coalesce((v_cfg->>'enabled')::boolean, false);
  IF NOT v_enabled THEN
    RETURN;
  END IF;

  FOR v_iter IN 1..11 LOOP
    PERFORM public.process_due_coin_auto_approvals(50);
    v_cfg := public.get_coin_payment_auto_approval_config();
    IF coalesce((v_cfg->>'enabled')::boolean, false) IS NOT TRUE THEN
      EXIT;
    END IF;
    PERFORM pg_sleep(5);
  END LOOP;
END;
$function$;

REVOKE ALL ON FUNCTION public.run_coin_auto_approval_worker() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.run_coin_auto_approval_worker() TO service_role;

DO $$
BEGIN
  PERFORM cron.unschedule('zitro-coin-auto-approval-worker');
EXCEPTION WHEN OTHERS THEN
  NULL;
END $$;

SELECT cron.schedule(
  'zitro-coin-auto-approval-worker',
  '* * * * *',
  'SELECT public.run_coin_auto_approval_worker();'
);
