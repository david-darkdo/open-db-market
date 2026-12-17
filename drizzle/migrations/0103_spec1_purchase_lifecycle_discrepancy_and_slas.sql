-- Migration 0103: Specification 1 — Custom Purchase Lifecycle, Discrepancy Review, Independent Dual Review, RBAC RPCs & SLAs
-- Authoritative ledger version: 20261217030300

-- ============================================================================
-- 1. Extend coin_purchase_orders & Policies
-- ============================================================================
ALTER TABLE public.coin_purchase_orders
  ADD COLUMN IF NOT EXISTS wallet_id uuid REFERENCES public.wallets(id) ON DELETE RESTRICT,
  ADD COLUMN IF NOT EXISTS country_code text REFERENCES public.countries(code),
  ADD COLUMN IF NOT EXISTS locked_rate_per_coin numeric(14, 4),
  ADD COLUMN IF NOT EXISTS rate_locked_until timestamptz,
  ADD COLUMN IF NOT EXISTS is_custom_amount boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS bank_settlement_reference text,
  ADD COLUMN IF NOT EXISTS verified_amount numeric(12, 2),
  ADD COLUMN IF NOT EXISTS verified_currency text,
  ADD COLUMN IF NOT EXISTS calculated_coins bigint,
  ADD COLUMN IF NOT EXISTS uncredited_fiat_remainder numeric(12, 2) NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS discrepancy_coins bigint NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS discrepancy_review_required boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS discrepancy_status text NOT NULL DEFAULT 'none',
  ADD COLUMN IF NOT EXISTS discrepancy_reviewed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS discrepancy_reviewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS discrepancy_notes text,
  ADD COLUMN IF NOT EXISTS requires_second_review boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS first_reviewed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS first_reviewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS first_review_notes text,
  ADD COLUMN IF NOT EXISTS claimed_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS claimed_at timestamptz,
  ADD COLUMN IF NOT EXISTS rejected_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS rejected_at timestamptz,
  ADD COLUMN IF NOT EXISTS rejection_reason text,
  ADD COLUMN IF NOT EXISTS sla_45m_notified_at timestamptz,
  ADD COLUMN IF NOT EXISTS sla_1h_customer_notified_at timestamptz,
  ADD COLUMN IF NOT EXISTS sla_2h_owner_escalated_at timestamptz;

ALTER TABLE public.coin_purchase_orders
  DROP CONSTRAINT IF EXISTS coin_purchase_discrepancy_status_check,
  DROP CONSTRAINT IF EXISTS coin_purchase_independent_second_review;

ALTER TABLE public.coin_purchase_orders
  ADD CONSTRAINT coin_purchase_discrepancy_status_check
  CHECK (discrepancy_status IN ('none', 'flagged', 'reviewed')),
  ADD CONSTRAINT coin_purchase_independent_second_review
  CHECK (
    status <> 'completed'
    OR NOT requires_second_review
    OR (first_reviewed_by IS NOT NULL AND verified_by IS NOT NULL AND verified_by <> first_reviewed_by)
  );

DROP INDEX IF EXISTS public.uq_open_coin_order_per_user;
CREATE UNIQUE INDEX uq_open_coin_order_per_user
  ON public.coin_purchase_orders (user_id)
  WHERE status IN ('pending', 'processing', 'proof_submitted', 'under_review', 'awaiting_second_review');

DROP INDEX IF EXISTS public.uq_coin_order_bank_ref;
CREATE UNIQUE INDEX uq_coin_order_bank_ref
  ON public.coin_purchase_orders (upper(btrim(bank_settlement_reference)))
  WHERE bank_settlement_reference IS NOT NULL
    AND status IN ('awaiting_second_review', 'completed');

-- Update RLS on coin_purchase_orders & receiving_bank_accounts so payment_reviewer / support can read
DROP POLICY IF EXISTS "Users can view own purchase orders" ON public.coin_purchase_orders;
CREATE POLICY "Users can view own purchase orders" ON public.coin_purchase_orders
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR public.is_support_reader());

-- Protect rates/packages/rules from non-owner updates at RLS level
DROP POLICY IF EXISTS "Admins can manage currency rates" ON public.coin_currency_rates;
CREATE POLICY "Admins can manage currency rates" ON public.coin_currency_rates
  FOR ALL USING (public.is_owner()) WITH CHECK (public.is_owner());

DROP POLICY IF EXISTS "Admins can manage coin packages" ON public.coin_packages;
CREATE POLICY "Admins can manage coin packages" ON public.coin_packages
  FOR ALL USING (public.is_owner()) WITH CHECK (public.is_owner());

DROP POLICY IF EXISTS "Admins can manage activity rules" ON public.coin_activity_rules;
CREATE POLICY "Admins can manage activity rules" ON public.coin_activity_rules
  FOR ALL USING (public.is_owner()) WITH CHECK (public.is_owner());

DROP POLICY IF EXISTS "Admins can view audit logs" ON public.coin_audit_logs;
CREATE POLICY "Admins can view audit logs" ON public.coin_audit_logs
  FOR SELECT USING (public.is_support_reader());

-- ============================================================================
-- 2. Custom & Quick-Package Order Creation + User Cancel
-- ============================================================================
DROP FUNCTION IF EXISTS public.create_coin_purchase_order(uuid, text);

