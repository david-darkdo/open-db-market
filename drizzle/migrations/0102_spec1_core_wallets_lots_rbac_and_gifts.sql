-- Migration 0102: Specification 1 — Core Wallets, Coin Origin Lots, RBAC, Gifts & Outbox Worker
-- Authoritative ledger version: 20261217030200

-- ============================================================================
-- 1. Account-Scoped Wallets (One Wallet Per Account — Decision 2.5)
-- ============================================================================
ALTER TABLE public.wallets
  ADD COLUMN IF NOT EXISTS wallet_type text NOT NULL DEFAULT 'personal',
  ADD COLUMN IF NOT EXISTS seller_id uuid REFERENCES public.sellers(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS billing_country_code text REFERENCES public.countries(code),
  ADD COLUMN IF NOT EXISTS purchase_hold boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS purchase_hold_reason text,
  ADD COLUMN IF NOT EXISTS purchase_hold_at timestamptz,
  ADD COLUMN IF NOT EXISTS freeze_reason text,
  ADD COLUMN IF NOT EXISTS frozen_at timestamptz,
  ADD COLUMN IF NOT EXISTS frozen_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL;

ALTER TABLE public.wallets
  DROP CONSTRAINT IF EXISTS wallets_wallet_type_check;

ALTER TABLE public.wallets
  ADD CONSTRAINT wallets_wallet_type_check CHECK (wallet_type IN ('personal', 'business'));

DROP INDEX IF EXISTS public.uq_wallets_seller_id;
CREATE UNIQUE INDEX uq_wallets_seller_id
  ON public.wallets (seller_id)
  WHERE seller_id IS NOT NULL;

-- Backfill existing business accounts (sellers.owner_id is UNIQUE)
UPDATE public.wallets w
SET wallet_type = 'business',
    seller_id = s.id,
    billing_country_code = coalesce(w.billing_country_code, nullif(btrim(s.country_code), '')),
    updated_at = now()
FROM public.sellers s
WHERE s.owner_id = w.user_id;

-- Default Nigeria as initial active market only for existing seller/personal profiles lacking explicit country
-- Wait: leave billing_country_code NULL unless seller.country_code is present so personal accounts resolve country explicitly on billing/checkout without fabricating country!

CREATE OR REPLACE FUNCTION public.sync_wallet_account_type()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    UPDATE public.wallets
    SET wallet_type = 'personal',
        seller_id = NULL,
        updated_at = now()
    WHERE user_id = OLD.owner_id;
    RETURN OLD;
  END IF;

  INSERT INTO public.wallets (user_id, wallet_type, seller_id, billing_country_code)
  VALUES (
    NEW.owner_id,
    'business',
    NEW.id,
    nullif(btrim(NEW.country_code), '')
  )
  ON CONFLICT (user_id) DO UPDATE
  SET wallet_type = 'business',
      seller_id = EXCLUDED.seller_id,
      billing_country_code = coalesce(wallets.billing_country_code, EXCLUDED.billing_country_code),
      updated_at = now();

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_wallet_account_type ON public.sellers;
CREATE TRIGGER trg_sync_wallet_account_type
AFTER INSERT OR UPDATE OF country_code OR DELETE ON public.sellers
FOR EACH ROW
EXECUTE FUNCTION public.sync_wallet_account_type();

-- Update profile auto-wallet creation so billing country can never default to invalid strings
CREATE OR REPLACE FUNCTION public.handle_profile_wallet_creation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  INSERT INTO public.wallets (user_id, wallet_type)
  VALUES (NEW.id, 'personal')
  ON CONFLICT (user_id) DO NOTHING;
  RETURN NEW;
END;
$$;

-- ============================================================================
-- 2. Scoped Coin Staff RBAC (owner, payment_reviewer, support) & Freeze Flags
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.staff_role_grants (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('owner', 'payment_reviewer', 'support')),
  is_active boolean NOT NULL DEFAULT true,
  granted_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz,
  CONSTRAINT uq_staff_role_grant UNIQUE (user_id, role)
);

ALTER TABLE public.staff_role_grants ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Staff can read own grant or owner reads all" ON public.staff_role_grants;
CREATE POLICY "Staff can read own grant or owner reads all" ON public.staff_role_grants
  FOR SELECT TO authenticated
  USING (user_id = auth.uid() OR public.is_admin());

REVOKE INSERT, UPDATE, DELETE ON public.staff_role_grants FROM anon, authenticated;

-- Seed existing full admins as 'owner' in staff_role_grants
INSERT INTO public.staff_role_grants (user_id, role, is_active, granted_by, reason)
SELECT ur.user_id, 'owner', true, ur.user_id, 'Spec 1 initial owner role sync from user_roles'
FROM public.user_roles ur
WHERE ur.role = 'admin'
ON CONFLICT (user_id, role) DO UPDATE
SET is_active = true, revoked_at = NULL;

CREATE OR REPLACE FUNCTION public.is_owner()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT coalesce(public.is_admin(), false)
      OR EXISTS (
        SELECT 1 FROM public.staff_role_grants g
        WHERE g.user_id = auth.uid() AND g.role = 'owner' AND g.is_active = true
      );
$$;

CREATE OR REPLACE FUNCTION public.is_payment_reviewer()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT public.is_owner()
      OR EXISTS (
        SELECT 1 FROM public.staff_role_grants g
        WHERE g.user_id = auth.uid() AND g.role = 'payment_reviewer' AND g.is_active = true
      );
$$;

CREATE OR REPLACE FUNCTION public.is_support_reader()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT public.is_payment_reviewer()
      OR EXISTS (
        SELECT 1 FROM public.staff_role_grants g
        WHERE g.user_id = auth.uid() AND g.role = 'support' AND g.is_active = true
      );
$$;

CREATE OR REPLACE FUNCTION public.get_my_coin_admin_access()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_roles text[] := ARRAY[]::text[];
  v_owner boolean := false;
  v_reviewer boolean := false;
  v_support boolean := false;
BEGIN
  IF v_uid IS NULL THEN
    RETURN jsonb_build_object('authenticated', false, 'is_owner', false, 'is_payment_reviewer', false, 'is_support', false, 'roles', '[]'::jsonb);
  END IF;

  v_owner := public.is_owner();
  v_reviewer := public.is_payment_reviewer();
  v_support := public.is_support_reader();

  SELECT coalesce(array_agg(role ORDER BY role), ARRAY[]::text[]) INTO v_roles
  FROM public.staff_role_grants
  WHERE user_id = v_uid AND is_active = true;

  IF coalesce(public.is_admin(), false) AND NOT ('owner' = ANY(v_roles)) THEN
    v_roles := array_append(v_roles, 'owner');
  END IF;

  RETURN jsonb_build_object(
    'authenticated', true,
    'user_id', v_uid,
    'is_owner', v_owner,
    'is_payment_reviewer', v_reviewer,
    'is_support', v_support,
    'roles', to_jsonb(v_roles)
  );
END;
$$;

