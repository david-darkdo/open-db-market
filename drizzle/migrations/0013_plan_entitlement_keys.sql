ALTER TABLE public.plan_entitlements DROP CONSTRAINT plan_entitlements_key_check;
ALTER TABLE public.plan_entitlements ADD CONSTRAINT plan_entitlements_key_check CHECK (key = ANY (ARRAY['max_active_listings','max_images_per_listing','max_videos_per_listing','max_families','max_active_services','max_service_images','max_service_videos','featured_slots']::text[])) ;
ALTER TABLE public.plan_entitlements ADD CONSTRAINT plan_entitlements_nonnegative CHECK (int_value >= 0) NOT VALID;
CREATE UNIQUE INDEX IF NOT EXISTS plan_entitlements_plan_key_uidx ON public.plan_entitlements(plan_id, key);