-- 0067_customer_service_follow_up_idempotency.sql
-- Make the standalone scheduler converge with the contact-plus-follow-up workflow
-- when both are invoked for the same representative, customer, and timestamp.

CREATE OR REPLACE FUNCTION public.customer_service_schedule_follow_up(
  p_target uuid,
  p_scheduled_at timestamptz,
  p_reason text,
  p_preferred_time text DEFAULT NULL::text,
  p_stage text DEFAULT 'first_contact'::text
)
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

  SELECT fu.id INTO v_id
    FROM public.customer_service_follow_ups fu
   WHERE fu.agent_user_id = a.agent_user_id
     AND fu.target_user_id = p_target
     AND fu.scheduled_at = p_scheduled_at
     AND fu.status = 'pending'
   ORDER BY fu.created_at DESC
   LIMIT 1;

  IF v_id IS NULL THEN
    INSERT INTO public.customer_service_follow_ups (
      agent_user_id, target_user_id, scheduled_at, preferred_time, reason, stage
    ) VALUES (a.agent_user_id, p_target, p_scheduled_at, nullif(btrim(p_preferred_time), ''),
              p_reason, coalesce(p_stage, 'first_contact'))
    RETURNING id INTO v_id;
  END IF;

  UPDATE public.customer_service_workflow_states
     SET cs_status = CASE WHEN cs_status IN (
           'paid_and_active','support_escalation','do_not_contact',
           'contacted','subscription_interested','not_interested','unreachable'
         ) THEN cs_status ELSE 'follow_up_scheduled' END,
         next_follow_up_at = p_scheduled_at, updated_at = now()
   WHERE business_owner_id = p_target;
  RETURN v_id;
END
$function$;

REVOKE ALL ON FUNCTION public.customer_service_schedule_follow_up(uuid,timestamptz,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_service_schedule_follow_up(uuid,timestamptz,text,text,text) TO authenticated, service_role;
