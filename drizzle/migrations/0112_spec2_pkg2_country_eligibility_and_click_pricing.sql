-- ============================================================
-- Zitro Market — Spec 2 Package 2
-- Migration 0112: Country Eligibility, Wallet Country Confirmation & Click Pricing
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0111)
-- ============================================================

-- 1. Extend coin_currency_rates with independent capability flags
ALTER TABLE public.coin_currency_rates
  ADD COLUMN IF NOT EXISTS purchases_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS promotions_enabled boolean NOT NULL DEFAULT false;

-- Enforce that inactive rates cannot keep purchases/promotions enabled
ALTER TABLE public.coin_currency_rates
  DROP CONSTRAINT IF EXISTS coin_rates_enabled_requires_active;
ALTER TABLE public.coin_currency_rates
  ADD CONSTRAINT coin_rates_enabled_requires_active
  CHECK (is_active = true OR (purchases_enabled = false AND promotions_enabled = false));

-- 2. Effective-date Nigeria rate with explicit ₦1,000–₦200,000 (20–4,000 coins) purchase bounds
DO $$
DECLARE
  v_old public.coin_currency_rates;
  v_new public.coin_currency_rates;
  v_audit_admin uuid;
BEGIN
  SELECT coalesce(
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1),
    (SELECT ur.user_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1),
    (SELECT p.id FROM public.profiles p ORDER BY p.created_at ASC LIMIT 1)
  ) INTO v_audit_admin;

  SELECT * INTO v_old
  FROM public.coin_currency_rates
  WHERE upper(country_code) = 'NG'
    AND is_active = true
    AND effective_to IS NULL
  LIMIT 1
  FOR UPDATE;

  IF v_old.id IS NOT NULL AND (
    v_old.max_coins_purchase IS DISTINCT FROM 4000
    OR v_old.min_coins_purchase IS DISTINCT FROM 20
    OR v_old.price_per_coin IS DISTINCT FROM 50.0000
    OR v_old.purchases_enabled IS DISTINCT FROM true
    OR v_old.promotions_enabled IS DISTINCT FROM true
  ) THEN
    UPDATE public.coin_currency_rates
    SET is_active = false,
        purchases_enabled = false,
        promotions_enabled = false,
        effective_to = now(),
        updated_at = now()
    WHERE id = v_old.id;

    INSERT INTO public.coin_currency_rates (
      country_code, currency_code, currency_symbol, price_per_coin,
      min_coins_purchase, max_coins_purchase, is_active,
      purchases_enabled, promotions_enabled, effective_from, effective_to, updated_by
    ) VALUES (
      'NG', 'NGN', '₦', 50.0000,
      20, 4000, true,
      true, true, now(), NULL, v_audit_admin
    )
    RETURNING * INTO v_new;

    IF v_audit_admin IS NOT NULL THEN
      INSERT INTO public.coin_audit_logs (
        admin_id, action, target_type, target_id, previous_data, new_data, reason
      ) VALUES (
        v_audit_admin,
        'effective_date_currency_rate',
        'coin_currency_rates',
        v_new.id::text,
        to_jsonb(v_old),
        to_jsonb(v_new),
        'Spec 2 Package 2: effective-date Nigeria ₦50/coin rate with 20-4000 coin bounds and capability flags'
      );
    END IF;
  ELSIF v_old.id IS NULL THEN
    INSERT INTO public.coin_currency_rates (
      country_code, currency_code, currency_symbol, price_per_coin,
      min_coins_purchase, max_coins_purchase, is_active,
      purchases_enabled, promotions_enabled, effective_from, effective_to, updated_by
    ) VALUES (
      'NG', 'NGN', '₦', 50.0000,
      20, 4000, true,
      true, true, now(), NULL, v_audit_admin
    );
  END IF;

  -- Ensure all non-NG inactive/historical rows stay explicitly disabled
  UPDATE public.coin_currency_rates
  SET purchases_enabled = false,
      promotions_enabled = false
  WHERE upper(country_code) <> 'NG'
    AND is_active = false;
END $$;

