-- Migration 0111: Specification 2 Package 1 — Subscription Retirement, Legacy Isolation & Obsolete 10-Coin Rule Retirement
-- Authoritative ledger version: 20261218223000
-- Safety:
--   - Forward-only, idempotent migration.
--   - Preserves ALL historical seller_subscriptions, payment_submissions, subscription_history,
--     coin_transactions, coin_ledger_entries, coin_lots, and completed order 0f3e6cf5-3e8b-4b67-a981-52953b6c824a.
--   - Does NOT delete coin_activity_rules row or rewrite historical migrations.

-- ============================================================================
-- 1. Retire unused obsolete 10-coin subscription_coin_contribution rule
-- ============================================================================
UPDATE public.coin_activity_rules
SET is_active = false,
    effective_to = coalesce(effective_to, now()),
    description = '[RETIRED — Spec 2] Obsolete subscription discount unit replaced by direct Zitro Coin purchases and service consumption.',
    updated_at = now()
WHERE activity_key = 'subscription_coin_contribution'
  AND (is_active = true OR effective_to IS NULL);

-- ============================================================================
-- 2. Block new customer subscription payment submissions while preserving reads & legacy admin settlement
-- ============================================================================
DROP POLICY IF EXISTS "owner creates submission" ON public.payment_submissions;

CREATE OR REPLACE FUNCTION public.payment_submission_security_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_plan public.plans;
  v_res public.subscription_coin_reservations;
  v_base_price numeric;
  v_expected_cash numeric;
  v_is_privileged boolean;
BEGIN
  v_is_privileged := (
    public._is_trusted_backend()
    OR coalesce(public.is_admin(), false)
    OR current_setting('app.subscription_activation', true) = 'true'
    OR current_setting('app.system_auto_approval', true) = 'true'
  );

  IF TG_OP = 'INSERT' THEN
    IF NOT public._is_trusted_backend()
       AND coalesce(current_setting('app.subscription_activation', true), '') <> 'true' THEN
      RAISE EXCEPTION 'SUBSCRIPTION_CHECKOUT_RETIRED: Customer subscription purchasing has been retired. Purchase and use Zitro Coins from your wallet.';
    END IF;
    RETURN NEW;
  END IF;

  -- UPDATE protection
  IF NOT v_is_privileged THEN
    RAISE EXCEPTION 'FORBIDDEN: Clients cannot directly update payment submissions';
  END IF;

  -- Even privileged transitions cannot alter immutable submission identity or submitted amount
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.seller_id IS DISTINCT FROM OLD.seller_id
     OR NEW.plan_id IS DISTINCT FROM OLD.plan_id
     OR NEW.amount IS DISTINCT FROM OLD.amount
     OR NEW.currency_code IS DISTINCT FROM OLD.currency_code
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'IMMUTABLE_SUBMISSION_FIELDS: Submission amount, plan, currency, and seller cannot be modified';
  END IF;

  RETURN NEW;
END;
$$;

-- ============================================================================
-- 3. Block new customer subscription coin reservations while preserving historical release/finalization
-- ============================================================================
CREATE OR REPLACE FUNCTION public.reserve_coins(
  p_user_id uuid,
  p_seller_id uuid,
  p_plan_id uuid,
  p_coin_amount bigint,
  p_fiat_value numeric,
  p_currency text DEFAULT 'NGN'::text,
  p_remaining_cash numeric DEFAULT 0,
  p_payment_mode text DEFAULT 'full_coin'::text,
  p_idempotency_key text DEFAULT NULL::text
)
RETURNS public.subscription_coin_reservations
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_wallet public.wallets;
  v_spendable bigint;
  v_res public.subscription_coin_reservations;
  v_flags jsonb;
  v_lot RECORD;
  v_needed bigint;
  v_take bigint;
  v_avail bigint;
