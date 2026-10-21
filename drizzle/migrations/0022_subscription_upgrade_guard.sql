-- Enforce plan upgrades at the database boundary as well as in the UI/server action.
-- A seller with an active paid plan may only submit a strictly higher-capacity,
-- higher-priced plan in the same currency and seller mode.

CREATE OR REPLACE FUNCTION public.guard_subscription_plan_upgrade()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_seller_mode public.seller_mode;
  v_plan_mode public.seller_mode;
  v_plan_amount numeric;
  v_plan_currency text;
  v_requested_limit integer;
  v_current_plan_id uuid;
  v_current_amount numeric;
  v_current_currency text;
  v_current_limit integer;
  v_quota_key text;
BEGIN
  SELECT mode INTO v_seller_mode
  FROM public.sellers
  WHERE id = NEW.seller_id AND status = 'active';

  IF v_seller_mode IS NULL THEN
    RAISE EXCEPTION 'ACTIVE_SELLER_REQUIRED';
  END IF;

  v_quota_key := CASE WHEN v_seller_mode = 'service'
    THEN 'max_active_services'
    ELSE 'max_active_listings'
  END;

  SELECT p.target_mode, p.amount_monthly, p.currency_code, e.int_value
    INTO v_plan_mode, v_plan_amount, v_plan_currency, v_requested_limit
  FROM public.plans p
  LEFT JOIN public.plan_entitlements e
    ON e.plan_id = p.id AND e.key = v_quota_key
  WHERE p.id = NEW.plan_id AND p.is_active = true;

  IF v_plan_mode IS NULL THEN
    RAISE EXCEPTION 'PLAN_NOT_FOUND_OR_INACTIVE';
  END IF;
  IF v_plan_mode <> v_seller_mode THEN
    RAISE EXCEPTION 'PLAN_MODE_MISMATCH';
  END IF;
  IF v_requested_limit IS NULL OR v_requested_limit <= 0 THEN
    RAISE EXCEPTION 'PLAN_LIMIT_NOT_CONFIGURED';
  END IF;

  SELECT ss.plan_id, p.amount_monthly, p.currency_code, e.int_value
    INTO v_current_plan_id, v_current_amount, v_current_currency, v_current_limit
  FROM public.seller_subscriptions ss
  JOIN public.plans p ON p.id = ss.plan_id
  LEFT JOIN public.plan_entitlements e
    ON e.plan_id = p.id AND e.key = v_quota_key
  WHERE ss.seller_id = NEW.seller_id
    AND ss.status = 'active'
    AND ss.starts_at <= now()
    AND ss.expires_at > now()
  ORDER BY ss.expires_at DESC, ss.created_at DESC
  LIMIT 1;

  IF v_current_plan_id IS NOT NULL THEN
    IF v_current_plan_id = NEW.plan_id THEN
      RAISE EXCEPTION 'PLAN_ALREADY_ACTIVE';
    END IF;
    IF v_current_limit IS NULL
       OR v_plan_currency <> v_current_currency
       OR v_requested_limit <= v_current_limit
       OR v_plan_amount <= v_current_amount THEN
      RAISE EXCEPTION 'UPGRADE_REQUIRED';
    END IF;
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.payment_submissions ps
    WHERE ps.seller_id = NEW.seller_id
      AND ps.status IN ('pending', 'processing')
  ) THEN
    RAISE EXCEPTION 'SUBMISSION_ALREADY_PROCESSING';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS payment_submission_plan_upgrade_guard ON public.payment_submissions;
CREATE TRIGGER payment_submission_plan_upgrade_guard
BEFORE INSERT ON public.payment_submissions
FOR EACH ROW EXECUTE FUNCTION public.guard_subscription_plan_upgrade();

COMMENT ON FUNCTION public.guard_subscription_plan_upgrade() IS
  'Prevents repeat or lower/equal-tier plan purchases and rejects plans without configured active listing/service limits.';
