-- 0065_customer_service_merchant_context_and_history.sql
-- Adds scoped batch merchant metadata, feedback history, and atomic contact/follow-up logging.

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
         coalesce(active_plan.name, seller_plan.name, free_plan.name)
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
    LEFT JOIN public.plans seller_plan ON seller_plan.id = s.plan_id
    LEFT JOIN LATERAL (
      SELECT p.name
        FROM public.plans p
       WHERE p.is_default = true
         AND coalesce(p.amount_monthly, 0) = 0
         AND p.target_mode::text IN (s.mode::text, 'both')
       ORDER BY p.sort_order, p.name
       LIMIT 1
    ) free_plan ON true
   WHERE s.owner_id = ANY(coalesce(p_targets, ARRAY[]::uuid[]));
END
$function$;

REVOKE ALL ON FUNCTION public.customer_service_directory_metadata(uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_service_directory_metadata(uuid[]) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.customer_service_feedback_history(p_target uuid, p_limit integer DEFAULT 50)
RETURNS TABLE(
  id uuid,
  category text,
  feedback_text text,
  plan_objection_details text,
  created_at timestamptz,
  agent_name text
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF p_target IS NULL OR public._cs_target_directory(a, p_target) IS NULL THEN
    RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE';
  END IF;

  RETURN QUERY
  SELECT f.id, f.category, f.feedback_text, f.plan_objection_details, f.created_at,
         coalesce(nullif(btrim(agent.display_name), ''), 'Customer Service Representative')
    FROM public.customer_service_feedback f
    LEFT JOIN public.profiles agent ON agent.id = f.agent_user_id
   WHERE f.target_user_id = p_target
   ORDER BY f.created_at DESC
   LIMIT least(greatest(coalesce(p_limit, 50), 1), 50);
END
$function$;

REVOKE ALL ON FUNCTION public.customer_service_feedback_history(uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_service_feedback_history(uuid, integer) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.customer_service_log_contact(
  p_target uuid,
  p_channel text,
  p_outcome text,
  p_template text DEFAULT NULL::text,
  p_note text DEFAULT NULL::text,
  p_customer_response text DEFAULT NULL::text,
  p_questions text DEFAULT NULL::text,
  p_subscription_interest text DEFAULT NULL::text,
  p_next_follow_up timestamptz DEFAULT NULL::timestamptz
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  a public.customer_service_assignments;
  v_dir text;
  v_id uuid;
  v_follow_up_id uuid;
  v_next_status text;
  v_dnc boolean := false;
  v_follow_up_reason text;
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

  IF p_next_follow_up IS NOT NULL THEN
    v_follow_up_reason := coalesce(
      nullif(left(btrim(coalesce(p_note, '')), 500), ''),
      nullif(left(btrim(coalesce(p_customer_response, '')), 500), ''),
      'Follow-up requested during customer contact'
    );
    INSERT INTO public.customer_service_follow_ups (
      agent_user_id, target_user_id, scheduled_at, preferred_time, reason, stage
    )
    SELECT a.agent_user_id, p_target, p_next_follow_up, NULL,
           v_follow_up_reason, 'customer_requested'
     WHERE NOT EXISTS (
       SELECT 1 FROM public.customer_service_follow_ups fu
        WHERE fu.agent_user_id = a.agent_user_id
          AND fu.target_user_id = p_target
          AND fu.scheduled_at = p_next_follow_up
          AND fu.status = 'pending'
     )
    RETURNING id INTO v_follow_up_id;
  END IF;

  IF p_outcome = 'declined' THEN v_next_status := 'not_interested';
  ELSIF p_outcome IN ('no_answer','wrong_number') THEN v_next_status := 'unreachable';
  ELSIF nullif(btrim(coalesce(p_subscription_interest, '')), '') IS NOT NULL THEN v_next_status := 'subscription_interested';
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
$function$;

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

  INSERT INTO public.customer_service_follow_ups (
    agent_user_id, target_user_id, scheduled_at, preferred_time, reason, stage
  ) VALUES (a.agent_user_id, p_target, p_scheduled_at, nullif(btrim(p_preferred_time), ''),
            p_reason, coalesce(p_stage, 'first_contact'))
  RETURNING id INTO v_id;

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

REVOKE ALL ON FUNCTION public.customer_service_log_contact(uuid,text,text,text,text,text,text,text,timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_service_log_contact(uuid,text,text,text,text,text,text,text,timestamptz) TO authenticated, service_role;
REVOKE ALL ON FUNCTION public.customer_service_schedule_follow_up(uuid,timestamptz,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_service_schedule_follow_up(uuid,timestamptz,text,text,text) TO authenticated, service_role;
