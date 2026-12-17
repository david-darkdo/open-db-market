-- Migration 0101: Specification 1 — Isolated Legacy Cleanup, 1,400-Coin Removal & Approved Config
-- Authoritative ledger version: 20261217030100
-- Execution Order:
--   Pre-schema: Extend ledger/transaction/outbox constraints & freeze legacy failed referral row
--   Unit 0101a: Disable 5 enabled legacy referral rules + protect 2026-12-09 failed reward row
--   Unit 0101b: Deactivate 3 disconnected promotion cost rules (leave subscription_coin_contribution & gift_sending untouched)
--   Unit 0101c: Release stuck expired 2026-11-14 reservation (7e4308a0-91e8-456d-8aab-fbf6c2e71a93)
--   Unit 0101d: Archive historical unprocessed coin_event_outbox backlog without replaying stale notifications
--   Unit 0101e: Audited double-entry removal of 1,400 non-purchased legacy coins across 6 seller wallets
--   Unit 0101f: Effective-dated rates (NG ₦50 active, US $0.10 inactive, GB/GH/KE/ZA inactive) & 4 zero-bonus quick packages
--   Unit 0101g: Immutability protection on the 8 legacy cancelled orders + P0-4 get_or_create_wallet fix

-- ============================================================================
-- 0. Additive Schema & Constraint Preparation (Safe 1:1 Accounting Preserved)
-- ============================================================================
ALTER TABLE public.coin_transactions
  DROP CONSTRAINT IF EXISTS coin_transactions_type_check;

ALTER TABLE public.coin_transactions
  ADD CONSTRAINT coin_transactions_type_check CHECK (
    transaction_type = ANY (ARRAY[
      'coin_purchase'::text,
      'purchase'::text,
      'subscription_payment'::text,
      'subscription_partial_payment'::text,
      'subscription_reward'::text,
      'reward'::text,
      'promotion_spend'::text,
      'activity_spend'::text,
      'onboarding_reward'::text,
      'referral_reward'::text,
      'gift_received'::text,
      'gift_sent'::text,
      'transfer_received'::text,
      'transfer_sent'::text,
      'admin_adjustment'::text,
      'refund'::text,
      'reversal'::text,
      'coin_expiry'::text,
      'legacy_cleanup'::text
    ])
  );

ALTER TABLE public.coin_ledger_entries
  DROP CONSTRAINT IF EXISTS coin_ledger_account_type;

ALTER TABLE public.coin_ledger_entries
  ADD CONSTRAINT coin_ledger_account_type CHECK (
    account_type = ANY (ARRAY[
      'user_wallet'::text,
      'system_treasury'::text,
      'system_revenue'::text,
      'system_promotions'::text,
      'escrow_reserve'::text,
      'platform_subscription'::text,
      'platform_purchase'::text,
      'platform_expiry'::text
    ])
  );

ALTER TABLE public.coin_event_outbox
  ADD COLUMN IF NOT EXISTS disposition text NOT NULL DEFAULT 'pending';

ALTER TABLE public.coin_event_outbox
  DROP CONSTRAINT IF EXISTS coin_event_outbox_disposition_check;

ALTER TABLE public.coin_event_outbox
  ADD CONSTRAINT coin_event_outbox_disposition_check
  CHECK (disposition IN ('pending', 'delivered', 'legacy_archived_no_replay', 'dlq'));

ALTER TABLE public.referral_rewards
  ADD COLUMN IF NOT EXISTS is_legacy_frozen boolean NOT NULL DEFAULT false;

