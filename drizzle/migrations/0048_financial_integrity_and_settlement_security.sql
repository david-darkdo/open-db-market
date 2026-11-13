-- ====================================================================
-- PHASE 2.1 MIGRATION: FINANCIAL INTEGRITY, SETTLEMENT SECURITY & LEDGER RECONCILIATION
-- ====================================================================

-- 1. Schema Enhancements
-- --------------------------------------------------------------------
ALTER TABLE public.subscription_coin_reservations
ADD COLUMN IF NOT EXISTS idempotency_key TEXT UNIQUE;

ALTER TABLE public.payment_submissions
ADD COLUMN IF NOT EXISTS coin_reservation_id UUID REFERENCES public.subscription_coin_reservations(id) ON DELETE SET NULL;

ALTER TABLE public.coin_purchase_orders
ADD COLUMN IF NOT EXISTS proof_media_id UUID REFERENCES public.media_assets(id) ON DELETE SET NULL,
ADD COLUMN IF NOT EXISTS verified_at TIMESTAMPTZ,
ADD COLUMN IF NOT EXISTS verified_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
ADD COLUMN IF NOT EXISTS credit_transaction_id UUID REFERENCES public.coin_transactions(id) ON DELETE SET NULL,
ADD COLUMN IF NOT EXISTS verification_notes TEXT;

ALTER TABLE public.coin_event_outbox
ADD COLUMN IF NOT EXISTS attempts INT NOT NULL DEFAULT 0,
ADD COLUMN IF NOT EXISTS last_attempt_at TIMESTAMPTZ,
ADD COLUMN IF NOT EXISTS last_error TEXT,
ADD COLUMN IF NOT EXISTS max_attempts INT NOT NULL DEFAULT 5;

-- 2. Ledger Immutability Guards
-- --------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.prevent_coin_ledger_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
    RAISE EXCEPTION 'IMMUTABLE_LEDGER: Coin ledger entries cannot be modified or deleted. Reversals must be posted as compensating transactions.';
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_coin_ledger_mutation ON public.coin_ledger_entries;
CREATE TRIGGER trg_prevent_coin_ledger_mutation
BEFORE UPDATE OR DELETE ON public.coin_ledger_entries
FOR EACH ROW
EXECUTE FUNCTION public.prevent_coin_ledger_mutation();

CREATE OR REPLACE FUNCTION public.prevent_coin_transaction_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'IMMUTABLE_TRANSACTIONS: Posted coin transactions cannot be deleted';
    END IF;
    IF TG_OP = 'UPDATE' THEN
        IF OLD.amount <> NEW.amount OR OLD.user_id <> NEW.user_id OR OLD.transaction_type <> NEW.transaction_type THEN
            RAISE EXCEPTION 'IMMUTABLE_TRANSACTIONS: Core transaction fields (amount, user, type) cannot be altered once posted';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_coin_transaction_mutation ON public.coin_transactions;
CREATE TRIGGER trg_prevent_coin_transaction_mutation
BEFORE UPDATE OR DELETE ON public.coin_transactions
FOR EACH ROW
EXECUTE FUNCTION public.prevent_coin_transaction_mutation();

-- 3. Stored Procedures Hardening with Safe search_path and Strict Authorization
-- --------------------------------------------------------------------

-- A. get_wallet_summary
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
  -- Security check: owner, admin, or service_role only (null-safe)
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

  SELECT coalesce(sum(amount), 0) INTO v_purchased FROM public.coin_transactions WHERE user_id = p_user_id AND transaction_type = 'purchase' AND status = 'completed';
  SELECT coalesce(sum(amount), 0) INTO v_earned FROM public.coin_transactions WHERE user_id = p_user_id AND transaction_type in ('reward', 'onboarding_reward', 'referral_reward') AND status = 'completed';
  SELECT coalesce(sum(amount), 0) INTO v_received FROM public.coin_transactions WHERE beneficiary_user_id = p_user_id AND transaction_type in ('gift_received', 'transfer_received') AND status = 'completed';
  SELECT coalesce(sum(amount), 0) INTO v_spent FROM public.coin_transactions WHERE user_id = p_user_id AND transaction_type in ('subscription_payment', 'subscription_partial_payment', 'activity_spend', 'gift_sent', 'transfer_sent') AND status = 'completed';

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

-- B. credit_coins (Trusted Server or Admin ONLY)
CREATE OR REPLACE FUNCTION public.credit_coins(
    p_user_id UUID,
    p_amount BIGINT,
    p_type TEXT,
    p_idempotency_key TEXT,
    p_reference TEXT DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb,
    p_source_account TEXT DEFAULT 'system_treasury'
)
RETURNS public.coin_transactions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_wallet public.wallets;
    v_tx public.coin_transactions;