REVOKE ALL ON FUNCTION public.is_owner() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_payment_reviewer() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.is_support_reader() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.get_my_coin_admin_access() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.is_owner(), public.is_payment_reviewer(), public.is_support_reader(), public.get_my_coin_admin_access() TO authenticated, service_role;

-- Emergency freeze flags in app_settings
INSERT INTO public.app_settings (key, value)
VALUES
  ('coin_issuance_frozen', '{"enabled": false, "reason": null, "updated_at": null}'::jsonb),
  ('coin_spending_frozen', '{"enabled": false, "reason": null, "updated_at": null}'::jsonb),
  ('coin_purchases_held', '{"enabled": false, "reason": null, "updated_at": null}'::jsonb)
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION public.get_coin_emergency_flags()
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT jsonb_build_object(
    'coin_issuance_frozen', coalesce((SELECT (value->>'enabled')::boolean FROM public.app_settings WHERE key = 'coin_issuance_frozen'), false),
    'coin_spending_frozen', coalesce((SELECT (value->>'enabled')::boolean FROM public.app_settings WHERE key = 'coin_spending_frozen'), false),
    'coin_purchases_held', coalesce((SELECT (value->>'enabled')::boolean FROM public.app_settings WHERE key = 'coin_purchases_held'), false),
    'details', coalesce((
      SELECT jsonb_object_agg(key, value)
      FROM public.app_settings
      WHERE key IN ('coin_issuance_frozen', 'coin_spending_frozen', 'coin_purchases_held')
    ), '{}'::jsonb)
  );
$$;