-- ============================================================================
-- UNIT 0101a: Legacy Referral Rule Deactivation & Failed Reward Freeze
-- ============================================================================
DO $$
DECLARE
  v_rule_ids uuid[] := ARRAY[
    '02182119-cd2f-4979-9104-0a1cddd6f2e1'::uuid, -- onboarding_6_products_referred_user (1250)
    '697d32f8-47a5-4e31-96c7-614953697e66'::uuid, -- onboarding_6_products_referrer (1250)
    '16fc33ae-a3bf-4373-898c-08ce63b01323'::uuid, -- registered_referred_user (100)
    '7fb58fdb-69b2-4163-ab5f-f8574818521d'::uuid, -- registered_referrer (100)
    '8cc14391-7711-43a8-8f62-1625216d3ef3'::uuid  -- subscription_confirmed_referred_user (1500)
  ];
  v_rid uuid;
  v_rule public.referral_reward_rules;
  v_owner_id uuid;
  v_free_limit int := 3;
BEGIN
  PERFORM set_config('request.jwt.claims', '{"role":"service_role"}', true);

  SELECT ur.user_id INTO v_owner_id
  FROM public.user_roles ur
  WHERE ur.role = 'admin'
  ORDER BY ur.created_at ASC
  LIMIT 1;

  SELECT coalesce(pe.int_value, 3) INTO v_free_limit
  FROM public.plans p
  JOIN public.plan_entitlements pe ON pe.plan_id = p.id AND pe.key = 'max_active_listings'
  WHERE p.code = 'free' AND p.is_default = true
  LIMIT 1;

  FOREACH v_rid IN ARRAY v_rule_ids LOOP
    SELECT * INTO v_rule FROM public.referral_reward_rules WHERE id = v_rid;
    IF v_rule.id IS NOT NULL AND v_rule.is_enabled = true THEN
      PERFORM public.admin_update_referral_reward_rule(
        v_rule.id,
        v_rule.reward_coins,
        false,
        CASE WHEN v_rule.milestone_key = 'onboarding_6_products'
          THEN least(coalesce(v_rule.product_threshold, v_free_limit), v_free_limit)
          ELSE coalesce(v_rule.product_threshold, 6) END,
        coalesce(v_rule.min_subscription_amount, 0),
        v_rule.requires_manual_review,
        v_rule.auto_hold_on_risk,
        v_rule.admin_notes,
        'Spec 1 Unit 0101a: Disable legacy referral rule pending future Stage 5 40-coin programme'
      );
    END IF;
  END LOOP;

  -- Freeze the 2026-12-09 failed 100-coin referrer reward row in its exact failed state
  UPDATE public.referral_rewards
  SET is_legacy_frozen = true,
      updated_at = now()
  WHERE id = '0b1bddc3-a763-472e-a2fe-8d27bde05e84'::uuid
    AND status = 'failed';

  IF v_owner_id IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_owner_id,
      'spec1_0101a_freeze_legacy_failed_reward',
      'referral_rewards',
      '0b1bddc3-a763-472e-a2fe-8d27bde05e84',
      jsonb_build_object('status', 'failed', 'coin_amount', 100, 'is_legacy_frozen', false),
      jsonb_build_object('status', 'failed', 'coin_amount', 100, 'is_legacy_frozen', true),
      'Spec 1 Unit 0101a: Permanently freeze historical 2026-12-09 failed referral reward against retry/credit'
    );
  END IF;

  IF EXISTS (SELECT 1 FROM public.referral_reward_rules WHERE is_enabled = true) THEN
    RAISE EXCEPTION 'UNIT_0101A_FAILED: Enabled legacy referral rules still remain';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.guard_frozen_referral_rewards()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF OLD.is_legacy_frozen THEN
    IF TG_OP = 'DELETE' THEN
      RAISE EXCEPTION 'LEGACY_FROZEN_REWARD_IMMUTABLE: Preserved historical failed reward cannot be deleted';
    END IF;
    IF NEW.status IS DISTINCT FROM OLD.status
       OR NEW.coin_amount IS DISTINCT FROM OLD.coin_amount
       OR NEW.wallet_transaction_id IS DISTINCT FROM OLD.wallet_transaction_id THEN
      RAISE EXCEPTION 'LEGACY_FROZEN_REWARD_IMMUTABLE: Historical failed reward cannot be reprocessed or credited';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_frozen_referral_rewards ON public.referral_rewards;