-- Tighten coin_currency_rates read RLS so scheduled future/expired rows stay hidden from non-owners
DROP POLICY IF EXISTS "Anyone can view active currency rates" ON public.coin_currency_rates;
CREATE POLICY "Anyone can view active currency rates"
  ON public.coin_currency_rates
  FOR SELECT
  USING (
    (
      is_active = true
      AND effective_from <= now()
      AND (effective_to IS NULL OR effective_to > now())
    )
    OR public.is_owner()
    OR public.is_support_reader()
  );

-- 3. Wallets: track explicit billing country confirmation timestamp
ALTER TABLE public.wallets
  ADD COLUMN IF NOT EXISTS billing_country_confirmed_at timestamptz;

-- Backfill confirmed business wallets (sellers have country_code already verified on onboarding)
UPDATE public.wallets w
SET billing_country_confirmed_at = coalesce(w.updated_at, w.created_at, now())
WHERE w.wallet_type = 'business'
  AND w.billing_country_code IS NOT NULL
  AND w.billing_country_confirmed_at IS NULL;

-- Update get_wallet_summary to include billing_country_confirmed_at while keeping contract intact
CREATE OR REPLACE FUNCTION public.get_wallet_summary(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_wallet public.wallets;
  v_purchased bigint := 0;
  v_earned bigint := 0;
  v_received bigint := 0;
  v_spent bigint := 0;
  v_lot_purchased_spendable bigint := 0;
  v_lot_free_spendable bigint := 0;
  v_next_exp_at timestamptz;
  v_next_exp_coins bigint := 0;
BEGIN
  IF current_user = 'anon'
     OR coalesce(auth.role(), 'anon') = 'anon'
     OR (auth.uid() IS NULL AND NOT public._is_trusted_backend()) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot view wallet summaries';
  END IF;

  IF NOT public._is_trusted_backend()
     AND NOT coalesce(public.is_support_reader(), false) THEN
    IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You are not authorized to view this wallet summary';
    END IF;
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id;
  IF v_wallet.id IS NULL THEN
    RETURN jsonb_build_object(
      'user_id', p_user_id,
      'wallet_type', 'personal',
      'billing_country_code', null,
      'billing_country_confirmed_at', null,
      'balance', 0,
      'reserved_balance', 0,
      'spendable_balance', 0,
      'purchased_balance', 0,
      'free_balance', 0,
      'total_purchased', 0,
      'total_earned', 0,
      'total_received', 0,
      'total_spent', 0,
      'purchase_hold', false,
      'status', 'none'
    );
  END IF;

  SELECT coalesce(sum(amount), 0) INTO v_purchased
  FROM public.coin_transactions
  WHERE user_id = p_user_id AND transaction_type IN ('purchase', 'coin_purchase') AND status = 'completed';

  SELECT coalesce(sum(amount), 0) INTO v_earned
  FROM public.coin_transactions
  WHERE user_id = p_user_id AND transaction_type IN ('reward', 'subscription_reward', 'onboarding_reward', 'referral_reward') AND status = 'completed';

  SELECT coalesce(sum(amount), 0) INTO v_received
  FROM public.coin_transactions
  WHERE beneficiary_user_id = p_user_id AND transaction_type IN ('gift_received', 'transfer_received') AND status = 'completed';

  SELECT coalesce(sum(amount), 0) INTO v_spent
  FROM public.coin_transactions
  WHERE user_id = p_user_id AND transaction_type IN ('subscription_payment', 'subscription_partial_payment', 'activity_spend', 'promotion_spend', 'gift_sent', 'transfer_sent') AND status = 'completed';

  SELECT
    coalesce(sum(remaining_coins - reserved_coins) FILTER (WHERE is_purchased = true), 0),
    coalesce(sum(remaining_coins - reserved_coins) FILTER (WHERE is_purchased = false AND expires_at > now()), 0)
  INTO v_lot_purchased_spendable, v_lot_free_spendable
  FROM public.coin_lots
  WHERE wallet_id = v_wallet.id AND remaining_coins > reserved_coins;

  SELECT expires_at, (remaining_coins - reserved_coins)
  INTO v_next_exp_at, v_next_exp_coins
  FROM public.coin_lots
  WHERE wallet_id = v_wallet.id AND is_purchased = false AND expires_at > now() AND remaining_coins > reserved_coins
  ORDER BY expires_at ASC
  LIMIT 1;

  RETURN jsonb_build_object(
    'wallet_id', v_wallet.id,
    'user_id', v_wallet.user_id,
    'wallet_type', v_wallet.wallet_type,
    'seller_id', v_wallet.seller_id,
    'billing_country_code', v_wallet.billing_country_code,
    'billing_country_confirmed_at', v_wallet.billing_country_confirmed_at,
    'purchase_hold', v_wallet.purchase_hold,
    'purchase_hold_reason', v_wallet.purchase_hold_reason,
    'balance', v_wallet.balance,
    'reserved_balance', v_wallet.reserved_balance,
    'spendable_balance', (v_wallet.balance - v_wallet.reserved_balance),
    'purchased_balance', v_lot_purchased_spendable,
    'free_balance', v_lot_free_spendable,
    'next_expiring_at', v_next_exp_at,
    'next_expiring_coins', coalesce(v_next_exp_coins, 0),
    'total_purchased', v_purchased,
    'total_earned', v_earned,
    'total_received', v_received,
    'total_spent', v_spent,
    'status', v_wallet.status,
    'created_at', v_wallet.created_at,
    'updated_at', v_wallet.updated_at
  );
END;
$function$;

-- 4. Country eligibility inspection RPC + explicit personal billing country confirmation
CREATE OR REPLACE FUNCTION public.get_my_coin_eligibility()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_wallet public.wallets;
  v_seller public.sellers;
  v_resolved_country text;
  v_is_confirmed boolean := false;
  v_active_rate public.coin_currency_rates;
  v_eligible_countries jsonb := '[]'::jsonb;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_user_id;
  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id;

  IF v_wallet.wallet_type = 'business' OR v_seller.id IS NOT NULL THEN
    v_resolved_country := upper(nullif(btrim(coalesce(v_seller.country_code, v_wallet.billing_country_code)), ''));
    v_is_confirmed := v_resolved_country IS NOT NULL;
  ELSE
    v_resolved_country := upper(nullif(btrim(v_wallet.billing_country_code), ''));
    v_is_confirmed := v_resolved_country IS NOT NULL AND v_wallet.billing_country_confirmed_at IS NOT NULL;
  END IF;

  IF v_resolved_country IS NOT NULL THEN
    SELECT * INTO v_active_rate
    FROM public.coin_currency_rates
    WHERE upper(country_code) = v_resolved_country
      AND is_active = true
      AND effective_from <= now()
      AND (effective_to IS NULL OR effective_to > now())
    LIMIT 1;
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'country_code', r.country_code,
    'country_name', coalesce(c.name, r.country_code),
    'currency_code', r.currency_code,
    'currency_symbol', r.currency_symbol,
    'price_per_coin', r.price_per_coin,
    'min_coins_purchase', r.min_coins_purchase,
    'max_coins_purchase', r.max_coins_purchase,
    'purchases_enabled', r.purchases_enabled,
    'promotions_enabled', r.promotions_enabled,
    'effective_from', r.effective_from
  ) ORDER BY r.country_code ASC), '[]'::jsonb)
  INTO v_eligible_countries
  FROM public.coin_currency_rates r
  LEFT JOIN public.countries c ON upper(c.code) = upper(r.country_code)
  WHERE r.is_active = true
    AND r.effective_from <= now()
    AND (r.effective_to IS NULL OR r.effective_to > now());

  RETURN jsonb_build_object(
    'wallet_type', coalesce(v_wallet.wallet_type, CASE WHEN v_seller.id IS NOT NULL THEN 'business' ELSE 'personal' END),
    'billing_country_code', v_resolved_country,
    'billing_country_confirmed', v_is_confirmed,
    'billing_country_confirmed_at', v_wallet.billing_country_confirmed_at,
    'requires_country_confirmation', NOT v_is_confirmed,
    'active_rate', CASE WHEN v_active_rate.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', v_active_rate.id,
      'country_code', v_active_rate.country_code,
      'currency_code', v_active_rate.currency_code,
      'currency_symbol', v_active_rate.currency_symbol,
      'price_per_coin', v_active_rate.price_per_coin,
      'min_coins_purchase', v_active_rate.min_coins_purchase,
      'max_coins_purchase', v_active_rate.max_coins_purchase,
      'purchases_enabled', v_active_rate.purchases_enabled,
      'promotions_enabled', v_active_rate.promotions_enabled,
      'effective_from', v_active_rate.effective_from
    ) END,
    'purchases_enabled', coalesce(v_active_rate.purchases_enabled, false),
    'promotions_enabled', coalesce(v_active_rate.promotions_enabled, false),
    'eligible_countries', v_eligible_countries
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.get_my_coin_eligibility() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_my_coin_eligibility() TO authenticated;