REVOKE ALL ON FUNCTION public.get_coin_emergency_flags() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_coin_emergency_flags() TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_set_coin_emergency_flag(
  p_key text,
  p_enabled boolean,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_owner_id uuid := auth.uid();
  v_prev jsonb;
  v_new jsonb;
  v_clean_reason text := nullif(btrim(coalesce(p_reason, '')), '');
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner may toggle financial freeze controls';
  END IF;

  IF p_key NOT IN ('coin_issuance_frozen', 'coin_spending_frozen', 'coin_purchases_held') THEN
    RAISE EXCEPTION 'INVALID_FLAG_KEY: %', p_key;
  END IF;

  IF v_clean_reason IS NULL OR char_length(v_clean_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Clear operational reason (5+ chars) is required';
  END IF;

  SELECT value INTO v_prev FROM public.app_settings WHERE key = p_key;

  v_new := jsonb_build_object(
    'enabled', coalesce(p_enabled, false),
    'reason', v_clean_reason,
    'updated_by', v_owner_id,
    'updated_at', now()
  );

  INSERT INTO public.app_settings (key, value, updated_at)
  VALUES (p_key, v_new, now())
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now();

  IF v_owner_id IS NULL THEN
    SELECT ur.user_id INTO v_owner_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;
  END IF;

  IF v_owner_id IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (v_owner_id, 'emergency_flag_' || p_key, 'app_settings', p_key, v_prev, v_new, v_clean_reason);
  END IF;

  RETURN public.get_coin_emergency_flags();
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_coin_emergency_flag(text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_coin_emergency_flag(text, boolean, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_set_wallet_status(
  p_user_id uuid,
  p_status text,
  p_reason text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_owner_id uuid := auth.uid();
  v_wallet public.wallets;
  v_clean_reason text := nullif(btrim(coalesce(p_reason, '')), '');
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can freeze or unfreeze wallets';
  END IF;

  IF p_status NOT IN ('active', 'frozen') THEN
    RAISE EXCEPTION 'INVALID_STATUS: Status must be active or frozen';
  END IF;

  IF v_clean_reason IS NULL OR char_length(v_clean_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Clear reason required';
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = p_user_id FOR UPDATE;
  IF v_wallet.id IS NULL THEN
    RAISE EXCEPTION 'WALLET_NOT_FOUND';
  END IF;

  UPDATE public.wallets
  SET status = p_status,
      freeze_reason = CASE WHEN p_status = 'frozen' THEN v_clean_reason ELSE NULL END,
      frozen_at = CASE WHEN p_status = 'frozen' THEN now() ELSE NULL END,
      frozen_by = CASE WHEN p_status = 'frozen' THEN v_owner_id ELSE NULL END,
      updated_at = now()
  WHERE id = v_wallet.id;

  IF v_owner_id IS NULL THEN
    SELECT ur.user_id INTO v_owner_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;
  END IF;

  IF v_owner_id IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (
      v_owner_id,
      'wallet_status_' || p_status,
      'wallets',
      v_wallet.id::text,
      jsonb_build_object('status', v_wallet.status),
      jsonb_build_object('status', p_status),
      v_clean_reason
    );
  END IF;

  RETURN jsonb_build_object('success', true, 'wallet_id', v_wallet.id, 'user_id', p_user_id, 'status', p_status);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_set_wallet_status(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_wallet_status(uuid, text, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.admin_manage_staff_role(
  p_target_user_id uuid,
  p_role text,
  p_active boolean,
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
  v_grant public.staff_role_grants;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner may assign or revoke financial staff roles';
  END IF;

  IF p_role NOT IN ('owner', 'payment_reviewer', 'support') THEN
    RAISE EXCEPTION 'INVALID_ROLE: Allowed roles are owner, payment_reviewer, support';
  END IF;

  IF v_clean_reason IS NULL OR char_length(v_clean_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_target_user_id) THEN
    RAISE EXCEPTION 'PROFILE_NOT_FOUND';
  END IF;

  -- Protect against locking out all owners
  IF p_role = 'owner' AND NOT p_active AND p_target_user_id = v_owner_id THEN
    RAISE EXCEPTION 'CANNOT_REVOKE_OWN_OWNER_ROLE';
  END IF;

  INSERT INTO public.staff_role_grants (user_id, role, is_active, granted_by, reason, revoked_at)
  VALUES (
    p_target_user_id, p_role, coalesce(p_active, true), v_owner_id, v_clean_reason,
    CASE WHEN coalesce(p_active, true) THEN NULL ELSE now() END
  )
  ON CONFLICT (user_id, role) DO UPDATE
  SET is_active = coalesce(p_active, true),
      granted_by = coalesce(v_owner_id, staff_role_grants.granted_by),
      reason = v_clean_reason,
      revoked_at = CASE WHEN coalesce(p_active, true) THEN NULL ELSE now() END
  RETURNING * INTO v_grant;

  IF v_owner_id IS NULL THEN
    SELECT ur.user_id INTO v_owner_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;
  END IF;

  IF v_owner_id IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (admin_id, action, target_type, target_id, previous_data, new_data, reason)
    VALUES (
      v_owner_id,
      'staff_role_' || p_role || '_' || CASE WHEN p_active THEN 'granted' ELSE 'revoked' END,
      'staff_role_grants',
      p_target_user_id::text,
      NULL,
      to_jsonb(v_grant),
      v_clean_reason
    );
  END IF;

  RETURN to_jsonb(v_grant);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_manage_staff_role(uuid, text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_manage_staff_role(uuid, text, boolean, text) TO authenticated, service_role;

-- ============================================================================
-- 3. Coin Origin Sub-Ledger (coin_lots + coin_lot_allocations)
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.coin_lots (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  wallet_id uuid NOT NULL REFERENCES public.wallets(id) ON DELETE RESTRICT,
  user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  origin_type text NOT NULL CHECK (
    origin_type IN (
      'purchased',
      'gift_purchased',
      'free_promo',
      'free_onboarding',
      'free_referral',
      'owner_free_grant'
    )
  ),
  is_purchased boolean NOT NULL,
  is_giftable boolean NOT NULL,
  country_code text REFERENCES public.countries(code),
  original_coins bigint NOT NULL CHECK (original_coins > 0),
  remaining_coins bigint NOT NULL CHECK (remaining_coins >= 0),
  reserved_coins bigint NOT NULL DEFAULT 0 CHECK (reserved_coins >= 0 AND remaining_coins >= reserved_coins),
  expires_at timestamptz,
  source_transaction_id uuid REFERENCES public.coin_transactions(id) ON DELETE RESTRICT,
  purchase_order_id uuid REFERENCES public.coin_purchase_orders(id) ON DELETE SET NULL,
  gift_id uuid REFERENCES public.coin_gifts(id) ON DELETE SET NULL,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT coin_lots_expiry_consistency CHECK (
    (is_purchased = true AND expires_at IS NULL)
    OR (is_purchased = false AND expires_at IS NOT NULL)
  )
);

CREATE INDEX IF NOT EXISTS idx_coin_lots_priority
  ON public.coin_lots (wallet_id, is_purchased ASC, expires_at ASC NULLS LAST, created_at ASC)
  WHERE remaining_coins > reserved_coins;

CREATE INDEX IF NOT EXISTS idx_coin_lots_expiry_sweep
  ON public.coin_lots (expires_at ASC)
  WHERE is_purchased = false AND expires_at IS NOT NULL AND remaining_coins > reserved_coins;

ALTER TABLE public.coin_lots ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own coin lots" ON public.coin_lots;
CREATE POLICY "Users can view own coin lots" ON public.coin_lots
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR public.is_support_reader());

REVOKE INSERT, UPDATE, DELETE ON public.coin_lots FROM anon, authenticated;

CREATE TABLE IF NOT EXISTS public.coin_lot_allocations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  transaction_id uuid REFERENCES public.coin_transactions(id) ON DELETE RESTRICT,
  reservation_id uuid REFERENCES public.subscription_coin_reservations(id) ON DELETE RESTRICT,
  lot_id uuid NOT NULL REFERENCES public.coin_lots(id) ON DELETE RESTRICT,
  allocation_kind text NOT NULL CHECK (
    allocation_kind IN ('spend', 'reserve', 'release', 'finalize', 'gift_debit', 'expiry', 'reversal')
  ),
  coins_delta bigint NOT NULL CHECK (coins_delta > 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_lot_alloc_lot_id ON public.coin_lot_allocations(lot_id);
CREATE INDEX IF NOT EXISTS idx_lot_alloc_res_id ON public.coin_lot_allocations(reservation_id);
CREATE INDEX IF NOT EXISTS idx_lot_alloc_tx_id ON public.coin_lot_allocations(transaction_id);

ALTER TABLE public.coin_lot_allocations ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Staff and owners can view own lot allocations" ON public.coin_lot_allocations;
CREATE POLICY "Staff and owners can view own lot allocations" ON public.coin_lot_allocations
  FOR SELECT TO authenticated
  USING (
    public.is_support_reader()
    OR EXISTS (SELECT 1 FROM public.coin_lots l WHERE l.id = lot_id AND l.user_id = auth.uid())
  );

REVOKE INSERT, UPDATE, DELETE ON public.coin_lot_allocations FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.prevent_coin_lot_allocation_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  RAISE EXCEPTION 'IMMUTABLE_LOT_ALLOCATION: Coin lot allocation records cannot be modified or deleted';
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_coin_lot_allocation_mutation ON public.coin_lot_allocations;
CREATE TRIGGER trg_prevent_coin_lot_allocation_mutation
BEFORE UPDATE OR DELETE ON public.coin_lot_allocations
FOR EACH ROW
EXECUTE FUNCTION public.prevent_coin_lot_allocation_mutation();

-- Update coin_gifts constraints & linking columns
ALTER TABLE public.coin_gifts
  ADD COLUMN IF NOT EXISTS gift_lot_id uuid REFERENCES public.coin_lots(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS country_code text REFERENCES public.countries(code);

ALTER TABLE public.coin_gifts
  DROP CONSTRAINT IF EXISTS coin_gifts_coin_amount_check;

ALTER TABLE public.coin_gifts
  ADD CONSTRAINT coin_gifts_coin_amount_check CHECK (coin_amount > 0 AND coin_amount <= 500);

ALTER TABLE public.coin_transactions
  ADD COLUMN IF NOT EXISTS wallet_id uuid REFERENCES public.wallets(id) ON DELETE RESTRICT;

UPDATE public.coin_transactions t
SET wallet_id = w.id
FROM public.wallets w
WHERE w.user_id = t.user_id
  AND t.wallet_id IS NULL;

-- ============================================================================
-- 4. Lot-Aware Core Financial RPCs (1:1 Whole Coins Preserved)
-- ============================================================================

-- A. credit_coins: creates lot with origin + 90-day expiry for free origins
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

  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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

-- B. debit_coins: spends earliest-expiring free lots first, purchased lots last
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
     OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user NOT IN ('postgres', 'supabase_admin')) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot debit wallets';
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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

-- C. reserve_coins, release_coin_reservation, finalize_coin_subscription (lot-aware + FOR UPDATE)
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
  IF current_user = 'anon'
     OR coalesce(auth.role(), 'anon') = 'anon'
     OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role') THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot reserve coins';
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_owner(), false) THEN
    IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You cannot reserve coins from another user''s wallet';
    END IF;
    IF p_seller_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM public.sellers WHERE id = p_seller_id AND owner_id = p_user_id
    ) THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You do not own the specified seller showroom';
    END IF;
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

  v_flags := public.get_coin_emergency_flags();
  IF coalesce((v_flags->>'coin_spending_frozen')::boolean, false) THEN
    RAISE EXCEPTION 'SPENDING_FROZEN: Coin reservations are temporarily paused by platform controls';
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

  SELECT coalesce(sum(remaining_coins - reserved_coins), 0) INTO v_avail
  FROM public.coin_lots
  WHERE wallet_id = v_wallet.id
    AND remaining_coins > reserved_coins
    AND (expires_at IS NULL OR expires_at > now());

  IF v_avail < p_coin_amount THEN
    RAISE EXCEPTION 'INSUFFICIENT_UNEXPIRED_COINS: Unexpired spendable lot balance is %, requested %', v_avail, p_coin_amount;
  END IF;

  UPDATE public.wallets
  SET reserved_balance = reserved_balance + p_coin_amount, updated_at = now()
  WHERE id = v_wallet.id;

  INSERT INTO public.subscription_coin_reservations (
    user_id, seller_id, plan_id, coin_amount, coin_value_amount, currency_code,
    remaining_cash_amount, payment_mode, status, idempotency_key, expires_at
  ) VALUES (
    p_user_id, p_seller_id, p_plan_id, p_coin_amount, p_fiat_value, coalesce(p_currency, 'NGN'),
    coalesce(p_remaining_cash, 0), p_payment_mode, 'reserved', p_idempotency_key, now() + interval '24 hours'
  ) RETURNING * INTO v_res;

  v_needed := p_coin_amount;
  FOR v_lot IN
    SELECT * FROM public.coin_lots
    WHERE wallet_id = v_wallet.id
      AND remaining_coins > reserved_coins
      AND (expires_at IS NULL OR expires_at > now())
    ORDER BY is_purchased ASC, expires_at ASC NULLS LAST, created_at ASC, id ASC
    FOR UPDATE
  LOOP
    EXIT WHEN v_needed <= 0;
    v_take := least(v_needed, v_lot.remaining_coins - v_lot.reserved_coins);

    UPDATE public.coin_lots
    SET reserved_coins = reserved_coins + v_take, updated_at = now()
    WHERE id = v_lot.id;

    INSERT INTO public.coin_lot_allocations (reservation_id, lot_id, allocation_kind, coins_delta)
    VALUES (v_res.id, v_lot.id, 'reserve', v_take);

    v_needed := v_needed - v_take;
  END LOOP;

  RETURN v_res;
END;
$$;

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
     OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user NOT IN ('postgres', 'supabase_admin')) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot release reservations';
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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
     OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user NOT IN ('postgres', 'supabase_admin')) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot finalize reservations';
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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

-- D. Free-coin 90-day expiry sweep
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
  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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

REVOKE ALL ON FUNCTION public.expire_due_coin_lots(int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.expire_due_coin_lots(int) TO service_role;

-- E. Lot-aware reconcile_wallet & get_wallet_summary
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

  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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
     OR (auth.uid() IS NULL AND coalesce(auth.role(), '') <> 'service_role' AND current_user NOT IN ('postgres', 'supabase_admin')) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot view wallet summaries';
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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

-- F. Owner-only Manual Issuance / Adjustment with 100/action & 500/day limits + Reference
DROP FUNCTION IF EXISTS public.admin_adjust_wallet(uuid, bigint, text, text);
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
  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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

REVOKE ALL ON FUNCTION public.admin_adjust_wallet(uuid, bigint, text, text, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_adjust_wallet(uuid, bigint, text, text, text, boolean) TO authenticated, service_role;

-- ============================================================================
-- 5. Spec 1 Gift Enforcement (Purchased Coins Only, Same Country, 500/day, Both Notified, 24h Unspent Reversal)
-- ============================================================================
CREATE OR REPLACE FUNCTION public._resolve_account_country_code(p_user_id uuid)
RETURNS text
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT coalesce(
    nullif(btrim(w.billing_country_code), ''),
    nullif(btrim(s.country_code), ''),
    nullif(btrim(sf.country_code), '')
  )
  FROM public.profiles p
  LEFT JOIN public.wallets w ON w.user_id = p.id
  LEFT JOIN public.sellers s ON s.owner_id = p.id
  LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
  WHERE p.id = p_user_id
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.send_seller_coin_gift(
  p_entity_type text,
  p_entity_id uuid,
  p_coin_amount bigint,
  p_idempotency_key text,
  p_note text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_sender_id uuid := auth.uid();
  v_clean_key text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_clean_note text := nullif(left(regexp_replace(btrim(coalesce(p_note, '')), '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g'), 200), '');
  v_existing public.coin_gifts;
  v_seller_id uuid;
  v_recipient_id uuid;
  v_store_name text;
  v_listing_title text;
  v_listing_slug text;
  v_action_url text;
  v_sender_wallet public.wallets;
  v_recipient_wallet public.wallets;
  v_first_id uuid;
  v_second_id uuid;
  v_spendable bigint;
  v_purchased_spendable bigint;
  v_daily_coins bigint := 0;
  v_sender_country text;
  v_recipient_country text;
  v_tx_sent public.coin_transactions;
  v_tx_received public.coin_transactions;
  v_gift public.coin_gifts;
  v_rec_lot public.coin_lots;
  v_sender_name text;
  v_recipient_name text;
  v_flags jsonb;
  v_lot RECORD;
  v_needed bigint;
  v_take bigint;
BEGIN
  IF v_sender_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Sign in to send Zitro Coins';
  END IF;

  IF p_entity_type NOT IN ('product', 'service') OR p_entity_id IS NULL THEN
    RAISE EXCEPTION 'INVALID_ENTITY: Target listing must be a valid product or service';
  END IF;

  IF v_clean_key IS NULL OR char_length(v_clean_key) < 8 THEN
    RAISE EXCEPTION 'INVALID_IDEMPOTENCY_KEY: Valid request key required';
  END IF;

  IF p_coin_amount IS NULL OR p_coin_amount < 1 OR p_coin_amount > 500 THEN
    RAISE EXCEPTION 'INVALID_GIFT_AMOUNT: Gift amount must be between 1 and 500 Zitro Coins';
  END IF;

  v_flags := public.get_coin_emergency_flags();
  IF coalesce((v_flags->>'coin_spending_frozen')::boolean, false) THEN
    RAISE EXCEPTION 'SPENDING_FROZEN: Coin gifting is temporarily paused';
  END IF;

  SELECT * INTO v_existing FROM public.coin_gifts WHERE idempotency_key = v_clean_key;
  IF v_existing.id IS NOT NULL THEN
    IF v_existing.sender_user_id <> v_sender_id THEN
      RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: Request key belongs to another transaction';
    END IF;
    IF v_existing.gift_context <> 'seller_listing'
       OR v_existing.entity_type <> p_entity_type
       OR v_existing.entity_id <> p_entity_id
       OR v_existing.coin_amount <> p_coin_amount THEN
      RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Request key was already used with a different target or coin amount';
    END IF;
    SELECT balance - reserved_balance INTO v_spendable FROM public.wallets WHERE user_id = v_sender_id;
    RETURN jsonb_build_object(
      'success', true, 'idempotent', true, 'gift_id', v_existing.id,
      'gift_context', v_existing.gift_context, 'entity_type', v_existing.entity_type,
      'entity_id', v_existing.entity_id, 'coin_amount', v_existing.coin_amount,
      'sender_transaction_id', v_existing.sender_transaction_id,
      'sender_spendable_balance', coalesce(v_spendable, 0)
    );
  END IF;

  IF p_entity_type = 'product' THEN
    SELECT l.seller_id, s.owner_id, l.title, l.slug, nullif(btrim(sf.display_name), '')
    INTO v_seller_id, v_recipient_id, v_listing_title, v_listing_slug, v_store_name
    FROM public.listings l
    JOIN public.sellers s ON s.id = l.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE l.id = p_entity_id AND l.status = 'published' AND s.status = 'active';
  ELSE
    SELECT sv.seller_id, s.owner_id, sv.title, sv.slug, nullif(btrim(sf.display_name), '')
    INTO v_seller_id, v_recipient_id, v_listing_title, v_listing_slug, v_store_name
    FROM public.services sv
    JOIN public.sellers s ON s.id = sv.seller_id
    LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
    WHERE sv.id = p_entity_id AND sv.status = 'published' AND s.status = 'active';
  END IF;

  IF v_recipient_id IS NULL THEN
    RAISE EXCEPTION 'LISTING_UNAVAILABLE: Target listing is no longer available';
  END IF;

  IF v_recipient_id = v_sender_id THEN
    RAISE EXCEPTION 'SELF_GIFT_FORBIDDEN: You cannot send a coin gift to your own shop';
  END IF;

  v_action_url := '/conversation/' || p_entity_type || '/' || v_listing_slug;

  -- Same-country check
  v_sender_country := public._resolve_account_country_code(v_sender_id);
  v_recipient_country := public._resolve_account_country_code(v_recipient_id);
  IF v_sender_country IS NULL OR v_recipient_country IS NULL THEN
    RAISE EXCEPTION 'COUNTRY_REQUIRED_FOR_GIFT: Sender and recipient country must be confirmed before sending coin gifts';
  END IF;
  IF upper(v_sender_country) <> upper(v_recipient_country) THEN
    RAISE EXCEPTION 'SAME_COUNTRY_GIFT_ONLY: Zitro Coin gifts can only be sent within the same country';
  END IF;

  -- 500 coins per rolling 24h cap
  SELECT coalesce(sum(coin_amount), 0) INTO v_daily_coins
  FROM public.coin_gifts
  WHERE sender_user_id = v_sender_id
    AND status <> 'reversed'
    AND created_at > now() - interval '24 hours';

  IF (v_daily_coins + p_coin_amount) > 500 THEN
    RAISE EXCEPTION 'GIFT_RATE_LIMIT: Daily gifting limit is 500 coins (% coins sent in last 24h)', v_daily_coins;
  END IF;

  INSERT INTO public.wallets (user_id) VALUES (v_sender_id) ON CONFLICT (user_id) DO NOTHING;
  INSERT INTO public.wallets (user_id) VALUES (v_recipient_id) ON CONFLICT (user_id) DO NOTHING;

  IF v_sender_id < v_recipient_id THEN
    v_first_id := v_sender_id; v_second_id := v_recipient_id;
  ELSE
    v_first_id := v_recipient_id; v_second_id := v_sender_id;
  END IF;

  PERFORM 1 FROM public.wallets WHERE user_id = v_first_id FOR UPDATE;
  PERFORM 1 FROM public.wallets WHERE user_id = v_second_id FOR UPDATE;

  SELECT * INTO v_sender_wallet FROM public.wallets WHERE user_id = v_sender_id;
  SELECT * INTO v_recipient_wallet FROM public.wallets WHERE user_id = v_recipient_id;

  IF v_sender_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'SENDER_WALLET_INACTIVE: Your wallet is currently %', v_sender_wallet.status;
  END IF;
  IF v_recipient_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'RECIPIENT_WALLET_INACTIVE: Recipient wallet cannot receive gifts right now';
  END IF;

  v_spendable := v_sender_wallet.balance - v_sender_wallet.reserved_balance;

  SELECT coalesce(sum(remaining_coins - reserved_coins), 0) INTO v_purchased_spendable
  FROM public.coin_lots
  WHERE wallet_id = v_sender_wallet.id
    AND is_purchased = true
    AND is_giftable = true
    AND remaining_coins > reserved_coins;

  IF v_purchased_spendable < p_coin_amount THEN
    IF v_spendable >= p_coin_amount THEN
      RAISE EXCEPTION 'FREE_COINS_NOT_GIFTABLE: Free promotional or reward coins cannot be gifted. You have % purchased giftable coins.', v_purchased_spendable;
    ELSE
      RAISE EXCEPTION 'INSUFFICIENT_COINS: You have % giftable purchased Coins, needed %', v_purchased_spendable, p_coin_amount;
    END IF;
  END IF;

  SELECT coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'Zitro Member')
  INTO v_sender_name
  FROM public.profiles p LEFT JOIN public.sellers s ON s.owner_id = p.id LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
  WHERE p.id = v_sender_id LIMIT 1;

  SELECT coalesce(v_store_name, nullif(btrim(p.display_name), ''), 'Zitro Seller')
  INTO v_recipient_name
  FROM public.profiles p WHERE p.id = v_recipient_id LIMIT 1;

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, wallet_id, beneficiary_user_id, amount, status, idempotency_key, reference, metadata
  ) VALUES (
    'gift_sent', v_sender_id, v_sender_wallet.id, NULL, p_coin_amount, 'completed', v_clean_key || ':sent',
    'Seller Gift to ' || coalesce(v_recipient_name, 'Zitro Seller'),
    jsonb_build_object(
      'gift_context', 'seller_listing', 'entity_type', p_entity_type, 'entity_id', p_entity_id,
      'listing_title', v_listing_title, 'listing_slug', v_listing_slug, 'seller_id', v_seller_id,
      'recipient_user_id', v_recipient_id, 'recipient_display_name', v_recipient_name,
      'country_code', v_sender_country, 'note', v_clean_note
    )
  ) RETURNING * INTO v_tx_sent;

  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_tx_sent.id, 'user_wallet', v_sender_wallet.id, v_sender_id, 'debit', p_coin_amount),
    (v_tx_sent.id, 'escrow_reserve', NULL, NULL, 'credit', p_coin_amount);

  -- Deduct purely from sender's purchased giftable lots
  v_needed := p_coin_amount;
  FOR v_lot IN
    SELECT * FROM public.coin_lots
    WHERE wallet_id = v_sender_wallet.id AND is_purchased = true AND is_giftable = true AND remaining_coins > reserved_coins
    ORDER BY created_at ASC, id ASC
    FOR UPDATE
  LOOP
    EXIT WHEN v_needed <= 0;
    v_take := least(v_needed, v_lot.remaining_coins - v_lot.reserved_coins);
    UPDATE public.coin_lots SET remaining_coins = remaining_coins - v_take, updated_at = now() WHERE id = v_lot.id;
    INSERT INTO public.coin_lot_allocations (transaction_id, lot_id, allocation_kind, coins_delta)
    VALUES (v_tx_sent.id, v_lot.id, 'gift_debit', v_take);
    v_needed := v_needed - v_take;
  END LOOP;

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, wallet_id, beneficiary_user_id, amount, status, idempotency_key, reference, metadata
  ) VALUES (
    'gift_received', v_recipient_id, v_recipient_wallet.id, v_recipient_id, p_coin_amount, 'completed', v_clean_key || ':received',
    'Seller Gift from ' || coalesce(v_sender_name, 'Zitro Member'),
    jsonb_build_object(
      'gift_context', 'seller_listing', 'entity_type', p_entity_type, 'entity_id', p_entity_id,
      'listing_title', v_listing_title, 'listing_slug', v_listing_slug, 'seller_id', v_seller_id,
      'sender_user_id', v_sender_id, 'sender_display_name', v_sender_name,
      'country_code', v_recipient_country, 'note', v_clean_note
    )
  ) RETURNING * INTO v_tx_received;

  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_tx_received.id, 'escrow_reserve', NULL, NULL, 'debit', p_coin_amount),
    (v_tx_received.id, 'user_wallet', v_recipient_wallet.id, v_recipient_id, 'credit', p_coin_amount);

  INSERT INTO public.coin_gifts (
    gift_context, entity_type, entity_id, comment_id, sender_user_id, recipient_user_id,
    coin_amount, note, sender_transaction_id, recipient_transaction_id, idempotency_key, status, country_code
  ) VALUES (
    'seller_listing', p_entity_type, p_entity_id, NULL, v_sender_id, v_recipient_id,
    p_coin_amount, v_clean_note, v_tx_sent.id, v_tx_received.id, v_clean_key, 'completed', upper(v_sender_country)
  ) RETURNING * INTO v_gift;

  INSERT INTO public.coin_lots (
    wallet_id, user_id, origin_type, is_purchased, is_giftable, country_code,
    original_coins, remaining_coins, reserved_coins, expires_at,
    source_transaction_id, gift_id, metadata
  ) VALUES (
    v_recipient_wallet.id, v_recipient_id, 'gift_purchased', true, true, upper(v_recipient_country),
    p_coin_amount, p_coin_amount, 0, NULL,
    v_tx_received.id, v_gift.id, jsonb_build_object('sender_user_id', v_sender_id, 'gift_id', v_gift.id)
  ) RETURNING * INTO v_rec_lot;

  UPDATE public.coin_gifts SET gift_lot_id = v_rec_lot.id WHERE id = v_gift.id;

  UPDATE public.wallets SET balance = balance - p_coin_amount, updated_at = now() WHERE id = v_sender_wallet.id;
  UPDATE public.wallets SET balance = balance + p_coin_amount, updated_at = now() WHERE id = v_recipient_wallet.id;

  -- Notify BOTH recipient and sender
  PERFORM public.emit_user_notification(
    v_recipient_id, 'coin_gift_received', 'gifts',
    v_sender_name || ' gifted your shop ' || p_coin_amount::text || ' Zitro Coins',
    coalesce('"' || v_clean_note || '" — on ' || left(v_listing_title, 48), 'Appreciation gift on your listing: ' || left(v_listing_title, 48)),
    v_sender_id, 'seller_gift', v_gift.id, p_entity_type, p_entity_id, NULL, v_action_url, false,
    jsonb_build_object('gift_id', v_gift.id, 'coin_amount', p_coin_amount, 'sender_name', v_sender_name),
    'notif_seller_gift_rec_' || v_gift.id::text
  );

  PERFORM public.emit_user_notification(
    v_sender_id, 'coin_gift_sent', 'gifts',
    'You gifted ' || v_recipient_name || ' ' || p_coin_amount::text || ' Zitro Coins',
    'Gift confirmed on ' || left(v_listing_title, 60),
    v_recipient_id, 'seller_gift', v_gift.id, p_entity_type, p_entity_id, NULL, v_action_url, false,
    jsonb_build_object('gift_id', v_gift.id, 'coin_amount', p_coin_amount, 'recipient_name', v_recipient_name),
    'notif_seller_gift_snd_' || v_gift.id::text
  );

  RETURN jsonb_build_object(
    'success', true, 'idempotent', false, 'gift_id', v_gift.id,
    'gift_context', v_gift.gift_context, 'entity_type', v_gift.entity_type,
    'entity_id', v_gift.entity_id, 'coin_amount', v_gift.coin_amount,
    'sender_transaction_id', v_gift.sender_transaction_id,
    'sender_spendable_balance', (v_spendable - p_coin_amount)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.send_comment_coin_gift(
  p_comment_id uuid,
  p_coin_amount bigint,
  p_idempotency_key text,
  p_note text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_sender_id uuid := auth.uid();
  v_clean_key text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_clean_note text := nullif(left(regexp_replace(btrim(coalesce(p_note, '')), '[\x00-\x08\x0B\x0C\x0E-\x1F\x7F]', '', 'g'), 200), '');
  v_existing public.coin_gifts;
  v_comment public.listing_comments;
  v_sender_wallet public.wallets;
  v_recipient_wallet public.wallets;
  v_first_id uuid;
  v_second_id uuid;
  v_spendable bigint;
  v_purchased_spendable bigint;
  v_daily_coins bigint := 0;
  v_sender_country text;
  v_recipient_country text;
  v_tx_sent public.coin_transactions;
  v_tx_received public.coin_transactions;
  v_gift public.coin_gifts;
  v_rec_lot public.coin_lots;
  v_sender_name text;
  v_recipient_name text;
  v_listing_title text;
  v_listing_slug text;
  v_action_url text;
  v_flags jsonb;
  v_lot RECORD;
  v_needed bigint;
  v_take bigint;
BEGIN
  IF v_sender_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Sign in to send Zitro Coins';
  END IF;

  IF v_clean_key IS NULL OR char_length(v_clean_key) < 8 THEN
    RAISE EXCEPTION 'INVALID_IDEMPOTENCY_KEY: Valid request key required';
  END IF;

  IF p_coin_amount IS NULL OR p_coin_amount < 1 OR p_coin_amount > 500 THEN
    RAISE EXCEPTION 'INVALID_GIFT_AMOUNT: Gift amount must be between 1 and 500 Zitro Coins';
  END IF;

  v_flags := public.get_coin_emergency_flags();
  IF coalesce((v_flags->>'coin_spending_frozen')::boolean, false) THEN
    RAISE EXCEPTION 'SPENDING_FROZEN: Coin gifting is temporarily paused';
  END IF;

  SELECT * INTO v_existing FROM public.coin_gifts WHERE idempotency_key = v_clean_key;
  IF v_existing.id IS NOT NULL THEN
    IF v_existing.sender_user_id <> v_sender_id THEN
      RAISE EXCEPTION 'IDEMPOTENCY_CONFLICT: Request key belongs to another transaction';
    END IF;
    IF v_existing.gift_context NOT IN ('listing_comment', 'comment_reply')
       OR v_existing.comment_id IS DISTINCT FROM p_comment_id
       OR v_existing.coin_amount <> p_coin_amount THEN
      RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH: Request key was already used with a different target or coin amount';
    END IF;
    SELECT balance - reserved_balance INTO v_spendable FROM public.wallets WHERE user_id = v_sender_id;
    RETURN jsonb_build_object(
      'success', true, 'idempotent', true, 'gift_id', v_existing.id,
      'gift_context', v_existing.gift_context, 'comment_id', v_existing.comment_id,
      'coin_amount', v_existing.coin_amount, 'sender_transaction_id', v_existing.sender_transaction_id,
      'sender_spendable_balance', coalesce(v_spendable, 0)
    );
  END IF;

  SELECT * INTO v_comment FROM public.listing_comments WHERE id = p_comment_id FOR UPDATE;
  IF v_comment.id IS NULL OR v_comment.status <> 'published' THEN
    RAISE EXCEPTION 'COMMENT_UNAVAILABLE: Target comment is not available for gifting';
  END IF;

  IF v_comment.author_user_id = v_sender_id THEN
    RAISE EXCEPTION 'SELF_GIFT_FORBIDDEN: You cannot send a coin gift to your own comment';
  END IF;

  IF v_comment.entity_type = 'product' THEN
    SELECT l.title, l.slug INTO v_listing_title, v_listing_slug
    FROM public.listings l JOIN public.sellers s ON s.id = l.seller_id
    WHERE l.id = v_comment.entity_id AND l.status = 'published' AND s.status = 'active';
  ELSE
    SELECT sv.title, sv.slug INTO v_listing_title, v_listing_slug
    FROM public.services sv JOIN public.sellers s ON s.id = sv.seller_id
    WHERE sv.id = v_comment.entity_id AND sv.status = 'published' AND s.status = 'active';
  END IF;

  IF v_listing_slug IS NULL THEN
    RAISE EXCEPTION 'LISTING_UNAVAILABLE: Target listing is no longer published';
  END IF;

  v_action_url := '/conversation/' || v_comment.entity_type || '/' || v_listing_slug || '?comment=' || v_comment.id::text;

  v_sender_country := public._resolve_account_country_code(v_sender_id);
  v_recipient_country := public._resolve_account_country_code(v_comment.author_user_id);
  IF v_sender_country IS NULL OR v_recipient_country IS NULL THEN
    RAISE EXCEPTION 'COUNTRY_REQUIRED_FOR_GIFT: Sender and recipient country must be confirmed before sending coin gifts';
  END IF;
  IF upper(v_sender_country) <> upper(v_recipient_country) THEN
    RAISE EXCEPTION 'SAME_COUNTRY_GIFT_ONLY: Zitro Coin gifts can only be sent within the same country';
  END IF;

  SELECT coalesce(sum(coin_amount), 0) INTO v_daily_coins
  FROM public.coin_gifts
  WHERE sender_user_id = v_sender_id
    AND status <> 'reversed'
    AND created_at > now() - interval '24 hours';
  IF (v_daily_coins + p_coin_amount) > 500 THEN
    RAISE EXCEPTION 'GIFT_RATE_LIMIT: Daily gifting limit is 500 coins (% coins sent in last 24h)', v_daily_coins;
  END IF;

  INSERT INTO public.wallets (user_id) VALUES (v_sender_id) ON CONFLICT (user_id) DO NOTHING;
  INSERT INTO public.wallets (user_id) VALUES (v_comment.author_user_id) ON CONFLICT (user_id) DO NOTHING;

  IF v_sender_id < v_comment.author_user_id THEN
    v_first_id := v_sender_id; v_second_id := v_comment.author_user_id;
  ELSE
    v_first_id := v_comment.author_user_id; v_second_id := v_sender_id;
  END IF;

  PERFORM 1 FROM public.wallets WHERE user_id = v_first_id FOR UPDATE;
  PERFORM 1 FROM public.wallets WHERE user_id = v_second_id FOR UPDATE;

  SELECT * INTO v_sender_wallet FROM public.wallets WHERE user_id = v_sender_id;
  SELECT * INTO v_recipient_wallet FROM public.wallets WHERE user_id = v_comment.author_user_id;

  IF v_sender_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'SENDER_WALLET_INACTIVE: Your wallet is currently %', v_sender_wallet.status;
  END IF;
  IF v_recipient_wallet.status <> 'active' THEN
    RAISE EXCEPTION 'RECIPIENT_WALLET_INACTIVE: Recipient wallet cannot receive gifts right now';
  END IF;

  v_spendable := v_sender_wallet.balance - v_sender_wallet.reserved_balance;

  SELECT coalesce(sum(remaining_coins - reserved_coins), 0) INTO v_purchased_spendable
  FROM public.coin_lots
  WHERE wallet_id = v_sender_wallet.id
    AND is_purchased = true
    AND is_giftable = true
    AND remaining_coins > reserved_coins;

  IF v_purchased_spendable < p_coin_amount THEN
    IF v_spendable >= p_coin_amount THEN
      RAISE EXCEPTION 'FREE_COINS_NOT_GIFTABLE: Free promotional or reward coins cannot be gifted. You have % purchased giftable coins.', v_purchased_spendable;
    ELSE
      RAISE EXCEPTION 'INSUFFICIENT_COINS: You have % giftable purchased Coins, needed %', v_purchased_spendable, p_coin_amount;
    END IF;
  END IF;

  SELECT coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'Zitro Member')
  INTO v_sender_name
  FROM public.profiles p LEFT JOIN public.sellers s ON s.owner_id = p.id LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
  WHERE p.id = v_sender_id LIMIT 1;

  SELECT coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'Zitro Member')
  INTO v_recipient_name
  FROM public.profiles p LEFT JOIN public.sellers s ON s.owner_id = p.id LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
  WHERE p.id = v_comment.author_user_id LIMIT 1;

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, wallet_id, beneficiary_user_id, amount, status, idempotency_key, reference, metadata
  ) VALUES (
    'gift_sent', v_sender_id, v_sender_wallet.id, NULL, p_coin_amount, 'completed', v_clean_key || ':sent',
    'Coin Gift to ' || coalesce(v_recipient_name, 'Zitro Member'),
    jsonb_build_object(
      'gift_context', CASE WHEN v_comment.parent_comment_id IS NULL THEN 'listing_comment' ELSE 'comment_reply' END,
      'entity_type', v_comment.entity_type, 'entity_id', v_comment.entity_id,
      'listing_title', v_listing_title, 'listing_slug', v_listing_slug, 'comment_id', v_comment.id,
      'recipient_user_id', v_comment.author_user_id, 'recipient_display_name', v_recipient_name,
      'country_code', v_sender_country, 'note', v_clean_note
    )
  ) RETURNING * INTO v_tx_sent;

  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_tx_sent.id, 'user_wallet', v_sender_wallet.id, v_sender_id, 'debit', p_coin_amount),
    (v_tx_sent.id, 'escrow_reserve', NULL, NULL, 'credit', p_coin_amount);

  v_needed := p_coin_amount;
  FOR v_lot IN
    SELECT * FROM public.coin_lots
    WHERE wallet_id = v_sender_wallet.id AND is_purchased = true AND is_giftable = true AND remaining_coins > reserved_coins
    ORDER BY created_at ASC, id ASC
    FOR UPDATE
  LOOP
    EXIT WHEN v_needed <= 0;
    v_take := least(v_needed, v_lot.remaining_coins - v_lot.reserved_coins);
    UPDATE public.coin_lots SET remaining_coins = remaining_coins - v_take, updated_at = now() WHERE id = v_lot.id;
    INSERT INTO public.coin_lot_allocations (transaction_id, lot_id, allocation_kind, coins_delta)
    VALUES (v_tx_sent.id, v_lot.id, 'gift_debit', v_take);
    v_needed := v_needed - v_take;
  END LOOP;

  INSERT INTO public.coin_transactions (
    transaction_type, user_id, wallet_id, beneficiary_user_id, amount, status, idempotency_key, reference, metadata
  ) VALUES (
    'gift_received', v_comment.author_user_id, v_recipient_wallet.id, v_comment.author_user_id, p_coin_amount, 'completed', v_clean_key || ':received',
    'Coin Gift from ' || coalesce(v_sender_name, 'Zitro Member'),
    jsonb_build_object(
      'gift_context', CASE WHEN v_comment.parent_comment_id IS NULL THEN 'listing_comment' ELSE 'comment_reply' END,
      'entity_type', v_comment.entity_type, 'entity_id', v_comment.entity_id,
      'listing_title', v_listing_title, 'listing_slug', v_listing_slug, 'comment_id', v_comment.id,
      'sender_user_id', v_sender_id, 'sender_display_name', v_sender_name,
      'country_code', v_recipient_country, 'note', v_clean_note
    )
  ) RETURNING * INTO v_tx_received;

  INSERT INTO public.coin_ledger_entries (transaction_id, account_type, wallet_id, user_id, entry_type, amount)
  VALUES
    (v_tx_received.id, 'escrow_reserve', NULL, NULL, 'debit', p_coin_amount),
    (v_tx_received.id, 'user_wallet', v_recipient_wallet.id, v_comment.author_user_id, 'credit', p_coin_amount);

  INSERT INTO public.coin_gifts (
    gift_context, entity_type, entity_id, comment_id, sender_user_id, recipient_user_id,
    coin_amount, note, sender_transaction_id, recipient_transaction_id, idempotency_key, status, country_code
  ) VALUES (
    CASE WHEN v_comment.parent_comment_id IS NULL THEN 'listing_comment' ELSE 'comment_reply' END,
    v_comment.entity_type, v_comment.entity_id, v_comment.id, v_sender_id, v_comment.author_user_id,
    p_coin_amount, v_clean_note, v_tx_sent.id, v_tx_received.id, v_clean_key, 'completed', upper(v_sender_country)
  ) RETURNING * INTO v_gift;

  INSERT INTO public.coin_lots (
    wallet_id, user_id, origin_type, is_purchased, is_giftable, country_code,
    original_coins, remaining_coins, reserved_coins, expires_at,
    source_transaction_id, gift_id, metadata
  ) VALUES (
    v_recipient_wallet.id, v_comment.author_user_id, 'gift_purchased', true, true, upper(v_recipient_country),
    p_coin_amount, p_coin_amount, 0, NULL,
    v_tx_received.id, v_gift.id, jsonb_build_object('sender_user_id', v_sender_id, 'gift_id', v_gift.id)
  ) RETURNING * INTO v_rec_lot;

  UPDATE public.coin_gifts SET gift_lot_id = v_rec_lot.id WHERE id = v_gift.id;

  UPDATE public.wallets SET balance = balance - p_coin_amount, updated_at = now() WHERE id = v_sender_wallet.id;
  UPDATE public.wallets SET balance = balance + p_coin_amount, updated_at = now() WHERE id = v_recipient_wallet.id;

  UPDATE public.listing_comments
  SET gift_coins_total = gift_coins_total + p_coin_amount, gift_count = gift_count + 1, updated_at = now()
  WHERE id = v_comment.id;

  -- Notify BOTH parties
  PERFORM public.emit_user_notification(
    v_comment.author_user_id, 'coin_gift_received', 'gifts',
    v_sender_name || ' gifted you ' || p_coin_amount::text || ' Zitro Coins',
    coalesce('"' || v_clean_note || '" — on ' || left(v_listing_title, 48), 'Appreciation gift on your comment in ' || left(v_listing_title, 48)),
    v_sender_id, 'coin_gift', v_gift.id, v_comment.entity_type, v_comment.entity_id, v_comment.id, v_action_url, false,
    jsonb_build_object('gift_id', v_gift.id, 'coin_amount', p_coin_amount, 'sender_name', v_sender_name),
    'notif_comment_gift_rec_' || v_gift.id::text
  );

  PERFORM public.emit_user_notification(
    v_sender_id, 'coin_gift_sent', 'gifts',
    'You gifted ' || v_recipient_name || ' ' || p_coin_amount::text || ' Zitro Coins',
    'Gift sent on comment in ' || left(v_listing_title, 60),
    v_comment.author_user_id, 'coin_gift', v_gift.id, v_comment.entity_type, v_comment.entity_id, v_comment.id, v_action_url, false,
    jsonb_build_object('gift_id', v_gift.id, 'coin_amount', p_coin_amount, 'recipient_name', v_recipient_name),
    'notif_comment_gift_snd_' || v_gift.id::text
  );

  RETURN jsonb_build_object(
    'success', true, 'idempotent', false, 'gift_id', v_gift.id,
    'gift_context', v_gift.gift_context, 'comment_id', v_gift.comment_id,
    'coin_amount', v_gift.coin_amount, 'sender_transaction_id', v_gift.sender_transaction_id,
    'sender_spendable_balance', (v_spendable - p_coin_amount)
  );
END;
$$;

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
  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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

-- ============================================================================
-- 6. Real Outbox Processor + Cron Scheduling
-- ============================================================================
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
  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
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

REVOKE ALL ON FUNCTION public.process_coin_event_outbox(int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_coin_event_outbox(int) TO service_role;

-- Schedule pg_cron jobs cleanly (idempotent unschedule + schedule)
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_namespace WHERE nspname = 'cron') THEN
    PERFORM cron.unschedule(jobname) FROM cron.job WHERE jobname IN (
      'zitro-release-expired-coin-reservations',
      'zitro-expire-due-coin-lots',
      'zitro-process-coin-outbox'
    );

    PERFORM cron.schedule('zitro-release-expired-coin-reservations', '*/5 * * * *', 'SELECT public.release_expired_coin_reservations();');
    PERFORM cron.schedule('zitro-expire-due-coin-lots', '*/5 * * * *', 'SELECT public.expire_due_coin_lots(100);');
    PERFORM cron.schedule('zitro-process-coin-outbox', '* * * * *', 'SELECT public.process_coin_event_outbox(50);');
  END IF;
END $$;

INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261217030200', '0102_spec1_core_wallets_lots_rbac_and_gifts')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