CREATE TRIGGER trg_guard_frozen_referral_rewards
BEFORE UPDATE OR DELETE ON public.referral_rewards
FOR EACH ROW
EXECUTE FUNCTION public.guard_frozen_referral_rewards();

-- Update retryable referral functions to never settle or retry is_legacy_frozen rows
CREATE OR REPLACE FUNCTION public.settle_referral_reward(p_reward_id uuid)
RETURNS public.referral_rewards
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_reward public.referral_rewards;
  v_tx public.coin_transactions;
  v_tx_type text;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role'
     AND NOT coalesce(public.is_admin(), false)
     AND current_setting('app.trusted_referral_engine', true) IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'FORBIDDEN: Reward settlement requires trusted referral engine or admin authority';
  END IF;

  SELECT * INTO v_reward
  FROM public.referral_rewards
  WHERE id = p_reward_id
  FOR UPDATE;

  IF v_reward.id IS NULL THEN
    RAISE EXCEPTION 'REWARD_NOT_FOUND';
  END IF;

  IF v_reward.is_legacy_frozen THEN
    RETURN v_reward;
  END IF;

  IF v_reward.status = 'credited' THEN
    RETURN v_reward;
  END IF;

  IF v_reward.status NOT IN ('pending', 'under_review', 'failed') THEN
    RAISE EXCEPTION 'REWARD_NOT_SETTLEABLE: Current status is %', v_reward.status;
  END IF;

  v_tx_type := CASE WHEN v_reward.recipient_role = 'referrer' THEN 'referral_reward' ELSE 'onboarding_reward' END;

  BEGIN
    PERFORM set_config('app.trusted_payment_service', 'true', true);

    v_tx := public.credit_coins(
      v_reward.recipient_user_id,
      v_reward.coin_amount,
      v_tx_type,
      v_reward.idempotency_key,
      'Referral Reward (' || v_reward.milestone_key || ')',
      jsonb_build_object(
        'reward_id', v_reward.id,
        'milestone_id', v_reward.milestone_id,
        'milestone_key', v_reward.milestone_key,
        'recipient_role', v_reward.recipient_role,
        'referred_user_id', v_reward.referred_user_id,
        'rule_key', v_reward.rule_key_snapshot,
        'rule_version', v_reward.rule_version_snapshot
      ),
      'system_promotions'
    );

    UPDATE public.referral_rewards
    SET status = 'credited',
        wallet_transaction_id = v_tx.id,
        settled_at = now(),
        last_error = NULL,
        updated_at = now()
    WHERE id = v_reward.id
    RETURNING * INTO v_reward;

    UPDATE public.referral_milestones
    SET status = 'rewarded', updated_at = now()
    WHERE id = v_reward.milestone_id;

    BEGIN
      INSERT INTO public.notifications (user_id, type, title, body, entity_type, entity_id)
      VALUES (
        v_reward.recipient_user_id,
        'referral_reward_credited',
        'Referral Reward Credited!',
        'You received ' || v_reward.coin_amount::text || ' Zitro Coins for completing the ' || replace(v_reward.milestone_key, '_', ' ') || ' milestone.',
        'referral_reward',
        v_reward.id
      );

      INSERT INTO public.coin_event_outbox (event_type, user_id, transaction_id, payload)
      VALUES (
        'referral_reward_credited',
        v_reward.recipient_user_id,
        v_tx.id,
        jsonb_build_object(
          'reward_id', v_reward.id,
          'milestone_key', v_reward.milestone_key,
          'recipient_role', v_reward.recipient_role,
          'coin_amount', v_reward.coin_amount
        )
      );
    EXCEPTION WHEN OTHERS THEN
      NULL;
    END;

  EXCEPTION WHEN OTHERS THEN
    UPDATE public.referral_rewards
    SET status = 'failed',
        last_error = SQLERRM,
        updated_at = now()
    WHERE id = v_reward.id
    RETURNING * INTO v_reward;
  END;

  RETURN v_reward;
