-- Migration 0104: Specification 1 — SECURITY DEFINER Caller Trust Hardening
-- Authoritative ledger version: 20261217030400
-- Critical Fix:
--   Inside SECURITY DEFINER functions owned by postgres, PostgreSQL binds current_user = 'postgres'
--   even for PostgREST authenticated/anon HTTP callers (while session_user = 'authenticator').
--   Replace every current_user IN / NOT IN ('postgres', 'supabase_admin') check with public._is_trusted_backend(),
--   which accepts only service_role JWTs or direct backend superuser/pg_cron sessions with no auth.uid() or authenticated/anon role.

CREATE OR REPLACE FUNCTION public._is_trusted_backend()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT
    coalesce(auth.role(), '') = 'service_role'
    OR (
      session_user IN ('postgres', 'supabase_admin', 'cli_login_postgres')
      AND auth.uid() IS NULL
      AND coalesce(auth.role(), '') NOT IN ('authenticated', 'anon')
    );
$$;

REVOKE ALL ON FUNCTION public._is_trusted_backend() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public._is_trusted_backend() TO service_role;

-- Hardened from drizzle/migrations/0100_spec1_p0_security_hotfixes.sql: public.payment_submission_security_guard()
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
    IF NOT v_is_privileged THEN
      IF auth.uid() IS NULL OR NOT public.owns_seller(NEW.seller_id) THEN
        RAISE EXCEPTION 'FORBIDDEN: You cannot submit a payment for another seller showroom';
      END IF;

      SELECT * INTO v_plan FROM public.plans WHERE id = NEW.plan_id AND is_active = true;
      IF v_plan.id IS NULL THEN
        RAISE EXCEPTION 'PLAN_NOT_FOUND_OR_INACTIVE';
      END IF;

      IF upper(coalesce(NEW.currency_code, '')) <> upper(v_plan.currency_code) THEN
        RAISE EXCEPTION 'CURRENCY_MISMATCH: Plan currency is %', v_plan.currency_code;
      END IF;

      v_base_price := CASE
        WHEN v_plan.is_promo_active AND v_plan.promo_amount_monthly IS NOT NULL THEN v_plan.promo_amount_monthly
        ELSE v_plan.amount_monthly
      END;
      v_expected_cash := v_base_price;

      IF NEW.coin_reservation_id IS NOT NULL THEN
        SELECT * INTO v_res
        FROM public.subscription_coin_reservations
        WHERE id = NEW.coin_reservation_id
          AND seller_id = NEW.seller_id
          AND plan_id = NEW.plan_id
          AND status = 'reserved';
        IF v_res.id IS NULL THEN
          RAISE EXCEPTION 'INVALID_COIN_RESERVATION: Active reservation not found for this seller and plan';
        END IF;
        v_expected_cash := GREATEST(0, coalesce(v_res.remaining_cash_amount, v_base_price - v_res.coin_value_amount));
      END IF;

      IF coalesce(NEW.amount, 0) < v_expected_cash THEN
        RAISE EXCEPTION 'UNDERPAID_SUBMISSION_AMOUNT: Submitted amount (%) is less than required cash (%)', NEW.amount, v_expected_cash;
      END IF;

      -- Force safe initial processing fields on untrusted client inserts
      NEW.status := 'processing'::public.payment_submission_status;
      NEW.reviewed_by := NULL;
      NEW.activated_at := NULL;
      NEW.subscription_id := NULL;
      NEW.processing_completed_at := NULL;
      NEW.review_note := NULL;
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

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.reconcile_wallet(p_user_id uuid)
CREATE OR REPLACE FUNCTION public.reconcile_wallet(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_wallet public.wallets;
  v_credits bigint;
  v_debits bigint;
  v_expected_balance bigint;
  v_lots_remaining bigint;
  v_lots_reserved bigint;
  v_is_balanced boolean;
BEGIN
  IF current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous callers cannot reconcile wallets';
  END IF;

  IF NOT public._is_trusted_backend()
     AND NOT coalesce(public.is_support_reader(), false) THEN
    IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You cannot reconcile another user''s wallet';
    END IF;
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id;
  IF v_wallet.id IS NULL THEN
    RAISE EXCEPTION 'WALLET_NOT_FOUND';
  END IF;

  SELECT coalesce(sum(amount), 0) INTO v_credits
  FROM public.coin_ledger_entries
  WHERE user_id = p_user_id AND entry_type = 'credit' AND account_type = 'user_wallet';

  SELECT coalesce(sum(amount), 0) INTO v_debits
  FROM public.coin_ledger_entries
  WHERE user_id = p_user_id AND entry_type = 'debit' AND account_type = 'user_wallet';

  SELECT coalesce(sum(remaining_coins), 0), coalesce(sum(reserved_coins), 0)
  INTO v_lots_remaining, v_lots_reserved
  FROM public.coin_lots
  WHERE wallet_id = v_wallet.id;

  v_expected_balance := v_credits - v_debits;
  v_is_balanced := (
    v_wallet.balance = v_expected_balance
    AND v_wallet.balance = v_lots_remaining
    AND v_wallet.reserved_balance = v_lots_reserved
  );

  RETURN jsonb_build_object(
    'user_id', p_user_id,
    'wallet_id', v_wallet.id,
    'wallet_type', v_wallet.wallet_type,
    'wallet_balance', v_wallet.balance,
    'reserved_balance', v_wallet.reserved_balance,
    'spendable_balance', (v_wallet.balance - v_wallet.reserved_balance),
    'ledger_credits', v_credits,
    'ledger_debits', v_debits,
    'ledger_balance', v_expected_balance,
    'lots_remaining_coins', v_lots_remaining,
    'lots_reserved_coins', v_lots_reserved,
    'is_balanced', v_is_balanced,
    'status', v_wallet.status
  );
END;
$$;

-- Hardened from drizzle/migrations/0101_spec1_isolated_legacy_cleanup.sql: public.get_or_create_wallet(p_user_id uuid)
CREATE OR REPLACE FUNCTION public.get_or_create_wallet(p_user_id uuid)
RETURNS public.wallets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_wallet public.wallets;
  v_is_trusted_service boolean;
BEGIN
  v_is_trusted_service := (
    public._is_trusted_backend()
    OR coalesce(public.is_admin(), false)
    OR current_setting('app.trusted_payment_service', true) = 'true'
  );

  IF NOT v_is_trusted_service THEN
    IF current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
      RAISE EXCEPTION 'ACCESS_DENIED: Anonymous callers cannot access or initialize wallets';
    END IF;
    IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You cannot access or initialize another user''s wallet';
    END IF;
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id;
  IF v_wallet.id IS NULL THEN
    INSERT INTO public.wallets (user_id, balance, reserved_balance, status)
    VALUES (p_user_id, 0, 0, 'active')
    ON CONFLICT (user_id) DO UPDATE SET updated_at = now()
    RETURNING * INTO v_wallet;
  END IF;
  RETURN v_wallet;
END;
$$;

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.credit_coins( p_user_id uuid, p_amount bigint, p_type text, p_idempotency_key text, p_reference text DEFAULT NULL::text, p_metadata jsonb DEFAULT '{}'::jsonb, p_source_account text DEFAULT 'system_treasury'::text )
CREATE OR REPLACE FUNCTION public.credit_coins(
  p_user_id uuid,
  p_amount bigint,
  p_type text,
  p_idempotency_key text,
  p_reference text DEFAULT NULL::text,
  p_metadata jsonb DEFAULT '{}'::jsonb,
  p_source_account text DEFAULT 'system_treasury'::text
)
RETURNS public.coin_transactions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_wallet public.wallets;
  v_tx public.coin_transactions;
  v_flags jsonb;
  v_origin text;
  v_is_purchased boolean;
  v_is_giftable boolean;
  v_expires_at timestamptz;
  v_country_code text;
  v_order_id uuid;
  v_gift_id uuid;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Credit amount must be positive';
  END IF;

  IF NOT public._is_trusted_backend()
     AND NOT coalesce(public.is_payment_reviewer(), false) THEN
    IF current_setting('app.trusted_payment_service', true) IS DISTINCT FROM 'true' THEN
      RAISE EXCEPTION 'FORBIDDEN: Coin crediting requires trusted server-role or authorized authority';
    END IF;
  END IF;

  -- Idempotency check
  SELECT * INTO v_tx FROM public.coin_transactions WHERE idempotency_key = p_idempotency_key;
  IF v_tx.id IS NOT NULL THEN
    RETURN v_tx;
  END IF;

  v_flags := public.get_coin_emergency_flags();

  -- Resolve origin from type/metadata
  v_origin := nullif(btrim(coalesce(p_metadata->>'origin_type', '')), '');
  IF v_origin IS NULL THEN
    v_origin := CASE
      WHEN p_type IN ('purchase', 'coin_purchase') THEN 'purchased'
      WHEN p_type = 'gift_received' THEN 'gift_purchased'
      WHEN p_type = 'referral_reward' THEN 'free_referral'
      WHEN p_type IN ('onboarding_reward', 'subscription_reward') THEN 'free_onboarding'
      WHEN p_type = 'admin_adjustment' THEN 'owner_free_grant'
      ELSE 'free_promo'
    END;
  END IF;

  v_is_purchased := (v_origin IN ('purchased', 'gift_purchased'));
  v_is_giftable := v_is_purchased;
  v_expires_at := CASE WHEN v_is_purchased THEN NULL ELSE now() + interval '90 days' END;

  -- Respect issuance freeze for free grants/rewards; purchased orders respect payment hold
  IF NOT v_is_purchased AND coalesce((v_flags->>'coin_issuance_frozen')::boolean, false) THEN
    RAISE EXCEPTION 'ISSUANCE_FROZEN: Free coin issuance is currently paused by platform controls';
  END IF;

  -- Cap individual free rewards at 100 coins unless explicit owner grant override
  IF p_type IN ('onboarding_reward', 'referral_reward', 'subscription_reward', 'reward') AND p_amount > 100 THEN
    RAISE EXCEPTION 'REWARD_LIMIT_EXCEEDED: Free coin rewards are limited to 100 coins per individual reward';
  END IF;

  PERFORM public.get_or_create_wallet(p_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;

  IF v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE: Wallet status is %', v_wallet.status;
  END IF;

  v_country_code := coalesce(
    nullif(btrim(p_metadata->>'country_code'), ''),
    v_wallet.billing_country_code
  );
  v_order_id := nullif(p_metadata->>'order_id', '')::uuid;
  v_gift_id := nullif(p_metadata->>'gift_id', '')::uuid;

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, wallet_id, amount, status, idempotency_key, reference, metadata
  ) VALUES (
    p_type,
    p_user_id,
    v_wallet.id,
    p_amount,
    'completed',
    p_idempotency_key,
    p_reference,
    coalesce(p_metadata, '{}'::jsonb) || jsonb_build_object(
      'origin_type', v_origin,
      'is_purchased', v_is_purchased,
      'expires_at', v_expires_at
    )
  ) RETURNING * INTO v_tx;

  INSERT INTO public.coin_ledger_entries (
    transaction_id, account_type, wallet_id, user_id, entry_type, amount
  ) VALUES
    (v_tx.id, p_source_account, NULL, NULL, 'debit', p_amount),
    (v_tx.id, 'user_wallet', v_wallet.id, p_user_id, 'credit', p_amount);

  INSERT INTO public.coin_lots (
    wallet_id, user_id, origin_type, is_purchased, is_giftable, country_code,
    original_coins, remaining_coins, reserved_coins, expires_at,
    source_transaction_id, purchase_order_id, gift_id, metadata
  ) VALUES (
    v_wallet.id, p_user_id, v_origin, v_is_purchased, v_is_giftable, v_country_code,
    p_amount, p_amount, 0, v_expires_at,
    v_tx.id, v_order_id, v_gift_id, coalesce(p_metadata, '{}'::jsonb)
  );

  UPDATE public.wallets
  SET balance = balance + p_amount,
      billing_country_code = coalesce(billing_country_code, v_country_code),
      updated_at = now()
  WHERE id = v_wallet.id;

  INSERT INTO public.coin_event_outbox (event_type, user_id, transaction_id, disposition, payload)
  VALUES (
    'coins_credited',
    p_user_id,
    v_tx.id,
    'pending',
    jsonb_build_object('amount', p_amount, 'type', p_type, 'origin_type', v_origin, 'reference', p_reference)
  );

  RETURN v_tx;
END;
$$;

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.debit_coins( p_user_id uuid, p_amount bigint, p_type text, p_idempotency_key text, p_reference text DEFAULT NULL::text, p_metadata jsonb DEFAULT '{}'::jsonb, p_dest_account text DEFAULT 'system_revenue'::text )
CREATE OR REPLACE FUNCTION public.debit_coins(
  p_user_id uuid,
  p_amount bigint,
  p_type text,
  p_idempotency_key text,
  p_reference text DEFAULT NULL::text,
  p_metadata jsonb DEFAULT '{}'::jsonb,
  p_dest_account text DEFAULT 'system_revenue'::text
)
RETURNS public.coin_transactions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_wallet public.wallets;
  v_tx public.coin_transactions;
  v_flags jsonb;
  v_spendable bigint;
  v_needed bigint;
  v_lot RECORD;
  v_take bigint;
  v_lot_spendable bigint;
  v_total_lot_spendable bigint := 0;
BEGIN
  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Debit amount must be positive';
  END IF;

  IF current_user = 'anon'
     OR coalesce(auth.role(), 'anon') = 'anon'
     OR (auth.uid() IS NULL AND NOT public._is_trusted_backend()) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot debit wallets';
  END IF;

  IF NOT public._is_trusted_backend()
     AND NOT coalesce(public.is_owner(), false) THEN
    IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You cannot debit another user''s wallet';
    END IF;
  END IF;

  -- Idempotency check
  SELECT * INTO v_tx FROM public.coin_transactions WHERE idempotency_key = p_idempotency_key;
  IF v_tx.id IS NOT NULL THEN
    RETURN v_tx;
  END IF;

  v_flags := public.get_coin_emergency_flags();
  IF coalesce((v_flags->>'coin_spending_frozen')::boolean, false) AND p_type <> 'admin_adjustment' THEN
    RAISE EXCEPTION 'SPENDING_FROZEN: Coin spending is temporarily paused by platform controls';
  END IF;

  PERFORM public.get_or_create_wallet(p_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;

  IF v_wallet.status <> 'active' AND p_type <> 'admin_adjustment' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE: Wallet status is %', v_wallet.status;
  END IF;

  v_spendable := v_wallet.balance - v_wallet.reserved_balance;
  IF v_spendable < p_amount THEN
    RAISE EXCEPTION 'INSUFFICIENT_COINS: Available spendable balance is %, requested %', v_spendable, p_amount;
  END IF;

  -- Lock eligible un-expired lots in strict spend priority:
  -- 1) Free coins expiring soonest first (is_purchased = false, expires_at ASC)
  -- 2) Purchased coins last (is_purchased = true, expires_at NULL)
  SELECT coalesce(sum(remaining_coins - reserved_coins), 0) INTO v_total_lot_spendable
  FROM public.coin_lots
  WHERE wallet_id = v_wallet.id
    AND remaining_coins > reserved_coins
    AND (expires_at IS NULL OR expires_at > now());

  IF v_total_lot_spendable < p_amount THEN
    RAISE EXCEPTION 'INSUFFICIENT_UNEXPIRED_COINS: Eligible unexpired spendable balance is %, requested %', v_total_lot_spendable, p_amount;
  END IF;

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, wallet_id, amount, status, idempotency_key, reference, metadata
  ) VALUES (
    p_type, p_user_id, v_wallet.id, p_amount, 'completed', p_idempotency_key, p_reference, coalesce(p_metadata, '{}'::jsonb)
  ) RETURNING * INTO v_tx;

  INSERT INTO public.coin_ledger_entries (
    transaction_id, account_type, wallet_id, user_id, entry_type, amount
  ) VALUES
    (v_tx.id, 'user_wallet', v_wallet.id, p_user_id, 'debit', p_amount),
    (v_tx.id, p_dest_account, NULL, NULL, 'credit', p_amount);

  v_needed := p_amount;
  FOR v_lot IN
    SELECT * FROM public.coin_lots
    WHERE wallet_id = v_wallet.id
      AND remaining_coins > reserved_coins
      AND (expires_at IS NULL OR expires_at > now())
    ORDER BY is_purchased ASC, expires_at ASC NULLS LAST, created_at ASC, id ASC
    FOR UPDATE
  LOOP
    EXIT WHEN v_needed <= 0;
    v_lot_spendable := v_lot.remaining_coins - v_lot.reserved_coins;
    v_take := least(v_needed, v_lot_spendable);

    UPDATE public.coin_lots
    SET remaining_coins = remaining_coins - v_take,
        updated_at = now()
    WHERE id = v_lot.id;

    INSERT INTO public.coin_lot_allocations (transaction_id, lot_id, allocation_kind, coins_delta)
    VALUES (v_tx.id, v_lot.id, 'spend', v_take);

    v_needed := v_needed - v_take;
  END LOOP;

  IF v_needed <> 0 THEN
    RAISE EXCEPTION 'LOT_ALLOCATION_SHORTFALL: Could not allocate % coins from eligible lots', v_needed;
  END IF;

  UPDATE public.wallets
  SET balance = balance - p_amount,
      updated_at = now()
  WHERE id = v_wallet.id;

  INSERT INTO public.coin_event_outbox (event_type, user_id, transaction_id, disposition, payload)
  VALUES (
    'coins_spent',
    p_user_id,
    v_tx.id,
    'pending',
    jsonb_build_object('amount', p_amount, 'type', p_type, 'reference', p_reference)
  );

  RETURN v_tx;
