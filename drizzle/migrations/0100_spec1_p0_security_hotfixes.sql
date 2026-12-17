-- Migration 0100: Specification 1 — P0 Security Hotfixes & Media Receipt Support
-- Authoritative ledger version: 20261217030000
-- Scope:
--   1. Lock payment_submissions UPDATE/INSERT against client tampering (P0-1)
--   2. Restrict reconcile_wallet(uuid) to owner, admin, or service_role (P0-2)
--   3. Expand coin_purchase_orders status check & repair submit_coin_purchase_proof (P0-3)
--   4. Support personal-account & business-account receipt uploads safely in media_assets
--   5. Revoke authenticated EXECUTE on internal cron/worker RPCs

-- 1. P0-1: Protect public.payment_submissions from direct client status/amount manipulation
DROP POLICY IF EXISTS "owner updates pending submission" ON public.payment_submissions;
DROP POLICY IF EXISTS "owner updates submission" ON public.payment_submissions;

REVOKE UPDATE, DELETE ON public.payment_submissions FROM anon;

CREATE OR REPLACE FUNCTION public.payment_submission_security_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_plan public.plans;
  v_res public.subscription_coin_reservations;
  v_base_price numeric;
  v_expected_cash numeric;
  v_is_privileged boolean;
BEGIN
  v_is_privileged := (
    coalesce(auth.role(), '') = 'service_role'
    OR current_user IN ('postgres', 'supabase_admin')
    OR coalesce(public.is_admin(), false)
    OR current_setting('app.subscription_activation', true) = 'true'
    OR current_setting('app.system_auto_approval', true) = 'true'
  );

  IF TG_OP = 'INSERT' THEN
    IF NOT v_is_privileged THEN
      IF auth.uid() IS NULL OR NOT public.owns_seller(NEW.seller_id) THEN
        RAISE EXCEPTION 'FORBIDDEN: You cannot submit a payment for another seller showroom';
      END IF;

      SELECT * INTO v_plan FROM public.plans WHERE id = NEW.plan_id AND is_active = true;
      IF v_plan.id IS NULL THEN
        RAISE EXCEPTION 'PLAN_NOT_FOUND_OR_INACTIVE';
      END IF;

      IF upper(coalesce(NEW.currency_code, '')) <> upper(v_plan.currency_code) THEN
        RAISE EXCEPTION 'CURRENCY_MISMATCH: Plan currency is %', v_plan.currency_code;
      END IF;

      v_base_price := CASE
        WHEN v_plan.is_promo_active AND v_plan.promo_amount_monthly IS NOT NULL THEN v_plan.promo_amount_monthly
        ELSE v_plan.amount_monthly
      END;
      v_expected_cash := v_base_price;

      IF NEW.coin_reservation_id IS NOT NULL THEN
        SELECT * INTO v_res
        FROM public.subscription_coin_reservations
        WHERE id = NEW.coin_reservation_id
          AND seller_id = NEW.seller_id
          AND plan_id = NEW.plan_id
          AND status = 'reserved';
        IF v_res.id IS NULL THEN
          RAISE EXCEPTION 'INVALID_COIN_RESERVATION: Active reservation not found for this seller and plan';
        END IF;
        v_expected_cash := GREATEST(0, coalesce(v_res.remaining_cash_amount, v_base_price - v_res.coin_value_amount));
      END IF;

      IF coalesce(NEW.amount, 0) < v_expected_cash THEN
        RAISE EXCEPTION 'UNDERPAID_SUBMISSION_AMOUNT: Submitted amount (%) is less than required cash (%)', NEW.amount, v_expected_cash;
      END IF;

      -- Force safe initial processing fields on untrusted client inserts
      NEW.status := 'processing'::public.payment_submission_status;
      NEW.reviewed_by := NULL;
      NEW.activated_at := NULL;
      NEW.subscription_id := NULL;
      NEW.processing_completed_at := NULL;
      NEW.review_note := NULL;
    END IF;
    RETURN NEW;
  END IF;

  -- UPDATE protection
  IF NOT v_is_privileged THEN
    RAISE EXCEPTION 'FORBIDDEN: Clients cannot directly update payment submissions';
  END IF;

  -- Even privileged transitions cannot alter immutable submission identity or submitted amount
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.seller_id IS DISTINCT FROM OLD.seller_id
     OR NEW.plan_id IS DISTINCT FROM OLD.plan_id
     OR NEW.amount IS DISTINCT FROM OLD.amount
     OR NEW.currency_code IS DISTINCT FROM OLD.currency_code
     OR NEW.created_at IS DISTINCT FROM OLD.created_at THEN
    RAISE EXCEPTION 'IMMUTABLE_SUBMISSION_FIELDS: Submission amount, plan, currency, and seller cannot be modified';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_payment_submission_security_guard ON public.payment_submissions;
