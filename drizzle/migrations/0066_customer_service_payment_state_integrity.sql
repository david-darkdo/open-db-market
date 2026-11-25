-- 0066_customer_service_payment_state_integrity.sql
-- Expired paid plan identifiers must not be presented as an active free-tier plan,
-- and Awaiting Payment requires a real pending payment submission.

CREATE OR REPLACE FUNCTION public.customer_service_directory_metadata(p_targets uuid[])
RETURNS TABLE(target_user_id uuid, niche_name text, display_plan_name text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  a public.customer_service_assignments;
  v_target uuid;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF coalesce(cardinality(p_targets), 0) > 100 THEN RAISE EXCEPTION 'TOO_MANY_TARGETS'; END IF;

  FOR v_target IN SELECT DISTINCT x FROM unnest(coalesce(p_targets, ARRAY[]::uuid[])) AS x LOOP
    IF public._cs_target_directory(a, v_target) IS NULL THEN
      RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE';
    END IF;
  END LOOP;

  RETURN QUERY
  SELECT s.owner_id,
         n.name,
         coalesce(active_plan.name, seller_free_plan.name, free_plan.name)
    FROM public.sellers s
    LEFT JOIN public.niches n ON n.id = s.niche_id
    LEFT JOIN LATERAL (
      SELECT p.name
        FROM public.seller_subscriptions ss
        JOIN public.plans p ON p.id = ss.plan_id
       WHERE ss.seller_id = s.id
         AND ss.status = 'active'
         AND (ss.expires_at IS NULL OR ss.expires_at > now())
         AND coalesce(p.amount_monthly, 0) > 0
       ORDER BY ss.created_at DESC
       LIMIT 1
    ) active_plan ON true
    LEFT JOIN public.plans seller_free_plan
      ON seller_free_plan.id = s.plan_id
     AND coalesce(seller_free_plan.amount_monthly, 0) = 0
    LEFT JOIN LATERAL (
      SELECT p.name
        FROM public.plans p
       WHERE p.is_default = true
         AND coalesce(p.amount_monthly, 0) = 0
         AND p.target_mode::text = s.mode::text
       ORDER BY p.sort_order, p.name
       LIMIT 1
    ) free_plan ON true
   WHERE s.owner_id = ANY(coalesce(p_targets, ARRAY[]::uuid[]));
END
$function$;

CREATE OR REPLACE FUNCTION public.customer_service_update_status(
  p_target uuid,
  p_status text,
  p_interested_plan_id text DEFAULT NULL::text,
  p_interested_plan_name text DEFAULT NULL::text,
  p_notes text DEFAULT NULL::text,
  p_do_not_contact boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.customer_service_assignments;
  v_is_paid boolean := false;
  v_payment_pending boolean := false;
  v_existing_dnc boolean := false;
  v_new_dnc boolean := false;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT public.is_admin() THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF NOT public.is_admin() AND public._cs_target_directory(a, p_target) IS NULL THEN
    RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE';
  END IF;

  IF p_status = 'paid_and_active' THEN
    SELECT EXISTS (
      SELECT 1 FROM public.sellers s
      JOIN public.seller_subscriptions ss ON ss.seller_id = s.id
      JOIN public.plans p ON p.id = ss.plan_id
      WHERE s.owner_id = p_target AND ss.status = 'active'
        AND (ss.expires_at IS NULL OR ss.expires_at > now())
        AND coalesce(p.amount_monthly, 0) > 0
    ) INTO v_is_paid;
    IF NOT v_is_paid THEN
      RAISE EXCEPTION 'CANNOT_MANUALLY_CONFIRM_PAYMENT: Target account does not have a verified active paid subscription in system.';
    END IF;
  END IF;

  IF p_status = 'awaiting_payment' THEN
    SELECT EXISTS (
      SELECT 1
        FROM public.sellers s
        JOIN public.payment_submissions ps ON ps.seller_id = s.id
       WHERE s.owner_id = p_target
         AND ps.status IN ('pending', 'processing', 'awaiting_approval')
    ) INTO v_payment_pending;
    IF NOT v_payment_pending THEN
      RAISE EXCEPTION 'AWAITING_PAYMENT_REQUIRES_PAYMENT_SUBMISSION';
    END IF;
  END IF;

  INSERT INTO public.customer_service_workflow_states
    (business_owner_id, cs_status, assigned_agent_id, do_not_contact, updated_at)
  VALUES (p_target, 'new_registration', a.agent_user_id, false, now())
  ON CONFLICT (business_owner_id) DO NOTHING;

  SELECT coalesce(do_not_contact, false)
    INTO v_existing_dnc
    FROM public.customer_service_workflow_states
   WHERE business_owner_id = p_target
   FOR UPDATE;

  v_new_dnc := coalesce(v_existing_dnc, false) OR coalesce(p_do_not_contact, false)
               OR p_status = 'do_not_contact';

  UPDATE public.customer_service_workflow_states
     SET cs_status = p_status,
         assigned_agent_id = coalesce(a.agent_user_id, assigned_agent_id),
         interested_plan_id = coalesce(p_interested_plan_id, interested_plan_id),
         interested_plan_name = coalesce(p_interested_plan_name, interested_plan_name),
         subscription_notes = coalesce(nullif(btrim(p_notes), ''), subscription_notes),
         do_not_contact = v_new_dnc,
         updated_at = now()
   WHERE business_owner_id = p_target;

  IF v_new_dnc THEN
    UPDATE public.customer_service_follow_ups
       SET status = 'cancelled',
           completed_at = coalesce(completed_at, now()),
           notes = concat_ws(E'\\n', nullif(notes, ''),
             'Automatically cancelled because the customer opted out of contact.')
     WHERE target_user_id = p_target AND status = 'pending';
  END IF;
END
$function$;

REVOKE ALL ON FUNCTION public.customer_service_update_status(uuid,text,text,text,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_service_update_status(uuid,text,text,text,text,boolean) TO authenticated, service_role;
