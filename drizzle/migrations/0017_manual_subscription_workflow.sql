-- ===== 0017_manual_subscription_workflow.sql =====
-- Phase 1 & 2: Differentiate Product Plans and Service Plans
ALTER TABLE public.plans ADD COLUMN IF NOT EXISTS target_mode public.seller_mode NOT NULL DEFAULT 'product';
ALTER TABLE public.plans ADD COLUMN IF NOT EXISTS country_code text REFERENCES public.countries(code);

-- Existing plans are product plans
UPDATE public.plans SET target_mode = 'product' WHERE target_mode IS NULL;

-- Ensure unique default plan per mode
DROP INDEX IF EXISTS public.plans_one_default;
CREATE UNIQUE INDEX IF NOT EXISTS plans_one_default_per_mode ON public.plans (target_mode, is_default) WHERE is_default;

-- Seed default service plans if absent
INSERT INTO public.plans (code, name, description, amount_monthly, currency_code, is_default, is_active, sort_order, target_mode, benefits, features)
VALUES (
  'free_service',
  'Starter Service Provider',
  'Default free plan for professional service providers and artisans.',
  0,
  'NGN',
  true,
  true,
  1,
  'service',
  ARRAY['Up to 3 active services', 'Up to 5 images per service', 'Direct WhatsApp client inquiries'],
  '{"analytics": false, "showroom_cover": true}'::jsonb
)
ON CONFLICT (code) DO UPDATE SET target_mode = 'service';

INSERT INTO public.plans (code, name, description, amount_monthly, currency_code, is_default, is_active, sort_order, target_mode, benefits, features)
VALUES (
  'pro_service',
  'Pro Service Provider',
  'Premium visibility, unlimited services, and featured discovery slots.',
  10000,
  'NGN',
  false,
  true,
  2,
  'service',
  ARRAY['Unlimited active services', 'Up to 15 images per service', 'Video portfolio showcase', 'Priority client discovery', 'Verified service provider badge'],
  '{"analytics": true, "showroom_cover": true, "priority_search": true, "verification_badge": true}'::jsonb
)
ON CONFLICT (code) DO UPDATE SET target_mode = 'service';

-- Seed entitlements for service plans
DO $$
DECLARE
  v_free_id uuid;
  v_pro_id uuid;
BEGIN
  SELECT id INTO v_free_id FROM public.plans WHERE code = 'free_service';
  IF v_free_id IS NOT NULL THEN
    INSERT INTO public.plan_entitlements (plan_id, key, int_value)
    VALUES
      (v_free_id, 'max_active_services', 3),
      (v_free_id, 'max_service_images', 5),
      (v_free_id, 'max_service_videos', 0),
      (v_free_id, 'featured_slots', 0)
    ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
  END IF;

  SELECT id INTO v_pro_id FROM public.plans WHERE code = 'pro_service';
  IF v_pro_id IS NOT NULL THEN
    INSERT INTO public.plan_entitlements (plan_id, key, int_value)
    VALUES
      (v_pro_id, 'max_active_services', 50),
      (v_pro_id, 'max_service_images', 15),
      (v_pro_id, 'max_service_videos', 3),
      (v_pro_id, 'featured_slots', 5)
    ON CONFLICT (plan_id, key) DO UPDATE SET int_value = EXCLUDED.int_value;
  END IF;
END $$;

-- ===== Phase 3: Receiving Bank Accounts Managed by Administrator =====
CREATE TABLE IF NOT EXISTS public.receiving_bank_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  bank_name text NOT NULL,
  account_name text NOT NULL,
  account_number text NOT NULL,
  currency_code text NOT NULL DEFAULT 'NGN' REFERENCES public.currencies(code),
  country_code text REFERENCES public.countries(code),
  instructions text,
  is_active boolean NOT NULL DEFAULT true,
  sort_order int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

GRANT SELECT ON public.receiving_bank_accounts TO anon, authenticated;
GRANT ALL ON public.receiving_bank_accounts TO service_role;
GRANT INSERT, UPDATE, DELETE ON public.receiving_bank_accounts TO authenticated;
ALTER TABLE public.receiving_bank_accounts ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "anyone reads active receiving bank accounts" ON public.receiving_bank_accounts;
CREATE POLICY "anyone reads active receiving bank accounts" ON public.receiving_bank_accounts FOR SELECT TO anon, authenticated
  USING (is_active OR public.is_admin());

DROP POLICY IF EXISTS "admin manages receiving bank accounts" ON public.receiving_bank_accounts;
CREATE POLICY "admin manages receiving bank accounts" ON public.receiving_bank_accounts FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