CREATE TRIGGER trg_payment_submission_security_guard
BEFORE INSERT OR UPDATE ON public.payment_submissions
FOR EACH ROW
EXECUTE FUNCTION public.payment_submission_security_guard();

-- 2. P0-2: Guard reconcile_wallet(uuid) against unauthorized cross-user reads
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
  v_is_balanced boolean;
BEGIN
  IF current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'ACCESS_DENIED: Anonymous callers cannot reconcile wallets';
  END IF;

  IF coalesce(auth.role(), '') <> 'service_role'
     AND current_user NOT IN ('postgres', 'supabase_admin')
     AND NOT coalesce(public.is_admin(), false) THEN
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

  v_expected_balance := v_credits - v_debits;
  v_is_balanced := (v_wallet.balance = v_expected_balance);

  RETURN jsonb_build_object(
    'user_id', p_user_id,
    'wallet_id', v_wallet.id,
    'wallet_balance', v_wallet.balance,
    'reserved_balance', v_wallet.reserved_balance,
    'spendable_balance', (v_wallet.balance - v_wallet.reserved_balance),
    'ledger_credits', v_credits,
    'ledger_debits', v_debits,
    'ledger_balance', v_expected_balance,
    'is_balanced', v_is_balanced,
    'status', v_wallet.status
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reconcile_wallet(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reconcile_wallet(uuid) TO authenticated, service_role;

-- 3. P0-3 & Media Receipt Support: Support both personal & seller receipts cleanly
ALTER TABLE public.media_assets
  ADD COLUMN IF NOT EXISTS owner_user_id uuid REFERENCES public.profiles(id) ON DELETE CASCADE;

UPDATE public.media_assets m
SET owner_user_id = s.owner_id
FROM public.sellers s
WHERE m.seller_id = s.id
  AND m.owner_user_id IS NULL;

ALTER TABLE public.media_assets
  ALTER COLUMN seller_id DROP NOT NULL;

ALTER TABLE public.media_assets
  DROP CONSTRAINT IF EXISTS media_assets_check,
  DROP CONSTRAINT IF EXISTS media_assets_cloudinary_shape,
  DROP CONSTRAINT IF EXISTS media_assets_owner_present;

ALTER TABLE public.media_assets
  ADD CONSTRAINT media_assets_owner_present CHECK (seller_id IS NOT NULL OR owner_user_id IS NOT NULL),
  ADD CONSTRAINT media_assets_check CHECK (storage_path LIKE (coalesce(seller_id, owner_user_id)::text || '/%')),
  ADD CONSTRAINT media_assets_cloudinary_shape CHECK (
    provider = 'storage'
    OR (
      cloudinary_public_id IS NOT NULL
      AND resource_type IS NOT NULL
      AND storage_path = (coalesce(seller_id, owner_user_id)::text || '/cloudinary/' || cloudinary_public_id)
    )
  );

DROP POLICY IF EXISTS "media visible" ON public.media_assets;
CREATE POLICY "media visible" ON public.media_assets
  FOR SELECT TO anon, authenticated
  USING (
    public.media_is_public(storage_path)
    OR owner_user_id = auth.uid()
    OR (seller_id IS NOT NULL AND public.owns_seller(seller_id))
    OR public.is_admin()
  );

DROP POLICY IF EXISTS "owner inserts media" ON public.media_assets;
CREATE POLICY "owner inserts media" ON public.media_assets
  FOR INSERT TO authenticated
  WITH CHECK (
    (seller_id IS NOT NULL AND public.owns_seller(seller_id))
    OR (seller_id IS NULL AND owner_user_id = auth.uid())
  );

DROP POLICY IF EXISTS "owner deletes media" ON public.media_assets;
CREATE POLICY "owner deletes media" ON public.media_assets
  FOR DELETE TO authenticated
  USING (
    (seller_id IS NOT NULL AND public.owns_seller(seller_id))
    OR owner_user_id = auth.uid()
  );

CREATE OR REPLACE FUNCTION public.media_reference_count(_media uuid)
RETURNS integer
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT (SELECT count(*) FROM public.listing_media WHERE media_id = _media)::int
       + (SELECT count(*) FROM public.service_media WHERE media_id = _media)::int
       + (SELECT count(*) FROM public.storefronts st JOIN public.media_assets m ON m.id = _media WHERE st.logo_path = m.storage_path OR st.avatar_media_id = _media OR st.cover_media_id = _media)::int
       + (SELECT count(*) FROM public.categories WHERE image_media_id = _media)::int
       + (SELECT count(*) FROM public.attribute_definitions WHERE image_media_id = _media)::int
       + (SELECT count(*) FROM public.coin_purchase_orders WHERE proof_media_id = _media)::int
       + (SELECT count(*) FROM public.payment_submissions WHERE proof_media_id = _media)::int
$$;

REVOKE ALL ON FUNCTION public.media_reference_count(uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.media_reference_count(uuid) TO authenticated, service_role;

-- Update coin_purchase_orders status check & repair submit_coin_purchase_proof ('proof_submitted')
ALTER TABLE public.coin_purchase_orders
  DROP CONSTRAINT IF EXISTS coin_purchase_status_check;

ALTER TABLE public.coin_purchase_orders
  ADD CONSTRAINT coin_purchase_status_check CHECK (
    status IN (
      'pending',
      'processing',
      'proof_submitted',
      'under_review',
      'awaiting_second_review',
      'completed',
      'rejected',
      'failed',
      'cancelled',
      'expired'
    )
  );

ALTER TABLE public.coin_purchase_orders
  ADD COLUMN IF NOT EXISTS proof_submitted_at timestamptz,
  ADD COLUMN IF NOT EXISTS metadata jsonb NOT NULL DEFAULT '{}'::jsonb;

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
BEGIN
  IF v_user_id IS NULL OR current_user = 'anon' OR coalesce(auth.role(), 'anon') = 'anon' THEN
    RAISE EXCEPTION 'AUTHENTICATION_REQUIRED';
  END IF;

  SELECT * INTO v_order
  FROM public.coin_purchase_orders
  WHERE id = p_order_id
  FOR UPDATE;

  IF v_order.id IS NULL THEN
    RAISE EXCEPTION 'ORDER_NOT_FOUND';
  END IF;

  IF v_order.user_id <> v_user_id THEN
    RAISE EXCEPTION 'ACCESS_DENIED: You cannot submit payment proof for another user''s order';
  END IF;

  IF v_order.status <> 'pending' THEN
    RAISE EXCEPTION 'ORDER_NOT_PENDING: Cannot submit proof for order in % status', v_order.status;
  END IF;

  -- Enforce 3 rejected proofs in 7 days hold check
  SELECT count(*) INTO v_rejected_7d
  FROM public.coin_purchase_orders
  WHERE user_id = v_user_id
    AND status = 'rejected'
    AND coalesce(updated_at, created_at) >= now() - interval '7 days';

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

-- 4. Revoke authenticated EXECUTE on internal cron/worker RPCs
REVOKE ALL ON FUNCTION public.run_payment_auto_approval_worker() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.run_payment_auto_approval_worker() TO service_role;

REVOKE ALL ON FUNCTION public.process_due_payment_auto_approvals(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_due_payment_auto_approvals(integer) TO service_role;

REVOKE ALL ON FUNCTION public.process_pending_referral_rewards(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.process_pending_referral_rewards(integer) TO service_role;

INSERT INTO supabase_migrations.schema_migrations (version, name)
VALUES ('20261217030000', '0100_spec1_p0_security_hotfixes')
ON CONFLICT (version) DO NOTHING;

NOTIFY pgrst, 'reload schema';