BEGIN
    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'INVALID_AMOUNT: Credit amount must be positive';
    END IF;

    -- Strict Authorization: only service_role, admin, or trusted server setting
    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        IF current_setting('app.trusted_payment_service', true) IS DISTINCT FROM 'true' THEN
            RAISE EXCEPTION 'FORBIDDEN: Coin crediting requires trusted server-role or administrator authority';
        END IF;
    END IF;

    -- Check idempotency
    SELECT * INTO v_tx FROM public.coin_transactions WHERE idempotency_key = p_idempotency_key;
    IF v_tx.id IS NOT NULL THEN
        RETURN v_tx;
    END IF;

    PERFORM public.get_or_create_wallet(p_user_id);
    SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;

    IF v_wallet.status <> 'active' THEN
        RAISE EXCEPTION 'WALLET_INACTIVE: Wallet status is %', v_wallet.status;
    END IF;

    -- 1. Create Transaction
    INSERT INTO public.coin_transactions (
        transaction_type,
        user_id,
        amount,
        status,
        idempotency_key,
        reference,
        metadata
    ) VALUES (
        p_type,
        p_user_id,
        p_amount,
        'completed',
        p_idempotency_key,
        p_reference,
        p_metadata
    ) RETURNING * INTO v_tx;

    -- 2. Balanced Double-Entry Ledger: Debit platform source account, Credit user wallet
    INSERT INTO public.coin_ledger_entries (
        transaction_id,
        account_type,
        wallet_id,
        user_id,
        entry_type,
        amount
    ) VALUES 
    (v_tx.id, p_source_account, NULL, NULL, 'debit', p_amount),
    (v_tx.id, 'user_wallet', v_wallet.id, p_user_id, 'credit', p_amount);

    -- 3. Update Wallet Balance
    UPDATE public.wallets
    SET balance = balance + p_amount, updated_at = now()
    WHERE id = v_wallet.id;

    RETURN v_tx;
END;
$$;

-- C. debit_coins (Owner, Admin, or Service-Role ONLY)
CREATE OR REPLACE FUNCTION public.debit_coins(
    p_user_id UUID,
    p_amount BIGINT,
    p_type TEXT,
    p_idempotency_key TEXT,
    p_reference TEXT DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb,
    p_dest_account TEXT DEFAULT 'system_revenue'
)
RETURNS public.coin_transactions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_wallet public.wallets;
    v_tx public.coin_transactions;
    v_spendable BIGINT;
BEGIN
    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'INVALID_AMOUNT: Debit amount must be positive';
    END IF;

    -- Strict Authorization: owner, admin, or service_role only
    IF current_user = 'anon' 
       OR coalesce(auth.role(), 'anon') = 'anon' 
       OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user <> 'postgres') THEN
        RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot debit wallets';
    END IF;

    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
            RAISE EXCEPTION 'ACCESS_DENIED: You cannot debit another user''s wallet';
        END IF;
    END IF;

    -- Check idempotency
    SELECT * INTO v_tx FROM public.coin_transactions WHERE idempotency_key = p_idempotency_key;
    IF v_tx.id IS NOT NULL THEN
        RETURN v_tx;
    END IF;

    PERFORM public.get_or_create_wallet(p_user_id);
    SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;

    IF v_wallet.status <> 'active' THEN
        RAISE EXCEPTION 'WALLET_INACTIVE: Wallet status is %', v_wallet.status;
    END IF;

    v_spendable := v_wallet.balance - v_wallet.reserved_balance;
    IF v_spendable < p_amount THEN
        RAISE EXCEPTION 'INSUFFICIENT_COINS: Spendable balance is %, requested %', v_spendable, p_amount;
    END IF;

    -- 1. Create Transaction
    INSERT INTO public.coin_transactions (
        transaction_type,
        user_id,
        amount,
        status,
        idempotency_key,
        reference,
        metadata
    ) VALUES (
        p_type,
        p_user_id,
        p_amount,
        'completed',
        p_idempotency_key,
        p_reference,
        p_metadata
    ) RETURNING * INTO v_tx;

    -- 2. Balanced Double-Entry Ledger: Debit user wallet, Credit platform destination account
    INSERT INTO public.coin_ledger_entries (
        transaction_id,
        account_type,
        wallet_id,
        user_id,
        entry_type,
        amount
    ) VALUES 
    (v_tx.id, 'user_wallet', v_wallet.id, p_user_id, 'debit', p_amount),
    (v_tx.id, p_dest_account, NULL, NULL, 'credit', p_amount);

    -- 3. Update Wallet Balance
    UPDATE public.wallets
    SET balance = balance - p_amount, updated_at = now()
    WHERE id = v_wallet.id;

    RETURN v_tx;
END;
$$;

-- D. reserve_coins
CREATE OR REPLACE FUNCTION public.reserve_coins(
    p_user_id UUID,
    p_seller_id UUID,
    p_plan_id UUID,
    p_coin_amount INT,
    p_fiat_value NUMERIC,
    p_currency TEXT,
    p_remaining_cash NUMERIC,
    p_payment_mode TEXT,
    p_idempotency_key TEXT
)
RETURNS public.subscription_coin_reservations
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_wallet public.wallets;
    v_res public.subscription_coin_reservations;
    v_spendable BIGINT;