CREATE OR REPLACE FUNCTION public.confirm_wallet_billing_country(p_country_code text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_country text := upper(nullif(btrim(coalesce(p_country_code, '')), ''));
  v_wallet public.wallets;
  v_seller public.sellers;
  v_rate public.coin_currency_rates;
  v_open_order_count int := 0;
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED: Sign in to confirm your wallet country';
  END IF;

  IF v_country IS NULL THEN
    RAISE EXCEPTION 'COUNTRY_CODE_REQUIRED: Select an active Zitro Coin country';
  END IF;

  PERFORM public.get_or_create_wallet(v_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_user_id FOR UPDATE;
  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id;

  IF v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE: Your wallet is currently %', v_wallet.status;
  END IF;

  -- Verify country is currently active and eligible for Zitro Coin
  SELECT * INTO v_rate
  FROM public.coin_currency_rates
  WHERE upper(country_code) = v_country
    AND is_active = true
    AND (purchases_enabled = true OR promotions_enabled = true)
    AND effective_from <= now()
    AND (effective_to IS NULL OR effective_to > now())
  LIMIT 1;

  IF v_rate.id IS NULL THEN
    RAISE EXCEPTION 'COUNTRY_NOT_ELIGIBLE: Zitro Coin is not active in country %', v_country;
  END IF;

  IF (v_wallet.wallet_type = 'business' OR v_seller.id IS NOT NULL)
     AND v_seller.country_code IS NOT NULL
     AND upper(v_seller.country_code) <> v_country THEN
    RAISE EXCEPTION 'BILLING_COUNTRY_LOCKED: Business wallet billing country (%) must match your registered storefront country (%)', v_country, v_seller.country_code;
  END IF;

  IF v_wallet.billing_country_code IS NOT NULL
     AND v_wallet.billing_country_confirmed_at IS NOT NULL
     AND upper(v_wallet.billing_country_code) <> v_country THEN
    SELECT count(*) INTO v_open_order_count
    FROM public.coin_purchase_orders
    WHERE user_id = v_user_id
      AND status IN ('pending', 'processing', 'proof_submitted', 'under_review', 'awaiting_second_review');

    IF v_open_order_count > 0 THEN
      RAISE EXCEPTION 'OPEN_ORDER_EXISTS: Complete or cancel pending coin orders before changing billing country';
    END IF;
  END IF;

  UPDATE public.wallets
  SET billing_country_code = v_country,
      billing_country_confirmed_at = coalesce(billing_country_confirmed_at, now()),
      updated_at = now()
  WHERE id = v_wallet.id
  RETURNING * INTO v_wallet;

  RETURN public.get_wallet_summary(v_user_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.confirm_wallet_billing_country(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.confirm_wallet_billing_country(text) TO authenticated;

-- 5. Hardened create_coin_purchase_order: server-authoritative billing country, no client override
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
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_wallet public.wallets;
  v_seller public.sellers;
  v_pkg public.coin_packages;
  v_rate public.coin_currency_rates;
  v_flags jsonb;
  v_country text;
  v_req_country text := upper(nullif(btrim(coalesce(p_country_code, '')), ''));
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
  SELECT * INTO v_seller FROM public.sellers WHERE owner_id = v_user_id;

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

  -- Authoritative billing country resolution: never trust client overrides or silently default NULL personal wallets
  IF v_wallet.wallet_type = 'business' OR v_seller.id IS NOT NULL THEN
    v_country := upper(nullif(btrim(coalesce(v_seller.country_code, v_wallet.billing_country_code)), ''));
  ELSE
    IF v_wallet.billing_country_code IS NULL OR v_wallet.billing_country_confirmed_at IS NULL THEN
      RAISE EXCEPTION 'BILLING_COUNTRY_CONFIRMATION_REQUIRED: Confirm your wallet billing country before purchasing Zitro Coins';
    END IF;
    v_country := upper(btrim(v_wallet.billing_country_code));
  END IF;

  IF v_country IS NULL THEN
    RAISE EXCEPTION 'BILLING_COUNTRY_CONFIRMATION_REQUIRED: Confirm your billing country before purchasing Zitro Coins';
  END IF;

  IF v_req_country IS NOT NULL AND v_req_country <> v_country THEN
    RAISE EXCEPTION 'COUNTRY_OVERRIDE_FORBIDDEN: Client country (%) does not match trusted wallet billing country (%)', v_req_country, v_country;
  END IF;

  SELECT * INTO v_rate
  FROM public.coin_currency_rates
  WHERE upper(country_code) = v_country
    AND is_active = true
    AND purchases_enabled = true
    AND effective_from <= now()
    AND (effective_to IS NULL OR effective_to > now())
  LIMIT 1;

  IF v_rate.id IS NULL THEN
    RAISE EXCEPTION 'COUNTRY_PURCHASES_INACTIVE: Coin purchases for country % are currently inactive pending payment readiness', v_country;
  END IF;

  IF p_package_id IS NOT NULL THEN
    SELECT * INTO v_pkg FROM public.coin_packages WHERE id = p_package_id AND is_active = true;
    IF v_pkg.id IS NULL THEN
      RAISE EXCEPTION 'PACKAGE_NOT_FOUND_OR_INACTIVE: Selected package is no longer available';
    END IF;
    IF coalesce(v_pkg.bonus_coins, 0) <> 0 THEN
      RAISE EXCEPTION 'PACKAGE_INVALID: Promotional bonus packages are disabled';
    END IF;
    IF upper(v_pkg.currency_code) <> upper(v_rate.currency_code) THEN
      RAISE EXCEPTION 'PACKAGE_CURRENCY_MISMATCH: Selected package (%) does not match your billing currency (%)', v_pkg.currency_code, v_rate.currency_code;
    END IF;

    v_coins := v_pkg.coin_amount;
    v_amount := v_pkg.price_amount;
    v_is_custom := false;
  ELSE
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
  END IF;

  IF v_coins < v_rate.min_coins_purchase THEN
    RAISE EXCEPTION 'MINIMUM_PURCHASE_REQUIRED: Minimum purchase is % coins (% %)',
      v_rate.min_coins_purchase, v_rate.currency_symbol, (v_rate.min_coins_purchase * v_rate.price_per_coin);
  END IF;

  IF v_rate.max_coins_purchase IS NOT NULL AND v_coins > v_rate.max_coins_purchase THEN
    RAISE EXCEPTION 'MAX_PURCHASE_EXCEEDED: Maximum purchase is % coins (% %)',
      v_rate.max_coins_purchase, v_rate.currency_symbol, (v_rate.max_coins_purchase * v_rate.price_per_coin);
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
      'max_coins_purchase', v_rate.max_coins_purchase,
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
$function$;

-- 6. Extend admin_upsert_coin_rate to support max_coins_purchase + purchases_enabled + promotions_enabled
DROP FUNCTION IF EXISTS public.admin_upsert_coin_rate(text, text, text, numeric, integer, boolean, text);

CREATE OR REPLACE FUNCTION public.admin_upsert_coin_rate(
  p_country_code text,
  p_currency_code text,
  p_currency_symbol text,
  p_price_per_coin numeric,
  p_min_coins_purchase integer,
  p_is_active boolean,
  p_reason text,
  p_max_coins_purchase integer DEFAULT NULL,
  p_purchases_enabled boolean DEFAULT NULL,
  p_promotions_enabled boolean DEFAULT NULL
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner_id uuid := auth.uid();
  v_clean_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_country text := upper(btrim(p_country_code));
  v_curr text := upper(btrim(p_currency_code));
  v_active boolean := coalesce(p_is_active, false);
  v_purch boolean := CASE WHEN v_active THEN coalesce(p_purchases_enabled, true) ELSE false END;
  v_promo boolean := CASE WHEN v_active THEN coalesce(p_promotions_enabled, true) ELSE false END;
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
  IF p_max_coins_purchase IS NOT NULL AND p_max_coins_purchase < p_min_coins_purchase THEN
    RAISE EXCEPTION 'INVALID_MAX_COINS';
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
    SET is_active = false,
        purchases_enabled = false,
        promotions_enabled = false,
        effective_to = now(),
        updated_by = v_owner_id,
        updated_at = now()
    WHERE id = v_prev.id;
  END IF;

  INSERT INTO public.coin_currency_rates (
    country_code, currency_code, currency_symbol, price_per_coin,
    min_coins_purchase, max_coins_purchase, is_active,
    purchases_enabled, promotions_enabled, effective_from, effective_to, updated_by
  ) VALUES (
    v_country, v_curr, btrim(p_currency_symbol), p_price_per_coin,
    p_min_coins_purchase, p_max_coins_purchase, v_active,
    v_purch, v_promo, now(), NULL, v_owner_id
  ) RETURNING * INTO v_new;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_owner_id, (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role='owner' AND g.is_active=true LIMIT 1), (SELECT user_id FROM public.user_roles WHERE role='admin' LIMIT 1)),
    'effective_date_currency_rate', 'coin_currency_rates', v_new.id::text,
    to_jsonb(v_prev), to_jsonb(v_new), v_clean_reason
  );

  RETURN to_jsonb(v_new);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_upsert_coin_rate(text, text, text, numeric, integer, boolean, text, integer, boolean, boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_upsert_coin_rate(text, text, text, numeric, integer, boolean, text, integer, boolean, boolean) TO authenticated;

-- 7. Country-specific click pricing table (whatsapp_contact, website, social)
-- Unapproved costs remain NULL / is_active = false until explicitly configured by the owner.
CREATE TABLE IF NOT EXISTS public.coin_click_pricing (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country_code text NOT NULL REFERENCES public.countries(code),
  action_key text NOT NULL CHECK (action_key IN ('whatsapp_contact', 'website', 'social')),
  display_name text NOT NULL,
  description text,
  coin_cost integer CHECK (coin_cost IS NULL OR coin_cost > 0),
  is_active boolean NOT NULL DEFAULT false,
  effective_from timestamptz NOT NULL DEFAULT now(),
  effective_to timestamptz,
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_click_pricing_active_requires_cost CHECK (is_active = false OR coin_cost IS NOT NULL)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_coin_click_pricing_open
  ON public.coin_click_pricing (country_code, action_key)
  WHERE effective_to IS NULL;

CREATE INDEX IF NOT EXISTS idx_coin_click_pricing_active
  ON public.coin_click_pricing (country_code, is_active, action_key);

ALTER TABLE public.coin_click_pricing ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Anyone can view active effective click pricing" ON public.coin_click_pricing;
CREATE POLICY "Anyone can view active effective click pricing"
  ON public.coin_click_pricing
  FOR SELECT
  USING (
    (
      is_active = true
      AND effective_from <= now()
      AND (effective_to IS NULL OR effective_to > now())
    )
    OR public.is_owner()
    OR public.is_support_reader()
  );

DROP POLICY IF EXISTS "Owner can manage click pricing" ON public.coin_click_pricing;
CREATE POLICY "Owner can manage click pricing"
  ON public.coin_click_pricing
  FOR ALL
  USING (public.is_owner())
  WITH CHECK (public.is_owner());

CREATE OR REPLACE FUNCTION public.admin_upsert_coin_click_pricing(
  p_country_code text,
  p_action_key text,
  p_coin_cost integer,
  p_is_active boolean,
  p_reason text,
  p_display_name text DEFAULT NULL,
  p_description text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner_id uuid := auth.uid();
  v_country text := upper(nullif(btrim(coalesce(p_country_code, '')), ''));
  v_action text := lower(nullif(btrim(coalesce(p_action_key, '')), ''));
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_prev public.coin_click_pricing;
  v_new public.coin_click_pricing;
  v_default_name text;
  v_default_desc text;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can configure click pricing';
  END IF;
  IF v_country IS NULL THEN
    RAISE EXCEPTION 'COUNTRY_CODE_REQUIRED';
  END IF;
  IF v_action NOT IN ('whatsapp_contact', 'website', 'social') THEN
    RAISE EXCEPTION 'INVALID_CLICK_ACTION_KEY';
  END IF;
  IF coalesce(p_is_active, false) AND (p_coin_cost IS NULL OR p_coin_cost <= 0) THEN
    RAISE EXCEPTION 'POSITIVE_COIN_COST_REQUIRED: Active click pricing requires a positive integer coin cost';
  END IF;
  IF p_coin_cost IS NOT NULL AND p_coin_cost <= 0 THEN
    RAISE EXCEPTION 'INVALID_COIN_COST';
  END IF;
  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  v_default_name := CASE v_action
    WHEN 'whatsapp_contact' THEN 'WhatsApp Contact Click'
    WHEN 'website' THEN 'Website Link Click'
    ELSE 'Social Profile Click'
  END;
  v_default_desc := CASE v_action
    WHEN 'whatsapp_contact' THEN 'Qualifying buyer click to initiate a WhatsApp contact with a merchant or service provider.'
    WHEN 'website' THEN 'Qualifying buyer click to visit a showroom external website URL.'
    ELSE 'Qualifying buyer click to open a showroom social profile link.'
  END;

  SELECT * INTO v_prev
  FROM public.coin_click_pricing
  WHERE upper(country_code) = v_country
    AND action_key = v_action
    AND effective_to IS NULL
  LIMIT 1
  FOR UPDATE;

  IF v_prev.id IS NOT NULL THEN
    UPDATE public.coin_click_pricing
    SET is_active = false,
        effective_to = now(),
        updated_by = v_owner_id,
        updated_at = now()
    WHERE id = v_prev.id;
  END IF;

  INSERT INTO public.coin_click_pricing (
    country_code, action_key, display_name, description, coin_cost,
    is_active, effective_from, effective_to, updated_by
  ) VALUES (
    v_country,
    v_action,
    coalesce(nullif(btrim(coalesce(p_display_name, '')), ''), v_prev.display_name, v_default_name),
    coalesce(nullif(btrim(coalesce(p_description, '')), ''), v_prev.description, v_default_desc),
    p_coin_cost,
    coalesce(p_is_active, false),
    now(),
    NULL,
    v_owner_id
  )
  RETURNING * INTO v_new;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    coalesce(v_owner_id, (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role='owner' AND g.is_active=true LIMIT 1), (SELECT user_id FROM public.user_roles WHERE role='admin' LIMIT 1)),
    'upsert_coin_click_pricing',
    'coin_click_pricing',
    v_new.id::text,
    to_jsonb(v_prev),
    to_jsonb(v_new),
    v_reason
  );

  RETURN to_jsonb(v_new);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_upsert_coin_click_pricing(text, text, integer, boolean, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_upsert_coin_click_pricing(text, text, integer, boolean, text, text, text) TO authenticated;

-- Seed unactivated NG click pricing slots (owner configures exact coin costs before activation)
INSERT INTO public.coin_click_pricing (country_code, action_key, display_name, description, coin_cost, is_active)
VALUES
  ('NG', 'whatsapp_contact', 'WhatsApp Contact Click', 'Qualifying buyer click to initiate a WhatsApp contact with a merchant or service provider.', NULL, false),
  ('NG', 'website', 'Website Link Click', 'Qualifying buyer click to visit a showroom external website URL.', NULL, false),
  ('NG', 'social', 'Social Profile Click', 'Qualifying buyer click to open a showroom social profile link.', NULL, false)
ON CONFLICT DO NOTHING;