CREATE OR REPLACE FUNCTION public.create_coin_purchase_order(
  p_package_id uuid DEFAULT NULL::uuid,
  p_custom_amount numeric DEFAULT NULL::numeric,
  p_custom_coins bigint DEFAULT NULL::bigint,
  p_country_code text DEFAULT NULL::text,
  p_payment_channel text DEFAULT 'bank_transfer'::text,
  p_idempotency_key text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_wallet public.wallets;
  v_pkg public.coin_packages;
  v_rate public.coin_currency_rates;
  v_flags jsonb;
  v_country text;
  v_coins bigint;
  v_amount numeric(12, 2);
  v_is_custom boolean := false;
  v_ref text;
  v_idemp text;
  v_order public.coin_purchase_orders;
  v_existing public.coin_purchase_orders;
  v_open_order public.coin_purchase_orders;
  v_rejected_7d int := 0;
  v_banks jsonb := '[]'::jsonb;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED: Sign in to buy Zitro Coins';
  END IF;

  v_flags := public.get_coin_emergency_flags();
  IF coalesce((v_flags->>'coin_purchases_held')::boolean, false) THEN
    RAISE EXCEPTION 'PURCHASES_HELD: Coin purchases are temporarily paused by platform operations';
  END IF;

  v_idemp := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  IF v_idemp IS NOT NULL THEN
    SELECT * INTO v_existing FROM public.coin_purchase_orders WHERE idempotency_key = v_idemp;
    IF v_existing.id IS NOT NULL THEN
      IF v_existing.user_id <> v_user_id THEN
        RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT';
      END IF;
      RETURN jsonb_build_object(
        'order_id', v_existing.id,
        'reference', v_existing.payment_reference,
        'coins_purchased', v_existing.coins_purchased,
        'total_coins', v_existing.total_coins,
        'price_amount', v_existing.price_amount,
        'currency_code', v_existing.currency_code,
        'country_code', v_existing.country_code,
        'locked_rate_per_coin', v_existing.locked_rate_per_coin,
        'rate_locked_until', v_existing.rate_locked_until,
        'status', v_existing.status
      );
    END IF;
  END IF;

  PERFORM public.get_or_create_wallet(v_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_user_id FOR UPDATE;

  IF v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE: Your wallet is currently %', v_wallet.status;
  END IF;

  IF v_wallet.purchase_hold THEN
    RAISE EXCEPTION 'PURCHASE_HOLD: Your account is under manual compliance review before placing coin orders';
  END IF;

  SELECT count(*) INTO v_rejected_7d
  FROM public.coin_purchase_orders
  WHERE user_id = v_user_id
    AND status = 'rejected'
    AND coalesce(rejected_at, updated_at, created_at) >= now() - interval '7 days';

  IF v_rejected_7d >= 3 THEN
    UPDATE public.wallets
    SET purchase_hold = true,
        purchase_hold_reason = 'Three rejected payment proofs within 7 days',
        purchase_hold_at = coalesce(purchase_hold_at, now()),
        updated_at = now()
    WHERE id = v_wallet.id;
    RAISE EXCEPTION 'PURCHASE_HOLD: Three payment proofs were rejected in the past 7 days. Manual review required.';
  END IF;

  SELECT * INTO v_open_order
  FROM public.coin_purchase_orders
  WHERE user_id = v_user_id
    AND status IN ('pending', 'processing', 'proof_submitted', 'under_review', 'awaiting_second_review')
  LIMIT 1;

  IF v_open_order.id IS NOT NULL THEN
    RAISE EXCEPTION 'OPEN_ORDER_EXISTS: You already have an active order (%) in % status. Complete or cancel it before starting a new order.', v_open_order.payment_reference, v_open_order.status;
  END IF;

  IF p_package_id IS NOT NULL THEN
    SELECT * INTO v_pkg FROM public.coin_packages WHERE id = p_package_id AND is_active = true;
    IF v_pkg.id IS NULL THEN
      RAISE EXCEPTION 'PACKAGE_NOT_FOUND_OR_INACTIVE: Selected package is no longer available';
    END IF;
    IF coalesce(v_pkg.bonus_coins, 0) <> 0 THEN
      RAISE EXCEPTION 'PACKAGE_INVALID: Promotional bonus packages are disabled';
    END IF;

    SELECT * INTO v_rate
    FROM public.coin_currency_rates
    WHERE currency_code = v_pkg.currency_code
      AND (p_country_code IS NULL OR upper(country_code) = upper(btrim(p_country_code)))
      AND is_active = true
      AND effective_to IS NULL
    LIMIT 1;

    IF v_rate.id IS NULL THEN
      RAISE EXCEPTION 'COUNTRY_PURCHASES_INACTIVE: Coin purchases in % are currently inactive', coalesce(p_country_code, v_pkg.currency_code);
    END IF;

    v_coins := v_pkg.coin_amount;
    v_amount := v_pkg.price_amount;
    v_is_custom := false;
    v_country := v_rate.country_code;
  ELSE
    v_country := upper(coalesce(nullif(btrim(p_country_code), ''), v_wallet.billing_country_code, 'NG'));

    SELECT * INTO v_rate
    FROM public.coin_currency_rates
    WHERE upper(country_code) = v_country
      AND is_active = true
      AND effective_to IS NULL
    LIMIT 1;

    IF v_rate.id IS NULL THEN
      RAISE EXCEPTION 'COUNTRY_PURCHASES_INACTIVE: Coin purchases for country % are currently inactive pending payment readiness', v_country;
    END IF;

    v_is_custom := true;

    IF p_custom_amount IS NOT NULL THEN
      IF p_custom_amount <= 0 THEN
        RAISE EXCEPTION 'INVALID_AMOUNT: Purchase amount must be positive';
      END IF;
      IF mod(p_custom_amount, v_rate.price_per_coin) <> 0 THEN
        RAISE EXCEPTION 'INVALID_AMOUNT_INCREMENT: Amount (% %) must be an exact multiple of % % per coin. Whole coins only.',
          p_custom_amount, v_rate.currency_code, v_rate.currency_symbol, v_rate.price_per_coin;
      END IF;
      v_coins := (p_custom_amount / v_rate.price_per_coin)::bigint;
      v_amount := round(p_custom_amount, 2);
      IF p_custom_coins IS NOT NULL AND p_custom_coins <> v_coins THEN
        RAISE EXCEPTION 'AMOUNT_COIN_MISMATCH: Calculated coins (%) do not match requested coins (%)', v_coins, p_custom_coins;
      END IF;
    ELSIF p_custom_coins IS NOT NULL THEN
      IF p_custom_coins <= 0 THEN
        RAISE EXCEPTION 'INVALID_COIN_AMOUNT: Coin quantity must be positive';
      END IF;
      v_coins := p_custom_coins;
      v_amount := round(v_coins::numeric * v_rate.price_per_coin, 2);
    ELSE
      RAISE EXCEPTION 'PURCHASE_INPUT_REQUIRED: Select a quick package or enter a custom amount';
    END IF;

    IF v_coins < v_rate.min_coins_purchase THEN
      RAISE EXCEPTION 'MINIMUM_PURCHASE_REQUIRED: Minimum purchase is % coins (% %)',
        v_rate.min_coins_purchase, v_rate.currency_symbol, (v_rate.min_coins_purchase * v_rate.price_per_coin);
    END IF;

    IF v_rate.max_coins_purchase IS NOT NULL AND v_coins > v_rate.max_coins_purchase THEN
      RAISE EXCEPTION 'MAX_PURCHASE_EXCEEDED: Maximum purchase is % coins', v_rate.max_coins_purchase;
    END IF;
  END IF;

  v_ref := 'ZTC-ORD-' || to_char(now(), 'YYMMDD') || '-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6));
  IF v_idemp IS NULL THEN
    v_idemp := 'ord_' || v_ref;
  END IF;

  INSERT INTO public.coin_purchase_orders (
    user_id, wallet_id, package_id, coins_purchased, bonus_coins, total_coins,
    country_code, currency_code, price_amount, locked_rate_per_coin, rate_locked_until,
    is_custom_amount, applied_rate_snapshot, payment_channel, payment_reference,
    status, requires_second_review, idempotency_key
  ) VALUES (
    v_user_id,
    v_wallet.id,
    v_pkg.id,
    v_coins::int,
    0,
    v_coins::int,
    v_country,
    v_rate.currency_code,
    v_amount,
    v_rate.price_per_coin,
    now() + interval '24 hours',
    v_is_custom,
    jsonb_build_object(
      'country_code', v_country,
      'currency_code', v_rate.currency_code,
      'currency_symbol', v_rate.currency_symbol,
      'rate_price_per_coin', v_rate.price_per_coin,
      'min_coins_purchase', v_rate.min_coins_purchase,
      'package_title', v_pkg.title,
      'is_custom', v_is_custom,
      'locked_at', now(),
      'locked_until', now() + interval '24 hours'
    ),
    coalesce(nullif(btrim(p_payment_channel), ''), 'bank_transfer'),
    v_ref,
    'pending',
    (v_rate.currency_code = 'NGN' AND v_amount >= 100000),
    v_idemp
  ) RETURNING * INTO v_order;

  UPDATE public.wallets
  SET billing_country_code = coalesce(billing_country_code, v_country),
      updated_at = now()
  WHERE id = v_wallet.id;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', id, 'bank_name', bank_name, 'account_name', account_name,
    'account_number', account_number, 'currency_code', currency_code,
    'instructions', instructions
  ) ORDER BY sort_order ASC), '[]'::jsonb)
  INTO v_banks
  FROM public.receiving_bank_accounts
  WHERE is_active = true
    AND upper(currency_code) = upper(v_rate.currency_code);

  RETURN jsonb_build_object(
    'order_id', v_order.id,
    'reference', v_order.payment_reference,
    'package_title', coalesce(v_pkg.title, 'Custom Purchase'),
    'coins_purchased', v_order.coins_purchased,
    'total_coins', v_order.total_coins,
    'price_amount', v_order.price_amount,
    'currency_code', v_order.currency_code,
    'country_code', v_order.country_code,
    'locked_rate_per_coin', v_order.locked_rate_per_coin,
    'rate_locked_until', v_order.rate_locked_until,
    'status', v_order.status,
    'receiving_accounts', v_banks
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_coin_purchase_order(uuid, numeric, bigint, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_coin_purchase_order(uuid, numeric, bigint, text, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.cancel_coin_purchase_order(
  p_order_id uuid,
  p_reason text DEFAULT 'Cancelled by user before payment'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_order public.coin_purchase_orders;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;
  IF v_order.user_id <> v_user_id AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'ACCESS_DENIED';
  END IF;
  IF v_order.status <> 'pending' THEN
    RAISE EXCEPTION 'ORDER_CANNOT_BE_CANCELLED: Only unpaid pending orders without proof can be cancelled (current status: %)', v_order.status;
  END IF;

  UPDATE public.coin_purchase_orders
  SET status = 'cancelled',
      verification_notes = coalesce(nullif(btrim(p_reason), ''), 'Cancelled by customer before proof submission'),
      updated_at = now()
  WHERE id = v_order.id;

  RETURN jsonb_build_object('success', true, 'order_id', v_order.id, 'status', 'cancelled');
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_coin_purchase_order(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_coin_purchase_order(uuid, text) TO authenticated, service_role;

-- Update submit_coin_purchase_proof to also reject expired pending orders
CREATE OR REPLACE FUNCTION public.submit_coin_purchase_proof(
  p_order_id uuid,
  p_proof_media_id uuid,
  p_customer_narration text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_media public.media_assets;
  v_rejected_7d int := 0;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.user_id <> v_user_id THEN
    RAISE EXCEPTION 'ACCESS_DENIED: You cannot submit payment proof for another user''s order';
  END IF;

  IF v_order.status <> 'pending' THEN
    RAISE EXCEPTION 'ORDER_NOT_PENDING: Cannot submit proof for order in % status', v_order.status;
  END IF;

  IF v_order.rate_locked_until IS NOT NULL AND v_order.rate_locked_until < now() THEN
    UPDATE public.coin_purchase_orders SET status = 'expired', updated_at = now() WHERE id = v_order.id;
    RAISE EXCEPTION 'ORDER_EXPIRED: Your 24-hour rate lock expired before proof upload. Please create a fresh order.';
  END IF;

  SELECT count(*) INTO v_rejected_7d
  FROM public.coin_purchase_orders
  WHERE user_id = v_user_id
    AND status = 'rejected'
    AND coalesce(rejected_at, updated_at, created_at) >= now() - interval '7 days';

  IF v_rejected_7d >= 3 THEN
    RAISE EXCEPTION 'PURCHASE_HOLD: Too many rejected payment proofs in the past 7 days. Manual compliance review required.';
  END IF;

  SELECT * INTO v_media FROM public.media_assets WHERE id = p_proof_media_id;
  IF v_media.id IS NULL THEN
    RAISE EXCEPTION 'MEDIA_ASSET_NOT_FOUND: The uploaded receipt image could not be verified';
  END IF;

  IF v_media.owner_user_id IS DISTINCT FROM v_user_id
     AND NOT (v_media.seller_id IS NOT NULL AND public.owns_seller(v_media.seller_id)) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Receipt image does not belong to your account';
  END IF;

  UPDATE public.coin_purchase_orders
  SET proof_media_id = p_proof_media_id,
      status = 'proof_submitted',
      proof_submitted_at = now(),
      verification_notes = nullif(btrim(coalesce(p_customer_narration, '')), ''),
      metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'customer_narration', nullif(btrim(coalesce(p_customer_narration, '')), ''),
        'proof_submitted_at', now()
      ),
      updated_at = now()
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  RETURN jsonb_build_object(
    'success', true,
    'order_id', v_order.id,
    'status', v_order.status,
    'payment_reference', v_order.payment_reference
  );
END;
$$;

-- ============================================================================
-- 3. Payment Verification, Bank Discrepancy (>20), Independent 2nd Review (>=₦100k), Rejection & Hold
-- ============================================================================
CREATE OR REPLACE FUNCTION public.claim_coin_purchase_order(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.coin_purchase_orders;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_payment_reviewer() THEN
    RAISE EXCEPTION 'FORBIDDEN: Payment reviewer or owner role required';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.status NOT IN ('proof_submitted', 'under_review', 'processing') THEN
    RAISE EXCEPTION 'ORDER_NOT_CLAIMABLE: Order status is %', v_order.status;
  END IF;

  UPDATE public.coin_purchase_orders
  SET status = 'under_review',
      claimed_by = coalesce(claimed_by, v_actor),
      claimed_at = coalesce(claimed_at, now()),
      updated_at = now()
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  RETURN jsonb_build_object('success', true, 'order_id', v_order.id, 'status', v_order.status, 'claimed_by', v_order.claimed_by);
END;
$$;

REVOKE ALL ON FUNCTION public.claim_coin_purchase_order(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_coin_purchase_order(uuid) TO authenticated, service_role;

DROP FUNCTION IF EXISTS public.verify_and_credit_purchase_order(uuid, numeric, text, text);

CREATE OR REPLACE FUNCTION public.verify_and_credit_purchase_order(
  p_order_id uuid,
  p_verified_amount numeric,
  p_verified_currency text,
  p_bank_settlement_reference text,
  p_verification_notes text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_tx public.coin_transactions;
  v_locked_rate numeric;
  v_calculated_coins bigint;
  v_uncredited_remainder numeric(12, 2);
  v_coin_diff bigint;
  v_discrepancy_flagged boolean;
  v_needs_second_review boolean;
  v_clean_bank_ref text := nullif(btrim(coalesce(p_bank_settlement_reference, '')), '');
  v_clean_notes text := nullif(btrim(coalesce(p_verification_notes, '')), '');
  v_reviewer_rec RECORD;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
     AND NOT public.is_payment_reviewer() THEN
    RAISE EXCEPTION 'FORBIDDEN: Payment reviewer or owner role required to verify purchase orders';
  END IF;

  IF p_verified_amount IS NULL OR p_verified_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_VERIFIED_AMOUNT: Actual bank amount received must be greater than zero';
  END IF;

  IF v_clean_bank_ref IS NULL OR char_length(v_clean_bank_ref) < 3 THEN
    RAISE EXCEPTION 'BANK_REFERENCE_REQUIRED: Bank settlement reference is mandatory (receipt image alone is insufficient)';
  END IF;

  IF v_clean_notes IS NULL OR char_length(v_clean_notes) < 3 THEN
    RAISE EXCEPTION 'VERIFICATION_NOTES_REQUIRED: Please enter verification notes';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.status = 'completed' THEN
    RETURN jsonb_build_object(
      'success', true,
      'status', 'completed',
      'order_id', v_order.id,
      'total_coins', coalesce(v_order.calculated_coins, v_order.total_coins),
      'transaction_id', v_order.credit_transaction_id,
      'message', 'Order already verified and credited'
    );
  END IF;

  IF v_order.status NOT IN ('pending', 'processing', 'proof_submitted', 'under_review') THEN
    RAISE EXCEPTION 'ORDER_INVALID_STATUS: Cannot verify order in % status', v_order.status;
  END IF;

  IF upper(coalesce(p_verified_currency, '')) <> upper(v_order.currency_code) THEN
    RAISE EXCEPTION 'CURRENCY_MISMATCH: Verified currency (%) does not match order currency (%)', p_verified_currency, v_order.currency_code;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.coin_purchase_orders o
    WHERE o.id <> v_order.id
      AND o.bank_settlement_reference IS NOT NULL
      AND upper(btrim(o.bank_settlement_reference)) = upper(v_clean_bank_ref)
      AND o.status IN ('awaiting_second_review', 'completed')
  ) THEN
    RAISE EXCEPTION 'DUPLICATE_BANK_REFERENCE: Bank settlement reference % has already been used on another order', v_clean_bank_ref;
  END IF;

  v_locked_rate := coalesce(
    v_order.locked_rate_per_coin,
    nullif((v_order.applied_rate_snapshot->>'rate_price_per_coin')::numeric, 0),
    v_order.price_amount / greatest(v_order.total_coins, 1)
  );
  IF v_locked_rate IS NULL OR v_locked_rate <= 0 THEN
    RAISE EXCEPTION 'MISSING_LOCKED_RATE: Order has no valid locked exchange rate';
  END IF;

  -- Whole-coin floor calculation using locked rate; never round up or silently discard fiat remainder
  v_calculated_coins := floor(p_verified_amount / v_locked_rate)::bigint;
  IF v_calculated_coins < 1 THEN
    RAISE EXCEPTION 'VERIFIED_AMOUNT_BELOW_ONE_COIN: Settled bank amount (%) supports 0 whole coins at rate %; reject and refund if invalid.', p_verified_amount, v_locked_rate;
  END IF;

  v_uncredited_remainder := round(p_verified_amount - (v_calculated_coins::numeric * v_locked_rate), 2);
  v_coin_diff := v_calculated_coins - v_order.total_coins;
  v_discrepancy_flagged := (abs(v_coin_diff) > 20);
  v_needs_second_review := (
    upper(v_order.currency_code) = 'NGN'
    AND (v_order.price_amount >= 100000 OR p_verified_amount >= 100000)
  );

  IF v_actor IS NULL THEN
    SELECT ur.user_id INTO v_actor FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;
  END IF;

  IF v_needs_second_review THEN
    UPDATE public.coin_purchase_orders
    SET status = 'awaiting_second_review',
        requires_second_review = true,
        claimed_by = coalesce(claimed_by, v_actor),
        claimed_at = coalesce(claimed_at, now()),
        first_reviewed_by = v_actor,
        first_reviewed_at = now(),
        first_review_notes = v_clean_notes,
        bank_settlement_reference = v_clean_bank_ref,
        verified_amount = p_verified_amount,
        verified_currency = upper(p_verified_currency),
        calculated_coins = v_calculated_coins,
        uncredited_fiat_remainder = v_uncredited_remainder,
        discrepancy_coins = v_coin_diff,
        discrepancy_review_required = v_discrepancy_flagged,
        discrepancy_status = CASE WHEN v_discrepancy_flagged THEN 'flagged' ELSE 'none' END,
        verification_notes = v_clean_notes,
        updated_at = now()
    WHERE id = v_order.id;

    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_actor,
      'coin_purchase_first_review_passed',
      'coin_purchase_orders',
      v_order.id::text,
      jsonb_build_object('status', v_order.status, 'expected_amount', v_order.price_amount, 'expected_coins', v_order.total_coins),
      jsonb_build_object(
        'status', 'awaiting_second_review',
        'verified_amount', p_verified_amount,
        'calculated_coins', v_calculated_coins,
        'uncredited_fiat_remainder', v_uncredited_remainder,
        'discrepancy_coins', v_coin_diff,
        'discrepancy_review_required', v_discrepancy_flagged,
        'bank_settlement_reference', v_clean_bank_ref
      ),
      v_clean_notes
    );

    -- Notify independent eligible reviewers (never self-notify first_reviewed_by)
    FOR v_reviewer_rec IN
      SELECT DISTINCT g.user_id
      FROM public.staff_role_grants g
      WHERE g.role IN ('owner', 'payment_reviewer')
        AND g.is_active = true
        AND g.user_id <> v_actor
    LOOP
      PERFORM public.emit_user_notification(
        v_reviewer_rec.user_id, 'coin_order_second_review_required', 'zitro',
        'Large coin purchase awaiting second review',
        'Order ' || v_order.payment_reference || ' (' || v_calculated_coins::text || ' coins) passed first review and requires an independent second reviewer.',
        v_actor, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/admin/coins?tab=orders', false,
        jsonb_build_object('order_id', v_order.id, 'calculated_coins', v_calculated_coins),
        'notif_order_2nd_' || v_order.id::text || '_' || v_reviewer_rec.user_id::text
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

  -- Direct single-review approval (< ₦100,000)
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
      'verified_currency', upper(p_verified_currency),
      'expected_coins', v_order.total_coins,
      'calculated_coins', v_calculated_coins,
      'uncredited_fiat_remainder', v_uncredited_remainder,
      'discrepancy_coins', v_coin_diff,
      'discrepancy_review_required', v_discrepancy_flagged,
      'verified_by', v_actor,
      'verification_notes', v_clean_notes
    ),
    'platform_purchase'
  );

  UPDATE public.coin_purchase_orders
  SET status = 'completed',
      claimed_by = coalesce(claimed_by, v_actor),
      claimed_at = coalesce(claimed_at, now()),
      verified_at = now(),
      verified_by = v_actor,
      credited_at = now(),
      credit_transaction_id = v_tx.id,
      transaction_id = v_tx.id,
      bank_settlement_reference = v_clean_bank_ref,
      verified_amount = p_verified_amount,
      verified_currency = upper(p_verified_currency),
      calculated_coins = v_calculated_coins,
      uncredited_fiat_remainder = v_uncredited_remainder,
      discrepancy_coins = v_coin_diff,
      discrepancy_review_required = v_discrepancy_flagged,
      discrepancy_status = CASE WHEN v_discrepancy_flagged THEN 'flagged' ELSE 'none' END,
      verification_notes = v_clean_notes,
      updated_at = now()
  WHERE id = v_order.id;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_actor,
    'verify_coin_purchase',
    'coin_purchase_orders',
    v_order.id::text,
    jsonb_build_object('status', v_order.status, 'expected_amount', v_order.price_amount, 'expected_coins', v_order.total_coins),
    jsonb_build_object(
      'status', 'completed',
      'credit_tx_id', v_tx.id,
      'verified_amount', p_verified_amount,
      'calculated_coins', v_calculated_coins,
      'uncredited_fiat_remainder', v_uncredited_remainder,
      'discrepancy_coins', v_coin_diff,
      'discrepancy_review_required', v_discrepancy_flagged,
      'bank_settlement_reference', v_clean_bank_ref
    ),
    v_clean_notes
  );

  PERFORM public.emit_user_notification(
    v_order.user_id, 'coin_purchase_credited', 'zitro',
    v_calculated_coins::text || ' Zitro Coins credited',
    'Bank payment confirmed for order ' || v_order.payment_reference || '. Your wallet has been credited with ' || v_calculated_coins::text || ' purchased coins.',
    NULL, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/wallet', false,
    jsonb_build_object('order_id', v_order.id, 'coins', v_calculated_coins, 'discrepancy_coins', v_coin_diff),
    'notif_order_credited_' || v_order.id::text
  );

  IF v_discrepancy_flagged THEN
    FOR v_reviewer_rec IN
      SELECT DISTINCT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true
    LOOP
      PERFORM public.emit_user_notification(
        v_reviewer_rec.user_id, 'payment_discrepancy_flagged', 'zitro',
        'Discrepancy (>20 coins) on order ' || v_order.payment_reference,
        'Expected ' || v_order.total_coins::text || ' coins (' || v_order.price_amount::text || '), settled ' || v_calculated_coins::text || ' coins (' || p_verified_amount::text || '). Remainder: ' || v_uncredited_remainder::text || '.',
        v_actor, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/admin/coins?tab=orders', false,
        jsonb_build_object('order_id', v_order.id, 'discrepancy_coins', v_coin_diff),
        'notif_order_disc_' || v_order.id::text || '_' || v_reviewer_rec.user_id::text
      );
    END LOOP;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'status', 'completed',
    'order_id', v_order.id,
    'total_coins', v_calculated_coins,
    'uncredited_fiat_remainder', v_uncredited_remainder,
    'discrepancy_coins', v_coin_diff,
    'discrepancy_review_required', v_discrepancy_flagged,
    'transaction_id', v_tx.id
  );
END;
$$;

REVOKE ALL ON FUNCTION public.verify_and_credit_purchase_order(uuid, numeric, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_and_credit_purchase_order(uuid, numeric, text, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.confirm_second_review_purchase_order(
  p_order_id uuid,
  p_notes text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_tx public.coin_transactions;
  v_clean_notes text := nullif(btrim(coalesce(p_notes, '')), '');
  v_owner_rec RECORD;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
     AND NOT public.is_payment_reviewer() THEN
    RAISE EXCEPTION 'FORBIDDEN: Authorized payment reviewer or owner required';
  END IF;

  IF v_clean_notes IS NULL OR char_length(v_clean_notes) < 5 THEN
    RAISE EXCEPTION 'SECOND_REVIEW_NOTES_REQUIRED: Independent second review notes (5+ chars) required';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.status = 'completed' THEN
    RETURN jsonb_build_object('success', true, 'status', 'completed', 'order_id', v_order.id, 'total_coins', v_order.calculated_coins);
  END IF;

  IF v_order.status <> 'awaiting_second_review' THEN
    RAISE EXCEPTION 'ORDER_NOT_AWAITING_SECOND_REVIEW: Status is %', v_order.status;
  END IF;

  -- Strictly disallow self-review (even by Owner)
  IF v_actor IS NULL OR v_actor = v_order.first_reviewed_by THEN
    RAISE EXCEPTION 'INDEPENDENT_SECOND_REVIEW_REQUIRED: A different authorized reviewer must perform the second review before crediting';
  END IF;

  IF v_order.calculated_coins IS NULL OR v_order.calculated_coins < 1 THEN
    RAISE EXCEPTION 'INVALID_CALCULATED_COINS';
  END IF;

  PERFORM set_config('app.trusted_payment_service', 'true', true);

  v_tx := public.credit_coins(
    v_order.user_id,
    v_order.calculated_coins,
    'purchase',
    'credit_order_' || v_order.id::text,
    'Coin Purchase Order: ' || v_order.payment_reference,
    jsonb_build_object(
      'origin_type', 'purchased',
      'country_code', coalesce(v_order.country_code, 'NG'),
      'order_id', v_order.id,
      'package_id', v_order.package_id,
      'bank_settlement_reference', v_order.bank_settlement_reference,
      'expected_amount', v_order.price_amount,
      'verified_amount', v_order.verified_amount,
      'verified_currency', v_order.verified_currency,
      'expected_coins', v_order.total_coins,
      'calculated_coins', v_order.calculated_coins,
      'uncredited_fiat_remainder', v_order.uncredited_fiat_remainder,
      'discrepancy_coins', v_order.discrepancy_coins,
      'first_reviewed_by', v_order.first_reviewed_by,
      'second_reviewed_by', v_actor
    ),
    'platform_purchase'
  );

  UPDATE public.coin_purchase_orders
  SET status = 'completed',
      verified_at = now(),
      verified_by = v_actor,
      credited_at = now(),
      credit_transaction_id = v_tx.id,
      transaction_id = v_tx.id,
      verification_notes = coalesce(first_review_notes, '') || ' | 2nd Review: ' || v_clean_notes,
      updated_at = now()
  WHERE id = v_order.id;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_actor,
    'confirm_second_review_coin_purchase',
    'coin_purchase_orders',
    v_order.id::text,
    jsonb_build_object('status', 'awaiting_second_review', 'first_reviewed_by', v_order.first_reviewed_by),
    jsonb_build_object('status', 'completed', 'verified_by', v_actor, 'credit_tx_id', v_tx.id, 'calculated_coins', v_order.calculated_coins),
    v_clean_notes
  );

  PERFORM public.emit_user_notification(
    v_order.user_id, 'coin_purchase_credited', 'zitro',
    v_order.calculated_coins::text || ' Zitro Coins credited',
    'Independent verification complete for large order ' || v_order.payment_reference || '. Credited ' || v_order.calculated_coins::text || ' coins.',
    NULL, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/wallet', false,
    jsonb_build_object('order_id', v_order.id, 'coins', v_order.calculated_coins),
    'notif_order_credited_' || v_order.id::text
  );

  IF v_order.discrepancy_review_required THEN
    FOR v_owner_rec IN
      SELECT DISTINCT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true
    LOOP
      PERFORM public.emit_user_notification(
        v_owner_rec.user_id, 'payment_discrepancy_flagged', 'zitro',
        'Discrepancy (>20 coins) on large order ' || v_order.payment_reference,
        'Expected ' || v_order.total_coins::text || ' coins, settled ' || v_order.calculated_coins::text || ' coins.',
        v_actor, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/admin/coins?tab=orders', false,
        jsonb_build_object('order_id', v_order.id, 'discrepancy_coins', v_order.discrepancy_coins),
        'notif_order_disc_' || v_order.id::text || '_' || v_owner_rec.user_id::text
      );
    END LOOP;
  END IF;

  RETURN jsonb_build_object('success', true, 'status', 'completed', 'order_id', v_order.id, 'total_coins', v_order.calculated_coins, 'transaction_id', v_tx.id);
END;
$$;

REVOKE ALL ON FUNCTION public.confirm_second_review_purchase_order(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.confirm_second_review_purchase_order(uuid, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_resolve_order_discrepancy(p_order_id uuid, p_notes text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_owner_id uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_clean text := nullif(btrim(coalesce(p_notes, '')), '');
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the owner can close discrepancy reviews';
  END IF;
  IF v_clean IS NULL OR char_length(v_clean) < 5 THEN
    RAISE EXCEPTION 'AUDIT_NOTES_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  UPDATE public.coin_purchase_orders
  SET discrepancy_status = 'reviewed',
      discrepancy_reviewed_by = v_owner_id,
      discrepancy_reviewed_at = now(),
      discrepancy_notes = v_clean,
      updated_at = now()
  WHERE id = v_order.id;

  IF v_owner_id IS NULL THEN
    SELECT ur.user_id INTO v_owner_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;
  END IF;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_owner_id, 'resolve_order_discrepancy', 'coin_purchase_orders', v_order.id::text,
    jsonb_build_object('discrepancy_status', v_order.discrepancy_status, 'discrepancy_coins', v_order.discrepancy_coins),
    jsonb_build_object('discrepancy_status', 'reviewed', 'uncredited_fiat_remainder', v_order.uncredited_fiat_remainder),
    v_clean
  );

  RETURN jsonb_build_object('success', true, 'order_id', v_order.id, 'discrepancy_status', 'reviewed');
END;
$$;

REVOKE ALL ON FUNCTION public.admin_resolve_order_discrepancy(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_resolve_order_discrepancy(uuid, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_reject_coin_purchase_order(p_order_id uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_clean text := nullif(btrim(coalesce(p_reason, '')), '');
  v_rejected_7d int := 0;
  v_owner_rec RECORD;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
     AND NOT public.is_payment_reviewer() THEN
    RAISE EXCEPTION 'FORBIDDEN: Payment reviewer or owner role required';
  END IF;

  IF v_clean IS NULL OR char_length(v_clean) < 5 THEN
    RAISE EXCEPTION 'REJECTION_REASON_REQUIRED: Clear rejection explanation (5+ chars) is mandatory';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.status NOT IN ('pending', 'processing', 'proof_submitted', 'under_review', 'awaiting_second_review') THEN
    RAISE EXCEPTION 'ORDER_CANNOT_BE_REJECTED: Current status is %', v_order.status;
  END IF;

  UPDATE public.coin_purchase_orders
  SET status = 'rejected',
      rejected_by = v_actor,
      rejected_at = now(),
      rejection_reason = v_clean,
      verification_notes = v_clean,
      updated_at = now()
  WHERE id = v_order.id;

  SELECT count(*) INTO v_rejected_7d
  FROM public.coin_purchase_orders
  WHERE user_id = v_order.user_id
    AND status = 'rejected'
    AND coalesce(rejected_at, updated_at, created_at) >= now() - interval '7 days';

  IF v_rejected_7d >= 3 THEN
    UPDATE public.wallets
    SET purchase_hold = true,
        purchase_hold_reason = '3+ rejected purchase proofs within 7 days',
        purchase_hold_at = coalesce(purchase_hold_at, now()),
        updated_at = now()
    WHERE user_id = v_order.user_id;

    FOR v_owner_rec IN
      SELECT DISTINCT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true
    LOOP
      PERFORM public.emit_user_notification(
        v_owner_rec.user_id, 'coin_purchase_hold_triggered', 'zitro',
        'Account placed on purchase compliance hold',
        'Account ' || left(v_order.user_id::text, 8) || ' reached ' || v_rejected_7d::text || ' rejected coin proofs in 7 days.',
        v_actor, 'wallet', v_order.wallet_id, NULL, NULL, NULL, '/admin/coins?tab=orders', false,
        jsonb_build_object('user_id', v_order.user_id, 'rejected_7d', v_rejected_7d),
        'notif_purchase_hold_' || v_order.user_id::text || '_' || v_rejected_7d::text || '_' || v_owner_rec.user_id::text
      );
    END LOOP;
  END IF;

  IF v_actor IS NULL THEN
    SELECT ur.user_id INTO v_actor FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;
  END IF;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_actor, 'reject_coin_purchase', 'coin_purchase_orders', v_order.id::text,
    jsonb_build_object('status', v_order.status),
    jsonb_build_object('status', 'rejected', 'rejected_7d', v_rejected_7d, 'hold_triggered', v_rejected_7d >= 3),
    v_clean
  );

  PERFORM public.emit_user_notification(
    v_order.user_id, 'coin_purchase_rejected', 'zitro',
    'Payment proof rejected for ' || v_order.payment_reference,
    'Reason: ' || v_clean,
    NULL, 'coin_purchase_order', v_order.id, NULL, NULL, NULL, '/wallet', false,
    jsonb_build_object('order_id', v_order.id, 'reason', v_clean),
    'notif_order_rejected_' || v_order.id::text
  );

  RETURN jsonb_build_object('success', true, 'order_id', v_order.id, 'status', 'rejected', 'rejected_7d_count', v_rejected_7d);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_reject_coin_purchase_order(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reject_coin_purchase_order(uuid, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_clear_purchase_hold(p_user_id uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_owner_id uuid := auth.uid();
  v_clean text := nullif(btrim(coalesce(p_reason, '')), '');
  v_wallet public.wallets;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED';
  END IF;
  IF v_clean IS NULL OR char_length(v_clean) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;
  IF v_wallet.id IS NULL THEN
    RAISE EXCEPTION 'WALLET_NOT_FOUND';
  END IF;

  UPDATE public.wallets
  SET purchase_hold = false,
      purchase_hold_reason = NULL,
      purchase_hold_at = NULL,
      updated_at = now()
  WHERE id = v_wallet.id;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_owner_id, (SELECT user_id FROM public.user_roles WHERE role='admin' LIMIT 1)),
    'clear_purchase_hold', 'wallets', v_wallet.id::text,
    jsonb_build_object('purchase_hold', v_wallet.purchase_hold, 'purchase_hold_reason', v_wallet.purchase_hold_reason),
    jsonb_build_object('purchase_hold', false),
    v_clean
  );

  RETURN jsonb_build_object('success', true, 'user_id', p_user_id, 'purchase_hold', false);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_clear_purchase_hold(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_clear_purchase_hold(uuid, text) TO authenticated, service_role;

-- ============================================================================
-- 4. Audited Owner Config RPCs & Expanded Overview + Reviewer Queue RPC
-- ============================================================================
CREATE OR REPLACE FUNCTION public.admin_upsert_coin_rate(
  p_country_code text,
  p_currency_code text,
  p_currency_symbol text,
  p_price_per_coin numeric,
  p_min_coins_purchase int,
  p_is_active boolean,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_owner_id uuid := auth.uid();
  v_clean_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_country text := upper(btrim(p_country_code));
  v_curr text := upper(btrim(p_currency_code));
  v_prev public.coin_currency_rates;
  v_new public.coin_currency_rates;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can manage country coin rates';
  END IF;
  IF p_price_per_coin IS NULL OR p_price_per_coin <= 0 THEN
    RAISE EXCEPTION 'INVALID_RATE';
  END IF;
  IF p_min_coins_purchase IS NULL OR p_min_coins_purchase < 1 THEN
    RAISE EXCEPTION 'INVALID_MIN_COINS';
  END IF;
  IF v_clean_reason IS NULL OR char_length(v_clean_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  SELECT * INTO v_prev
  FROM public.coin_currency_rates
  WHERE upper(country_code) = v_country AND effective_to IS NULL
  LIMIT 1 FOR UPDATE;

  IF v_prev.id IS NOT NULL THEN
    UPDATE public.coin_currency_rates
    SET is_active = false, effective_to = now(), updated_by = v_owner_id, updated_at = now()
    WHERE id = v_prev.id;
  END IF;

  INSERT INTO public.coin_currency_rates (
    country_code, currency_code, currency_symbol, price_per_coin,
    min_coins_purchase, max_coins_purchase, is_active, effective_from, effective_to, updated_by
  ) VALUES (
    v_country, v_curr, btrim(p_currency_symbol), p_price_per_coin,
    p_min_coins_purchase, NULL, coalesce(p_is_active, false), now(), NULL, v_owner_id
  ) RETURNING * INTO v_new;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_owner_id, (SELECT user_id FROM public.user_roles WHERE role='admin' LIMIT 1)),
    'effective_date_currency_rate', 'coin_currency_rates', v_new.id::text,
    to_jsonb(v_prev), to_jsonb(v_new), v_clean_reason
  );

  RETURN to_jsonb(v_new);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_upsert_coin_rate(text, text, text, numeric, int, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_upsert_coin_rate(text, text, text, numeric, int, boolean, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_update_coin_package(
  p_package_id uuid,
  p_price_amount numeric,
  p_is_popular boolean,
  p_is_active boolean,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_owner_id uuid := auth.uid();
  v_prev public.coin_packages;
  v_new public.coin_packages;
  v_clean text := nullif(btrim(coalesce(p_reason, '')), '');
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED';
  END IF;
  IF p_price_amount IS NULL OR p_price_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_PRICE';
  END IF;
  IF v_clean IS NULL OR char_length(v_clean) < 3 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  SELECT * INTO v_prev FROM public.coin_packages WHERE id = p_package_id FOR UPDATE;
  IF v_prev.id IS NULL THEN
    RAISE EXCEPTION 'PACKAGE_NOT_FOUND';
  END IF;

  UPDATE public.coin_packages
  SET price_amount = p_price_amount,
      bonus_coins = 0,
      is_popular = coalesce(p_is_popular, false),
      is_active = coalesce(p_is_active, v_prev.is_active),
      updated_at = now()
  WHERE id = v_prev.id
  RETURNING * INTO v_new;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_owner_id, (SELECT user_id FROM public.user_roles WHERE role='admin' LIMIT 1)),
    'update_coin_package', 'coin_packages', v_new.id::text, to_jsonb(v_prev), to_jsonb(v_new), v_clean
  );

  RETURN to_jsonb(v_new);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_coin_package(uuid, numeric, boolean, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_coin_package(uuid, numeric, boolean, boolean, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_update_coin_activity_rule(
  p_rule_id uuid,
  p_coin_amount int,
  p_is_active boolean,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_owner_id uuid := auth.uid();
  v_prev public.coin_activity_rules;
  v_new public.coin_activity_rules;
  v_clean text := nullif(btrim(coalesce(p_reason, '')), '');
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED';
  END IF;
  IF p_coin_amount IS NULL OR p_coin_amount < 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT';
  END IF;
  IF v_clean IS NULL OR char_length(v_clean) < 3 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  SELECT * INTO v_prev FROM public.coin_activity_rules WHERE id = p_rule_id FOR UPDATE;
  IF v_prev.id IS NULL THEN
    RAISE EXCEPTION 'RULE_NOT_FOUND';
  END IF;

  IF v_prev.rule_kind = 'reward' AND p_coin_amount > 100 THEN
    RAISE EXCEPTION 'REWARD_LIMIT_EXCEEDED: Free coin reward rules cannot exceed 100 coins';
  END IF;

  UPDATE public.coin_activity_rules
  SET coin_amount = p_coin_amount,
      is_active = coalesce(p_is_active, v_prev.is_active),
      updated_by = v_owner_id,
      updated_at = now()
  WHERE id = v_prev.id
  RETURNING * INTO v_new;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_owner_id, (SELECT user_id FROM public.user_roles WHERE role='admin' LIMIT 1)),
    'update_coin_activity_rule', 'coin_activity_rules', v_new.id::text, to_jsonb(v_prev), to_jsonb(v_new), v_clean
  );

  RETURN to_jsonb(v_new);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_update_coin_activity_rule(uuid, int, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_update_coin_activity_rule(uuid, int, boolean, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_get_coin_overview()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_total_wallets bigint := 0;
  v_business_wallets bigint := 0;
  v_personal_wallets bigint := 0;
  v_total_circulating bigint := 0;
  v_total_reserved bigint := 0;
  v_purchased_outstanding bigint := 0;
  v_free_outstanding bigint := 0;
  v_cash_received_ngn numeric := 0;
  v_total_purchased bigint := 0;
  v_total_rewarded bigint := 0;
  v_total_spent bigint := 0;
  v_total_expired bigint := 0;
  v_total_tx_count bigint := 0;
  v_pending_orders bigint := 0;
  v_review_orders bigint := 0;
  v_second_review_orders bigint := 0;
  v_failed_orders bigint := 0;
  v_flagged_discrepancies bigint := 0;
  v_stuck_reservations bigint := 0;
  v_pending_outbox bigint := 0;
  v_dlq_outbox bigint := 0;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_support_reader() THEN
    RAISE EXCEPTION 'FORBIDDEN: Coin operations staff access required';
  END IF;

  SELECT
    count(*),
    count(*) FILTER (WHERE wallet_type = 'business'),
    count(*) FILTER (WHERE wallet_type = 'personal'),
    coalesce(sum(balance), 0),
    coalesce(sum(reserved_balance), 0)
  INTO v_total_wallets, v_business_wallets, v_personal_wallets, v_total_circulating, v_total_reserved
  FROM public.wallets;

  SELECT
    coalesce(sum(remaining_coins) FILTER (WHERE is_purchased = true), 0),
    coalesce(sum(remaining_coins) FILTER (WHERE is_purchased = false AND (expires_at IS NULL OR expires_at > now())), 0)
  INTO v_purchased_outstanding, v_free_outstanding
  FROM public.coin_lots
  WHERE remaining_coins > 0;

  SELECT
    coalesce(sum(amount) FILTER (WHERE transaction_type IN ('purchase', 'coin_purchase') AND status = 'completed'), 0),
    coalesce(sum(amount) FILTER (WHERE transaction_type IN ('reward', 'subscription_reward', 'onboarding_reward', 'referral_reward') AND status = 'completed'), 0),
    coalesce(sum(amount) FILTER (WHERE transaction_type IN ('subscription_payment', 'subscription_partial_payment', 'promotion_spend', 'activity_spend', 'gift_sent') AND status = 'completed'), 0),
    coalesce(sum(amount) FILTER (WHERE transaction_type = 'coin_expiry' AND status = 'completed'), 0),
    count(*)
  INTO v_total_purchased, v_total_rewarded, v_total_spent, v_total_expired, v_total_tx_count
  FROM public.coin_transactions;

  SELECT
    coalesce(sum(coalesce(verified_amount, price_amount)) FILTER (WHERE status = 'completed' AND currency_code = 'NGN'), 0),
    count(*) FILTER (WHERE status = 'pending'),
    count(*) FILTER (WHERE status IN ('proof_submitted', 'under_review', 'processing')),
    count(*) FILTER (WHERE status = 'awaiting_second_review'),
    count(*) FILTER (WHERE status IN ('failed', 'rejected')),
    count(*) FILTER (WHERE discrepancy_review_required = true AND discrepancy_status = 'flagged')
  INTO v_cash_received_ngn, v_pending_orders, v_review_orders, v_second_review_orders, v_failed_orders, v_flagged_discrepancies
  FROM public.coin_purchase_orders;

  SELECT count(*) INTO v_stuck_reservations
  FROM public.subscription_coin_reservations
  WHERE status = 'reserved' AND expires_at < now();

  SELECT
    count(*) FILTER (WHERE processed_at IS NULL AND disposition = 'pending'),
    count(*) FILTER (WHERE disposition = 'dlq')
  INTO v_pending_outbox, v_dlq_outbox
  FROM public.coin_event_outbox;

  RETURN jsonb_build_object(
    'total_wallets', v_total_wallets,
    'business_wallets', v_business_wallets,
    'personal_wallets', v_personal_wallets,
    'total_circulating_balance', v_total_circulating,
    'total_reserved_balance', v_total_reserved,
    'purchased_coins_outstanding_liability', v_purchased_outstanding,
    'free_coins_outstanding', v_free_outstanding,
    'cash_received_ngn', v_cash_received_ngn,
    'total_coins_purchased', v_total_purchased,
    'total_coins_rewarded', v_total_rewarded,
    'total_coins_spent', v_total_spent,
    'total_coins_expired', v_total_expired,
    'total_transactions_count', v_total_tx_count,
    'pending_purchase_orders', v_pending_orders,
    'review_queue_orders', v_review_orders,
    'second_review_orders', v_second_review_orders,
    'failed_purchase_orders', v_failed_orders,
    'flagged_discrepancies', v_flagged_discrepancies,
    'stuck_reservations', v_stuck_reservations,
    'pending_outbox_events', v_pending_outbox,
    'dlq_outbox_events', v_dlq_outbox
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_list_coin_staff_roles()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_support_reader() THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'id', g.id,
      'user_id', g.user_id,
      'email', u.email,
      'display_name', p.display_name,
      'role', g.role,
      'is_active', g.is_active,
      'reason', g.reason,
      'created_at', g.created_at,
      'revoked_at', g.revoked_at
    ) ORDER BY g.role, g.created_at DESC)
    FROM public.staff_role_grants g
    JOIN public.profiles p ON p.id = g.user_id
    LEFT JOIN auth.users u ON u.id = g.user_id
  ), '[]'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_coin_staff_roles() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_coin_staff_roles() TO authenticated, service_role;

-- ============================================================================
-- 5. 24h Pending Purchase Expiry & Review SLA Engine (45m / 1h / 2h)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.expire_due_coin_purchase_orders()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_count int := 0;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
     AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  WITH expired AS (
    UPDATE public.coin_purchase_orders
    SET status = 'expired',
        verification_notes = coalesce(verification_notes, '24-hour rate lock expired before payment proof upload'),
        updated_at = now()
    WHERE status = 'pending'
      AND rate_locked_until IS NOT NULL
      AND rate_locked_until < now()
    RETURNING id, user_id, payment_reference
  )
  SELECT count(*) INTO v_count FROM expired;

  RETURN jsonb_build_object('expired_orders', v_count, 'ran_at', now());
END;
$$;

CREATE OR REPLACE FUNCTION public.process_coin_order_slas()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  r RECORD;
  v_rev RECORD;
  v_owner RECORD;
  v_45m int := 0;
  v_1h int := 0;
  v_2h int := 0;
  v_claimer_is_owner boolean;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
     AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  FOR r IN
    SELECT * FROM public.coin_purchase_orders
    WHERE status IN ('proof_submitted', 'under_review', 'processing')
      AND coalesce(proof_submitted_at, created_at) <= now() - interval '45 minutes'
    ORDER BY coalesce(proof_submitted_at, created_at) ASC
    FOR UPDATE SKIP LOCKED
  LOOP
    -- 45m Reviewer Reminder
    IF r.sla_45m_notified_at IS NULL AND coalesce(r.proof_submitted_at, r.created_at) <= now() - interval '45 minutes' THEN
      FOR v_rev IN
        SELECT DISTINCT g.user_id FROM public.staff_role_grants g
        WHERE g.is_active = true AND g.role IN ('owner', 'payment_reviewer')
          AND (r.claimed_by IS NULL OR g.user_id = r.claimed_by)
      LOOP
        PERFORM public.emit_user_notification(
          v_rev.user_id, 'coin_order_sla_45m', 'zitro',
          '45-min review reminder: ' || r.payment_reference,
          'Order ' || r.payment_reference || ' has awaited bank verification for 45 minutes (target SLA: 1 hour).',
          NULL, 'coin_purchase_order', r.id, NULL, NULL, NULL, '/admin/coins?tab=orders', false,
          jsonb_build_object('order_id', r.id), 'notif_sla45_' || r.id::text || '_' || v_rev.user_id::text
        );
      END LOOP;
      UPDATE public.coin_purchase_orders SET sla_45m_notified_at = now(), updated_at = now() WHERE id = r.id;
      v_45m := v_45m + 1;
    END IF;

    -- 1h Customer Reassurance Update
    IF r.sla_1h_customer_notified_at IS NULL AND coalesce(r.proof_submitted_at, r.created_at) <= now() - interval '60 minutes' THEN
      PERFORM public.emit_user_notification(
        r.user_id, 'coin_order_sla_1h', 'zitro',
        'Payment verification in progress (' || r.payment_reference || ')',
        'Thank you for your patience — our payment desk is confirming your bank settlement now.',
        NULL, 'coin_purchase_order', r.id, NULL, NULL, NULL, '/wallet', false,
        jsonb_build_object('order_id', r.id), 'notif_sla1h_' || r.id::text
      );
      UPDATE public.coin_purchase_orders SET sla_1h_customer_notified_at = now(), updated_at = now() WHERE id = r.id;
      v_1h := v_1h + 1;
    END IF;

    -- 2h Owner Escalation (NEVER send David/Owner escalation for an order he is personally reviewing)
    IF r.sla_2h_owner_escalated_at IS NULL AND coalesce(r.proof_submitted_at, r.created_at) <= now() - interval '120 minutes' THEN
      v_claimer_is_owner := false;
      IF r.claimed_by IS NOT NULL THEN
        SELECT (
          coalesce(public.has_role(r.claimed_by, 'admin'), false)
          OR EXISTS (SELECT 1 FROM public.staff_role_grants g WHERE g.user_id = r.claimed_by AND g.role = 'owner' AND g.is_active = true)
        ) INTO v_claimer_is_owner;
      END IF;

      IF NOT v_claimer_is_owner THEN
        FOR v_owner IN
          SELECT DISTINCT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true
        LOOP
          PERFORM public.emit_user_notification(
            v_owner.user_id, 'coin_order_sla_2h_escalation', 'zitro',
            '2-hour SLA escalation: ' || r.payment_reference,
            'Coin purchase order ' || r.payment_reference || ' has exceeded 2 hours without verification.',
            r.claimed_by, 'coin_purchase_order', r.id, NULL, NULL, NULL, '/admin/coins?tab=orders', false,
            jsonb_build_object('order_id', r.id), 'notif_sla2h_' || r.id::text || '_' || v_owner.user_id::text
          );
        END LOOP;
      END IF;

      UPDATE public.coin_purchase_orders SET sla_2h_owner_escalated_at = now(), updated_at = now() WHERE id = r.id;
      v_2h := v_2h + 1;
    END IF;
  END LOOP;

  RETURN jsonb_build_object('reminded_45m', v_45m, 'customer_1h', v_1h, 'escalated_2h', v_2h, 'ran_at', now());
END;
$$;

REVOKE ALL ON FUNCTION public.expire_due_coin_purchase_orders() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.expire_due_coin_purchase_orders() TO service_role;

REVOKE ALL ON FUNCTION public.process_coin_order_slas() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_coin_order_slas() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'cron') THEN
    PERFORM cron.unschedule(jobname) FROM cron.job WHERE jobname IN (
      'zitro-expire-due-coin-purchase-orders',
      'zitro-process-coin-order-slas'
    );
    PERFORM cron.schedule('zitro-expire-due-coin-purchase-orders', '* * * * *', 'SELECT public.expire_due_coin_purchase_orders();');
    PERFORM cron.schedule('zitro-process-coin-order-slas', '* * * * *', 'SELECT public.process_coin_order_slas();');
  END IF;
END $$;

INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261217030300', '0103_spec1_purchase_lifecycle_discrepancy_and_slas')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