END;
$$;

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.release_coin_reservation( p_reservation_id uuid, p_reason text DEFAULT 'payment_cancelled'::text )
CREATE OR REPLACE FUNCTION public.release_coin_reservation(
  p_reservation_id uuid,
  p_reason text DEFAULT 'payment_cancelled'::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_res public.subscription_coin_reservations;
  v_wallet public.wallets;
  v_alloc RECORD;
BEGIN
  SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE id = p_reservation_id FOR UPDATE;
  IF v_res.id IS NULL THEN
    RAISE EXCEPTION 'RESERVATION_NOT_FOUND';
  END IF;

  IF v_res.status <> 'reserved' THEN
    RETURN jsonb_build_object('success', false, 'status', v_res.status, 'message', 'Reservation already finalized or released');
  END IF;

  IF current_user = 'anon'
     OR coalesce(auth.role(), 'anon') = 'anon'
     OR (auth.uid() IS NULL AND NOT public._is_trusted_backend()) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot release reservations';
  END IF;

  IF NOT public._is_trusted_backend()
     AND NOT coalesce(public.is_admin(), false) THEN
    IF auth.uid() IS NULL OR auth.uid() <> v_res.user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You cannot release another user''s reservation';
    END IF;
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_res.user_id FOR UPDATE;
  IF v_wallet.id IS NOT NULL THEN
    -- Release per-lot reservations recorded for this reservation
    FOR v_alloc IN
      SELECT lot_id, sum(coins_delta)::bigint AS qty
      FROM public.coin_lot_allocations
      WHERE reservation_id = v_res.id AND allocation_kind = 'reserve'
      GROUP BY lot_id
    LOOP
      UPDATE public.coin_lots
      SET reserved_coins = greatest(0, reserved_coins - v_alloc.qty),
          updated_at = now()
      WHERE id = v_alloc.lot_id;

      INSERT INTO public.coin_lot_allocations (reservation_id, lot_id, allocation_kind, coins_delta)
      VALUES (v_res.id, v_alloc.lot_id, 'release', v_alloc.qty);
    END LOOP;

    UPDATE public.wallets
    SET reserved_balance = greatest(0, reserved_balance - v_res.coin_amount), updated_at = now()
    WHERE id = v_wallet.id;
  END IF;

  UPDATE public.subscription_coin_reservations
  SET status = 'released', updated_at = now()
  WHERE id = v_res.id;

  RETURN jsonb_build_object(
    'success', true,
    'reservation_id', v_res.id,
    'coins_released', v_res.coin_amount,
    'reason', p_reason
  );
END;
$$;

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.finalize_coin_subscription( p_reservation_id uuid, p_payment_submission_id uuid DEFAULT NULL::uuid )
CREATE OR REPLACE FUNCTION public.finalize_coin_subscription(
  p_reservation_id uuid,
  p_payment_submission_id uuid DEFAULT NULL::uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_res public.subscription_coin_reservations;
  v_wallet public.wallets;
  v_tx public.coin_transactions;
  v_plan public.plans;
  v_submission public.payment_submissions;
  v_release_res jsonb;
  v_alloc RECORD;
BEGIN
  SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE id = p_reservation_id FOR UPDATE;
  IF v_res.id IS NULL THEN
    RAISE EXCEPTION 'RESERVATION_NOT_FOUND';
  END IF;

  IF v_res.status = 'finalized' THEN
    RETURN jsonb_build_object('success', true, 'status', 'finalized', 'message', 'Reservation already finalized');
  END IF;

  IF v_res.status = 'released' THEN
    RETURN jsonb_build_object('success', false, 'status', 'released', 'message', 'Reservation already released and coins restored');
  END IF;

  IF v_res.status <> 'reserved' THEN
    RAISE EXCEPTION 'RESERVATION_ALREADY_PROCESSED: Status is %', v_res.status;
  END IF;

  IF v_res.expires_at < now() THEN
    IF p_payment_submission_id IS NOT NULL THEN
      SELECT * INTO v_submission FROM public.payment_submissions WHERE id = p_payment_submission_id;
      IF v_submission.id IS NOT NULL AND v_submission.created_at <= v_res.expires_at THEN
        NULL;
      ELSE
        v_release_res := public.release_coin_reservation(v_res.id, 'Reservation expired before payment submission was created');
        RETURN jsonb_build_object('success', false, 'status', 'released', 'error', 'RESERVATION_EXPIRED', 'message', 'The reservation expired before payment submission was created');
      END IF;
    ELSE
      v_release_res := public.release_coin_reservation(v_res.id, 'Reservation expired without payment submission');
      RETURN jsonb_build_object('success', false, 'status', 'released', 'error', 'RESERVATION_EXPIRED', 'message', 'The reservation expired and coins were restored');
    END IF;
  END IF;

  IF current_user = 'anon'
     OR coalesce(auth.role(), 'anon') = 'anon'
     OR (auth.uid() IS NULL AND NOT public._is_trusted_backend()) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot finalize reservations';
  END IF;

  IF NOT public._is_trusted_backend()
     AND NOT coalesce(public.is_admin(), false) THEN
    IF auth.uid() IS NULL OR auth.uid() <> v_res.user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You cannot finalize another user''s reservation';
    END IF;
  END IF;

  IF v_res.payment_mode = 'partial_coin' THEN
    IF p_payment_submission_id IS NULL THEN
      RAISE EXCEPTION 'PAYMENT_SUBMISSION_REQUIRED: Partial coin payment requires an approved fiat payment submission';
    END IF;
    IF v_submission.id IS NULL THEN
      SELECT * INTO v_submission FROM public.payment_submissions WHERE id = p_payment_submission_id;
    END IF;
    IF v_submission.id IS NULL THEN
      RAISE EXCEPTION 'PAYMENT_SUBMISSION_NOT_FOUND';
    END IF;
    IF v_submission.seller_id <> v_res.seller_id OR v_submission.plan_id <> v_res.plan_id THEN
      RAISE EXCEPTION 'PAYMENT_SUBMISSION_MISMATCH: Payment submission does not match reservation seller or plan';
    END IF;
    IF v_submission.status <> 'active' THEN
      RAISE EXCEPTION 'PAYMENT_SUBMISSION_NOT_APPROVED: Fiat payment submission must be approved first';
    END IF;
    IF v_submission.amount < v_res.remaining_cash_amount THEN
      RAISE EXCEPTION 'PAYMENT_SUBMISSION_UNDERPAID: Approved fiat amount (%) is less than remaining cash (%)', v_submission.amount, v_res.remaining_cash_amount;
    END IF;
  END IF;

  -- Explicit row lock on wallet before mutating balance
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_res.user_id FOR UPDATE;
  IF v_wallet.id IS NULL THEN
    RAISE EXCEPTION 'WALLET_NOT_FOUND';
  END IF;

  SELECT * INTO v_plan FROM public.plans WHERE id = v_res.plan_id;

  INSERT INTO public.coin_transactions (
    user_id, wallet_id, transaction_type, amount, status, idempotency_key, reference, metadata
  ) VALUES (
    v_res.user_id,
    v_wallet.id,
    CASE WHEN v_res.payment_mode = 'full_coin' THEN 'subscription_payment' ELSE 'subscription_partial_payment' END,
    v_res.coin_amount,
    'completed',
    'sub_pay_finalize_' || v_res.id::text,
    'Subscription Payment (Coins Applied: ' || v_res.coin_amount::text || ')',
    jsonb_build_object(
      'reservation_id', v_res.id,
      'plan_id', v_res.plan_id,
      'seller_id', v_res.seller_id,
      'payment_mode', v_res.payment_mode,
      'payment_submission_id', p_payment_submission_id,
      'coin_value', v_res.coin_value_amount,
      'remaining_cash', v_res.remaining_cash_amount
    )
  ) RETURNING * INTO v_tx;

  INSERT INTO public.coin_ledger_entries (
    transaction_id, account_type, wallet_id, user_id, entry_type, amount
  ) VALUES
    (v_tx.id, 'user_wallet', v_wallet.id, v_res.user_id, 'debit', v_res.coin_amount),
    (v_tx.id, 'platform_subscription', NULL, NULL, 'credit', v_res.coin_amount);

  -- Deduct reserved coins from allocated coin_lots
  FOR v_alloc IN
    SELECT lot_id, sum(coins_delta)::bigint AS qty
    FROM public.coin_lot_allocations
    WHERE reservation_id = v_res.id AND allocation_kind = 'reserve'
    GROUP BY lot_id
  LOOP
    UPDATE public.coin_lots
    SET remaining_coins = remaining_coins - v_alloc.qty,
        reserved_coins = greatest(0, reserved_coins - v_alloc.qty),
        updated_at = now()
    WHERE id = v_alloc.lot_id;

    INSERT INTO public.coin_lot_allocations (transaction_id, reservation_id, lot_id, allocation_kind, coins_delta)
    VALUES (v_tx.id, v_res.id, v_alloc.lot_id, 'finalize', v_alloc.qty);
  END LOOP;

  UPDATE public.wallets
  SET balance = balance - v_res.coin_amount,
      reserved_balance = greatest(0, reserved_balance - v_res.coin_amount),
      updated_at = now()
  WHERE id = v_wallet.id;

  UPDATE public.subscription_coin_reservations
  SET status = 'finalized',
      payment_submission_id = coalesce(p_payment_submission_id, payment_submission_id),
      transaction_id = v_tx.id,
      updated_at = now()
  WHERE id = v_res.id;

  IF v_res.payment_mode = 'full_coin' AND v_plan.id IS NOT NULL THEN
    PERFORM public.activate_seller_plan(
      v_res.seller_id,
      v_res.plan_id,
      interval '30 days',
      'Paid 100% with Zitro Coins (Reservation: ' || v_res.id::text || ')'
    );
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'reservation_id', v_res.id,
    'transaction_id', v_tx.id,
    'coins_deducted', v_res.coin_amount,
    'status', 'finalized'
  );
END;
$$;

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.expire_due_coin_lots(p_limit int DEFAULT 100)
CREATE OR REPLACE FUNCTION public.expire_due_coin_lots(p_limit int DEFAULT 100)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_lot RECORD;
  v_wallet public.wallets;
  v_expired_amt bigint;
  v_tx_id uuid;
  v_expired_lots int := 0;
  v_expired_coins bigint := 0;
BEGIN
  IF NOT public._is_trusted_backend()
     AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'FORBIDDEN: Service or owner role required to expire coin lots';
  END IF;

  FOR v_lot IN
    SELECT * FROM public.coin_lots
    WHERE is_purchased = false
      AND expires_at IS NOT NULL
      AND expires_at <= now()
      AND remaining_coins > reserved_coins
    ORDER BY expires_at ASC, id ASC
    LIMIT least(greatest(coalesce(p_limit, 100), 1), 500)
    FOR UPDATE SKIP LOCKED
  LOOP
    SELECT * INTO v_wallet FROM public.wallets WHERE id = v_lot.wallet_id FOR UPDATE;
    v_expired_amt := v_lot.remaining_coins - v_lot.reserved_coins;
    IF v_expired_amt <= 0 OR v_wallet.id IS NULL THEN
      CONTINUE;
    END IF;

    INSERT INTO public.coin_transactions (
      transaction_type, user_id, wallet_id, amount, status, idempotency_key, reference, metadata
    ) VALUES (
      'coin_expiry',
      v_wallet.user_id,
      v_wallet.id,
      v_expired_amt,
      'completed',
      'lot_expiry_' || v_lot.id::text || '_' || extract(epoch FROM v_lot.expires_at)::bigint::text,
      'Expired Promotional / Reward Coins',
      jsonb_build_object('lot_id', v_lot.id, 'origin_type', v_lot.origin_type, 'expired_at', v_lot.expires_at)
    ) RETURNING id INTO v_tx_id;

    INSERT INTO public.coin_ledger_entries (
      transaction_id, account_type, wallet_id, user_id, entry_type, amount
    ) VALUES
      (v_tx_id, 'user_wallet', v_wallet.id, v_wallet.user_id, 'debit', v_expired_amt),
      (v_tx_id, 'platform_expiry', NULL, NULL, 'credit', v_expired_amt);

    UPDATE public.coin_lots
    SET remaining_coins = remaining_coins - v_expired_amt,
        updated_at = now()
    WHERE id = v_lot.id;

    INSERT INTO public.coin_lot_allocations (transaction_id, lot_id, allocation_kind, coins_delta)
    VALUES (v_tx_id, v_lot.id, 'expiry', v_expired_amt);

    UPDATE public.wallets
    SET balance = balance - v_expired_amt,
        updated_at = now()
    WHERE id = v_wallet.id;

    INSERT INTO public.coin_event_outbox (event_type, user_id, transaction_id, disposition, payload)
    VALUES (
      'coins_expired',
      v_wallet.user_id,
      v_tx_id,
      'pending',
      jsonb_build_object('amount', v_expired_amt, 'origin_type', v_lot.origin_type, 'lot_id', v_lot.id)
    );

    v_expired_lots := v_expired_lots + 1;
    v_expired_coins := v_expired_coins + v_expired_amt;
  END LOOP;

  RETURN jsonb_build_object('expired_lots', v_expired_lots, 'expired_coins', v_expired_coins, 'swept_at', now());
END;
$$;

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.get_wallet_summary(p_user_id uuid)
CREATE OR REPLACE FUNCTION public.get_wallet_summary(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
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
$$;

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.admin_adjust_wallet( p_user_id uuid, p_amount bigint, p_direction text, p_reason text, p_reference text DEFAULT NULL::text, p_owner_override boolean DEFAULT false )
CREATE OR REPLACE FUNCTION public.admin_adjust_wallet(
  p_user_id uuid,
  p_amount bigint,
  p_direction text,
  p_reason text,
  p_reference text DEFAULT NULL::text,
  p_owner_override boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_owner_id uuid := auth.uid();
  v_tx public.coin_transactions;
  v_clean_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_clean_ref text := nullif(btrim(coalesce(p_reference, '')), '');
  v_key text := 'admin_adj_' || gen_random_uuid()::text;
  v_prev_summary jsonb;
  v_new_summary jsonb;
  v_daily_issued bigint := 0;
BEGIN
  IF NOT public._is_trusted_backend()
     AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can manually issue or adjust coins';
  END IF;

  IF v_clean_reason IS NULL OR char_length(v_clean_reason) < 5 THEN
    RAISE EXCEPTION 'INVALID_REASON: Clear explanation of at least 5 characters is required';
  END IF;

  IF v_clean_ref IS NULL OR char_length(v_clean_ref) < 3 THEN
    RAISE EXCEPTION 'REFERENCE_REQUIRED: A unique adjustment reference is required';
  END IF;

  IF p_amount IS NULL OR p_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Amount must be positive';
  END IF;

  IF p_direction = 'credit' THEN
    IF NOT coalesce(p_owner_override, false) THEN
      IF p_amount > 100 THEN
        RAISE EXCEPTION 'ACTION_LIMIT_EXCEEDED: Standard manual issuance is capped at 100 coins per action';
      END IF;
      SELECT coalesce(sum((new_data->>'amount')::bigint), 0) INTO v_daily_issued
      FROM public.coin_audit_logs
      WHERE admin_id = v_owner_id
        AND action = 'wallet_adjustment_credit'
        AND created_at >= now() - interval '24 hours';

      IF (v_daily_issued + p_amount) > 500 THEN
        RAISE EXCEPTION 'DAILY_ISSUANCE_LIMIT_EXCEEDED: Daily manual issuance limit of 500 coins reached (% used today)', v_daily_issued;
      END IF;
    END IF;
  END IF;

  v_prev_summary := public.get_wallet_summary(p_user_id);

  PERFORM set_config('app.trusted_payment_service', 'true', true);

  IF p_direction = 'credit' THEN
    v_tx := public.credit_coins(
      p_user_id,
      p_amount,
      'admin_adjustment',
      v_key,
      'Owner Grant [' || v_clean_ref || ']: ' || left(v_clean_reason, 60),
      jsonb_build_object(
        'admin_id', v_owner_id,
        'reason', v_clean_reason,
        'reference_code', v_clean_ref,
        'origin_type', 'owner_free_grant',
        'owner_override', coalesce(p_owner_override, false),
        'direction', 'credit'
      ),
      'system_promotions'
    );
  ELSIF p_direction = 'debit' THEN
    v_tx := public.debit_coins(
      p_user_id,
      p_amount,
      'admin_adjustment',
      v_key,
      'Owner Debit [' || v_clean_ref || ']: ' || left(v_clean_reason, 60),
      jsonb_build_object(
        'admin_id', v_owner_id,
        'reason', v_clean_reason,
        'reference_code', v_clean_ref,
        'direction', 'debit'
      ),
      'system_promotions'
    );
  ELSE
    RAISE EXCEPTION 'INVALID_DIRECTION: Must be credit or debit';
  END IF;

  v_new_summary := public.get_wallet_summary(p_user_id);

  IF v_owner_id IS NULL THEN
    SELECT ur.user_id INTO v_owner_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;
  END IF;

  INSERT INTO public.coin_audit_logs (
    admin_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_owner_id,
    'wallet_adjustment_' || p_direction,
    'wallet',
    p_user_id::text,
    v_prev_summary,
    v_new_summary || jsonb_build_object('amount', p_amount, 'reference_code', v_clean_ref, 'owner_override', coalesce(p_owner_override, false)),
    '[' || v_clean_ref || '] ' || v_clean_reason
  );

  RETURN jsonb_build_object(
    'success', true,
    'transaction_id', v_tx.id,
    'direction', p_direction,
    'amount', p_amount,
    'new_balance', v_new_summary->'balance'
  );
END;
$$;

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.admin_reverse_coin_gift(p_gift_id uuid, p_reason text)
CREATE OR REPLACE FUNCTION public.admin_reverse_coin_gift(p_gift_id uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id uuid := auth.uid();
  v_gift public.coin_gifts;
  v_first_id uuid;
  v_second_id uuid;
  v_rec_wallet public.wallets;
  v_snd_wallet public.wallets;
  v_rec_lot public.coin_lots;
  v_rev_debit_tx public.coin_transactions;
  v_rev_credit_tx public.coin_transactions;
  v_clean_reason text := btrim(coalesce(p_reason, ''));
BEGIN
  IF NOT public._is_trusted_backend()
     AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can reverse coin gifts';
  END IF;

  IF char_length(v_clean_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Reversal reason must be at least 5 characters';
  END IF;

  SELECT * INTO v_gift FROM public.coin_gifts WHERE id = p_gift_id FOR UPDATE;
  IF v_gift.id IS NULL THEN
    RAISE EXCEPTION 'GIFT_NOT_FOUND';
  END IF;

  IF v_gift.status = 'reversed' THEN
    RAISE EXCEPTION 'GIFT_ALREADY_REVERSED';
  END IF;

  IF v_gift.created_at < now() - interval '24 hours' THEN
    RAISE EXCEPTION 'GIFT_REVERSAL_WINDOW_EXPIRED: Wrong-recipient reversal is permitted only within 24 hours of sending';
  END IF;

  IF v_gift.sender_user_id < v_gift.recipient_user_id THEN
    v_first_id := v_gift.sender_user_id; v_second_id := v_gift.recipient_user_id;
  ELSE
    v_first_id := v_gift.recipient_user_id; v_second_id := v_gift.sender_user_id;
  END IF;

  PERFORM 1 FROM public.wallets WHERE user_id = v_first_id FOR UPDATE;
  PERFORM 1 FROM public.wallets WHERE user_id = v_second_id FOR UPDATE;

  SELECT * INTO v_rec_wallet FROM public.wallets WHERE user_id = v_gift.recipient_user_id;
  SELECT * INTO v_snd_wallet FROM public.wallets WHERE user_id = v_gift.sender_user_id;

  IF v_gift.gift_lot_id IS NOT NULL THEN
    SELECT * INTO v_rec_lot FROM public.coin_lots WHERE id = v_gift.gift_lot_id FOR UPDATE;
    IF v_rec_lot.id IS NULL OR v_rec_lot.remaining_coins < v_gift.coin_amount OR v_rec_lot.reserved_coins > 0 THEN
      RAISE EXCEPTION 'GIFT_ALREADY_SPENT_OR_RESERVED: Reversal is permitted only if recipient has not spent or reserved the gifted coins';
    END IF;
  ELSIF (v_rec_wallet.balance - v_rec_wallet.reserved_balance) < v_gift.coin_amount THEN
    RAISE EXCEPTION 'GIFT_ALREADY_SPENT_OR_RESERVED: Recipient balance is below gifted amount';
  END IF;

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, wallet_id, amount, status, idempotency_key, reference, reversal_of_transaction_id, metadata
  ) VALUES (
    'reversal', v_gift.recipient_user_id, v_rec_wallet.id, v_gift.coin_amount, 'completed',
    'gift_rev_debit_' || v_gift.id::text, 'Coin Gift Reversal: ' || v_clean_reason,
    v_gift.recipient_transaction_id, jsonb_build_object('gift_id', v_gift.id, 'reason', v_clean_reason)
  ) RETURNING * INTO v_rev_debit_tx;

  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_rev_debit_tx.id, 'user_wallet', v_rec_wallet.id, v_gift.recipient_user_id, 'debit', v_gift.coin_amount),
    (v_rev_debit_tx.id, 'escrow_reserve', NULL, NULL, 'credit', v_gift.coin_amount);

  IF v_rec_lot.id IS NOT NULL THEN
    UPDATE public.coin_lots SET remaining_coins = remaining_coins - v_gift.coin_amount, updated_at = now() WHERE id = v_rec_lot.id;
    INSERT INTO public.coin_lot_allocations (transaction_id, lot_id, allocation_kind, coins_delta)
    VALUES (v_rev_debit_tx.id, v_rec_lot.id, 'reversal', v_gift.coin_amount);
  END IF;

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, wallet_id, beneficiary_user_id, amount, status, idempotency_key, reference, reversal_of_transaction_id, metadata
  ) VALUES (
    'refund', v_gift.sender_user_id, v_snd_wallet.id, v_gift.sender_user_id, v_gift.coin_amount, 'completed',
    'gift_rev_refund_' || v_gift.id::text, 'Coin Gift Refunded: ' || v_clean_reason,
    v_gift.sender_transaction_id, jsonb_build_object('gift_id', v_gift.id, 'reason', v_clean_reason)
  ) RETURNING * INTO v_rev_credit_tx;

  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_rev_credit_tx.id, 'escrow_reserve', NULL, NULL, 'debit', v_gift.coin_amount),
    (v_rev_credit_tx.id, 'user_wallet', v_snd_wallet.id, v_gift.sender_user_id, 'credit', v_gift.coin_amount);

  -- Restore refunded coins as purchased lot to sender
  INSERT INTO public.coin_lots (
    wallet_id, user_id, origin_type, is_purchased, is_giftable, country_code,
    original_coins, remaining_coins, reserved_coins, expires_at,
    source_transaction_id, gift_id, metadata
  ) VALUES (
    v_snd_wallet.id, v_gift.sender_user_id, 'purchased', true, true, v_gift.country_code,
    v_gift.coin_amount, v_gift.coin_amount, 0, NULL,
    v_rev_credit_tx.id, v_gift.id, jsonb_build_object('reversed_gift_id', v_gift.id)
  );

  UPDATE public.wallets SET balance = balance - v_gift.coin_amount, updated_at = now() WHERE id = v_rec_wallet.id;
  UPDATE public.wallets SET balance = balance + v_gift.coin_amount, updated_at = now() WHERE id = v_snd_wallet.id;

  UPDATE public.coin_gifts
  SET status = 'reversed', reversal_transaction_id = v_rev_debit_tx.id,
      reversed_by = v_admin_id, reversal_reason = v_clean_reason, reversed_at = now()
  WHERE id = v_gift.id;

  IF v_gift.comment_id IS NOT NULL THEN
    UPDATE public.listing_comments
    SET gift_coins_total = greatest(0, gift_coins_total - v_gift.coin_amount),
        gift_count = greatest(0, gift_count - 1), updated_at = now()
    WHERE id = v_gift.comment_id;
  END IF;

  IF v_admin_id IS NULL THEN
    SELECT ur.user_id INTO v_admin_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;
  END IF;

  INSERT INTO public.social_moderation_audit_logs (
    actor_id, action, target_type, target_id, previous_data, new_data, reason
  ) VALUES (
    v_admin_id, 'coin_gift_reversed', 'coin_gift', v_gift.id, to_jsonb(v_gift),
    jsonb_build_object('status', 'reversed', 'debit_tx', v_rev_debit_tx.id, 'credit_tx', v_rev_credit_tx.id),
    v_clean_reason
  );

  PERFORM public.emit_user_notification(
    v_gift.recipient_user_id, 'wallet_reversal', 'gifts', 'Coin gift reversed',
    v_gift.coin_amount::text || ' Zitro Coins from a gift were reversed. Reason: ' || v_clean_reason,
    NULL, 'coin_gift', v_gift.id, v_gift.entity_type, v_gift.entity_id, v_gift.comment_id, '/wallet', false,
    jsonb_build_object('gift_id', v_gift.id), 'notif_gift_rev_rec_' || v_gift.id::text
  );

  PERFORM public.emit_user_notification(
    v_gift.sender_user_id, 'coin_gift_refunded', 'gifts', 'Coin gift refunded',
    v_gift.coin_amount::text || ' Zitro Coins were returned to your wallet. Reason: ' || v_clean_reason,
    NULL, 'coin_gift', v_gift.id, v_gift.entity_type, v_gift.entity_id, v_gift.comment_id, '/wallet', false,
    jsonb_build_object('gift_id', v_gift.id), 'notif_gift_rev_snd_' || v_gift.id::text
  );

  RETURN jsonb_build_object('success', true, 'gift_id', v_gift.id, 'status', 'reversed');
END;
$$;

-- Hardened from drizzle/migrations/0102_spec1_core_wallets_lots_rbac_and_gifts.sql: public.process_coin_event_outbox(p_batch_size int DEFAULT 50)
CREATE OR REPLACE FUNCTION public.process_coin_event_outbox(p_batch_size int DEFAULT 50)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  r RECORD;
  v_processed int := 0;
  v_dlq int := 0;
BEGIN
  IF NOT public._is_trusted_backend()
     AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'FORBIDDEN: Service or owner role required to process event outbox';
  END IF;

  FOR r IN
    SELECT * FROM public.coin_event_outbox
    WHERE processed_at IS NULL
      AND disposition = 'pending'
      AND attempts < max_attempts
    ORDER BY created_at ASC
    LIMIT least(greatest(coalesce(p_batch_size, 50), 1), 200)
    FOR UPDATE SKIP LOCKED
  LOOP
    BEGIN
      UPDATE public.coin_event_outbox
      SET attempts = attempts + 1, last_attempt_at = now()
      WHERE id = r.id;

      IF r.event_type = 'coins_expired' THEN
        PERFORM public.emit_user_notification(
          r.user_id, 'coins_expired', 'zitro',
          'Promotional coins expired',
          coalesce((r.payload->>'amount')::text, '0') || ' free promotional/reward Zitro Coins expired after their 90-day validity window.',
          NULL, 'coin_transaction', r.transaction_id, NULL, NULL, NULL, '/wallet', false,
          r.payload, 'notif_outbox_' || r.id::text
        );
      END IF;

      UPDATE public.coin_event_outbox
      SET processed_at = now(),
          disposition = 'delivered',
          last_error = NULL
      WHERE id = r.id;

      v_processed := v_processed + 1;
    EXCEPTION WHEN OTHERS THEN
      UPDATE public.coin_event_outbox
      SET last_error = SQLERRM,
          disposition = CASE WHEN (attempts + 1) >= max_attempts THEN 'dlq' ELSE 'pending' END
      WHERE id = r.id;
      v_dlq := v_dlq + 1;
    END;
  END LOOP;

  RETURN jsonb_build_object('processed', v_processed, 'failed_or_dlq', v_dlq, 'ran_at', now());
END;
$$;

-- Hardened from drizzle/migrations/0103_spec1_purchase_lifecycle_discrepancy_and_slas.sql: public.verify_and_credit_purchase_order( p_order_id uuid, p_verified_amount numeric, p_verified_currency text, p_bank_settlement_reference text, p_verification_notes text DEFAULT NULL::text )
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
  IF NOT public._is_trusted_backend()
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

-- Hardened from drizzle/migrations/0103_spec1_purchase_lifecycle_discrepancy_and_slas.sql: public.confirm_second_review_purchase_order( p_order_id uuid, p_notes text )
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
  IF NOT public._is_trusted_backend()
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

-- Hardened from drizzle/migrations/0103_spec1_purchase_lifecycle_discrepancy_and_slas.sql: public.admin_reject_coin_purchase_order(p_order_id uuid, p_reason text)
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
  IF NOT public._is_trusted_backend()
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

-- Hardened from drizzle/migrations/0103_spec1_purchase_lifecycle_discrepancy_and_slas.sql: public.expire_due_coin_purchase_orders()
CREATE OR REPLACE FUNCTION public.expire_due_coin_purchase_orders()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_count int := 0;
BEGIN
  IF NOT public._is_trusted_backend()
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

-- Hardened from drizzle/migrations/0103_spec1_purchase_lifecycle_discrepancy_and_slas.sql: public.process_coin_order_slas()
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
  IF NOT public._is_trusted_backend()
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

INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261217030400', '0104_spec1_security_definer_auth_hardening')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
