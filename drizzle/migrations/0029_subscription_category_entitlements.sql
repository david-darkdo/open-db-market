-- ===== 0029_subscription_category_entitlements.sql =====
-- Add configurable product and service category allowances to subscription plans
-- Enforce distinct category counts at database level via triggers and RPC functions.

-- 1. Extend plan_entitlements check constraint to include category allowance keys
ALTER TABLE public.plan_entitlements DROP CONSTRAINT IF EXISTS plan_entitlements_key_check;
ALTER TABLE public.plan_entitlements ADD CONSTRAINT plan_entitlements_key_check CHECK (
  key = ANY (ARRAY[
    'max_active_listings',
    'max_images_per_listing',
    'max_videos_per_listing',
    'max_families',
    'max_active_services',
    'max_service_images',
    'max_service_videos',
    'featured_slots',
    'max_categories',
    'max_service_categories'
  ]::text[])
);

-- 2. Seed Default Category Entitlements for Product Plans
DO $$
DECLARE
  rec RECORD;
BEGIN
  FOR rec IN SELECT id, code FROM public.plans WHERE target_mode = 'product' LOOP
    IF rec.code = 'free' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_categories', 3)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'pro' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_categories', 6)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'gold' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_categories', 12)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'platinum' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_categories', 25)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'diamond' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_categories', 50)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'sovereign' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_categories', 100)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    END IF;
  END LOOP;

  -- 3. Seed Default Category Entitlements for Service Plans
  FOR rec IN SELECT id, code FROM public.plans WHERE target_mode = 'service' LOOP
    IF rec.code = 'free_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_service_categories', 2)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'pro_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_service_categories', 5)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'master_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_service_categories', 10)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'elite_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_service_categories', 20)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'prestige_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_service_categories', 35)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'royal_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value)
      VALUES (rec.id, 'max_service_categories', 50)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    END IF;
  END LOOP;
END $$;

-- 4. Database Trigger: Enforce distinct product categories on published listings
CREATE OR REPLACE FUNCTION public.listing_category_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  v_limit int;
  v_used_count int;
  v_is_already_used boolean;
BEGIN
  -- Only evaluate when the listing is published or becoming published, and has a category
  IF NEW.status = 'published' AND NEW.category_id IS NOT NULL THEN
    v_limit := public.seller_entitlement(NEW.seller_id, 'max_categories');
    
    -- If a limit is configured (> 0)
    IF v_limit IS NOT NULL AND v_limit > 0 THEN
      -- Check if NEW.category_id is already among seller's published listings (excluding this listing)
      SELECT EXISTS (
        SELECT 1 FROM public.listings 
        WHERE seller_id = NEW.seller_id 
          AND status = 'published' 
          AND id <> NEW.id 
          AND category_id = NEW.category_id
      ) INTO v_is_already_used;
      
      -- If this category is already used by the seller, it consumes no additional entitlement
      IF NOT v_is_already_used THEN
        -- Count distinct categories in other published listings
        SELECT count(DISTINCT category_id) INTO v_used_count
        FROM public.listings
        WHERE seller_id = NEW.seller_id 
          AND status = 'published' 
          AND id <> NEW.id 
          AND category_id IS NOT NULL;
          
        IF v_used_count >= v_limit THEN
          RAISE EXCEPTION 'PLAN_LIMIT: your subscription plan allows up to % distinct product categories (currently using %)', v_limit, v_used_count;
        END IF;
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS a04_listing_category_guard ON public.listings;
CREATE TRIGGER a04_listing_category_guard
  BEFORE INSERT OR UPDATE ON public.listings
  FOR EACH ROW EXECUTE FUNCTION public.listing_category_guard();

-- 5. Database Trigger: Enforce distinct service categories on published services
CREATE OR REPLACE FUNCTION public.service_category_guard()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  v_limit int;
  v_used_count int;
  v_is_already_used boolean;
BEGIN
  IF NEW.status = 'published' AND NEW.category_id IS NOT NULL THEN
    v_limit := public.seller_entitlement(NEW.seller_id, 'max_service_categories');
    
    IF v_limit IS NOT NULL AND v_limit > 0 THEN
      SELECT EXISTS (
        SELECT 1 FROM public.services 
        WHERE seller_id = NEW.seller_id 
          AND status = 'published' 
          AND id <> NEW.id 
          AND category_id = NEW.category_id
      ) INTO v_is_already_used;
      
      IF NOT v_is_already_used THEN
        SELECT count(DISTINCT category_id) INTO v_used_count
        FROM public.services
        WHERE seller_id = NEW.seller_id 
          AND status = 'published' 
          AND id <> NEW.id 
          AND category_id IS NOT NULL;
          
        IF v_used_count >= v_limit THEN
          RAISE EXCEPTION 'PLAN_LIMIT: your subscription plan allows up to % distinct service categories (currently using %)', v_limit, v_used_count;
        END IF;
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS a04_service_category_guard ON public.services;
CREATE TRIGGER a04_service_category_guard
  BEFORE INSERT OR UPDATE ON public.services
  FOR EACH ROW EXECUTE FUNCTION public.service_category_guard();

-- 6. RPC Function: Query current seller category usage and allowance
CREATE OR REPLACE FUNCTION public.get_seller_category_usage(p_seller_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE
  v_mode text;
  v_limit int;
  v_key text;
  v_used_cats uuid[];
  v_count int;
BEGIN
  SELECT mode INTO v_mode FROM public.sellers WHERE id = p_seller_id;
  IF v_mode IS NULL THEN RETURN '{}'::jsonb; END IF;
  
  IF v_mode = 'service' THEN
    v_key := 'max_service_categories';
    SELECT coalesce(array_agg(DISTINCT category_id), ARRAY[]::uuid[]) INTO v_used_cats
    FROM public.services WHERE seller_id = p_seller_id AND status = 'published' AND category_id IS NOT NULL;
  ELSE
    v_key := 'max_categories';
    SELECT coalesce(array_agg(DISTINCT category_id), ARRAY[]::uuid[]) INTO v_used_cats
    FROM public.listings WHERE seller_id = p_seller_id AND status = 'published' AND category_id IS NOT NULL;
  END IF;
  
  v_limit := public.seller_entitlement(p_seller_id, v_key);
  v_count := coalesce(array_length(v_used_cats, 1), 0);
  
  RETURN jsonb_build_object(
    'mode', v_mode,
    'key', v_key,
    'limit', v_limit,
    'used_count', v_count,
    'used_category_ids', v_used_cats,
    'remaining', GREATEST(0, v_limit - v_count),
    'is_at_limit', (v_count >= v_limit AND v_limit > 0)
  );
END $$;

GRANT EXECUTE ON FUNCTION public.get_seller_category_usage(uuid) TO anon, authenticated, service_role;