-- Seed initial official receiving bank account for Nigeria
INSERT INTO public.receiving_bank_accounts (bank_name, account_name, account_number, currency_code, country_code, instructions, is_active, sort_order)
SELECT 'Zenith Bank', 'OpenMarket Global Ltd', '1012345678', 'NGN', 'NG', 'Please include your seller showroom name in the transfer description and upload your receipt screenshot.', true, 1
WHERE NOT EXISTS (SELECT 1 FROM public.receiving_bank_accounts LIMIT 1);

-- ===== Phase 4: Payment Submissions Architecture =====
DO $$ BEGIN
  CREATE TYPE public.payment_submission_status AS ENUM ('pending', 'processing', 'active', 'rejected', 'cancelled');
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

CREATE TABLE IF NOT EXISTS public.payment_submissions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  plan_id uuid NOT NULL REFERENCES public.plans(id) ON DELETE RESTRICT,
  account_id uuid REFERENCES public.receiving_bank_accounts(id) ON DELETE SET NULL,
  subscription_id uuid REFERENCES public.seller_subscriptions(id) ON DELETE SET NULL,
  amount numeric(14,2) NOT NULL CHECK (amount >= 0),
  currency_code text NOT NULL REFERENCES public.currencies(code),
  reference text NOT NULL UNIQUE,
  proof_media_id uuid REFERENCES public.media_assets(id) ON DELETE SET NULL,
  status public.payment_submission_status NOT NULL DEFAULT 'processing',
  processing_started_at timestamptz NOT NULL DEFAULT now(),
  auto_activate_at timestamptz NOT NULL DEFAULT (now() + interval '2 minutes'),
  activated_at timestamptz,
  reviewed_by uuid,
  review_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS payment_submissions_seller_idx ON public.payment_submissions(seller_id);
CREATE INDEX IF NOT EXISTS payment_submissions_status_idx ON public.payment_submissions(status);
CREATE INDEX IF NOT EXISTS payment_submissions_due_idx ON public.payment_submissions(status, auto_activate_at) WHERE status = 'processing';

GRANT SELECT, INSERT, UPDATE ON public.payment_submissions TO authenticated;
GRANT ALL ON public.payment_submissions TO service_role;
ALTER TABLE public.payment_submissions ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "owner or admin reads submissions" ON public.payment_submissions;
CREATE POLICY "owner or admin reads submissions" ON public.payment_submissions FOR SELECT TO authenticated
  USING (public.owns_seller(seller_id) OR public.is_admin());

DROP POLICY IF EXISTS "owner creates submission" ON public.payment_submissions;
CREATE POLICY "owner creates submission" ON public.payment_submissions FOR INSERT TO authenticated
  WITH CHECK (public.owns_seller(seller_id) AND auth.uid() IS NOT NULL);

DROP POLICY IF EXISTS "owner updates pending submission" ON public.payment_submissions;
CREATE POLICY "owner updates pending submission" ON public.payment_submissions FOR UPDATE TO authenticated
  USING (public.owns_seller(seller_id)) WITH CHECK (public.owns_seller(seller_id));

DROP POLICY IF EXISTS "admin manages submissions" ON public.payment_submissions;
CREATE POLICY "admin manages submissions" ON public.payment_submissions FOR ALL TO authenticated
  USING (public.is_admin()) WITH CHECK (public.is_admin());

-- ===== Phase 5: Atomic Subscription Activation Function =====
CREATE OR REPLACE FUNCTION public.activate_subscription_submission(
  p_submission_id uuid,
  p_actor_id uuid DEFAULT NULL,
  p_reason text DEFAULT 'Manual bank transfer verified'
) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  v_sub public.payment_submissions;
  v_plan public.plans;
  v_seller public.sellers;
  v_new_sub_id uuid;
  v_starts_at timestamptz := now();
  v_expires_at timestamptz := now() + interval '30 days';
  v_current_expiry timestamptz;