BEGIN
    IF p_coin_amount <= 0 THEN
        RAISE EXCEPTION 'INVALID_AMOUNT: Reserved coin amount must be positive';
    END IF;

    -- Strict Authorization: caller must own the user profile
    IF current_user = 'anon' 
       OR coalesce(auth.role(), 'anon') = 'anon' 
       OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user <> 'postgres') THEN
        RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot reserve coins';
    END IF;

    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
            RAISE EXCEPTION 'ACCESS_DENIED: You cannot reserve coins for another user';
        END IF;
        IF p_seller_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.sellers WHERE id = p_seller_id AND owner_id = p_user_id) THEN
            RAISE EXCEPTION 'ACCESS_DENIED: You do not own the specified seller showroom';
        END IF;
    END IF;

    -- Check idempotency
    SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE idempotency_key = p_idempotency_key;
    IF v_res.id IS NOT NULL THEN
        RETURN v_res;
    END IF;

    PERFORM public.get_or_create_wallet(p_user_id);
    SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;

    IF v_wallet.status <> 'active' THEN
        RAISE EXCEPTION 'WALLET_INACTIVE: Wallet status is %', v_wallet.status;
    END IF;

    v_spendable := v_wallet.balance - v_wallet.reserved_balance;
    IF v_spendable < p_coin_amount THEN
        RAISE EXCEPTION 'INSUFFICIENT_COINS: Spendable balance is %, requested %', v_spendable, p_coin_amount;
    END IF;

    -- Lock reserved amount in wallet
    UPDATE public.wallets
    SET reserved_balance = reserved_balance + p_coin_amount, updated_at = now()
    WHERE id = v_wallet.id;

    INSERT INTO public.subscription_coin_reservations (
        user_id,
        seller_id,
        plan_id,
        coin_amount,
        coin_value_amount,
        currency_code,
        remaining_cash_amount,
        payment_mode,
        status,
        idempotency_key,
        expires_at
    ) VALUES (
        p_user_id,
        p_seller_id,
        p_plan_id,
        p_coin_amount,
        p_fiat_value,
        coalesce(p_currency, 'NGN'),
        coalesce(p_remaining_cash, 0),
        p_payment_mode,
        'reserved',
        p_idempotency_key,
        now() + interval '30 minutes'
    ) RETURNING * INTO v_res;

    RETURN v_res;
END;
$$;

-- E. release_coin_reservation
CREATE OR REPLACE FUNCTION public.release_coin_reservation(
    p_reservation_id UUID,
    p_reason TEXT DEFAULT 'payment_cancelled'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_res public.subscription_coin_reservations;
    v_wallet public.wallets;
BEGIN
    SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE id = p_reservation_id FOR UPDATE;
    IF v_res.id IS NULL THEN
        RAISE EXCEPTION 'RESERVATION_NOT_FOUND';
    END IF;

    IF v_res.status <> 'reserved' THEN
        RETURN jsonb_build_object('success', false, 'status', v_res.status, 'message', 'Reservation already finalized or released');
    END IF;

    -- Authorization check: owner, admin, or service_role
    IF current_user = 'anon' 
       OR coalesce(auth.role(), 'anon') = 'anon' 
       OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user <> 'postgres') THEN
        RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot release reservations';
    END IF;

    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        IF auth.uid() IS NULL OR auth.uid() <> v_res.user_id THEN
            RAISE EXCEPTION 'ACCESS_DENIED: You cannot release another user''s reservation';
        END IF;
    END IF;

    SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_res.user_id FOR UPDATE;
    IF v_wallet.id IS NOT NULL THEN
        UPDATE public.wallets
        SET reserved_balance = GREATEST(0, reserved_balance - v_res.coin_amount), updated_at = now()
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

