-- ===== 0026_complete_six_tier_plans.sql =====
-- Ensure all 6 tiers for Product Sellers and 6 tiers for Service Providers are populated with icons and entitlements.

-- 1. Product Tiers (Tiers 1 to 6)
UPDATE public.plans SET icon_key = 'package', sort_order = 1, name = 'Starter Merchant' WHERE code = 'free';
UPDATE public.plans SET icon_key = 'boxes', sort_order = 2, name = 'Pro Merchant' WHERE code = 'pro';
UPDATE public.plans SET icon_key = 'package-check', sort_order = 3, name = 'Gold Merchant' WHERE code = 'gold';

-- Tier 4: Platinum Merchant
INSERT INTO public.plans (code, name, description, amount_monthly, currency_code, is_default, is_active, sort_order, target_mode, icon_key, benefits, features)
VALUES (
  'platinum',
  'Platinum Merchant',
  'High-volume enterprises: up to 150 active listings, comprehensive video and family limits.',
  35000,
  'NGN',
  false,
  true,
  4,
  'product',
  'building',
  ARRAY['Up to 150 active listings', 'Up to 20 images per listing', 'Up to 8 videos per listing', 'Priority search placement', 'Platinum merchant badge'],
  '{"analytics": true, "showroom_cover": true, "priority_search": true, "verification_badge": true}'::jsonb
)
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  description = EXCLUDED.description,
  amount_monthly = EXCLUDED.amount_monthly,
  sort_order = EXCLUDED.sort_order,
  icon_key = EXCLUDED.icon_key,
  target_mode = EXCLUDED.target_mode;

-- Tier 5: Diamond Merchant
INSERT INTO public.plans (code, name, description, amount_monthly, currency_code, is_default, is_active, sort_order, target_mode, icon_key, benefits, features)
VALUES (
  'diamond',
  'Diamond Merchant',
  'Leading brand powerhouses: up to 350 active listings and dedicated featured slots.',
  60000,
  'NGN',
  false,
  true,
  5,
  'product',
  'gem',
  ARRAY['Up to 350 active listings', 'Up to 25 images per listing', 'Up to 12 videos per listing', '5 Featured discovery slots', 'Diamond merchant badge'],
  '{"analytics": true, "showroom_cover": true, "priority_search": true, "verification_badge": true, "featured_slots": true}'::jsonb
)
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  description = EXCLUDED.description,
  amount_monthly = EXCLUDED.amount_monthly,
  sort_order = EXCLUDED.sort_order,
  icon_key = EXCLUDED.icon_key,
  target_mode = EXCLUDED.target_mode;

-- Tier 6: Sovereign Merchant
INSERT INTO public.plans (code, name, description, amount_monthly, currency_code, is_default, is_active, sort_order, target_mode, icon_key, benefits, features)
VALUES (
  'sovereign',
  'Sovereign Imperial Merchant',
  'Marketplace titans: up to 1,000 active listings, maximum media capacity and bespoke priority.',
  100000,
  'NGN',
  false,
  true,
  6,
  'product',
  'crown',
  ARRAY['Up to 1,000 active listings', 'Up to 30 images per listing', 'Up to 20 videos per listing', '12 Featured discovery slots', 'Imperial crown mark', 'VIP concierge support'],
  '{"analytics": true, "showroom_cover": true, "priority_search": true, "verification_badge": true, "featured_slots": true, "vip_support": true}'::jsonb
)
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  description = EXCLUDED.description,
  amount_monthly = EXCLUDED.amount_monthly,
  sort_order = EXCLUDED.sort_order,
  icon_key = EXCLUDED.icon_key,
  target_mode = EXCLUDED.target_mode;

-- 2. Service Provider Tiers (Tiers 1 to 6)
UPDATE public.plans SET icon_key = 'wrench', sort_order = 1, name = 'Starter Artisan' WHERE code = 'free_service';
UPDATE public.plans SET icon_key = 'paintbrush', sort_order = 2, name = 'Pro Specialist' WHERE code = 'pro_service';

-- Tier 3: Master Service Provider
INSERT INTO public.plans (code, name, description, amount_monthly, currency_code, is_default, is_active, sort_order, target_mode, icon_key, benefits, features)
VALUES (
  'master_service',
  'Master Contractor',
  'Established engineering & finishing firms: up to 20 active service offerings with expanded galleries.',
  20000,
  'NGN',
  false,
  true,
  3,
  'service',
  'hard-hat',
  ARRAY['Up to 20 active services', 'Up to 12 images per service', 'Up to 4 video showcases', 'Priority client discovery', 'Master contractor mark'],
  '{"analytics": true, "showroom_cover": true, "priority_search": true, "verification_badge": true}'::jsonb
)
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  description = EXCLUDED.description,
  amount_monthly = EXCLUDED.amount_monthly,
  sort_order = EXCLUDED.sort_order,
  icon_key = EXCLUDED.icon_key,
  target_mode = EXCLUDED.target_mode;

