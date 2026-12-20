-- ============================================================
-- Zitro Market — Two-Step Coin Checkout Customer Notification
-- Migration 0117:
--   Emit a customer-facing 'coin_purchase_processing' notification
--   when payment receipt proof is submitted via submit_coin_purchase_proof.
-- Forward-only migration against rfpctudoprcavdgovqyf (baseline 0116)
-- ============================================================

CREATE OR REPLACE FUNCTION public.submit_coin_purchase_proof(
  p_order_id uuid,
  p_proof_media_id uuid,
  p_customer_narration text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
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

  -- Customer-facing processing notification (not credited/final yet — bank verification in process)
  PERFORM public.emit_user_notification(
    v_user_id,
    'coin_purchase_processing',
    'zitro',
    'Payment checkout in progress: ' || v_order.payment_reference,
    'We received your payment receipt for ' || v_order.total_coins::text || ' Zitro Coins (' || v_order.currency_code || ' ' || round(v_order.price_amount, 2)::text || '). Your payment is now processing and coins will be credited once verified.',
    v_user_id,
    'coin_purchase_order',
    v_order.id,
    NULL,
    NULL,
    NULL,
    '/activity?section=orders',
    true,
    jsonb_build_object(
      'order_id', v_order.id,
      'payment_reference', v_order.payment_reference,
      'total_coins', v_order.total_coins,
      'price_amount', v_order.price_amount,
      'currency_code', v_order.currency_code,
      'status', v_order.status
    ),
    'notif_proof_cust_' || v_order.id::text
  );

  -- Staff payment reviewer queue notification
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
$function$;
