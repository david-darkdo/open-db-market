-- Migration 0108: Specification 1 Closure — Order Review Queue RPC, Staff Proof Alerts, Strict RBAC Isolation & Cron Fix
-- Authoritative ledger version: 20261218190000
-- Demonstrated defects resolved:
--   1. PostgREST HTTP 400 in adminFetchCoinOrders() (`profiles.email` does not exist) + `profiles` RLS blocking reviewer customer lookup:
--      provide `admin_list_coin_purchase_orders(text)` SECURITY DEFINER RPC joining customer identity, wallet type, package, and media metadata.
--   2. Strict RBAC separation: keep `payment_reviewer` scoped to Orders & Bank Verification only (not `is_support_reader()` overview/ledger/reconcile).
--   3. Emit immediate `coin_purchase_proof_submitted` notification to active `owner` and `payment_reviewer` staff inside `submit_coin_purchase_proof`.
--   4. Fix failing `pg_cron` job `zitro-release-expired-coin-reservations` (`release_expired_coin_reservations()` checking `auth.role() <> 'service_role'` without `_is_trusted_backend()`).
--   5. Harden `spend_coins_for_activity` to use `public._is_trusted_backend()` and align `admin_reconcile_all_wallets` / read-only RLS policies for `support`.

-- 1. Strict separation between `payment_reviewer` (orders-only) and `support` (read-only operations/audit/reconciliation)
CREATE OR REPLACE FUNCTION public.is_support_reader()
RETURNS boolean
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT public.is_owner()
      OR EXISTS (
        SELECT 1 FROM public.staff_role_grants g
        WHERE g.user_id = auth.uid() AND g.role = 'support' AND g.is_active = true
      );
$$;

REVOKE ALL ON FUNCTION public.is_support_reader() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_support_reader() TO authenticated, service_role;

-- 2. Operational Purchase Order Queue RPC for Owner, Payment Reviewer, and Support
CREATE OR REPLACE FUNCTION public.admin_list_coin_purchase_orders(
  p_status text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_status text := nullif(btrim(coalesce(p_status, '')), '');
BEGIN
  IF NOT public._is_trusted_backend()
     AND NOT public.is_payment_reviewer()
     AND NOT public.is_support_reader() THEN
    RAISE EXCEPTION 'FORBIDDEN: Authorized coin operations staff role required';
  END IF;

  RETURN coalesce((
    SELECT jsonb_agg(row_data ORDER BY sort_priority ASC, sort_ts DESC)
    FROM (
      SELECT
        CASE
          WHEN o.status IN ('proof_submitted', 'under_review', 'processing', 'awaiting_second_review') THEN 0
          WHEN coalesce(o.discrepancy_review_required, false) AND coalesce(o.discrepancy_status, 'none') = 'flagged' THEN 1
          WHEN o.status = 'pending' THEN 2
          ELSE 3
        END AS sort_priority,
        coalesce(o.proof_submitted_at, o.created_at) AS sort_ts,
        to_jsonb(o) || jsonb_build_object(
          'customer_narration', coalesce(nullif(btrim(o.metadata->>'customer_narration'), ''), o.verification_notes),
          'coin_packages', CASE WHEN pkg.id IS NOT NULL THEN jsonb_build_object(
            'id', pkg.id,
            'title', pkg.title,
            'coin_amount', pkg.coin_amount,
            'bonus_coins', pkg.bonus_coins,
            'currency_code', pkg.currency_code,
            'price_amount', pkg.price_amount
          ) ELSE NULL END,
          'media_assets', CASE WHEN m.id IS NOT NULL THEN jsonb_build_object(
            'id', m.id,
            'provider', m.provider,
            'storage_path', m.storage_path,
            'cloudinary_public_id', m.cloudinary_public_id,
            'resource_type', m.resource_type,
            'delivery_type', m.delivery_type
          ) ELSE NULL END,
          'profiles', jsonb_build_object(
            'display_name', coalesce(nullif(btrim(sf.display_name), ''), nullif(btrim(p.display_name), ''), 'Zitro User'),
            'account_name', nullif(btrim(p.display_name), ''),
            'store_name', nullif(btrim(sf.display_name), ''),
            'email', u.email,
            'phone', p.phone,
            'wallet_type', w.wallet_type
          )
        ) AS row_data
      FROM public.coin_purchase_orders o
      LEFT JOIN public.coin_packages pkg ON pkg.id = o.package_id
      LEFT JOIN public.media_assets m ON m.id = o.proof_media_id
      LEFT JOIN public.profiles p ON p.id = o.user_id
      LEFT JOIN auth.users u ON u.id = o.user_id
      LEFT JOIN public.wallets w ON w.id = o.wallet_id
      LEFT JOIN public.sellers s ON s.id = w.seller_id
      LEFT JOIN public.storefronts sf ON sf.seller_id = s.id
      WHERE v_status IS NULL OR v_status = 'all' OR o.status = v_status
    ) sub
  ), '[]'::jsonb);
END;
$$;

REVOKE ALL ON FUNCTION public.admin_list_coin_purchase_orders(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_coin_purchase_orders(text) TO authenticated, service_role;

-- 3. Align RLS policies cleanly with Owner / Payment Reviewer / Support RBAC
DROP POLICY IF EXISTS "Users can view own purchase orders" ON public.coin_purchase_orders;
CREATE POLICY "Users can view own purchase orders" ON public.coin_purchase_orders
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR public.is_payment_reviewer() OR public.is_support_reader());

DROP POLICY IF EXISTS "media visible" ON public.media_assets;
CREATE POLICY "media visible" ON public.media_assets
  FOR SELECT TO anon, authenticated
  USING (
    media_is_public(storage_path)
    OR (owner_user_id = auth.uid())
    OR ((seller_id IS NOT NULL) AND owns_seller(seller_id))
    OR is_admin()
    OR public.is_payment_reviewer()
    OR public.is_support_reader()
  );

DROP POLICY IF EXISTS "Users can view own wallet" ON public.wallets;
CREATE POLICY "Users can view own wallet" ON public.wallets
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR public.is_support_reader());

