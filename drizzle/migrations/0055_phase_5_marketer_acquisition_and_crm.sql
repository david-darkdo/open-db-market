-- ============================================================================
-- ZITRO MARKET — PHASE 5 MIGRATION 0055
-- Marketer Acquisition, Business Onboarding CRM, Milestone Cash Compensation &
-- Executive Administrative Command Center
--
-- Non-negotiable architectural boundaries:
-- 1. Single Zitro identity (`auth.users` / `public.profiles`) — zero separate logins.
-- 2. Cash compensation ledger ONLY — completely isolated from `wallets`,
--    `coin_transactions`, and `referral_rewards`.
-- 3. Completely isolated from ordinary user `referral_attributions`.
-- 4. No hardcoded payout rates — per-marketer rules per 30-day contract.
-- 5. Historical earning snapshots never mutate if rules change later.
-- 6. Strict RLS + SECURITY DEFINER + immutable audit/payout ledgers.
-- ============================================================================

-- 1. CORE TABLES
-- ----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS public.marketer_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'active', 'suspended', 'terminated')),
  acquisition_code text NOT NULL UNIQUE
    CHECK (length(btrim(acquisition_code)) >= 4),
  assigned_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  assigned_at timestamptz NOT NULL DEFAULT now(),
  activated_at timestamptz,
  suspended_at timestamptz,
  suspension_reason text,
  terminated_at timestamptz,
  termination_reason text,
  preferred_currency text NOT NULL DEFAULT 'NGN'
    REFERENCES public.currencies(code),
  payout_method text
    CHECK (payout_method IS NULL OR payout_method IN ('bank_transfer', 'mobile_money', 'other')),
  payout_bank_name text,
  payout_account_name text,
  payout_account_number text,
  payout_details_json jsonb NOT NULL DEFAULT '{}'::jsonb,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_marketer_profiles_status
  ON public.marketer_profiles (status);

CREATE TABLE IF NOT EXISTS public.marketer_link_visits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE CASCADE,
  acquisition_code text NOT NULL,
  landing_path text,
  visitor_session_key text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_marketer_link_visits_marketer_time
  ON public.marketer_link_visits (marketer_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.marketer_contracts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE CASCADE,
  period_number int NOT NULL CHECK (period_number >= 1),
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active', 'expired', 'renewed', 'suspended', 'cancelled')),
  starts_at timestamptz NOT NULL DEFAULT now(),
  ends_at timestamptz NOT NULL,
  currency_code text NOT NULL DEFAULT 'NGN' REFERENCES public.currencies(code),
  notes text,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  renewed_from_contract_id uuid REFERENCES public.marketer_contracts(id) ON DELETE SET NULL,
  ended_at timestamptz,
  end_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT marketer_contracts_window_check CHECK (ends_at > starts_at),
  CONSTRAINT marketer_contracts_period_unique UNIQUE (marketer_id, period_number)
);

-- Guarantees only one active contract per marketer at any instant
CREATE UNIQUE INDEX IF NOT EXISTS idx_marketer_contracts_one_active
  ON public.marketer_contracts (marketer_id)
  WHERE status = 'active';

CREATE INDEX IF NOT EXISTS idx_marketer_contracts_marketer_status
  ON public.marketer_contracts (marketer_id, status, ends_at DESC);

CREATE TABLE IF NOT EXISTS public.marketer_compensation_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE CASCADE,
  contract_id uuid NOT NULL REFERENCES public.marketer_contracts(id) ON DELETE CASCADE,
  milestone_type text NOT NULL
    CHECK (milestone_type IN ('verified_registration', 'six_published_products', 'paid_subscription')),
  amount numeric(14,2) CHECK (amount IS NULL OR amount >= 0),
  currency_code text NOT NULL DEFAULT 'NGN' REFERENCES public.currencies(code),
  is_enabled boolean NOT NULL DEFAULT false,
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT marketer_compensation_rules_unique UNIQUE (contract_id, milestone_type)
);

CREATE TABLE IF NOT EXISTS public.marketer_user_attributions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE CASCADE,
  contract_id uuid REFERENCES public.marketer_contracts(id) ON DELETE SET NULL,
  acquisition_code_used text NOT NULL,
  source text NOT NULL DEFAULT 'link'
    CHECK (source IN ('link', 'manual_code', 'admin_assigned')),
  state text NOT NULL DEFAULT 'captured'
    CHECK (state IN ('captured', 'converted', 'blocked', 'expired')),
  separate_referrer_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  device_signal_hash text,
  network_signal_hash text,
  captured_at timestamptz NOT NULL DEFAULT now(),
  converted_at timestamptz,
  blocked_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_marketer_user_attr_marketer
  ON public.marketer_user_attributions (marketer_id, state, captured_at DESC);

CREATE TABLE IF NOT EXISTS public.marketer_business_attributions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  seller_id uuid NOT NULL UNIQUE REFERENCES public.sellers(id) ON DELETE CASCADE,
  owner_user_id uuid NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE RESTRICT,
  contract_id uuid REFERENCES public.marketer_contracts(id) ON DELETE SET NULL,
  acquisition_code_used text,
  attribution_source text NOT NULL DEFAULT 'link'
    CHECK (attribution_source IN ('link', 'manual_code', 'admin_assigned')),
  attribution_state text NOT NULL DEFAULT 'active'
    CHECK (attribution_state IN ('active', 'under_review', 'disputed', 'rejected', 'reassigned')),
  separate_referrer_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  attributed_at timestamptz NOT NULL DEFAULT now(),
  locked_at timestamptz NOT NULL DEFAULT now(),
  assigned_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reassigned_from_marketer_id uuid REFERENCES public.marketer_profiles(id) ON DELETE SET NULL,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_marketer_biz_attr_marketer
  ON public.marketer_business_attributions (marketer_id, attributed_at DESC);

CREATE INDEX IF NOT EXISTS idx_marketer_biz_attr_contract
  ON public.marketer_business_attributions (contract_id, attribution_state);

CREATE TABLE IF NOT EXISTS public.marketer_milestones (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_attribution_id uuid NOT NULL REFERENCES public.marketer_business_attributions(id) ON DELETE CASCADE,
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE RESTRICT,
  contract_id uuid REFERENCES public.marketer_contracts(id) ON DELETE SET NULL,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE CASCADE,
  milestone_type text NOT NULL
    CHECK (milestone_type IN ('verified_registration', 'six_published_products', 'paid_subscription')),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'in_progress', 'awaiting_verification', 'verified', 'rejected', 'reversed')),
  progress_count int NOT NULL DEFAULT 0,
  threshold_count int NOT NULL DEFAULT 1,
  source_entity_type text,
  source_entity_id uuid,
  idempotency_key text UNIQUE,
  evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  achieved_at timestamptz,
  verified_at timestamptz,
  verified_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  review_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT marketer_milestones_seller_type_unique UNIQUE (seller_id, milestone_type)
);

CREATE INDEX IF NOT EXISTS idx_marketer_milestones_marketer_status
  ON public.marketer_milestones (marketer_id, status, updated_at DESC);

