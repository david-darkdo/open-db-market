-- ============================================================
-- Zitro Market — Final Economy Activation (0123)
-- Extract internal.debit_coins_core (not exposed to PostgREST, revoked from
-- PUBLIC/anon/authenticated) so public.debit_coins stays strictly locked
-- while SECURITY DEFINER record_qualifying_promotion_click can bill qualifying
-- visitor/anon clicks via atomic FIFO lot deduction & double-entry ledger.
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0122)
-- ============================================================

CREATE SCHEMA IF NOT EXISTS internal;
REVOKE ALL ON SCHEMA internal FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION internal.debit_coins_core(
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
SET search_path TO 'public', 'pg_temp'
AS $function$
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
$function$;

REVOKE ALL ON FUNCTION internal.debit_coins_core(uuid, bigint, text, text, text, jsonb, text) FROM PUBLIC, anon, authenticated;

-- public.debit_coins keeps exact strict caller authorization, delegating core debit to internal.debit_coins_core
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
SET search_path TO 'public', 'pg_temp'
AS $function$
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

  RETURN internal.debit_coins_core(p_user_id, p_amount, p_type, p_idempotency_key, p_reference, p_metadata, p_dest_account);
END;
$function$;

-- record_qualifying_promotion_click validates bot/owner/dedupe/budget then invokes internal.debit_coins_core
CREATE OR REPLACE FUNCTION public.record_qualifying_promotion_click(
  p_listing_id uuid,
  p_session_id text,
  p_click_kind text DEFAULT 'card_click',
  p_idempotency_key text DEFAULT NULL,
  p_is_bot boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_promo public.listing_promotions;
  v_seller public.sellers;
  v_wallet public.wallets;
  v_tx public.coin_transactions;
  v_event public.promotion_click_events;
  v_clean_session text := nullif(btrim(coalesce(p_session_id, '')), '');
  v_idem text := nullif(btrim(coalesce(p_idempotency_key, '')), '');
  v_spendable bigint;
  v_next_spent integer;
  v_exhausted boolean := false;
  v_prev_quota_ctx text := coalesce(nullif(current_setting('app.in_quota_reconciliation', true), ''), 'false');
BEGIN
  IF p_listing_id IS NULL THEN
    RETURN jsonb_build_object('charged', false, 'status', 'no_listing');
  END IF;

  IF v_idem IS NOT NULL THEN
    SELECT * INTO v_event FROM public.promotion_click_events WHERE idempotency_key = v_idem;
    IF v_event.id IS NOT NULL THEN
      RETURN jsonb_build_object(
        'charged', (v_event.status = 'charged'),
        'status', 'deduped',
        'coins_charged', v_event.coins_charged,
        'event_id', v_event.id,
        'idempotent_replay', true
      );
    END IF;
  END IF;

  SELECT * INTO v_promo
  FROM public.listing_promotions
  WHERE listing_id = p_listing_id AND status = 'active'
  ORDER BY updated_at DESC
  LIMIT 1
  FOR UPDATE;

  IF v_promo.id IS NULL THEN
    RETURN jsonb_build_object('charged', false, 'status', 'no_active_promotion');
  END IF;

  SELECT * INTO v_seller FROM public.sellers WHERE id = v_promo.seller_id;

  IF coalesce(p_is_bot, false) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'bot_filtered', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'bot_filtered', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_actor IS NOT NULL AND v_seller.owner_id = v_actor THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'owner_excluded', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'owner_excluded', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_clean_session IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.promotion_click_events e
    WHERE e.promotion_id = v_promo.id
      AND e.session_id = v_clean_session
      AND e.status = 'charged'
      AND e.created_at >= now() - interval '30 minutes'
  ) THEN
    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'deduped', v_idem
    ) RETURNING * INTO v_event;
    RETURN jsonb_build_object('charged', false, 'status', 'deduped', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_promo.spent_coins + v_promo.click_coin_cost > v_promo.budget_coins THEN
    UPDATE public.listing_promotions
    SET status = 'exhausted', exhausted_at = now(), updated_at = now()
    WHERE id = v_promo.id;

    BEGIN
      PERFORM set_config('app.in_quota_reconciliation', 'true', true);
      UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      RAISE;
    END;
    PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);

    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'budget_exhausted', v_idem
    ) RETURNING * INTO v_event;

    RETURN jsonb_build_object('charged', false, 'status', 'budget_exhausted', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  SELECT * INTO v_wallet FROM public.wallets WHERE user_id = v_promo.user_id FOR UPDATE;
  v_spendable := coalesce(v_wallet.balance, 0) - coalesce(v_wallet.reserved_balance, 0);
  IF v_wallet.id IS NULL OR v_wallet.status <> 'active' OR v_spendable < v_promo.click_coin_cost THEN
    UPDATE public.listing_promotions SET status = 'paused', paused_at = now(), updated_at = now() WHERE id = v_promo.id;

    BEGIN
      PERFORM set_config('app.in_quota_reconciliation', 'true', true);
      UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      RAISE;
    END;
    PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);

    INSERT INTO public.promotion_click_events (
      promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, idempotency_key
    ) VALUES (
      v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, 0, 'insufficient_balance', v_idem
    ) RETURNING * INTO v_event;

    RETURN jsonb_build_object('charged', false, 'status', 'insufficient_balance', 'coins_charged', 0, 'event_id', v_event.id);
  END IF;

  IF v_idem IS NULL THEN
    v_idem := 'promo_clk_' || v_promo.id::text || '_' || coalesce(v_clean_session, gen_random_uuid()::text) || '_' || floor(extract(epoch FROM now()))::text;
  END IF;

  v_tx := internal.debit_coins_core(
    v_promo.user_id,
    v_promo.click_coin_cost,
    'promotion_spend',
    v_idem,
    'Listing Promotion Click: Step ' || v_promo.tuner_step_order::text,
    jsonb_build_object(
      'promotion_id', v_promo.id,
      'listing_id', p_listing_id,
      'tier_code', v_promo.tier_code,
      'click_kind', coalesce(p_click_kind, 'card_click'),
      'session_id', v_clean_session
    ),
    'system_revenue'
  );

  v_next_spent := v_promo.spent_coins + v_promo.click_coin_cost;
  v_exhausted := (v_next_spent + v_promo.click_coin_cost > v_promo.budget_coins);

  UPDATE public.listing_promotions
  SET spent_coins = v_next_spent,
      clicks_charged_count = clicks_charged_count + 1,
      status = CASE WHEN v_exhausted THEN 'exhausted' ELSE 'active' END,
      exhausted_at = CASE WHEN v_exhausted THEN now() ELSE NULL END,
      updated_at = now()
  WHERE id = v_promo.id;

  IF v_exhausted THEN
    BEGIN
      PERFORM set_config('app.in_quota_reconciliation', 'true', true);
      UPDATE public.listings SET is_promoted = false, active_promotion_id = NULL, promotion_tier_step = NULL WHERE id = p_listing_id;
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
    EXCEPTION WHEN OTHERS THEN
      PERFORM set_config('app.in_quota_reconciliation', v_prev_quota_ctx, true);
      RAISE;
    END;
    PERFORM public.reconcile_seller_quota_states(v_promo.seller_id);
  END IF;

  INSERT INTO public.promotion_click_events (
    promotion_id, seller_id, item_kind, listing_id, actor_user_id, session_id, click_kind, click_coin_cost, coins_charged, status, coin_transaction_id, idempotency_key
  ) VALUES (
    v_promo.id, v_promo.seller_id, 'product', p_listing_id, v_actor, v_clean_session, coalesce(p_click_kind, 'card_click'), v_promo.click_coin_cost, v_promo.click_coin_cost, 'charged', v_tx.id, v_idem
  ) RETURNING * INTO v_event;

  RETURN jsonb_build_object(
    'charged', true,
    'status', 'charged',
    'coins_charged', v_promo.click_coin_cost,
    'transaction_id', v_tx.id,
    'event_id', v_event.id,
    'remaining_budget', greatest(0, v_promo.budget_coins - v_next_spent),
    'promotion_exhausted', v_exhausted
  );
END;
$function$;
