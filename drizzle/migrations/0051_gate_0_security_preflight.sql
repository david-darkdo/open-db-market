-- Migration 0051: Phase 3 Gate 0 Opening Security Preflight
-- Description:
-- B1. Protect get_or_create_wallet:
--     Enforces that ordinary authenticated callers can only initialize/access their own wallet (auth.uid() = p_user_id).
--     Permits verified administrators and service_role.
--     Rejects anonymous access and prevents unauthorized wallet data probing.
-- B2. Protect reservation idempotency in reserve_coins:
--     Guards against cross-user idempotency key theft/hijacking (auth.uid() / user_id check).
--     Guards against parameter mismatch (seller, plan, coin amount, payment mode).
--     Safely preserves genuine retries for the original user and transaction parameters.

-- 1. Protect get_or_create_wallet
CREATE OR REPLACE FUNCTION public.get_or_create_wallet(p_user_id uuid)
RETURNS public.wallets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_wallet public.wallets;
BEGIN
    -- Strict authorization: reject anonymous callers
    IF current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
        RAISE EXCEPTION 'ACCESS_DENIED: Anonymous callers cannot access or initialize wallets';
    END IF;

    -- Unless caller is service_role or admin, strictly enforce caller ownership
    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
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

REVOKE ALL ON FUNCTION public.get_or_create_wallet(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_or_create_wallet(uuid) TO authenticated, service_role;

-- 2. Protect reservation idempotency in reserve_coins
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
       OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role') THEN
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

    -- B2: Strict Idempotency Protection:
    -- Verify existing reservation ownership and exact parameter matching before returning.
    IF p_idempotency_key IS NOT NULL THEN
        SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE idempotency_key = p_idempotency_key;
        IF v_res.id IS NOT NULL THEN
            -- Reject cross-user retrieval
            IF v_res.user_id <> p_user_id THEN
                RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: Idempotency key belongs to another user';
            END IF;

            -- Reject mismatched reuse
            IF v_res.seller_id IS DISTINCT FROM p_seller_id THEN
                RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Existing reservation has different seller showroom';
            END IF;

            IF v_res.plan_id <> p_plan_id THEN
                RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Existing reservation has different subscription plan';
            END IF;

            IF v_res.coin_amount <> p_coin_amount THEN
                RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Existing reservation has different coin amount';
            END IF;

            IF v_res.payment_mode <> p_payment_mode THEN
                RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Existing reservation has different payment mode';
            END IF;

            -- Genuine identical retry: return safely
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

REVOKE ALL ON FUNCTION public.reserve_coins(uuid, uuid, uuid, bigint, numeric, text, numeric, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reserve_coins(uuid, uuid, uuid, bigint, numeric, text, numeric, text, text) TO authenticated, service_role;

-- 3. Register Migration Tracking
INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261114123500', 'gate_0_security_preflight')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