-- F. finalize_coin_subscription
CREATE OR REPLACE FUNCTION public.finalize_coin_subscription(
    p_reservation_id UUID,
    p_payment_submission_id UUID DEFAULT NULL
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
    v_sub_id UUID;
    v_plan public.plans;
    v_submission public.payment_submissions;
BEGIN
    SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE id = p_reservation_id FOR UPDATE;
    IF v_res.id IS NULL THEN
        RAISE EXCEPTION 'RESERVATION_NOT_FOUND';
    END IF;

    IF v_res.status = 'finalized' THEN
        RETURN jsonb_build_object('success', true, 'status', 'finalized', 'message', 'Reservation already finalized');
    END IF;

    IF v_res.status <> 'reserved' THEN
        RAISE EXCEPTION 'RESERVATION_ALREADY_PROCESSED: Status is %', v_res.status;
    END IF;

    -- Enforce Expiry: if expired, auto-release and reject
    IF v_res.expires_at < now() THEN
        UPDATE public.subscription_coin_reservations
        SET status = 'released', updated_at = now()
        WHERE id = v_res.id;

        UPDATE public.wallets
        SET reserved_balance = GREATEST(0, reserved_balance - v_res.coin_amount), updated_at = now()
        WHERE user_id = v_res.user_id;

        RAISE EXCEPTION 'RESERVATION_EXPIRED: The reservation has expired and coins were returned to spendable balance';
    END IF;

    -- Strict Authorization: owner, admin, or service_role
    IF current_user = 'anon' 
       OR coalesce(auth.role(), 'anon') = 'anon' 
       OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user <> 'postgres') THEN
        RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot finalize reservations';
    END IF;

    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        IF auth.uid() IS NULL OR auth.uid() <> v_res.user_id THEN
            RAISE EXCEPTION 'ACCESS_DENIED: You cannot finalize another user''s reservation';
        END IF;
    END IF;

    -- Partial-Coin Validation
    IF v_res.payment_mode = 'partial_coin' THEN
        IF p_payment_submission_id IS NULL THEN
            RAISE EXCEPTION 'PAYMENT_SUBMISSION_REQUIRED: Partial coin payment requires an approved fiat payment submission';
        END IF;

        SELECT * INTO v_submission FROM public.payment_submissions WHERE id = p_payment_submission_id;
        IF v_submission.id IS NULL THEN
            RAISE EXCEPTION 'PAYMENT_SUBMISSION_NOT_FOUND';
        END IF;

        IF v_submission.seller_id <> v_res.seller_id OR v_submission.plan_id <> v_res.plan_id THEN
            RAISE EXCEPTION 'PAYMENT_SUBMISSION_MISMATCH: Payment submission does not match reservation seller or plan';
        END IF;

        IF v_submission.status <> 'active' THEN
            RAISE EXCEPTION 'PAYMENT_SUBMISSION_NOT_APPROVED: Fiat payment submission must be approved before coin reservation is finalized';
        END IF;

        IF v_submission.amount < v_res.remaining_cash_amount THEN
            RAISE EXCEPTION 'PAYMENT_SUBMISSION_UNDERPAID: Approved fiat payment amount (%) is less than required remaining cash (%)', v_submission.amount, v_res.remaining_cash_amount;
        END IF;
    END IF;

    SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_res.user_id FOR UPDATE;
    IF v_wallet.id IS NULL THEN
        RAISE EXCEPTION 'WALLET_NOT_FOUND';
    END IF;

    SELECT * INTO v_plan FROM public.plans WHERE id = v_res.plan_id;
    IF v_plan.id IS NULL THEN
        RAISE EXCEPTION 'PLAN_NOT_FOUND';
    END IF;

    -- 1. Create Transaction
    INSERT INTO public.coin_transactions (
        transaction_type,
        user_id,
        amount,
        status,
        idempotency_key,
        reference,
        metadata
    ) VALUES (
        case when v_res.payment_mode = 'full_coin' then 'subscription_payment' else 'subscription_partial_payment' end,
        v_res.user_id,
        v_res.coin_amount,
        'completed',
        'sub_res_' || v_res.id::text,
        'plan_' || v_plan.code,
        jsonb_build_object(
            'reservation_id', v_res.id,
            'seller_id', v_res.seller_id,
            'plan_id', v_res.plan_id,
            'plan_name', v_plan.name,
            'payment_mode', v_res.payment_mode,
            'fiat_value', v_res.coin_value_amount,
            'payment_submission_id', p_payment_submission_id
        )
    ) RETURNING * INTO v_tx;

    -- 2. Balanced Double-Entry Ledger: Debit user wallet, Credit platform_subscription
    INSERT INTO public.coin_ledger_entries (
        transaction_id,
        account_type,
        wallet_id,
        user_id,
        entry_type,
        amount
    ) VALUES
    (v_tx.id, 'user_wallet', v_wallet.id, v_res.user_id, 'debit', v_res.coin_amount),
    (v_tx.id, 'platform_subscription', NULL, NULL, 'credit', v_res.coin_amount);

    -- 3. Settle Wallet Balances (decrement both balance and reserved_balance atomically)
    UPDATE public.wallets
    SET balance = balance - v_res.coin_amount,
        reserved_balance = GREATEST(0, reserved_balance - v_res.coin_amount),
        updated_at = now()
    WHERE id = v_wallet.id;

    -- 4. Mark Reservation Finalized
    UPDATE public.subscription_coin_reservations
    SET status = 'finalized', payment_submission_id = p_payment_submission_id, transaction_id = v_tx.id, updated_at = now() WHERE id = v_res.id;

    -- 5. Activate Subscription for Full-Coin (partial-coin activation is owned by payment submission activation)
    IF v_res.payment_mode = 'full_coin' THEN
        PERFORM set_config('app.subscription_activation', 'true', true);

        INSERT INTO public.seller_subscriptions (
            seller_id,
            plan_id,
            status,
            starts_at,
            expires_at,
            created_at,
            change_reason
        ) VALUES (
            v_res.seller_id,
            v_res.plan_id,
            'active',
            now(),
            now() + interval '30 days',
            now(),
            'Paid with Zitro Coins (Full Coin Payment)'
        ) RETURNING id INTO v_sub_id;

        UPDATE public.sellers
        SET plan_id = v_res.plan_id, updated_at = now()
        WHERE id = v_res.seller_id;
    ELSE
        SELECT id INTO v_sub_id FROM public.seller_subscriptions WHERE seller_id = v_res.seller_id AND status = 'active' ORDER BY expires_at DESC LIMIT 1;
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'subscription_id', v_sub_id,
        'coins_deducted', v_res.coin_amount,
        'transaction_id', v_tx.id
    );