DROP POLICY IF EXISTS "Users can view own transactions" ON public.coin_transactions;
CREATE POLICY "Users can view own transactions" ON public.coin_transactions
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR auth.uid() = beneficiary_user_id OR public.is_support_reader());

DROP POLICY IF EXISTS "Users can view own ledger entries" ON public.coin_ledger_entries;
CREATE POLICY "Users can view own ledger entries" ON public.coin_ledger_entries
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR public.is_support_reader());

DROP POLICY IF EXISTS "Users can view own subscription reservations" ON public.subscription_coin_reservations;
CREATE POLICY "Users can view own subscription reservations" ON public.subscription_coin_reservations
  FOR SELECT TO authenticated
  USING (auth.uid() = user_id OR public.is_support_reader());

-- 4. Allow Support / Owner to run global ledger reconciliation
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
  IF NOT public._is_trusted_backend() AND NOT public.is_support_reader() THEN
    RAISE EXCEPTION 'FORBIDDEN: Support or Owner authorization required for system ledger reconciliation';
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

REVOKE ALL ON FUNCTION public.admin_reconcile_all_wallets() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reconcile_all_wallets() TO authenticated, service_role;

-- 5. Fix failing pg_cron worker `release_expired_coin_reservations()`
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
  IF NOT public._is_trusted_backend() AND NOT public.is_owner() THEN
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
    FOR UPDATE SKIP LOCKED
  LOOP
    PERFORM public.release_coin_reservation(r.id, 'expired_reservation_cron');
    v_count := v_count + 1;
  END LOOP;

  RETURN jsonb_build_object('success', true, 'released_count', v_count, 'swept_at', now());
END;
$$;

REVOKE ALL ON FUNCTION public.release_expired_coin_reservations() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.release_expired_coin_reservations() TO service_role;

