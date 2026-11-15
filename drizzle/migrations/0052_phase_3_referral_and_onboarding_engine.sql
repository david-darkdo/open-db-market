-- ============================================================================
-- Migration 0052: Phase 3 — Complete Referral, Business Onboarding,
-- Attribution, Fraud Governance & Configurable Reward Engine
-- ============================================================================

-- 0. Reconcile Wallet & Subscription Helper Compatibility
-- ----------------------------------------------------------------------------
-- Ensure coin_transactions_type_check and coin_ledger_account_type accept all
-- Phase 2 / 2.1 / 3 canonical values so no RPC ever fails constraint checks.
ALTER TABLE public.coin_transactions
  DROP CONSTRAINT IF EXISTS coin_transactions_type_check;

ALTER TABLE public.coin_transactions
  ADD CONSTRAINT coin_transactions_type_check CHECK (
    transaction_type = ANY (ARRAY[
      'coin_purchase'::text,
      'purchase'::text,
      'subscription_payment'::text,
      'subscription_partial_payment'::text,
      'subscription_reward'::text,
      'reward'::text,
      'promotion_spend'::text,
      'activity_spend'::text,
      'onboarding_reward'::text,
      'referral_reward'::text,
      'gift_received'::text,
      'gift_sent'::text,
      'transfer_received'::text,
      'transfer_sent'::text,
      'admin_adjustment'::text,
      'refund'::text,
      'reversal'::text
    ])
  );

ALTER TABLE public.coin_ledger_entries
  DROP CONSTRAINT IF EXISTS coin_ledger_account_type;

ALTER TABLE public.coin_ledger_entries
  ADD CONSTRAINT coin_ledger_account_type CHECK (
    account_type = ANY (ARRAY[
      'user_wallet'::text,
      'system_treasury'::text,
      'system_revenue'::text,
      'system_promotions'::text,
      'escrow_reserve'::text,
      'platform_subscription'::text,
      'platform_purchase'::text
    ])
  );

-- Ensure activate_seller_plan helper exists for 100% full-coin subscription activation
CREATE OR REPLACE FUNCTION public.activate_seller_plan(
  p_seller_id uuid,
  p_plan_id uuid,
  p_duration interval DEFAULT interval '30 days',
  p_reason text DEFAULT 'Activated via Zitro Coins'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_seller public.sellers;
  v_plan public.plans;
  v_starts_at timestamptz := now();
  v_expires_at timestamptz := now() + coalesce(p_duration, interval '30 days');
  v_current_expiry timestamptz;
  v_new_sub_id uuid;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND NOT coalesce(public.is_admin(), false)
     AND current_setting('app.subscription_activation', true) IS DISTINCT FROM 'true' THEN
    IF auth.uid() IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.sellers WHERE id = p_seller_id AND owner_id = auth.uid()
    ) THEN
      RAISE EXCEPTION 'ACCESS_DENIED: Not authorized to activate plan for this seller';
    END IF;
  END IF;

  PERFORM set_config('app.subscription_activation', 'true', true);

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id FOR UPDATE;
  IF NOT FOUND OR v_seller.status <> 'active' THEN
    RAISE EXCEPTION 'SELLER_NOT_ACTIVE';
  END IF;

  SELECT * INTO v_plan FROM public.plans WHERE id = p_plan_id;
  IF NOT FOUND OR NOT v_plan.is_active THEN
    RAISE EXCEPTION 'PLAN_NOT_ACTIVE';
  END IF;

  IF v_plan.target_mode <> v_seller.mode THEN
    RAISE EXCEPTION 'PLAN_MODE_MISMATCH: plan is % but seller is %', v_plan.target_mode, v_seller.mode;
  END IF;

  SELECT expires_at INTO v_current_expiry
  FROM public.seller_subscriptions
  WHERE seller_id = v_seller.id AND status = 'active' AND expires_at > now()
  ORDER BY expires_at DESC LIMIT 1;

  IF v_current_expiry IS NOT NULL AND v_current_expiry > now() THEN
    v_expires_at := v_current_expiry + coalesce(p_duration, interval '30 days');
  END IF;

  UPDATE public.seller_subscriptions
  SET status = 'cancelled',
      change_reason = 'Upgraded/Renewed: ' || coalesce(p_reason, 'Coin subscription'),
      ended_at = now()
  WHERE seller_id = v_seller.id AND status = 'active';

  INSERT INTO public.seller_subscriptions (
    seller_id, plan_id, status, starts_at, expires_at, change_reason
  ) VALUES (
    v_seller.id, v_plan.id, 'active', v_starts_at, v_expires_at, coalesce(p_reason, 'Activated via Zitro Coins')
  ) RETURNING id INTO v_new_sub_id;

  UPDATE public.sellers
  SET plan_id = v_plan.id, updated_at = now()
  WHERE id = v_seller.id;

  RETURN v_new_sub_id;
END;
$$;