END;
$$;

CREATE OR REPLACE FUNCTION public.process_pending_referral_rewards(p_batch_size int DEFAULT 25)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  r RECORD;
  v_res public.referral_rewards;
  v_credited int := 0;
  v_failed int := 0;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT coalesce(public.is_admin(), false) THEN
    RAISE EXCEPTION 'FORBIDDEN: Admin or service_role required';
  END IF;

  PERFORM set_config('app.trusted_referral_engine', 'true', true);

  FOR r IN
    SELECT id FROM public.referral_rewards
    WHERE status IN ('pending', 'failed')
      AND is_legacy_frozen = false
    ORDER BY created_at ASC
    LIMIT greatest(1, coalesce(p_batch_size, 25))
    FOR UPDATE SKIP LOCKED
  LOOP
    v_res := public.settle_referral_reward(r.id);
    IF v_res.status = 'credited' THEN
      v_credited := v_credited + 1;
    ELSE
      v_failed := v_failed + 1;
    END IF;
  END LOOP;

  RETURN jsonb_build_object('credited_count', v_credited, 'failed_count', v_failed, 'processed_at', now());
END;
$$;

REVOKE ALL ON FUNCTION public.process_pending_referral_rewards(int) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_pending_referral_rewards(int) TO service_role;

-- ============================================================================
-- UNIT 0101b: Legacy Promotion Cost Rule Deactivation (Preserve subscription & gift_sending)
-- ============================================================================
UPDATE public.coin_activity_rules
SET is_active = false,
    updated_at = now()
WHERE id IN (
  'e9c79f27-7571-4d34-8b37-2398defea491'::uuid, -- product_card_promotion (20)
  'e42211e4-66d7-4e69-949a-2ecdc64763cb'::uuid, -- service_card_promotion (25)
  'f29f0b30-9138-4ee7-968f-f03bb7a3319d'::uuid  -- all_products_promotion (100)
)
AND is_active = true;

-- ============================================================================
-- UNIT 0101c: Stuck Subscription Reservation Recovery
-- ============================================================================
DO $$
DECLARE
  v_res public.subscription_coin_reservations;
  v_wallet public.wallets;
  v_owner_id uuid;
BEGIN
  SELECT ur.user_id INTO v_owner_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;

  SELECT * INTO v_res
  FROM public.subscription_coin_reservations
  WHERE id = '7e4308a0-91e8-456d-8aab-fbf6c2e71a93'::uuid
  FOR UPDATE;

  IF v_res.id IS NOT NULL AND v_res.status = 'reserved' THEN
    SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_res.user_id;
    IF coalesce(v_wallet.reserved_balance, 0) <> 0 THEN
      RAISE EXCEPTION 'UNIT_0101C_UNEXPECTED_RESERVED_BALANCE: Expected 0 reserved_balance, got %', v_wallet.reserved_balance;
    END IF;

    PERFORM public.release_coin_reservation(
      v_res.id,
      'Spec 1 Unit 0101c: release expired 2026-11-14 orphan reservation cleanly'
    );

    IF v_owner_id IS NOT NULL THEN
      INSERT INTO public.coin_audit_logs (
        admin_id, action, target_type, target_id, previous_data, new_data, reason
      ) VALUES (
        v_owner_id,
        'spec1_0101c_release_stuck_reservation',
        'subscription_coin_reservations',
        v_res.id::text,
        jsonb_build_object('status', 'reserved', 'coin_amount', v_res.coin_amount, 'wallet_reserved_balance', v_wallet.reserved_balance),
        jsonb_build_object('status', 'released', 'wallet_reserved_balance', 0),
        'Spec 1 Unit 0101c: Safe release of expired 2026-11-14 reservation without disturbing wallet balance'
      );
    END IF;
  END IF;
END $$;

-- ============================================================================
-- UNIT 0101d: Historical Outbox Backlog Isolation & Non-Replay Archive
-- ============================================================================
DO $$
DECLARE
  v_owner_id uuid;
  v_summary jsonb;
  v_cnt int;
