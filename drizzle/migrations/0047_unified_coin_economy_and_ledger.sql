-- Migration 0047: Unified Digital Coin Economy, Wallet Architecture & Transaction Ledger
-- Phase 2 implementation for Zitro Market

-- 1. User Wallets Table
CREATE TABLE IF NOT EXISTS public.wallets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  balance bigint NOT NULL DEFAULT 0,
  reserved_balance bigint NOT NULL DEFAULT 0,
  status text NOT NULL DEFAULT 'active',
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT wallets_user_id_unique UNIQUE (user_id),
  CONSTRAINT wallets_balance_check CHECK (balance >= 0),
  CONSTRAINT wallets_reserved_check CHECK (reserved_balance >= 0),
  CONSTRAINT wallets_spendable_check CHECK (balance >= reserved_balance),
  CONSTRAINT wallets_status_check CHECK (status IN ('active', 'frozen', 'closed'))
);

CREATE INDEX IF NOT EXISTS idx_wallets_user_id ON public.wallets(user_id);
CREATE INDEX IF NOT EXISTS idx_wallets_status ON public.wallets(status);

-- 2. Master Coin Transactions Table
CREATE TABLE IF NOT EXISTS public.coin_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  transaction_type text NOT NULL,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  beneficiary_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  amount bigint NOT NULL,
  status text NOT NULL DEFAULT 'completed',
  idempotency_key text NOT NULL,
  reference text,
  reversal_of_transaction_id uuid REFERENCES public.coin_transactions(id) ON DELETE SET NULL,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_transactions_amount_positive CHECK (amount > 0),
  CONSTRAINT coin_transactions_idempotency_unique UNIQUE (idempotency_key),
  CONSTRAINT coin_transactions_status_check CHECK (status IN ('pending', 'completed', 'failed', 'cancelled', 'reversed')),
  CONSTRAINT coin_transactions_type_check CHECK (transaction_type IN (
    'coin_purchase',
    'subscription_payment',
    'subscription_partial_payment',
    'subscription_reward',
    'promotion_spend',
    'onboarding_reward',
    'referral_reward',
    'gift_received',
    'gift_sent',
    'admin_adjustment',
    'refund',
    'reversal'
  ))
);

CREATE INDEX IF NOT EXISTS idx_coin_tx_user_id ON public.coin_transactions(user_id);
CREATE INDEX IF NOT EXISTS idx_coin_tx_beneficiary ON public.coin_transactions(beneficiary_user_id);
CREATE INDEX IF NOT EXISTS idx_coin_tx_type ON public.coin_transactions(transaction_type);
CREATE INDEX IF NOT EXISTS idx_coin_tx_created_at ON public.coin_transactions(created_at DESC);
CREATE INDEX IF NOT EXISTS idx_coin_tx_idempotency ON public.coin_transactions(idempotency_key);

-- 3. Immutable Double-Entry Ledger Entries Table
CREATE TABLE IF NOT EXISTS public.coin_ledger_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  transaction_id uuid NOT NULL REFERENCES public.coin_transactions(id) ON DELETE RESTRICT,
  account_type text NOT NULL,
  wallet_id uuid REFERENCES public.wallets(id) ON DELETE SET NULL,
  user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  entry_type text NOT NULL,
  amount bigint NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_ledger_amount_positive CHECK (amount > 0),
  CONSTRAINT coin_ledger_entry_type CHECK (entry_type IN ('debit', 'credit')),
  CONSTRAINT coin_ledger_account_type CHECK (account_type IN (
    'user_wallet',
    'system_treasury',
    'system_revenue',
    'system_promotions',
    'escrow_reserve'
  ))
);

CREATE INDEX IF NOT EXISTS idx_ledger_tx_id ON public.coin_ledger_entries(transaction_id);
CREATE INDEX IF NOT EXISTS idx_ledger_wallet_id ON public.coin_ledger_entries(wallet_id);
CREATE INDEX IF NOT EXISTS idx_ledger_user_id ON public.coin_ledger_entries(user_id);
CREATE INDEX IF NOT EXISTS idx_ledger_created_at ON public.coin_ledger_entries(created_at DESC);