END;
$$;

-- G. spend_coins_for_activity (Server-Enforced Cost Engine)
CREATE OR REPLACE FUNCTION public.spend_coins_for_activity(
    p_user_id UUID,
    p_activity_key TEXT,
    p_target_id UUID DEFAULT NULL,
    p_metadata JSONB DEFAULT '{}'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_rule public.coin_activity_rules;
    v_tx public.coin_transactions;
    v_idempotency TEXT;
BEGIN
    -- Verify active activity rule and retrieve trusted server cost
    SELECT * INTO v_rule
    FROM public.coin_activity_rules
    WHERE activity_key = p_activity_key AND rule_kind = 'cost' AND is_active = true;

    IF v_rule.id IS NULL THEN
        RAISE EXCEPTION 'ACTIVITY_RULE_NOT_FOUND: Cost rule % is invalid or inactive', p_activity_key;
    END IF;

    -- Strict Authorization: owner, admin, or service-role
    IF current_user = 'anon' 
       OR coalesce(auth.role(), 'anon') = 'anon' 
       OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user <> 'postgres') THEN
        RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot spend coins';
    END IF;

    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
            RAISE EXCEPTION 'ACCESS_DENIED: You cannot spend coins on behalf of another user';
        END IF;
    END IF;

    v_idempotency := 'act_' || p_user_id::text || '_' || p_activity_key || '_' || coalesce(p_target_id::text, 'gen') || '_' || to_char(now(), 'YYYYMMDDHH24MI');

    -- Debit coins using server-configured amount
    v_tx := public.debit_coins(
        p_user_id,
        v_rule.coin_amount,
        'activity_spend',
        v_idempotency,
        'Activity Spend: ' || v_rule.name,
        jsonb_build_object(
            'activity_key', p_activity_key,
            'target_id', p_target_id,
            'activity_name', v_rule.name,
            'custom_metadata', p_metadata
        ),
        'system_revenue'
    );

    RETURN jsonb_build_object(
        'success', true,
        'activity_key', p_activity_key,
        'coins_debited', v_rule.coin_amount,
        'transaction_id', v_tx.id
    );
END;
$$;

-- H. Ledger Reconciliation Functions
CREATE OR REPLACE FUNCTION public.reconcile_wallet(p_user_id UUID)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_wallet public.wallets;
    v_credits BIGINT;
    v_debits BIGINT;
    v_expected_balance BIGINT;
    v_is_balanced BOOLEAN;