REVOKE ALL ON FUNCTION public.activate_seller_plan(uuid, uuid, interval, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.activate_seller_plan(uuid, uuid, interval, text) TO service_role;

-- Update get_wallet_summary and admin_get_coin_overview to recognize all canonical transaction types
CREATE OR REPLACE FUNCTION public.get_wallet_summary(p_user_id UUID)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_wallet public.wallets;
  v_purchased bigint;
  v_earned bigint;
  v_received bigint;
  v_spent bigint;
BEGIN
  IF current_user = 'anon'
     OR coalesce(auth.role(), 'anon') = 'anon'
     OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user <> 'postgres') THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot view wallet summaries';
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You are not authorized to view this wallet summary';
    END IF;
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id;
  IF v_wallet.id IS NULL THEN
    RETURN jsonb_build_object(
      'user_id', p_user_id,
      'balance', 0,
      'reserved_balance', 0,
      'spendable_balance', 0,
      'total_purchased', 0,
      'total_earned', 0,
      'total_received', 0,
      'total_spent', 0,
      'status', 'none'
    );
  END IF;

  SELECT coalesce(sum(amount), 0) INTO v_purchased
  FROM public.coin_transactions
  WHERE user_id = p_user_id
    AND transaction_type IN ('purchase', 'coin_purchase')
    AND status = 'completed';

  SELECT coalesce(sum(amount), 0) INTO v_earned
  FROM public.coin_transactions
  WHERE user_id = p_user_id
    AND transaction_type IN ('reward', 'subscription_reward', 'onboarding_reward', 'referral_reward')
    AND status = 'completed';

  SELECT coalesce(sum(amount), 0) INTO v_received
  FROM public.coin_transactions
  WHERE beneficiary_user_id = p_user_id
    AND transaction_type IN ('gift_received', 'transfer_received')
    AND status = 'completed';

  SELECT coalesce(sum(amount), 0) INTO v_spent
  FROM public.coin_transactions
  WHERE user_id = p_user_id
    AND transaction_type IN ('subscription_payment', 'subscription_partial_payment', 'activity_spend', 'promotion_spend', 'gift_sent', 'transfer_sent')
    AND status = 'completed';

  RETURN jsonb_build_object(
    'user_id', v_wallet.user_id,
    'wallet_id', v_wallet.id,
    'balance', v_wallet.balance,
    'reserved_balance', v_wallet.reserved_balance,
    'spendable_balance', (v_wallet.balance - v_wallet.reserved_balance),
    'total_purchased', v_purchased,
    'total_earned', v_earned,
    'total_received', v_received,
    'total_spent', v_spent,
    'status', v_wallet.status
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_wallet_summary(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_wallet_summary(uuid) TO authenticated, service_role;

-- ============================================================================
-- 1. PHASE 3 TABLES & INDEXES
-- ============================================================================

-- 1.1 Referral Codes (Unique Referral Identity per User)
CREATE TABLE IF NOT EXISTS public.referral_codes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  code text NOT NULL,
  status text NOT NULL DEFAULT 'active',
  is_active boolean NOT NULL DEFAULT true,
  suspension_reason text,
  suspended_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  suspended_at timestamptz,
  visit_count bigint NOT NULL DEFAULT 0,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT referral_codes_user_id_uq UNIQUE (user_id),
  CONSTRAINT referral_codes_code_uq UNIQUE (code),
  CONSTRAINT referral_codes_status_check CHECK (status IN ('active', 'suspended')),
  CONSTRAINT referral_codes_visit_count_nonneg CHECK (visit_count >= 0),
  CONSTRAINT referral_codes_code_format CHECK (char_length(code) BETWEEN 5 AND 24)
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_referral_codes_lower_code ON public.referral_codes (lower(code));
CREATE INDEX IF NOT EXISTS idx_referral_codes_status ON public.referral_codes (status, is_active);

-- 1.2 Referral Link Visits (Pre-Registration Link Click Telemetry)
CREATE TABLE IF NOT EXISTS public.referral_link_visits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  referral_code_id uuid NOT NULL REFERENCES public.referral_codes(id) ON DELETE CASCADE,
  referral_code text NOT NULL,
  session_id text NOT NULL,
  landing_path text NOT NULL DEFAULT '/auth',
  device_signal_hash text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_referral_visits_code_created ON public.referral_link_visits (referral_code_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_referral_visits_session ON public.referral_link_visits (referral_code_id, session_id);

-- 1.3 Referral Attributions (Durable Referrer -> Referred User Relationship)
CREATE TABLE IF NOT EXISTS public.referral_attributions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  referred_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  referrer_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  referral_code_id uuid NOT NULL REFERENCES public.referral_codes(id) ON DELETE RESTRICT,
  referral_code_used text NOT NULL,
  attribution_method text NOT NULL DEFAULT 'link',
  attribution_state text NOT NULL DEFAULT 'accepted',
  verification_status text NOT NULL DEFAULT 'verified',
  risk_classification text NOT NULL DEFAULT 'normal',
  risk_score int NOT NULL DEFAULT 0,
  risk_reasons jsonb NOT NULL DEFAULT '[]'::jsonb,
  device_signal_hash text,
  network_signal_hash text,
  attributed_at timestamptz NOT NULL DEFAULT now(),
  registered_at timestamptz NOT NULL DEFAULT now(),
  locked_at timestamptz NOT NULL DEFAULT now(),
  reviewed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  review_note text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT referral_attributions_referred_user_uq UNIQUE (referred_user_id),
  CONSTRAINT referral_attributions_no_self_referral CHECK (referred_user_id <> referrer_user_id),
  CONSTRAINT referral_attributions_method_check CHECK (attribution_method IN ('link', 'manual_code')),
  CONSTRAINT referral_attributions_state_check CHECK (attribution_state IN ('captured', 'accepted', 'verified', 'rejected', 'revoked')),
  CONSTRAINT referral_attributions_verification_check CHECK (verification_status IN ('pending', 'verified')),
  CONSTRAINT referral_attributions_risk_check CHECK (risk_classification IN ('normal', 'low_risk', 'needs_review', 'high_risk', 'confirmed_fraud')),
  CONSTRAINT referral_attributions_risk_score_nonneg CHECK (risk_score >= 0)
);

CREATE INDEX IF NOT EXISTS idx_referral_attr_referrer ON public.referral_attributions (referrer_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_referral_attr_code ON public.referral_attributions (referral_code_id);
CREATE INDEX IF NOT EXISTS idx_referral_attr_risk ON public.referral_attributions (risk_classification, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_referral_attr_device ON public.referral_attributions (device_signal_hash) WHERE device_signal_hash IS NOT NULL;

-- 1.4 Referral Milestones (Onboarding & Subscription Progression per User)
CREATE TABLE IF NOT EXISTS public.referral_milestones (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  referred_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  attribution_id uuid REFERENCES public.referral_attributions(id) ON DELETE SET NULL,
  seller_id uuid REFERENCES public.sellers(id) ON DELETE SET NULL,
  milestone_key text NOT NULL,
  status text NOT NULL DEFAULT 'completed',
  progress_count int NOT NULL DEFAULT 1,
  threshold_count int NOT NULL DEFAULT 1,
  qualifying_entity_id uuid,
  evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  completed_at timestamptz,
  evaluated_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT referral_milestones_user_key_uq UNIQUE (referred_user_id, milestone_key),
  CONSTRAINT referral_milestones_key_check CHECK (milestone_key IN ('registered', 'profile_completed', 'onboarding_6_products', 'subscription_confirmed')),
  CONSTRAINT referral_milestones_status_check CHECK (status IN ('pending', 'in_progress', 'completed', 'reward_pending', 'rewarded', 'rejected', 'under_review', 'reversed')),
  CONSTRAINT referral_milestones_progress_nonneg CHECK (progress_count >= 0),
  CONSTRAINT referral_milestones_threshold_pos CHECK (threshold_count >= 1)
);

CREATE INDEX IF NOT EXISTS idx_referral_milestones_user ON public.referral_milestones (referred_user_id);
CREATE INDEX IF NOT EXISTS idx_referral_milestones_attr ON public.referral_milestones (attribution_id);
CREATE INDEX IF NOT EXISTS idx_referral_milestones_status ON public.referral_milestones (milestone_key, status);

-- 1.5 Referral Reward Rules (Commercial Configuration — Seeded Disabled & 0 Coins)
CREATE TABLE IF NOT EXISTS public.referral_reward_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  rule_key text NOT NULL UNIQUE,
  name text NOT NULL,
  description text,
  milestone_key text NOT NULL,
  recipient_role text NOT NULL,
  reward_coins bigint NOT NULL DEFAULT 0,
  is_enabled boolean NOT NULL DEFAULT false,
  product_threshold int NOT NULL DEFAULT 6,
  first_paid_subscription_only boolean NOT NULL DEFAULT true,
  min_subscription_amount numeric(14,2) NOT NULL DEFAULT 0,
  requires_manual_review boolean NOT NULL DEFAULT false,
  auto_hold_on_risk boolean NOT NULL DEFAULT true,
  config_version int NOT NULL DEFAULT 1,
  admin_notes text,
  effective_from timestamptz NOT NULL DEFAULT now(),
  effective_to timestamptz,
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT referral_reward_rules_milestone_recipient_uq UNIQUE (milestone_key, recipient_role),
  CONSTRAINT referral_reward_rules_milestone_check CHECK (milestone_key IN ('registered', 'profile_completed', 'onboarding_6_products', 'subscription_confirmed')),
  CONSTRAINT referral_reward_rules_recipient_check CHECK (recipient_role IN ('referrer', 'referred_user')),
  CONSTRAINT referral_reward_rules_coins_nonneg CHECK (reward_coins >= 0),
  CONSTRAINT referral_reward_rules_threshold_check CHECK (product_threshold BETWEEN 1 AND 50),
  CONSTRAINT referral_reward_rules_min_sub_nonneg CHECK (min_subscription_amount >= 0),
  CONSTRAINT referral_reward_rules_version_pos CHECK (config_version >= 1)
);

CREATE INDEX IF NOT EXISTS idx_referral_rules_lookup ON public.referral_reward_rules (milestone_key, recipient_role, is_enabled);

-- 1.6 Referral Rewards (Immutable Settlement & Reversal Ledger Link)
CREATE TABLE IF NOT EXISTS public.referral_rewards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  referred_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  recipient_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  recipient_role text NOT NULL,
  attribution_id uuid REFERENCES public.referral_attributions(id) ON DELETE SET NULL,
  milestone_id uuid NOT NULL REFERENCES public.referral_milestones(id) ON DELETE RESTRICT,
  milestone_key text NOT NULL,
  rule_id uuid REFERENCES public.referral_reward_rules(id) ON DELETE SET NULL,
  rule_key_snapshot text NOT NULL,
  rule_version_snapshot int NOT NULL DEFAULT 1,
  rule_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  coin_amount bigint NOT NULL,
  status text NOT NULL DEFAULT 'pending',
  idempotency_key text NOT NULL,
  wallet_transaction_id uuid REFERENCES public.coin_transactions(id) ON DELETE RESTRICT,
  reversal_transaction_id uuid REFERENCES public.coin_transactions(id) ON DELETE RESTRICT,
  reversal_reason text,
  reversed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reversed_at timestamptz,
  reviewed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  review_note text,
  settled_at timestamptz,
  last_error text,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT referral_rewards_idempotency_uq UNIQUE (idempotency_key),
  CONSTRAINT referral_rewards_user_milestone_role_uq UNIQUE (referred_user_id, milestone_key, recipient_role),
  CONSTRAINT referral_rewards_recipient_role_check CHECK (recipient_role IN ('referrer', 'referred_user')),
  CONSTRAINT referral_rewards_milestone_check CHECK (milestone_key IN ('registered', 'profile_completed', 'onboarding_6_products', 'subscription_confirmed')),
  CONSTRAINT referral_rewards_amount_pos CHECK (coin_amount > 0),
  CONSTRAINT referral_rewards_status_check CHECK (status IN ('pending', 'under_review', 'credited', 'rejected', 'reversed', 'failed'))
);

CREATE INDEX IF NOT EXISTS idx_referral_rewards_recipient ON public.referral_rewards (recipient_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_referral_rewards_referred ON public.referral_rewards (referred_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_referral_rewards_status ON public.referral_rewards (status, created_at DESC);

-- 1.7 Referral Audit Logs (Immutable Governance & Risk Review Trail)
CREATE TABLE IF NOT EXISTS public.referral_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  action text NOT NULL,
  target_type text NOT NULL,
  target_id text NOT NULL,
  previous_data jsonb,
  new_data jsonb,
  reason text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_referral_audit_created ON public.referral_audit_logs (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_referral_audit_target ON public.referral_audit_logs (target_type, target_id);

-- ============================================================================
-- 2. SEED INITIAL SAFE COMMERCIAL DEFAULTS (reward_coins = 0, is_enabled = false)
-- ============================================================================
INSERT INTO public.referral_reward_rules (
  rule_key, name, description, milestone_key, recipient_role,
  reward_coins, is_enabled, product_threshold, first_paid_subscription_only, min_subscription_amount
) VALUES
  (
    'registered_referrer',
    'Referrer Reward — Account Registration',
    'Coins awarded to the referrer when an invited user creates and verifies a Zitro Market account.',
    'registered', 'referrer', 0, false, 6, true, 0
  ),
  (
    'registered_referred_user',
    'Welcome Reward — New Referred User Registration',
    'Coins awarded to the newly registered user when they join via a valid referral link or code.',
    'registered', 'referred_user', 0, false, 6, true, 0
  ),
  (
    'profile_completed_referrer',
    'Referrer Reward — Business Profile Completed',
    'Coins awarded to the referrer when their referred user completes all required business profile & showroom fields.',
    'profile_completed', 'referrer', 0, false, 6, true, 0
  ),
  (
    'profile_completed_referred_user',
    'Onboarding Reward — Business Profile Completed',
    'Coins awarded to the referred user upon completing their business profile and showroom setup.',
    'profile_completed', 'referred_user', 0, false, 6, true, 0
  ),
  (
    'onboarding_6_products_referrer',
    'Referrer Reward — 6 Active Products Uploaded',
    'Coins awarded to the referrer when their referred merchant publishes 6 qualifying active products.',
    'onboarding_6_products', 'referrer', 0, false, 6, true, 0
  ),
  (
    'onboarding_6_products_referred_user',
    'Onboarding Reward — 6 Active Products Uploaded',
    'Coins awarded to the referred merchant upon publishing 6 qualifying active products under their Starter Merchant allowance.',
    'onboarding_6_products', 'referred_user', 0, false, 6, true, 0
  ),
  (
    'subscription_confirmed_referrer',
    'Referrer Reward — Confirmed Paid Subscription',
    'Coins awarded to the referrer when their referred merchant activates a confirmed paid subscription plan.',
    'subscription_confirmed', 'referrer', 0, false, 6, true, 0
  ),
  (
    'subscription_confirmed_referred_user',
    'Subscriber Bonus — Confirmed Paid Subscription',
    'Coins awarded to the referred merchant when they activate their first confirmed paid subscription plan.',
    'subscription_confirmed', 'referred_user', 0, false, 6, true, 0
  )
ON CONFLICT (rule_key) DO NOTHING;

-- Ensure audit_coin_config_change safely resolves an existing admin profile during SQL migrations
CREATE OR REPLACE FUNCTION public.audit_coin_config_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_action text := TG_OP || '_' || TG_TABLE_NAME;
  v_prev jsonb := CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) ELSE NULL END;
  v_new jsonb := CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) ELSE NULL END;
BEGIN
  IF v_admin_id IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = v_admin_id) THEN
    SELECT ur.user_id INTO v_admin_id
    FROM public.user_roles ur
    JOIN public.profiles p ON p.id = ur.user_id
    WHERE ur.role = 'admin'
    LIMIT 1;
  END IF;

  IF v_admin_id IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (
      admin_id,
      action,
      target_type,
      target_id,
      previous_data,
      new_data,
      reason
    ) VALUES (
      v_admin_id,
      v_action,
      TG_TABLE_NAME,
      CASE WHEN TG_OP = 'DELETE' THEN OLD.id::text ELSE NEW.id::text END,
      v_prev,
      v_new,
      'Command Center ' || TG_TABLE_NAME || ' update'
    );
  END IF;

  RETURN COALESCE(NEW, OLD);
END;
$$;

-- Also ensure legacy coin_activity_rules onboarding/referral rows do not conflict or mislead
UPDATE public.coin_activity_rules
SET is_active = false, coin_amount = 0, updated_at = now()
WHERE activity_key IN (
  'referral_subscription_reward',
  'referral_registration_bonus',
  'referral_subscription_bonus',
  'onboarding_profile_complete',
  'onboarding_first_listing',
  'onboarding_first_products'
)
  AND (is_active <> false OR coin_amount <> 0);

-- ============================================================================
-- 3. ROW-LEVEL SECURITY (RLS) & TABLE GRANTS
-- ============================================================================
ALTER TABLE public.referral_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.referral_link_visits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.referral_attributions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.referral_milestones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.referral_reward_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.referral_rewards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.referral_audit_logs ENABLE ROW LEVEL SECURITY;

-- Revoke direct write access from anon and authenticated; all mutations go through trusted RPCs
REVOKE ALL ON public.referral_codes FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.referral_link_visits FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.referral_attributions FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.referral_milestones FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.referral_reward_rules FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.referral_rewards FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.referral_audit_logs FROM PUBLIC, anon, authenticated;

GRANT SELECT ON public.referral_codes TO authenticated;
GRANT SELECT ON public.referral_attributions TO authenticated;
GRANT SELECT ON public.referral_milestones TO authenticated;
GRANT SELECT ON public.referral_reward_rules TO anon, authenticated;
GRANT SELECT ON public.referral_rewards TO authenticated;
GRANT SELECT ON public.referral_audit_logs TO authenticated;
GRANT SELECT ON public.referral_link_visits TO authenticated;

GRANT ALL ON public.referral_codes TO service_role;
GRANT ALL ON public.referral_link_visits TO service_role;
GRANT ALL ON public.referral_attributions TO service_role;
GRANT ALL ON public.referral_milestones TO service_role;
GRANT ALL ON public.referral_reward_rules TO service_role;
GRANT ALL ON public.referral_rewards TO service_role;
GRANT ALL ON public.referral_audit_logs TO service_role;

-- RLS Policies
DROP POLICY IF EXISTS "Users read own referral code or admin" ON public.referral_codes;
CREATE POLICY "Users read own referral code or admin" ON public.referral_codes
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR public.is_admin());

DROP POLICY IF EXISTS "Admins read referral visits" ON public.referral_link_visits;
CREATE POLICY "Admins read referral visits" ON public.referral_link_visits
  FOR SELECT TO authenticated
  USING (public.is_admin());

DROP POLICY IF EXISTS "Users read own referral attributions or admin" ON public.referral_attributions;
CREATE POLICY "Users read own referral attributions or admin" ON public.referral_attributions
  FOR SELECT TO authenticated
  USING (auth.uid() = referred_user_id OR auth.uid() = referrer_user_id OR public.is_admin());

DROP POLICY IF EXISTS "Users read own or referred milestones or admin" ON public.referral_milestones;
CREATE POLICY "Users read own or referred milestones or admin" ON public.referral_milestones
  FOR SELECT TO authenticated
  USING (
    auth.uid() = referred_user_id
    OR EXISTS (
      SELECT 1 FROM public.referral_attributions ra
      WHERE ra.id = referral_milestones.attribution_id
        AND ra.referrer_user_id = auth.uid()
    )
    OR public.is_admin()
  );

DROP POLICY IF EXISTS "Anyone reads referral reward rules" ON public.referral_reward_rules;
CREATE POLICY "Anyone reads referral reward rules" ON public.referral_reward_rules
  FOR SELECT TO anon, authenticated
  USING (is_enabled = true OR public.is_admin());

DROP POLICY IF EXISTS "Users read own referral rewards or admin" ON public.referral_rewards;
CREATE POLICY "Users read own referral rewards or admin" ON public.referral_rewards
  FOR SELECT TO authenticated
  USING (auth.uid() = recipient_user_id OR public.is_admin());

DROP POLICY IF EXISTS "Admins read referral audit logs" ON public.referral_audit_logs;
CREATE POLICY "Admins read referral audit logs" ON public.referral_audit_logs
  FOR SELECT TO authenticated
  USING (public.is_admin());

-- ============================================================================
-- 4. CORE SERVER-SIDE FUNCTIONS (REFERRAL IDENTITY, ATTRIBUTION, MILESTONES, REWARDS)
-- ============================================================================

-- 4.1 Helper: Generate Collision-Resistant Human-Readable Code (ZM-XXXXXX)
CREATE OR REPLACE FUNCTION public.generate_unique_referral_code_string()
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_chars text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  v_code text;
  v_i int;
  v_attempt int := 0;
BEGIN
  LOOP
    v_attempt := v_attempt + 1;
    v_code := 'ZM-';
    FOR v_i IN 1..6 LOOP
      v_code := v_code || substr(v_chars, floor(random() * length(v_chars) + 1)::int, 1);
    END LOOP;

    IF NOT EXISTS (SELECT 1 FROM public.referral_codes WHERE lower(code) = lower(v_code)) THEN
      RETURN v_code;
    END IF;

    IF v_attempt > 25 THEN
      v_code := 'ZM-' || upper(substr(md5(gen_random_uuid()::text), 1, 8));
      IF NOT EXISTS (SELECT 1 FROM public.referral_codes WHERE lower(code) = lower(v_code)) THEN
        RETURN v_code;
      END IF;
    END IF;
  END LOOP;
END;
$$;

REVOKE ALL ON FUNCTION public.generate_unique_referral_code_string() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.generate_unique_referral_code_string() TO service_role;

-- 4.2 Generate or Retrieve User Referral Identity
CREATE OR REPLACE FUNCTION public.get_or_create_referral_identity(p_user_id uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_target_user_id uuid;
  v_rec public.referral_codes;
  v_candidate text;
  v_tries int := 0;
BEGIN
  IF current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot generate or access referral identities';
  END IF;

  v_target_user_id := coalesce(p_user_id, auth.uid());
  IF v_target_user_id IS NULL THEN
    RAISE EXCEPTION 'ACCESS_DENIED: User identity required';
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    IF auth.uid() IS NULL OR auth.uid() <> v_target_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You can only access your own referral identity';
    END IF;
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = v_target_user_id) THEN
    RAISE EXCEPTION 'PROFILE_NOT_FOUND: User profile does not exist';
  END IF;

  SELECT * INTO v_rec FROM public.referral_codes WHERE user_id = v_target_user_id;

  IF v_rec.id IS NULL THEN
    LOOP
      v_tries := v_tries + 1;
      v_candidate := public.generate_unique_referral_code_string();
      BEGIN
        INSERT INTO public.referral_codes (user_id, code, status, is_active)
        VALUES (v_target_user_id, v_candidate, 'active', true)
        ON CONFLICT (user_id) DO NOTHING
        RETURNING * INTO v_rec;

        IF v_rec.id IS NULL THEN
          SELECT * INTO v_rec FROM public.referral_codes WHERE user_id = v_target_user_id;
        END IF;
        EXIT WHEN v_rec.id IS NOT NULL OR v_tries >= 10;
      EXCEPTION WHEN unique_violation THEN
        -- Retry if random code collided concurrently
        SELECT * INTO v_rec FROM public.referral_codes WHERE user_id = v_target_user_id;
        EXIT WHEN v_rec.id IS NOT NULL OR v_tries >= 10;
      END;
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'id', v_rec.id,
    'user_id', v_rec.user_id,
    'code', v_rec.code,
    'status', v_rec.status,
    'is_active', v_rec.is_active,
    'visit_count', v_rec.visit_count,
    'referral_link', 'https://zitromarket.com/auth?ref=' || v_rec.code,
    'created_at', v_rec.created_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_or_create_referral_identity(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_or_create_referral_identity(uuid) TO authenticated, service_role;

-- 4.3 Validate Referral Code (Safe for Pre-Registration / Signup Check)
CREATE OR REPLACE FUNCTION public.validate_referral_code(p_code text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_clean text := upper(btrim(coalesce(p_code, '')));
  v_rc public.referral_codes;
  v_referrer_name text;
BEGIN
  IF v_clean = '' OR length(v_clean) < 4 THEN
    RETURN jsonb_build_object('valid', false, 'error', 'INVALID_CODE', 'message', 'Please enter a valid referral code.');
  END IF;

  SELECT * INTO v_rc
  FROM public.referral_codes
  WHERE lower(code) = lower(v_clean);

  IF v_rc.id IS NULL THEN
    RETURN jsonb_build_object('valid', false, 'error', 'CODE_NOT_FOUND', 'message', 'Referral code was not found.');
  END IF;

  IF v_rc.status <> 'active' OR NOT v_rc.is_active THEN
    RETURN jsonb_build_object('valid', false, 'error', 'CODE_SUSPENDED', 'message', 'This referral code is no longer active.');
  END IF;

  IF auth.uid() IS NOT NULL AND v_rc.user_id = auth.uid() THEN
    RETURN jsonb_build_object('valid', false, 'error', 'SELF_REFERRAL_FORBIDDEN', 'message', 'You cannot use your own referral code.');
  END IF;

  SELECT coalesce(sf.display_name, p.display_name, 'Zitro Market Member')
  INTO v_referrer_name
  FROM public.profiles p
  LEFT JOIN public.sellers s ON s.owner_id = p.id
  LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
  WHERE p.id = v_rc.user_id
  LIMIT 1;

  RETURN jsonb_build_object(
    'valid', true,
    'code', v_rc.code,
    'referrer_display_name', coalesce(v_referrer_name, 'Zitro Market Member')
  );
END;
$$;

REVOKE ALL ON FUNCTION public.validate_referral_code(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.validate_referral_code(text) TO anon, authenticated, service_role;

-- 4.4 Record Referral Link Visit (Deduplicated per session within 24h)
CREATE OR REPLACE FUNCTION public.record_referral_link_visit(
  p_code text,
  p_session_id text,
  p_landing_path text DEFAULT '/auth',
  p_device_signal text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_clean text := upper(btrim(coalesce(p_code, '')));
  v_session text := btrim(coalesce(p_session_id, ''));
  v_rc public.referral_codes;
  v_recent_id uuid;
BEGIN
  IF v_clean = '' OR length(v_session) < 6 THEN
    RETURN jsonb_build_object('recorded', false, 'error', 'INVALID_INPUT');
  END IF;

  SELECT * INTO v_rc
  FROM public.referral_codes
  WHERE lower(code) = lower(v_clean) AND status = 'active' AND is_active = true;

  IF v_rc.id IS NULL THEN
    RETURN jsonb_build_object('recorded', false, 'error', 'CODE_NOT_FOUND_OR_INACTIVE');
  END IF;

  -- Ignore self-visits if logged in
  IF auth.uid() IS NOT NULL AND v_rc.user_id = auth.uid() THEN
    RETURN jsonb_build_object('recorded', false, 'self_excluded', true);
  END IF;

  SELECT id INTO v_recent_id
  FROM public.referral_link_visits
  WHERE referral_code_id = v_rc.id
    AND session_id = v_session
    AND created_at > now() - interval '24 hours'
  LIMIT 1;

  IF v_recent_id IS NOT NULL THEN
    RETURN jsonb_build_object('recorded', false, 'deduplicated', true, 'code', v_rc.code);
  END IF;

  INSERT INTO public.referral_link_visits (
    referral_code_id, referral_code, session_id, landing_path, device_signal_hash
  ) VALUES (
    v_rc.id,
    v_rc.code,
    left(v_session, 128),
    left(coalesce(p_landing_path, '/auth'), 255),
    CASE WHEN p_device_signal IS NOT NULL AND btrim(p_device_signal) <> ''
         THEN md5(btrim(p_device_signal))
         ELSE NULL END
  );

  UPDATE public.referral_codes
  SET visit_count = visit_count + 1, updated_at = now()
  WHERE id = v_rc.id;

  RETURN jsonb_build_object('recorded', true, 'code', v_rc.code);
END;
$$;

REVOKE ALL ON FUNCTION public.record_referral_link_visit(text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_referral_link_visit(text, text, text, text) TO anon, authenticated, service_role;

-- 4.5 Settle a Single Referral Reward into Unified Wallet (Internal / Admin / Service Role)
CREATE OR REPLACE FUNCTION public.settle_referral_reward(p_reward_id uuid)
RETURNS public.referral_rewards
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_reward public.referral_rewards;
  v_tx public.coin_transactions;
  v_tx_type text;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND NOT coalesce(public.is_admin(), false)
     AND current_setting('app.trusted_referral_engine', true) IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'FORBIDDEN: Reward settlement requires trusted referral engine or admin authority';
  END IF;

  SELECT * INTO v_reward
  FROM public.referral_rewards
  WHERE id = p_reward_id
  FOR UPDATE;

  IF v_reward.id IS NULL THEN
    RAISE EXCEPTION 'REWARD_NOT_FOUND';
  END IF;

  IF v_reward.status = 'credited' THEN
    RETURN v_reward;
  END IF;

  IF v_reward.status NOT IN ('pending', 'under_review', 'failed') THEN
    RAISE EXCEPTION 'REWARD_NOT_SETTLEABLE: Current status is %', v_reward.status;
  END IF;

  v_tx_type := CASE WHEN v_reward.recipient_role = 'referrer' THEN 'referral_reward' ELSE 'onboarding_reward' END;

  BEGIN
    PERFORM set_config('app.trusted_payment_service', 'true', true);

    v_tx := public.credit_coins(
      v_reward.recipient_user_id,
      v_reward.coin_amount,
      v_tx_type,
      v_reward.idempotency_key,
      'Referral Reward (' || v_reward.milestone_key || ')',
      jsonb_build_object(
        'reward_id', v_reward.id,
        'milestone_id', v_reward.milestone_id,
        'milestone_key', v_reward.milestone_key,
        'recipient_role', v_reward.recipient_role,
        'referred_user_id', v_reward.referred_user_id,
        'rule_key', v_reward.rule_key_snapshot,
        'rule_version', v_reward.rule_version_snapshot
      ),
      'system_promotions'
    );

    UPDATE public.referral_rewards
    SET status = 'credited',
        wallet_transaction_id = v_tx.id,
        settled_at = now(),
        last_error = NULL,
        updated_at = now()
    WHERE id = v_reward.id
    RETURNING * INTO v_reward;

    UPDATE public.referral_milestones
    SET status = 'rewarded', updated_at = now()
    WHERE id = v_reward.milestone_id;

    -- Non-blocking Notification & Outbox Event
    BEGIN
      INSERT INTO public.notifications (user_id, type, title, body, entity_type, entity_id)
      VALUES (
        v_reward.recipient_user_id,
        'referral_reward_credited',
        'Referral Reward Credited!',
        'You received ' || v_reward.coin_amount::text || ' Zitro Coins for completing the ' || replace(v_reward.milestone_key, '_', ' ') || ' milestone.',
        'referral_reward',
        v_reward.id
      );

      INSERT INTO public.coin_event_outbox (event_type, user_id, transaction_id, payload)
      VALUES (
        'referral_reward_credited',
        v_reward.recipient_user_id,
        v_tx.id,
        jsonb_build_object(
          'reward_id', v_reward.id,
          'milestone_key', v_reward.milestone_key,
          'recipient_role', v_reward.recipient_role,
          'coin_amount', v_reward.coin_amount
        )
      );
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;

  EXCEPTION WHEN OTHERS THEN
    UPDATE public.referral_rewards
    SET status = 'failed',
        last_error = SQLERRM,
        updated_at = now()
    WHERE id = v_reward.id
    RETURNING * INTO v_reward;
  END;

  RETURN v_reward;
END;
$$;

REVOKE ALL ON FUNCTION public.settle_referral_reward(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.settle_referral_reward(uuid) TO service_role;

-- 4.6 Evaluate & Issue Rewards for a Completed Milestone
CREATE OR REPLACE FUNCTION public.process_milestone_rewards(p_milestone_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_milestone public.referral_milestones;
  v_attr public.referral_attributions;
  v_rule public.referral_reward_rules;
  v_recipient_id uuid;
  v_idemp_key text;
  v_reward public.referral_rewards;
  v_needs_hold boolean;
  v_sub_amount numeric := 0;
  v_issued_count int := 0;
  v_review_count int := 0;
  v_skipped_count int := 0;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND NOT coalesce(public.is_admin(), false)
     AND current_setting('app.trusted_referral_engine', true) IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'FORBIDDEN: Milestone reward processing requires trusted referral engine authority';
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  SELECT * INTO v_milestone
  FROM public.referral_milestones
  WHERE id = p_milestone_id
  FOR UPDATE;

  IF v_milestone.id IS NULL THEN
    RAISE EXCEPTION 'MILESTONE_NOT_FOUND';
  END IF;

  IF v_milestone.status NOT IN ('completed', 'reward_pending', 'under_review', 'rewarded') THEN
    RETURN jsonb_build_object('processed', false, 'reason', 'MILESTONE_NOT_COMPLETED');
  END IF;

  SELECT * INTO v_attr
  FROM public.referral_attributions
  WHERE referred_user_id = v_milestone.referred_user_id;

  -- Without a valid accepted referral attribution, no referral rewards apply
  IF v_attr.id IS NULL OR v_attr.attribution_state NOT IN ('accepted', 'verified') THEN
    RETURN jsonb_build_object('processed', false, 'reason', 'NO_ACTIVE_ATTRIBUTION');
  END IF;

  -- If attribution is confirmed fraud, reject milestone rewards
  IF v_attr.risk_classification = 'confirmed_fraud' THEN
    UPDATE public.referral_milestones
    SET status = 'rejected', updated_at = now()
    WHERE id = v_milestone.id;
    RETURN jsonb_build_object('processed', false, 'reason', 'ATTRIBUTION_CONFIRMED_FRAUD');
  END IF;

  -- Extract subscription amount from evidence if milestone is subscription_confirmed
  IF v_milestone.milestone_key = 'subscription_confirmed' THEN
    v_sub_amount := coalesce((v_milestone.evidence->>'amount_monthly')::numeric, 0);
  END IF;

  FOR v_rule IN
    SELECT * FROM public.referral_reward_rules
    WHERE milestone_key = v_milestone.milestone_key
    ORDER BY recipient_role
  LOOP
    -- Crucial policy: Disabled rules or 0-coin rules never create paid rewards or credit coins
    IF NOT v_rule.is_enabled OR v_rule.reward_coins <= 0 THEN
      v_skipped_count := v_skipped_count + 1;
      CONTINUE;
    END IF;

    IF v_rule.effective_from > now() OR (v_rule.effective_to IS NOT NULL AND v_rule.effective_to < now()) THEN
      v_skipped_count := v_skipped_count + 1;
      CONTINUE;
    END IF;

    IF v_milestone.milestone_key = 'subscription_confirmed' AND v_rule.min_subscription_amount > 0 THEN
      IF v_sub_amount < v_rule.min_subscription_amount THEN
        v_skipped_count := v_skipped_count + 1;
        CONTINUE;
      END IF;
    END IF;

    v_recipient_id := CASE WHEN v_rule.recipient_role = 'referrer'
                           THEN v_attr.referrer_user_id
                           ELSE v_milestone.referred_user_id END;

    v_idemp_key := 'ref_reward:' || v_milestone.referred_user_id::text || ':' || v_milestone.milestone_key || ':' || v_rule.recipient_role;

    -- Idempotency check: has this exact reward already been created?
    SELECT * INTO v_reward
    FROM public.referral_rewards
    WHERE idempotency_key = v_idemp_key;

    IF v_reward.id IS NOT NULL THEN
      IF v_reward.status IN ('pending', 'failed') THEN
        v_reward := public.settle_referral_reward(v_reward.id);
        IF v_reward.status = 'credited' THEN
          v_issued_count := v_issued_count + 1;
        END IF;
      END IF;
      CONTINUE;
    END IF;

    v_needs_hold := v_rule.requires_manual_review
      OR (v_rule.auto_hold_on_risk AND v_attr.risk_classification IN ('needs_review', 'high_risk'));

    INSERT INTO public.referral_rewards (
      referred_user_id,
      recipient_user_id,
      recipient_role,
      attribution_id,
      milestone_id,
      milestone_key,
      rule_id,
      rule_key_snapshot,
      rule_version_snapshot,
      rule_snapshot,
      coin_amount,
      status,
      idempotency_key,
      metadata
    ) VALUES (
      v_milestone.referred_user_id,
      v_recipient_id,
      v_rule.recipient_role,
      v_attr.id,
      v_milestone.id,
      v_milestone.milestone_key,
      v_rule.id,
      v_rule.rule_key,
      v_rule.config_version,
      to_jsonb(v_rule),
      v_rule.reward_coins,
      CASE WHEN v_needs_hold THEN 'under_review' ELSE 'pending' END,
      v_idemp_key,
      jsonb_build_object(
        'risk_classification', v_attr.risk_classification,
        'risk_score', v_attr.risk_score
      )
    ) RETURNING * INTO v_reward;

    IF v_needs_hold THEN
      v_review_count := v_review_count + 1;
      UPDATE public.referral_milestones
      SET status = 'under_review', updated_at = now()
      WHERE id = v_milestone.id AND status <> 'rewarded';

      BEGIN
        INSERT INTO public.notifications (user_id, type, title, body, entity_type, entity_id)
        VALUES (
          v_recipient_id,
          'referral_reward_under_review',
          'Referral Reward Under Review',
          'Your referral reward for ' || replace(v_milestone.milestone_key, '_', ' ') || ' is pending standard verification.',
          'referral_reward',
          v_reward.id
        );
      EXCEPTION WHEN OTHERS THEN
        NULL;
      END;
    ELSE
      v_reward := public.settle_referral_reward(v_reward.id);
      IF v_reward.status = 'credited' THEN
        v_issued_count := v_issued_count + 1;
      END IF;
    END IF;
  END LOOP;

  RETURN jsonb_build_object(
    'processed', true,
    'milestone_id', v_milestone.id,
    'issued_count', v_issued_count,
    'review_count', v_review_count,
    'skipped_count', v_skipped_count
  );
END;
$$;

REVOKE ALL ON FUNCTION public.process_milestone_rewards(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_milestone_rewards(uuid) TO service_role;

-- 4.7 Record a Milestone Idempotently & Trigger Reward Evaluation
CREATE OR REPLACE FUNCTION public.record_referral_milestone(
  p_referred_user_id uuid,
  p_milestone_key text,
  p_qualifying_entity_id uuid DEFAULT NULL,
  p_evidence jsonb DEFAULT '{}'::jsonb,
  p_progress_count int DEFAULT 1,
  p_threshold_count int DEFAULT 1
)
RETURNS public.referral_milestones
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_existing public.referral_milestones;
  v_attr public.referral_attributions;
  v_seller_id uuid;
  v_milestone public.referral_milestones;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND NOT coalesce(public.is_admin(), false)
     AND current_setting('app.trusted_referral_engine', true) IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'FORBIDDEN: Direct milestone recording requires trusted server authority';
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  SELECT * INTO v_existing
  FROM public.referral_milestones
  WHERE referred_user_id = p_referred_user_id
    AND milestone_key = p_milestone_key
  FOR UPDATE;

  -- If already completed/rewarded/under_review/reversed, preserve idempotently
  IF v_existing.id IS NOT NULL AND v_existing.status IN ('completed', 'reward_pending', 'rewarded', 'under_review', 'reversed', 'rejected') THEN
    -- Still allow process_milestone_rewards in case a rule was enabled and reward wasn't issued yet
    IF v_existing.status = 'completed' THEN
      PERFORM public.process_milestone_rewards(v_existing.id);
      SELECT * INTO v_existing FROM public.referral_milestones WHERE id = v_existing.id;
    END IF;
    RETURN v_existing;
  END IF;

  SELECT * INTO v_attr
  FROM public.referral_attributions
  WHERE referred_user_id = p_referred_user_id;

  SELECT id INTO v_seller_id
  FROM public.sellers
  WHERE owner_id = p_referred_user_id
  LIMIT 1;

  IF v_existing.id IS NULL THEN
    INSERT INTO public.referral_milestones (
      referred_user_id,
      attribution_id,
      seller_id,
      milestone_key,
      status,
      progress_count,
      threshold_count,
      qualifying_entity_id,
      evidence,
      completed_at,
      evaluated_at
    ) VALUES (
      p_referred_user_id,
      v_attr.id,
      v_seller_id,
      p_milestone_key,
      'completed',
      greatest(p_progress_count, p_threshold_count),
      p_threshold_count,
      p_qualifying_entity_id,
      coalesce(p_evidence, '{}'::jsonb),
      now(),
      now()
    ) RETURNING * INTO v_milestone;
  ELSE
    UPDATE public.referral_milestones
    SET attribution_id = coalesce(attribution_id, v_attr.id),
        seller_id = coalesce(seller_id, v_seller_id),
        status = 'completed',
        progress_count = greatest(p_progress_count, p_threshold_count),
        threshold_count = p_threshold_count,
        qualifying_entity_id = coalesce(p_qualifying_entity_id, qualifying_entity_id),
        evidence = coalesce(p_evidence, evidence),
        completed_at = coalesce(completed_at, now()),
        evaluated_at = now(),
        updated_at = now()
    WHERE id = v_existing.id
    RETURNING * INTO v_milestone;
  END IF;

  -- Emit non-blocking milestone notifications
  BEGIN
    IF v_attr.id IS NOT NULL THEN
      INSERT INTO public.notifications (user_id, type, title, body, entity_type, entity_id)
      VALUES (
        v_attr.referrer_user_id,
        'referral_milestone_' || p_milestone_key,
        'Referral Milestone Reached',
        'A user you referred completed the ' || replace(p_milestone_key, '_', ' ') || ' milestone.',
        'referral_milestone',
        v_milestone.id
      );
    END IF;

    INSERT INTO public.coin_event_outbox (event_type, user_id, payload)
    VALUES (
      'referral_milestone_' || p_milestone_key,
      p_referred_user_id,
      jsonb_build_object(
        'milestone_id', v_milestone.id,
        'milestone_key', p_milestone_key,
        'attribution_id', v_attr.id,
        'referrer_user_id', v_attr.referrer_user_id
      )
    );
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  -- Evaluate and settle any enabled reward rules
  PERFORM public.process_milestone_rewards(v_milestone.id);
  SELECT * INTO v_milestone FROM public.referral_milestones WHERE id = v_milestone.id;

  RETURN v_milestone;
END;
$$;

REVOKE ALL ON FUNCTION public.record_referral_milestone(uuid, text, uuid, jsonb, int, int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_referral_milestone(uuid, text, uuid, jsonb, int, int) TO service_role;

-- 4.8 Authoritative Profile Completion Milestone Evaluator
CREATE OR REPLACE FUNCTION public.evaluate_profile_completion_milestone(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_profile public.profiles;
  v_seller public.sellers;
  v_store public.storefronts;
  v_attr public.referral_attributions;
  v_has_name boolean;
  v_has_bio boolean;
  v_has_niche boolean;
  v_has_location boolean;
  v_has_contact boolean;
  v_completed_count int := 0;
  v_milestone public.referral_milestones;
  v_dup_phone boolean := false;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN jsonb_build_object('eligible', false, 'reason', 'USER_ID_REQUIRED');
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role'
     AND NOT coalesce(public.is_admin(), false)
     AND current_setting('app.trusted_referral_engine', true) IS DISTINCT FROM 'true' THEN
    IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: Cannot evaluate profile milestone for another user';
    END IF;
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  SELECT * INTO v_profile FROM public.profiles WHERE id = p_user_id;
  IF v_profile.id IS NULL THEN
    RETURN jsonb_build_object('eligible', false, 'reason', 'PROFILE_NOT_FOUND');
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = p_user_id;
  IF v_seller.id IS NOT NULL THEN
    SELECT * INTO v_store FROM public.storefronts WHERE seller_id = v_seller.id;
  END IF;

  v_has_name := length(btrim(coalesce(v_store.display_name, v_profile.display_name, ''))) >= 2;
  v_has_bio := length(btrim(coalesce(v_store.bio, ''))) >= 10;
  v_has_niche := v_seller.niche_id IS NOT NULL;
  v_has_location := length(btrim(coalesce(v_store.city, ''))) > 0 OR length(btrim(coalesce(v_store.state, ''))) > 0;
  v_has_contact := length(btrim(coalesce(v_seller.whatsapp_e164, v_profile.phone, ''))) >= 8;

  v_completed_count := (CASE WHEN v_has_name THEN 1 ELSE 0 END)
                     + (CASE WHEN v_has_bio THEN 1 ELSE 0 END)
                     + (CASE WHEN v_has_niche THEN 1 ELSE 0 END)
                     + (CASE WHEN v_has_location THEN 1 ELSE 0 END)
                     + (CASE WHEN v_has_contact THEN 1 ELSE 0 END);

  -- Fraud signal check: duplicate WhatsApp number with referrer
  SELECT * INTO v_attr FROM public.referral_attributions WHERE referred_user_id = p_user_id;
  IF v_attr.id IS NOT NULL AND v_seller.whatsapp_e164 IS NOT NULL THEN
    IF EXISTS (
      SELECT 1 FROM public.sellers s2
      WHERE s2.owner_id = v_attr.referrer_user_id
        AND s2.whatsapp_e164 = v_seller.whatsapp_e164
    ) THEN
      v_dup_phone := true;
      UPDATE public.referral_attributions
      SET risk_score = greatest(risk_score, 65),
          risk_classification = CASE WHEN risk_classification = 'confirmed_fraud' THEN 'confirmed_fraud' ELSE 'high_risk' END,
          risk_reasons = CASE
            WHEN NOT (risk_reasons @> '["matching_seller_whatsapp"]'::jsonb)
            THEN risk_reasons || '["matching_seller_whatsapp"]'::jsonb
            ELSE risk_reasons END,
          updated_at = now()
      WHERE id = v_attr.id;
    END IF;
  END IF;

  IF v_has_name AND v_has_bio AND v_has_niche AND v_has_location AND v_has_contact THEN
    v_milestone := public.record_referral_milestone(
      p_user_id,
      'profile_completed',
      coalesce(v_seller.id, v_profile.id),
      jsonb_build_object(
        'seller_id', v_seller.id,
        'storefront_id', v_store.id,
        'completed_fields', 5
      ),
      5,
      5
    );
    RETURN jsonb_build_object(
      'eligible', true,
      'completed', true,
      'milestone_id', v_milestone.id,
      'status', v_milestone.status,
      'completed_count', 5,
      'threshold_count', 5
    );
  ELSE
    -- Record or update in_progress state if not yet completed
    INSERT INTO public.referral_milestones (
      referred_user_id, attribution_id, seller_id, milestone_key,
      status, progress_count, threshold_count, evaluated_at
    ) VALUES (
      p_user_id, v_attr.id, v_seller.id, 'profile_completed',
      CASE WHEN v_completed_count > 0 THEN 'in_progress' ELSE 'pending' END,
      v_completed_count, 5, now()
    )
    ON CONFLICT (referred_user_id, milestone_key) DO UPDATE
    SET attribution_id = coalesce(referral_milestones.attribution_id, EXCLUDED.attribution_id),
        seller_id = coalesce(referral_milestones.seller_id, EXCLUDED.seller_id),
        progress_count = CASE
          WHEN referral_milestones.status IN ('completed', 'reward_pending', 'rewarded', 'under_review', 'reversed')
          THEN referral_milestones.progress_count
          ELSE EXCLUDED.progress_count END,
        status = CASE
          WHEN referral_milestones.status IN ('completed', 'reward_pending', 'rewarded', 'under_review', 'reversed', 'rejected')
          THEN referral_milestones.status
          ELSE EXCLUDED.status END,
        evaluated_at = now(),
        updated_at = now();

    RETURN jsonb_build_object(
      'eligible', false,
      'completed', false,
      'completed_count', v_completed_count,
      'threshold_count', 5
    );
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.evaluate_profile_completion_milestone(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.evaluate_profile_completion_milestone(uuid) TO authenticated, service_role;

-- 4.9 Authoritative Six-Product Onboarding Milestone Evaluator
CREATE OR REPLACE FUNCTION public.evaluate_product_onboarding_milestone(p_seller_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_seller public.sellers;
  v_attr public.referral_attributions;
  v_threshold int := 6;
  v_entitlement int := 0;
  v_qualifying_count int := 0;
  v_distinct_titles int := 0;
  v_listing_ids uuid[];
  v_latest_listing_id uuid;
  v_existing public.referral_milestones;
  v_milestone public.referral_milestones;
BEGIN
  IF p_seller_id IS NULL THEN
    RETURN jsonb_build_object('eligible', false, 'reason', 'SELLER_ID_REQUIRED');
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id;
  IF v_seller.id IS NULL THEN
    RETURN jsonb_build_object('eligible', false, 'reason', 'SELLER_NOT_FOUND');
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role'
     AND NOT coalesce(public.is_admin(), false)
     AND current_setting('app.trusted_referral_engine', true) IS DISTINCT FROM 'true' THEN
    IF auth.uid() IS NULL OR auth.uid() <> v_seller.owner_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: Cannot evaluate product milestone for another seller';
    END IF;
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  -- Retrieve configured product threshold from referral_reward_rules (default 6)
  SELECT coalesce(max(product_threshold), 6) INTO v_threshold
  FROM public.referral_reward_rules
  WHERE milestone_key = 'onboarding_6_products';

  -- Check seller plan entitlement (free Starter Merchant plan provides 6)
  v_entitlement := public.seller_entitlement(p_seller_id, 'max_active_listings');

  -- Count strictly qualifying published products belonging to this seller
  SELECT
    count(DISTINCT l.id),
    count(DISTINCT lower(btrim(l.title))),
    array_agg(l.id ORDER BY l.created_at ASC),
    (array_agg(l.id ORDER BY l.updated_at DESC))[1]
  INTO v_qualifying_count, v_distinct_titles, v_listing_ids, v_latest_listing_id
  FROM public.listings l
  WHERE l.seller_id = p_seller_id
    AND l.status = 'published'
    AND coalesce(l.amount, l.price_ngn, 0) > 0
    AND length(btrim(coalesce(l.title, ''))) >= 2
    AND EXISTS (
      SELECT 1 FROM public.listing_media lm
      WHERE lm.listing_id = l.id AND lm.role = 'primary'
    );

  v_qualifying_count := coalesce(v_qualifying_count, 0);

  SELECT * INTO v_attr FROM public.referral_attributions WHERE referred_user_id = v_seller.owner_id;

  -- Check if already completed: never claw back or re-issue on later listing edits/removals
  SELECT * INTO v_existing
  FROM public.referral_milestones
  WHERE referred_user_id = v_seller.owner_id
    AND milestone_key = 'onboarding_6_products';

  IF v_existing.id IS NOT NULL AND v_existing.status IN ('completed', 'reward_pending', 'rewarded', 'under_review', 'reversed', 'rejected') THEN
    IF v_existing.status = 'completed' THEN
      PERFORM public.process_milestone_rewards(v_existing.id);
    END IF;
    RETURN jsonb_build_object(
      'eligible', true,
      'completed', true,
      'milestone_id', v_existing.id,
      'status', v_existing.status,
      'qualifying_count', v_qualifying_count,
      'threshold_count', v_threshold,
      'plan_entitlement', v_entitlement
    );
  END IF;

  -- Fraud signal check: if reaching threshold with duplicate/low-diversity product titles
  IF v_qualifying_count >= v_threshold AND v_distinct_titles < greatest(2, v_threshold / 2) AND v_attr.id IS NOT NULL THEN
    UPDATE public.referral_attributions
    SET risk_score = greatest(risk_score, 45),
        risk_classification = CASE
          WHEN risk_classification IN ('confirmed_fraud', 'high_risk') THEN risk_classification
          ELSE 'needs_review' END,
        risk_reasons = CASE
          WHEN NOT (risk_reasons @> '["repetitive_product_titles_pattern"]'::jsonb)
          THEN risk_reasons || '["repetitive_product_titles_pattern"]'::jsonb
          ELSE risk_reasons END,
        updated_at = now()
    WHERE id = v_attr.id;
  END IF;

  IF v_seller.status = 'active' AND v_qualifying_count >= v_threshold AND v_entitlement >= v_threshold THEN
    v_milestone := public.record_referral_milestone(
      v_seller.owner_id,
      'onboarding_6_products',
      v_latest_listing_id,
      jsonb_build_object(
        'seller_id', p_seller_id,
        'qualifying_count', v_qualifying_count,
        'threshold_count', v_threshold,
        'plan_entitlement', v_entitlement,
        'qualifying_listing_ids', coalesce(to_jsonb(v_listing_ids[1:v_threshold]), '[]'::jsonb)
      ),
      v_qualifying_count,
      v_threshold
    );

    RETURN jsonb_build_object(
      'eligible', true,
      'completed', true,
      'milestone_id', v_milestone.id,
      'status', v_milestone.status,
      'qualifying_count', v_qualifying_count,
      'threshold_count', v_threshold,
      'plan_entitlement', v_entitlement
    );
  ELSE
    INSERT INTO public.referral_milestones (
      referred_user_id, attribution_id, seller_id, milestone_key,
      status, progress_count, threshold_count, evaluated_at,
      evidence
    ) VALUES (
      v_seller.owner_id,
      v_attr.id,
      p_seller_id,
      'onboarding_6_products',
      CASE WHEN v_qualifying_count > 0 THEN 'in_progress' ELSE 'pending' END,
      v_qualifying_count,
      v_threshold,
      now(),
      jsonb_build_object('qualifying_count', v_qualifying_count, 'plan_entitlement', v_entitlement)
    )
    ON CONFLICT (referred_user_id, milestone_key) DO UPDATE
    SET attribution_id = coalesce(referral_milestones.attribution_id, EXCLUDED.attribution_id),
        seller_id = EXCLUDED.seller_id,
        progress_count = EXCLUDED.progress_count,
        threshold_count = EXCLUDED.threshold_count,
        status = EXCLUDED.status,
        evidence = EXCLUDED.evidence,
        evaluated_at = now(),
        updated_at = now();

    RETURN jsonb_build_object(
      'eligible', false,
      'completed', false,
      'qualifying_count', v_qualifying_count,
      'threshold_count', v_threshold,
      'plan_entitlement', v_entitlement
    );
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.evaluate_product_onboarding_milestone(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.evaluate_product_onboarding_milestone(uuid) TO authenticated, service_role;

-- 4.10 Authoritative Confirmed Paid Subscription Milestone Evaluator
CREATE OR REPLACE FUNCTION public.evaluate_subscription_confirmed_milestone(p_subscription_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_sub public.seller_subscriptions;
  v_seller public.sellers;
  v_plan public.plans;
  v_milestone public.referral_milestones;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND NOT coalesce(public.is_admin(), false)
     AND current_setting('app.trusted_referral_engine', true) IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'FORBIDDEN: Subscription milestone evaluation requires trusted server authority';
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  SELECT * INTO v_sub FROM public.seller_subscriptions WHERE id = p_subscription_id;
  IF v_sub.id IS NULL THEN
    RETURN jsonb_build_object('eligible', false, 'reason', 'SUBSCRIPTION_NOT_FOUND');
  END IF;

  -- Strictly require active status and valid time window
  IF v_sub.status <> 'active' OR v_sub.expires_at <= now() THEN
    RETURN jsonb_build_object('eligible', false, 'reason', 'SUBSCRIPTION_NOT_ACTIVE');
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = v_sub.seller_id;
  IF v_seller.id IS NULL OR v_seller.status <> 'active' THEN
    RETURN jsonb_build_object('eligible', false, 'reason', 'SELLER_NOT_ACTIVE');
  END IF;

  SELECT * INTO v_plan FROM public.plans WHERE id = v_sub.plan_id;
  IF v_plan.id IS NULL OR NOT v_plan.is_active THEN
    RETURN jsonb_build_object('eligible', false, 'reason', 'PLAN_NOT_ACTIVE');
  END IF;

  -- Strictly exclude free / default plans (amount_monthly must be > 0 and is_default = false)
  IF v_plan.is_default = true OR coalesce(v_plan.amount_monthly, 0) <= 0 THEN
    RETURN jsonb_build_object('eligible', false, 'reason', 'FREE_PLAN_EXCLUDED');
  END IF;

  v_milestone := public.record_referral_milestone(
    v_seller.owner_id,
    'subscription_confirmed',
    v_sub.id,
    jsonb_build_object(
      'subscription_id', v_sub.id,
      'seller_id', v_seller.id,
      'plan_id', v_plan.id,
      'plan_code', v_plan.code,
      'plan_name', v_plan.name,
      'amount_monthly', v_plan.amount_monthly,
      'currency_code', v_plan.currency_code,
      'starts_at', v_sub.starts_at,
      'expires_at', v_sub.expires_at
    ),
    1,
    1
  );

  RETURN jsonb_build_object(
    'eligible', true,
    'completed', true,
    'milestone_id', v_milestone.id,
    'status', v_milestone.status,
    'plan_code', v_plan.code
  );
END;
$$;

REVOKE ALL ON FUNCTION public.evaluate_subscription_confirmed_milestone(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.evaluate_subscription_confirmed_milestone(uuid) TO service_role;

-- 4.11 Commit Referral Attribution (Link or Manual Code)
CREATE OR REPLACE FUNCTION public.commit_referral_attribution(
  p_referred_user_id uuid,
  p_code text,
  p_method text DEFAULT 'link',
  p_device_signal text DEFAULT NULL,
  p_network_signal text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_target_user_id uuid;
  v_clean_code text := upper(btrim(coalesce(p_code, '')));
  v_method text := CASE WHEN p_method IN ('link', 'manual_code') THEN p_method ELSE 'link' END;
  v_rc public.referral_codes;
  v_existing public.referral_attributions;
  v_profile public.profiles;
  v_attr public.referral_attributions;
  v_dev_hash text := CASE WHEN p_device_signal IS NOT NULL AND btrim(p_device_signal) <> '' THEN md5(btrim(p_device_signal)) ELSE NULL END;
  v_net_hash text := CASE WHEN p_network_signal IS NOT NULL AND btrim(p_network_signal) <> '' THEN md5(btrim(p_network_signal)) ELSE NULL END;
  v_risk_score int := 0;
  v_risk_reasons jsonb := '[]'::jsonb;
  v_risk_class text := 'normal';
  v_recent_burst int := 0;
  v_device_matches int := 0;
BEGIN
  IF current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous callers cannot commit referral attribution';
  END IF;

  v_target_user_id := coalesce(p_referred_user_id, auth.uid());
  IF v_target_user_id IS NULL THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Referred user ID required';
  END IF;

  -- Strictly prevent ordinary users from modifying or creating attribution for another user
  IF coalesce(auth.role(), '') <> 'service_role'
     AND NOT coalesce(public.is_admin(), false)
     AND current_setting('app.trusted_referral_engine', true) IS DISTINCT FROM 'true' THEN
    IF auth.uid() IS NULL OR auth.uid() <> v_target_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You cannot set or modify referral attribution for another user';
    END IF;
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  IF v_clean_code = '' THEN
    RAISE EXCEPTION 'INVALID_REFERRAL_CODE: Referral code cannot be empty';
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_target_user_id FOR UPDATE;
  IF v_profile.id IS NULL THEN
    RAISE EXCEPTION 'PROFILE_NOT_FOUND: Referred user profile does not exist';
  END IF;

  -- Check if this user already has a committed referral attribution
  SELECT * INTO v_existing
  FROM public.referral_attributions
  WHERE referred_user_id = v_target_user_id
  FOR UPDATE;

  -- Lookup referral code
  SELECT * INTO v_rc
  FROM public.referral_codes
  WHERE lower(code) = lower(v_clean_code);

  IF v_rc.id IS NULL THEN
    RAISE EXCEPTION 'INVALID_REFERRAL_CODE: Referral code does not exist';
  END IF;

  IF v_existing.id IS NOT NULL THEN
    IF v_existing.referral_code_id = v_rc.id THEN
      RETURN jsonb_build_object(
        'success', true,
        'idempotent', true,
        'attribution_id', v_existing.id,
        'referred_user_id', v_existing.referred_user_id,
        'referrer_user_id', v_existing.referrer_user_id,
        'code', v_existing.referral_code_used,
        'method', v_existing.attribution_method
      );
    ELSE
      RAISE EXCEPTION 'ATTRIBUTION_LOCKED: This account already has a permanent referrer and cannot be overwritten';
    END IF;
  END IF;

  IF v_rc.status <> 'active' OR NOT v_rc.is_active THEN
    RAISE EXCEPTION 'REFERRAL_CODE_INACTIVE: This referral code is suspended or inactive';
  END IF;

  -- Rule 2: Self-referral check
  IF v_rc.user_id = v_target_user_id THEN
    RAISE EXCEPTION 'SELF_REFERRAL_FORBIDDEN: You cannot refer your own account';
  END IF;

  -- Circular referral check (A referred B, so B cannot refer A)
  IF EXISTS (
    SELECT 1 FROM public.referral_attributions
    WHERE referred_user_id = v_rc.user_id
      AND referrer_user_id = v_target_user_id
  ) THEN
    RAISE EXCEPTION 'CIRCULAR_REFERRAL_FORBIDDEN: Circular referral relationships are not permitted';
  END IF;

  -- Rule 4: Existing established account check
  -- Prevent pre-existing accounts (older than 48h or already having a seller showroom / subscription)
  -- from claiming a referrer simply by opening a referral link later.
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    IF v_profile.created_at < now() - interval '48 hours'
       OR EXISTS (SELECT 1 FROM public.sellers WHERE owner_id = v_target_user_id) THEN
      RAISE EXCEPTION 'EXISTING_ACCOUNT_NOT_ELIGIBLE: Referral attribution is only available for newly registered accounts';
    END IF;
  END IF;

  -- Fraud & Risk Scoring Evaluation (Section 11)
  IF v_dev_hash IS NOT NULL THEN
    SELECT count(*) INTO v_device_matches
    FROM public.referral_attributions
    WHERE device_signal_hash = v_dev_hash
      AND created_at > now() - interval '30 days';

    IF v_device_matches >= 1 THEN
      v_risk_score := v_risk_score + 45;
      v_risk_reasons := v_risk_reasons || '["repeated_device_signal"]'::jsonb;
    END IF;
  END IF;

  SELECT count(*) INTO v_recent_burst
  FROM public.referral_attributions
  WHERE referrer_user_id = v_rc.user_id
    AND created_at > now() - interval '1 hour';

  IF v_recent_burst >= 8 THEN
    v_risk_score := v_risk_score + 40;
    v_risk_reasons := v_risk_reasons || '["registration_velocity_burst"]'::jsonb;
  END IF;

  IF v_net_hash IS NOT NULL THEN
    IF (
      SELECT count(*) FROM public.referral_attributions
      WHERE network_signal_hash = v_net_hash AND created_at > now() - interval '1 hour'
    ) >= 3 THEN
      v_risk_score := v_risk_score + 35;
      v_risk_reasons := v_risk_reasons || '["repeated_network_burst"]'::jsonb;
    END IF;
  END IF;

  IF v_profile.phone IS NOT NULL AND btrim(v_profile.phone) <> '' THEN
    IF EXISTS (
      SELECT 1 FROM public.profiles p2
      WHERE p2.id = v_rc.user_id AND p2.phone = v_profile.phone
    ) THEN
      v_risk_score := v_risk_score + 60;
      v_risk_reasons := v_risk_reasons || '["matching_phone_identity"]'::jsonb;
    END IF;
  END IF;

  v_risk_class := CASE
    WHEN v_risk_score >= 90 THEN 'confirmed_fraud'
    WHEN v_risk_score >= 60 THEN 'high_risk'
    WHEN v_risk_score >= 30 THEN 'needs_review'
    WHEN v_risk_score > 0 THEN 'low_risk'
    ELSE 'normal'
  END;

  INSERT INTO public.referral_attributions (
    referred_user_id,
    referrer_user_id,
    referral_code_id,
    referral_code_used,
    attribution_method,
    attribution_state,
    verification_status,
    risk_classification,
    risk_score,
    risk_reasons,
    device_signal_hash,
    network_signal_hash,
    attributed_at,
    registered_at,
    locked_at
  ) VALUES (
    v_target_user_id,
    v_rc.user_id,
    v_rc.id,
    v_rc.code,
    v_method,
    'accepted',
    'verified',
    v_risk_class,
    v_risk_score,
    v_risk_reasons,
    v_dev_hash,
    v_net_hash,
    now(),
    v_profile.created_at,
    now()
  ) RETURNING * INTO v_attr;

  -- Record Milestone 1: registered
  PERFORM public.record_referral_milestone(
    v_target_user_id,
    'registered',
    v_target_user_id,
    jsonb_build_object(
      'attribution_id', v_attr.id,
      'referral_code', v_rc.code,
      'method', v_method,
      'registered_at', v_profile.created_at
    ),
    1,
    1
  );

  -- Initialize pending milestones for the onboarding journey so progress tracking is immediate
  INSERT INTO public.referral_milestones (
    referred_user_id, attribution_id, milestone_key, status, progress_count, threshold_count
  ) VALUES
    (v_target_user_id, v_attr.id, 'profile_completed', 'pending', 0, 5),
    (v_target_user_id, v_attr.id, 'onboarding_6_products', 'pending', 0, 6),
    (v_target_user_id, v_attr.id, 'subscription_confirmed', 'pending', 0, 1)
  ON CONFLICT (referred_user_id, milestone_key) DO UPDATE
  SET attribution_id = coalesce(referral_milestones.attribution_id, EXCLUDED.attribution_id);

  -- Evaluate profile completion in case fields are already populated
  PERFORM public.evaluate_profile_completion_milestone(v_target_user_id);

  RETURN jsonb_build_object(
    'success', true,
    'idempotent', false,
    'attribution_id', v_attr.id,
    'referred_user_id', v_attr.referred_user_id,
    'referrer_user_id', v_attr.referrer_user_id,
    'code', v_attr.referral_code_used,
    'method', v_attr.attribution_method,
    'risk_classification', v_attr.risk_classification
  );
END;
$$;

REVOKE ALL ON FUNCTION public.commit_referral_attribution(uuid, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.commit_referral_attribution(uuid, text, text, text, text) TO authenticated, service_role;

-- ============================================================================
-- 5. ADMINISTRATIVE GOVERNANCE & REVERSAL FUNCTIONS
-- ============================================================================

-- 5.1 Authorized Administrative Reward Reversal (Section 8.6)
CREATE OR REPLACE FUNCTION public.admin_reverse_referral_reward(
  p_reward_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_reward public.referral_rewards;
  v_wallet public.wallets;
  v_spendable bigint;
  v_rev_tx public.coin_transactions;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Administrator authorization required to reverse referral rewards';
  END IF;

  IF length(btrim(coalesce(p_reason, ''))) < 5 THEN
    RAISE EXCEPTION 'REASON_REQUIRED: Please provide a clear reversal reason (at least 5 characters)';
  END IF;

  SELECT * INTO v_reward
  FROM public.referral_rewards
  WHERE id = p_reward_id
  FOR UPDATE;

  IF v_reward.id IS NULL THEN
    RAISE EXCEPTION 'REWARD_NOT_FOUND';
  END IF;

  IF v_reward.status = 'reversed' THEN
    RAISE EXCEPTION 'REWARD_ALREADY_REVERSED: This reward has already been reversed';
  END IF;

  IF v_reward.status <> 'credited' THEN
    RAISE EXCEPTION 'REWARD_NOT_CREDITED: Only credited rewards can be reversed (current status: %)', v_reward.status;
  END IF;

  SELECT * INTO v_wallet
  FROM public.wallets
  WHERE user_id = v_reward.recipient_user_id
  FOR UPDATE;

  IF v_wallet.id IS NULL THEN
    RAISE EXCEPTION 'WALLET_NOT_FOUND';
  END IF;

  v_spendable := v_wallet.balance - v_wallet.reserved_balance;
  IF v_spendable < v_reward.coin_amount THEN
    RAISE EXCEPTION 'INSUFFICIENT_SPENDABLE_BALANCE_FOR_REVERSAL: Recipient spendable balance is % coins, required % coins', v_spendable, v_reward.coin_amount;
  END IF;

  -- Create compensating reversal transaction (never delete original transaction or ledger rows)
  INSERT INTO public.coin_transactions (
    transaction_type,
    user_id,
    amount,
    status,
    idempotency_key,
    reference,
    reversal_of_transaction_id,
    metadata
  ) VALUES (
    'reversal',
    v_reward.recipient_user_id,
    v_reward.coin_amount,
    'completed',
    'rev_' || v_reward.idempotency_key,
    'Referral Reward Reversal: ' || left(btrim(p_reason), 80),
    v_reward.wallet_transaction_id,
    jsonb_build_object(
      'reward_id', v_reward.id,
      'original_transaction_id', v_reward.wallet_transaction_id,
      'milestone_key', v_reward.milestone_key,
      'reversed_by', v_admin_id,
      'reason', btrim(p_reason)
    )
  ) RETURNING * INTO v_rev_tx;

  -- Mark original transaction status as reversed (allowed by prevent_coin_transaction_mutation trigger)
  IF v_reward.wallet_transaction_id IS NOT NULL THEN
    UPDATE public.coin_transactions
    SET status = 'reversed'
    WHERE id = v_reward.wallet_transaction_id;
  END IF;

  -- Post balanced double-entry reversal ledger entries
  INSERT INTO public.coin_ledger_entries (
    transaction_id, account_type, wallet_id, user_id, entry_type, amount
  ) VALUES
    (v_rev_tx.id, 'user_wallet', v_wallet.id, v_reward.recipient_user_id, 'debit', v_reward.coin_amount),
    (v_rev_tx.id, 'system_promotions', NULL, NULL, 'credit', v_reward.coin_amount);

  -- Decrement wallet balance
  UPDATE public.wallets
  SET balance = balance - v_reward.coin_amount,
      updated_at = now()
  WHERE id = v_wallet.id;

  -- Update reward & milestone status
  UPDATE public.referral_rewards
  SET status = 'reversed',
      reversal_transaction_id = v_rev_tx.id,
      reversal_reason = btrim(p_reason),
      reversed_by = v_admin_id,
      reversed_at = now(),
      updated_at = now()
  WHERE id = v_reward.id;

  UPDATE public.referral_milestones
  SET status = 'reversed', updated_at = now()
  WHERE id = v_reward.milestone_id;

  -- Write permanent audit logs
  INSERT INTO public.referral_audit_logs (
    actor_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_admin_id,
    'reverse_referral_reward',
    'referral_reward',
    v_reward.id::text,
    jsonb_build_object('status', 'credited', 'coin_amount', v_reward.coin_amount, 'wallet_tx_id', v_reward.wallet_transaction_id),
    jsonb_build_object('status', 'reversed', 'reversal_tx_id', v_rev_tx.id),
    btrim(p_reason)
  );

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_admin_id, v_reward.recipient_user_id),
    'reverse_referral_reward',
    'referral_reward',
    v_reward.id::text,
    jsonb_build_object('status', 'credited', 'coin_amount', v_reward.coin_amount),
    jsonb_build_object('status', 'reversed', 'reversal_tx_id', v_rev_tx.id),
    btrim(p_reason)
  );

  -- Notify user (non-blocking)
  BEGIN
    INSERT INTO public.notifications (user_id, type, title, body, entity_type, entity_id)
    VALUES (
      v_reward.recipient_user_id,
      'referral_reward_reversed',
      'Referral Reward Reversed',
      'A referral reward of ' || v_reward.coin_amount::text || ' Zitro Coins was reversed. Reason: ' || btrim(p_reason),
      'referral_reward',
      v_reward.id
    );
  EXCEPTION WHEN OTHERS THEN
    NULL;
  END;

  RETURN jsonb_build_object(
    'success', true,
    'reward_id', v_reward.id,
    'reversal_transaction_id', v_rev_tx.id,
    'coins_reversed', v_reward.coin_amount,
    'new_wallet_balance', (v_wallet.balance - v_reward.coin_amount)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_reverse_referral_reward(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reverse_referral_reward(uuid, text) TO authenticated, service_role;

-- 5.2 Admin Review Held / Pending Reward (Approve or Reject)
CREATE OR REPLACE FUNCTION public.admin_review_referral_reward(
  p_reward_id uuid,
  p_decision text,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_reward public.referral_rewards;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Administrator authorization required';
  END IF;

  IF p_decision NOT IN ('approve', 'reject') THEN
    RAISE EXCEPTION 'INVALID_DECISION: Decision must be approve or reject';
  END IF;

  IF length(btrim(coalesce(p_reason, ''))) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED: Please provide a review note';
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  SELECT * INTO v_reward FROM public.referral_rewards WHERE id = p_reward_id FOR UPDATE;
  IF v_reward.id IS NULL THEN
    RAISE EXCEPTION 'REWARD_NOT_FOUND';
  END IF;

  IF v_reward.status NOT IN ('under_review', 'pending', 'failed') THEN
    RAISE EXCEPTION 'REWARD_NOT_REVIEWABLE: Status is %', v_reward.status;
  END IF;

  IF p_decision = 'approve' THEN
    UPDATE public.referral_rewards
    SET reviewed_by = v_admin_id,
        reviewed_at = now(),
        review_note = btrim(p_reason),
        updated_at = now()
    WHERE id = p_reward_id;

    v_reward := public.settle_referral_reward(p_reward_id);
  ELSE
    UPDATE public.referral_rewards
    SET status = 'rejected',
        reviewed_by = v_admin_id,
        reviewed_at = now(),
        review_note = btrim(p_reason),
        updated_at = now()
    WHERE id = p_reward_id
    RETURNING * INTO v_reward;

    UPDATE public.referral_milestones
    SET status = 'rejected', updated_at = now()
    WHERE id = v_reward.milestone_id;
  END IF;

  INSERT INTO public.referral_audit_logs (
    actor_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_admin_id,
    'review_referral_reward_' || p_decision,
    'referral_reward',
    v_reward.id::text,
    jsonb_build_object('previous_status', 'under_review'),
    jsonb_build_object('new_status', v_reward.status, 'wallet_tx_id', v_reward.wallet_transaction_id),
    btrim(p_reason)
  );

  RETURN jsonb_build_object(
    'success', true,
    'reward_id', v_reward.id,
    'status', v_reward.status,
    'wallet_transaction_id', v_reward.wallet_transaction_id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_review_referral_reward(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_referral_reward(uuid, text, text) TO authenticated, service_role;

-- 5.3 Admin Update Referral Reward Rule (Increment Version & Preserve Historical Snapshots)
CREATE OR REPLACE FUNCTION public.admin_update_referral_reward_rule(
  p_rule_id uuid,
  p_reward_coins bigint,
  p_is_enabled boolean,
  p_product_threshold int DEFAULT 6,
  p_min_subscription_amount numeric DEFAULT 0,
  p_requires_manual_review boolean DEFAULT false,
  p_auto_hold_on_risk boolean DEFAULT true,
  p_admin_notes text DEFAULT NULL,
  p_reason text DEFAULT 'Updated referral reward rule in Command Center'
)
RETURNS public.referral_reward_rules
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_old public.referral_reward_rules;
  v_new public.referral_reward_rules;
  v_free_limit int := 6;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Administrator authorization required to configure referral reward rules';
  END IF;

  IF p_reward_coins < 0 THEN
    RAISE EXCEPTION 'INVALID_REWARD_AMOUNT: Reward coins cannot be negative';
  END IF;

  IF length(btrim(coalesce(p_reason, ''))) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED: Please provide a reason for updating the rule';
  END IF;

  SELECT * INTO v_old FROM public.referral_reward_rules WHERE id = p_rule_id FOR UPDATE;
  IF v_old.id IS NULL THEN
    RAISE EXCEPTION 'RULE_NOT_FOUND';
  END IF;

  -- Check free plan max_active_listings entitlement so threshold does not silently exceed free allowance
  SELECT coalesce(pe.int_value, 6) INTO v_free_limit
  FROM public.plans p
  JOIN public.plan_entitlements pe ON pe.plan_id = p.id AND pe.key = 'max_active_listings'
  WHERE p.code = 'free' AND p.is_default = true
  LIMIT 1;

  IF v_old.milestone_key = 'onboarding_6_products' AND (p_product_threshold < 1 OR p_product_threshold > v_free_limit) THEN
    RAISE EXCEPTION 'THRESHOLD_EXCEEDS_FREE_ENTITLEMENT: Product onboarding threshold (%) cannot exceed the free Starter Merchant plan allowance (%)', p_product_threshold, v_free_limit;
  END IF;

  UPDATE public.referral_reward_rules
  SET reward_coins = p_reward_coins,
      is_enabled = p_is_enabled,
      product_threshold = CASE WHEN v_old.milestone_key = 'onboarding_6_products' THEN coalesce(p_product_threshold, 6) ELSE product_threshold END,
      min_subscription_amount = coalesce(p_min_subscription_amount, 0),
      requires_manual_review = coalesce(p_requires_manual_review, false),
      auto_hold_on_risk = coalesce(p_auto_hold_on_risk, true),
      admin_notes = coalesce(p_admin_notes, admin_notes),
      config_version = config_version + 1,
      updated_by = v_admin_id,
      updated_at = now()
  WHERE id = p_rule_id
  RETURNING * INTO v_new;

  -- Synchronize product_threshold across both onboarding_6_products rules so referrer & referred threshold match
  IF v_old.milestone_key = 'onboarding_6_products' AND p_product_threshold IS NOT NULL THEN
    UPDATE public.referral_reward_rules
    SET product_threshold = p_product_threshold, updated_at = now()
    WHERE milestone_key = 'onboarding_6_products' AND id <> p_rule_id;
  END IF;

  INSERT INTO public.referral_audit_logs (
    actor_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_admin_id,
    'update_referral_reward_rule',
    'referral_reward_rule',
    v_new.rule_key,
    to_jsonb(v_old),
    to_jsonb(v_new),
    btrim(p_reason)
  );

  RETURN v_new;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_referral_reward_rule(uuid, bigint, boolean, int, numeric, boolean, boolean, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_referral_reward_rule(uuid, bigint, boolean, int, numeric, boolean, boolean, text, text) TO authenticated, service_role;

-- 5.4 Admin Update Attribution Risk & Referral Code Status
CREATE OR REPLACE FUNCTION public.admin_update_referral_risk_status(
  p_attribution_id uuid,
  p_risk_classification text,
  p_reason text,
  p_suspend_referrer_code boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_attr public.referral_attributions;
  v_old_risk text;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Administrator authorization required';
  END IF;

  IF p_risk_classification NOT IN ('normal', 'low_risk', 'needs_review', 'high_risk', 'confirmed_fraud') THEN
    RAISE EXCEPTION 'INVALID_RISK_CLASSIFICATION';
  END IF;

  IF length(btrim(coalesce(p_reason, ''))) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_attr FROM public.referral_attributions WHERE id = p_attribution_id FOR UPDATE;
  IF v_attr.id IS NULL THEN
    RAISE EXCEPTION 'ATTRIBUTION_NOT_FOUND';
  END IF;

  v_old_risk := v_attr.risk_classification;

  UPDATE public.referral_attributions
  SET risk_classification = p_risk_classification,
      reviewed_by = v_admin_id,
      reviewed_at = now(),
      review_note = btrim(p_reason),
      updated_at = now()
  WHERE id = p_attribution_id
  RETURNING * INTO v_attr;

  IF p_suspend_referrer_code THEN
    UPDATE public.referral_codes
    SET status = 'suspended',
        is_active = false,
        suspension_reason = btrim(p_reason),
        suspended_by = v_admin_id,
        suspended_at = now(),
        updated_at = now()
    WHERE id = v_attr.referral_code_id;
  END IF;

  -- If marked confirmed_fraud, place any pending/under_review rewards into rejected
  IF p_risk_classification = 'confirmed_fraud' THEN
    UPDATE public.referral_rewards
    SET status = 'rejected',
        reviewed_by = v_admin_id,
        reviewed_at = now(),
        review_note = 'Confirmed fraud: ' || btrim(p_reason),
        updated_at = now()
    WHERE attribution_id = v_attr.id AND status IN ('pending', 'under_review');
  END IF;

  INSERT INTO public.referral_audit_logs (
    actor_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_admin_id,
    'update_referral_risk_status',
    'referral_attribution',
    v_attr.id::text,
    jsonb_build_object('risk_classification', v_old_risk),
    jsonb_build_object('risk_classification', p_risk_classification, 'suspended_code', p_suspend_referrer_code),
    btrim(p_reason)
  );

  RETURN jsonb_build_object(
    'success', true,
    'attribution_id', v_attr.id,
    'risk_classification', v_attr.risk_classification,
    'code_suspended', p_suspend_referrer_code
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_referral_risk_status(uuid, text, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_referral_risk_status(uuid, text, text, boolean) TO authenticated, service_role;

-- 5.5 Admin Toggle Referral Code Active / Suspended Status
CREATE OR REPLACE FUNCTION public.admin_set_referral_code_status(
  p_code_id uuid,
  p_status text,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_rc public.referral_codes;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Administrator authorization required';
  END IF;

  IF p_status NOT IN ('active', 'suspended') THEN
    RAISE EXCEPTION 'INVALID_STATUS: Must be active or suspended';
  END IF;

  UPDATE public.referral_codes
  SET status = p_status,
      is_active = (p_status = 'active'),
      suspension_reason = CASE WHEN p_status = 'suspended' THEN btrim(p_reason) ELSE NULL END,
      suspended_by = CASE WHEN p_status = 'suspended' THEN v_admin_id ELSE NULL END,
      suspended_at = CASE WHEN p_status = 'suspended' THEN now() ELSE NULL END,
      updated_at = now()
  WHERE id = p_code_id
  RETURNING * INTO v_rc;

  IF v_rc.id IS NULL THEN
    RAISE EXCEPTION 'REFERRAL_CODE_NOT_FOUND';
  END IF;

  INSERT INTO public.referral_audit_logs (
    actor_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_admin_id,
    'set_referral_code_' || p_status,
    'referral_code',
    v_rc.code,
    NULL,
    jsonb_build_object('status', v_rc.status, 'is_active', v_rc.is_active),
    coalesce(btrim(p_reason), 'Updated referral code status')
  );

  RETURN jsonb_build_object('success', true, 'code', v_rc.code, 'status', v_rc.status);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_referral_code_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_referral_code_status(uuid, text, text) TO authenticated, service_role;

-- 5.6 Retryable Reward Processor for Stuck / Failed Rewards
CREATE OR REPLACE FUNCTION public.process_pending_referral_rewards(p_batch_size int DEFAULT 25)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  r RECORD;
  v_res public.referral_rewards;
  v_credited int := 0;
  v_failed int := 0;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin or service_role required';
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  FOR r IN
    SELECT id FROM public.referral_rewards
    WHERE status IN ('pending', 'failed')
    ORDER BY created_at ASC
    LIMIT greatest(1, coalesce(p_batch_size, 25))
    FOR UPDATE SKIP LOCKED
  LOOP
    v_res := public.settle_referral_reward(r.id);
    IF v_res.status = 'credited' THEN
      v_credited := v_credited + 1;
    ELSE
      v_failed := v_failed + 1;
    END IF;
  END LOOP;

  RETURN jsonb_build_object('credited_count', v_credited, 'failed_count', v_failed, 'processed_at', now());
END;
$$;

REVOKE ALL ON FUNCTION public.process_pending_referral_rewards(int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_pending_referral_rewards(int) TO authenticated, service_role;

-- ============================================================================
-- 6. DASHBOARD & REPORTING RPCS (USER DASHBOARD + ADMIN COMMAND CENTER)
-- ============================================================================

-- 6.1 User Referral & Onboarding Dashboard RPC (Privacy-Conscious)
CREATE OR REPLACE FUNCTION public.get_my_referral_dashboard()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_identity jsonb;
  v_seller public.sellers;
  v_my_attr public.referral_attributions;
  v_referrer_name text;
  v_total_registered int := 0;
  v_profile_completed int := 0;
  v_six_products int := 0;
  v_subscribed int := 0;
  v_total_earned bigint := 0;
  v_pending_coins bigint := 0;
  v_credited_count int := 0;
  v_referred_users jsonb := '[]'::jsonb;
  v_reward_history jsonb := '[]'::jsonb;
  v_my_milestones jsonb := '[]'::jsonb;
  v_enabled_rules jsonb := '[]'::jsonb;
  v_product_threshold int := 6;
  v_free_limit int := 6;
  v_my_pub_products int := 0;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Authentication required';
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  -- 1. Ensure user has a referral identity
  v_identity := public.get_or_create_referral_identity(v_user_id);

  -- 2. Refresh caller's own onboarding milestones
  PERFORM public.evaluate_profile_completion_milestone(v_user_id);
  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id;
  IF v_seller.id IS NOT NULL THEN
    PERFORM public.evaluate_product_onboarding_milestone(v_seller.id);
    SELECT count(DISTINCT l.id) INTO v_my_pub_products
    FROM public.listings l
    WHERE l.seller_id = v_seller.id
      AND l.status = 'published'
      AND coalesce(l.amount, l.price_ngn, 0) > 0
      AND EXISTS (SELECT 1 FROM public.listing_media lm WHERE lm.listing_id = l.id AND lm.role = 'primary');
  END IF;

  -- 3. Aggregate referrer performance stats
  SELECT count(*) INTO v_total_registered
  FROM public.referral_attributions
  WHERE referrer_user_id = v_user_id AND attribution_state IN ('accepted', 'verified');

  SELECT count(*) INTO v_profile_completed
  FROM public.referral_milestones rm
  JOIN public.referral_attributions ra ON ra.referred_user_id = rm.referred_user_id
  WHERE ra.referrer_user_id = v_user_id
    AND rm.milestone_key = 'profile_completed'
    AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review');

  SELECT count(*) INTO v_six_products
  FROM public.referral_milestones rm
  JOIN public.referral_attributions ra ON ra.referred_user_id = rm.referred_user_id
  WHERE ra.referrer_user_id = v_user_id
    AND rm.milestone_key = 'onboarding_6_products'
    AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review');

  SELECT count(*) INTO v_subscribed
  FROM public.referral_milestones rm
  JOIN public.referral_attributions ra ON ra.referred_user_id = rm.referred_user_id
  WHERE ra.referrer_user_id = v_user_id
    AND rm.milestone_key = 'subscription_confirmed'
    AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review');

  SELECT
    coalesce(sum(coin_amount) FILTER (WHERE status = 'credited'), 0),
    coalesce(sum(coin_amount) FILTER (WHERE status IN ('pending', 'under_review')), 0),
    count(*) FILTER (WHERE status = 'credited')
  INTO v_total_earned, v_pending_coins, v_credited_count
  FROM public.referral_rewards
  WHERE recipient_user_id = v_user_id;

  -- 4. Privacy-safe referred users progress list (no email, phone, or payment details)
  SELECT coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_referred_users
  FROM (
    SELECT
      ra.id AS attribution_id,
      coalesce(sf.display_name, p.display_name, 'Zitro Market User') AS display_name,
      s.mode AS seller_mode,
      ra.registered_at,
      ra.attribution_method,
      coalesce((
        SELECT rm.milestone_key
        FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
        ORDER BY CASE rm.milestone_key
          WHEN 'subscription_confirmed' THEN 4
          WHEN 'onboarding_6_products' THEN 3
          WHEN 'profile_completed' THEN 2
          WHEN 'registered' THEN 1
          ELSE 0 END DESC
        LIMIT 1
      ), 'registered') AS highest_milestone,
      coalesce((
        SELECT rm.progress_count FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id AND rm.milestone_key = 'onboarding_6_products'
        LIMIT 1
      ), 0) AS product_progress,
      coalesce((
        SELECT rm.threshold_count FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id AND rm.milestone_key = 'onboarding_6_products'
        LIMIT 1
      ), 6) AS product_threshold,
      EXISTS (
        SELECT 1 FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.milestone_key = 'profile_completed'
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
      ) AS profile_completed,
      EXISTS (
        SELECT 1 FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.milestone_key = 'onboarding_6_products'
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
      ) AS six_products_completed,
      EXISTS (
        SELECT 1 FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.milestone_key = 'subscription_confirmed'
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
      ) AS subscription_confirmed,
      coalesce((
        SELECT sum(rr.coin_amount)
        FROM public.referral_rewards rr
        WHERE rr.referred_user_id = ra.referred_user_id
          AND rr.recipient_user_id = v_user_id
          AND rr.status = 'credited'
      ), 0) AS coins_earned
    FROM public.referral_attributions ra
    JOIN public.profiles p ON p.id = ra.referred_user_id
    LEFT JOIN public.sellers s ON s.owner_id = ra.referred_user_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE ra.referrer_user_id = v_user_id
    ORDER BY ra.created_at DESC
    LIMIT 50
  ) t;

  -- 5. User's own reward history
  SELECT coalesce(jsonb_agg(row_to_json(r)), '[]'::jsonb)
  INTO v_reward_history
  FROM (
    SELECT
      rr.id,
      rr.milestone_key,
      rr.recipient_role,
      rr.coin_amount,
      rr.status,
      rr.wallet_transaction_id,
      rr.reversal_transaction_id,
      rr.reversal_reason,
      rr.created_at,
      rr.settled_at,
      rr.reversed_at
    FROM public.referral_rewards rr
    WHERE rr.recipient_user_id = v_user_id
    ORDER BY rr.created_at DESC
    LIMIT 50
  ) r;

  -- 6. Caller's own onboarding journey
  SELECT * INTO v_my_attr FROM public.referral_attributions WHERE referred_user_id = v_user_id;
  IF v_my_attr.id IS NOT NULL THEN
    SELECT coalesce(sf.display_name, p.display_name, 'Zitro Market Member')
    INTO v_referrer_name
    FROM public.profiles p
    LEFT JOIN public.sellers s ON s.owner_id = p.id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE p.id = v_my_attr.referrer_user_id
    LIMIT 1;
  END IF;

  SELECT coalesce(jsonb_agg(row_to_json(m)), '[]'::jsonb)
  INTO v_my_milestones
  FROM (
    SELECT milestone_key, status, progress_count, threshold_count, completed_at
    FROM public.referral_milestones
    WHERE referred_user_id = v_user_id
    ORDER BY created_at ASC
  ) m;

  SELECT coalesce(max(product_threshold), 6) INTO v_product_threshold
  FROM public.referral_reward_rules
  WHERE milestone_key = 'onboarding_6_products';

  SELECT coalesce(pe.int_value, 6) INTO v_free_limit
  FROM public.plans p
  JOIN public.plan_entitlements pe ON pe.plan_id = p.id AND pe.key = 'max_active_listings'
  WHERE p.code = 'free' AND p.is_default = true
  LIMIT 1;

  -- Only expose enabled rules with reward_coins > 0 so disabled rules never make false reward promises
  SELECT coalesce(jsonb_agg(row_to_json(er)), '[]'::jsonb)
  INTO v_enabled_rules
  FROM (
    SELECT rule_key, name, milestone_key, recipient_role, reward_coins, product_threshold
    FROM public.referral_reward_rules
    WHERE is_enabled = true AND reward_coins > 0
    ORDER BY milestone_key, recipient_role
  ) er;

  RETURN jsonb_build_object(
    'identity', v_identity,
    'stats', jsonb_build_object(
      'total_visits', coalesce((v_identity->>'visit_count')::bigint, 0),
      'total_registered', v_total_registered,
      'profile_completed_count', v_profile_completed,
      'six_products_count', v_six_products,
      'subscribed_count', v_subscribed,
      'total_coins_earned', v_total_earned,
      'pending_rewards_coins', v_pending_coins,
      'credited_rewards_count', v_credited_count
    ),
    'referred_users', v_referred_users,
    'reward_history', v_reward_history,
    'my_onboarding', jsonb_build_object(
      'was_referred', (v_my_attr.id IS NOT NULL),
      'referrer_display_name', v_referrer_name,
      'referral_code_used', v_my_attr.referral_code_used,
      'attributed_at', v_my_attr.attributed_at,
      'has_seller', (v_seller.id IS NOT NULL),
      'seller_mode', v_seller.mode,
      'published_products_count', v_my_pub_products,
      'product_threshold', v_product_threshold,
      'free_plan_limit', v_free_limit,
      'milestones', v_my_milestones
    ),
    'enabled_rules', v_enabled_rules
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_my_referral_dashboard() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_referral_dashboard() TO authenticated, service_role;

-- 6.2 Admin Command Center Referral Overview & Governance RPC
CREATE OR REPLACE FUNCTION public.admin_get_referral_overview(
  p_search text DEFAULT NULL,
  p_risk_filter text DEFAULT 'all',
  p_limit int DEFAULT 50,
  p_offset int DEFAULT 0
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_total_codes bigint := 0;
  v_total_visits bigint := 0;
  v_registered bigint := 0;
  v_profile_completed bigint := 0;
  v_six_products bigint := 0;
  v_subscribed bigint := 0;
  v_coins_credited bigint := 0;
  v_pending_rewards_count bigint := 0;
  v_pending_rewards_coins bigint := 0;
  v_reversed_rewards_count bigint := 0;
  v_reversed_rewards_coins bigint := 0;
  v_under_review_count bigint := 0;
  v_rules jsonb := '[]'::jsonb;
  v_attributions jsonb := '[]'::jsonb;
  v_rewards jsonb := '[]'::jsonb;
  v_codes jsonb := '[]'::jsonb;
  v_audit_logs jsonb := '[]'::jsonb;
  v_q text := btrim(coalesce(p_search, ''));
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Administrator authorization required';
  END IF;

  SELECT count(*), coalesce(sum(visit_count), 0)
  INTO v_total_codes, v_total_visits
  FROM public.referral_codes;

  SELECT
    count(*),
    count(*) FILTER (WHERE risk_classification IN ('needs_review', 'high_risk', 'confirmed_fraud'))
  INTO v_registered, v_under_review_count
  FROM public.referral_attributions;

  SELECT
    count(*) FILTER (WHERE milestone_key = 'profile_completed' AND status IN ('completed', 'reward_pending', 'rewarded', 'under_review')),
    count(*) FILTER (WHERE milestone_key = 'onboarding_6_products' AND status IN ('completed', 'reward_pending', 'rewarded', 'under_review')),
    count(*) FILTER (WHERE milestone_key = 'subscription_confirmed' AND status IN ('completed', 'reward_pending', 'rewarded', 'under_review'))
  INTO v_profile_completed, v_six_products, v_subscribed
  FROM public.referral_milestones
  WHERE attribution_id IS NOT NULL;

  SELECT
    coalesce(sum(coin_amount) FILTER (WHERE status = 'credited'), 0),
    count(*) FILTER (WHERE status IN ('pending', 'under_review')),
    coalesce(sum(coin_amount) FILTER (WHERE status IN ('pending', 'under_review')), 0),
    count(*) FILTER (WHERE status = 'reversed'),
    coalesce(sum(coin_amount) FILTER (WHERE status = 'reversed'), 0)
  INTO
    v_coins_credited,
    v_pending_rewards_count,
    v_pending_rewards_coins,
    v_reversed_rewards_count,
    v_reversed_rewards_coins
  FROM public.referral_rewards;

  -- All configurable rules
  SELECT coalesce(jsonb_agg(row_to_json(rl)), '[]'::jsonb)
  INTO v_rules
  FROM (
    SELECT * FROM public.referral_reward_rules
    ORDER BY
      CASE milestone_key
        WHEN 'registered' THEN 1
        WHEN 'profile_completed' THEN 2
        WHEN 'onboarding_6_products' THEN 3
        WHEN 'subscription_confirmed' THEN 4
        ELSE 5 END,
      recipient_role
  ) rl;

  -- Attributions list with search & risk filter
  SELECT coalesce(jsonb_agg(row_to_json(at)), '[]'::jsonb)
  INTO v_attributions
  FROM (
    SELECT
      ra.id,
      ra.referred_user_id,
      coalesce(sf_refd.display_name, p_refd.display_name, 'User') AS referred_display_name,
      ra.referrer_user_id,
      coalesce(sf_refr.display_name, p_refr.display_name, 'User') AS referrer_display_name,
      ra.referral_code_id,
      ra.referral_code_used,
      ra.attribution_method,
      ra.attribution_state,
      ra.risk_classification,
      ra.risk_score,
      ra.risk_reasons,
      ra.attributed_at,
      ra.registered_at,
      ra.review_note,
      EXISTS (
        SELECT 1 FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.milestone_key = 'profile_completed'
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
      ) AS profile_completed,
      coalesce((
        SELECT rm.progress_count FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id AND rm.milestone_key = 'onboarding_6_products'
        LIMIT 1
      ), 0) AS product_progress,
      EXISTS (
        SELECT 1 FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.milestone_key = 'onboarding_6_products'
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
      ) AS six_products_completed,
      EXISTS (
        SELECT 1 FROM public.referral_milestones rm
        WHERE rm.referred_user_id = ra.referred_user_id
          AND rm.milestone_key = 'subscription_confirmed'
          AND rm.status IN ('completed', 'reward_pending', 'rewarded', 'under_review')
      ) AS subscription_confirmed,
      coalesce((
        SELECT sum(rr.coin_amount) FROM public.referral_rewards rr
        WHERE rr.attribution_id = ra.id AND rr.status = 'credited'
      ), 0) AS total_coins_credited
    FROM public.referral_attributions ra
    JOIN public.profiles p_refd ON p_refd.id = ra.referred_user_id
    JOIN public.profiles p_refr ON p_refr.id = ra.referrer_user_id
    LEFT JOIN public.sellers s_refd ON s_refd.owner_id = ra.referred_user_id
    LEFT JOIN public.storefronts sf_refd ON sf_refd.seller_id = s_refd.id
    LEFT JOIN public.sellers s_refr ON s_refr.owner_id = ra.referrer_user_id
    LEFT JOIN public.storefronts sf_refr ON sf_refr.seller_id = s_refr.id
    WHERE (p_risk_filter IS NULL OR p_risk_filter = 'all' OR ra.risk_classification = p_risk_filter)
      AND (
        v_q = ''
        OR lower(ra.referral_code_used) LIKE '%' || lower(v_q) || '%'
        OR lower(coalesce(sf_refd.display_name, p_refd.display_name, '')) LIKE '%' || lower(v_q) || '%'
        OR lower(coalesce(sf_refr.display_name, p_refr.display_name, '')) LIKE '%' || lower(v_q) || '%'
        OR ra.referred_user_id::text = v_q
        OR ra.referrer_user_id::text = v_q
      )
    ORDER BY ra.created_at DESC
    LIMIT greatest(1, least(coalesce(p_limit, 50), 200))
    OFFSET greatest(0, coalesce(p_offset, 0))
  ) at;

  -- Rewards list
  SELECT coalesce(jsonb_agg(row_to_json(rw)), '[]'::jsonb)
  INTO v_rewards
  FROM (
    SELECT
      rr.id,
      rr.referred_user_id,
      coalesce(sf_refd.display_name, p_refd.display_name, 'User') AS referred_display_name,
      rr.recipient_user_id,
      coalesce(sf_recp.display_name, p_recp.display_name, 'User') AS recipient_display_name,
      rr.recipient_role,
      rr.milestone_key,
      rr.rule_key_snapshot,
      rr.rule_version_snapshot,
      rr.coin_amount,
      rr.status,
      rr.idempotency_key,
      rr.wallet_transaction_id,
      rr.reversal_transaction_id,
      rr.reversal_reason,
      rr.review_note,
      rr.created_at,
      rr.settled_at,
      rr.reversed_at
    FROM public.referral_rewards rr
    JOIN public.profiles p_refd ON p_refd.id = rr.referred_user_id
    JOIN public.profiles p_recp ON p_recp.id = rr.recipient_user_id
    LEFT JOIN public.sellers s_refd ON s_refd.owner_id = rr.referred_user_id
    LEFT JOIN public.storefronts sf_refd ON sf_refd.seller_id = s_refd.id
    LEFT JOIN public.sellers s_recp ON s_recp.owner_id = rr.recipient_user_id
    LEFT JOIN public.storefronts sf_recp ON sf_recp.seller_id = s_recp.id
    ORDER BY rr.created_at DESC
    LIMIT 100
  ) rw;

  -- Referral codes directory
  SELECT coalesce(jsonb_agg(row_to_json(cd)), '[]'::jsonb)
  INTO v_codes
  FROM (
    SELECT
      rc.id,
      rc.user_id,
      coalesce(sf.display_name, p.display_name, 'User') AS owner_display_name,
      rc.code,
      rc.status,
      rc.is_active,
      rc.visit_count,
      rc.suspension_reason,
      rc.created_at,
      (SELECT count(*) FROM public.referral_attributions ra WHERE ra.referral_code_id = rc.id) AS total_attributions
    FROM public.referral_codes rc
    JOIN public.profiles p ON p.id = rc.user_id
    LEFT JOIN public.sellers s ON s.owner_id = rc.user_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE v_q = ''
       OR lower(rc.code) LIKE '%' || lower(v_q) || '%'
       OR lower(coalesce(sf.display_name, p.display_name, '')) LIKE '%' || lower(v_q) || '%'
    ORDER BY rc.created_at DESC
    LIMIT 100
  ) cd;

  -- Recent referral audit logs
  SELECT coalesce(jsonb_agg(row_to_json(al)), '[]'::jsonb)
  INTO v_audit_logs
  FROM (
    SELECT
      ral.id,
      ral.actor_id,
      coalesce(p.display_name, 'System / Admin') AS actor_name,
      ral.action,
      ral.target_type,
      ral.target_id,
      ral.previous_data,
      ral.new_data,
      ral.reason,
      ral.created_at
    FROM public.referral_audit_logs ral
    LEFT JOIN public.profiles p ON p.id = ral.actor_id
    ORDER BY ral.created_at DESC
    LIMIT 50
  ) al;

  RETURN jsonb_build_object(
    'summary', jsonb_build_object(
      'total_codes', v_total_codes,
      'total_visits', v_total_visits,
      'registered_referrals', v_registered,
      'profile_completed_referrals', v_profile_completed,
      'six_product_completions', v_six_products,
      'confirmed_paid_subscriptions', v_subscribed,
      'visit_to_register_rate', CASE WHEN v_total_visits > 0 THEN round((v_registered::numeric / v_total_visits::numeric) * 100, 1) ELSE 0 END,
      'register_to_subscribe_rate', CASE WHEN v_registered > 0 THEN round((v_subscribed::numeric / v_registered::numeric) * 100, 1) ELSE 0 END,
      'total_referral_coins_credited', v_coins_credited,
      'pending_rewards_count', v_pending_rewards_count,
      'pending_rewards_coins', v_pending_rewards_coins,
      'reversed_rewards_count', v_reversed_rewards_count,
      'reversed_rewards_coins', v_reversed_rewards_coins,
      'referrals_under_review', v_under_review_count
    ),
    'rules', v_rules,
    'attributions', v_attributions,
    'rewards', v_rewards,
    'codes', v_codes,
    'audit_logs', v_audit_logs
  );
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_referral_overview(text, text, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_referral_overview(text, text, int, int) TO authenticated, service_role;

-- ============================================================================
-- 7. AUTOMATIC LIFECYCLE TRIGGERS (REGISTRATION, PROFILE, LISTINGS, SUBSCRIPTIONS)
-- ============================================================================

-- 7.1 Update handle_new_user to capture referral_code metadata if supplied during signUp
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_ref_code text;
  v_method text;
BEGIN
  INSERT INTO public.profiles (id, display_name)
  VALUES (
    NEW.id,
    coalesce(NEW.raw_user_meta_data->>'display_name', split_part(NEW.email, '@', 1))
  )
  ON CONFLICT (id) DO NOTHING;

  -- If signup metadata carried a referral_code, attempt attribution safely (never block signup on invalid code)
  v_ref_code := btrim(coalesce(NEW.raw_user_meta_data->>'referral_code', ''));
  v_method := CASE WHEN NEW.raw_user_meta_data->>'referral_method' IN ('link', 'manual_code')
                   THEN NEW.raw_user_meta_data->>'referral_method'
                   ELSE 'link' END;

  IF v_ref_code <> '' THEN
    BEGIN
      PERFORM set_config('app.trusted_referral_engine', 'true', true);
      PERFORM public.commit_referral_attribution(NEW.id, v_ref_code, v_method, NULL, NULL);
    EXCEPTION WHEN OTHERS THEN
      -- Never fail user registration if an invalid or self-referral code was submitted
      NULL;
    END;
  END IF;

  RETURN NEW;
END;
$$;

-- 7.2 Trigger: Profile / Seller / Storefront Updates -> Evaluate Profile Completion Milestone
CREATE OR REPLACE FUNCTION public.trg_referral_profile_milestone()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid;
BEGIN
  IF TG_TABLE_NAME = 'profiles' THEN
    v_user_id := NEW.id;
  ELSIF TG_TABLE_NAME = 'sellers' THEN
    v_user_id := NEW.owner_id;
  ELSIF TG_TABLE_NAME = 'storefronts' THEN
    SELECT owner_id INTO v_user_id FROM public.sellers WHERE id = NEW.seller_id;
  END IF;

  IF v_user_id IS NOT NULL THEN
    BEGIN
      PERFORM set_config('app.trusted_referral_engine', 'true', true);
      PERFORM public.evaluate_profile_completion_milestone(v_user_id);
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS zz_referral_profile_milestone ON public.profiles;
CREATE TRIGGER zz_referral_profile_milestone
  AFTER INSERT OR UPDATE OF display_name, phone ON public.profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_referral_profile_milestone();

DROP TRIGGER IF EXISTS zz_referral_seller_milestone ON public.sellers;
CREATE TRIGGER zz_referral_seller_milestone
  AFTER INSERT OR UPDATE OF niche_id, whatsapp_e164, status ON public.sellers
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_referral_profile_milestone();

DROP TRIGGER IF EXISTS zz_referral_storefront_milestone ON public.storefronts;
CREATE TRIGGER zz_referral_storefront_milestone
  AFTER INSERT OR UPDATE OF display_name, bio, city, state ON public.storefronts
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_referral_profile_milestone();

-- 7.3 Trigger: Product Listing Published -> Evaluate Six-Product Onboarding Milestone
CREATE OR REPLACE FUNCTION public.trg_referral_listing_milestone()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.seller_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.status = 'published' OR OLD.status IS DISTINCT FROM NEW.status) THEN
    BEGIN
      PERFORM set_config('app.trusted_referral_engine', 'true', true);
      PERFORM public.evaluate_product_onboarding_milestone(NEW.seller_id);
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS zz_referral_listing_milestone ON public.listings;
CREATE TRIGGER zz_referral_listing_milestone
  AFTER INSERT OR UPDATE OF status, amount, price_ngn, title ON public.listings
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_referral_listing_milestone();

-- 7.4 Trigger: Confirmed Paid Subscription Activated -> Evaluate Subscription Milestone
CREATE OR REPLACE FUNCTION public.trg_referral_subscription_milestone()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.status = 'active' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'active') THEN
    BEGIN
      PERFORM set_config('app.trusted_referral_engine', 'true', true);
      PERFORM public.evaluate_subscription_confirmed_milestone(NEW.id);
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS zz_referral_subscription_milestone ON public.seller_subscriptions;
CREATE TRIGGER zz_referral_subscription_milestone
  AFTER INSERT OR UPDATE OF status ON public.seller_subscriptions
  FOR EACH ROW
  EXECUTE FUNCTION public.trg_referral_subscription_milestone();

-- 8. Register Migration in Schema Migrations Tracking Table
INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261115143500', 'phase_3_referral_and_onboarding_engine')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
