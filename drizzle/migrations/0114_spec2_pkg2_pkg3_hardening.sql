-- ============================================================
-- Zitro Market — Spec 2 Package 2 + 3 Hardening
-- Migration 0114:
--   1. Expose actual historical/expired coin visibility in get_wallet_summary
--   2. Enforce NO automatic expiry in admin_set_keep_showroom_active
--   3. Add owner-only admin_list_sellers_for_protection audit & selection RPC
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0113)
-- ============================================================

CREATE OR REPLACE FUNCTION public.get_wallet_summary(p_user_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_wallet public.wallets;
  v_purchased bigint := 0;
  v_earned bigint := 0;
  v_received bigint := 0;
  v_spent bigint := 0;
  v_lot_purchased_spendable bigint := 0;
  v_lot_free_spendable bigint := 0;
  v_expired_lot_coins bigint := 0;
  v_expired_tx_coins bigint := 0;
  v_expired_coins bigint := 0;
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
      'billing_country_code', null,
      'billing_country_confirmed_at', null,
      'balance', 0,
      'reserved_balance', 0,
      'spendable_balance', 0,
      'purchased_balance', 0,
      'free_balance', 0,
      'expired_coins', 0,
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
    coalesce(sum(remaining_coins - reserved_coins) FILTER (WHERE is_purchased = false AND expires_at > now()), 0),
    coalesce(sum(remaining_coins) FILTER (WHERE is_purchased = false AND expires_at <= now()), 0)
  INTO v_lot_purchased_spendable, v_lot_free_spendable, v_expired_lot_coins
  FROM public.coin_lots
  WHERE wallet_id = v_wallet.id AND remaining_coins > 0;

  SELECT coalesce(sum(amount), 0) INTO v_expired_tx_coins
  FROM public.coin_transactions
  WHERE user_id = p_user_id AND transaction_type = 'coin_expiry' AND status = 'completed';

  v_expired_coins := greatest(coalesce(v_expired_lot_coins, 0), coalesce(v_expired_tx_coins, 0));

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
    'billing_country_confirmed_at', v_wallet.billing_country_confirmed_at,
    'purchase_hold', v_wallet.purchase_hold,
    'purchase_hold_reason', v_wallet.purchase_hold_reason,
    'balance', v_wallet.balance,
    'reserved_balance', v_wallet.reserved_balance,
    'spendable_balance', (v_wallet.balance - v_wallet.reserved_balance),
    'purchased_balance', v_lot_purchased_spendable,
    'free_balance', v_lot_free_spendable,
    'expired_coins', v_expired_coins,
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
$function$;

-- Hardening: Keep Showroom Active remains indefinite (keep_showroom_active_until = NULL) unless explicitly passed,
-- never auto-computed from standard_duration_days, and survives entitlement recalculation until Owner explicitly disables.
CREATE OR REPLACE FUNCTION public.admin_set_keep_showroom_active(
  p_seller_id uuid,
  p_enabled boolean,
  p_plan_id uuid DEFAULT NULL,
  p_until timestamptz DEFAULT NULL,
  p_standard_price numeric DEFAULT NULL,
  p_standard_duration_days integer DEFAULT NULL,
  p_reason text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_owner_id uuid := auth.uid();
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_seller public.sellers;
  v_prev jsonb;
  v_new jsonb;
  v_plan_mode text;
  v_explicit_until timestamptz := p_until;
  v_actor_id uuid;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can manage Keep Showroom Active protection';
  END IF;

  IF p_seller_id IS NULL THEN
    RAISE EXCEPTION 'SELLER_ID_REQUIRED';
  END IF;

  IF v_reason IS NULL OR char_length(v_reason) < 5 THEN
    RAISE EXCEPTION 'AUDIT_REASON_REQUIRED: Provide an explicit audit reason (>=5 chars)';
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = p_seller_id FOR UPDATE;
  IF v_seller.id IS NULL THEN
    RAISE EXCEPTION 'SELLER_NOT_FOUND';
  END IF;

  IF p_plan_id IS NOT NULL THEN
    SELECT target_mode::text INTO v_plan_mode FROM public.plans WHERE id = p_plan_id;
    IF v_plan_mode IS NULL THEN
      RAISE EXCEPTION 'PLAN_NOT_FOUND';
    END IF;
    IF v_plan_mode <> v_seller.mode::text THEN
      RAISE EXCEPTION 'PLAN_MODE_MISMATCH: Selected plan mode (%) does not match seller mode (%)', v_plan_mode, v_seller.mode::text;
    END IF;
  END IF;

  v_actor_id := coalesce(
    v_owner_id,
    (SELECT g.user_id FROM public.staff_role_grants g WHERE g.role = 'owner' AND g.is_active = true LIMIT 1),
    (SELECT user_id FROM public.user_roles WHERE role = 'admin' LIMIT 1)
  );

  v_prev := jsonb_build_object(
    'keep_showroom_active', v_seller.keep_showroom_active,
    'keep_showroom_active_until', v_seller.keep_showroom_active_until,
    'keep_showroom_active_plan_id', v_seller.keep_showroom_active_plan_id,
    'keep_showroom_active_standard_price', v_seller.keep_showroom_active_standard_price,
    'keep_showroom_active_standard_duration_days', v_seller.keep_showroom_active_standard_duration_days,
    'keep_showroom_active_reason', v_seller.keep_showroom_active_reason
  );

  UPDATE public.sellers
  SET keep_showroom_active = coalesce(p_enabled, false),
      -- Keep protection permanent until explicitly disabled by Owner (p_until stays NULL by default)
      keep_showroom_active_until = CASE WHEN coalesce(p_enabled, false) THEN v_explicit_until ELSE NULL END,
      keep_showroom_active_plan_id = CASE WHEN coalesce(p_enabled, false) THEN coalesce(p_plan_id, v_seller.keep_showroom_active_plan_id, v_seller.plan_id) ELSE NULL END,
      keep_showroom_active_standard_price = CASE WHEN coalesce(p_enabled, false) THEN p_standard_price ELSE NULL END,
      keep_showroom_active_standard_duration_days = CASE WHEN coalesce(p_enabled, false) THEN p_standard_duration_days ELSE NULL END,
      keep_showroom_active_reason = v_reason,
      keep_showroom_active_updated_by = v_actor_id,
      keep_showroom_active_updated_at = now(),
      updated_at = now()
  WHERE id = p_seller_id
  RETURNING * INTO v_seller;

  v_new := jsonb_build_object(
    'keep_showroom_active', v_seller.keep_showroom_active,
    'keep_showroom_active_until', v_seller.keep_showroom_active_until,
    'keep_showroom_active_plan_id', v_seller.keep_showroom_active_plan_id,
    'keep_showroom_active_standard_price', v_seller.keep_showroom_active_standard_price,
    'keep_showroom_active_standard_duration_days', v_seller.keep_showroom_active_standard_duration_days,
    'keep_showroom_active_reason', v_seller.keep_showroom_active_reason
  );

  IF v_actor_id IS NOT NULL THEN
    INSERT INTO public.coin_audit_logs (
      admin_id, action, target_type, target_id, previous_data, new_data, reason
    ) VALUES (
      v_actor_id,
      CASE WHEN coalesce(p_enabled, false) THEN 'enable_keep_showroom_active' ELSE 'disable_keep_showroom_active' END,
      'sellers',
      p_seller_id::text,
      v_prev,
      v_new,
      v_reason
    );
  END IF;

  INSERT INTO public.audit_log (actor_id, action, entity_type, entity_id, details)
  VALUES (
    coalesce(v_actor_id, v_seller.owner_id),
    CASE WHEN coalesce(p_enabled, false) THEN 'keep_showroom_active_enabled' ELSE 'keep_showroom_active_disabled' END,
    'seller',
    p_seller_id,
    jsonb_build_object(
      'seller_id', p_seller_id,
      'user_id', v_seller.owner_id,
      'previous', v_prev,
      'new', v_new,
      'reason', v_reason
    )
  );

  RETURN jsonb_build_object(
    'success', true,
    'seller_id', p_seller_id,
    'keep_showroom_active', v_seller.keep_showroom_active,
    'keep_showroom_active_until', v_seller.keep_showroom_active_until,
    'keep_showroom_active_plan_id', v_seller.keep_showroom_active_plan_id,
    'keep_showroom_active_updated_by', v_seller.keep_showroom_active_updated_by,
    'keep_showroom_active_updated_at', v_seller.keep_showroom_active_updated_at,
    'effective_max_listings', public.seller_entitlement(p_seller_id, CASE WHEN v_seller.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END)
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_set_keep_showroom_active(uuid, boolean, uuid, timestamptz, numeric, integer, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_set_keep_showroom_active(uuid, boolean, uuid, timestamptz, numeric, integer, text) TO authenticated;

-- Owner-only seller protection review query: allows Owner to audit all existing sellers & showrooms before applying protection
CREATE OR REPLACE FUNCTION public.admin_list_sellers_for_protection()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' AND NOT public.is_owner() THEN
    RAISE EXCEPTION 'OWNER_REQUIRED: Only the platform owner can review sellers for showroom protection';
  END IF;

  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'seller_id', s.id,
      'owner_id', s.owner_id,
      'email', u.email,
      'storefront_name', st.display_name,
      'storefront_slug', st.slug,
      'mode', s.mode,
      'status', s.status,
      'country_code', s.country_code,
      'base_plan_id', s.plan_id,
      'base_plan_name', pl.name,
      'products_total', (SELECT count(*)::int FROM public.listings l WHERE l.seller_id = s.id),
      'products_published', (SELECT count(*)::int FROM public.listings l WHERE l.seller_id = s.id AND l.status = 'published'),
      'services_total', (SELECT count(*)::int FROM public.services sv WHERE sv.seller_id = s.id),
      'services_published', (SELECT count(*)::int FROM public.services sv WHERE sv.seller_id = s.id AND sv.status = 'published'),
      'latest_subscription_status', (SELECT ss.status FROM public.seller_subscriptions ss WHERE ss.seller_id = s.id ORDER BY ss.created_at DESC LIMIT 1),
      'latest_subscription_plan', (SELECT p2.name FROM public.seller_subscriptions ss JOIN public.plans p2 ON p2.id = ss.plan_id WHERE ss.seller_id = s.id ORDER BY ss.created_at DESC LIMIT 1),
      'latest_subscription_expires_at', (SELECT ss.expires_at FROM public.seller_subscriptions ss WHERE ss.seller_id = s.id ORDER BY ss.created_at DESC LIMIT 1),
      'keep_showroom_active', s.keep_showroom_active,
      'keep_showroom_active_until', s.keep_showroom_active_until,
      'keep_showroom_active_reason', s.keep_showroom_active_reason,
      'keep_showroom_active_updated_at', s.keep_showroom_active_updated_at,
      'effective_quota', public.seller_entitlement(s.id, CASE WHEN s.mode = 'service' THEN 'max_active_services' ELSE 'max_active_listings' END)
    ) ORDER BY s.keep_showroom_active DESC, (SELECT count(*) FROM public.listings l WHERE l.seller_id = s.id) DESC, st.display_name ASC)
    FROM public.sellers s
    LEFT JOIN auth.users u ON u.id = s.owner_id
    LEFT JOIN public.storefronts st ON st.seller_id = s.id
    LEFT JOIN public.plans pl ON pl.id = s.plan_id
  ), '[]'::jsonb);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_list_sellers_for_protection() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_list_sellers_for_protection() TO authenticated;