BEGIN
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

    v_expected_balance := v_credits - v_debits;
    v_is_balanced := (v_wallet.balance = v_expected_balance);

    RETURN jsonb_build_object(
        'user_id', p_user_id,
        'wallet_id', v_wallet.id,
        'wallet_balance', v_wallet.balance,
        'reserved_balance', v_wallet.reserved_balance,
        'spendable_balance', (v_wallet.balance - v_wallet.reserved_balance),
        'ledger_credits', v_credits,
        'ledger_debits', v_debits,
        'ledger_balance', v_expected_balance,
        'is_balanced', v_is_balanced,
        'status', v_wallet.status
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_reconcile_all_wallets()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_total_wallets INT;
    v_mismatches JSONB := '[]'::jsonb;
    r RECORD;
    v_rec JSONB;
BEGIN
    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        RAISE EXCEPTION 'FORBIDDEN: Admin authorization required for system ledger reconciliation';
    END IF;

    SELECT count(*) INTO v_total_wallets FROM public.wallets;

    FOR r IN SELECT user_id FROM public.wallets LOOP
        v_rec := public.reconcile_wallet(r.user_id);
        IF (v_rec->>'is_balanced')::boolean = false THEN
            v_mismatches := v_mismatches || jsonb_build_array(v_rec);
        END IF;
    END LOOP;

    RETURN jsonb_build_object(
        'total_wallets_audited', v_total_wallets,
        'balanced_wallets_count', (v_total_wallets - jsonb_array_length(v_mismatches)),
        'mismatched_wallets_count', jsonb_array_length(v_mismatches),
        'has_discrepancies', (jsonb_array_length(v_mismatches) > 0),
        'mismatches', v_mismatches,
        'audited_at', now()
    );
END;
$$;

-- I. Coin Purchase Orders & Verification
CREATE OR REPLACE FUNCTION public.create_coin_purchase_order(
    p_package_id UUID,
    p_payment_channel TEXT DEFAULT 'bank_transfer'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_user_id UUID := auth.uid();
    v_pkg public.coin_packages;
    v_rate public.coin_currency_rates;
    v_ref TEXT;
    v_order public.coin_purchase_orders;
    v_total_coins BIGINT;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
    END IF;

    SELECT * INTO v_pkg FROM public.coin_packages WHERE id = p_package_id AND is_active = true;
    IF v_pkg.id IS NULL THEN
        RAISE EXCEPTION 'PACKAGE_NOT_FOUND_OR_INACTIVE';
    END IF;

    SELECT * INTO v_rate FROM public.coin_currency_rates WHERE currency_code = v_pkg.currency_code AND is_active = true;

    v_total_coins := v_pkg.coin_amount + coalesce(v_pkg.bonus_coins, 0);
    v_ref := 'ZTC-ORD-' || to_char(now(), 'YYMMDD') || '-' || upper(substr(md5(random()::text), 1, 6));

    INSERT INTO public.coin_purchase_orders (
        user_id,
        package_id,
        coins_purchased,
        bonus_coins,
        total_coins,
        currency_code,
        price_amount,
        applied_rate_snapshot,
        payment_channel,
        payment_reference,
        status,
        idempotency_key
    ) VALUES (
        v_user_id,
        v_pkg.id,
        v_pkg.coin_amount,
        coalesce(v_pkg.bonus_coins, 0),
        v_total_coins,
        v_pkg.currency_code,
        v_pkg.price_amount,
        jsonb_build_object(
            'package_title', v_pkg.title,
            'package_coins', v_pkg.coin_amount,
            'bonus_coins', v_pkg.bonus_coins,
            'price_amount', v_pkg.price_amount,
            'currency_code', v_pkg.currency_code,
            'rate_price_per_coin', coalesce(v_rate.price_per_coin, 50),
            'timestamp', now()
        ),
        p_payment_channel,
        v_ref,
        'pending',
        'ord_' || v_ref
    ) RETURNING * INTO v_order;

    RETURN jsonb_build_object(
        'order_id', v_order.id,
        'reference', v_order.payment_reference,
        'package_title', v_pkg.title,
        'total_coins', v_total_coins,
        'price_amount', v_pkg.price_amount,
        'currency_code', v_pkg.currency_code,
        'status', v_order.status
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.verify_and_credit_purchase_order(
    p_order_id UUID,
    p_verified_amount NUMERIC,
    p_verified_currency TEXT,
    p_verification_notes TEXT DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_order public.coin_purchase_orders;
    v_tx public.coin_transactions;
    v_admin_id UUID := auth.uid();
BEGIN
    -- Strict Authorization: Admin or Service Role only
    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        RAISE EXCEPTION 'FORBIDDEN: Admin authorization required to verify and credit coin purchase orders';
    END IF;

    SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
    IF v_order.id IS NULL THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND';
    END IF;

    IF v_order.status = 'completed' THEN
        RETURN jsonb_build_object('success', true, 'status', 'completed', 'message', 'Order was already verified and credited');
    END IF;

    IF v_order.status NOT IN ('pending', 'processing') THEN
        RAISE EXCEPTION 'ORDER_INVALID_STATUS: Order status is %', v_order.status;
    END IF;

    -- Validate Amount and Currency
    IF p_verified_amount < v_order.price_amount THEN
        RAISE EXCEPTION 'AMOUNT_MISMATCH: Verified amount (%) is less than order amount (%)', p_verified_amount, v_order.price_amount;
    END IF;

    IF upper(p_verified_currency) <> upper(v_order.currency_code) THEN
        RAISE EXCEPTION 'CURRENCY_MISMATCH: Verified currency (%) does not match order currency (%)', p_verified_currency, v_order.currency_code;
    END IF;

    -- Atomically credit coins using trusted service authorization
    PERFORM set_config('app.trusted_payment_service', 'true', true);

    v_tx := public.credit_coins(
        v_order.user_id,
        v_order.total_coins,
        'purchase',
        'credit_order_' || v_order.id::text,
        'Coin Purchase Order: ' || v_order.payment_reference,
        jsonb_build_object(
            'order_id', v_order.id,
            'package_id', v_order.package_id,
            'verified_amount', p_verified_amount,
            'verified_currency', p_verified_currency,
            'verified_by', v_admin_id,
            'verification_notes', p_verification_notes
        ),
        'platform_purchase'
    );

    -- Update Order
    UPDATE public.coin_purchase_orders
    SET status = 'completed',
        verified_at = now(),
        verified_by = v_admin_id,
        credited_at = now(),
        credit_transaction_id = v_tx.id,
        verification_notes = p_verification_notes,
        updated_at = now()
    WHERE id = v_order.id;

    -- Log to Audit Logs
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
        'verify_coin_purchase',
        'coin_purchase_orders',
        v_order.id,
        jsonb_build_object('status', v_order.status),
        jsonb_build_object('status', 'completed', 'credit_tx_id', v_tx.id, 'coins', v_order.total_coins),
        coalesce(p_verification_notes, 'Verified purchase payment')
    );

    RETURN jsonb_build_object(
        'success', true,
        'order_id', v_order.id,
        'total_coins', v_order.total_coins,
        'transaction_id', v_tx.id
    );
END;
$$;

-- J. Event Outbox Processor
CREATE OR REPLACE FUNCTION public.process_coin_event_outbox(p_batch_size INT DEFAULT 20)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    r RECORD;
    v_processed INT := 0;
    v_failed INT := 0;
BEGIN
    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        RAISE EXCEPTION 'FORBIDDEN: Admin or service-role authorization required to process event outbox';
    END IF;

    FOR r IN 
        SELECT * FROM public.coin_event_outbox
        WHERE processed_at IS NULL AND attempts < max_attempts
        ORDER BY created_at ASC
        LIMIT p_batch_size
        FOR UPDATE SKIP LOCKED
    LOOP
        BEGIN
            UPDATE public.coin_event_outbox
            SET attempts = attempts + 1,
                last_attempt_at = now()
            WHERE id = r.id;

            -- Mark processed
            UPDATE public.coin_event_outbox
            SET processed_at = now(),
                last_error = NULL
            WHERE id = r.id;

            v_processed := v_processed + 1;
        EXCEPTION WHEN OTHERS THEN
            UPDATE public.coin_event_outbox
            SET last_error = SQLERRM
            WHERE id = r.id;

            v_failed := v_failed + 1;
        END;
    END LOOP;

    RETURN jsonb_build_object(
        'processed_count', v_processed,
        'failed_count', v_failed,
        'batch_size', p_batch_size,
        'processed_at', now()
    );
END;
$$;

-- K. admin_adjust_wallet (Hardened with search_path and audit)
CREATE OR REPLACE FUNCTION public.admin_adjust_wallet(
    p_user_id UUID,
    p_amount BIGINT,
    p_direction TEXT,
    p_reason TEXT
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_id UUID := auth.uid();
  v_tx public.coin_transactions;
  v_key TEXT := 'admin_adj_' || gen_random_uuid()::text;
  v_prev_summary JSONB;
  v_new_summary JSONB;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin authorization required to adjust wallets';
  END IF;

  IF trim(p_reason) IS NULL OR length(trim(p_reason)) < 5 THEN
    RAISE EXCEPTION 'INVALID_REASON: A clear explanation of at least 5 characters is required';
  END IF;

  IF p_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: Amount must be positive';
  END IF;

  v_prev_summary := public.get_wallet_summary(p_user_id);

  IF p_direction = 'credit' THEN
    PERFORM set_config('app.trusted_payment_service', 'true', true);
    v_tx := public.credit_coins(
      p_user_id,
      p_amount,
      'admin_adjustment',
      v_key,
      'Admin Adjustment: ' || left(p_reason, 50),
      jsonb_build_object('admin_id', v_admin_id, 'reason', p_reason),
      'system_treasury'
    );
  ELSIF p_direction = 'debit' THEN
    v_tx := public.debit_coins(
      p_user_id,
      p_amount,
      'admin_adjustment',
      v_key,
      'Admin Adjustment: ' || left(p_reason, 50),
      jsonb_build_object('admin_id', v_admin_id, 'reason', p_reason),
      'system_revenue'
    );
  ELSE
    RAISE EXCEPTION 'INVALID_DIRECTION: Must be credit or debit';
  END IF;

  v_new_summary := public.get_wallet_summary(p_user_id);

  -- Record in permanent administrative audit log
  INSERT INTO public.coin_audit_logs (
    admin_id,
    action,
    target_type,
    target_id,
    previous_data,
    new_data,
    reason
  ) VALUES (
    coalesce(v_admin_id, p_user_id),
    'wallet_adjustment_' || p_direction,
    'wallet',
    p_user_id,
    v_prev_summary,
    v_new_summary,
    p_reason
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

-- L. admin_get_coin_overview (Hardened with search_path)
CREATE OR REPLACE FUNCTION public.admin_get_coin_overview()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_total_wallets bigint := 0;
  v_total_circulating bigint := 0;
  v_total_reserved bigint := 0;
  v_total_purchased bigint := 0;
  v_total_rewarded bigint := 0;
  v_total_spent bigint := 0;
  v_total_tx_count bigint := 0;
  v_pending_orders bigint := 0;
  v_failed_orders bigint := 0;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin authorization required';
  END IF;

  SELECT count(*), coalesce(sum(balance), 0), coalesce(sum(reserved_balance), 0)
  INTO v_total_wallets, v_total_circulating, v_total_reserved
  FROM public.wallets;

  SELECT
    coalesce(sum(amount) FILTER (WHERE transaction_type = 'purchase' AND status = 'completed'), 0),
    coalesce(sum(amount) FILTER (WHERE transaction_type IN ('reward', 'onboarding_reward', 'referral_reward') AND status = 'completed'), 0),
    coalesce(sum(amount) FILTER (WHERE transaction_type IN ('subscription_payment', 'subscription_partial_payment', 'activity_spend', 'gift_sent') AND status = 'completed'), 0),
    count(*)
  INTO v_total_purchased, v_total_rewarded, v_total_spent, v_total_tx_count
  FROM public.coin_transactions;

  SELECT
    count(*) FILTER (WHERE status = 'pending'),
    count(*) FILTER (WHERE status = 'failed')
  INTO v_pending_orders, v_failed_orders
  FROM public.coin_purchase_orders;

  RETURN jsonb_build_object(
    'total_wallets', v_total_wallets,
    'total_circulating_balance', v_total_circulating,
    'total_reserved_balance', v_total_reserved,
    'total_coins_purchased', v_total_purchased,
    'total_coins_rewarded', v_total_rewarded,
    'total_coins_spent', v_total_spent,
    'total_transactions_count', v_total_tx_count,
    'pending_purchase_orders', v_pending_orders,
    'failed_purchase_orders', v_failed_orders
  );
END;
$$;

-- M. Automatic Partial-Coin Finalization Hook on Payment Approval
CREATE OR REPLACE FUNCTION public.hook_payment_submission_coin_settlement()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    -- If status transitioned to active and coin_reservation_id is present
    IF NEW.status = 'active' AND OLD.status <> 'active' AND NEW.coin_reservation_id IS NOT NULL THEN
        PERFORM public.finalize_coin_subscription(NEW.coin_reservation_id, NEW.id);
    END IF;

    -- If status transitioned to rejected and coin_reservation_id is present
    IF NEW.status = 'rejected' AND OLD.status <> 'rejected' AND NEW.coin_reservation_id IS NOT NULL THEN
        PERFORM public.release_coin_reservation(NEW.coin_reservation_id, 'Payment submission rejected by admin');
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_payment_submission_coin_settlement ON public.payment_submissions;
CREATE TRIGGER trg_payment_submission_coin_settlement
AFTER UPDATE OF status ON public.payment_submissions
FOR EACH ROW
EXECUTE FUNCTION public.hook_payment_submission_coin_settlement();

-- N. Configuration Change Auditing Triggers
CREATE OR REPLACE FUNCTION public.audit_coin_config_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_admin_id UUID := coalesce(auth.uid(), '00000000-0000-0000-0000-000000000000'::uuid);
    v_action TEXT := TG_OP || '_' || TG_TABLE_NAME;
    v_prev JSONB := case when TG_OP IN ('UPDATE', 'DELETE') then to_jsonb(OLD) else null end;
    v_new JSONB := case when TG_OP IN ('INSERT', 'UPDATE') then to_jsonb(NEW) else null end;
BEGIN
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
        case when TG_OP = 'DELETE' then OLD.id else NEW.id end,
        v_prev,
        v_new,
        'Command Center ' || TG_TABLE_NAME || ' update'
    );
    RETURN case when TG_OP = 'DELETE' then OLD else NEW end;
END;
$$;

DROP TRIGGER IF EXISTS trg_audit_coin_currency_rates ON public.coin_currency_rates;
CREATE TRIGGER trg_audit_coin_currency_rates
AFTER INSERT OR UPDATE OR DELETE ON public.coin_currency_rates
FOR EACH ROW
EXECUTE FUNCTION public.audit_coin_config_change();

DROP TRIGGER IF EXISTS trg_audit_coin_packages ON public.coin_packages;
CREATE TRIGGER trg_audit_coin_packages
AFTER INSERT OR UPDATE OR DELETE ON public.coin_packages
FOR EACH ROW
EXECUTE FUNCTION public.audit_coin_config_change();

DROP TRIGGER IF EXISTS trg_audit_coin_activity_rules ON public.coin_activity_rules;
CREATE TRIGGER trg_audit_coin_activity_rules
AFTER INSERT OR UPDATE OR DELETE ON public.coin_activity_rules
FOR EACH ROW
EXECUTE FUNCTION public.audit_coin_config_change();

-- O. Revoke unnecessary PUBLIC execution & Grant secure roles with exact parameter signatures
-- --------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.credit_coins(UUID, BIGINT, TEXT, TEXT, TEXT, JSONB, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.credit_coins(UUID, BIGINT, TEXT, TEXT, TEXT, JSONB, TEXT) TO service_role;

REVOKE ALL ON FUNCTION public.admin_adjust_wallet(UUID, BIGINT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_adjust_wallet(UUID, BIGINT, TEXT, TEXT) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.admin_get_coin_overview() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_coin_overview() TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.admin_reconcile_all_wallets() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reconcile_all_wallets() TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.verify_and_credit_purchase_order(UUID, NUMERIC, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.verify_and_credit_purchase_order(UUID, NUMERIC, TEXT, TEXT) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.process_coin_event_outbox(INT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_coin_event_outbox(INT) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.reconcile_wallet(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reconcile_wallet(UUID) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.create_coin_purchase_order(UUID, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_coin_purchase_order(UUID, TEXT) TO authenticated, service_role;