BEGIN
  SELECT ur.user_id INTO v_owner_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;

  WITH target_rows AS (
    SELECT id, event_type
    FROM public.coin_event_outbox
    WHERE processed_at IS NULL
    FOR UPDATE
  ),
  agg AS (
    SELECT event_type, count(*)::int AS cnt, array_agg(id) AS ids
    FROM target_rows
    GROUP BY event_type
  )
  SELECT coalesce(jsonb_object_agg(event_type, jsonb_build_object('count', cnt, 'ids', ids)), '{}'::jsonb),
         coalesce(sum(cnt), 0)::int
  INTO v_summary, v_cnt
  FROM agg;

  UPDATE public.coin_event_outbox
  SET processed_at = now(),
      disposition = 'legacy_archived_no_replay',
      last_error = 'Archived pre-Spec-1 historical backlog without stale notification replay'
  WHERE processed_at IS NULL;

  IF v_owner_id IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_owner_id,
      'spec1_0101d_archive_legacy_outbox',
      'coin_event_outbox',
      'legacy_backlog',
      jsonb_build_object('unprocessed_count', v_cnt, 'by_event_type', v_summary),
      jsonb_build_object('disposition', 'legacy_archived_no_replay', 'archived_count', v_cnt),
      'Spec 1 Unit 0101d: Archive historical outbox events cleanly with zero stale notification replay'
    );
  END IF;
END $$;

-- ============================================================================
-- UNIT 0101e: Controlled Auditable Removal of 1,400 Legacy Promotional Coins
-- ============================================================================
DO $$
DECLARE
  r RECORD;
  v_total_bal bigint;
  v_total_res bigint;
  v_purchase_cnt bigint;
  v_tx_id uuid;
  v_owner_id uuid;
BEGIN
  SELECT ur.user_id INTO v_owner_id FROM public.user_roles ur WHERE ur.role = 'admin' LIMIT 1;

  -- Lock all non-zero wallets deterministically
  PERFORM 1 FROM public.wallets WHERE balance > 0 ORDER BY id ASC FOR UPDATE;

  SELECT coalesce(sum(balance), 0), coalesce(sum(reserved_balance), 0)
  INTO v_total_bal, v_total_res
  FROM public.wallets;

  SELECT count(*) INTO v_purchase_cnt
  FROM public.coin_transactions
  WHERE transaction_type IN ('purchase', 'coin_purchase') AND status = 'completed';

  IF v_purchase_cnt > 0 THEN
    RAISE EXCEPTION 'UNIT_0101E_ABORT: Found completed coin purchase transactions; manual treasury audit required before legacy cleanup';
  END IF;

  IF v_total_res <> 0 THEN
    RAISE EXCEPTION 'UNIT_0101E_ABORT: Found non-zero reserved_balance (%) during legacy cleanup', v_total_res;
  END IF;

  IF v_total_bal <> 1400 THEN
    RAISE EXCEPTION 'UNIT_0101E_ABORT: Expected 1400 legacy coins total, found %', v_total_bal;
  END IF;

  FOR r IN
    SELECT w.id AS wallet_id, w.user_id, w.balance
    FROM public.wallets w
    WHERE w.balance > 0
    ORDER BY w.id ASC
  LOOP
    INSERT INTO public.coin_transactions (
      transaction_type,
      user_id,
      amount,
      status,
      idempotency_key,
      reference,
      metadata
    ) VALUES (
      'legacy_cleanup',
      r.user_id,
      r.balance,
      'completed',
      'spec1_legacy_promo_cleanup_' || r.user_id::text,
      'ZTC-SPEC1-CLEANUP-' || upper(substr(r.user_id::text, 1, 8)),
      jsonb_build_object(
        'direction', 'debit',
        'pre_cleanup_balance', r.balance,
        'unit', '0101e',
        'reason', 'Spec 1 Sec 2.2: Controlled removal of pre-launch non-purchased promotional balance'
      )
    ) RETURNING id INTO v_tx_id;

    INSERT INTO public.coin_ledger_entries (
      transaction_id, account_type, wallet_id, user_id, entry_type, amount
    ) VALUES
      (v_tx_id, 'user_wallet', r.wallet_id, r.user_id, 'debit', r.balance),
      (v_tx_id, 'system_promotions', NULL, NULL, 'credit', r.balance);

    UPDATE public.wallets
    SET balance = balance - r.balance,
        updated_at = now()
    WHERE id = r.wallet_id;

    IF v_owner_id IS NOT NULL THEN
      INSERT INTO public.coin_audit_logs (
        admin_id, action, target_type, target_id, previous_data, new_data, reason
      ) VALUES (
        v_owner_id,
        'spec1_0101e_legacy_promo_cleanup',
        'wallets',
        r.wallet_id::text,
        jsonb_build_object('user_id', r.user_id, 'balance', r.balance, 'reserved_balance', 0),
        jsonb_build_object('user_id', r.user_id, 'balance', 0, 'reserved_balance', 0, 'cleanup_tx_id', v_tx_id),
        'Spec 1 Unit 0101e: Remove pre-launch non-purchased promotional balance with double-entry ledger reversal'
      );
    END IF;
  END LOOP;

  -- Post-cleanup assertions
  IF EXISTS (SELECT 1 FROM public.wallets WHERE balance <> 0) THEN
    RAISE EXCEPTION 'UNIT_0101E_POSTCHECK_FAILED: Non-zero wallet balance remains after cleanup';
  END IF;