CREATE TABLE IF NOT EXISTS public.marketer_earnings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE RESTRICT,
  contract_id uuid REFERENCES public.marketer_contracts(id) ON DELETE SET NULL,
  business_attribution_id uuid NOT NULL REFERENCES public.marketer_business_attributions(id) ON DELETE RESTRICT,
  milestone_id uuid NOT NULL UNIQUE REFERENCES public.marketer_milestones(id) ON DELETE RESTRICT,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE RESTRICT,
  milestone_type text NOT NULL
    CHECK (milestone_type IN ('verified_registration', 'six_published_products', 'paid_subscription')),
  status text NOT NULL DEFAULT 'pending_verification'
    CHECK (status IN (
      'pending_verification',
      'verified',
      'awaiting_approval',
      'approved',
      'available',
      'payment_requested',
      'paid',
      'rejected',
      'reversed'
    )),
  amount numeric(14,2) NOT NULL CHECK (amount >= 0),
  currency_code text NOT NULL REFERENCES public.currencies(code),
  rule_id uuid REFERENCES public.marketer_compensation_rules(id) ON DELETE SET NULL,
  rule_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  evidence_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  payment_request_id uuid,
  idempotency_key text NOT NULL UNIQUE,
  approved_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  approved_at timestamptz,
  available_at timestamptz,
  paid_at timestamptz,
  rejection_reason text,
  reversal_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_marketer_earnings_marketer_status
  ON public.marketer_earnings (marketer_id, status, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_marketer_earnings_contract
  ON public.marketer_earnings (contract_id, status);

CREATE TABLE IF NOT EXISTS public.marketer_payment_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE RESTRICT,
  contract_id uuid REFERENCES public.marketer_contracts(id) ON DELETE SET NULL,
  amount numeric(14,2) NOT NULL CHECK (amount > 0),
  currency_code text NOT NULL REFERENCES public.currencies(code),
  status text NOT NULL DEFAULT 'requested'
    CHECK (status IN ('requested', 'under_review', 'approved', 'rejected', 'paid', 'cancelled')),
  earning_ids uuid[] NOT NULL CHECK (coalesce(array_length(earning_ids, 1), 0) >= 1),
  payout_destination_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  marketer_note text,
  admin_note text,
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  paid_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'marketer_earnings_payment_request_fk'
  ) THEN
    ALTER TABLE public.marketer_earnings
      ADD CONSTRAINT marketer_earnings_payment_request_fk
      FOREIGN KEY (payment_request_id)
      REFERENCES public.marketer_payment_requests(id)
      ON DELETE SET NULL;
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_marketer_pay_req_marketer_status
  ON public.marketer_payment_requests (marketer_id, status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.marketer_payouts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_request_id uuid NOT NULL UNIQUE REFERENCES public.marketer_payment_requests(id) ON DELETE RESTRICT,
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE RESTRICT,
  amount numeric(14,2) NOT NULL CHECK (amount > 0),
  currency_code text NOT NULL REFERENCES public.currencies(code),
  payment_reference text NOT NULL CHECK (length(btrim(payment_reference)) >= 2),
  payment_method text NOT NULL,
  payout_destination_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  paid_by uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  paid_at timestamptz NOT NULL DEFAULT now(),
  note text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_marketer_payouts_marketer_paid
  ON public.marketer_payouts (marketer_id, paid_at DESC);

CREATE TABLE IF NOT EXISTS public.marketer_fraud_flags (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  flag_type text NOT NULL CHECK (flag_type IN (
    'duplicate_business',
    'pre_existing_business',
    'shared_phone_or_whatsapp',
    'repetitive_test_listings',
    'velocity_burst',
    'self_acquisition',
    'multi_marketer_claim',
    'rapid_subscription_cancellation',
    'duplicate_milestone_attempt',
    'manual_admin_flag'
  )),
  severity text NOT NULL DEFAULT 'medium'
    CHECK (severity IN ('low', 'medium', 'high', 'critical')),
  status text NOT NULL DEFAULT 'open'
    CHECK (status IN ('open', 'under_review', 'cleared', 'confirmed_fraud', 'dismissed')),
  marketer_id uuid REFERENCES public.marketer_profiles(id) ON DELETE SET NULL,
  business_attribution_id uuid REFERENCES public.marketer_business_attributions(id) ON DELETE SET NULL,
  seller_id uuid REFERENCES public.sellers(id) ON DELETE SET NULL,
  user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  evidence jsonb NOT NULL DEFAULT '{}'::jsonb,
  idempotency_key text UNIQUE,
  reviewed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  resolution_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_marketer_fraud_status_sev
  ON public.marketer_fraud_flags (status, severity, created_at DESC);

CREATE TABLE IF NOT EXISTS public.marketer_crm_notes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_attribution_id uuid NOT NULL REFERENCES public.marketer_business_attributions(id) ON DELETE CASCADE,
  marketer_id uuid NOT NULL REFERENCES public.marketer_profiles(id) ON DELETE CASCADE,
  author_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  author_role text NOT NULL CHECK (author_role IN ('admin', 'marketer')),
  visibility text NOT NULL DEFAULT 'shared_with_marketer'
    CHECK (visibility IN ('admin_internal', 'shared_with_marketer')),
  note text NOT NULL CHECK (length(btrim(note)) >= 1),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_marketer_crm_notes_biz
  ON public.marketer_crm_notes (business_attribution_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.marketer_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  actor_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  actor_role text NOT NULL DEFAULT 'system',
  action text NOT NULL,
  entity_type text NOT NULL,
  entity_id uuid,
  marketer_id uuid REFERENCES public.marketer_profiles(id) ON DELETE SET NULL,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_marketer_audit_marketer_time
  ON public.marketer_audit_logs (marketer_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_marketer_audit_time
  ON public.marketer_audit_logs (created_at DESC);


-- 2. IMMUTABILITY & SNAPSHOT PRESERVATION TRIGGERS
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public._marketer_forbid_mutation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  RAISE EXCEPTION 'IMMUTABLE_LEDGER: % records cannot be updated or deleted once written', TG_TABLE_NAME;
END;
$$;

DROP TRIGGER IF EXISTS trg_marketer_audit_immutable ON public.marketer_audit_logs;
CREATE TRIGGER trg_marketer_audit_immutable
  BEFORE UPDATE OR DELETE ON public.marketer_audit_logs
  FOR EACH ROW EXECUTE FUNCTION public._marketer_forbid_mutation();

DROP TRIGGER IF EXISTS trg_marketer_payouts_immutable ON public.marketer_payouts;
CREATE TRIGGER trg_marketer_payouts_immutable
  BEFORE UPDATE OR DELETE ON public.marketer_payouts
  FOR EACH ROW EXECUTE FUNCTION public._marketer_forbid_mutation();

-- Preserve historical earning monetary snapshots once created (amount/currency/rule_snapshot cannot mutate)
CREATE OR REPLACE FUNCTION public._marketer_earnings_snapshot_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'IMMUTABLE_EARNING: Marketer earning records cannot be deleted';
  END IF;
  IF OLD.amount IS DISTINCT FROM NEW.amount
     OR OLD.currency_code IS DISTINCT FROM NEW.currency_code
     OR OLD.rule_snapshot IS DISTINCT FROM NEW.rule_snapshot
     OR OLD.milestone_id IS DISTINCT FROM NEW.milestone_id
     OR OLD.marketer_id IS DISTINCT FROM NEW.marketer_id
     OR OLD.seller_id IS DISTINCT FROM NEW.seller_id THEN
    RAISE EXCEPTION 'SNAPSHOT_IMMUTABLE: Historical earning amounts, currencies, and rule snapshots are immutable';
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_marketer_earnings_snapshot_guard ON public.marketer_earnings;
CREATE TRIGGER trg_marketer_earnings_snapshot_guard
  BEFORE UPDATE OR DELETE ON public.marketer_earnings
  FOR EACH ROW EXECUTE FUNCTION public._marketer_earnings_snapshot_guard();


-- 3. INTERNAL ENGINE HELPERS (NO CLIENT EXECUTE GRANTS)
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public._write_marketer_audit(
  p_actor_user_id uuid,
  p_actor_role text,
  p_action text,
  p_entity_type text,
  p_entity_id uuid,
  p_marketer_id uuid,
  p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  INSERT INTO public.marketer_audit_logs (
    actor_user_id, actor_role, action, entity_type, entity_id, marketer_id, details
  ) VALUES (
    p_actor_user_id,
    coalesce(nullif(btrim(p_actor_role), ''), 'system'),
    p_action,
    p_entity_type,
    p_entity_id,
    p_marketer_id,
    coalesce(p_details, '{}'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public._safe_notify_marketer(
  p_user_id uuid,
  p_type text,
  p_title text,
  p_body text,
  p_source_type text,
  p_source_id uuid,
  p_action_url text DEFAULT '/marketer',
  p_is_mandatory boolean DEFAULT true,
  p_metadata jsonb DEFAULT '{}'::jsonb,
  p_idempotency_key text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF p_user_id IS NULL THEN
    RETURN;
  END IF;
  PERFORM public.emit_user_notification(
    p_user_id := p_user_id,
    p_type := p_type,
    p_category := 'zitro',
    p_title := p_title,
    p_body := p_body,
    p_actor_id := NULL,
    p_source_type := p_source_type,
    p_source_id := p_source_id,
    p_listing_type := NULL,
    p_listing_id := NULL,
    p_comment_id := NULL,
    p_action_url := p_action_url,
    p_is_mandatory := p_is_mandatory,
    p_metadata := coalesce(p_metadata, '{}'::jsonb),
    p_idempotency_key := p_idempotency_key
  );
EXCEPTION WHEN OTHERS THEN
  NULL;
END;
$$;

CREATE OR REPLACE FUNCTION public._flag_marketer_fraud(
  p_flag_type text,
  p_severity text,
  p_marketer_id uuid,
  p_business_attribution_id uuid,
  p_seller_id uuid,
  p_user_id uuid,
  p_evidence jsonb,
  p_idempotency_key text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_flag_id uuid;
  v_admin record;
BEGIN
  IF p_idempotency_key IS NOT NULL THEN
    SELECT id INTO v_flag_id
    FROM public.marketer_fraud_flags
    WHERE idempotency_key = p_idempotency_key;
    IF v_flag_id IS NOT NULL THEN
      RETURN v_flag_id;
    END IF;
  END IF;

  INSERT INTO public.marketer_fraud_flags (
    flag_type, severity, status, marketer_id, business_attribution_id,
    seller_id, user_id, evidence, idempotency_key
  ) VALUES (
    p_flag_type, p_severity, 'open', p_marketer_id, p_business_attribution_id,
    p_seller_id, p_user_id, coalesce(p_evidence, '{}'::jsonb), p_idempotency_key
  )
  RETURNING id INTO v_flag_id;

  PERFORM public._write_marketer_audit(
    NULL, 'system', 'fraud_flag_created', 'marketer_fraud_flags', v_flag_id, p_marketer_id,
    jsonb_build_object('flag_type', p_flag_type, 'severity', p_severity, 'seller_id', p_seller_id)
  );

  -- Alert admins safely without leaking fraud flag details to marketers
  FOR v_admin IN SELECT user_id FROM public.user_roles WHERE role = 'admin'
  LOOP
    PERFORM public._safe_notify_marketer(
      v_admin.user_id,
      'marketer_fraud_alert',
      'Marketer risk signal requires review',
      'A marketer acquisition anomaly (' || replace(p_flag_type, '_', ' ') || ') was flagged for private admin review.',
      'marketer_fraud_flag',
      v_flag_id,
      '/admin/marketers',
      true,
      jsonb_build_object('flag_type', p_flag_type, 'severity', p_severity),
      CASE WHEN p_idempotency_key IS NOT NULL THEN 'adm_fraud:' || p_idempotency_key || ':' || v_admin.user_id ELSE NULL END
    );
  END LOOP;

  RETURN v_flag_id;
END;
$$;

CREATE OR REPLACE FUNCTION public._sync_marketer_contract_expiry(p_marketer_id uuid DEFAULT NULL)
RETURNS int
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_row record;
  v_count int := 0;
BEGIN
  FOR v_row IN
    SELECT mc.id, mc.marketer_id, mc.period_number, mc.ends_at, mp.user_id
    FROM public.marketer_contracts mc
    JOIN public.marketer_profiles mp ON mp.id = mc.marketer_id
    WHERE (p_marketer_id IS NULL OR mc.marketer_id = p_marketer_id)
      AND mc.status = 'active'
      AND mc.ends_at <= now()
    FOR UPDATE OF mc
  LOOP
    UPDATE public.marketer_contracts
    SET status = 'expired',
        ended_at = coalesce(ended_at, v_row.ends_at),
        end_reason = coalesce(end_reason, '30_day_term_elapsed'),
        updated_at = now()
    WHERE id = v_row.id;

    PERFORM public._write_marketer_audit(
      NULL, 'system', 'contract_expired', 'marketer_contracts', v_row.id, v_row.marketer_id,
      jsonb_build_object('period_number', v_row.period_number, 'ends_at', v_row.ends_at)
    );

    PERFORM public._safe_notify_marketer(
      v_row.user_id,
      'marketer_contract_expired',
      'Marketer 30-day contract ended',
      'Contract Period #' || v_row.period_number || ' reached its end date. Historical earnings remain intact until renewed by an administrator.',
      'marketer_contract',
      v_row.id,
      '/marketer',
      true,
      jsonb_build_object('contract_id', v_row.id, 'period_number', v_row.period_number),
      'mkt_contract_exp:' || v_row.id
    );

    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$$;

-- Canonical 9-stage business pipeline derivation
CREATE OR REPLACE FUNCTION public.derive_marketer_business_stage(
  p_seller_status text,
  p_attribution_state text,
  p_is_verified boolean,
  p_verification_state text,
  p_qualifying_products int,
  p_has_paid_sub boolean,
  p_has_pending_payment boolean,
  p_m1_status text,
  p_m2_status text,
  p_m3_status text
)
RETURNS text
LANGUAGE plpgsql
IMMUTABLE
AS $$
BEGIN
  IF p_seller_status = 'suspended' OR p_attribution_state IN ('rejected', 'disputed') THEN
    RETURN 'suspended_or_rejected';
  END IF;

  IF p_verification_state = 'rejected' AND NOT coalesce(p_is_verified, false) THEN
    RETURN 'suspended_or_rejected';
  END IF;

  IF (p_m1_status = 'verified' OR coalesce(p_is_verified, false))
     AND (p_m2_status IN ('awaiting_verification', 'verified') OR coalesce(p_qualifying_products, 0) >= 6)
     AND (p_m3_status IN ('awaiting_verification', 'verified') OR coalesce(p_has_paid_sub, false)) THEN
    RETURN 'fully_onboarded';
  END IF;

  IF coalesce(p_has_paid_sub, false) OR coalesce(p_has_pending_payment, false) THEN
    RETURN 'subscription_pending_or_active';
  END IF;

  IF coalesce(p_qualifying_products, 0) >= 6 OR p_m2_status IN ('awaiting_verification', 'verified') THEN
    RETURN 'six_products_completed';
  END IF;

  IF coalesce(p_qualifying_products, 0) > 0 THEN
    RETURN 'onboarding_products';
  END IF;

  IF coalesce(p_is_verified, false) OR p_m1_status = 'verified' THEN
    RETURN 'verified';
  END IF;

  IF p_verification_state IS NOT NULL THEN
    RETURN 'awaiting_verification';
  END IF;

  IF p_seller_status = 'active' THEN
    RETURN 'registered';
  END IF;

  RETURN 'attributed';
END;
$$;

-- Helper: generate an idempotent cash earning ONLY when marketer is active, contract is active & non-expired,
-- and an explicit enabled rule with configured non-null amount exists for that contract + milestone_type.
CREATE OR REPLACE FUNCTION public._generate_marketer_earning_for_milestone(
  p_milestone_id uuid,
  p_initial_status text DEFAULT 'pending_verification'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_ms public.marketer_milestones;
  v_ba public.marketer_business_attributions;
  v_mp public.marketer_profiles;
  v_contract public.marketer_contracts;
  v_rule public.marketer_compensation_rules;
  v_existing public.marketer_earnings;
  v_earning_id uuid;
  v_idemp text;
  v_status text;
BEGIN
  SELECT * INTO v_ms FROM public.marketer_milestones WHERE id = p_milestone_id FOR UPDATE;
  IF v_ms.id IS NULL THEN
    RETURN NULL;
  END IF;

  -- Reject or reverse cannot mint earning
  IF v_ms.status NOT IN ('awaiting_verification', 'verified') THEN
    RETURN NULL;
  END IF;

  -- Idempotency check by milestone_id
  SELECT * INTO v_existing FROM public.marketer_earnings WHERE milestone_id = v_ms.id;
  IF v_existing.id IS NOT NULL THEN
    RETURN v_existing.id;
  END IF;

  SELECT * INTO v_ba FROM public.marketer_business_attributions WHERE id = v_ms.business_attribution_id;
  IF v_ba.id IS NULL OR v_ba.attribution_state IN ('rejected', 'disputed') THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE id = v_ms.marketer_id;
  IF v_mp.id IS NULL OR v_mp.status <> 'active' THEN
    RETURN NULL;
  END IF;

  PERFORM public._sync_marketer_contract_expiry(v_mp.id);

  -- Prefer currently active non-expired contract; fall back to contract attached to milestone only if still active
  SELECT * INTO v_contract
  FROM public.marketer_contracts
  WHERE marketer_id = v_mp.id
    AND status = 'active'
    AND ends_at > now()
  ORDER BY period_number DESC
  LIMIT 1;

  IF v_contract.id IS NULL THEN
    PERFORM public._write_marketer_audit(
      NULL, 'system', 'earning_skipped_no_active_contract', 'marketer_milestones', v_ms.id, v_mp.id,
      jsonb_build_object('seller_id', v_ms.seller_id, 'milestone_type', v_ms.milestone_type)
    );
    RETURN NULL;
  END IF;

  -- Lookup explicit per-marketer rule for this contract & milestone; NEVER hardcode fallback payouts
  SELECT * INTO v_rule
  FROM public.marketer_compensation_rules
  WHERE contract_id = v_contract.id
    AND marketer_id = v_mp.id
    AND milestone_type = v_ms.milestone_type;

  IF v_rule.id IS NULL OR NOT v_rule.is_enabled OR v_rule.amount IS NULL OR v_rule.amount <= 0 THEN
    PERFORM public._write_marketer_audit(
      NULL, 'system', 'earning_skipped_unconfigured_rule', 'marketer_milestones', v_ms.id, v_mp.id,
      jsonb_build_object(
        'contract_id', v_contract.id,
        'milestone_type', v_ms.milestone_type,
        'rule_exists', v_rule.id IS NOT NULL,
        'is_enabled', coalesce(v_rule.is_enabled, false),
        'configured_amount', v_rule.amount
      )
    );
    RETURN NULL;
  END IF;

  v_status := CASE
    WHEN p_initial_status IN ('pending_verification', 'verified', 'awaiting_approval', 'approved', 'available')
      THEN p_initial_status
    ELSE 'pending_verification'
  END;

  v_idemp := 'mkt_earn:' || v_ms.seller_id::text || ':' || v_ms.milestone_type;

  INSERT INTO public.marketer_earnings (
    marketer_id, contract_id, business_attribution_id, milestone_id, seller_id,
    milestone_type, status, amount, currency_code, rule_id, rule_snapshot,
    evidence_snapshot, idempotency_key,
    available_at, approved_at
  ) VALUES (
    v_mp.id,
    v_contract.id,
    v_ba.id,
    v_ms.id,
    v_ms.seller_id,
    v_ms.milestone_type,
    v_status,
    v_rule.amount,
    v_rule.currency_code,
    v_rule.id,
    jsonb_build_object(
      'rule_id', v_rule.id,
      'contract_id', v_contract.id,
      'contract_period', v_contract.period_number,
      'milestone_type', v_rule.milestone_type,
      'amount', v_rule.amount,
      'currency_code', v_rule.currency_code,
      'captured_at', now()
    ),
    v_ms.evidence,
    v_idemp,
    CASE WHEN v_status = 'available' THEN now() ELSE NULL END,
    CASE WHEN v_status IN ('approved', 'available') THEN now() ELSE NULL END
  )
  ON CONFLICT (milestone_id) DO NOTHING
  RETURNING id INTO v_earning_id;

  IF v_earning_id IS NOT NULL THEN
    -- Bind milestone to the contract that generated the earning if not set yet
    UPDATE public.marketer_milestones
    SET contract_id = coalesce(contract_id, v_contract.id),
        updated_at = now()
    WHERE id = v_ms.id;

    PERFORM public._write_marketer_audit(
      NULL, 'system', 'earning_generated', 'marketer_earnings', v_earning_id, v_mp.id,
      jsonb_build_object(
        'seller_id', v_ms.seller_id,
        'milestone_type', v_ms.milestone_type,
        'amount', v_rule.amount,
        'currency_code', v_rule.currency_code,
        'status', v_status,
        'contract_id', v_contract.id
      )
    );

    PERFORM public._safe_notify_marketer(
      v_mp.user_id,
      'marketer_milestone_earning',
      'New marketer milestone recorded',
      'Milestone "' || replace(v_ms.milestone_type, '_', ' ') || '" recorded ' || v_rule.currency_code || ' ' || v_rule.amount || ' (' || replace(v_status, '_', ' ') || ').',
      'marketer_earning',
      v_earning_id,
      '/marketer',
      true,
      jsonb_build_object('earning_id', v_earning_id, 'milestone_type', v_ms.milestone_type, 'amount', v_rule.amount, 'currency_code', v_rule.currency_code, 'status', v_status),
      'mkt_earn_notif:' || v_earning_id
    );
  END IF;

  RETURN coalesce(v_earning_id, (SELECT id FROM public.marketer_earnings WHERE milestone_id = v_ms.id));
END;
$$;


-- 4. SERVER-AUTHORITATIVE ATTRIBUTION & MILESTONE EVALUATION ENGINE
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public._attach_marketer_business_for_seller(p_seller_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_seller public.sellers;
  v_profile public.profiles;
  v_ua public.marketer_user_attributions;
  v_mp public.marketer_profiles;
  v_contract public.marketer_contracts;
  v_ba public.marketer_business_attributions;
  v_existing_ref public.referral_attributions;
  v_norm_wa text;
  v_dup_seller_count int := 0;
  v_burst_count int := 0;
  v_ba_id uuid;
BEGIN
  IF p_seller_id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id;
  IF v_seller.id IS NULL THEN
    RETURN NULL;
  END IF;

  -- One marketer attribution per business enforced permanently
  SELECT * INTO v_ba FROM public.marketer_business_attributions WHERE seller_id = v_seller.id;
  IF v_ba.id IS NOT NULL THEN
    RETURN v_ba.id;
  END IF;

  SELECT * INTO v_ua
  FROM public.marketer_user_attributions
  WHERE user_id = v_seller.owner_id
    AND state = 'captured'
  FOR UPDATE;

  IF v_ua.id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE id = v_ua.marketer_id;
  IF v_mp.id IS NULL OR v_mp.status <> 'active' THEN
    UPDATE public.marketer_user_attributions
    SET state = 'blocked', blocked_reason = 'marketer_not_active', updated_at = now()
    WHERE id = v_ua.id;
    RETURN NULL;
  END IF;

  -- Self-acquisition block
  IF v_mp.user_id = v_seller.owner_id THEN
    UPDATE public.marketer_user_attributions
    SET state = 'blocked', blocked_reason = 'self_acquisition_forbidden', updated_at = now()
    WHERE id = v_ua.id;

    PERFORM public._flag_marketer_fraud(
      'self_acquisition', 'high', v_mp.id, NULL, v_seller.id, v_seller.owner_id,
      jsonb_build_object('reason', 'Marketer attempted to acquire own business account', 'code', v_ua.acquisition_code_used),
      'fraud:self:' || v_mp.id || ':' || v_seller.id
    );
    RETURN NULL;
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_seller.owner_id;

  -- Check if user also holds a separate ordinary referral attribution (audit conflict safely, never overwrite referral_attributions)
  SELECT * INTO v_existing_ref FROM public.referral_attributions WHERE referred_user_id = v_seller.owner_id;

  PERFORM public._sync_marketer_contract_expiry(v_mp.id);
  SELECT * INTO v_contract
  FROM public.marketer_contracts
  WHERE marketer_id = v_mp.id AND status = 'active' AND ends_at > now()
  ORDER BY period_number DESC
  LIMIT 1;

  INSERT INTO public.marketer_business_attributions (
    seller_id, owner_user_id, marketer_id, contract_id, acquisition_code_used,
    attribution_source, attribution_state, separate_referrer_user_id, attributed_at, locked_at
  ) VALUES (
    v_seller.id,
    v_seller.owner_id,
    v_mp.id,
    coalesce(v_contract.id, v_ua.contract_id),
    v_ua.acquisition_code_used,
    CASE WHEN v_ua.source = 'admin_assigned' THEN 'admin_assigned' WHEN v_ua.source = 'manual_code' THEN 'manual_code' ELSE 'link' END,
    'active',
    coalesce(v_ua.separate_referrer_user_id, v_existing_ref.referrer_user_id),
    now(),
    now()
  )
  ON CONFLICT (seller_id) DO NOTHING
  RETURNING id INTO v_ba_id;

  IF v_ba_id IS NULL THEN
    RETURN (SELECT id FROM public.marketer_business_attributions WHERE seller_id = v_seller.id);
  END IF;

  UPDATE public.marketer_user_attributions
  SET state = 'converted',
      converted_at = now(),
      separate_referrer_user_id = coalesce(separate_referrer_user_id, v_existing_ref.referrer_user_id),
      updated_at = now()
  WHERE id = v_ua.id;

  -- Initialize the 3 explicit milestone rows for CRM tracking
  INSERT INTO public.marketer_milestones (
    business_attribution_id, marketer_id, contract_id, seller_id,
    milestone_type, status, progress_count, threshold_count, idempotency_key
  ) VALUES
    (v_ba_id, v_mp.id, coalesce(v_contract.id, v_ua.contract_id), v_seller.id,
     'verified_registration', CASE WHEN v_seller.is_verified THEN 'verified' ELSE 'pending' END,
     CASE WHEN v_seller.is_verified THEN 1 ELSE 0 END, 1,
     'ms:' || v_seller.id || ':verified_registration'),
    (v_ba_id, v_mp.id, coalesce(v_contract.id, v_ua.contract_id), v_seller.id,
     'six_published_products', 'pending', 0, 6,
     'ms:' || v_seller.id || ':six_published_products'),
    (v_ba_id, v_mp.id, coalesce(v_contract.id, v_ua.contract_id), v_seller.id,
     'paid_subscription', 'pending', 0, 1,
     'ms:' || v_seller.id || ':paid_subscription')
  ON CONFLICT (seller_id, milestone_type) DO NOTHING;

  -- Shared phone / WhatsApp detection across marketer or other attributed businesses
  v_norm_wa := regexp_replace(coalesce(v_seller.whatsapp_e164, ''), '\D', '', 'g');
  IF length(v_norm_wa) >= 7 THEN
    SELECT count(*) INTO v_dup_seller_count
    FROM public.sellers s
    WHERE s.id <> v_seller.id
      AND regexp_replace(coalesce(s.whatsapp_e164, ''), '\D', '', 'g') = v_norm_wa;

    IF v_dup_seller_count >= 1 THEN
      PERFORM public._flag_marketer_fraud(
        'shared_phone_or_whatsapp', 'high', v_mp.id, v_ba_id, v_seller.id, v_seller.owner_id,
        jsonb_build_object('whatsapp_tail', right(v_norm_wa, 4), 'matching_sellers', v_dup_seller_count),
        'fraud:dup_wa:' || v_seller.id
      );
    END IF;
  END IF;

  -- Velocity burst detection (>= 10 businesses attributed in 1 hour)
  SELECT count(*) INTO v_burst_count
  FROM public.marketer_business_attributions
  WHERE marketer_id = v_mp.id
    AND attributed_at > now() - interval '1 hour';
  IF v_burst_count >= 10 THEN
    PERFORM public._flag_marketer_fraud(
      'velocity_burst', 'medium', v_mp.id, v_ba_id, v_seller.id, v_seller.owner_id,
      jsonb_build_object('hourly_count', v_burst_count),
      'fraud:burst:' || v_mp.id || ':' || to_char(date_trunc('hour', now()), 'YYYYMMDDHH24')
    );
  END IF;

  -- Referral overlap / multi-marketer claim audit flag (informational medium severity if ordinary referrer also existed)
  IF v_existing_ref.id IS NOT NULL THEN
    PERFORM public._flag_marketer_fraud(
      'multi_marketer_claim', 'medium', v_mp.id, v_ba_id, v_seller.id, v_seller.owner_id,
      jsonb_build_object('separate_referrer_user_id', v_existing_ref.referrer_user_id, 'referral_code_used', v_existing_ref.referral_code_used),
      'fraud:ref_overlap:' || v_seller.id
    );
  END IF;

  PERFORM public._write_marketer_audit(
    v_seller.owner_id, 'system', 'business_attributed', 'marketer_business_attributions', v_ba_id, v_mp.id,
    jsonb_build_object('seller_id', v_seller.id, 'source', v_ua.source, 'code', v_ua.acquisition_code_used)
  );

  PERFORM public._safe_notify_marketer(
    v_mp.user_id,
    'marketer_business_attributed',
    'New business attributed to your pipeline',
    'A new business showroom just registered via your acquisition code (' || coalesce(v_ua.acquisition_code_used, 'DIRECT') || ').',
    'marketer_business_attribution',
    v_ba_id,
    '/marketer',
    true,
    jsonb_build_object('seller_id', v_seller.id, 'business_attribution_id', v_ba_id),
    'mkt_biz_new:' || v_ba_id
  );

  RETURN v_ba_id;
END;
$$;

CREATE OR REPLACE FUNCTION public._evaluate_marketer_milestones_for_seller(p_seller_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_ba public.marketer_business_attributions;
  v_seller public.sellers;
  v_qualifying_count int := 0;
  v_distinct_titles int := 0;
  v_listing_ids uuid[];
  v_ms public.marketer_milestones;
  v_sub record;
  v_rep_titles boolean := false;
BEGIN
  IF p_seller_id IS NULL THEN
    RETURN;
  END IF;

  SELECT * INTO v_ba FROM public.marketer_business_attributions WHERE seller_id = p_seller_id;
  IF v_ba.id IS NULL OR v_ba.attribution_state IN ('rejected', 'disputed') THEN
    RETURN;
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id;
  IF v_seller.id IS NULL THEN
    RETURN;
  END IF;

  -- A. Milestone 1: Verified Business Registration (trusted seller verification decision)
  SELECT * INTO v_ms
  FROM public.marketer_milestones
  WHERE seller_id = p_seller_id AND milestone_type = 'verified_registration'
  FOR UPDATE;

  IF v_ms.id IS NOT NULL AND v_ms.status NOT IN ('verified', 'rejected', 'reversed') THEN
    IF v_seller.is_verified THEN
      UPDATE public.marketer_milestones
      SET status = 'verified',
          progress_count = 1,
          threshold_count = 1,
          source_entity_type = 'seller',
          source_entity_id = v_seller.id,
          achieved_at = coalesce(achieved_at, now()),
          verified_at = coalesce(verified_at, now()),
          evidence = jsonb_build_object('seller_id', v_seller.id, 'is_verified', true, 'verified_at', now()),
          updated_at = now()
      WHERE id = v_ms.id;

      PERFORM public._generate_marketer_earning_for_milestone(v_ms.id, 'awaiting_approval');
    ELSIF EXISTS (
      SELECT 1 FROM public.verification_requests vr
      WHERE vr.seller_id = p_seller_id
        AND coalesce(vr.workflow_state, vr.status::text) = 'pending'
    ) THEN
      UPDATE public.marketer_milestones
      SET status = 'awaiting_verification',
          progress_count = 0,
          updated_at = now()
      WHERE id = v_ms.id AND status = 'pending';
    END IF;
  END IF;

  -- B. Milestone 2: 6 Qualifying Published Products
  SELECT
    count(DISTINCT l.id),
    count(DISTINCT lower(btrim(l.title))),
    array_agg(l.id ORDER BY l.created_at ASC)
  INTO v_qualifying_count, v_distinct_titles, v_listing_ids
  FROM public.listings l
  WHERE l.seller_id = p_seller_id
    AND l.status = 'published'
    AND coalesce(l.amount, l.price_ngn, 0) > 0
    AND length(btrim(coalesce(l.title, ''))) >= 2
    AND EXISTS (
      SELECT 1 FROM public.listing_media lm
      JOIN public.media_assets ma ON ma.id = lm.media_id
      WHERE lm.listing_id = l.id
        AND lm.role = 'primary'
        AND ma.kind = 'image'
    );

  v_qualifying_count := coalesce(v_qualifying_count, 0);

  SELECT * INTO v_ms
  FROM public.marketer_milestones
  WHERE seller_id = p_seller_id AND milestone_type = 'six_published_products'
  FOR UPDATE;

  IF v_ms.id IS NOT NULL AND v_ms.status NOT IN ('verified', 'rejected', 'reversed') THEN
    IF v_seller.status = 'active' AND v_qualifying_count >= 6 THEN
      -- Fraud check for repetitive/test listings
      v_rep_titles := (coalesce(v_distinct_titles, 0) < 3)
        OR EXISTS (
          SELECT 1 FROM public.listings l2
          WHERE l2.seller_id = p_seller_id
            AND l2.status = 'published'
            AND lower(l2.title) ~ '^(test|sample|dummy|asdf|item\s*\d+)$'
        );

      IF v_rep_titles THEN
        PERFORM public._flag_marketer_fraud(
          'repetitive_test_listings', 'medium', v_ba.marketer_id, v_ba.id, p_seller_id, v_seller.owner_id,
          jsonb_build_object('qualifying_count', v_qualifying_count, 'distinct_titles', v_distinct_titles),
          'fraud:rep_list:' || p_seller_id
        );
      END IF;

      UPDATE public.marketer_milestones
      SET status = CASE WHEN v_ms.status = 'awaiting_verification' THEN 'awaiting_verification' ELSE 'awaiting_verification' END,
          progress_count = v_qualifying_count,
          threshold_count = 6,
          source_entity_type = 'listings_batch',
          source_entity_id = v_listing_ids[1],
          achieved_at = coalesce(achieved_at, now()),
          evidence = jsonb_build_object(
            'qualifying_count', v_qualifying_count,
            'distinct_titles', v_distinct_titles,
            'qualifying_listing_ids', coalesce(to_jsonb(v_listing_ids[1:6]), '[]'::jsonb),
            'repetitive_signal', v_rep_titles
          ),
          updated_at = now()
      WHERE id = v_ms.id;

      PERFORM public._generate_marketer_earning_for_milestone(
        v_ms.id,
        CASE WHEN v_rep_titles THEN 'pending_verification' ELSE 'pending_verification' END
      );
    ELSE
      UPDATE public.marketer_milestones
      SET status = CASE WHEN v_qualifying_count > 0 THEN 'in_progress' ELSE 'pending' END,
          progress_count = v_qualifying_count,
          threshold_count = 6,
          evidence = jsonb_build_object('qualifying_count', v_qualifying_count, 'distinct_titles', v_distinct_titles),
          updated_at = now()
      WHERE id = v_ms.id
        AND status IN ('pending', 'in_progress');
    END IF;
  END IF;

  -- C. Milestone 3: Confirmed Active Paid Subscription (first qualifying subscription only)
  SELECT ss.id AS sub_id, ss.plan_id, ss.starts_at, ss.expires_at,
         p.code AS plan_code, p.name AS plan_name, p.amount_monthly, p.currency_code
  INTO v_sub
  FROM public.seller_subscriptions ss
  JOIN public.plans p ON p.id = ss.plan_id
  WHERE ss.seller_id = p_seller_id
    AND ss.status = 'active'
    AND ss.expires_at > now()
    AND p.is_active = true
    AND p.is_default = false
    AND coalesce(p.amount_monthly, 0) > 0
  ORDER BY ss.starts_at ASC
  LIMIT 1;

  SELECT * INTO v_ms
  FROM public.marketer_milestones
  WHERE seller_id = p_seller_id AND milestone_type = 'paid_subscription'
  FOR UPDATE;

  IF v_ms.id IS NOT NULL AND v_ms.status NOT IN ('verified', 'rejected', 'reversed') AND v_sub.sub_id IS NOT NULL AND v_seller.status = 'active' THEN
    UPDATE public.marketer_milestones
    SET status = 'awaiting_verification',
        progress_count = 1,
        threshold_count = 1,
        source_entity_type = 'seller_subscription',
        source_entity_id = v_sub.sub_id,
        achieved_at = coalesce(achieved_at, now()),
        evidence = jsonb_build_object(
          'subscription_id', v_sub.sub_id,
          'plan_id', v_sub.plan_id,
          'plan_code', v_sub.plan_code,
          'plan_name', v_sub.plan_name,
          'amount_monthly', v_sub.amount_monthly,
          'currency_code', v_sub.currency_code,
          'starts_at', v_sub.starts_at,
          'expires_at', v_sub.expires_at
        ),
        updated_at = now()
    WHERE id = v_ms.id;

    PERFORM public._generate_marketer_earning_for_milestone(v_ms.id, 'pending_verification');
  END IF;
END;
$$;


-- 5. HOOKS INTO AUTH USER SIGNUP, SELLERS, VERIFICATION, LISTINGS & SUBSCRIPTIONS
-- ----------------------------------------------------------------------------

-- Update handle_new_user to preserve existing referral attribution AND support marketer_code safely
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_ref_code text;
  v_method text;
  v_mkt_code text;
  v_mp public.marketer_profiles;
  v_contract public.marketer_contracts;
  v_existing_ref_user uuid;
BEGIN
  INSERT INTO public.profiles (id, display_name)
  VALUES (
    NEW.id,
    coalesce(NEW.raw_user_meta_data->>'display_name', split_part(NEW.email, '@', 1))
  )
  ON CONFLICT (id) DO NOTHING;

  -- Preserve Phase 3 referral_code flow intact
  v_ref_code := btrim(coalesce(NEW.raw_user_meta_data->>'referral_code', ''));
  v_method := CASE WHEN NEW.raw_user_meta_data->>'referral_method' IN ('link', 'manual_code')
                   THEN NEW.raw_user_meta_data->>'referral_method'
                   ELSE 'link' END;

  IF v_ref_code <> '' THEN
    BEGIN
      PERFORM set_config('app.trusted_referral_engine', 'true', true);
      PERFORM public.commit_referral_attribution(NEW.id, v_ref_code, v_method, NULL, NULL);
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;

  -- Phase 5 marketer attribution capture (isolated from referral_attributions)
  v_mkt_code := upper(btrim(coalesce(NEW.raw_user_meta_data->>'marketer_code', '')));
  IF v_mkt_code <> '' THEN
    BEGIN
      SELECT * INTO v_mp
      FROM public.marketer_profiles
      WHERE upper(acquisition_code) = v_mkt_code
        AND status = 'active';

      IF v_mp.id IS NOT NULL AND v_mp.user_id <> NEW.id THEN
        PERFORM public._sync_marketer_contract_expiry(v_mp.id);
        SELECT * INTO v_contract
        FROM public.marketer_contracts
        WHERE marketer_id = v_mp.id AND status = 'active' AND ends_at > now()
        ORDER BY period_number DESC
        LIMIT 1;

        SELECT referrer_user_id INTO v_existing_ref_user
        FROM public.referral_attributions
        WHERE referred_user_id = NEW.id;

        INSERT INTO public.marketer_user_attributions (
          user_id, marketer_id, contract_id, acquisition_code_used, source, state, separate_referrer_user_id
        ) VALUES (
          NEW.id,
          v_mp.id,
          v_contract.id,
          v_mp.acquisition_code,
          CASE WHEN NEW.raw_user_meta_data->>'marketer_source' = 'manual_code' THEN 'manual_code' ELSE 'link' END,
          'captured',
          v_existing_ref_user
        )
        ON CONFLICT (user_id) DO NOTHING;
      END IF;
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.trg_marketer_on_seller_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    BEGIN
      PERFORM public._attach_marketer_business_for_seller(NEW.id);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;
  IF NEW.id IS NOT NULL THEN
    BEGIN
      PERFORM public._evaluate_marketer_milestones_for_seller(NEW.id);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS zzz_marketer_seller_sync ON public.sellers;
CREATE TRIGGER zzz_marketer_seller_sync
  AFTER INSERT OR UPDATE OF is_verified, status ON public.sellers
  FOR EACH ROW EXECUTE FUNCTION public.trg_marketer_on_seller_change();

CREATE OR REPLACE FUNCTION public.trg_marketer_on_verification_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NEW.seller_id IS NOT NULL THEN
    BEGIN
      PERFORM public._evaluate_marketer_milestones_for_seller(NEW.seller_id);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS zzz_marketer_verification_sync ON public.verification_requests;
CREATE TRIGGER zzz_marketer_verification_sync
  AFTER INSERT OR UPDATE OF workflow_state, status ON public.verification_requests
  FOR EACH ROW EXECUTE FUNCTION public.trg_marketer_on_verification_change();

CREATE OR REPLACE FUNCTION public.trg_marketer_on_listing_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_seller_id uuid;
BEGIN
  v_seller_id := coalesce(NEW.seller_id, OLD.seller_id);
  IF v_seller_id IS NOT NULL THEN
    BEGIN
      PERFORM public._evaluate_marketer_milestones_for_seller(v_seller_id);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;
  RETURN coalesce(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS zzz_marketer_listing_sync ON public.listings;
CREATE TRIGGER zzz_marketer_listing_sync
  AFTER INSERT OR UPDATE OR DELETE ON public.listings
  FOR EACH ROW EXECUTE FUNCTION public.trg_marketer_on_listing_change();

CREATE OR REPLACE FUNCTION public.trg_marketer_on_listing_media_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_listing_id uuid;
  v_seller_id uuid;
BEGIN
  v_listing_id := coalesce(NEW.listing_id, OLD.listing_id);
  IF v_listing_id IS NOT NULL THEN
    SELECT seller_id INTO v_seller_id FROM public.listings WHERE id = v_listing_id;
    IF v_seller_id IS NOT NULL THEN
      BEGIN
        PERFORM public._evaluate_marketer_milestones_for_seller(v_seller_id);
      EXCEPTION WHEN OTHERS THEN NULL;
      END;
    END IF;
  END IF;
  RETURN coalesce(NEW, OLD);
END;
$$;

DROP TRIGGER IF EXISTS zzz_marketer_listing_media_sync ON public.listing_media;
CREATE TRIGGER zzz_marketer_listing_media_sync
  AFTER INSERT OR UPDATE OR DELETE ON public.listing_media
  FOR EACH ROW EXECUTE FUNCTION public.trg_marketer_on_listing_media_change();

CREATE OR REPLACE FUNCTION public.trg_marketer_on_subscription_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_ba public.marketer_business_attributions;
  v_ms public.marketer_milestones;
  v_earn public.marketer_earnings;
BEGIN
  IF NEW.seller_id IS NOT NULL THEN
    BEGIN
      PERFORM public._evaluate_marketer_milestones_for_seller(NEW.seller_id);

      -- Rapid subscription cancellation fraud detection (cancelled within 72h of start on paid plan)
      IF TG_OP = 'UPDATE'
         AND OLD.status = 'active'
         AND NEW.status IN ('cancelled', 'expired')
         AND NEW.starts_at >= now() - interval '72 hours' THEN
        SELECT * INTO v_ba FROM public.marketer_business_attributions WHERE seller_id = NEW.seller_id;
        IF v_ba.id IS NOT NULL THEN
          PERFORM public._flag_marketer_fraud(
            'rapid_subscription_cancellation',
            'high',
            v_ba.marketer_id,
            v_ba.id,
            NEW.seller_id,
            NULL,
            jsonb_build_object(
              'subscription_id', NEW.id,
              'starts_at', NEW.starts_at,
              'ended_at', coalesce(NEW.ended_at, now()),
              'new_status', NEW.status,
              'change_reason', NEW.change_reason
            ),
            'fraud:rapid_cancel:' || NEW.id
          );

          -- Place unpaid paid_subscription earning back into pending_verification hold until admin clears it
          SELECT * INTO v_ms
          FROM public.marketer_milestones
          WHERE seller_id = NEW.seller_id AND milestone_type = 'paid_subscription';
          IF v_ms.id IS NOT NULL THEN
            SELECT * INTO v_earn
            FROM public.marketer_earnings
            WHERE milestone_id = v_ms.id
              AND status IN ('pending_verification', 'verified', 'awaiting_approval', 'approved', 'available');
            IF v_earn.id IS NOT NULL THEN
              UPDATE public.marketer_earnings
              SET status = 'pending_verification',
                  rejection_reason = 'Held for review due to rapid subscription cancellation'
              WHERE id = v_earn.id;
            END IF;
          END IF;
        END IF;
      END IF;
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS zzz_marketer_subscription_sync ON public.seller_subscriptions;
CREATE TRIGGER zzz_marketer_subscription_sync
  AFTER INSERT OR UPDATE ON public.seller_subscriptions
  FOR EACH ROW EXECUTE FUNCTION public.trg_marketer_on_subscription_change();


-- 6. PUBLIC & MARKETER RPCs
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.validate_marketer_code(p_code text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_clean text := upper(btrim(coalesce(p_code, '')));
  v_mp public.marketer_profiles;
  v_first_name text;
BEGIN
  IF v_clean = '' THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'EMPTY_CODE');
  END IF;

  SELECT * INTO v_mp
  FROM public.marketer_profiles
  WHERE upper(acquisition_code) = v_clean;

  IF v_mp.id IS NULL THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'NOT_FOUND');
  END IF;

  IF v_mp.status <> 'active' THEN
    RETURN jsonb_build_object('valid', false, 'reason', 'INACTIVE');
  END IF;

  SELECT split_part(coalesce(display_name, 'Partner'), ' ', 1)
  INTO v_first_name
  FROM public.profiles
  WHERE id = v_mp.user_id;

  RETURN jsonb_build_object(
    'valid', true,
    'acquisition_code', v_mp.acquisition_code,
    'marketer_label', coalesce(nullif(btrim(v_first_name), ''), 'Zitro Marketer')
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.record_marketer_link_visit(
  p_code text,
  p_landing_path text DEFAULT '/',
  p_session_key text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_clean text := upper(btrim(coalesce(p_code, '')));
  v_mp public.marketer_profiles;
  v_visit_id uuid;
BEGIN
  IF v_clean = '' THEN
    RETURN jsonb_build_object('recorded', false, 'reason', 'EMPTY_CODE');
  END IF;

  SELECT * INTO v_mp
  FROM public.marketer_profiles
  WHERE upper(acquisition_code) = v_clean
    AND status = 'active';

  IF v_mp.id IS NULL THEN
    RETURN jsonb_build_object('recorded', false, 'reason', 'NOT_ACTIVE');
  END IF;

  -- Simple dedup if same session hits repeatedly within 15 minutes
  IF p_session_key IS NOT NULL AND btrim(p_session_key) <> '' THEN
    IF EXISTS (
      SELECT 1 FROM public.marketer_link_visits
      WHERE marketer_id = v_mp.id
        AND visitor_session_key = left(btrim(p_session_key), 80)
        AND created_at > now() - interval '15 minutes'
    ) THEN
      RETURN jsonb_build_object('recorded', true, 'deduplicated', true, 'acquisition_code', v_mp.acquisition_code);
    END IF;
  END IF;

  INSERT INTO public.marketer_link_visits (
    marketer_id, acquisition_code, landing_path, visitor_session_key
  ) VALUES (
    v_mp.id,
    v_mp.acquisition_code,
    left(coalesce(p_landing_path, '/'), 160),
    nullif(left(btrim(coalesce(p_session_key, '')), 80), '')
  )
  RETURNING id INTO v_visit_id;

  RETURN jsonb_build_object(
    'recorded', true,
    'visit_id', v_visit_id,
    'acquisition_code', v_mp.acquisition_code
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.commit_marketer_user_attribution(
  p_code text,
  p_source text DEFAULT 'link',
  p_device_signal text DEFAULT NULL,
  p_network_signal text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_clean text := upper(btrim(coalesce(p_code, '')));
  v_mp public.marketer_profiles;
  v_profile public.profiles;
  v_existing_ua public.marketer_user_attributions;
  v_existing_ba public.marketer_business_attributions;
  v_contract public.marketer_contracts;
  v_existing_ref public.referral_attributions;
  v_ua_id uuid;
  v_seller public.sellers;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Sign in required to commit marketer attribution';
  END IF;

  IF v_clean = '' THEN
    RAISE EXCEPTION 'INVALID_MARKETER_CODE: Marketer code cannot be empty';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE upper(acquisition_code) = v_clean;
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'INVALID_MARKETER_CODE: Marketer acquisition code does not exist';
  END IF;

  IF v_mp.status <> 'active' THEN
    RAISE EXCEPTION 'MARKETER_INACTIVE: Marketer acquisition code is not active';
  END IF;

  -- Self-acquisition strictly forbidden
  IF v_mp.user_id = v_uid THEN
    PERFORM public._flag_marketer_fraud(
      'self_acquisition', 'high', v_mp.id, NULL, NULL, v_uid,
      jsonb_build_object('code', v_mp.acquisition_code),
      'fraud:self_user:' || v_mp.id || ':' || v_uid
    );
    RAISE EXCEPTION 'SELF_ACQUISITION_FORBIDDEN: A marketer cannot acquire their own account';
  END IF;

  SELECT * INTO v_existing_ba FROM public.marketer_business_attributions WHERE owner_user_id = v_uid;
  IF v_existing_ba.id IS NOT NULL THEN
    IF v_existing_ba.marketer_id = v_mp.id THEN
      RETURN jsonb_build_object('success', true, 'idempotent', true, 'business_attribution_id', v_existing_ba.id);
    ELSE
      PERFORM public._flag_marketer_fraud(
        'multi_marketer_claim', 'high', v_mp.id, v_existing_ba.id, v_existing_ba.seller_id, v_uid,
        jsonb_build_object('existing_marketer_id', v_existing_ba.marketer_id, 'attempted_marketer_id', v_mp.id),
        'fraud:multi_mkt:' || v_existing_ba.seller_id || ':' || v_mp.id
      );
      RAISE EXCEPTION 'ATTRIBUTION_LOCKED: Business is already attributed to an assigned marketer';
    END IF;
  END IF;

  SELECT * INTO v_existing_ua FROM public.marketer_user_attributions WHERE user_id = v_uid FOR UPDATE;
  IF v_existing_ua.id IS NOT NULL THEN
    IF v_existing_ua.marketer_id = v_mp.id THEN
      RETURN jsonb_build_object('success', true, 'idempotent', true, 'user_attribution_id', v_existing_ua.id);
    ELSE
      RAISE EXCEPTION 'ATTRIBUTION_LOCKED: Account is already attributed to a marketer';
    END IF;
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid;
  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_uid;

  -- Guard against pre-existing established accounts/businesses claiming attribution retroactively via link
  IF (v_profile.created_at IS NOT NULL AND v_profile.created_at < now() - interval '48 hours')
     OR v_seller.id IS NOT NULL THEN
    PERFORM public._flag_marketer_fraud(
      'pre_existing_business', 'high', v_mp.id, NULL, v_seller.id, v_uid,
      jsonb_build_object('profile_created_at', v_profile.created_at, 'has_seller', v_seller.id IS NOT NULL),
      'fraud:preexisting:' || v_uid || ':' || v_mp.id
    );
    RAISE EXCEPTION 'EXISTING_BUSINESS_NOT_ELIGIBLE: Pre-existing businesses cannot be retrospectively attributed via acquisition links';
  END IF;

  PERFORM public._sync_marketer_contract_expiry(v_mp.id);
  SELECT * INTO v_contract
  FROM public.marketer_contracts
  WHERE marketer_id = v_mp.id AND status = 'active' AND ends_at > now()
  ORDER BY period_number DESC
  LIMIT 1;

  SELECT * INTO v_existing_ref FROM public.referral_attributions WHERE referred_user_id = v_uid;

  INSERT INTO public.marketer_user_attributions (
    user_id, marketer_id, contract_id, acquisition_code_used, source, state,
    separate_referrer_user_id,
    device_signal_hash, network_signal_hash
  ) VALUES (
    v_uid,
    v_mp.id,
    v_contract.id,
    v_mp.acquisition_code,
    CASE WHEN p_source IN ('link', 'manual_code') THEN p_source ELSE 'link' END,
    'captured',
    v_existing_ref.referrer_user_id,
    CASE WHEN p_device_signal IS NOT NULL AND btrim(p_device_signal) <> '' THEN md5(btrim(p_device_signal)) ELSE NULL END,
    CASE WHEN p_network_signal IS NOT NULL AND btrim(p_network_signal) <> '' THEN md5(btrim(p_network_signal)) ELSE NULL END
  )
  RETURNING id INTO v_ua_id;

  RETURN jsonb_build_object(
    'success', true,
    'idempotent', false,
    'user_attribution_id', v_ua_id,
    'acquisition_code', v_mp.acquisition_code,
    'marketer_id', v_mp.id
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_my_marketer_access()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_mp public.marketer_profiles;
  v_contract public.marketer_contracts;
  v_is_admin boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('authenticated', false, 'is_marketer', false, 'is_admin', false);
  END IF;

  v_is_admin := coalesce(public.is_admin(), false);
  SELECT * INTO v_mp FROM public.marketer_profiles WHERE user_id = v_uid;

  IF v_mp.id IS NULL THEN
    RETURN jsonb_build_object(
      'authenticated', true,
      'is_marketer', false,
      'is_admin', v_is_admin
    );
  END IF;

  PERFORM public._sync_marketer_contract_expiry(v_mp.id);

  SELECT * INTO v_contract
  FROM public.marketer_contracts
  WHERE marketer_id = v_mp.id
  ORDER BY (status = 'active') DESC, period_number DESC
  LIMIT 1;

  RETURN jsonb_build_object(
    'authenticated', true,
    'is_marketer', true,
    'is_admin', v_is_admin,
    'marketer_id', v_mp.id,
    'status', v_mp.status,
    'acquisition_code', v_mp.acquisition_code,
    'contract_status', v_contract.status,
    'contract_ends_at', v_contract.ends_at
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_my_marketer_dashboard(
  p_contract_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_mp public.marketer_profiles;
  v_profile public.profiles;
  v_active_contract public.marketer_contracts;
  v_selected_contract public.marketer_contracts;
  v_summary jsonb;
  v_earnings_by_currency jsonb;
  v_rules jsonb;
  v_contracts jsonb;
  v_earnings jsonb;
  v_requests jsonb;
  v_payouts jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED: Please sign in';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE user_id = v_uid;
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Account is not assigned as a Zitro marketer';
  END IF;

  PERFORM public._sync_marketer_contract_expiry(v_mp.id);

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_uid;

  SELECT * INTO v_active_contract
  FROM public.marketer_contracts
  WHERE marketer_id = v_mp.id AND status = 'active'
  ORDER BY period_number DESC
  LIMIT 1;

  IF p_contract_id IS NOT NULL THEN
    SELECT * INTO v_selected_contract
    FROM public.marketer_contracts
    WHERE id = p_contract_id AND marketer_id = v_mp.id;
  ELSE
    SELECT * INTO v_selected_contract
    FROM public.marketer_contracts
    WHERE marketer_id = v_mp.id
    ORDER BY (status = 'active') DESC, period_number DESC
    LIMIT 1;
  END IF;

  -- Summary KPIs scoped to selected contract if provided, plus lifetime available/paid clarity
  SELECT jsonb_build_object(
    'link_visits', (
      SELECT count(*) FROM public.marketer_link_visits v
      WHERE v.marketer_id = v_mp.id
        AND (v_selected_contract.id IS NULL OR (v.created_at >= v_selected_contract.starts_at AND v.created_at <= v_selected_contract.ends_at))
    ),
    'total_businesses', (
      SELECT count(*) FROM public.marketer_business_attributions ba
      WHERE ba.marketer_id = v_mp.id
        AND (v_selected_contract.id IS NULL OR ba.contract_id = v_selected_contract.id)
    ),
    'lifetime_businesses', (
      SELECT count(*) FROM public.marketer_business_attributions ba
      WHERE ba.marketer_id = v_mp.id
    ),
    'verified_businesses', (
      SELECT count(*) FROM public.marketer_milestones ms
      WHERE ms.marketer_id = v_mp.id
        AND ms.milestone_type = 'verified_registration'
        AND ms.status = 'verified'
        AND (v_selected_contract.id IS NULL OR ms.contract_id = v_selected_contract.id)
    ),
    'six_products_completed', (
      SELECT count(*) FROM public.marketer_milestones ms
      WHERE ms.marketer_id = v_mp.id
        AND ms.milestone_type = 'six_published_products'
        AND ms.status IN ('awaiting_verification', 'verified')
        AND (v_selected_contract.id IS NULL OR ms.contract_id = v_selected_contract.id)
    ),
    'paid_subscriptions', (
      SELECT count(*) FROM public.marketer_milestones ms
      WHERE ms.marketer_id = v_mp.id
        AND ms.milestone_type = 'paid_subscription'
        AND ms.status IN ('awaiting_verification', 'verified')
        AND (v_selected_contract.id IS NULL OR ms.contract_id = v_selected_contract.id)
    ),
    'fully_onboarded_businesses', (
      SELECT count(*) FROM public.marketer_business_attributions ba
      JOIN public.sellers s ON s.id = ba.seller_id
      LEFT JOIN public.marketer_milestones m1 ON m1.seller_id = s.id AND m1.milestone_type = 'verified_registration'
      LEFT JOIN public.marketer_milestones m2 ON m2.seller_id = s.id AND m2.milestone_type = 'six_published_products'
      LEFT JOIN public.marketer_milestones m3 ON m3.seller_id = s.id AND m3.milestone_type = 'paid_subscription'
      WHERE ba.marketer_id = v_mp.id
        AND (v_selected_contract.id IS NULL OR ba.contract_id = v_selected_contract.id)
        AND m1.status = 'verified'
        AND m2.status IN ('awaiting_verification', 'verified')
        AND m3.status IN ('awaiting_verification', 'verified')
    )
  ) INTO v_summary;

  -- Currency-accurate financial totals (lifetime available can always be withdrawn cleanly; also report period totals)
  SELECT coalesce(jsonb_agg(row_to_json(t)), '[]'::jsonb)
  INTO v_earnings_by_currency
  FROM (
    SELECT
      e.currency_code,
      coalesce(sum(CASE WHEN e.status NOT IN ('rejected', 'reversed') AND (v_selected_contract.id IS NULL OR e.contract_id = v_selected_contract.id) THEN e.amount ELSE 0 END), 0) AS period_total_earned,
      coalesce(sum(CASE WHEN e.status NOT IN ('rejected', 'reversed') THEN e.amount ELSE 0 END), 0) AS total_earned,
      coalesce(sum(CASE WHEN e.status IN ('pending_verification', 'verified', 'awaiting_approval', 'approved') THEN e.amount ELSE 0 END), 0) AS pending_earnings,
      coalesce(sum(CASE WHEN e.status = 'available' THEN e.amount ELSE 0 END), 0) AS available_for_payout,
      coalesce(sum(CASE WHEN e.status = 'payment_requested' THEN e.amount ELSE 0 END), 0) AS requested_earnings,
      coalesce(sum(CASE WHEN e.status = 'paid' THEN e.amount ELSE 0 END), 0) AS paid_out
    FROM public.marketer_earnings e
    WHERE e.marketer_id = v_mp.id
    GROUP BY e.currency_code
    ORDER BY e.currency_code
  ) t;

  SELECT coalesce(jsonb_agg(row_to_json(r) ORDER BY r.milestone_type), '[]'::jsonb)
  INTO v_rules
  FROM (
    SELECT id, contract_id, milestone_type, amount, currency_code, is_enabled, notes, updated_at
    FROM public.marketer_compensation_rules
    WHERE contract_id = v_selected_contract.id
      AND marketer_id = v_mp.id
  ) r;

  SELECT coalesce(jsonb_agg(row_to_json(c) ORDER BY c.period_number DESC), '[]'::jsonb)
  INTO v_contracts
  FROM (
    SELECT
      mc.*,
      (SELECT count(*) FROM public.marketer_business_attributions ba WHERE ba.contract_id = mc.id) AS acquired_count,
      (SELECT coalesce(sum(me.amount), 0) FROM public.marketer_earnings me WHERE me.contract_id = mc.id AND me.status NOT IN ('rejected', 'reversed')) AS total_earned,
      (SELECT coalesce(jsonb_agg(jsonb_build_object(
        'milestone_type', cr.milestone_type,
        'amount', cr.amount,
        'currency_code', cr.currency_code,
        'is_enabled', cr.is_enabled
      ) ORDER BY cr.milestone_type), '[]'::jsonb)
      FROM public.marketer_compensation_rules cr WHERE cr.contract_id = mc.id) AS rules
    FROM public.marketer_contracts mc
    WHERE mc.marketer_id = v_mp.id
  ) c;

  SELECT coalesce(jsonb_agg(row_to_json(e) ORDER BY e.created_at DESC), '[]'::jsonb)
  INTO v_earnings
  FROM (
    SELECT
      me.id, me.contract_id, me.business_attribution_id, me.milestone_id, me.seller_id,
      me.milestone_type, me.status, me.amount, me.currency_code, me.rule_snapshot,
      me.payment_request_id, me.approved_at, me.available_at, me.paid_at,
      me.rejection_reason, me.reversal_reason, me.created_at,
      coalesce(sf.display_name, 'Business #' || left(me.seller_id::text, 8)) AS business_name,
      sf.slug AS business_slug
    FROM public.marketer_earnings me
    LEFT JOIN public.storefronts sf ON sf.seller_id = me.seller_id
    WHERE me.marketer_id = v_mp.id
      AND (p_contract_id IS NULL OR me.contract_id = p_contract_id)
    LIMIT 150
  ) e;

  SELECT coalesce(jsonb_agg(row_to_json(pr) ORDER BY pr.created_at DESC), '[]'::jsonb)
  INTO v_requests
  FROM (
    SELECT
      r.id, r.contract_id, r.amount, r.currency_code, r.status,
      coalesce(array_length(r.earning_ids, 1), 0) AS earning_count,
      r.payout_destination_snapshot, r.marketer_note, r.admin_note,
      r.reviewed_at, r.paid_at, r.created_at,
      p.payment_reference AS payout_reference, p.payment_method AS payout_method
    FROM public.marketer_payment_requests r
    LEFT JOIN public.marketer_payouts p ON p.payment_request_id = r.id
    WHERE r.marketer_id = v_mp.id
    LIMIT 50
  ) pr;

  SELECT coalesce(jsonb_agg(row_to_json(po) ORDER BY po.paid_at DESC), '[]'::jsonb)
  INTO v_payouts
  FROM (
    SELECT id, payment_request_id, amount, currency_code, payment_reference, payment_method, paid_at, note
    FROM public.marketer_payouts
    WHERE marketer_id = v_mp.id
    LIMIT 50
  ) po;

  RETURN jsonb_build_object(
    'profile', jsonb_build_object(
      'id', v_mp.id,
      'user_id', v_mp.user_id,
      'display_name', v_profile.display_name,
      'status', v_mp.status,
      'acquisition_code', v_mp.acquisition_code,
      'assigned_at', v_mp.assigned_at,
      'suspended_at', v_mp.suspended_at,
      'suspension_reason', v_mp.suspension_reason,
      'preferred_currency', v_mp.preferred_currency,
      'payout_method', v_mp.payout_method,
      'payout_bank_name', v_mp.payout_bank_name,
      'payout_account_name', v_mp.payout_account_name,
      'payout_account_number', v_mp.payout_account_number
    ),
    'active_contract', CASE WHEN v_active_contract.id IS NOT NULL THEN row_to_json(v_active_contract)::jsonb ELSE NULL END,
    'selected_contract', CASE WHEN v_selected_contract.id IS NOT NULL THEN row_to_json(v_selected_contract)::jsonb ELSE NULL END,
    'summary', v_summary,
    'earnings_by_currency', v_earnings_by_currency,
    'compensation_rules', v_rules,
    'contracts', v_contracts,
    'earnings', v_earnings,
    'payment_requests', v_requests,
    'payouts', v_payouts
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.list_my_marketer_businesses(
  p_search text DEFAULT NULL,
  p_stage text DEFAULT NULL,
  p_verification_status text DEFAULT NULL,
  p_milestone_status text DEFAULT NULL,
  p_subscription_status text DEFAULT NULL,
  p_contract_id uuid DEFAULT NULL,
  p_sort text DEFAULT 'newest',
  p_page int DEFAULT 1,
  p_page_size int DEFAULT 20
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_mp public.marketer_profiles;
  v_limit int := least(greatest(coalesce(p_page_size, 20), 1), 100);
  v_offset int := (greatest(coalesce(p_page, 1), 1) - 1) * v_limit;
  v_clean_search text := nullif(lower(btrim(coalesce(p_search, ''))), '');
  v_total int := 0;
  v_items jsonb := '[]'::jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE user_id = v_uid;
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Assigned marketer profile required';
  END IF;

  WITH base AS (
    SELECT
      ba.id AS business_attribution_id,
      ba.seller_id,
      ba.owner_user_id,
      ba.contract_id,
      ba.acquisition_code_used,
      ba.attribution_source,
      ba.attribution_state,
      ba.attributed_at,
      s.mode AS seller_mode,
      s.status AS seller_status,
      s.is_verified,
      s.city_id,
      coalesce(sf.display_name, pr.display_name, 'Business #' || left(s.id::text, 8)) AS business_name,
      sf.slug AS storefront_slug,
      sf.identity_type,
      coalesce(sf.city, '') AS city,
      coalesce(sf.state, '') AS state,
      pr.display_name AS owner_name,
      -- Masked contact privacy hint only
      CASE
        WHEN s.whatsapp_e164 IS NOT NULL AND length(s.whatsapp_e164) >= 4
        THEN repeat('*', greatest(length(s.whatsapp_e164) - 4, 3)) || right(s.whatsapp_e164, 4)
        ELSE NULL
      END AS contact_masked,
      (
        SELECT coalesce(vr.workflow_state, vr.status::text)
        FROM public.verification_requests vr
        WHERE vr.seller_id = s.id
        ORDER BY vr.created_at DESC
        LIMIT 1
      ) AS latest_verification_state,
      coalesce((
        SELECT count(DISTINCT l.id)::int
        FROM public.listings l
        WHERE l.seller_id = s.id
          AND l.status = 'published'
          AND coalesce(l.amount, l.price_ngn, 0) > 0
          AND length(btrim(coalesce(l.title, ''))) >= 2
          AND EXISTS (
            SELECT 1 FROM public.listing_media lm
            JOIN public.media_assets ma ON ma.id = lm.media_id
            WHERE lm.listing_id = l.id AND lm.role = 'primary' AND ma.kind = 'image'
          )
      ), 0) AS qualifying_products_count,
      coalesce((
        SELECT count(*)::int FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published'
      ), 0) AS total_published_products,
      (
        SELECT p.name
        FROM public.seller_subscriptions ss
        JOIN public.plans p ON p.id = ss.plan_id
        WHERE ss.seller_id = s.id AND ss.status = 'active' AND ss.expires_at > now()
        ORDER BY ss.created_at DESC
        LIMIT 1
      ) AS current_plan_name,
      EXISTS (
        SELECT 1
        FROM public.seller_subscriptions ss
        JOIN public.plans p ON p.id = ss.plan_id
        WHERE ss.seller_id = s.id
          AND ss.status = 'active'
          AND ss.expires_at > now()
          AND p.is_default = false
          AND coalesce(p.amount_monthly, 0) > 0
      ) AS has_active_paid_subscription,
      EXISTS (
        SELECT 1
        FROM public.payment_submissions ps
        WHERE ps.seller_id = s.id AND ps.status::text IN ('pending', 'submitted', 'under_review')
      ) AS has_pending_subscription_payment,
      coalesce(m1.status, 'pending') AS m1_status,
      coalesce(m2.status, 'pending') AS m2_status,
      coalesce(m3.status, 'pending') AS m3_status,
      coalesce(e1.amount, 0) + coalesce(e2.amount, 0) + coalesce(e3.amount, 0) AS total_earning_amount,
      coalesce(e1.currency_code, e2.currency_code, e3.currency_code, mc.currency_code, v_mp.preferred_currency) AS earning_currency_code,
      coalesce(greatest(ba.attributed_at, m1.updated_at, m2.updated_at, m3.updated_at), ba.attributed_at) AS last_activity_at
    FROM public.marketer_business_attributions ba
    JOIN public.sellers s ON s.id = ba.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.profiles pr ON pr.id = ba.owner_user_id
    LEFT JOIN public.marketer_contracts mc ON mc.id = ba.contract_id
    LEFT JOIN public.marketer_milestones m1 ON m1.seller_id = s.id AND m1.milestone_type = 'verified_registration'
    LEFT JOIN public.marketer_milestones m2 ON m2.seller_id = s.id AND m2.milestone_type = 'six_published_products'
    LEFT JOIN public.marketer_milestones m3 ON m3.seller_id = s.id AND m3.milestone_type = 'paid_subscription'
    LEFT JOIN public.marketer_earnings e1 ON e1.milestone_id = m1.id AND e1.status NOT IN ('rejected', 'reversed')
    LEFT JOIN public.marketer_earnings e2 ON e2.milestone_id = m2.id AND e2.status NOT IN ('rejected', 'reversed')
    LEFT JOIN public.marketer_earnings e3 ON e3.milestone_id = m3.id AND e3.status NOT IN ('rejected', 'reversed')
    WHERE ba.marketer_id = v_mp.id
      AND (p_contract_id IS NULL OR ba.contract_id = p_contract_id)
  ),
  staged AS (
    SELECT
      *,
      public.derive_marketer_business_stage(
        seller_status::text,
        attribution_state,
        is_verified,
        latest_verification_state,
        qualifying_products_count,
        has_active_paid_subscription,
        has_pending_subscription_payment,
        m1_status,
        m2_status,
        m3_status
      ) AS onboarding_stage
    FROM base
  ),
  filtered AS (
    SELECT *
    FROM staged
    WHERE (
      v_clean_search IS NULL
      OR lower(business_name) LIKE '%' || v_clean_search || '%'
      OR lower(coalesce(owner_name, '')) LIKE '%' || v_clean_search || '%'
      OR lower(coalesce(storefront_slug, '')) LIKE '%' || v_clean_search || '%'
      OR lower(coalesce(acquisition_code_used, '')) LIKE '%' || v_clean_search || '%'
    )
    AND (p_stage IS NULL OR p_stage = '' OR onboarding_stage = p_stage)
    AND (
      p_verification_status IS NULL OR p_verification_status = ''
      OR (p_verification_status = 'verified' AND is_verified = true)
      OR (p_verification_status = 'unverified' AND is_verified = false)
      OR latest_verification_state = p_verification_status
    )
    AND (
      p_milestone_status IS NULL OR p_milestone_status = ''
      OR (p_milestone_status = 'all_verified' AND m1_status = 'verified' AND m2_status IN ('awaiting_verification','verified') AND m3_status IN ('awaiting_verification','verified'))
      OR (p_milestone_status = 'six_products_done' AND qualifying_products_count >= 6)
      OR (p_milestone_status = 'needs_products' AND qualifying_products_count < 6)
    )
    AND (
      p_subscription_status IS NULL OR p_subscription_status = ''
      OR (p_subscription_status = 'paid' AND has_active_paid_subscription = true)
      OR (p_subscription_status = 'pending' AND has_pending_subscription_payment = true)
      OR (p_subscription_status = 'free' AND has_active_paid_subscription = false)
    )
  )
  SELECT
    (SELECT count(*)::int FROM filtered),
    coalesce((
      SELECT jsonb_agg(row_to_json(p))
      FROM (
        SELECT *
        FROM filtered
        ORDER BY
          CASE WHEN p_sort = 'oldest' THEN attributed_at END ASC NULLS LAST,
          CASE WHEN p_sort = 'highest_progress' THEN (qualifying_products_count + CASE WHEN is_verified THEN 10 ELSE 0 END + CASE WHEN has_active_paid_subscription THEN 20 ELSE 0 END) END DESC NULLS LAST,
          CASE WHEN p_sort = 'highest_earnings' THEN total_earning_amount END DESC NULLS LAST,
          CASE WHEN p_sort = 'recent_activity' THEN last_activity_at END DESC NULLS LAST,
          attributed_at DESC
        LIMIT v_limit OFFSET v_offset
      ) p
    ), '[]'::jsonb)
  INTO v_total, v_items;

  RETURN jsonb_build_object(
    'total', v_total,
    'page', greatest(coalesce(p_page, 1), 1),
    'page_size', v_limit,
    'items', v_items
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_my_marketer_business_detail(p_business_attribution_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_mp public.marketer_profiles;
  v_ba public.marketer_business_attributions;
  v_seller public.sellers;
  v_sf public.storefronts;
  v_profile public.profiles;
  v_qualifying int := 0;
  v_milestones jsonb;
  v_earnings jsonb;
  v_notes jsonb;
  v_timeline jsonb;
  v_sub jsonb;
  v_verif jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE user_id = v_uid;
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'ACCESS_DENIED';
  END IF;

  SELECT * INTO v_ba
  FROM public.marketer_business_attributions
  WHERE id = p_business_attribution_id AND marketer_id = v_mp.id;

  IF v_ba.id IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND_OR_FORBIDDEN: Business does not belong to your marketer pipeline';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = v_ba.seller_id;
  SELECT * INTO v_sf FROM public.storefronts WHERE seller_id = v_ba.seller_id;
  SELECT * INTO v_profile FROM public.profiles WHERE id = v_ba.owner_user_id;

  SELECT count(DISTINCT l.id)::int INTO v_qualifying
  FROM public.listings l
  WHERE l.seller_id = v_seller.id
    AND l.status = 'published'
    AND coalesce(l.amount, l.price_ngn, 0) > 0
    AND length(btrim(coalesce(l.title, ''))) >= 2
    AND EXISTS (
      SELECT 1 FROM public.listing_media lm
      JOIN public.media_assets ma ON ma.id = lm.media_id
      WHERE lm.listing_id = l.id AND lm.role = 'primary' AND ma.kind = 'image'
    );

  SELECT row_to_json(v)::jsonb INTO v_verif
  FROM (
    SELECT workflow_state, status::text AS legacy_status, review_note, reviewed_at, created_at
    FROM public.verification_requests
    WHERE seller_id = v_seller.id
    ORDER BY created_at DESC
    LIMIT 1
  ) v;

  SELECT row_to_json(s)::jsonb INTO v_sub
  FROM (
    SELECT ss.id, ss.status::text, ss.starts_at, ss.expires_at, ss.change_reason,
           p.code AS plan_code, p.name AS plan_name, p.amount_monthly, p.currency_code, p.is_default
    FROM public.seller_subscriptions ss
    JOIN public.plans p ON p.id = ss.plan_id
    WHERE ss.seller_id = v_seller.id
    ORDER BY ss.created_at DESC
    LIMIT 1
  ) s;

  SELECT coalesce(jsonb_agg(row_to_json(m) ORDER BY
    CASE m.milestone_type WHEN 'verified_registration' THEN 1 WHEN 'six_published_products' THEN 2 ELSE 3 END
  ), '[]'::jsonb)
  INTO v_milestones
  FROM public.marketer_milestones m
  WHERE m.business_attribution_id = v_ba.id;

  SELECT coalesce(jsonb_agg(row_to_json(e) ORDER BY e.created_at DESC), '[]'::jsonb)
  INTO v_earnings
  FROM public.marketer_earnings e
  WHERE e.business_attribution_id = v_ba.id;

  -- STRICT: Marketer can only read notes shared with marketer, NEVER admin_internal notes or private fraud flags!
  SELECT coalesce(jsonb_agg(row_to_json(n) ORDER BY n.created_at DESC), '[]'::jsonb)
  INTO v_notes
  FROM (
    SELECT n.id, n.author_role, n.note, n.created_at, pr.display_name AS author_name
    FROM public.marketer_crm_notes n
    LEFT JOIN public.profiles pr ON pr.id = n.author_user_id
    WHERE n.business_attribution_id = v_ba.id
      AND n.visibility = 'shared_with_marketer'
  ) n;

  SELECT coalesce(jsonb_agg(row_to_json(ev) ORDER BY ev.occurred_at DESC), '[]'::jsonb)
  INTO v_timeline
  FROM (
    SELECT 'attribution_created' AS event_type, v_ba.attributed_at AS occurred_at,
           'Business attached via code ' || coalesce(v_ba.acquisition_code_used, 'DIRECT') AS summary
    UNION ALL
    SELECT 'milestone_' || m.milestone_type, coalesce(m.verified_at, m.achieved_at, m.updated_at),
           replace(m.milestone_type, '_', ' ') || ' — ' || replace(m.status, '_', ' ') || ' (' || m.progress_count || '/' || m.threshold_count || ')'
    FROM public.marketer_milestones m
    WHERE m.business_attribution_id = v_ba.id
  ) ev;

  RETURN jsonb_build_object(
    'business', jsonb_build_object(
      'business_attribution_id', v_ba.id,
      'seller_id', v_seller.id,
      'contract_id', v_ba.contract_id,
      'business_name', coalesce(v_sf.display_name, v_profile.display_name, 'Business #' || left(v_seller.id::text, 8)),
      'slug', v_sf.slug,
      'owner_name', v_profile.display_name,
      'seller_mode', v_seller.mode,
      'seller_status', v_seller.status,
      'is_verified', v_seller.is_verified,
      'city', v_sf.city,
      'state', v_sf.state,
      'attributed_at', v_ba.attributed_at,
      'attribution_source', v_ba.attribution_source,
      'attribution_state', v_ba.attribution_state,
      'qualifying_products_count', coalesce(v_qualifying, 0),
      'total_listings_count', (SELECT count(*)::int FROM public.listings l WHERE l.seller_id = v_seller.id),
      'published_listings_count', (SELECT count(*)::int FROM public.listings l WHERE l.seller_id = v_seller.id AND l.status = 'published'),
      'draft_listings_count', (SELECT count(*)::int FROM public.listings l WHERE l.seller_id = v_seller.id AND l.status = 'draft')
    ),
    'verification', v_verif,
    'subscription', v_sub,
    'milestones', v_milestones,
    'earnings', v_earnings,
    'notes', v_notes,
    'timeline', v_timeline
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.add_my_marketer_business_note(
  p_business_attribution_id uuid,
  p_note text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_mp public.marketer_profiles;
  v_ba public.marketer_business_attributions;
  v_clean text := btrim(coalesce(p_note, ''));
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;
  IF length(v_clean) < 1 THEN
    RAISE EXCEPTION 'INVALID_NOTE: Note cannot be empty';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE user_id = v_uid AND status = 'active';
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Active marketer profile required';
  END IF;

  SELECT * INTO v_ba FROM public.marketer_business_attributions WHERE id = p_business_attribution_id AND marketer_id = v_mp.id;
  IF v_ba.id IS NULL THEN
    RAISE EXCEPTION 'NOT_FOUND_OR_FORBIDDEN';
  END IF;

  INSERT INTO public.marketer_crm_notes (
    business_attribution_id, marketer_id, author_user_id, author_role, visibility, note
  ) VALUES (
    v_ba.id, v_mp.id, v_uid, 'marketer', 'shared_with_marketer', left(v_clean, 1500)
  ) RETURNING id INTO v_id;

  PERFORM public._write_marketer_audit(
    v_uid, 'marketer', 'crm_note_added', 'marketer_crm_notes', v_id, v_mp.id,
    jsonb_build_object('business_attribution_id', v_ba.id)
  );

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.update_my_marketer_payout_details(
  p_payout_method text,
  p_bank_name text,
  p_account_name text,
  p_account_number text,
  p_preferred_currency text DEFAULT 'NGN'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_mp public.marketer_profiles;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE user_id = v_uid FOR UPDATE;
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Marketer profile not found';
  END IF;

  IF p_payout_method NOT IN ('bank_transfer', 'mobile_money', 'other') THEN
    RAISE EXCEPTION 'INVALID_PAYOUT_METHOD';
  END IF;

  IF length(btrim(coalesce(p_bank_name, ''))) < 2
     OR length(btrim(coalesce(p_account_name, ''))) < 2
     OR length(btrim(coalesce(p_account_number, ''))) < 4 THEN
    RAISE EXCEPTION 'INVALID_PAYOUT_DESTINATION: Complete payout destination details are required';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.currencies WHERE code = p_preferred_currency) THEN
    RAISE EXCEPTION 'INVALID_CURRENCY';
  END IF;

  UPDATE public.marketer_profiles
  SET payout_method = p_payout_method,
      payout_bank_name = left(btrim(p_bank_name), 120),
      payout_account_name = left(btrim(p_account_name), 120),
      payout_account_number = left(btrim(p_account_number), 60),
      preferred_currency = p_preferred_currency,
      updated_at = now()
  WHERE id = v_mp.id;

  PERFORM public._write_marketer_audit(
    v_uid, 'marketer', 'payout_details_updated', 'marketer_profiles', v_mp.id, v_mp.id,
    jsonb_build_object('payout_method', p_payout_method, 'bank_name', left(btrim(p_bank_name), 120))
  );

  RETURN jsonb_build_object('success', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.request_marketer_payout(
  p_currency_code text DEFAULT NULL,
  p_marketer_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_mp public.marketer_profiles;
  v_currency text;
  v_earning_ids uuid[];
  v_total numeric(14,2) := 0;
  v_req_id uuid;
  v_contract_id uuid;
  v_admin record;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'AUTH_REQUIRED';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE user_id = v_uid FOR UPDATE;
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Assigned marketer profile required';
  END IF;

  IF v_mp.status <> 'active' THEN
    RAISE EXCEPTION 'MARKETER_NOT_ACTIVE: Payout requests are disabled while your marketer status is %', v_mp.status;
  END IF;

  IF v_mp.payout_method IS NULL OR btrim(coalesce(v_mp.payout_account_number, '')) = '' THEN
    RAISE EXCEPTION 'PAYOUT_DESTINATION_REQUIRED: Save your bank or payout destination before requesting payment';
  END IF;

  -- Resolve currency cleanly (use explicit param or first currency with available earnings)
  IF p_currency_code IS NOT NULL AND btrim(p_currency_code) <> '' THEN
    v_currency := upper(btrim(p_currency_code));
  ELSE
    SELECT currency_code INTO v_currency
    FROM public.marketer_earnings
    WHERE marketer_id = v_mp.id AND status = 'available'
    ORDER BY (currency_code = v_mp.preferred_currency) DESC, created_at ASC
    LIMIT 1;
  END IF;

  IF v_currency IS NULL THEN
    RAISE EXCEPTION 'NO_AVAILABLE_EARNINGS: There are no available earnings ready for payout request';
  END IF;

  -- Lock eligible available earnings rows to eliminate concurrent double-request race conditions
  SELECT
    array_agg(id ORDER BY created_at ASC),
    coalesce(sum(amount), 0),
    (array_agg(contract_id ORDER BY created_at DESC))[1]
  INTO v_earning_ids, v_total, v_contract_id
  FROM (
    SELECT id, amount, contract_id, created_at
    FROM public.marketer_earnings
    WHERE marketer_id = v_mp.id
      AND status = 'available'
      AND currency_code = v_currency
      AND payment_request_id IS NULL
    FOR UPDATE
  ) locked;

  IF v_earning_ids IS NULL OR coalesce(array_length(v_earning_ids, 1), 0) = 0 OR v_total <= 0 THEN
    RAISE EXCEPTION 'NO_AVAILABLE_EARNINGS: No available % balance to request', v_currency;
  END IF;

  INSERT INTO public.marketer_payment_requests (
    marketer_id, contract_id, amount, currency_code, status, earning_ids,
    payout_destination_snapshot, marketer_note
  ) VALUES (
    v_mp.id,
    v_contract_id,
    v_total,
    v_currency,
    'requested',
    v_earning_ids,
    jsonb_build_object(
      'payout_method', v_mp.payout_method,
      'bank_name', v_mp.payout_bank_name,
      'account_name', v_mp.payout_account_name,
      'account_number', v_mp.payout_account_number
    ),
    nullif(left(btrim(coalesce(p_marketer_note, '')), 500), '')
  )
  RETURNING id INTO v_req_id;

  -- Bind all reserved earnings atomically to this request
  UPDATE public.marketer_earnings
  SET status = 'payment_requested',
      payment_request_id = v_req_id
  WHERE id = ANY(v_earning_ids);

  PERFORM public._write_marketer_audit(
    v_uid, 'marketer', 'payment_requested', 'marketer_payment_requests', v_req_id, v_mp.id,
    jsonb_build_object('amount', v_total, 'currency_code', v_currency, 'earning_count', array_length(v_earning_ids, 1))
  );

  FOR v_admin IN SELECT user_id FROM public.user_roles WHERE role = 'admin'
  LOOP
    PERFORM public._safe_notify_marketer(
      v_admin.user_id,
      'marketer_payout_requested',
      'New marketer payout request',
      'A marketer requested payout of ' || v_currency || ' ' || v_total || '.',
      'marketer_payment_request',
      v_req_id,
      '/admin/marketers',
      true,
      jsonb_build_object('payment_request_id', v_req_id, 'amount', v_total, 'currency_code', v_currency),
      'adm_pay_req:' || v_req_id || ':' || v_admin.user_id
    );
  END LOOP;

  RETURN jsonb_build_object(
    'success', true,
    'payment_request_id', v_req_id,
    'amount', v_total,
    'currency_code', v_currency,
    'earning_count', array_length(v_earning_ids, 1)
  );
END;
$$;


-- 7. ADMIN COMMAND CENTER RPCs (EVERY FUNCTION CHECKS public.is_admin())
-- ----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.admin_search_accounts_for_marketer(
  p_search text DEFAULT NULL,
  p_limit int DEFAULT 25
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_clean text := nullif(lower(btrim(coalesce(p_search, ''))), '');
  v_lim int := least(greatest(coalesce(p_limit, 25), 1), 100);
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  RETURN coalesce((
    SELECT jsonb_agg(row_to_json(u))
    FROM (
      SELECT
        pr.id AS user_id,
        pr.display_name,
        au.email,
        pr.phone,
        pr.created_at,
        mp.id AS existing_marketer_id,
        mp.status AS existing_marketer_status,
        mp.acquisition_code AS existing_acquisition_code
      FROM public.profiles pr
      JOIN auth.users au ON au.id = pr.id
      LEFT JOIN public.marketer_profiles mp ON mp.user_id = pr.id
      WHERE (
        v_clean IS NULL
        OR lower(coalesce(pr.display_name, '')) LIKE '%' || v_clean || '%'
        OR lower(coalesce(au.email, '')) LIKE '%' || v_clean || '%'
        OR lower(coalesce(pr.phone, '')) LIKE '%' || v_clean || '%'
      )
      ORDER BY pr.created_at DESC
      LIMIT v_lim
    ) u
  ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_assign_marketer(
  p_user_id uuid,
  p_acquisition_code text DEFAULT NULL,
  p_status text DEFAULT 'active',
  p_preferred_currency text DEFAULT 'NGN',
  p_notes text DEFAULT NULL,
  p_create_initial_contract boolean DEFAULT true,
  p_contract_days int DEFAULT 30,
  p_verified_reg_amount numeric DEFAULT NULL,
  p_six_products_amount numeric DEFAULT NULL,
  p_paid_sub_amount numeric DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_profile public.profiles;
  v_existing public.marketer_profiles;
  v_code text;
  v_mp_id uuid;
  v_contract_id uuid;
  v_days int := least(greatest(coalesce(p_contract_days, 30), 1), 365);
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_status NOT IN ('pending', 'active', 'suspended') THEN
    RAISE EXCEPTION 'INVALID_STATUS';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.currencies WHERE code = p_preferred_currency) THEN
    RAISE EXCEPTION 'INVALID_CURRENCY';
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = p_user_id;
  IF v_profile.id IS NULL THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;

  SELECT * INTO v_existing FROM public.marketer_profiles WHERE user_id = p_user_id;
  IF v_existing.id IS NOT NULL THEN
    RAISE EXCEPTION 'ALREADY_MARKETER: This account is already registered as a marketer (code %)', v_existing.acquisition_code;
  END IF;

  v_code := upper(btrim(coalesce(p_acquisition_code, '')));
  IF v_code = '' THEN
    v_code := 'MKT-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
  END IF;

  IF EXISTS (SELECT 1 FROM public.marketer_profiles WHERE upper(acquisition_code) = v_code)
     OR EXISTS (SELECT 1 FROM public.referral_codes WHERE upper(code) = v_code) THEN
    RAISE EXCEPTION 'CODE_CONFLICT: Acquisition code % is already in use', v_code;
  END IF;

  INSERT INTO public.marketer_profiles (
    user_id, status, acquisition_code, assigned_by, assigned_at, activated_at,
    preferred_currency, notes
  ) VALUES (
    p_user_id,
    p_status,
    v_code,
    v_admin_id,
    now(),
    CASE WHEN p_status = 'active' THEN now() ELSE NULL END,
    p_preferred_currency,
    nullif(left(btrim(coalesce(p_notes, '')), 1000), '')
  ) RETURNING id INTO v_mp_id;

  IF p_create_initial_contract THEN
    INSERT INTO public.marketer_contracts (
      marketer_id, period_number, status, starts_at, ends_at, currency_code, created_by, notes
    ) VALUES (
      v_mp_id,
      1,
      'active',
      now(),
      now() + make_interval(days => v_days),
      p_preferred_currency,
      v_admin_id,
      'Initial contract period'
    ) RETURNING id INTO v_contract_id;

    INSERT INTO public.marketer_compensation_rules (
      marketer_id, contract_id, milestone_type, amount, currency_code, is_enabled, updated_by
    ) VALUES
      (v_mp_id, v_contract_id, 'verified_registration', p_verified_reg_amount, p_preferred_currency, p_verified_reg_amount IS NOT NULL AND p_verified_reg_amount > 0, v_admin_id),
      (v_mp_id, v_contract_id, 'six_published_products', p_six_products_amount, p_preferred_currency, p_six_products_amount IS NOT NULL AND p_six_products_amount > 0, v_admin_id),
      (v_mp_id, v_contract_id, 'paid_subscription', p_paid_sub_amount, p_preferred_currency, p_paid_sub_amount IS NOT NULL AND p_paid_sub_amount > 0, v_admin_id);
  END IF;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'marketer_assigned', 'marketer_profiles', v_mp_id, v_mp_id,
    jsonb_build_object('user_id', p_user_id, 'acquisition_code', v_code, 'status', p_status, 'contract_id', v_contract_id)
  );
  PERFORM public.write_audit('marketer_assigned', 'marketer_profile', v_mp_id, jsonb_build_object('user_id', p_user_id, 'code', v_code));

  PERFORM public._safe_notify_marketer(
    p_user_id,
    'marketer_assigned',
    'You have been assigned as a Zitro Marketer',
    'Your Marketer Dashboard is ready with acquisition code ' || v_code || '.',
    'marketer_profile',
    v_mp_id,
    '/marketer',
    true,
    jsonb_build_object('marketer_id', v_mp_id, 'acquisition_code', v_code),
    'mkt_assigned:' || v_mp_id
  );

  RETURN jsonb_build_object(
    'success', true,
    'marketer_id', v_mp_id,
    'contract_id', v_contract_id,
    'acquisition_code', v_code
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_set_marketer_status(
  p_marketer_id uuid,
  p_status text,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_mp public.marketer_profiles;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_status NOT IN ('pending', 'active', 'suspended', 'terminated') THEN
    RAISE EXCEPTION 'INVALID_STATUS';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE id = p_marketer_id FOR UPDATE;
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'MARKETER_NOT_FOUND';
  END IF;

  UPDATE public.marketer_profiles
  SET status = p_status,
      activated_at = CASE WHEN p_status = 'active' THEN coalesce(activated_at, now()) ELSE activated_at END,
      suspended_at = CASE WHEN p_status = 'suspended' THEN now() ELSE suspended_at END,
      suspension_reason = CASE WHEN p_status = 'suspended' THEN nullif(btrim(coalesce(p_reason, '')), '') ELSE suspension_reason END,
      terminated_at = CASE WHEN p_status = 'terminated' THEN now() ELSE terminated_at END,
      termination_reason = CASE WHEN p_status = 'terminated' THEN nullif(btrim(coalesce(p_reason, '')), '') ELSE termination_reason END,
      updated_at = now()
  WHERE id = v_mp.id;

  IF p_status IN ('suspended', 'terminated') THEN
    UPDATE public.marketer_contracts
    SET status = CASE WHEN p_status = 'terminated' THEN 'cancelled' ELSE 'suspended' END,
        ended_at = coalesce(ended_at, now()),
        end_reason = coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'marketer_' || p_status),
        updated_at = now()
    WHERE marketer_id = v_mp.id AND status = 'active';
  END IF;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'marketer_status_changed', 'marketer_profiles', v_mp.id, v_mp.id,
    jsonb_build_object('from', v_mp.status, 'to', p_status, 'reason', p_reason)
  );
  PERFORM public.write_audit('marketer_status_changed', 'marketer_profile', v_mp.id, jsonb_build_object('to', p_status, 'reason', p_reason));

  PERFORM public._safe_notify_marketer(
    v_mp.user_id,
    'marketer_status_changed',
    'Marketer account status updated',
    'Your marketer status is now ' || upper(p_status) || CASE WHEN p_reason IS NOT NULL AND btrim(p_reason) <> '' THEN ': ' || btrim(p_reason) ELSE '.' END,
    'marketer_profile',
    v_mp.id,
    '/marketer',
    true,
    jsonb_build_object('status', p_status),
    NULL
  );

  RETURN jsonb_build_object('success', true, 'status', p_status);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_create_or_renew_marketer_contract(
  p_marketer_id uuid,
  p_duration_days int DEFAULT 30,
  p_currency_code text DEFAULT 'NGN',
  p_verified_reg_amount numeric DEFAULT NULL,
  p_six_products_amount numeric DEFAULT NULL,
  p_paid_sub_amount numeric DEFAULT NULL,
  p_notes text DEFAULT NULL,
  p_starts_at timestamptz DEFAULT now()
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_mp public.marketer_profiles;
  v_prev public.marketer_contracts;
  v_next_period int := 1;
  v_new_contract_id uuid;
  v_days int := least(greatest(coalesce(p_duration_days, 30), 1), 365);
  v_start timestamptz := coalesce(p_starts_at, now());
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE id = p_marketer_id FOR UPDATE;
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'MARKETER_NOT_FOUND';
  END IF;
  IF v_mp.status = 'terminated' THEN
    RAISE EXCEPTION 'MARKETER_TERMINATED: Reactivate or create a profile before issuing a new contract';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.currencies WHERE code = p_currency_code) THEN
    RAISE EXCEPTION 'INVALID_CURRENCY';
  END IF;

  PERFORM public._sync_marketer_contract_expiry(v_mp.id);

  -- Close out any prior active contract cleanly while retaining all historical records intact
  SELECT * INTO v_prev
  FROM public.marketer_contracts
  WHERE marketer_id = v_mp.id AND status = 'active'
  FOR UPDATE;

  IF v_prev.id IS NOT NULL THEN
    UPDATE public.marketer_contracts
    SET status = 'renewed',
        ended_at = coalesce(ended_at, v_start),
        end_reason = 'renewed_to_new_period',
        updated_at = now()
    WHERE id = v_prev.id;
  ELSE
    SELECT * INTO v_prev
    FROM public.marketer_contracts
    WHERE marketer_id = v_mp.id
    ORDER BY period_number DESC
    LIMIT 1;
  END IF;

  SELECT coalesce(max(period_number), 0) + 1 INTO v_next_period
  FROM public.marketer_contracts
  WHERE marketer_id = v_mp.id;

  INSERT INTO public.marketer_contracts (
    marketer_id, period_number, status, starts_at, ends_at, currency_code,
    notes, created_by, renewed_from_contract_id
  ) VALUES (
    v_mp.id,
    v_next_period,
    'active',
    v_start,
    v_start + make_interval(days => v_days),
    p_currency_code,
    nullif(left(btrim(coalesce(p_notes, '')), 1000), ''),
    v_admin_id,
    v_prev.id
  )
  RETURNING id INTO v_new_contract_id;

  -- Create per-milestone compensation rules individually (NULL if unconfigured -> 0 payout)
  INSERT INTO public.marketer_compensation_rules (
    marketer_id, contract_id, milestone_type, amount, currency_code, is_enabled, updated_by
  ) VALUES
    (v_mp.id, v_new_contract_id, 'verified_registration', p_verified_reg_amount, p_currency_code, p_verified_reg_amount IS NOT NULL AND p_verified_reg_amount > 0, v_admin_id),
    (v_mp.id, v_new_contract_id, 'six_published_products', p_six_products_amount, p_currency_code, p_six_products_amount IS NOT NULL AND p_six_products_amount > 0, v_admin_id),
    (v_mp.id, v_new_contract_id, 'paid_subscription', p_paid_sub_amount, p_currency_code, p_paid_sub_amount IS NOT NULL AND p_paid_sub_amount > 0, v_admin_id);

  IF v_mp.status = 'pending' THEN
    UPDATE public.marketer_profiles
    SET status = 'active', activated_at = coalesce(activated_at, now()), updated_at = now()
    WHERE id = v_mp.id;
  END IF;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'contract_created_or_renewed', 'marketer_contracts', v_new_contract_id, v_mp.id,
    jsonb_build_object('period_number', v_next_period, 'duration_days', v_days, 'currency_code', p_currency_code, 'renewed_from', v_prev.id)
  );
  PERFORM public.write_audit('marketer_contract_renewed', 'marketer_contract', v_new_contract_id, jsonb_build_object('marketer_id', v_mp.id, 'period', v_next_period));

  PERFORM public._safe_notify_marketer(
    v_mp.user_id,
    'marketer_contract_renewed',
    'New ' || v_days || '-day marketer contract started',
    'Contract Period #' || v_next_period || ' is active through ' || to_char(v_start + make_interval(days => v_days), 'YYYY-MM-DD') || '.',
    'marketer_contract',
    v_new_contract_id,
    '/marketer',
    true,
    jsonb_build_object('contract_id', v_new_contract_id, 'period_number', v_next_period),
    'mkt_contract_new:' || v_new_contract_id
  );

  RETURN jsonb_build_object(
    'success', true,
    'contract_id', v_new_contract_id,
    'period_number', v_next_period,
    'starts_at', v_start,
    'ends_at', v_start + make_interval(days => v_days)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cancel_marketer_contract(
  p_contract_id uuid,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_mc public.marketer_contracts;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  SELECT * INTO v_mc FROM public.marketer_contracts WHERE id = p_contract_id FOR UPDATE;
  IF v_mc.id IS NULL THEN
    RAISE EXCEPTION 'CONTRACT_NOT_FOUND';
  END IF;

  UPDATE public.marketer_contracts
  SET status = 'cancelled',
      ended_at = now(),
      end_reason = nullif(btrim(coalesce(p_reason, 'admin_cancelled')), ''),
      updated_at = now()
  WHERE id = v_mc.id;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'contract_cancelled', 'marketer_contracts', v_mc.id, v_mc.marketer_id,
    jsonb_build_object('reason', p_reason)
  );

  RETURN jsonb_build_object('success', true);
END;
$$;

-- Updates rule prospectively; historical earnings keep their exact immutable snapshot
CREATE OR REPLACE FUNCTION public.admin_update_marketer_compensation_rule(
  p_contract_id uuid,
  p_milestone_type text,
  p_amount numeric,
  p_currency_code text DEFAULT 'NGN',
  p_is_enabled boolean DEFAULT true,
  p_notes text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_mc public.marketer_contracts;
  v_rule_id uuid;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_milestone_type NOT IN ('verified_registration', 'six_published_products', 'paid_subscription') THEN
    RAISE EXCEPTION 'INVALID_MILESTONE_TYPE';
  END IF;

  IF p_amount IS NOT NULL AND p_amount < 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.currencies WHERE code = p_currency_code) THEN
    RAISE EXCEPTION 'INVALID_CURRENCY';
  END IF;

  SELECT * INTO v_mc FROM public.marketer_contracts WHERE id = p_contract_id;
  IF v_mc.id IS NULL THEN
    RAISE EXCEPTION 'CONTRACT_NOT_FOUND';
  END IF;

  INSERT INTO public.marketer_compensation_rules (
    marketer_id, contract_id, milestone_type, amount, currency_code, is_enabled, updated_by, notes
  ) VALUES (
    v_mc.marketer_id,
    v_mc.id,
    p_milestone_type,
    p_amount,
    p_currency_code,
    coalesce(p_is_enabled, false) AND p_amount IS NOT NULL,
    v_admin_id,
    nullif(btrim(coalesce(p_notes, '')), '')
  )
  ON CONFLICT (contract_id, milestone_type) DO UPDATE
  SET amount = EXCLUDED.amount,
      currency_code = EXCLUDED.currency_code,
      is_enabled = EXCLUDED.is_enabled,
      updated_by = v_admin_id,
      notes = EXCLUDED.notes,
      updated_at = now()
  RETURNING id INTO v_rule_id;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'compensation_rule_updated', 'marketer_compensation_rules', v_rule_id, v_mc.marketer_id,
    jsonb_build_object('contract_id', v_mc.id, 'milestone_type', p_milestone_type, 'amount', p_amount, 'currency_code', p_currency_code, 'is_enabled', coalesce(p_is_enabled, false))
  );

  RETURN jsonb_build_object('success', true, 'rule_id', v_rule_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_get_marketer_overview(
  p_date_from timestamptz DEFAULT NULL,
  p_date_to timestamptz DEFAULT NULL,
  p_status text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_kpis jsonb;
  v_marketers jsonb;
  v_milestone_queue jsonb;
  v_earning_queue jsonb;
  v_payment_queue jsonb;
  v_fraud_queue jsonb;
  v_audit_logs jsonb;
  v_currency_totals jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  PERFORM public._sync_marketer_contract_expiry(NULL);

  SELECT jsonb_build_object(
    'total_marketers', (SELECT count(*)::int FROM public.marketer_profiles),
    'active_marketers', (SELECT count(*)::int FROM public.marketer_profiles WHERE status = 'active'),
    'suspended_marketers', (SELECT count(*)::int FROM public.marketer_profiles WHERE status = 'suspended'),
    'active_contracts', (SELECT count(*)::int FROM public.marketer_contracts WHERE status = 'active' AND ends_at > now()),
    'expired_contracts', (SELECT count(*)::int FROM public.marketer_contracts WHERE status = 'expired'),
    'attributed_businesses', (
      SELECT count(*)::int FROM public.marketer_business_attributions ba
      WHERE (p_date_from IS NULL OR ba.attributed_at >= p_date_from)
        AND (p_date_to IS NULL OR ba.attributed_at <= p_date_to)
    ),
    'verified_businesses', (
      SELECT count(*)::int FROM public.marketer_milestones ms
      WHERE ms.milestone_type = 'verified_registration' AND ms.status = 'verified'
        AND (p_date_from IS NULL OR ms.created_at >= p_date_from)
        AND (p_date_to IS NULL OR ms.created_at <= p_date_to)
    ),
    'six_products_achieved', (
      SELECT count(*)::int FROM public.marketer_milestones ms
      WHERE ms.milestone_type = 'six_published_products' AND ms.status IN ('awaiting_verification', 'verified')
        AND (p_date_from IS NULL OR ms.created_at >= p_date_from)
        AND (p_date_to IS NULL OR ms.created_at <= p_date_to)
    ),
    'paid_subscriptions_attributed', (
      SELECT count(*)::int FROM public.marketer_milestones ms
      WHERE ms.milestone_type = 'paid_subscription' AND ms.status IN ('awaiting_verification', 'verified')
        AND (p_date_from IS NULL OR ms.created_at >= p_date_from)
        AND (p_date_to IS NULL OR ms.created_at <= p_date_to)
    ),
    'pending_verifications', (
      SELECT count(*)::int FROM public.marketer_milestones ms
      JOIN public.sellers s ON s.id = ms.seller_id
      WHERE ms.milestone_type = 'verified_registration' AND s.is_verified = false AND ms.status <> 'rejected'
    ),
    'pending_earnings_count', (
      SELECT count(*)::int FROM public.marketer_earnings WHERE status IN ('pending_verification', 'verified', 'awaiting_approval', 'approved')
    ),
    'pending_payout_requests', (
      SELECT count(*)::int FROM public.marketer_payment_requests WHERE status IN ('requested', 'under_review', 'approved')
    ),
    'open_fraud_flags', (
      SELECT count(*)::int FROM public.marketer_fraud_flags WHERE status IN ('open', 'under_review')
    )
  ) INTO v_kpis;

  SELECT coalesce(jsonb_agg(row_to_json(c)), '[]'::jsonb)
  INTO v_currency_totals
  FROM (
    SELECT
      e.currency_code,
      coalesce(sum(CASE WHEN e.status IN ('pending_verification','verified','awaiting_approval','approved') THEN e.amount ELSE 0 END), 0) AS pending_approval_amount,
      coalesce(sum(CASE WHEN e.status IN ('available','payment_requested') THEN e.amount ELSE 0 END), 0) AS payable_amount,
      coalesce(sum(CASE WHEN e.status = 'paid' THEN e.amount ELSE 0 END), 0) AS total_paid_amount
    FROM public.marketer_earnings e
    WHERE (p_date_from IS NULL OR e.created_at >= p_date_from)
      AND (p_date_to IS NULL OR e.created_at <= p_date_to)
    GROUP BY e.currency_code
  ) c;

  SELECT coalesce(jsonb_agg(row_to_json(m) ORDER BY m.assigned_at DESC), '[]'::jsonb)
  INTO v_marketers
  FROM (
    SELECT
      mp.id, mp.user_id, mp.status, mp.acquisition_code, mp.preferred_currency, mp.assigned_at,
      pr.display_name, au.email, pr.phone,
      mc.id AS current_contract_id, mc.period_number AS current_period_number,
      mc.status AS current_contract_status, mc.starts_at AS current_contract_starts_at,
      mc.ends_at AS current_contract_ends_at, mc.currency_code AS current_contract_currency,
      (SELECT count(*)::int FROM public.marketer_business_attributions ba WHERE ba.marketer_id = mp.id AND (p_date_from IS NULL OR ba.attributed_at >= p_date_from) AND (p_date_to IS NULL OR ba.attributed_at <= p_date_to)) AS total_businesses,
      (SELECT count(*)::int FROM public.marketer_milestones ms WHERE ms.marketer_id = mp.id AND ms.milestone_type = 'verified_registration' AND ms.status = 'verified') AS verified_businesses,
      (SELECT count(*)::int FROM public.marketer_milestones ms WHERE ms.marketer_id = mp.id AND ms.milestone_type = 'six_published_products' AND ms.status IN ('awaiting_verification','verified')) AS six_products_count,
      (SELECT count(*)::int FROM public.marketer_milestones ms WHERE ms.marketer_id = mp.id AND ms.milestone_type = 'paid_subscription' AND ms.status IN ('awaiting_verification','verified')) AS paid_subs_count,
      (SELECT coalesce(sum(me.amount), 0) FROM public.marketer_earnings me WHERE me.marketer_id = mp.id AND me.status NOT IN ('rejected','reversed')) AS total_earned,
      (SELECT coalesce(sum(me.amount), 0) FROM public.marketer_earnings me WHERE me.marketer_id = mp.id AND me.status IN ('available','payment_requested')) AS unpaid_obligation,
      (SELECT count(*)::int FROM public.marketer_fraud_flags ff WHERE ff.marketer_id = mp.id AND ff.status IN ('open','under_review')) AS open_flags_count
    FROM public.marketer_profiles mp
    JOIN public.profiles pr ON pr.id = mp.user_id
    JOIN auth.users au ON au.id = mp.user_id
    LEFT JOIN LATERAL (
      SELECT * FROM public.marketer_contracts c
      WHERE c.marketer_id = mp.id
      ORDER BY (c.status = 'active') DESC, c.period_number DESC
      LIMIT 1
    ) mc ON true
    WHERE (p_status IS NULL OR p_status = '' OR mp.status = p_status)
  ) m;

  SELECT coalesce(jsonb_agg(row_to_json(q) ORDER BY q.updated_at DESC), '[]'::jsonb)
  INTO v_milestone_queue
  FROM (
    SELECT
      ms.id AS milestone_id, ms.business_attribution_id, ms.marketer_id, ms.seller_id,
      ms.milestone_type, ms.status, ms.progress_count, ms.threshold_count,
      ms.evidence, ms.achieved_at, ms.verified_at, ms.updated_at,
      mp.acquisition_code, m_pr.display_name AS marketer_name,
      coalesce(sf.display_name, o_pr.display_name, 'Business') AS business_name,
      sf.slug AS storefront_slug, s.is_verified AS seller_is_verified,
      me.id AS earning_id, me.status AS earning_status, me.amount AS earning_amount, me.currency_code AS earning_currency_code
    FROM public.marketer_milestones ms
    JOIN public.marketer_profiles mp ON mp.id = ms.marketer_id
    JOIN public.profiles m_pr ON m_pr.id = mp.user_id
    JOIN public.sellers s ON s.id = ms.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.profiles o_pr ON o_pr.id = s.owner_id
    LEFT JOIN public.marketer_earnings me ON me.milestone_id = ms.id
    WHERE ms.status IN ('awaiting_verification', 'pending', 'in_progress')
       OR (me.id IS NOT NULL AND me.status IN ('pending_verification', 'verified', 'awaiting_approval', 'approved'))
    LIMIT 100
  ) q;

  SELECT coalesce(jsonb_agg(row_to_json(pr) ORDER BY pr.created_at DESC), '[]'::jsonb)
  INTO v_payment_queue
  FROM (
    SELECT
      r.*,
      mp.acquisition_code,
      m_pr.display_name AS marketer_name,
      au.email AS marketer_email,
      po.payment_reference, po.paid_at AS payout_completed_at
    FROM public.marketer_payment_requests r
    JOIN public.marketer_profiles mp ON mp.id = r.marketer_id
    JOIN public.profiles m_pr ON m_pr.id = mp.user_id
    JOIN auth.users au ON au.id = mp.user_id
    LEFT JOIN public.marketer_payouts po ON po.payment_request_id = r.id
    ORDER BY (r.status IN ('requested','under_review','approved')) DESC, r.created_at DESC
    LIMIT 100
  ) pr;

  SELECT coalesce(jsonb_agg(row_to_json(ff) ORDER BY ff.created_at DESC), '[]'::jsonb)
  INTO v_fraud_queue
  FROM (
    SELECT
      f.*,
      mp.acquisition_code,
      m_pr.display_name AS marketer_name,
      coalesce(sf.display_name, 'Unknown Business') AS business_name
    FROM public.marketer_fraud_flags f
    LEFT JOIN public.marketer_profiles mp ON mp.id = f.marketer_id
    LEFT JOIN public.profiles m_pr ON m_pr.id = mp.user_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = f.seller_id
    ORDER BY (f.status IN ('open','under_review')) DESC, f.created_at DESC
    LIMIT 100
  ) ff;

  SELECT coalesce(jsonb_agg(row_to_json(al) ORDER BY al.created_at DESC), '[]'::jsonb)
  INTO v_audit_logs
  FROM (
    SELECT
      l.*,
      pr.display_name AS actor_name,
      mp.acquisition_code AS marketer_code
    FROM public.marketer_audit_logs l
    LEFT JOIN public.profiles pr ON pr.id = l.actor_user_id
    LEFT JOIN public.marketer_profiles mp ON mp.id = l.marketer_id
    ORDER BY l.created_at DESC
    LIMIT 100
  ) al;

  RETURN jsonb_build_object(
    'kpis', v_kpis,
    'currency_totals', v_currency_totals,
    'marketers', v_marketers,
    'milestone_and_earning_queue', v_milestone_queue,
    'payment_requests', v_payment_queue,
    'fraud_flags', v_fraud_queue,
    'audit_logs', v_audit_logs
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_get_marketer_detail(p_marketer_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_mp public.marketer_profiles;
  v_profile public.profiles;
  v_email text;
  v_contracts jsonb;
  v_businesses jsonb;
  v_earnings jsonb;
  v_requests jsonb;
  v_payouts jsonb;
  v_flags jsonb;
  v_logs jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  PERFORM public._sync_marketer_contract_expiry(p_marketer_id);

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE id = p_marketer_id;
  IF v_mp.id IS NULL THEN
    RAISE EXCEPTION 'MARKETER_NOT_FOUND';
  END IF;

  SELECT * INTO v_profile FROM public.profiles WHERE id = v_mp.user_id;
  SELECT email INTO v_email FROM auth.users WHERE id = v_mp.user_id;

  SELECT coalesce(jsonb_agg(row_to_json(c) ORDER BY c.period_number DESC), '[]'::jsonb)
  INTO v_contracts
  FROM (
    SELECT
      mc.*,
      (SELECT coalesce(jsonb_agg(row_to_json(r) ORDER BY r.milestone_type), '[]'::jsonb)
       FROM public.marketer_compensation_rules r WHERE r.contract_id = mc.id) AS rules
    FROM public.marketer_contracts mc
    WHERE mc.marketer_id = v_mp.id
  ) c;

  SELECT coalesce(jsonb_agg(row_to_json(b) ORDER BY b.attributed_at DESC), '[]'::jsonb)
  INTO v_businesses
  FROM (
    SELECT
      ba.id AS business_attribution_id, ba.seller_id, ba.contract_id,
      ba.attribution_source, ba.attribution_state, ba.attributed_at,
      ba.separate_referrer_user_id,
      coalesce(sf.display_name, o_pr.display_name, 'Business') AS business_name,
      sf.slug AS storefront_slug,
      s.status AS seller_status, s.is_verified,
      o_pr.display_name AS owner_name,
      s.whatsapp_e164,
      coalesce(m1.status, 'pending') AS m1_status,
      coalesce(m2.status, 'pending') AS m2_status,
      coalesce(m2.progress_count, 0) AS qualifying_products_count,
      coalesce(m3.status, 'pending') AS m3_status
    FROM public.marketer_business_attributions ba
    JOIN public.sellers s ON s.id = ba.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    LEFT JOIN public.profiles o_pr ON o_pr.id = ba.owner_user_id
    LEFT JOIN public.marketer_milestones m1 ON m1.seller_id = s.id AND m1.milestone_type = 'verified_registration'
    LEFT JOIN public.marketer_milestones m2 ON m2.seller_id = s.id AND m2.milestone_type = 'six_published_products'
    LEFT JOIN public.marketer_milestones m3 ON m3.seller_id = s.id AND m3.milestone_type = 'paid_subscription'
    WHERE ba.marketer_id = v_mp.id
  ) b;

  SELECT coalesce(jsonb_agg(row_to_json(e) ORDER BY e.created_at DESC), '[]'::jsonb)
  INTO v_earnings
  FROM (
    SELECT me.*, coalesce(sf.display_name, 'Business') AS business_name
    FROM public.marketer_earnings me
    LEFT JOIN public.storefronts sf ON sf.seller_id = me.seller_id
    WHERE me.marketer_id = v_mp.id
  ) e;

  SELECT coalesce(jsonb_agg(row_to_json(r) ORDER BY r.created_at DESC), '[]'::jsonb)
  INTO v_requests
  FROM public.marketer_payment_requests r
  WHERE r.marketer_id = v_mp.id;

  SELECT coalesce(jsonb_agg(row_to_json(p) ORDER BY p.paid_at DESC), '[]'::jsonb)
  INTO v_payouts
  FROM public.marketer_payouts p
  WHERE p.marketer_id = v_mp.id;

  SELECT coalesce(jsonb_agg(row_to_json(f) ORDER BY f.created_at DESC), '[]'::jsonb)
  INTO v_flags
  FROM public.marketer_fraud_flags f
  WHERE f.marketer_id = v_mp.id;

  SELECT coalesce(jsonb_agg(row_to_json(a) ORDER BY a.created_at DESC), '[]'::jsonb)
  INTO v_logs
  FROM (
    SELECT l.*, pr.display_name AS actor_name
    FROM public.marketer_audit_logs l
    LEFT JOIN public.profiles pr ON pr.id = l.actor_user_id
    WHERE l.marketer_id = v_mp.id
    ORDER BY l.created_at DESC
    LIMIT 100
  ) a;

  RETURN jsonb_build_object(
    'profile', jsonb_build_object(
      'id', v_mp.id,
      'user_id', v_mp.user_id,
      'display_name', v_profile.display_name,
      'email', v_email,
      'phone', v_profile.phone,
      'status', v_mp.status,
      'acquisition_code', v_mp.acquisition_code,
      'assigned_at', v_mp.assigned_at,
      'activated_at', v_mp.activated_at,
      'suspended_at', v_mp.suspended_at,
      'suspension_reason', v_mp.suspension_reason,
      'preferred_currency', v_mp.preferred_currency,
      'payout_method', v_mp.payout_method,
      'payout_bank_name', v_mp.payout_bank_name,
      'payout_account_name', v_mp.payout_account_name,
      'payout_account_number', v_mp.payout_account_number,
      'notes', v_mp.notes
    ),
    'contracts', v_contracts,
    'businesses', v_businesses,
    'earnings', v_earnings,
    'payment_requests', v_requests,
    'payouts', v_payouts,
    'fraud_flags', v_flags,
    'audit_logs', v_logs
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_verify_attributed_business(
  p_business_attribution_id uuid,
  p_decision text,
  p_note text DEFAULT NULL,
  p_release_available boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_ba public.marketer_business_attributions;
  v_ms public.marketer_milestones;
  v_earning_id uuid;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_decision NOT IN ('approve', 'reject') THEN
    RAISE EXCEPTION 'INVALID_DECISION';
  END IF;

  SELECT * INTO v_ba FROM public.marketer_business_attributions WHERE id = p_business_attribution_id FOR UPDATE;
  IF v_ba.id IS NULL THEN
    RAISE EXCEPTION 'ATTRIBUTION_NOT_FOUND';
  END IF;

  IF p_decision = 'approve' THEN
    -- Approve any pending verification_requests row and verify seller
    UPDATE public.verification_requests
    SET workflow_state = 'approved',
        review_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), review_note),
        reviewed_by = v_admin_id,
        reviewed_at = now()
    WHERE seller_id = v_ba.seller_id
      AND coalesce(workflow_state, status::text) = 'pending';

    UPDATE public.sellers
    SET is_verified = true, updated_at = now()
    WHERE id = v_ba.seller_id;

    PERFORM public._evaluate_marketer_milestones_for_seller(v_ba.seller_id);

    SELECT * INTO v_ms
    FROM public.marketer_milestones
    WHERE seller_id = v_ba.seller_id AND milestone_type = 'verified_registration';

    IF v_ms.id IS NOT NULL THEN
      SELECT id INTO v_earning_id FROM public.marketer_earnings WHERE milestone_id = v_ms.id;
      IF v_earning_id IS NOT NULL AND coalesce(p_release_available, true) THEN
        UPDATE public.marketer_earnings
        SET status = 'available',
            approved_by = v_admin_id,
            approved_at = coalesce(approved_at, now()),
            available_at = coalesce(available_at, now())
        WHERE id = v_earning_id
          AND status IN ('pending_verification', 'verified', 'awaiting_approval', 'approved');
      END IF;
    END IF;
  ELSE
    UPDATE public.marketer_milestones
    SET status = 'rejected',
        verified_by = v_admin_id,
        verified_at = now(),
        review_note = nullif(btrim(coalesce(p_note, '')), ''),
        updated_at = now()
    WHERE seller_id = v_ba.seller_id AND milestone_type = 'verified_registration';

    UPDATE public.marketer_earnings
    SET status = 'rejected',
        rejection_reason = coalesce(nullif(btrim(coalesce(p_note, '')), ''), 'Business verification rejected')
    WHERE seller_id = v_ba.seller_id
      AND milestone_type = 'verified_registration'
      AND status NOT IN ('paid', 'payment_requested');
  END IF;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'attributed_business_verification_' || p_decision,
    'marketer_business_attributions', v_ba.id, v_ba.marketer_id,
    jsonb_build_object('seller_id', v_ba.seller_id, 'note', p_note, 'release_available', p_release_available)
  );

  RETURN jsonb_build_object('success', true, 'decision', p_decision, 'earning_id', v_earning_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_marketer_milestone(
  p_milestone_id uuid,
  p_decision text,
  p_note text DEFAULT NULL,
  p_release_available boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_ms public.marketer_milestones;
  v_earning public.marketer_earnings;
  v_earning_id uuid;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_decision NOT IN ('verify', 'reject', 'reverse') THEN
    RAISE EXCEPTION 'INVALID_DECISION';
  END IF;

  SELECT * INTO v_ms FROM public.marketer_milestones WHERE id = p_milestone_id FOR UPDATE;
  IF v_ms.id IS NULL THEN
    RAISE EXCEPTION 'MILESTONE_NOT_FOUND';
  END IF;

  IF p_decision = 'verify' THEN
    UPDATE public.marketer_milestones
    SET status = 'verified',
        verified_by = v_admin_id,
        verified_at = now(),
        review_note = nullif(btrim(coalesce(p_note, '')), ''),
        updated_at = now()
    WHERE id = v_ms.id;

    v_earning_id := public._generate_marketer_earning_for_milestone(
      v_ms.id,
      CASE WHEN coalesce(p_release_available, true) THEN 'available' ELSE 'awaiting_approval' END
    );

    IF v_earning_id IS NOT NULL AND coalesce(p_release_available, true) THEN
      UPDATE public.marketer_earnings
      SET status = 'available',
          approved_by = v_admin_id,
          approved_at = coalesce(approved_at, now()),
          available_at = coalesce(available_at, now())
      WHERE id = v_earning_id
        AND status IN ('pending_verification', 'verified', 'awaiting_approval', 'approved');
    END IF;
  ELSE
    UPDATE public.marketer_milestones
    SET status = CASE WHEN p_decision = 'reverse' THEN 'reversed' ELSE 'rejected' END,
        verified_by = v_admin_id,
        verified_at = now(),
        review_note = nullif(btrim(coalesce(p_note, '')), ''),
        updated_at = now()
    WHERE id = v_ms.id;

    SELECT * INTO v_earning FROM public.marketer_earnings WHERE milestone_id = v_ms.id FOR UPDATE;
    IF v_earning.id IS NOT NULL AND v_earning.status NOT IN ('paid', 'payment_requested') THEN
      UPDATE public.marketer_earnings
      SET status = CASE WHEN p_decision = 'reverse' THEN 'reversed' ELSE 'rejected' END,
          rejection_reason = CASE WHEN p_decision = 'reject' THEN nullif(btrim(coalesce(p_note, '')), '') ELSE rejection_reason END,
          reversal_reason = CASE WHEN p_decision = 'reverse' THEN nullif(btrim(coalesce(p_note, '')), '') ELSE reversal_reason END
      WHERE id = v_earning.id;
    END IF;
  END IF;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'milestone_' || p_decision, 'marketer_milestones', v_ms.id, v_ms.marketer_id,
    jsonb_build_object('milestone_type', v_ms.milestone_type, 'seller_id', v_ms.seller_id, 'note', p_note)
  );

  RETURN jsonb_build_object('success', true, 'decision', p_decision, 'earning_id', coalesce(v_earning_id, v_earning.id));
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_marketer_earning(
  p_earning_id uuid,
  p_decision text,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_e public.marketer_earnings;
  v_mp public.marketer_profiles;
  v_new_status text;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_decision NOT IN ('approve', 'release_available', 'reject', 'reverse') THEN
    RAISE EXCEPTION 'INVALID_DECISION';
  END IF;

  SELECT * INTO v_e FROM public.marketer_earnings WHERE id = p_earning_id FOR UPDATE;
  IF v_e.id IS NULL THEN
    RAISE EXCEPTION 'EARNING_NOT_FOUND';
  END IF;

  IF v_e.status IN ('paid', 'payment_requested') AND p_decision IN ('approve', 'release_available', 'reject') THEN
    RAISE EXCEPTION 'EARNING_LOCKED_IN_PAYOUT: Paid or payment-requested earnings cannot change state arbitrarily';
  END IF;

  v_new_status := CASE p_decision
    WHEN 'approve' THEN 'approved'
    WHEN 'release_available' THEN 'available'
    WHEN 'reject' THEN 'rejected'
    ELSE 'reversed'
  END;

  UPDATE public.marketer_earnings
  SET status = v_new_status,
      approved_by = CASE WHEN v_new_status IN ('approved', 'available') THEN v_admin_id ELSE approved_by END,
      approved_at = CASE WHEN v_new_status IN ('approved', 'available') THEN coalesce(approved_at, now()) ELSE approved_at END,
      available_at = CASE WHEN v_new_status = 'available' THEN coalesce(available_at, now()) ELSE available_at END,
      rejection_reason = CASE WHEN v_new_status = 'rejected' THEN nullif(btrim(coalesce(p_note, '')), '') ELSE rejection_reason END,
      reversal_reason = CASE WHEN v_new_status = 'reversed' THEN nullif(btrim(coalesce(p_note, '')), '') ELSE reversal_reason END
  WHERE id = v_e.id;

  IF v_new_status IN ('approved', 'available') THEN
    UPDATE public.marketer_milestones
    SET status = 'verified', verified_by = coalesce(verified_by, v_admin_id), verified_at = coalesce(verified_at, now()), updated_at = now()
    WHERE id = v_e.milestone_id AND status <> 'verified';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE id = v_e.marketer_id;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'earning_' || p_decision, 'marketer_earnings', v_e.id, v_e.marketer_id,
    jsonb_build_object('from', v_e.status, 'to', v_new_status, 'amount', v_e.amount, 'currency_code', v_e.currency_code, 'note', p_note)
  );
  PERFORM public.write_audit('marketer_earning_' || p_decision, 'marketer_earning', v_e.id, jsonb_build_object('to', v_new_status, 'amount', v_e.amount));

  PERFORM public._safe_notify_marketer(
    v_mp.user_id,
    'marketer_earning_status',
    'Earning update: ' || replace(v_new_status, '_', ' '),
    'Your ' || v_e.currency_code || ' ' || v_e.amount || ' earning for ' || replace(v_e.milestone_type, '_', ' ') || ' is now ' || replace(v_new_status, '_', ' ') || '.',
    'marketer_earning',
    v_e.id,
    '/marketer',
    true,
    jsonb_build_object('earning_id', v_e.id, 'status', v_new_status),
    NULL
  );

  RETURN jsonb_build_object('success', true, 'status', v_new_status);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_marketer_payment_request(
  p_payment_request_id uuid,
  p_decision text,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_req public.marketer_payment_requests;
  v_mp public.marketer_profiles;
  v_new_status text;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_decision NOT IN ('under_review', 'approve', 'reject') THEN
    RAISE EXCEPTION 'INVALID_DECISION';
  END IF;

  SELECT * INTO v_req FROM public.marketer_payment_requests WHERE id = p_payment_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN
    RAISE EXCEPTION 'PAYMENT_REQUEST_NOT_FOUND';
  END IF;
  IF v_req.status = 'paid' THEN
    RAISE EXCEPTION 'ALREADY_PAID';
  END IF;

  v_new_status := CASE p_decision WHEN 'approve' THEN 'approved' WHEN 'reject' THEN 'rejected' ELSE 'under_review' END;

  UPDATE public.marketer_payment_requests
  SET status = v_new_status,
      admin_note = nullif(btrim(coalesce(p_note, '')), ''),
      reviewed_by = v_admin_id,
      reviewed_at = now(),
      updated_at = now()
  WHERE id = v_req.id;

  -- If rejected, release reserved earnings cleanly back to 'available' (or let admin review individually)
  IF v_new_status = 'rejected' THEN
    UPDATE public.marketer_earnings
    SET status = 'available',
        payment_request_id = NULL
    WHERE id = ANY(v_req.earning_ids)
      AND payment_request_id = v_req.id
      AND status = 'payment_requested';
  END IF;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE id = v_req.marketer_id;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'payment_request_' || p_decision, 'marketer_payment_requests', v_req.id, v_req.marketer_id,
    jsonb_build_object('amount', v_req.amount, 'currency_code', v_req.currency_code, 'note', p_note)
  );

  PERFORM public._safe_notify_marketer(
    v_mp.user_id,
    'marketer_payout_status',
    'Payout request ' || replace(v_new_status, '_', ' '),
    'Your payout request for ' || v_req.currency_code || ' ' || v_req.amount || ' was marked ' || replace(v_new_status, '_', ' ') || '.',
    'marketer_payment_request',
    v_req.id,
    '/marketer',
    true,
    jsonb_build_object('payment_request_id', v_req.id, 'status', v_new_status),
    NULL
  );

  RETURN jsonb_build_object('success', true, 'status', v_new_status);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_complete_marketer_payout(
  p_payment_request_id uuid,
  p_payment_reference text,
  p_payment_method text DEFAULT 'bank_transfer',
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_req public.marketer_payment_requests;
  v_mp public.marketer_profiles;
  v_payout_id uuid;
  v_ref text := btrim(coalesce(p_payment_reference, ''));
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF length(v_ref) < 2 THEN
    RAISE EXCEPTION 'PAYMENT_REFERENCE_REQUIRED: Payment reference is required to complete payout';
  END IF;

  SELECT * INTO v_req FROM public.marketer_payment_requests WHERE id = p_payment_request_id FOR UPDATE;
  IF v_req.id IS NULL THEN
    RAISE EXCEPTION 'PAYMENT_REQUEST_NOT_FOUND';
  END IF;

  IF v_req.status = 'paid' THEN
    SELECT id INTO v_payout_id FROM public.marketer_payouts WHERE payment_request_id = v_req.id;
    RETURN jsonb_build_object('success', true, 'idempotent', true, 'payout_id', v_payout_id);
  END IF;

  IF v_req.status NOT IN ('requested', 'under_review', 'approved') THEN
    RAISE EXCEPTION 'INVALID_REQUEST_STATE: Payment request status % cannot be marked paid', v_req.status;
  END IF;

  INSERT INTO public.marketer_payouts (
    payment_request_id, marketer_id, amount, currency_code,
    payment_reference, payment_method, payout_destination_snapshot,
    paid_by, paid_at, note
  ) VALUES (
    v_req.id,
    v_req.marketer_id,
    v_req.amount,
    v_req.currency_code,
    left(v_ref, 120),
    coalesce(nullif(btrim(p_payment_method), ''), 'bank_transfer'),
    v_req.payout_destination_snapshot,
    v_admin_id,
    now(),
    nullif(left(btrim(coalesce(p_note, '')), 500), '')
  ) RETURNING id INTO v_payout_id;

  UPDATE public.marketer_payment_requests
  SET status = 'paid',
      paid_at = now(),
      reviewed_by = coalesce(reviewed_by, v_admin_id),
      reviewed_at = coalesce(reviewed_at, now()),
      admin_note = coalesce(nullif(btrim(coalesce(p_note, '')), ''), admin_note),
      updated_at = now()
  WHERE id = v_req.id;

  UPDATE public.marketer_earnings
  SET status = 'paid',
      paid_at = now()
  WHERE id = ANY(v_req.earning_ids)
    AND payment_request_id = v_req.id;

  SELECT * INTO v_mp FROM public.marketer_profiles WHERE id = v_req.marketer_id;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'payout_completed', 'marketer_payouts', v_payout_id, v_req.marketer_id,
    jsonb_build_object('payment_request_id', v_req.id, 'amount', v_req.amount, 'currency_code', v_req.currency_code, 'payment_reference', v_ref)
  );
  PERFORM public.write_audit('marketer_payout_completed', 'marketer_payout', v_payout_id, jsonb_build_object('amount', v_req.amount, 'currency', v_req.currency_code, 'ref', v_ref));

  PERFORM public._safe_notify_marketer(
    v_mp.user_id,
    'marketer_payout_paid',
    'Marketer payout completed',
    'Cash payout of ' || v_req.currency_code || ' ' || v_req.amount || ' completed (Ref: ' || v_ref || ').',
    'marketer_payout',
    v_payout_id,
    '/marketer',
    true,
    jsonb_build_object('payout_id', v_payout_id, 'amount', v_req.amount, 'currency_code', v_req.currency_code, 'payment_reference', v_ref),
    'mkt_payout_paid:' || v_payout_id
  );

  RETURN jsonb_build_object('success', true, 'idempotent', false, 'payout_id', v_payout_id);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_review_marketer_fraud_flag(
  p_flag_id uuid,
  p_status text,
  p_note text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_flag public.marketer_fraud_flags;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF p_status NOT IN ('under_review', 'cleared', 'confirmed_fraud', 'dismissed') THEN
    RAISE EXCEPTION 'INVALID_FLAG_STATUS';
  END IF;

  SELECT * INTO v_flag FROM public.marketer_fraud_flags WHERE id = p_flag_id FOR UPDATE;
  IF v_flag.id IS NULL THEN
    RAISE EXCEPTION 'FRAUD_FLAG_NOT_FOUND';
  END IF;

  UPDATE public.marketer_fraud_flags
  SET status = p_status,
      reviewed_by = v_admin_id,
      reviewed_at = now(),
      resolution_note = nullif(btrim(coalesce(p_note, '')), ''),
      updated_at = now()
  WHERE id = v_flag.id;

  -- If confirmed fraud and linked to business attribution, mark attribution disputed and freeze unpaid earnings
  IF p_status = 'confirmed_fraud' AND v_flag.business_attribution_id IS NOT NULL THEN
    UPDATE public.marketer_business_attributions
    SET attribution_state = 'disputed', updated_at = now()
    WHERE id = v_flag.business_attribution_id;

    UPDATE public.marketer_earnings
    SET status = 'reversed',
        reversal_reason = coalesce(nullif(btrim(coalesce(p_note, '')), ''), 'Confirmed fraud flag #' || left(v_flag.id::text, 8))
    WHERE business_attribution_id = v_flag.business_attribution_id
      AND status NOT IN ('paid');
  END IF;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'fraud_flag_reviewed', 'marketer_fraud_flags', v_flag.id, v_flag.marketer_id,
    jsonb_build_object('to', p_status, 'flag_type', v_flag.flag_type, 'note', p_note)
  );
  PERFORM public.write_audit('marketer_fraud_reviewed', 'marketer_fraud_flag', v_flag.id, jsonb_build_object('to', p_status));

  RETURN jsonb_build_object('success', true, 'status', p_status);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_reassign_marketer_attribution(
  p_business_attribution_id uuid,
  p_new_marketer_id uuid,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_ba public.marketer_business_attributions;
  v_new_mp public.marketer_profiles;
  v_new_contract public.marketer_contracts;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;

  IF length(btrim(coalesce(p_reason, ''))) < 3 THEN
    RAISE EXCEPTION 'REASON_REQUIRED';
  END IF;

  SELECT * INTO v_ba FROM public.marketer_business_attributions WHERE id = p_business_attribution_id FOR UPDATE;
  IF v_ba.id IS NULL THEN
    RAISE EXCEPTION 'ATTRIBUTION_NOT_FOUND';
  END IF;

  SELECT * INTO v_new_mp FROM public.marketer_profiles WHERE id = p_new_marketer_id AND status = 'active';
  IF v_new_mp.id IS NULL THEN
    RAISE EXCEPTION 'TARGET_MARKETER_NOT_ACTIVE';
  END IF;

  IF v_new_mp.user_id = v_ba.owner_user_id THEN
    RAISE EXCEPTION 'SELF_ACQUISITION_FORBIDDEN';
  END IF;

  SELECT * INTO v_new_contract
  FROM public.marketer_contracts
  WHERE marketer_id = v_new_mp.id AND status = 'active' AND ends_at > now()
  ORDER BY period_number DESC
  LIMIT 1;

  UPDATE public.marketer_business_attributions
  SET reassigned_from_marketer_id = v_ba.marketer_id,
      marketer_id = v_new_mp.id,
      contract_id = coalesce(v_new_contract.id, v_ba.contract_id),
      attribution_state = 'reassigned',
      assigned_by = v_admin_id,
      notes = btrim(p_reason),
      updated_at = now()
  WHERE id = v_ba.id;

  -- Update future/pending milestones to new marketer while historical paid/rejected earnings never silently move
  UPDATE public.marketer_milestones
  SET marketer_id = v_new_mp.id,
      contract_id = coalesce(v_new_contract.id, contract_id),
      updated_at = now()
  WHERE business_attribution_id = v_ba.id
    AND status IN ('pending', 'in_progress');

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'attribution_reassigned', 'marketer_business_attributions', v_ba.id, v_new_mp.id,
    jsonb_build_object('from_marketer_id', v_ba.marketer_id, 'to_marketer_id', v_new_mp.id, 'reason', p_reason)
  );
  PERFORM public.write_audit('marketer_attribution_reassigned', 'marketer_business_attribution', v_ba.id, jsonb_build_object('from', v_ba.marketer_id, 'to', v_new_mp.id));

  RETURN jsonb_build_object('success', true);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_add_marketer_note(
  p_business_attribution_id uuid,
  p_note text,
  p_visibility text DEFAULT 'shared_with_marketer'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_ba public.marketer_business_attributions;
  v_id uuid;
BEGIN
  IF v_admin_id IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'ADMIN_REQUIRED';
  END IF;
  IF p_visibility NOT IN ('admin_internal', 'shared_with_marketer') THEN
    RAISE EXCEPTION 'INVALID_VISIBILITY';
  END IF;
  IF length(btrim(coalesce(p_note, ''))) < 1 THEN
    RAISE EXCEPTION 'EMPTY_NOTE';
  END IF;

  SELECT * INTO v_ba FROM public.marketer_business_attributions WHERE id = p_business_attribution_id;
  IF v_ba.id IS NULL THEN
    RAISE EXCEPTION 'ATTRIBUTION_NOT_FOUND';
  END IF;

  INSERT INTO public.marketer_crm_notes (
    business_attribution_id, marketer_id, author_user_id, author_role, visibility, note
  ) VALUES (
    v_ba.id, v_ba.marketer_id, v_admin_id, 'admin', p_visibility, left(btrim(p_note), 1500)
  ) RETURNING id INTO v_id;

  PERFORM public._write_marketer_audit(
    v_admin_id, 'admin', 'admin_crm_note_added', 'marketer_crm_notes', v_id, v_ba.marketer_id,
    jsonb_build_object('business_attribution_id', v_ba.id, 'visibility', p_visibility)
  );

  RETURN v_id;
END;
$$;


-- 8. ROW-LEVEL SECURITY (STRICT ZERO-LEAK MODEL)
-- ----------------------------------------------------------------------------

ALTER TABLE public.marketer_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_link_visits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_contracts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_compensation_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_user_attributions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_business_attributions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_milestones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_earnings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_payment_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_payouts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_fraud_flags ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_crm_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.marketer_audit_logs ENABLE ROW LEVEL SECURITY;

-- Owner / Admin read-only RLS policies (all writes route through guarded SECURITY DEFINER RPCs)
DROP POLICY IF EXISTS "marketer_profiles_owner_or_admin_read" ON public.marketer_profiles;
CREATE POLICY "marketer_profiles_owner_or_admin_read"
  ON public.marketer_profiles FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_admin());

DROP POLICY IF EXISTS "marketer_contracts_owner_or_admin_read" ON public.marketer_contracts;
CREATE POLICY "marketer_contracts_owner_or_admin_read"
  ON public.marketer_contracts FOR SELECT TO authenticated
  USING (
    public.is_admin() OR EXISTS (
      SELECT 1 FROM public.marketer_profiles mp WHERE mp.id = marketer_id AND mp.user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS "marketer_rules_owner_or_admin_read" ON public.marketer_compensation_rules;
CREATE POLICY "marketer_rules_owner_or_admin_read"
  ON public.marketer_compensation_rules FOR SELECT TO authenticated
  USING (
    public.is_admin() OR EXISTS (
      SELECT 1 FROM public.marketer_profiles mp WHERE mp.id = marketer_id AND mp.user_id = auth.uid()
    )
  );

DROP POLICY IF EXISTS "marketer_user_attr_owner_or_admin_read" ON public.marketer_user_attributions;
CREATE POLICY "marketer_user_attr_owner_or_admin_read"
  ON public.marketer_user_attributions FOR SELECT TO authenticated
  USING (
    public.is_admin()
    OR user_id = auth.uid()
    OR EXISTS (SELECT 1 FROM public.marketer_profiles mp WHERE mp.id = marketer_id AND mp.user_id = auth.uid())
  );

DROP POLICY IF EXISTS "marketer_biz_attr_owner_or_admin_read" ON public.marketer_business_attributions;
CREATE POLICY "marketer_biz_attr_owner_or_admin_read"
  ON public.marketer_business_attributions FOR SELECT TO authenticated
  USING (
    public.is_admin()
    OR EXISTS (SELECT 1 FROM public.marketer_profiles mp WHERE mp.id = marketer_id AND mp.user_id = auth.uid())
  );

DROP POLICY IF EXISTS "marketer_milestones_owner_or_admin_read" ON public.marketer_milestones;
CREATE POLICY "marketer_milestones_owner_or_admin_read"
  ON public.marketer_milestones FOR SELECT TO authenticated
  USING (
    public.is_admin()
    OR EXISTS (SELECT 1 FROM public.marketer_profiles mp WHERE mp.id = marketer_id AND mp.user_id = auth.uid())
  );

DROP POLICY IF EXISTS "marketer_earnings_owner_or_admin_read" ON public.marketer_earnings;
CREATE POLICY "marketer_earnings_owner_or_admin_read"
  ON public.marketer_earnings FOR SELECT TO authenticated
  USING (
    public.is_admin()
    OR EXISTS (SELECT 1 FROM public.marketer_profiles mp WHERE mp.id = marketer_id AND mp.user_id = auth.uid())
  );

DROP POLICY IF EXISTS "marketer_pay_req_owner_or_admin_read" ON public.marketer_payment_requests;
CREATE POLICY "marketer_pay_req_owner_or_admin_read"
  ON public.marketer_payment_requests FOR SELECT TO authenticated
  USING (
    public.is_admin()
    OR EXISTS (SELECT 1 FROM public.marketer_profiles mp WHERE mp.id = marketer_id AND mp.user_id = auth.uid())
  );

DROP POLICY IF EXISTS "marketer_payouts_owner_or_admin_read" ON public.marketer_payouts;
CREATE POLICY "marketer_payouts_owner_or_admin_read"
  ON public.marketer_payouts FOR SELECT TO authenticated
  USING (
    public.is_admin()
    OR EXISTS (SELECT 1 FROM public.marketer_profiles mp WHERE mp.id = marketer_id AND mp.user_id = auth.uid())
  );

-- Strictly admin-only for fraud flags (no marketer or ordinary user read allowed)
DROP POLICY IF EXISTS "marketer_fraud_admin_only_read" ON public.marketer_fraud_flags;
CREATE POLICY "marketer_fraud_admin_only_read"
  ON public.marketer_fraud_flags FOR SELECT TO authenticated
  USING (public.is_admin());

DROP POLICY IF EXISTS "marketer_crm_notes_scoped_read" ON public.marketer_crm_notes;
CREATE POLICY "marketer_crm_notes_scoped_read"
  ON public.marketer_crm_notes FOR SELECT TO authenticated
  USING (
    public.is_admin()
    OR (
      visibility = 'shared_with_marketer'
      AND EXISTS (SELECT 1 FROM public.marketer_profiles mp WHERE mp.id = marketer_id AND mp.user_id = auth.uid())
    )
  );

DROP POLICY IF EXISTS "marketer_audit_admin_only_read" ON public.marketer_audit_logs;
CREATE POLICY "marketer_audit_admin_only_read"
  ON public.marketer_audit_logs FOR SELECT TO authenticated
  USING (public.is_admin());

-- Table grants: zero anon access anywhere; authenticated has SELECT only (RLS restricted)
REVOKE ALL ON TABLE
  public.marketer_profiles,
  public.marketer_link_visits,
  public.marketer_contracts,
  public.marketer_compensation_rules,
  public.marketer_user_attributions,
  public.marketer_business_attributions,
  public.marketer_milestones,
  public.marketer_earnings,
  public.marketer_payment_requests,
  public.marketer_payouts,
  public.marketer_fraud_flags,
  public.marketer_crm_notes,
  public.marketer_audit_logs
FROM PUBLIC, anon, authenticated;

GRANT SELECT ON TABLE
  public.marketer_profiles,
  public.marketer_contracts,
  public.marketer_compensation_rules,
  public.marketer_user_attributions,
  public.marketer_business_attributions,
  public.marketer_milestones,
  public.marketer_earnings,
  public.marketer_payment_requests,
  public.marketer_payouts,
  public.marketer_crm_notes
TO authenticated;

GRANT SELECT ON TABLE
  public.marketer_link_visits,
  public.marketer_fraud_flags,
  public.marketer_audit_logs
TO authenticated;


-- 9. EXPLICIT FUNCTION EXECUTION GRANTS (REVOKE ALL FIRST)
-- ----------------------------------------------------------------------------

REVOKE ALL ON FUNCTION public._marketer_forbid_mutation() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._marketer_earnings_snapshot_guard() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._write_marketer_audit(uuid, text, text, text, uuid, uuid, jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._safe_notify_marketer(uuid, text, text, text, text, uuid, text, boolean, jsonb, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._flag_marketer_fraud(text, text, uuid, uuid, uuid, uuid, jsonb, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._sync_marketer_contract_expiry(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._generate_marketer_earning_for_milestone(uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._attach_marketer_business_for_seller(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._evaluate_marketer_milestones_for_seller(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_marketer_on_seller_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_marketer_on_verification_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_marketer_on_listing_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_marketer_on_listing_media_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.trg_marketer_on_subscription_change() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.derive_marketer_business_stage(text, text, boolean, text, int, boolean, boolean, text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.derive_marketer_business_stage(text, text, boolean, text, int, boolean, boolean, text, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.validate_marketer_code(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.validate_marketer_code(text) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.record_marketer_link_visit(text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.record_marketer_link_visit(text, text, text) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.commit_marketer_user_attribution(text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.commit_marketer_user_attribution(text, text, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.get_my_marketer_access() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_marketer_access() TO authenticated;

REVOKE ALL ON FUNCTION public.get_my_marketer_dashboard(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_marketer_dashboard(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.list_my_marketer_businesses(text, text, text, text, text, uuid, text, int, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.list_my_marketer_businesses(text, text, text, text, text, uuid, text, int, int) TO authenticated;

REVOKE ALL ON FUNCTION public.get_my_marketer_business_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_my_marketer_business_detail(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.add_my_marketer_business_note(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.add_my_marketer_business_note(uuid, text) TO authenticated;

REVOKE ALL ON FUNCTION public.update_my_marketer_payout_details(text, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_my_marketer_payout_details(text, text, text, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.request_marketer_payout(text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.request_marketer_payout(text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_search_accounts_for_marketer(text, int) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_search_accounts_for_marketer(text, int) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_assign_marketer(uuid, text, text, text, text, boolean, int, numeric, numeric, numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_assign_marketer(uuid, text, text, text, text, boolean, int, numeric, numeric, numeric) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_set_marketer_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_marketer_status(uuid, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_create_or_renew_marketer_contract(uuid, int, text, numeric, numeric, numeric, text, timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_create_or_renew_marketer_contract(uuid, int, text, numeric, numeric, numeric, text, timestamptz) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_cancel_marketer_contract(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_cancel_marketer_contract(uuid, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_update_marketer_compensation_rule(uuid, text, numeric, text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_marketer_compensation_rule(uuid, text, numeric, text, boolean, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_get_marketer_overview(timestamptz, timestamptz, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_marketer_overview(timestamptz, timestamptz, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_get_marketer_detail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_marketer_detail(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_verify_attributed_business(uuid, text, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_verify_attributed_business(uuid, text, text, boolean) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_review_marketer_milestone(uuid, text, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_marketer_milestone(uuid, text, text, boolean) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_review_marketer_earning(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_marketer_earning(uuid, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_review_marketer_payment_request(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_marketer_payment_request(uuid, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_complete_marketer_payout(uuid, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_complete_marketer_payout(uuid, text, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_review_marketer_fraud_flag(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_marketer_fraud_flag(uuid, text, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_reassign_marketer_attribution(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reassign_marketer_attribution(uuid, uuid, text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_add_marketer_note(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_add_marketer_note(uuid, text, text) TO authenticated;


-- 10. MIGRATION TRACKING REGISTRATION
-- ----------------------------------------------------------------------------

INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261115235500', '0055_phase_5_marketer_acquisition_and_crm.sql')
ON CONFLICT (version) DO NOTHING;