-- 4. Currency and Country Coin Pricing Rates Table
CREATE TABLE IF NOT EXISTS public.coin_currency_rates (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  country_code text NOT NULL,
  currency_code text NOT NULL,
  currency_symbol text NOT NULL DEFAULT '₦',
  price_per_coin numeric(14, 4) NOT NULL,
  min_coins_purchase int NOT NULL DEFAULT 10,
  max_coins_purchase int NOT NULL DEFAULT 100000,
  is_active boolean NOT NULL DEFAULT true,
  effective_from timestamptz NOT NULL DEFAULT now(),
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_rates_country_currency_unique UNIQUE (country_code, currency_code),
  CONSTRAINT coin_rates_price_positive CHECK (price_per_coin > 0),
  CONSTRAINT coin_rates_min_positive CHECK (min_coins_purchase > 0),
  CONSTRAINT coin_rates_max_check CHECK (max_coins_purchase >= min_coins_purchase)
);

CREATE INDEX IF NOT EXISTS idx_coin_rates_active ON public.coin_currency_rates(is_active, country_code);

-- 5. Standard Coin Purchase Packages Table
CREATE TABLE IF NOT EXISTS public.coin_packages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL,
  coin_amount int NOT NULL,
  bonus_coins int NOT NULL DEFAULT 0,
  currency_code text NOT NULL DEFAULT 'NGN',
  price_amount numeric(12, 2) NOT NULL,
  badge_text text,
  is_popular boolean NOT NULL DEFAULT false,
  is_active boolean NOT NULL DEFAULT true,
  sort_order int NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_packages_coins_positive CHECK (coin_amount > 0),
  CONSTRAINT coin_packages_bonus_nonneg CHECK (bonus_coins >= 0),
  CONSTRAINT coin_packages_price_positive CHECK (price_amount > 0)
);

CREATE INDEX IF NOT EXISTS idx_coin_packages_active ON public.coin_packages(is_active, sort_order);

-- 6. Configurable Activity Costs and Rewards Rules Table
CREATE TABLE IF NOT EXISTS public.coin_activity_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  activity_key text NOT NULL UNIQUE,
  name text NOT NULL,
  description text,
  rule_kind text NOT NULL,
  coin_amount int NOT NULL DEFAULT 0,
  is_active boolean NOT NULL DEFAULT true,
  country_code text NOT NULL DEFAULT 'ALL',
  effective_from timestamptz NOT NULL DEFAULT now(),
  effective_to timestamptz,
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_rules_kind_check CHECK (rule_kind IN ('cost', 'reward')),
  CONSTRAINT coin_rules_amount_nonneg CHECK (coin_amount >= 0)
);

CREATE INDEX IF NOT EXISTS idx_coin_rules_active ON public.coin_activity_rules(is_active, activity_key);

-- 7. Coin Purchase Orders and Payment Reconciliation Table
CREATE TABLE IF NOT EXISTS public.coin_purchase_orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  package_id uuid REFERENCES public.coin_packages(id) ON DELETE SET NULL,
  coins_purchased int NOT NULL,
  bonus_coins int NOT NULL DEFAULT 0,
  total_coins int NOT NULL,
  currency_code text NOT NULL DEFAULT 'NGN',
  price_amount numeric(12, 2) NOT NULL,
  applied_rate_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  payment_channel text NOT NULL DEFAULT 'paystack',
  payment_reference text NOT NULL UNIQUE,
  provider_reference text,
  status text NOT NULL DEFAULT 'pending',
  verification_payload jsonb,
  credited_at timestamptz,
  transaction_id uuid REFERENCES public.coin_transactions(id) ON DELETE SET NULL,
  idempotency_key text NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_purchase_status_check CHECK (status IN ('pending', 'completed', 'failed', 'cancelled')),
  CONSTRAINT coin_purchase_total_coins CHECK (total_coins = coins_purchased + bonus_coins)
);

CREATE INDEX IF NOT EXISTS idx_coin_purchase_user ON public.coin_purchase_orders(user_id);
CREATE INDEX IF NOT EXISTS idx_coin_purchase_ref ON public.coin_purchase_orders(payment_reference);
CREATE INDEX IF NOT EXISTS idx_coin_purchase_status ON public.coin_purchase_orders(status);