-- Tier 4: Elite Service Provider
INSERT INTO public.plans (code, name, description, amount_monthly, currency_code, is_default, is_active, sort_order, target_mode, icon_key, benefits, features)
VALUES (
  'elite_service',
  'Elite Firm',
  'Premier architecture and contracting studios: up to 50 active service offerings.',
  35000,
  'NGN',
  false,
  true,
  4,
  'service',
  'briefcase',
  ARRAY['Up to 50 active services', 'Up to 18 images per service', 'Up to 8 video showcases', '3 Featured service slots', 'Elite firm mark'],
  '{"analytics": true, "showroom_cover": true, "priority_search": true, "verification_badge": true, "featured_slots": true}'::jsonb
)
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  description = EXCLUDED.description,
  amount_monthly = EXCLUDED.amount_monthly,
  sort_order = EXCLUDED.sort_order,
  icon_key = EXCLUDED.icon_key,
  target_mode = EXCLUDED.target_mode;

-- Tier 5: Prestige Service Provider
INSERT INTO public.plans (code, name, description, amount_monthly, currency_code, is_default, is_active, sort_order, target_mode, icon_key, benefits, features)
VALUES (
  'prestige_service',
  'Prestige Studio',
  'Top-tier multi-disciplinary firms: up to 100 active service offerings and elevated search ranking.',
  55000,
  'NGN',
  false,
  true,
  5,
  'service',
  'sparkles',
  ARRAY['Up to 100 active services', 'Up to 25 images per service', 'Up to 12 video showcases', '6 Featured service slots', 'Prestige studio badge'],
  '{"analytics": true, "showroom_cover": true, "priority_search": true, "verification_badge": true, "featured_slots": true}'::jsonb
)
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  description = EXCLUDED.description,
  amount_monthly = EXCLUDED.amount_monthly,
  sort_order = EXCLUDED.sort_order,
  icon_key = EXCLUDED.icon_key,
  target_mode = EXCLUDED.target_mode;

-- Tier 6: Royal Service Enterprise
INSERT INTO public.plans (code, name, description, amount_monthly, currency_code, is_default, is_active, sort_order, target_mode, icon_key, benefits, features)
VALUES (
  'royal_service',
  'Sovereign Royal Enterprise',
  'Consortiums and nationwide contractors: unlimited service capacity, bespoke portfolio curation.',
  90000,
  'NGN',
  false,
  true,
  6,
  'service',
  'scissors',
  ARRAY['Up to 250 active services', 'Up to 30 images per service', 'Up to 20 video showcases', '15 Featured service slots', 'Royal sovereign crest', 'Executive priority concierge'],
  '{"analytics": true, "showroom_cover": true, "priority_search": true, "verification_badge": true, "featured_slots": true, "vip_support": true}'::jsonb
)
ON CONFLICT (code) DO UPDATE SET
  name = EXCLUDED.name,
  description = EXCLUDED.description,
  amount_monthly = EXCLUDED.amount_monthly,
  sort_order = EXCLUDED.sort_order,
  icon_key = EXCLUDED.icon_key,
  target_mode = EXCLUDED.target_mode;

-- 3. Seed Entitlements for All Plans
DO $$
DECLARE
  rec RECORD;
BEGIN
  -- Entitlements for Product Plans
  FOR rec IN SELECT id, code FROM public.plans WHERE target_mode = 'product' LOOP
    IF rec.code = 'free' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_listings', 3), (rec.id, 'max_images_per_listing', 6), (rec.id, 'max_videos_per_listing', 0), (rec.id, 'max_families', 5)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'pro' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_listings', 50), (rec.id, 'max_images_per_listing', 12), (rec.id, 'max_videos_per_listing', 4), (rec.id, 'max_families', 50)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'gold' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_listings', 90), (rec.id, 'max_images_per_listing', 15), (rec.id, 'max_videos_per_listing', 6), (rec.id, 'max_families', 90)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'platinum' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_listings', 150), (rec.id, 'max_images_per_listing', 20), (rec.id, 'max_videos_per_listing', 8), (rec.id, 'max_families', 150)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'diamond' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_listings', 350), (rec.id, 'max_images_per_listing', 25), (rec.id, 'max_videos_per_listing', 12), (rec.id, 'max_families', 350), (rec.id, 'featured_slots', 5)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'sovereign' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_listings', 1000), (rec.id, 'max_images_per_listing', 30), (rec.id, 'max_videos_per_listing', 20), (rec.id, 'max_families', 1000), (rec.id, 'featured_slots', 12)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    END IF;
  END LOOP;

  -- Entitlements for Service Plans
  FOR rec IN SELECT id, code FROM public.plans WHERE target_mode = 'service' LOOP
    IF rec.code = 'free_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_services', 3), (rec.id, 'max_service_images', 5), (rec.id, 'max_service_videos', 0), (rec.id, 'featured_slots', 0)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'pro_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_services', 10), (rec.id, 'max_service_images', 10), (rec.id, 'max_service_videos', 2), (rec.id, 'featured_slots', 1)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'master_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_services', 20), (rec.id, 'max_service_images', 12), (rec.id, 'max_service_videos', 4), (rec.id, 'featured_slots', 2)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'elite_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_services', 50), (rec.id, 'max_service_images', 18), (rec.id, 'max_service_videos', 8), (rec.id, 'featured_slots', 3)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'prestige_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_services', 100), (rec.id, 'max_service_images', 25), (rec.id, 'max_service_videos', 12), (rec.id, 'featured_slots', 6)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    ELSIF rec.code = 'royal_service' THEN
      INSERT INTO public.plan_entitlements (plan_id, key, int_value) VALUES
        (rec.id, 'max_active_services', 250), (rec.id, 'max_service_images', 30), (rec.id, 'max_service_videos', 20), (rec.id, 'featured_slots', 15)
      ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
    END IF;
  END LOOP;
END $$;
