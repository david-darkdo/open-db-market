-- Migration 0050: Financial RPC Permissions Lockdown, Expiry Behavior Fix & Overload Resolution
-- Description:
-- 1. Drops obsolete integer overload of reserve_coins (which set 30 min expiry).
-- 2. Hardens reserve_coins (bigint) with showroom ownership enforcement and search_path = public, pg_temp.
-- 3. Fixes finalize_coin_subscription transaction behavior: cleanly releases expired reservations and restores coins without rolling back via unhandled exception.
-- 4. Revokes EXECUTE from PUBLIC and anon across all sensitive financial RPCs.
-- 5. Restricts debit_coins, credit_coins, release_expired_coin_reservations, and outbox processor to service_role.
-- 6. Enforces search_path = public, pg_temp across get_or_create_wallet and all security definer RPCs.
-- 7. Reconciles migration tracking table schema_migrations.

-- 1. Drop Obsolete Overload of reserve_coins (integer coin amount)
DROP FUNCTION IF EXISTS public.reserve_coins(uuid, uuid, uuid, integer, numeric, text, numeric, text, text);

-- 2. Authoritative reserve_coins (bigint) with showroom ownership enforcement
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
    v_spendable BIGINT;
    v_res public.subscription_coin_reservations;
BEGIN
    -- Strict Authorization: owner, admin, or service_role
    IF current_user = 'anon' 
       OR coalesce(auth.role(), 'anon') = 'anon' 
       OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user <> 'postgres') THEN
        RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot reserve coins';
    END IF;

    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
            RAISE EXCEPTION 'ACCESS_DENIED: You cannot reserve coins from another user''s wallet';
        END IF;
        -- Showroom ownership verification: user must own the seller showroom
        IF p_seller_id IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM public.sellers WHERE id = p_seller_id AND owner_id = p_user_id
        ) THEN
            RAISE EXCEPTION 'ACCESS_DENIED: You do not own the specified seller showroom';
        END IF;
    END IF;

    IF p_coin_amount <= 0 THEN
        RAISE EXCEPTION 'INVALID_COIN_AMOUNT: Reservation amount must be greater than zero';
    END IF;

    -- Check idempotency
    IF p_idempotency_key IS NOT NULL THEN
        SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE idempotency_key = p_idempotency_key;
        IF v_res.id IS NOT NULL THEN
            RETURN v_res;
        END IF;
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
        now() + interval '24 hours'
    ) RETURNING * INTO v_res;

    RETURN v_res;
END;
$$;

-- 3. Fix finalize_coin_subscription transaction behavior:
-- Expired reservations without valid submissions are released and committed (not rolled back by unhandled exception).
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
    v_tx public.coin_transactions;
    v_plan public.plans;
    v_submission public.payment_submissions;
    v_release_res jsonb;
BEGIN
    SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE id = p_reservation_id FOR UPDATE;
    IF v_res.id IS NULL THEN
        RAISE EXCEPTION 'RESERVATION_NOT_FOUND';
    END IF;

    -- Idempotent check: already finalized
    IF v_res.status = 'finalized' THEN
        RETURN jsonb_build_object('success', true, 'status', 'finalized', 'message', 'Reservation already finalized');
    END IF;

    -- Idempotent check: already released
    IF v_res.status = 'released' THEN
        RETURN jsonb_build_object('success', false, 'status', 'released', 'message', 'Reservation already released and coins restored');
    END IF;

    IF v_res.status <> 'reserved' THEN
        RAISE EXCEPTION 'RESERVATION_ALREADY_PROCESSED: Status is %', v_res.status;
    END IF;

    -- Safe Expiry Handling:
    IF v_res.expires_at < now() THEN
        IF p_payment_submission_id IS NOT NULL THEN
            SELECT * INTO v_submission FROM public.payment_submissions WHERE id = p_payment_submission_id;
            IF v_submission.id IS NOT NULL AND v_submission.created_at <= v_res.expires_at THEN
                -- Valid grace: Payment was submitted before reservation expiry
                NULL;
            ELSE
                -- Expired without valid submission: auto-release safely without raising an unhandled exception
                v_release_res := public.release_coin_reservation(v_res.id, 'Reservation expired before payment submission was created');
                RETURN jsonb_build_object(
                    'success', false,
                    'status', 'released',
                    'error', 'RESERVATION_EXPIRED',
                    'message', 'The reservation expired before payment submission was created and coins were restored to spendable balance'
                );
            END IF;
        ELSE
            -- Direct finalization attempt on expired reservation: auto-release safely without unhandled exception
            v_release_res := public.release_coin_reservation(v_res.id, 'Reservation expired without payment submission');
            RETURN jsonb_build_object(
                'success', false,
                'status', 'released',
                'error', 'RESERVATION_EXPIRED',
                'message', 'The reservation expired and coins were restored to spendable balance'
            );
        END IF;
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
            RAISE EXCEPTION 'PAYMENT_SUBMISSION_NOT_APPROVED: Fiat payment submission must be approved before coin reservation is finalized';
        END IF;

        IF v_submission.amount < v_res.remaining_cash_amount THEN
            RAISE EXCEPTION 'PAYMENT_SUBMISSION_UNDERPAID: Approved fiat payment amount (%) is less than required remaining cash (%)', v_submission.amount, v_res.remaining_cash_amount;
        END IF;
    END IF;

    -- Debit the reserved coins from user wallet
    UPDATE public.wallets
    SET balance = balance - v_res.coin_amount,
        reserved_balance = GREATEST(0, reserved_balance - v_res.coin_amount),
        updated_at = now()
    WHERE user_id = v_res.user_id;

    -- Record transaction
    INSERT INTO public.coin_transactions (
        user_id,
        transaction_type,
        amount,
        status,
        idempotency_key,
        reference,
        metadata
    ) VALUES (
        v_res.user_id,
        'subscription_payment',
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

    -- Ledger entries
    INSERT INTO public.coin_ledger_entries (
        transaction_id, account_type, wallet_id, user_id, entry_type, amount
    ) VALUES
    (v_tx.id, 'user_wallet', (SELECT id FROM public.wallets WHERE user_id = v_res.user_id), v_res.user_id, 'debit', v_res.coin_amount),
    (v_tx.id, 'platform_subscription', NULL, NULL, 'credit', v_res.coin_amount);

    -- Mark reservation finalized
    UPDATE public.subscription_coin_reservations
    SET status = 'finalized', updated_at = now()
    WHERE id = v_res.id;

    -- For 100% full-coin payments, activate subscription directly
    IF v_res.payment_mode = 'full_coin' THEN
        SELECT * INTO v_plan FROM public.plans WHERE id = v_res.plan_id;
        IF v_plan.id IS NOT NULL THEN
            PERFORM public.activate_seller_plan(
                v_res.seller_id,
                v_res.plan_id,
                interval '30 days',
                'Paid 100% with Zitro Coins (Reservation: ' || v_res.id::text || ')'
            );
        END IF;
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'reservation_id', v_res.id,
        'transaction_id', v_tx.id,
        'coins_debited', v_res.coin_amount,
        'status', 'finalized'
    );