END $$;

-- ============================================================================
-- UNIT 0101f: Effective-Dated Country Rates & 4 Zero-Bonus Quick Packages
-- ============================================================================
ALTER TABLE public.coin_currency_rates
  DROP CONSTRAINT IF EXISTS coin_rates_country_currency_unique,
  DROP CONSTRAINT IF EXISTS coin_rates_max_check;

ALTER TABLE public.coin_currency_rates
  ALTER COLUMN max_coins_purchase DROP NOT NULL,
  ALTER COLUMN max_coins_purchase DROP DEFAULT;

ALTER TABLE public.coin_currency_rates
  ADD COLUMN IF NOT EXISTS effective_to timestamptz;

ALTER TABLE public.coin_currency_rates
  ADD CONSTRAINT coin_rates_max_check
  CHECK (max_coins_purchase IS NULL OR max_coins_purchase >= min_coins_purchase);

-- Deactivate non-launched countries & remove arbitrary 100k ceiling everywhere
UPDATE public.coin_currency_rates
SET max_coins_purchase = NULL,
    updated_at = now();

UPDATE public.coin_currency_rates
SET is_active = false,
    effective_to = coalesce(effective_to, now()),
    updated_at = now()
WHERE country_code IN ('GB', 'GH', 'KE', 'ZA')
  AND (is_active = true OR effective_to IS NULL);

-- Preserve historical US $0.05 row as superseded; insert effective US $0.10 inactive row
UPDATE public.coin_currency_rates
SET is_active = false,
    effective_to = coalesce(effective_to, now()),
    updated_at = now()
WHERE country_code = 'US'
  AND price_per_coin = 0.0500;

INSERT INTO public.coin_currency_rates (
  country_code, currency_code, currency_symbol, price_per_coin,
  min_coins_purchase, max_coins_purchase, is_active, effective_from, effective_to
)
SELECT 'US', 'USD', '$', 0.1000, 20, NULL, false, now(), NULL
WHERE NOT EXISTS (
  SELECT 1 FROM public.coin_currency_rates
  WHERE country_code = 'US' AND price_per_coin = 0.1000 AND effective_to IS NULL
);

-- Ensure Nigeria NG/NGN ₦50 is the single active rate (min 20, no arbitrary max)
UPDATE public.coin_currency_rates
SET price_per_coin = 50.0000,
    min_coins_purchase = 20,
    max_coins_purchase = NULL,
    is_active = true,
    effective_to = NULL,
    updated_at = now()