BEGIN
  IF coalesce(auth.role(), 'anon') = 'anon'
     OR (auth.uid() IS NULL AND NOT public._is_trusted_backend()) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot reserve coins';
  END IF;

  IF NOT public._is_trusted_backend() THEN
    RAISE EXCEPTION 'SUBSCRIPTION_CHECKOUT_RETIRED: Subscription coin reservations have been retired. Purchase Zitro Coins from your wallet.';
  END IF;

  IF p_coin_amount IS NULL OR p_coin_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_COIN_AMOUNT: Reservation amount must be greater than zero';
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE idempotency_key = p_idempotency_key;
    IF v_res.id IS NOT NULL THEN
      IF v_res.user_id <> p_user_id THEN
        RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: Idempotency key belongs to another user';
      END IF;
      IF v_res.seller_id IS DISTINCT FROM p_seller_id
         OR v_res.plan_id <> p_plan_id
         OR v_res.coin_amount <> p_coin_amount
         OR v_res.payment_mode <> p_payment_mode THEN
        RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Existing reservation parameters do not match';
      END IF;
      RETURN v_res;
    END IF;
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;
  IF v_wallet.id IS NULL THEN
    RAISE EXCEPTION 'WALLET_NOT_FOUND';
  END IF;
  IF v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_FROZEN_OR_CLOSED: Your wallet is currently %', v_wallet.status;
  END IF;

  SELECT public.get_coin_emergency_flags() INTO v_flags;
  IF coalesce((v_flags->>'coin_spending_frozen')::boolean, false) THEN
    RAISE EXCEPTION 'COIN_SPENDING_FROZEN: Coin spending is temporarily paused for maintenance';
  END IF;

  v_spendable := v_wallet.balance - v_wallet.reserved_balance;
  IF v_spendable < p_coin_amount THEN
    RAISE EXCEPTION 'INSUFFICIENT_COINS: Spendable balance (%) is less than %', v_spendable, p_coin_amount;
  END IF;

  INSERT INTO public.subscription_coin_reservations (
    user_id, seller_id, plan_id, coin_amount, coin_value_amount,
    currency_code, remaining_cash_amount, payment_mode, status, idempotency_key, expires_at
  ) VALUES (
    p_user_id, p_seller_id, p_plan_id, p_coin_amount, p_fiat_value,
    coalesce(nullif(btrim(p_currency), ''), 'NGN'), coalesce(p_remaining_cash, 0),
    coalesce(nullif(btrim(p_payment_mode), ''), 'full_coin'), 'reserved',
    coalesce(p_idempotency_key, gen_random_uuid()::text), now() + interval '24 hours'
  ) RETURNING * INTO v_res;

  UPDATE public.wallets
  SET reserved_balance = reserved_balance + p_coin_amount,
      updated_at = now()
  WHERE id = v_wallet.id;

  v_needed := p_coin_amount;
  FOR v_lot IN
    SELECT * FROM public.coin_lots
    WHERE wallet_id = v_wallet.id
      AND (remaining_coins - reserved_coins) > 0
      AND (expires_at IS NULL OR expires_at > now())
    ORDER BY is_purchased ASC, expires_at ASC NULLS LAST, created_at ASC, id ASC
    FOR UPDATE
  LOOP
    EXIT WHEN v_needed <= 0;
    v_avail := v_lot.remaining_coins - v_lot.reserved_coins;
    v_take := least(v_needed, v_avail);

    UPDATE public.coin_lots
    SET reserved_coins = reserved_coins + v_take,
        updated_at = now()
    WHERE id = v_lot.id;

    INSERT INTO public.coin_lot_allocations (
      lot_id, reservation_id, coins_allocated, allocation_kind
    ) VALUES (
      v_lot.id, v_res.id, v_take, 'reserve'
    );

    v_needed := v_needed - v_take;
  END LOOP;

  IF v_needed > 0 THEN
    RAISE EXCEPTION 'LOT_RESERVATION_SHORTFALL: Could not lock % coins across active lots', v_needed;
  END IF;

  RETURN v_res;
END;
$$;