END;
$$;

-- 4. Harden get_or_create_wallet with search_path = public, pg_temp
CREATE OR REPLACE FUNCTION public.get_or_create_wallet(p_user_id uuid)
RETURNS public.wallets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_wallet public.wallets;
BEGIN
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

-- 5. Revoke ALL permissions from PUBLIC and anon across all financial RPCs
REVOKE ALL ON FUNCTION public.reserve_coins(uuid, uuid, uuid, bigint, numeric, text, numeric, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.finalize_coin_subscription(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.release_coin_reservation(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.submit_coin_purchase_proof(uuid, uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.create_coin_purchase_order(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.verify_and_credit_purchase_order(uuid, numeric, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_wallet_summary(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_or_create_wallet(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reconcile_wallet(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_adjust_wallet(uuid, bigint, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_reconcile_all_wallets() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_get_coin_overview() FROM PUBLIC, anon;

-- Revoke ordinary authenticated access on server-only and worker RPCs
REVOKE ALL ON FUNCTION public.credit_coins(uuid, bigint, text, text, text, jsonb, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.debit_coins(uuid, bigint, text, text, text, jsonb, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.release_expired_coin_reservations() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.process_coin_event_outbox(integer) FROM PUBLIC, anon, authenticated;

-- 6. Grant least-privilege access to authenticated and service_role
-- User-facing RPCs (authenticated + service_role, ownership guarded internally)
GRANT EXECUTE ON FUNCTION public.reserve_coins(uuid, uuid, uuid, bigint, numeric, text, numeric, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.finalize_coin_subscription(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.release_coin_reservation(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.submit_coin_purchase_proof(uuid, uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_coin_purchase_order(uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_wallet_summary(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.get_or_create_wallet(uuid) TO authenticated, service_role;

-- Administrative RPCs (authenticated + service_role, admin check is_admin() guarded internally)
GRANT EXECUTE ON FUNCTION public.verify_and_credit_purchase_order(uuid, numeric, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_adjust_wallet(uuid, bigint, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_reconcile_all_wallets() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_get_coin_overview() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.reconcile_wallet(uuid) TO authenticated, service_role;

-- Server-only RPCs (service_role only)
GRANT EXECUTE ON FUNCTION public.credit_coins(uuid, bigint, text, text, text, jsonb, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.debit_coins(uuid, bigint, text, text, text, jsonb, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.release_expired_coin_reservations() TO service_role;
GRANT EXECUTE ON FUNCTION public.process_coin_event_outbox(integer) TO service_role;

-- 7. Reconcile supabase_migrations.schema_migrations tracking
INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES 
  ('20261112040000', 'catalogue_completion_and_video_entitlement'),
  ('20261113090000', 'taxonomy_expansion_and_subcategory_entitlements'),
  ('20261113160000', 'unified_coin_economy_and_ledger'),
  ('20261113200000', 'financial_integrity_and_settlement_security'),
  ('20261114090000', 'financial_closeout_and_rate_enforcement'),
  ('20261114110000', 'financial_rpc_permissions_and_expiry_fix')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
