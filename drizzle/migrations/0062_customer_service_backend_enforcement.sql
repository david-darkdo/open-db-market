-- 0062_customer_service_backend_enforcement.sql
-- Final verified definitions: server-authoritative inspection, hierarchical
-- geographic scope, Do-Not-Contact safeguards, and verified-paid-only status.
CREATE OR REPLACE FUNCTION public._cs_in_scope(a customer_service_assignments, p_country text, p_region uuid, p_city uuid)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public', 'pg_temp'
AS $function$
  SELECT coalesce(
    p_country IS NOT NULL AND p_country = ANY (a.country_codes)
    AND CASE
      WHEN cardinality(a.city_ids) > 0 THEN
        p_city IS NOT NULL AND p_city = ANY (a.city_ids)
        AND (cardinality(a.region_ids) = 0 OR (p_region IS NOT NULL AND p_region = ANY (a.region_ids)))
      WHEN cardinality(a.region_ids) > 0 THEN p_region IS NOT NULL AND p_region = ANY (a.region_ids)
      ELSE true
    END, false
  )
$function$
;

CREATE OR REPLACE FUNCTION public.customer_service_record_inspection(p_target uuid, p_checklist_results jsonb, p_deficiencies text[], p_notes text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'auth', 'pg_temp'
AS $function$
DECLARE
  a public.customer_service_assignments;
  v_dir text;
  v_sid uuid;
  v_mode public.seller_mode;
  v_seller_status text;
  v_phone text;
  v_display_name text;
  v_bio text;
  v_avatar uuid;
  v_cover uuid;
  v_city uuid;
  v_pub_cnt int := 0;
  v_qual_cnt int := 0;
  v_draft_cnt int := 0;
  v_rejected_cnt int := 0;
  v_has_three boolean := false;
  v_checklist jsonb;
  v_auto_deficiencies text[] := '{}';
  v_final_deficiencies text[] := '{}';
  v_true_count int := 0;
  v_total_count int := 0;
  v_pct int := 0;
  v_outcome text;
  v_insp_id uuid;
  v_next_status text;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  v_dir := public._cs_target_directory(a, p_target);
  IF v_dir IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;

  IF v_dir = 'customer' THEN
    SELECT p.display_name, p.phone, loc.city_id
      INTO v_display_name, v_phone, v_city
      FROM public.profiles p
      LEFT JOIN LATERAL public._cs_account_location(p.id) loc ON true
     WHERE p.id = p_target;

    v_checklist := jsonb_build_object(
      'Name recorded', coalesce(nullif(btrim(v_display_name), '') <> '', false),
      'Usable contact phone', coalesce(v_phone ~ '^\+[1-9][0-9]{7,14}$', false),
      'Location verified', v_city IS NOT NULL
    );
  ELSE
    SELECT s.id, s.mode, s.status::text, s.whatsapp_e164,
           st.bio, st.avatar_media_id, st.cover_media_id, st.city_id
      INTO v_sid, v_mode, v_seller_status, v_phone,
           v_bio, v_avatar, v_cover, v_city
      FROM public.sellers s
      JOIN public.storefronts st ON st.seller_id = s.id
     WHERE s.owner_id = p_target
     ORDER BY st.updated_at DESC LIMIT 1;

    IF v_sid IS NULL THEN RAISE EXCEPTION 'SELLER_SHOWROOM_NOT_FOUND'; END IF;

    IF v_mode = 'service' THEN
      SELECT count(*) FILTER (WHERE v.status = 'published'),
             count(*) FILTER (WHERE v.status = 'published' AND length(btrim(v.title)) >= 3),
             count(*) FILTER (WHERE v.status = 'draft'),
             count(*) FILTER (WHERE v.status = 'rejected')
        INTO v_pub_cnt, v_qual_cnt, v_draft_cnt, v_rejected_cnt
        FROM public.services v WHERE v.seller_id = v_sid;
      v_has_three := v_qual_cnt >= 1;
    ELSE
      SELECT count(*) FILTER (WHERE l.status = 'published'),
             count(*) FILTER (WHERE l.status = 'published' AND length(btrim(l.title)) >= 3
               AND EXISTS (SELECT 1 FROM public.listing_media lm WHERE lm.listing_id = l.id)),
             count(*) FILTER (WHERE l.status = 'draft'),
             count(*) FILTER (WHERE l.status = 'rejected')
        INTO v_pub_cnt, v_qual_cnt, v_draft_cnt, v_rejected_cnt
        FROM public.listings l WHERE l.seller_id = v_sid;
      v_has_three := v_qual_cnt >= 3;
    END IF;

    v_checklist := jsonb_build_object(
      'Showroom bio & description', coalesce(nullif(btrim(v_bio), '') <> '', false),
      'Profile photo / logo', v_avatar IS NOT NULL,
      'Cover banner image', v_cover IS NOT NULL,
      'City location verified', v_city IS NOT NULL,
      'Usable phone / WhatsApp', coalesce(v_phone ~ '^\+[1-9][0-9]{7,14}$', false),
      'Account active status', v_seller_status = 'active',
      CASE WHEN v_mode = 'service' THEN 'At least 1 active service listing'
           ELSE '3 genuine qualifying product listings' END, v_has_three,
      'No rejected listings', v_rejected_cnt = 0
    );
  END IF;

  SELECT count(*) FILTER (WHERE value = 'true'::jsonb), count(*)
    INTO v_true_count, v_total_count FROM jsonb_each(v_checklist);
  SELECT coalesce(array_agg(key ORDER BY key), '{}')
    INTO v_auto_deficiencies FROM jsonb_each(v_checklist) WHERE value = 'false'::jsonb;
  SELECT coalesce(array_agg(DISTINCT btrim(u.item) ORDER BY btrim(u.item)), '{}')
    INTO v_final_deficiencies
    FROM unnest(coalesce(v_auto_deficiencies, '{}') || coalesce(p_deficiencies, '{}')) AS u(item)
   WHERE nullif(btrim(u.item), '') IS NOT NULL;

  v_pct := CASE WHEN v_total_count = 0 THEN 0
                ELSE round((v_true_count::numeric / v_total_count) * 100)::int END;
  IF v_true_count = v_total_count AND cardinality(v_final_deficiencies) = 0 THEN
    v_outcome := 'complete'; v_next_status := 'free_showroom_complete';
  ELSE
    v_outcome := 'deficiencies_identified'; v_next_status := 'incomplete_showroom';
  END IF;

  INSERT INTO public.customer_service_inspections (
    agent_user_id, business_owner_id, directory, checklist_results,
    published_products_count, qualifying_products_count, has_three_products,
    completion_percentage, deficiencies, outcome, notes
  ) VALUES (
    a.agent_user_id, p_target, v_dir, v_checklist, v_pub_cnt, v_qual_cnt,
    v_has_three, v_pct, v_final_deficiencies, v_outcome, nullif(btrim(p_notes), '')
  ) RETURNING id INTO v_insp_id;

  INSERT INTO public.customer_service_workflow_states (
    business_owner_id, cs_status, assigned_agent_id, last_inspection_id, updated_at
  ) VALUES (p_target, v_next_status, a.agent_user_id, v_insp_id, now())
  ON CONFLICT (business_owner_id) DO UPDATE SET
    cs_status = CASE WHEN customer_service_workflow_states.cs_status IN
      ('paid_and_active','support_escalation','do_not_contact')
      THEN customer_service_workflow_states.cs_status ELSE EXCLUDED.cs_status END,
    assigned_agent_id = a.agent_user_id, last_inspection_id = v_insp_id, updated_at = now();
  RETURN v_insp_id;
END
$function$
;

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
  SELECT coalesce(w.do_not_contact, false) OR w.cs_status = 'do_not_contact'
    INTO v_dnc FROM public.customer_service_workflow_states w WHERE w.business_owner_id = p_target;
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

  INSERT INTO public.customer_service_workflow_states (
    business_owner_id, cs_status, assigned_agent_id, next_follow_up_at, interested_plan_name, updated_at
  ) VALUES (p_target, v_next_status, a.agent_user_id, p_next_follow_up,
            nullif(btrim(p_subscription_interest), ''), now())
  ON CONFLICT (business_owner_id) DO UPDATE SET
    cs_status = CASE WHEN customer_service_workflow_states.cs_status IN
      ('paid_and_active','support_escalation','do_not_contact')
      THEN customer_service_workflow_states.cs_status ELSE EXCLUDED.cs_status END,
    assigned_agent_id = a.agent_user_id,
    next_follow_up_at = coalesce(EXCLUDED.next_follow_up_at, customer_service_workflow_states.next_follow_up_at),
    interested_plan_name = coalesce(EXCLUDED.interested_plan_name, customer_service_workflow_states.interested_plan_name),
    updated_at = now();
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
  SELECT coalesce(w.do_not_contact, false) OR w.cs_status = 'do_not_contact'
    INTO v_dnc FROM public.customer_service_workflow_states w WHERE w.business_owner_id = p_target;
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

  SELECT coalesce(do_not_contact, false) INTO v_existing_dnc
    FROM public.customer_service_workflow_states WHERE business_owner_id = p_target;
  v_new_dnc := coalesce(v_existing_dnc, false) OR coalesce(p_do_not_contact, false)
               OR p_status = 'do_not_contact';

  INSERT INTO public.customer_service_workflow_states (
    business_owner_id, cs_status, assigned_agent_id, interested_plan_id,
    interested_plan_name, subscription_notes, do_not_contact, updated_at
  ) VALUES (
    p_target, p_status, a.agent_user_id, p_interested_plan_id,
    p_interested_plan_name, nullif(btrim(p_notes), ''), v_new_dnc, now()
  )
  ON CONFLICT (business_owner_id) DO UPDATE SET
    cs_status = EXCLUDED.cs_status,
    interested_plan_id = coalesce(EXCLUDED.interested_plan_id, customer_service_workflow_states.interested_plan_id),
    interested_plan_name = coalesce(EXCLUDED.interested_plan_name, customer_service_workflow_states.interested_plan_name),
    subscription_notes = coalesce(EXCLUDED.subscription_notes, customer_service_workflow_states.subscription_notes),
    do_not_contact = customer_service_workflow_states.do_not_contact OR EXCLUDED.do_not_contact,
    updated_at = now();
END
$function$
;

REVOKE ALL ON FUNCTION public._cs_in_scope(public.customer_service_assignments,text,uuid,uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.customer_service_record_inspection(uuid,jsonb,text[],text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_log_contact(uuid,text,text,text,text,text,text,text,timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_schedule_follow_up(uuid,timestamptz,text,text,text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_update_status(uuid,text,text,text,text,boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_service_record_inspection(uuid,jsonb,text[],text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_log_contact(uuid,text,text,text,text,text,text,text,timestamptz) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_schedule_follow_up(uuid,timestamptz,text,text,text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_update_status(uuid,text,text,text,text,boolean) TO authenticated, service_role;
