-- 0064_customer_service_opt_out_atomicity.sql
-- Serialize outreach and follow-up writes against opt-out updates, and cancel
-- all pending follow-ups when the customer opts out.
CREATE OR REPLACE FUNCTION public.customer_service_log_contact(p_target uuid, p_channel text, p_outcome text, p_template text DEFAULT NULL::text, p_note text DEFAULT NULL::text, p_customer_response text DEFAULT NULL::text, p_questions text DEFAULT NULL::text, p_subscription_interest text DEFAULT NULL::text, p_next_follow_up timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.customer_service_assignments;
  v_dir text;
  v_id uuid;
  v_next_status text;
  v_dnc boolean := false;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  v_dir := public._cs_target_directory(a, p_target);
  IF v_dir IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;

  INSERT INTO public.customer_service_workflow_states
    (business_owner_id, cs_status, assigned_agent_id, do_not_contact, updated_at)
  VALUES (p_target, 'new_registration', a.agent_user_id, false, now())
  ON CONFLICT (business_owner_id) DO NOTHING;

  SELECT coalesce(w.do_not_contact, false) OR w.cs_status = 'do_not_contact'
    INTO v_dnc
    FROM public.customer_service_workflow_states w
   WHERE w.business_owner_id = p_target
   FOR UPDATE;
  IF coalesce(v_dnc, false) THEN RAISE EXCEPTION 'CUSTOMER_MARKED_DO_NOT_CONTACT'; END IF;

  INSERT INTO public.customer_service_contact_logs (
    agent_user_id, target_user_id, directory, channel, template_key, outcome, note,
    customer_response, questions_raised, subscription_interest, next_follow_up_at
  ) VALUES (
    a.agent_user_id, p_target, v_dir, p_channel, nullif(btrim(p_template), ''),
    p_outcome, nullif(left(btrim(coalesce(p_note, '')), 1000), ''),
    nullif(btrim(p_customer_response), ''), nullif(btrim(p_questions), ''),
    nullif(btrim(p_subscription_interest), ''), p_next_follow_up
  ) RETURNING id INTO v_id;

  IF p_outcome = 'declined' THEN v_next_status := 'not_interested';
  ELSIF p_outcome IN ('no_answer','wrong_number') THEN v_next_status := 'unreachable';
  ELSIF p_subscription_interest IS NOT NULL AND p_subscription_interest <> '' THEN v_next_status := 'subscription_interested';
  ELSIF p_next_follow_up IS NOT NULL THEN v_next_status := 'follow_up_scheduled';
  ELSE v_next_status := 'contacted'; END IF;

  UPDATE public.customer_service_workflow_states
     SET cs_status = CASE WHEN cs_status IN ('paid_and_active','support_escalation','do_not_contact')
                          THEN cs_status ELSE v_next_status END,
         assigned_agent_id = a.agent_user_id,
         next_follow_up_at = coalesce(p_next_follow_up, next_follow_up_at),
         interested_plan_name = coalesce(nullif(btrim(p_subscription_interest), ''), interested_plan_name),
         updated_at = now()
   WHERE business_owner_id = p_target;
  RETURN v_id;
END
$function$
;

CREATE OR REPLACE FUNCTION public.customer_service_schedule_follow_up(p_target uuid, p_scheduled_at timestamp with time zone, p_reason text, p_preferred_time text DEFAULT NULL::text, p_stage text DEFAULT 'first_contact'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.customer_service_assignments;
  v_id uuid;
  v_dnc boolean := false;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF public._cs_target_directory(a, p_target) IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;

  INSERT INTO public.customer_service_workflow_states
    (business_owner_id, cs_status, assigned_agent_id, do_not_contact, updated_at)
  VALUES (p_target, 'new_registration', a.agent_user_id, false, now())
  ON CONFLICT (business_owner_id) DO NOTHING;

  SELECT coalesce(w.do_not_contact, false) OR w.cs_status = 'do_not_contact'
    INTO v_dnc
    FROM public.customer_service_workflow_states w
   WHERE w.business_owner_id = p_target
   FOR UPDATE;
  IF coalesce(v_dnc, false) THEN RAISE EXCEPTION 'CUSTOMER_MARKED_DO_NOT_CONTACT'; END IF;

  INSERT INTO public.customer_service_follow_ups (
    agent_user_id, target_user_id, scheduled_at, preferred_time, reason, stage
  ) VALUES (a.agent_user_id, p_target, p_scheduled_at, nullif(btrim(p_preferred_time), ''),
            p_reason, coalesce(p_stage, 'first_contact'))
  RETURNING id INTO v_id;

  UPDATE public.customer_service_workflow_states
     SET cs_status = CASE WHEN cs_status IN ('paid_and_active','support_escalation','do_not_contact')
                          THEN cs_status ELSE 'follow_up_scheduled' END,
         next_follow_up_at = p_scheduled_at, updated_at = now()
   WHERE business_owner_id = p_target;
  RETURN v_id;
END
$function$
;

CREATE OR REPLACE FUNCTION public.customer_service_update_status(p_target uuid, p_status text, p_interested_plan_id text DEFAULT NULL::text, p_interested_plan_name text DEFAULT NULL::text, p_notes text DEFAULT NULL::text, p_do_not_contact boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.customer_service_assignments;
  v_is_paid boolean := false;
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
           notes = concat_ws(E'\n', nullif(notes, ''),
             'Automatically cancelled because the customer opted out of contact.')
     WHERE target_user_id = p_target AND status = 'pending';
  END IF;
END
$function$
;

REVOKE ALL ON FUNCTION public.customer_service_log_contact(uuid,text,text,text,text,text,text,text,timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_schedule_follow_up(uuid,timestamptz,text,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_update_status(uuid,text,text,text,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_service_log_contact(uuid,text,text,text,text,text,text,text,timestamptz) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_schedule_follow_up(uuid,timestamptz,text,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_update_status(uuid,text,text,text,text,boolean) TO authenticated, service_role;
