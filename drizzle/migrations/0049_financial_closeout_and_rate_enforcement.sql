-- ====================================================================
-- PHASE 2.1 CLOSEOUT MIGRATION: FINANCIAL INTEGRITY & RATE ENFORCEMENT
-- ====================================================================

-- 1. Standardize reserve_coins expiry to 24 hours
CREATE OR REPLACE FUNCTION public.reserve_coins(
    p_user_id UUID,
    p_seller_id UUID,
    p_plan_id UUID,
    p_coin_amount BIGINT,
    p_fiat_value NUMERIC,
    p_currency TEXT DEFAULT 'NGN',
    p_remaining_cash NUMERIC DEFAULT 0,
    p_payment_mode TEXT DEFAULT 'full_coin',
    p_idempotency_key TEXT DEFAULT NULL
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

-- 2. Finalize coin subscription with submission-aware expiry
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

    -- Enforce Expiry with payment submission awareness
    IF v_res.expires_at < now() THEN
        IF p_payment_submission_id IS NOT NULL THEN
            SELECT * INTO v_submission FROM public.payment_submissions WHERE id = p_payment_submission_id;
            IF v_submission.id IS NOT NULL AND v_submission.created_at <= v_res.expires_at THEN
                -- Valid: Payment was submitted before reservation expiry
                NULL;
            ELSE
                -- Auto-release expired
                UPDATE public.subscription_coin_reservations SET status = 'released', updated_at = now() WHERE id = v_res.id;
                UPDATE public.wallets SET reserved_balance = GREATEST(0, reserved_balance - v_res.coin_amount), updated_at = now() WHERE user_id = v_res.user_id;
                RAISE EXCEPTION 'RESERVATION_EXPIRED: The reservation expired before payment submission was created';
            END IF;
        ELSE
            UPDATE public.subscription_coin_reservations SET status = 'released', updated_at = now() WHERE id = v_res.id;
            UPDATE public.wallets SET reserved_balance = GREATEST(0, reserved_balance - v_res.coin_amount), updated_at = now() WHERE user_id = v_res.user_id;
            RAISE EXCEPTION 'RESERVATION_EXPIRED: The reservation has expired and coins were returned to spendable balance';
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

-- 3. Sweeper procedure for expired reservations
CREATE OR REPLACE FUNCTION public.release_expired_coin_reservations()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    r RECORD;
    v_count INT := 0;
BEGIN
    IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
        RAISE EXCEPTION 'FORBIDDEN: Admin authorization required to release expired reservations';
    END IF;

    FOR r IN 
        SELECT id, user_id, coin_amount 
        FROM public.subscription_coin_reservations
        WHERE status = 'reserved' 
          AND expires_at < now()
          AND NOT EXISTS (
              SELECT 1 FROM public.payment_submissions ps 
              WHERE ps.coin_reservation_id = subscription_coin_reservations.id 
                AND ps.status IN ('pending', 'awaiting_approval', 'processing')
          )
        FOR UPDATE
    LOOP
        UPDATE public.subscription_coin_reservations
        SET status = 'released', updated_at = now()
        WHERE id = r.id;

        UPDATE public.wallets
        SET reserved_balance = GREATEST(0, reserved_balance - r.coin_amount), updated_at = now()
        WHERE user_id = r.user_id;

        v_count := v_count + 1;
    END LOOP;

    RETURN jsonb_build_object('success', true, 'released_count', v_count, 'swept_at', now());
END;
$$;

-- 4. Secure create_coin_purchase_order with no fallback 50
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

    -- Strictly query active currency rate with NO SILENT FALLBACK
    SELECT * INTO v_rate 
    FROM public.coin_currency_rates 
    WHERE currency_code = v_pkg.currency_code AND is_active = true;

    IF v_rate.id IS NULL OR v_rate.price_per_coin IS NULL OR v_rate.price_per_coin <= 0 THEN
        RAISE EXCEPTION 'CURRENCY_RATE_UNAVAILABLE: No active exchange rate configured for currency %', v_pkg.currency_code;
    END IF;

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
            'rate_price_per_coin', v_rate.price_per_coin,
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

-- 5. Dedicated Secure Customer Proof Submission RPC
CREATE OR REPLACE FUNCTION public.submit_coin_purchase_proof(
    p_order_id UUID,
    p_proof_media_id UUID,
    p_customer_narration TEXT DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_user_id UUID := auth.uid();
    v_order public.coin_purchase_orders;
BEGIN
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
    END IF;

    SELECT * INTO v_order 
    FROM public.coin_purchase_orders 
    WHERE id = p_order_id FOR UPDATE;

    IF v_order.id IS NULL THEN
        RAISE EXCEPTION 'ORDER_NOT_FOUND';
    END IF;

    -- Enforce order ownership
    IF v_order.user_id <> v_user_id THEN
        RAISE EXCEPTION 'ACCESS_DENIED: You cannot submit payment proof for another user''s order';
    END IF;

    -- Only pending orders can accept proof
    IF v_order.status <> 'pending' THEN
        RAISE EXCEPTION 'ORDER_NOT_PENDING: Cannot submit proof for order in % status', v_order.status;
    END IF;

    -- Validate media asset existence
    IF NOT EXISTS (SELECT 1 FROM public.media_assets WHERE id = p_proof_media_id) THEN
        RAISE EXCEPTION 'MEDIA_ASSET_NOT_FOUND: The uploaded receipt image could not be verified';
    END IF;

    UPDATE public.coin_purchase_orders
    SET proof_media_id = p_proof_media_id,
        status = 'processing',
        verification_notes = p_customer_narration,
        metadata = metadata || jsonb_build_object(
            'customer_narration', p_customer_narration,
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

-- 6. Lock down RLS on coin_purchase_orders
ALTER TABLE public.coin_purchase_orders ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own purchase orders" ON public.coin_purchase_orders;
CREATE POLICY "Users can view own purchase orders" ON public.coin_purchase_orders
  FOR SELECT USING (auth.uid() = user_id OR public.is_admin());

DROP POLICY IF EXISTS "Admins can manage purchase orders" ON public.coin_purchase_orders;
CREATE POLICY "Admins can manage purchase orders" ON public.coin_purchase_orders
  FOR ALL USING (public.is_admin());

-- Revoke direct table manipulation from authenticated and anon
REVOKE INSERT, UPDATE, DELETE ON public.coin_purchase_orders FROM anon, authenticated;

-- Grant RPC execution
GRANT EXECUTE ON FUNCTION public.reserve_coins(uuid, uuid, uuid, bigint, numeric, text, numeric, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.finalize_coin_subscription(uuid, uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.release_expired_coin_reservations() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.create_coin_purchase_order(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.submit_coin_purchase_proof(uuid, uuid, text) TO authenticated;