BEGIN
  -- 1. Fetch and lock submission
  SELECT * INTO v_sub FROM public.payment_submissions WHERE id = p_submission_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'SUBMISSION_NOT_FOUND';
  END IF;

  IF v_sub.status = 'active' AND v_sub.subscription_id IS NOT NULL THEN
    RETURN v_sub.subscription_id;
  END IF;

  -- 2. Fetch seller and plan
  SELECT * INTO v_seller FROM public.sellers WHERE id = v_sub.seller_id;
  IF NOT FOUND OR v_seller.status <> 'active' THEN
    RAISE EXCEPTION 'SELLER_NOT_ACTIVE';
  END IF;

  SELECT * INTO v_plan FROM public.plans WHERE id = v_sub.plan_id;
  IF NOT FOUND OR NOT v_plan.is_active THEN
    RAISE EXCEPTION 'PLAN_NOT_ACTIVE';
  END IF;

  -- Validate target mode matches seller mode
  IF v_plan.target_mode <> v_seller.mode THEN
    RAISE EXCEPTION 'PLAN_MODE_MISMATCH: plan is % but seller is %', v_plan.target_mode, v_seller.mode;
  END IF;

  -- 3. Check existing active subscription to extend expiry date if active
  SELECT expires_at INTO v_current_expiry
  FROM public.seller_subscriptions
  WHERE seller_id = v_seller.id AND status = 'active' AND expires_at > now()
  ORDER BY expires_at DESC LIMIT 1;

  IF v_current_expiry IS NOT NULL AND v_current_expiry > now() THEN
    v_expires_at := v_current_expiry + interval '30 days';
  END IF;

  -- 4. Expire/cancel any previous active subscriptions
  UPDATE public.seller_subscriptions
  SET status = 'cancelled', change_reason = 'Upgraded/Renewed via submission ' || v_sub.reference, ended_at = now()
  WHERE seller_id = v_seller.id AND status = 'active';

  -- 5. Insert new subscription
  INSERT INTO public.seller_subscriptions (seller_id, plan_id, status, starts_at, expires_at, change_reason)
  VALUES (v_seller.id, v_plan.id, 'active', v_starts_at, v_expires_at, p_reason)
  RETURNING id INTO v_new_sub_id;

  -- 6. Record in subscription_history
  INSERT INTO public.subscription_history (subscription_id, seller_id, actor_id, from_status, to_status, reason)
  VALUES (v_new_sub_id, v_seller.id, coalesce(p_actor_id, v_seller.owner_id), NULL, 'active', p_reason);

  -- 7. Update submission record
  UPDATE public.payment_submissions
  SET status = 'active', activated_at = now(), subscription_id = v_new_sub_id,
      reviewed_by = p_actor_id, review_note = p_reason, updated_at = now()
  WHERE id = p_submission_id;

  -- 8. Denormalize on seller record for compatibility
  UPDATE public.sellers SET plan_id = v_plan.id, updated_at = now() WHERE id = v_seller.id;

  -- 9. Insert lifecycle notification
  INSERT INTO public.notifications (user_id, title, body, payload)
  VALUES (
    v_seller.owner_id,
    'Subscription Activated!',
    'Your ' || v_plan.name || ' subscription is now active until ' || to_char(v_expires_at, 'Mon DD, YYYY') || '.',
    jsonb_build_object('type', 'subscription_activated', 'plan_id', v_plan.id, 'subscription_id', v_new_sub_id)
  );

  RETURN v_new_sub_id;
END $$;

GRANT EXECUTE ON FUNCTION public.activate_subscription_submission(uuid, uuid, text) TO authenticated, service_role;

-- ===== Phase 6: Automatic 2-Minute Due Submissions Check Function =====
CREATE OR REPLACE FUNCTION public.check_and_activate_due_submissions(p_seller_id uuid DEFAULT NULL)
RETURNS int LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  rec RECORD;
  cnt int := 0;
BEGIN
  FOR rec IN
    SELECT id FROM public.payment_submissions
    WHERE status = 'processing'
      AND auto_activate_at <= now()
      AND (p_seller_id IS NULL OR seller_id = p_seller_id)
    FOR UPDATE SKIP LOCKED
  LOOP
    PERFORM public.activate_subscription_submission(rec.id, NULL, 'Automatic 2-minute processing activation');
    cnt := cnt + 1;
  END LOOP;
  RETURN cnt;
END $$;

GRANT EXECUTE ON FUNCTION public.check_and_activate_due_submissions(uuid) TO anon, authenticated, service_role;

-- ===== Phase 7: Authoritative Time & Mode-Aware Entitlement Function =====
CREATE OR REPLACE FUNCTION public.seller_entitlement(_seller uuid,_key text) RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path=public AS $$
  SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM public.sellers WHERE id=_seller AND status='active') THEN 0 ELSE coalesce(
  (SELECT e.int_value FROM public.seller_subscriptions ss JOIN public.sellers s ON s.id=ss.seller_id JOIN public.plans p ON p.id=ss.plan_id AND p.is_active AND p.target_mode=s.mode JOIN public.plan_entitlements e ON e.plan_id=p.id AND e.key=_key WHERE ss.seller_id=_seller AND ss.status='active' AND ss.starts_at<=now() AND ss.expires_at>now() ORDER BY ss.starts_at DESC,ss.created_at DESC LIMIT 1),
  (SELECT e.int_value FROM public.sellers s JOIN public.plans p ON p.id=s.plan_id AND p.is_active AND p.target_mode=s.mode JOIN public.plan_entitlements e ON e.plan_id=p.id AND e.key=_key WHERE s.id=_seller AND NOT EXISTS(SELECT 1 FROM public.seller_subscriptions ss WHERE ss.seller_id=_seller)),
  (SELECT e.int_value FROM public.sellers s JOIN public.plans p ON p.is_default AND p.is_active AND p.target_mode=s.mode JOIN public.plan_entitlements e ON e.plan_id=p.id AND e.key=_key WHERE s.id=_seller),
  0) END
$$;