-- 6. Harden spend_coins_for_activity with _is_trusted_backend()
CREATE OR REPLACE FUNCTION public.spend_coins_for_activity(
  p_user_id uuid,
  p_activity_key text,
  p_target_id uuid DEFAULT NULL::uuid,
  p_metadata jsonb DEFAULT '{}'::jsonb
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
  SELECT * INTO v_rule
  FROM public.coin_activity_rules
  WHERE activity_key = p_activity_key AND rule_kind = 'cost' AND is_active = true;

  IF v_rule.id IS NULL THEN
    RAISE EXCEPTION 'ACTIVITY_RULE_NOT_FOUND: Cost rule % is invalid or inactive', p_activity_key;
  END IF;

  IF coalesce(auth.role(), 'anon') = 'anon'
     OR (auth.uid() IS NULL AND NOT public._is_trusted_backend()) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous users cannot spend coins';
  END IF;

  IF NOT public._is_trusted_backend() AND NOT public.is_owner() THEN
    IF auth.uid() IS NULL OR auth.uid() <> p_user_id THEN
      RAISE EXCEPTION 'ACCESS_DENIED: You cannot spend coins on behalf of another user';
    END IF;
  END IF;

  v_idempotency := 'act_' || p_user_id::text || '_' || p_activity_key || '_' || coalesce(p_target_id::text, 'gen') || '_' || to_char(now(), 'YYYYMMDDHH24MI');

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

REVOKE ALL ON FUNCTION public.spend_coins_for_activity(uuid, text, uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.spend_coins_for_activity(uuid, text, uuid, jsonb) TO authenticated, service_role;

-- 7. Emit immediate staff notifications when a customer submits coin purchase proof
CREATE OR REPLACE FUNCTION public.submit_coin_purchase_proof(
  p_order_id uuid,
  p_proof_media_id uuid,
  p_customer_narration text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_user_id uuid := auth.uid();
  v_order public.coin_purchase_orders;
  v_media public.media_assets;
  v_rejected_7d int := 0;
  v_staff RECORD;
BEGIN
  IF v_user_id IS NULL OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_order FROM public.coin_purchase_orders WHERE id = p_order_id FOR UPDATE;
  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.user_id <> v_user_id THEN
    RAISE EXCEPTION 'ACCESS_DENIED: You cannot submit payment proof for another user''s order';
  END IF;

  IF v_order.status <> 'pending' THEN
    RAISE EXCEPTION 'ORDER_NOT_PENDING: Cannot submit proof for order in % status', v_order.status;
  END IF;

  IF v_order.rate_locked_until IS NOT NULL AND v_order.rate_locked_until < now() THEN
    UPDATE public.coin_purchase_orders SET status = 'expired', updated_at = now() WHERE id = v_order.id;
    RAISE EXCEPTION 'ORDER_EXPIRED: Your 24-hour rate lock expired before proof upload. Please create a fresh order.';
  END IF;

  SELECT count(*) INTO v_rejected_7d
  FROM public.coin_purchase_orders
  WHERE user_id = v_user_id
    AND status = 'rejected'
    AND coalesce(rejected_at, updated_at, created_at) >= now() - interval '7 days';

  IF v_rejected_7d >= 3 THEN
    RAISE EXCEPTION 'PURCHASE_HOLD: Too many rejected payment proofs in the past 7 days. Manual compliance review required.';
  END IF;

  SELECT * INTO v_media FROM public.media_assets WHERE id = p_proof_media_id;
  IF v_media.id IS NULL THEN
    RAISE EXCEPTION 'MEDIA_ASSET_NOT_FOUND: The uploaded receipt image could not be verified';
  END IF;

  IF v_media.owner_user_id IS DISTINCT FROM v_user_id
     AND NOT (v_media.seller_id IS NOT NULL AND public.owns_seller(v_media.seller_id)) THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Receipt image does not belong to your account';
  END IF;

  UPDATE public.coin_purchase_orders
  SET proof_media_id = p_proof_media_id,
      status = 'proof_submitted',
      proof_submitted_at = now(),
      verification_notes = nullif(btrim(coalesce(p_customer_narration, '')), ''),
      metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object(
        'customer_narration', nullif(btrim(coalesce(p_customer_narration, '')), ''),
        'proof_submitted_at', now()
      ),
      updated_at = now()
  WHERE id = v_order.id
  RETURNING * INTO v_order;

  FOR v_staff IN
    SELECT DISTINCT g.user_id
    FROM public.staff_role_grants g
    WHERE g.is_active = true AND g.role IN ('owner', 'payment_reviewer')
  LOOP
    PERFORM public.emit_user_notification(
      v_staff.user_id,
      'coin_purchase_proof_submitted',
      'zitro',
      'Coin payment proof submitted: ' || v_order.payment_reference,
      'Order ' || v_order.payment_reference || ' (' || v_order.total_coins::text || ' coins · ' || v_order.currency_code || ' ' || round(v_order.price_amount, 2)::text || ') is ready for bank verification.',
      v_user_id,
      'coin_purchase_order',
      v_order.id,
      NULL,
      NULL,
      NULL,
      '/admin/coins?tab=orders',
      false,
      jsonb_build_object(
        'order_id', v_order.id,
        'payment_reference', v_order.payment_reference,
        'total_coins', v_order.total_coins,
        'price_amount', v_order.price_amount,
        'currency_code', v_order.currency_code
      ),
      'notif_proof_sub_' || v_order.id::text || '_' || v_staff.user_id::text
    );
  END LOOP;

  RETURN jsonb_build_object(
    'success', true,
    'order_id', v_order.id,
    'status', v_order.status,
    'payment_reference', v_order.payment_reference
  );
END;
$$;

REVOKE ALL ON FUNCTION public.submit_coin_purchase_proof(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_coin_purchase_proof(uuid, uuid, text) TO authenticated, service_role;

INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261218190000', '0108_spec1_closure_proof_queue_and_cron_fix')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