-- 8. Subscription Coin Reservations (for Full and Partial Coin Checkout)
CREATE TABLE IF NOT EXISTS public.subscription_coin_reservations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  seller_id uuid NOT NULL REFERENCES public.sellers(id) ON DELETE RESTRICT,
  plan_id uuid NOT NULL REFERENCES public.plans(id) ON DELETE RESTRICT,
  coin_amount int NOT NULL,
  coin_value_amount numeric(12, 2) NOT NULL,
  currency_code text NOT NULL DEFAULT 'NGN',
  remaining_cash_amount numeric(12, 2) NOT NULL DEFAULT 0,
  payment_mode text NOT NULL,
  status text NOT NULL DEFAULT 'reserved',
  payment_submission_id uuid REFERENCES public.payment_submissions(id) ON DELETE SET NULL,
  transaction_id uuid REFERENCES public.coin_transactions(id) ON DELETE SET NULL,
  expires_at timestamptz NOT NULL DEFAULT (now() + interval '2 hours'),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT sub_coin_res_amount_positive CHECK (coin_amount > 0),
  CONSTRAINT sub_coin_res_value_nonneg CHECK (coin_value_amount >= 0),
  CONSTRAINT sub_coin_res_cash_nonneg CHECK (remaining_cash_amount >= 0),
  CONSTRAINT sub_coin_res_mode_check CHECK (payment_mode IN ('full_coin', 'partial_coin')),
  CONSTRAINT sub_coin_res_status_check CHECK (status IN ('reserved', 'finalized', 'released'))
);

CREATE INDEX IF NOT EXISTS idx_sub_coin_res_user ON public.subscription_coin_reservations(user_id);
CREATE INDEX IF NOT EXISTS idx_sub_coin_res_seller ON public.subscription_coin_reservations(seller_id);
CREATE INDEX IF NOT EXISTS idx_sub_coin_res_status ON public.subscription_coin_reservations(status);

-- 9. Administrative Audit Log Table
CREATE TABLE IF NOT EXISTS public.coin_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  admin_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  action text NOT NULL,
  target_type text NOT NULL,
  target_id text NOT NULL,
  previous_data jsonb,
  new_data jsonb,
  reason text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_coin_audit_admin ON public.coin_audit_logs(admin_id);
CREATE INDEX IF NOT EXISTS idx_coin_audit_created ON public.coin_audit_logs(created_at DESC);

-- 10. Coin Event Outbox Table (for Reliable Notification/Event Processing)
CREATE TABLE IF NOT EXISTS public.coin_event_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_type text NOT NULL,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  transaction_id uuid REFERENCES public.coin_transactions(id) ON DELETE SET NULL,
  payload jsonb NOT NULL DEFAULT '{}'::jsonb,
  processed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_coin_outbox_unprocessed ON public.coin_event_outbox(created_at) WHERE processed_at IS NULL;

-- 11. Row-Level Security (RLS) Enablement & Policies
ALTER TABLE public.wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_ledger_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_currency_rates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_packages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_activity_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_purchase_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.subscription_coin_reservations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coin_event_outbox ENABLE ROW LEVEL SECURITY;

-- Wallets RLS
CREATE POLICY "Users can view own wallet" ON public.wallets
  FOR SELECT USING (auth.uid() = user_id OR public.is_admin());

-- Coin Transactions RLS
CREATE POLICY "Users can view own transactions" ON public.coin_transactions
  FOR SELECT USING (auth.uid() = user_id OR auth.uid() = beneficiary_user_id OR public.is_admin());

-- Ledger Entries RLS (Admin and user ledger access)
CREATE POLICY "Users can view own ledger entries" ON public.coin_ledger_entries
  FOR SELECT USING (auth.uid() = user_id OR public.is_admin());

-- Pricing & Packages RLS (Publicly viewable by anyone, manageable by admin)
CREATE POLICY "Anyone can view active currency rates" ON public.coin_currency_rates
  FOR SELECT USING (is_active = true OR public.is_admin());

CREATE POLICY "Admins can manage currency rates" ON public.coin_currency_rates
  FOR ALL USING (public.is_admin());

CREATE POLICY "Anyone can view active coin packages" ON public.coin_packages
  FOR SELECT USING (is_active = true OR public.is_admin());

CREATE POLICY "Admins can manage coin packages" ON public.coin_packages
  FOR ALL USING (public.is_admin());

CREATE POLICY "Anyone can view active activity rules" ON public.coin_activity_rules
  FOR SELECT USING (is_active = true OR public.is_admin());

CREATE POLICY "Admins can manage activity rules" ON public.coin_activity_rules
  FOR ALL USING (public.is_admin());

-- Purchase Orders RLS
CREATE POLICY "Users can view own purchase orders" ON public.coin_purchase_orders
  FOR SELECT USING (auth.uid() = user_id OR public.is_admin());

-- Subscription Reservations RLS
CREATE POLICY "Users can view own subscription reservations" ON public.subscription_coin_reservations
  FOR SELECT USING (auth.uid() = user_id OR public.is_admin());