WHERE country_code = 'NG' AND currency_code = 'NGN';

DROP INDEX IF EXISTS public.uq_coin_rates_active_country;
CREATE UNIQUE INDEX uq_coin_rates_active_country
  ON public.coin_currency_rates (country_code)
  WHERE is_active = true AND effective_to IS NULL;

-- Approved 4 Quick Packages (0 bonus coins, deactivate old ₦100k Enterprise & bonus packs)
UPDATE public.coin_packages
SET is_active = false,
    is_popular = false,
    updated_at = now()
WHERE id IN (
  'e2222222-2222-4222-8222-222222222222'::uuid,
  'e3333333-3333-4333-8333-333333333333'::uuid,
  'e4444444-4444-4444-8444-444444444444'::uuid
);

UPDATE public.coin_packages
SET title = '100 Coins Pack',
    coin_amount = 100,
    bonus_coins = 0,
    price_amount = 5000.00,
    badge_text = NULL,
    is_popular = false,
    is_active = true,
    sort_order = 2,
    updated_at = now()
WHERE id = 'e1111111-1111-4111-8111-111111111111'::uuid;

INSERT INTO public.coin_packages (id, title, coin_amount, bonus_coins, currency_code, price_amount, badge_text, is_popular, is_active, sort_order)
VALUES
  ('e5555555-5555-4555-8555-555555555555'::uuid, 'Minimum Pack', 20, 0, 'NGN', 1000.00, NULL, false, true, 1),
  ('e6666666-6666-4666-8666-666666666666'::uuid, 'Growth 300 Pack', 300, 0, 'NGN', 15000.00, 'Popular', true, true, 3),
  ('e7777777-7777-4777-8777-777777777777'::uuid, 'Scale 700 Pack', 700, 0, 'NGN', 35000.00, 'Best Value', false, true, 4)
ON CONFLICT (id) DO UPDATE
SET title = EXCLUDED.title,
    coin_amount = EXCLUDED.coin_amount,
    bonus_coins = 0,
    currency_code = EXCLUDED.currency_code,
    price_amount = EXCLUDED.price_amount,
    badge_text = EXCLUDED.badge_text,
    is_popular = EXCLUDED.is_popular,
    is_active = true,
    sort_order = EXCLUDED.sort_order,
    updated_at = now();

-- ============================================================================
-- UNIT 0101g: Protect Historical Cancelled Demo Orders & Safe P0-4 Wallet Helper
-- ============================================================================
CREATE OR REPLACE FUNCTION public.guard_coin_purchase_order_immutability()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'ORDER_DELETE_FORBIDDEN: Coin purchase orders are permanent audit records';
  END IF;
  IF OLD.status = 'cancelled' THEN
    RAISE EXCEPTION 'CANCELLED_ORDER_IMMUTABLE: Historical or cancelled purchase orders cannot be modified, reactivated, credited, or refunded';
  END IF;
  IF OLD.status = 'completed' AND NEW.status IS DISTINCT FROM 'completed' THEN
    RAISE EXCEPTION 'COMPLETED_ORDER_IMMUTABLE: Completed purchase order status cannot change';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_guard_coin_purchase_order_immutability ON public.coin_purchase_orders;
CREATE TRIGGER trg_guard_coin_purchase_order_immutability
BEFORE UPDATE OR DELETE ON public.coin_purchase_orders
FOR EACH ROW
EXECUTE FUNCTION public.guard_coin_purchase_order_immutability();

-- P0-4 Fix (Strictly AFTER legacy referral rules disabled and failed row frozen)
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
    coalesce(auth.role(), '') = 'service_role'
    OR current_user IN ('postgres', 'supabase_admin')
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

REVOKE ALL ON FUNCTION public.get_or_create_wallet(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_or_create_wallet(uuid) TO authenticated, service_role;

INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261217030100', '0101_spec1_isolated_legacy_cleanup')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