-- Audit Logs RLS (Admins only)
CREATE POLICY "Admins can view audit logs" ON public.coin_audit_logs
  FOR SELECT USING (public.is_admin());

CREATE POLICY "Admins can insert audit logs" ON public.coin_audit_logs
  FOR INSERT WITH CHECK (public.is_admin());

-- Event Outbox RLS (Admins/server only)
CREATE POLICY "Admins can view event outbox" ON public.coin_event_outbox
  FOR SELECT USING (public.is_admin());

-- 12. Helper Functions & Procedures

-- A. Auto-provision wallet on profile creation
CREATE OR REPLACE FUNCTION public.handle_profile_wallet_creation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  INSERT INTO public.wallets (user_id)
  VALUES (NEW.id)
  ON CONFLICT (user_id) DO NOTHING;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_profile_create_wallet ON public.profiles;
CREATE TRIGGER trg_profile_create_wallet
AFTER INSERT ON public.profiles
FOR EACH ROW
EXECUTE FUNCTION public.handle_profile_wallet_creation();

-- B. Get or Create Wallet
CREATE OR REPLACE FUNCTION public.get_or_create_wallet(p_user_id uuid)
RETURNS public.wallets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_wallet public.wallets;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() AND auth.uid() <> p_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN: cannot access another user wallet';
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id;
  IF v_wallet.id IS NULL THEN
    INSERT INTO public.wallets (user_id)
    VALUES (p_user_id)
    ON CONFLICT (user_id) DO UPDATE SET updated_at = now()
    RETURNING * INTO v_wallet;
  END IF;

  RETURN v_wallet;
END;
$function$;

-- C. Get Wallet Summary (Reporting aggregations without splitting balances)
CREATE OR REPLACE FUNCTION public.get_wallet_summary(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_wallet public.wallets;
  v_purchased bigint := 0;
  v_earned bigint := 0;
  v_received bigint := 0;
  v_spent bigint := 0;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() AND auth.uid() <> p_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN: cannot access another user wallet';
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
      'status', 'active'
    );
  END IF;

  -- Summarize purchased coins
  SELECT coalesce(sum(amount), 0) INTO v_purchased
  FROM public.coin_transactions
  WHERE user_id = p_user_id AND transaction_type = 'coin_purchase' AND status = 'completed';

  -- Summarize earned rewards
  SELECT coalesce(sum(amount), 0) INTO v_earned
  FROM public.coin_transactions
  WHERE user_id = p_user_id AND transaction_type IN ('subscription_reward', 'onboarding_reward', 'referral_reward') AND status = 'completed';

  -- Summarize received gifts
  SELECT coalesce(sum(amount), 0) INTO v_received
  FROM public.coin_transactions
  WHERE beneficiary_user_id = p_user_id AND transaction_type = 'gift_received' AND status = 'completed';

  -- Summarize spent coins
  SELECT coalesce(sum(amount), 0) INTO v_spent
  FROM public.coin_transactions
  WHERE user_id = p_user_id AND transaction_type IN ('subscription_payment', 'subscription_partial_payment', 'promotion_spend', 'gift_sent') AND status = 'completed';

  RETURN jsonb_build_object(
    'wallet_id', v_wallet.id,
    'user_id', v_wallet.user_id,
    'balance', v_wallet.balance,
    'reserved_balance', v_wallet.reserved_balance,
    'spendable_balance', (v_wallet.balance - v_wallet.reserved_balance),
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

-- D. Atomic & Idempotent Credit Operation
CREATE OR REPLACE FUNCTION public.credit_coins(
  p_user_id uuid,
  p_amount bigint,
  p_type text,
  p_idempotency_key text,
  p_reference text DEFAULT NULL,
  p_metadata jsonb DEFAULT '{}'::jsonb,
  p_source_account text DEFAULT 'system_treasury'
)
RETURNS public.coin_transactions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_wallet public.wallets;
  v_tx public.coin_transactions;
BEGIN
  IF p_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: credit amount must be positive';
  END IF;

  -- Idempotency check: return existing completed transaction if key matches
  SELECT * INTO v_tx FROM public.coin_transactions WHERE idempotency_key = p_idempotency_key;
  IF v_tx.id IS NOT NULL THEN
    RETURN v_tx;
  END IF;

  -- Ensure wallet exists & lock row
  PERFORM public.get_or_create_wallet(p_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;

  IF v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE: wallet is %', v_wallet.status;
  END IF;

  -- 1. Create Transaction Record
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

  -- 2. Create Balanced Double-Entry Ledger Entries
  -- Debit source account
  INSERT INTO public.coin_ledger_entries (
    transaction_id,
    account_type,
    user_id,
    entry_type,
    amount
  ) VALUES (
    v_tx.id,
    p_source_account,
    NULL,
    'debit',
    p_amount
  );

  -- Credit user wallet
  INSERT INTO public.coin_ledger_entries (
    transaction_id,
    account_type,
    wallet_id,
    user_id,
    entry_type,
    amount
  ) VALUES (
    v_tx.id,
    'user_wallet',
    v_wallet.id,
    p_user_id,
    'credit',
    p_amount
  );

  -- 3. Update Wallet Balance
  UPDATE public.wallets
  SET balance = balance + p_amount, updated_at = now()
  WHERE id = v_wallet.id;

  -- 4. Emit Outbox Event
  INSERT INTO public.coin_event_outbox (
    event_type,
    user_id,
    transaction_id,
    payload
  ) VALUES (
    'coins_credited',
    p_user_id,
    v_tx.id,
    jsonb_build_object('amount', p_amount, 'type', p_type, 'reference', p_reference)
  );

  RETURN v_tx;
END;
$function$;

-- E. Atomic & Idempotent Debit Operation
CREATE OR REPLACE FUNCTION public.debit_coins(
  p_user_id uuid,
  p_amount bigint,
  p_type text,
  p_idempotency_key text,
  p_reference text DEFAULT NULL,
  p_metadata jsonb DEFAULT '{}'::jsonb,
  p_dest_account text DEFAULT 'system_revenue'
)
RETURNS public.coin_transactions
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_wallet public.wallets;
  v_tx public.coin_transactions;
  v_spendable bigint;
BEGIN
  IF p_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: debit amount must be positive';
  END IF;

  -- Security check: user must own wallet or be admin
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() AND auth.uid() <> p_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN: cannot debit another user wallet';
  END IF;

  -- Idempotency check: return existing completed transaction if key matches
  SELECT * INTO v_tx FROM public.coin_transactions WHERE idempotency_key = p_idempotency_key;
  IF v_tx.id IS NOT NULL THEN
    RETURN v_tx;
  END IF;

  -- Ensure wallet exists & lock row
  PERFORM public.get_or_create_wallet(p_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;

  IF v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE: wallet is %', v_wallet.status;
  END IF;

  v_spendable := v_wallet.balance - v_wallet.reserved_balance;
  IF v_spendable < p_amount THEN
    RAISE EXCEPTION 'INSUFFICIENT_COINS: available spendable balance is %, requested %', v_spendable, p_amount;
  END IF;

  -- 1. Create Transaction Record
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

  -- 2. Create Balanced Double-Entry Ledger Entries
  -- Debit user wallet
  INSERT INTO public.coin_ledger_entries (
    transaction_id,
    account_type,
    wallet_id,
    user_id,
    entry_type,
    amount
  ) VALUES (
    v_tx.id,
    'user_wallet',
    v_wallet.id,
    p_user_id,
    'debit',
    p_amount
  );

  -- Credit system revenue
  INSERT INTO public.coin_ledger_entries (
    transaction_id,
    account_type,
    user_id,
    entry_type,
    amount
  ) VALUES (
    v_tx.id,
    p_dest_account,
    NULL,
    'credit',
    p_amount
  );

  -- 3. Update Wallet Balance
  UPDATE public.wallets
  SET balance = balance - p_amount, updated_at = now()
  WHERE id = v_wallet.id;

  -- 4. Emit Outbox Event
  INSERT INTO public.coin_event_outbox (
    event_type,
    user_id,
    transaction_id,
    payload
  ) VALUES (
    'coins_spent',
    p_user_id,
    v_tx.id,
    jsonb_build_object('amount', p_amount, 'type', p_type, 'reference', p_reference)
  );

  RETURN v_tx;
END;
$function$;

-- F. Reserve Coins for Checkout
CREATE OR REPLACE FUNCTION public.reserve_coins(
  p_user_id uuid,
  p_seller_id uuid,
  p_plan_id uuid,
  p_coin_amount int,
  p_fiat_value numeric,
  p_currency text,
  p_remaining_cash numeric,
  p_payment_mode text,
  p_idempotency_key text
)
RETURNS public.subscription_coin_reservations
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_wallet public.wallets;
  v_res public.subscription_coin_reservations;
  v_spendable bigint;
BEGIN
  IF p_coin_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: reserved coin amount must be positive';
  END IF;

  IF auth.uid() IS NOT NULL AND NOT public.is_admin() AND auth.uid() <> p_user_id THEN
    RAISE EXCEPTION 'FORBIDDEN: cannot reserve coins for another user';
  END IF;

  PERFORM public.get_or_create_wallet(p_user_id);
  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;

  IF v_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'WALLET_INACTIVE: wallet is %', v_wallet.status;
  END IF;

  v_spendable := v_wallet.balance - v_wallet.reserved_balance;
  IF v_spendable < p_coin_amount THEN
    RAISE EXCEPTION 'INSUFFICIENT_COINS: spendable balance is %, requested %', v_spendable, p_coin_amount;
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
    status
  ) VALUES (
    p_user_id,
    p_seller_id,
    p_plan_id,
    p_coin_amount,
    p_fiat_value,
    p_currency,
    p_remaining_cash,
    p_payment_mode,
    'reserved'
  ) RETURNING * INTO v_res;

  INSERT INTO public.coin_event_outbox (
    event_type,
    user_id,
    payload
  ) VALUES (
    'coins_reserved',
    p_user_id,
    jsonb_build_object('reservation_id', v_res.id, 'coin_amount', p_coin_amount, 'plan_id', p_plan_id)
  );

  RETURN v_res;
END;
$function$;

-- G. Release Coin Reservation (on payment failure or cancellation)
CREATE OR REPLACE FUNCTION public.release_coin_reservation(
  p_reservation_id uuid,
  p_reason text DEFAULT 'payment_cancelled'
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_res public.subscription_coin_reservations;
  v_wallet public.wallets;
BEGIN
  SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE id = p_reservation_id FOR UPDATE;
  IF v_res.id IS NULL THEN
    RAISE EXCEPTION 'RESERVATION_NOT_FOUND';
  END IF;

  IF v_res.status <> 'reserved' THEN
    RETURN false; -- Already finalized or released
  END IF;

  IF auth.uid() IS NOT NULL AND NOT public.is_admin() AND auth.uid() <> v_res.user_id THEN
    RAISE EXCEPTION 'FORBIDDEN';
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_res.user_id FOR UPDATE;
  IF v_wallet.id IS NOT NULL THEN
    UPDATE public.wallets
    SET reserved_balance = greatest(0, reserved_balance - v_res.coin_amount), updated_at = now()
    WHERE id = v_wallet.id;
  END IF;

  UPDATE public.subscription_coin_reservations
  SET status = 'released', updated_at = now()
  WHERE id = v_res.id;

  INSERT INTO public.coin_event_outbox (
    event_type,
    user_id,
    payload
  ) VALUES (
    'coins_released',
    v_res.user_id,
    jsonb_build_object('reservation_id', v_res.id, 'coin_amount', v_res.coin_amount, 'reason', p_reason)
  );

  RETURN true;
END;
$function$;

-- H. Finalize Subscription Coin Payment & Activate Plan
CREATE OR REPLACE FUNCTION public.finalize_coin_subscription(
  p_reservation_id uuid,
  p_payment_submission_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_res public.subscription_coin_reservations;
  v_wallet public.wallets;
  v_tx public.coin_transactions;
  v_sub_id uuid;
  v_plan public.plans;
BEGIN
  SELECT * INTO v_res FROM public.subscription_coin_reservations WHERE id = p_reservation_id FOR UPDATE;
  IF v_res.id IS NULL THEN
    RAISE EXCEPTION 'RESERVATION_NOT_FOUND';
  END IF;

  IF v_res.status <> 'reserved' THEN
    RAISE EXCEPTION 'RESERVATION_ALREADY_PROCESSED: status is %', v_res.status;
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
      'plan_id', v_res.plan_id,
      'seller_id', v_res.seller_id,
      'payment_mode', v_res.payment_mode,
      'coin_value', v_res.coin_value_amount,
      'remaining_cash', v_res.remaining_cash_amount
    )
  ) RETURNING * INTO v_tx;

  -- 2. Create Balanced Double-Entry Ledger Entries
  INSERT INTO public.coin_ledger_entries (
    transaction_id,
    account_type,
    wallet_id,
    user_id,
    entry_type,
    amount
  ) VALUES (
    v_tx.id,
    'user_wallet',
    v_wallet.id,
    v_res.user_id,
    'debit',
    v_res.coin_amount
  );

  INSERT INTO public.coin_ledger_entries (
    transaction_id,
    account_type,
    user_id,
    entry_type,
    amount
  ) VALUES (
    v_tx.id,
    'system_revenue',
    NULL,
    'credit',
    v_res.coin_amount
  );

  -- 3. Release Reserved Balance & Deduct from Total Balance
  UPDATE public.wallets
  SET
    balance = balance - v_res.coin_amount,
    reserved_balance = greatest(0, reserved_balance - v_res.coin_amount),
    updated_at = now()
  WHERE id = v_wallet.id;

  -- 4. Mark Reservation Finalized
  UPDATE public.subscription_coin_reservations
  SET
    status = 'finalized',
    transaction_id = v_tx.id,
    payment_submission_id = p_payment_submission_id,
    updated_at = now()
  WHERE id = v_res.id;

  -- 5. Activate Subscription for Seller
  -- Set local session config to authorize subscription_guard
  PERFORM set_config('app.subscription_activation', 'true', true);

  -- Close any existing active subscriptions
  UPDATE public.seller_subscriptions
  SET status = 'expired', ended_at = now()
  WHERE seller_id = v_res.seller_id AND status = 'active';

  -- Create new active subscription
  INSERT INTO public.seller_subscriptions (
    seller_id,
    plan_id,
    status,
    starts_at,
    expires_at,
    change_reason
  ) VALUES (
    v_res.seller_id,
    v_res.plan_id,
    'active',
    now(),
    now() + interval '30 days',
    'Paid with Zitro Coins'
  ) RETURNING id INTO v_sub_id;

  -- Update seller plan_id
  UPDATE public.sellers
  SET plan_id = v_res.plan_id, updated_at = now()
  WHERE id = v_res.seller_id;

  -- 6. Emit Outbox Event
  INSERT INTO public.coin_event_outbox (
    event_type,
    user_id,
    transaction_id,
    payload
  ) VALUES (
    'subscription_coin_payment_completed',
    v_res.user_id,
    v_tx.id,
    jsonb_build_object(
      'subscription_id', v_sub_id,
      'plan_code', v_plan.code,
      'coins_deducted', v_res.coin_amount
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'subscription_id', v_sub_id,
    'transaction_id', v_tx.id,
    'plan_id', v_res.plan_id,
    'coins_deducted', v_res.coin_amount
  );
END;
$function$;

-- I. Admin Wallet Manual Adjustment with Audit Trail
CREATE OR REPLACE FUNCTION public.admin_adjust_wallet(
  p_user_id uuid,
  p_amount bigint,
  p_direction text, -- 'credit' or 'debit'
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_admin_id uuid := auth.uid();
  v_tx public.coin_transactions;
  v_key text := 'admin_adj_' || gen_random_uuid()::text;
  v_prev_summary jsonb;
  v_new_summary jsonb;
BEGIN
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'FORBIDDEN: admin authorization required';
  END IF;

  IF trim(p_reason) IS NULL OR length(trim(p_reason)) < 5 THEN
    RAISE EXCEPTION 'INVALID_REASON: a clear explanation of at least 5 characters is required';
  END IF;

  IF p_amount <= 0 THEN
    RAISE EXCEPTION 'INVALID_AMOUNT: amount must be positive';
  END IF;

  v_prev_summary := public.get_wallet_summary(p_user_id);

  IF p_direction = 'credit' THEN
    v_tx := public.credit_coins(
      p_user_id,
      p_amount,
      'admin_adjustment',
      v_key,
      'Admin Adjustment: ' || left(p_reason, 50),
      jsonb_build_object('admin_id', v_admin_id, 'reason', p_reason)
    );
  ELSIF p_direction = 'debit' THEN
    v_tx := public.debit_coins(
      p_user_id,
      p_amount,
      'admin_adjustment',
      v_key,
      'Admin Adjustment: ' || left(p_reason, 50),
      jsonb_build_object('admin_id', v_admin_id, 'reason', p_reason)
    );
  ELSE
    RAISE EXCEPTION 'INVALID_DIRECTION: must be credit or debit';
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
    v_admin_id,
    'wallet_adjustment_' || p_direction,
    'wallet',
    p_user_id::text,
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
$function$;

-- J. Admin Overview RPC
CREATE OR REPLACE FUNCTION public.admin_get_coin_overview()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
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
  IF auth.uid() IS NOT NULL AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'FORBIDDEN: admin authorization required';
  END IF;

  SELECT count(*), coalesce(sum(balance), 0), coalesce(sum(reserved_balance), 0)
  INTO v_total_wallets, v_total_circulating, v_total_reserved
  FROM public.wallets;

  SELECT
    coalesce(sum(amount) FILTER (WHERE transaction_type = 'coin_purchase' AND status = 'completed'), 0),
    coalesce(sum(amount) FILTER (WHERE transaction_type IN ('subscription_reward', 'onboarding_reward', 'referral_reward') AND status = 'completed'), 0),
    coalesce(sum(amount) FILTER (WHERE transaction_type IN ('subscription_payment', 'subscription_partial_payment', 'promotion_spend', 'gift_sent') AND status = 'completed'), 0),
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
$function$;

-- 13. Seed Initial Commercial Rates, Packages & Activity Rules

-- A. Default Currency Pricing Rates (Nigeria, US, UK, Ghana, Kenya, South Africa)
INSERT INTO public.coin_currency_rates (country_code, currency_code, currency_symbol, price_per_coin, min_coins_purchase, max_coins_purchase, is_active)
VALUES
  ('NG', 'NGN', '₦', 50.0000, 20, 100000, true),
  ('US', 'USD', '$', 0.0500, 20, 100000, true),
  ('GB', 'GBP', '£', 0.0400, 20, 100000, true),
  ('GH', 'GHS', 'GH₵', 0.7500, 20, 100000, true),
  ('KE', 'KES', 'KSh', 6.5000, 20, 100000, true),
  ('ZA', 'ZAR', 'R', 0.9000, 20, 100000, true)
ON CONFLICT (country_code, currency_code) DO UPDATE
SET price_per_coin = EXCLUDED.price_per_coin,
    currency_symbol = EXCLUDED.currency_symbol,
    updated_at = now();

-- B. Default Coin Packages (NGN Commercial Tiering)
INSERT INTO public.coin_packages (id, title, coin_amount, bonus_coins, currency_code, price_amount, badge_text, is_popular, sort_order)
VALUES
  ('e1111111-1111-4111-8111-111111111111', 'Starter Pack', 100, 0, 'NGN', 5000.00, NULL, false, 1),
  ('e2222222-2222-4222-8222-222222222222', 'Merchant Boost', 300, 30, 'NGN', 15000.00, 'Popular', true, 2),
  ('e3333333-3333-4333-8333-333333333333', 'Growth Bundle', 700, 100, 'NGN', 35000.00, 'Best Value', false, 3),
  ('e4444444-4444-4444-8444-444444444444', 'Enterprise Tier', 2000, 400, 'NGN', 100000.00, 'Maximum Yield', false, 4)
ON CONFLICT (id) DO UPDATE
SET title = EXCLUDED.title,
    coin_amount = EXCLUDED.coin_amount,
    bonus_coins = EXCLUDED.bonus_coins,
    price_amount = EXCLUDED.price_amount,
    updated_at = now();

-- C. Configurable Activity Rules (Costs & Rewards)
INSERT INTO public.coin_activity_rules (activity_key, name, description, rule_kind, coin_amount, is_active)
VALUES
  ('product_card_promotion', 'Promote Single Product', 'Promotes a single product card to featured discovery ranking for 7 days', 'cost', 20, true),
  ('all_products_promotion', 'Promote All Storefront Products', 'Promotes all eligible active listings for the merchant storefront', 'cost', 100, true),
  ('service_card_promotion', 'Promote Service Portfolio', 'Promotes a service card to top service directory placement', 'cost', 25, true),
  ('subscription_coin_contribution', 'Subscription Coin Discount Unit', 'Number of coins required per discount unit on subscription checkout', 'cost', 10, true),
  ('onboarding_profile_complete', 'Complete Profile Onboarding Reward', 'One-time bonus rewarded upon fully completing seller profile details', 'reward', 15, true),
  ('onboarding_first_listing', 'First Product Published Reward', 'One-time bonus rewarded upon successfully publishing the first product', 'reward', 25, true),
  ('referral_subscription_reward', 'Referral Subscription Reward', 'Reward earned when a referred merchant subscribes to a paid plan', 'reward', 50, false),
  ('gift_sending', 'Send Gift to User', 'Peer-to-peer coin gift transfer allowance', 'cost', 10, false)
ON CONFLICT (activity_key) DO UPDATE
SET name = EXCLUDED.name,
    description = EXCLUDED.description,
    rule_kind = EXCLUDED.rule_kind,
    coin_amount = EXCLUDED.coin_amount,
    updated_at = now();

-- 14. Provision Wallets for All Existing Profiles
INSERT INTO public.wallets (user_id)
SELECT id FROM public.profiles
ON CONFLICT (user_id) DO NOTHING;
