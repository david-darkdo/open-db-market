-- ============================================================================
-- ZITRO MARKET — CUSTOMER SERVICE LIFECYCLE PROGRESSION & FOUNDER DO NOT TOUCH
-- Migration 0137 (20261230070000)
-- Additive forward-safe correction to:
--   A. 6-stage lifecycle order (Business Setup -> Product Activation -> Wallet & Promo ->
--      Catalogue Growth -> Visibility & Promo -> Growth & Retention) and evaluator precedence.
--   B. Founder-controlled Do Not Touch (is_protected), dedicated growth_retention/do_not_touch
--      group, server-side contact authorisation exceptions, and immutable protection audit logs.
-- ============================================================================

-- 1. Correct display order of the 6 immutable lifecycle stages:
--    1. Business Setup
--    2. Product Activation
--    3. Wallet & Promo
--    4. Catalogue Growth
--    5. Visibility & Promo
--    6. Growth & Retention
UPDATE public.cs_lifecycle_stages
   SET sort_order = CASE key
     WHEN 'business_setup' THEN 1
     WHEN 'product_activation' THEN 2
     WHEN 'wallet_promo' THEN 3
     WHEN 'catalogue_growth' THEN 4
     WHEN 'visibility_promo' THEN 5
     WHEN 'growth_retention' THEN 6
     ELSE sort_order
   END,
   updated_at = now()
 WHERE key IN (
   'business_setup',
   'product_activation',
   'wallet_promo',
   'catalogue_growth',
   'visibility_promo',
   'growth_retention'
 );

-- 2. Dedicated Growth & Retention group for Founder-restricted Do Not Touch accounts
INSERT INTO public.cs_lifecycle_groups (
  stage_key, group_key, display_label, description, sort_order, is_active
) VALUES (
  'growth_retention',
  'do_not_touch',
  'Do Not Touch',
  'Founder-restricted account: representatives must not initiate outreach without explicit Founder contact authorisation.',
  4,
  true
)
ON CONFLICT (stage_key, group_key) DO UPDATE SET
  display_label = EXCLUDED.display_label,
  description = EXCLUDED.description,
  sort_order = EXCLUDED.sort_order,
  is_active = true,
  updated_at = now();

-- Keep Support -> Opted Out label clearly distinct from Founder Do Not Touch
UPDATE public.cs_lifecycle_groups
   SET display_label = 'Customer Opted Out',
       description = 'Customer explicitly declined CS outreach (Do Not Contact). Kept distinct from Founder Do Not Touch.',
       updated_at = now()
 WHERE stage_key = 'customer_support'
   AND group_key = 'opted_out';

-- 3. Extend workflow state metadata + attention constraint cleanly (reuse existing is_protected & protected_reason)
ALTER TABLE public.customer_service_workflow_states
  ADD COLUMN IF NOT EXISTS protected_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS protected_at timestamptz;

ALTER TABLE public.customer_service_workflow_states
  DROP CONSTRAINT IF EXISTS cs_wf_attention_state_chk;

ALTER TABLE public.customer_service_workflow_states
  ADD CONSTRAINT cs_wf_attention_state_chk CHECK (
    attention_state IN (
      'on_track',
      'due_soon',
      'overdue',
      'escalated',
      'opted_out',
      'completed',
      'do_not_touch'
    )
  );

-- 4. Founder Contact Authorisations (scoped exception mechanism — never clears Do Not Touch)
CREATE TABLE IF NOT EXISTS public.cs_contact_authorisations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  target_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  agent_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  granted_by uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  reason text NOT NULL CHECK (char_length(btrim(reason)) >= 3 AND char_length(reason) <= 500),
  allowed_channels text[] NOT NULL DEFAULT ARRAY['whatsapp_chat', 'whatsapp_call', 'phone_call', 'email', 'in_app']::text[],
  is_single_use boolean NOT NULL DEFAULT true,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'launched', 'used', 'revoked', 'expired')),
  expires_at timestamptz NOT NULL,
  launched_at timestamptz,
  launched_channel text,
  launched_entry_id uuid REFERENCES public.cs_interaction_entries(id) ON DELETE SET NULL,
  used_at timestamptz,
  used_channel text,
  used_entry_id uuid REFERENCES public.cs_interaction_entries(id) ON DELETE SET NULL,
  revoked_at timestamptz,
  revoked_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  revoke_reason text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_contact_auth_target_agent_status
  ON public.cs_contact_authorisations (target_user_id, agent_user_id, status, expires_at DESC);

CREATE INDEX IF NOT EXISTS idx_cs_contact_auth_created_at
  ON public.cs_contact_authorisations (created_at DESC);

-- 5. Immutable audit log for Do Not Touch marks, unmarks, authorisations, and authorised outreach
CREATE TABLE IF NOT EXISTS public.cs_protection_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  target_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  actor_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  actor_name text NOT NULL DEFAULT 'Founder',
  action_type text NOT NULL CHECK (action_type IN (
    'marked_do_not_touch',
    'unmarked_do_not_touch',
    'authorisation_granted',
    'authorisation_revoked',
    'authorised_contact_launched',
    'authorised_interaction_recorded'
  )),
  authorisation_id uuid REFERENCES public.cs_contact_authorisations(id) ON DELETE SET NULL,
  agent_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reason text,
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_protection_audit_target_created
  ON public.cs_protection_audit_logs (target_user_id, created_at DESC);

-- Harden shared append-only trigger guard (inside trigger call, direct DELETE has depth = 1; FK CASCADE has depth >= 2)
CREATE OR REPLACE FUNCTION public.cs_immutable_append_only_guard()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    RAISE EXCEPTION 'IMMUTABLE_CS_RECORD: Append a correction addendum instead of editing history.';
  ELSIF TG_OP = 'DELETE' THEN
    IF pg_trigger_depth() <= 1 THEN
      RAISE EXCEPTION 'IMMUTABLE_CS_RECORD: Historical entries cannot be deleted.';
    END IF;
  END IF;
  RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_cs_protection_audit_logs_immutable ON public.cs_protection_audit_logs;
CREATE TRIGGER trg_cs_protection_audit_logs_immutable
  BEFORE UPDATE OR DELETE ON public.cs_protection_audit_logs
  FOR EACH ROW EXECUTE FUNCTION public.cs_immutable_append_only_guard();

-- RLS: strictly server-governed writes; Founder reads everything, assigned rep reads only their own grants
ALTER TABLE public.cs_contact_authorisations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cs_protection_audit_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS cs_contact_auth_select_owner_or_rep ON public.cs_contact_authorisations;
CREATE POLICY cs_contact_auth_select_owner_or_rep
  ON public.cs_contact_authorisations
  FOR SELECT
  TO authenticated
  USING (
    public.is_owner()
    OR (agent_user_id = auth.uid() AND public._cs_my_assignment() IS NOT NULL)
  );

DROP POLICY IF EXISTS cs_protection_audit_select_owner ON public.cs_protection_audit_logs;
CREATE POLICY cs_protection_audit_select_owner
  ON public.cs_protection_audit_logs
  FOR SELECT
  TO authenticated
  USING (public.is_owner());

REVOKE ALL ON public.cs_contact_authorisations FROM anon;
REVOKE ALL ON public.cs_protection_audit_logs FROM anon;
REVOKE INSERT, UPDATE, DELETE ON public.cs_contact_authorisations FROM authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.cs_protection_audit_logs FROM authenticated;

-- 6. Server-side Do Not Touch & Contact Authorisation enforcer
--    Never clears or weakens is_protected. Customer opt-out stays independent and non-overridable.
CREATE OR REPLACE FUNCTION public._cs_consume_outreach_permission(
  p_target uuid,
  p_actor uuid,
  p_channel text,
  p_phase text DEFAULT 'record',
  p_entry_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_wf public.customer_service_workflow_states;
  v_auth public.cs_contact_authorisations;
  v_actor_name text;
  v_eff_channel text := nullif(btrim(coalesce(p_channel, '')), '');
  v_new_status text;
BEGIN
  SELECT *
    INTO v_wf
    FROM public.customer_service_workflow_states
   WHERE business_owner_id = p_target
   FOR UPDATE;

  IF coalesce(v_wf.customer_opted_out, false) OR coalesce(v_wf.do_not_contact, false) THEN
    RAISE EXCEPTION 'CUSTOMER_MARKED_DO_NOT_CONTACT';
  END IF;

  IF NOT coalesce(v_wf.is_protected, false) THEN
    RETURN jsonb_build_object('protected', false, 'authorisation_id', NULL);
  END IF;

  IF p_actor IS NULL THEN
    RAISE EXCEPTION 'DO_NOT_TOUCH_RESTRICTED: Authentication required for Founder Do Not Touch account.';
  END IF;

  -- Locate matching valid authorisation for THIS actor, THIS target account, non-expired, non-revoked
  IF p_phase = 'launch' THEN
    SELECT *
      INTO v_auth
      FROM public.cs_contact_authorisations ca
     WHERE ca.target_user_id = p_target
       AND ca.agent_user_id = p_actor
       AND ca.status = 'active'
       AND ca.expires_at > now()
       AND (
         v_eff_channel IS NULL
         OR v_eff_channel = ANY(ca.allowed_channels)
       )
     ORDER BY ca.is_single_use DESC, ca.expires_at ASC
     LIMIT 1
     FOR UPDATE;
  ELSE
    SELECT *
      INTO v_auth
      FROM public.cs_contact_authorisations ca
     WHERE ca.target_user_id = p_target
       AND ca.agent_user_id = p_actor
       AND ca.expires_at > now()
       AND (
         ca.status = 'active'
         OR (
           ca.status = 'launched'
           AND ca.is_single_use = true
           AND ca.launched_at IS NOT NULL
           AND ca.launched_at > now() - interval '2 hours'
         )
       )
       AND (
         ca.status = 'launched'
         OR v_eff_channel IS NULL
         OR v_eff_channel = ANY(ca.allowed_channels)
         OR (v_eff_channel = 'other' AND array_length(ca.allowed_channels, 1) > 0)
       )
     ORDER BY
       CASE ca.status WHEN 'launched' THEN 0 ELSE 1 END,
       ca.is_single_use DESC,
       ca.expires_at ASC
     LIMIT 1
     FOR UPDATE;
  END IF;

  IF v_auth.id IS NULL THEN
    RAISE EXCEPTION 'DO_NOT_TOUCH_RESTRICTED: This account is restricted (Do Not Touch) by the Founder. Outreach requires an active Founder contact authorisation.';
  END IF;

  SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name, 'CS Representative')
    INTO v_actor_name
    FROM public.profiles
   WHERE id = p_actor;

  IF p_phase = 'launch' THEN
    IF v_auth.is_single_use THEN
      v_new_status := 'launched';
    ELSE
      v_new_status := 'active';
    END IF;

    UPDATE public.cs_contact_authorisations
       SET status = v_new_status,
           launched_at = now(),
           launched_channel = coalesce(v_eff_channel, launched_channel),
           launched_entry_id = coalesce(p_entry_id, launched_entry_id)
     WHERE id = v_auth.id;

    INSERT INTO public.cs_protection_audit_logs (
      target_user_id, actor_user_id, actor_name, action_type, authorisation_id, agent_user_id, reason, details
    ) VALUES (
      p_target, p_actor, coalesce(v_actor_name, 'CS Representative'),
      'authorised_contact_launched', v_auth.id, p_actor, v_auth.reason,
      jsonb_build_object(
        'channel', coalesce(v_eff_channel, 'unknown'),
        'is_single_use', v_auth.is_single_use,
        'authorisation_status', v_new_status
      )
    );
  ELSE
    IF v_auth.is_single_use THEN
      v_new_status := 'used';
      UPDATE public.cs_contact_authorisations
         SET status = 'used',
             used_at = now(),
             used_channel = coalesce(v_eff_channel, v_auth.launched_channel),
             used_entry_id = coalesce(p_entry_id, used_entry_id)
       WHERE id = v_auth.id;
    ELSE
      v_new_status := 'active';
      UPDATE public.cs_contact_authorisations
         SET used_at = coalesce(used_at, now()),
             used_channel = coalesce(v_eff_channel, used_channel)
       WHERE id = v_auth.id;
    END IF;

    INSERT INTO public.cs_protection_audit_logs (
      target_user_id, actor_user_id, actor_name, action_type, authorisation_id, agent_user_id, reason, details
    ) VALUES (
      p_target, p_actor, coalesce(v_actor_name, 'CS Representative'),
      'authorised_interaction_recorded', v_auth.id, p_actor, v_auth.reason,
      jsonb_build_object(
        'channel', coalesce(v_eff_channel, v_auth.launched_channel, 'unknown'),
        'is_single_use', v_auth.is_single_use,
        'authorisation_status', v_new_status
      )
    );
  END IF;

  RETURN jsonb_build_object(
    'protected', true,
    'authorisation_id', v_auth.id,
    'reason', v_auth.reason,
    'is_single_use', v_auth.is_single_use,
    'status', v_new_status
  );
END;
$$;

-- 7. Corrected 6-stage lifecycle evaluator:
--    1) Business Setup -> 2) Product Activation -> 3) Wallet & Promo -> 4) Catalogue Growth ->
--    5) Visibility & Promo -> 6) Growth & Retention (with dedicated do_not_touch group).
CREATE OR REPLACE FUNCTION public._cs_evaluate_account_state(
  p_owner_id uuid,
  p_config jsonb DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_cfg jsonb := coalesce(p_config, public._cs_active_config());
  v_prof record;
  v_seller record;
  v_store record;
  v_loc record;
  v_existing record;
  v_subject_kind text;
  v_is_staff boolean := false;
  v_has_display_name boolean := false;
  v_has_avatar boolean := false;
  v_has_cover boolean := false;
  v_has_bio boolean := false;
  v_has_location boolean := false;
  v_has_phone boolean := false;
  v_setup_complete boolean := false;
  v_active_count int := 0;
  v_sleeping_count int := 0;
  v_published_total int := 0;
  v_qualifying_count int := 0;
  v_qualifying_visible_count int := 0;
  v_draft_count int := 0;
  v_rejected_count int := 0;
  v_wallet_balance bigint := 0;
  v_wallet_reserved bigint := 0;
  v_wallet_spendable bigint := 0;
  v_pending_coin_order boolean := false;
  v_has_active_promo boolean := false;
  v_has_paused_promo boolean := false;
  v_has_legacy_paid_sub boolean := false;
  v_is_protected_sub boolean := false;
  v_require_wallet_or_promo boolean := true;
  v_allow_funded_without_promo boolean := false;
  v_allow_legacy_exception boolean := true;
  v_wallet_promo_complete boolean := false;
  v_clicks_30d int := 0;
  v_last_inventory_at timestamptz;
  v_min_qualifying int := 2;
  v_catalogue_target int := 12;
  v_min_wallet_coins int := 50;
  v_low_clicks_threshold int := 3;
  v_inactivity_days int := 21;
  v_dormancy_days int := 30;
  v_count_sleeping boolean := true;
  v_require_cover boolean := true;
  v_require_bio boolean := true;
  v_require_avatar boolean := true;
  v_require_location boolean := true;
  v_require_phone boolean := true;
  v_require_name boolean := true;
  v_stage text := 'business_setup';
  v_group text := 'incomplete_profile';
  v_reason text := '';
  v_next_action text := '';
  v_cust_blocker text := NULL;
  v_zitro_blocker text := NULL;
  v_completed jsonb := '[]'::jsonb;
  v_outstanding jsonb := '[]'::jsonb;
  v_open_esc boolean := false;
  v_open_support boolean := false;
  v_next_pending_fu timestamptz := NULL;
  v_interval_days int := 7;
  v_due_soon_day int := 5;
  v_overdue_day int := 7;
  v_last_action_at timestamptz;
  v_warning_at timestamptz;
  v_due_at timestamptz;
  v_att_state text := 'on_track';
  v_legacy_status text := 'new_registration';
  v_niche_name text;
  v_assigned_agent uuid;
  v_is_do_not_touch boolean := false;
BEGIN
  SELECT p.id, p.display_name, p.phone, p.created_at, u.email::text AS email
    INTO v_prof
    FROM public.profiles p
    LEFT JOIN auth.users u ON u.id = p.id
   WHERE p.id = p_owner_id;

  IF v_prof.id IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT s.*, n.name AS niche_name
    INTO v_seller
    FROM public.sellers s
    LEFT JOIN public.niches n ON n.id = s.niche_id
   WHERE s.owner_id = p_owner_id
   LIMIT 1;

  v_is_staff := EXISTS (SELECT 1 FROM public.user_roles r WHERE r.user_id = p_owner_id)
             OR EXISTS (SELECT 1 FROM public.staff_role_grants g WHERE g.user_id = p_owner_id AND g.is_active = true)
             OR EXISTS (SELECT 1 FROM public.customer_service_assignments a WHERE a.agent_user_id = p_owner_id AND a.is_enabled AND a.revoked_at IS NULL);

  IF v_seller.id IS NULL THEN
    v_subject_kind := 'customer';
  ELSIF v_seller.mode = 'service' THEN
    v_subject_kind := 'service_provider';
  ELSE
    v_subject_kind := 'product_merchant';
  END IF;

  SELECT * INTO v_loc FROM public._cs_account_location_v2(p_owner_id);
  SELECT * INTO v_existing FROM public.customer_service_workflow_states WHERE business_owner_id = p_owner_id;

  v_is_do_not_touch := coalesce(v_existing.is_protected, false);

  SELECT EXISTS (
    SELECT 1 FROM public.customer_service_escalations e
    WHERE e.target_user_id = p_owner_id AND e.status IN ('open', 'under_review', 'assigned', 'awaiting_info')
  ) INTO v_open_esc;

  SELECT EXISTS (
    SELECT 1 FROM public.support_cases sc
    WHERE (sc.user_id = p_owner_id OR (v_seller.id IS NOT NULL AND sc.seller_id = v_seller.id))
      AND sc.status IN ('new', 'open', 'in_progress', 'awaiting_customer', 'awaiting_support', 'escalated')
  ) INTO v_open_support;

  SELECT min(fu.scheduled_at)
    INTO v_next_pending_fu
    FROM public.customer_service_follow_ups fu
   WHERE fu.target_user_id = p_owner_id AND fu.status = 'pending';

  v_assigned_agent := public._cs_resolve_operational_owner(
    v_loc.country_code, v_loc.region_id, v_loc.city_id, v_loc.locality_id
  );
  IF v_assigned_agent IS NULL AND v_existing.assigned_agent_id IS NOT NULL THEN
    SELECT a.agent_user_id INTO v_assigned_agent
    FROM public.customer_service_assignments a
    WHERE a.agent_user_id = v_existing.assigned_agent_id
      AND a.is_enabled = true AND a.revoked_at IS NULL
      AND public._cs_in_scope_v2(a, v_loc.country_code, v_loc.region_id, v_loc.city_id, v_loc.locality_id);
  END IF;

  -- Config reads
  v_require_name := coalesce((v_cfg->'setup'->>'require_display_name')::boolean, true);
  v_require_avatar := coalesce((v_cfg->'setup'->>'require_avatar')::boolean, true);
  v_require_cover := coalesce((v_cfg->'setup'->>'require_cover')::boolean, true);
  v_require_bio := coalesce((v_cfg->'setup'->>'require_bio')::boolean, true);
  v_require_location := coalesce((v_cfg->'setup'->>'require_location')::boolean, true);
  v_require_phone := coalesce((v_cfg->'setup'->>'require_phone')::boolean, true);
  v_count_sleeping := coalesce((v_cfg->'product_activation'->>'count_sleeping_toward_readiness')::boolean, true);
  v_min_wallet_coins := greatest(coalesce((v_cfg->'wallet_promo'->>'min_recommended_wallet_coins')::int, 50), 1);
  v_require_wallet_or_promo := coalesce((v_cfg->'wallet_promo'->>'require_positive_wallet_or_active_promo')::boolean, true);
  v_allow_funded_without_promo := coalesce((v_cfg->'wallet_promo'->>'allow_funded_wallet_without_promo')::boolean, false);
  v_allow_legacy_exception := coalesce((v_cfg->'wallet_promo'->>'allow_legacy_exception')::boolean, true);
  v_low_clicks_threshold := greatest(coalesce((v_cfg->'visibility_promo'->>'low_clicks_threshold_30d')::int, 3), 1);
  v_inactivity_days := greatest(coalesce((v_cfg->'visibility_promo'->>'inactivity_days')::int, 21), 1);
  v_dormancy_days := greatest(coalesce((v_cfg->'growth_retention'->>'dormancy_check_in_days')::int, 30), 1);
  v_interval_days := greatest(coalesce((v_cfg->'attention'->>'default_interval_days')::int, 7), 1);
  v_due_soon_day := greatest(coalesce((v_cfg->'attention'->>'due_soon_day')::int, 5), 1);
  v_overdue_day := greatest(coalesce((v_cfg->'attention'->>'overdue_day')::int, v_interval_days), v_due_soon_day + 1);

  -- Non-seller Buyer evaluation (separate Customer Opt-Out from Founder Do Not Touch)
  IF v_seller.id IS NULL THEN
    v_has_display_name := btrim(coalesce(v_prof.display_name, '')) <> '';
    v_has_phone := coalesce(v_prof.phone, '') ~ '^\+[1-9][0-9]{7,14}$';
    v_has_location := v_loc.city_id IS NOT NULL OR v_loc.region_id IS NOT NULL;
    v_stage := 'business_setup';
    v_group := CASE
      WHEN coalesce(v_existing.customer_opted_out, false) OR coalesce(v_existing.do_not_contact, false) THEN 'opted_out'
      WHEN v_open_esc THEN 'active_escalation'
      WHEN v_open_support THEN 'open_support_case'
      ELSE 'customer_account'
    END;
    v_reason := CASE
      WHEN v_is_do_not_touch THEN coalesce(nullif(btrim(v_existing.protected_reason), ''), 'Founder-restricted account (Do Not Touch)')
      WHEN v_open_support THEN 'Open customer support case requires assistance'
      WHEN v_open_esc THEN 'Customer has an active escalation ticket'
      ELSE 'Non-seller customer account tracked under Customer Support & Relationship'
    END;
    v_next_action := CASE
      WHEN v_is_do_not_touch THEN 'Do Not Touch enforced — handle only open support/escalation tickets or Founder-authorised outreach'
      WHEN v_open_support OR v_open_esc THEN 'Respond to open support/escalation case'
      WHEN v_is_staff THEN 'Internal team account'
      ELSE 'Available for support if customer opens a ticket or requests help registering a store'
    END;
    v_completed := jsonb_build_array(
      CASE WHEN v_has_display_name THEN 'Account name present' END,
      CASE WHEN v_has_phone THEN 'Verified phone present' END,
      CASE WHEN v_has_location THEN 'Location resolved' END
    );
    v_completed := coalesce((SELECT jsonb_agg(x) FROM jsonb_array_elements(v_completed) x WHERE x <> 'null'::jsonb), '[]'::jsonb);

    v_last_action_at := coalesce(
      v_existing.attention_last_action_at,
      v_existing.last_contact_at,
      v_existing.last_feedback_at,
      v_prof.created_at,
      now()
    );
    v_warning_at := v_last_action_at + make_interval(days => v_due_soon_day);
    v_due_at := v_last_action_at + make_interval(days => v_overdue_day);

    v_att_state := CASE
      WHEN coalesce(v_existing.customer_opted_out, false) OR coalesce(v_existing.do_not_contact, false) THEN 'opted_out'
      WHEN v_open_esc OR v_open_support THEN 'escalated'
      WHEN v_is_do_not_touch THEN 'do_not_touch'
      ELSE 'on_track'
    END;

    RETURN jsonb_build_object(
      'subject_kind', v_subject_kind,
      'is_staff', v_is_staff,
      'lifecycle_stage', v_stage,
      'stage_group', v_group,
      'stage_reason', v_reason,
      'completed_requirements', v_completed,
      'outstanding_requirements', v_outstanding,
      'customer_blocker', v_cust_blocker,
      'zitro_blocker', v_zitro_blocker,
      'next_recommended_action', v_next_action,
      'attention_state', v_att_state,
      'attention_last_action_at', v_last_action_at,
      'attention_warning_at', v_warning_at,
      'attention_due_at', v_due_at,
      'legacy_cs_status', CASE WHEN v_open_esc THEN 'support_escalation' WHEN v_existing.do_not_contact THEN 'do_not_contact' ELSE 'new_registration' END,
      'assigned_agent_id', v_assigned_agent,
      'resolved_country_code', v_loc.country_code,
      'resolved_region_id', v_loc.region_id,
      'resolved_city_id', v_loc.city_id,
      'resolved_locality_id', v_loc.locality_id,
      'location_source', v_loc.location_source,
      'has_open_escalation', v_open_esc,
      'has_open_support_case', v_open_support,
      'metrics_snapshot', jsonb_build_object(
        'has_display_name', v_has_display_name,
        'has_phone', v_has_phone,
        'has_location', v_has_location
      )
    );
  END IF;

  -- Seller evaluation
  SELECT st.*
    INTO v_store
    FROM public.storefronts st
   WHERE st.seller_id = v_seller.id
   ORDER BY st.updated_at DESC
   LIMIT 1;

  v_niche_name := v_seller.niche_name;
  v_has_display_name := btrim(coalesce(v_store.display_name, v_prof.display_name, '')) <> '';
  v_has_avatar := (v_store.avatar_media_id IS NOT NULL) OR (btrim(coalesce(v_store.logo_path, '')) <> '');
  v_has_cover := (v_store.cover_media_id IS NOT NULL);
  v_has_bio := btrim(coalesce(v_store.bio, '')) <> '';
  v_has_location := (v_loc.city_id IS NOT NULL OR v_loc.region_id IS NOT NULL OR v_store.city_id IS NOT NULL);
  v_has_phone := coalesce(v_seller.whatsapp_e164, v_seller.call_phone_e164, v_prof.phone, '') ~ '^\+[1-9][0-9]{7,14}$';

  v_setup_complete :=
    (NOT v_require_name OR v_has_display_name)
    AND (NOT v_require_avatar OR v_has_avatar)
    AND (NOT v_require_cover OR v_has_cover)
    AND (NOT v_require_bio OR v_has_bio)
    AND (NOT v_require_location OR v_has_location)
    AND (NOT v_require_phone OR v_has_phone)
    AND (v_seller.status = 'active');

  IF v_seller.mode = 'service' THEN
    v_min_qualifying := greatest(coalesce((v_cfg->'product_activation'->>'min_qualifying_services')::int, 1), 1);
    v_catalogue_target := greatest(
      coalesce(
        (v_cfg->'catalogue_growth'->'niche_targets'->>v_seller.niche_id::text)::int,
        (v_cfg->'catalogue_growth'->>'default_service_target')::int,
        3
      ),
      v_min_qualifying
    );

    SELECT
      count(*) FILTER (WHERE v.status = 'published' AND v.quota_paused_at IS NULL),
      count(*) FILTER (WHERE v.status = 'published' AND v.quota_paused_at IS NOT NULL),
      count(*) FILTER (WHERE v.status = 'published'),
      count(*) FILTER (
        WHERE v.status = 'published'
          AND length(btrim(v.title)) >= 3
          AND (v_count_sleeping OR v.quota_paused_at IS NULL)
      ),
      count(*) FILTER (WHERE v.status = 'published' AND v.quota_paused_at IS NULL AND length(btrim(v.title)) >= 3),
      count(*) FILTER (WHERE v.status = 'draft'),
      count(*) FILTER (WHERE v.status = 'rejected'),
      max(v.updated_at)
    INTO v_active_count, v_sleeping_count, v_published_total, v_qualifying_count, v_qualifying_visible_count, v_draft_count, v_rejected_count, v_last_inventory_at
    FROM public.services v
    WHERE v.seller_id = v_seller.id;
  ELSE
    v_min_qualifying := greatest(coalesce((v_cfg->'product_activation'->>'min_qualifying_products')::int, 2), 1);
    v_catalogue_target := greatest(
      coalesce(
        (v_cfg->'catalogue_growth'->'niche_targets'->>v_seller.niche_id::text)::int,
        (v_cfg->'catalogue_growth'->>'default_product_target')::int,
        12
      ),
      v_min_qualifying
    );

    SELECT
      count(*) FILTER (WHERE l.status = 'published' AND l.quota_paused_at IS NULL),
      count(*) FILTER (WHERE l.status = 'published' AND l.quota_paused_at IS NOT NULL),
      count(*) FILTER (WHERE l.status = 'published'),
      count(*) FILTER (
        WHERE l.status = 'published'
          AND length(btrim(l.title)) >= 3
          AND (
            NOT coalesce((v_cfg->'product_activation'->>'require_media')::boolean, true)
            OR EXISTS (SELECT 1 FROM public.listing_media lm WHERE lm.listing_id = l.id)
          )
          AND (v_count_sleeping OR l.quota_paused_at IS NULL)
      ),
      count(*) FILTER (
        WHERE l.status = 'published'
          AND l.quota_paused_at IS NULL
          AND length(btrim(l.title)) >= 3
          AND EXISTS (SELECT 1 FROM public.listing_media lm WHERE lm.listing_id = l.id)
      ),
      count(*) FILTER (WHERE l.status = 'draft'),
      count(*) FILTER (WHERE l.status = 'rejected'),
      max(l.updated_at)
    INTO v_active_count, v_sleeping_count, v_published_total, v_qualifying_count, v_qualifying_visible_count, v_draft_count, v_rejected_count, v_last_inventory_at
    FROM public.listings l
    WHERE l.seller_id = v_seller.id;
  END IF;

  SELECT coalesce(w.balance, 0), coalesce(w.reserved_balance, 0), greatest(coalesce(w.balance, 0) - coalesce(w.reserved_balance, 0), 0)
    INTO v_wallet_balance, v_wallet_reserved, v_wallet_spendable
    FROM public.wallets w
   WHERE w.user_id = p_owner_id
   LIMIT 1;

  SELECT EXISTS (
    SELECT 1 FROM public.coin_purchase_orders o
    WHERE o.user_id = p_owner_id
      AND o.status IN ('pending', 'processing', 'proof_submitted', 'under_review', 'awaiting_second_review')
  ) INTO v_pending_coin_order;

  SELECT EXISTS (
    SELECT 1 FROM public.seller_account_promotions sap WHERE sap.seller_id = v_seller.id AND sap.status = 'active'
  ) OR EXISTS (
    SELECT 1 FROM public.listing_promotions lp WHERE lp.seller_id = v_seller.id AND lp.status = 'active'
  ) OR EXISTS (
    SELECT 1 FROM public.coin_campaigns cc WHERE cc.seller_id = v_seller.id AND cc.status = 'active'
  ) INTO v_has_active_promo;

  SELECT EXISTS (
    SELECT 1 FROM public.seller_account_promotions sap WHERE sap.seller_id = v_seller.id AND sap.status IN ('paused', 'saved')
  ) OR EXISTS (
    SELECT 1 FROM public.listing_promotions lp WHERE lp.seller_id = v_seller.id AND lp.status IN ('paused', 'saved', 'exhausted')
  ) INTO v_has_paused_promo;

  v_is_protected_sub := coalesce(v_seller.keep_showroom_active, false)
    AND (v_seller.keep_showroom_active_until IS NULL OR v_seller.keep_showroom_active_until > now());

  SELECT EXISTS (
    SELECT 1 FROM public.seller_subscriptions ss
    JOIN public.plans pl ON pl.id = ss.plan_id
    WHERE ss.seller_id = v_seller.id
      AND ss.status = 'active'
      AND (ss.expires_at IS NULL OR ss.expires_at > now())
      AND coalesce(pl.amount_monthly, 0) > 0
  ) INTO v_has_legacy_paid_sub;

  SELECT count(*) INTO v_clicks_30d
    FROM public.promotion_click_events pce
   WHERE pce.seller_id = v_seller.id
     AND pce.status = 'charged'
     AND pce.created_at > now() - interval '30 days';

  -- Explicit Wallet & Promo completion condition (pending coin orders NEVER complete Stage 3)
  v_wallet_promo_complete :=
    (NOT v_require_wallet_or_promo)
    OR v_has_active_promo
    OR (v_allow_funded_without_promo AND v_wallet_spendable >= v_min_wallet_coins)
    OR (v_allow_legacy_exception AND (v_is_protected_sub OR v_has_legacy_paid_sub));

  -- Build completed & outstanding requirements lists
  v_completed := '[]'::jsonb;
  v_outstanding := '[]'::jsonb;

  IF v_has_display_name THEN v_completed := v_completed || '["Business name"]'::jsonb; ELSE v_outstanding := v_outstanding || '["Business name"]'::jsonb; END IF;
  IF v_has_avatar THEN v_completed := v_completed || '["Profile logo / photo"]'::jsonb; ELSE v_outstanding := v_outstanding || '["Profile logo / photo"]'::jsonb; END IF;
  IF v_has_cover THEN v_completed := v_completed || '["Cover banner image"]'::jsonb; ELSIF v_require_cover THEN v_outstanding := v_outstanding || '["Cover banner image"]'::jsonb; END IF;
  IF v_has_bio THEN v_completed := v_completed || '["Showroom bio"]'::jsonb; ELSIF v_require_bio THEN v_outstanding := v_outstanding || '["Showroom bio"]'::jsonb; END IF;
  IF v_has_location THEN v_completed := v_completed || '["Verified city / location"]'::jsonb; ELSE v_outstanding := v_outstanding || '["Verified city / location"]'::jsonb; END IF;
  IF v_has_phone THEN v_completed := v_completed || '["WhatsApp / phone contact"]'::jsonb; ELSE v_outstanding := v_outstanding || '["WhatsApp / phone contact"]'::jsonb; END IF;
  IF v_seller.status <> 'active' THEN v_outstanding := v_outstanding || '["Seller account active status"]'::jsonb; END IF;

  IF v_qualifying_count >= v_min_qualifying THEN
    v_completed := v_completed || jsonb_build_array(format('Activation minimum met (%s/%s)', v_qualifying_count, v_min_qualifying));
  ELSE
    v_outstanding := v_outstanding || jsonb_build_array(format('Upload %s more qualifying %s (%s/%s)', v_min_qualifying - v_qualifying_count, CASE WHEN v_seller.mode = 'service' THEN 'service(s)' ELSE 'product(s)' END, v_qualifying_count, v_min_qualifying));
  END IF;

  IF v_wallet_promo_complete THEN
    v_completed := v_completed || '["Wallet / promotion setup complete"]'::jsonb;
  ELSE
    IF v_wallet_spendable < v_min_wallet_coins THEN
      v_outstanding := v_outstanding || jsonb_build_array(format('Fund Zitro Wallet (%s+ Coins recommended)', v_min_wallet_coins));
    END IF;
    v_outstanding := v_outstanding || '["Enable Promote Listing"]'::jsonb;
  END IF;

  IF v_published_total >= v_catalogue_target THEN
    v_completed := v_completed || jsonb_build_array(format('Catalogue target reached (%s/%s)', v_published_total, v_catalogue_target));
  ELSE
    v_outstanding := v_outstanding || jsonb_build_array(format('Catalogue growth (%s/%s target items)', v_published_total, v_catalogue_target));
  END IF;

  -- Strict 6-Stage Deterministic Progression:
  -- 1. Business Setup -> 2. Product Activation -> 3. Wallet & Promo ->
  -- 4. Catalogue Growth -> 5. Visibility & Promo -> 6. Growth & Retention
  IF NOT v_setup_complete THEN
    v_stage := 'business_setup';
    IF v_seller.status <> 'active' THEN
      v_group := 'pending_review';
      v_zitro_blocker := format('Seller account status is %s', v_seller.status);
    ELSIF NOT v_has_location THEN
      v_group := 'missing_location';
      v_cust_blocker := 'Missing city or marketplace locality on storefront';
    ELSE
      v_group := 'incomplete_profile';
      v_cust_blocker := trim(both ', ' from concat_ws(', ',
        CASE WHEN NOT v_has_avatar THEN 'Missing logo/avatar' END,
        CASE WHEN v_require_cover AND NOT v_has_cover THEN 'Missing cover banner' END,
        CASE WHEN v_require_bio AND NOT v_has_bio THEN 'Missing bio' END,
        CASE WHEN NOT v_has_phone THEN 'Missing valid WhatsApp/phone' END
      ));
    END IF;
    v_reason := coalesce(v_cust_blocker, v_zitro_blocker, 'Showroom setup checklist incomplete');
    v_next_action := 'Help merchant complete profile photo, banner, bio and verified contact/location.';
    v_legacy_status := 'incomplete_showroom';

  ELSIF v_qualifying_count < v_min_qualifying THEN
    v_stage := 'product_activation';
    IF v_published_total = 0 AND v_draft_count = 0 THEN
      v_group := 'zero_products';
      v_cust_blocker := 'No products or services uploaded yet';
      v_next_action := 'Guide merchant through the Upload button to publish their first 2+ items with clear photos.';
    ELSIF v_published_total = 0 AND v_draft_count > 0 THEN
      v_group := 'draft_only';
      v_cust_blocker := format('%s draft(s) saved but not published yet', v_draft_count);
      v_next_action := 'Walk merchant through publishing their existing drafts.';
    ELSE
      v_group := 'below_minimum';
      v_cust_blocker := format('Only %s/%s qualifying item(s) uploaded', v_qualifying_count, v_min_qualifying);
      v_next_action := format('Encourage adding %s more item(s) with photos and prices.', v_min_qualifying - v_qualifying_count);
    END IF;
    v_reason := v_cust_blocker;
    v_legacy_status := 'completion_in_progress';

  ELSIF NOT v_wallet_promo_complete THEN
    -- Stage 3: Wallet & Promo (sleeping published stock already satisfied Stage 2 readiness)
    v_stage := 'wallet_promo';
    IF v_pending_coin_order THEN
      v_group := 'payment_pending';
      v_zitro_blocker := 'Pending Coin payment awaiting approval/settlement';
      v_reason := 'Coin purchase order submitted and pending verification (Wallet setup remains incomplete until settled)';
      v_next_action := 'Check Coin purchase submission and activate Promote Listing once Coins settle.';
      v_legacy_status := 'awaiting_payment';
    ELSIF v_has_paused_promo THEN
      v_group := 'promo_paused';
      v_cust_blocker := 'Promotion paused or coin budget exhausted';
      v_reason := format('Promotion is paused/exhausted (%s spendable Coins in wallet)', v_wallet_spendable);
      v_next_action := 'Assist seller with Coin top-up and resuming Promote Listing.';
      v_legacy_status := 'subscription_interested';
    ELSIF v_wallet_spendable > 0 THEN
      v_group := 'funded_not_promoted';
      v_cust_blocker := CASE
        WHEN v_wallet_spendable >= v_min_wallet_coins THEN 'Has Zitro Coins in wallet but Promote Listing is still OFF'
        ELSE format('Partial wallet balance (%s Coins) — top up & enable Promote Listing', v_wallet_spendable)
      END;
      v_reason := format('Wallet has %s Coins but promotion is not active (%s item(s) sleeping / %s published)', v_wallet_spendable, v_sleeping_count, v_published_total);
      v_next_action := 'Show merchant where to switch Promote Listing ON (starts unlocking extra sleeping items too).';
      v_legacy_status := 'subscription_interested';
    ELSE
      v_group := 'zero_balance';
      v_cust_blocker := CASE
        WHEN v_sleeping_count > 0 THEN format('Activation met (%s published, %s sleeping), 0 Coins & no active promo', v_published_total, v_sleeping_count)
        ELSE 'Activation met — zero Zitro Coins and no active promotion'
      END;
      v_reason := v_cust_blocker;
      v_next_action := 'Introduce Buy Coins packages and pay-per-click visibility to fund wallet and unlock full showroom.';
      v_legacy_status := 'free_showroom_complete';
    END IF;

  ELSIF v_published_total < v_catalogue_target THEN
    -- Stage 4: Catalogue Growth (only entered AFTER Wallet & Promo readiness or approved exception is satisfied)
    v_stage := 'catalogue_growth';
    IF v_sleeping_count > 0 THEN
      v_group := 'free_plan_sleeping';
      v_reason := format(
        '%s/%s published (%s active, %s sleeping stock preserved) — %s',
        v_published_total, v_catalogue_target, v_active_count, v_sleeping_count,
        CASE
          WHEN v_has_active_promo THEN format('promo active (%s Coins)', v_wallet_spendable)
          WHEN v_is_protected_sub OR v_has_legacy_paid_sub THEN 'legacy protection active'
          ELSE format('wallet balance %s Coins', v_wallet_spendable)
        END
      );
      v_next_action := format('Encourage uploading %s more %s toward the %s-item catalogue target.', v_catalogue_target - v_published_total, CASE WHEN v_seller.mode = 'service' THEN 'service(s)' ELSE 'product(s)' END, v_catalogue_target);
    ELSIF v_published_total >= greatest(v_catalogue_target - 3, v_min_qualifying) THEN
      v_group := 'near_target';
      v_reason := format(
        'Strong progress: %s/%s items published with %s — almost ready for Visibility & Promo stage',
        v_published_total, v_catalogue_target,
        CASE
          WHEN v_has_active_promo THEN format('active promo (%s Coins)', v_wallet_spendable)
          WHEN v_is_protected_sub OR v_has_legacy_paid_sub THEN 'legacy protection'
          ELSE format('wallet balance %s Coins', v_wallet_spendable)
        END
      );
      v_next_action := format('Help merchant upload final %s items to reach %s.', v_catalogue_target - v_published_total, v_catalogue_target);
    ELSE
      v_group := 'growing_catalogue';
      v_reason := format(
        '%s/%s items published (%s active, %s Coins, %s)',
        v_published_total, v_catalogue_target, v_active_count, v_wallet_spendable,
        CASE
          WHEN v_has_active_promo THEN 'promo active'
          WHEN v_is_protected_sub OR v_has_legacy_paid_sub THEN 'legacy protection'
          ELSE 'wallet funded'
        END
      );
      v_next_action := format('Coach merchant on growing catalogue from %s to %s items.', v_published_total, v_catalogue_target);
    END IF;
    v_legacy_status := CASE WHEN v_has_active_promo OR v_has_legacy_paid_sub OR v_is_protected_sub THEN 'paid_and_active' ELSE 'free_showroom_complete' END;

  ELSIF NOT (v_published_total >= v_catalogue_target AND v_clicks_30d >= v_low_clicks_threshold AND v_has_active_promo) THEN
    -- Stage 5: Visibility & Promo
    v_stage := 'visibility_promo';
    IF v_is_protected_sub OR v_has_legacy_paid_sub THEN
      v_group := 'legacy_protected';
      v_reason := format('Full catalogue (%s/%s) covered by legacy/protected status — transition to Zitro Coin promo when ready', v_published_total, v_catalogue_target);
      v_next_action := 'Respect legacy protection while introducing pay-per-click visibility tuning.';
    ELSIF coalesce(v_last_inventory_at, v_seller.created_at) < now() - make_interval(days => v_inactivity_days) THEN
      v_group := 'inactive_seller';
      v_reason := format('Full catalogue & active promo, but no updates in %s+ days (%s clicks/30d)', v_inactivity_days, v_clicks_30d);
      v_next_action := 'Encourage fresh inventory upload & tuner adjustment to improve click velocity.';
    ELSIF v_clicks_30d < v_low_clicks_threshold THEN
      v_group := 'low_clicks';
      v_reason := format('Full catalogue & promo active (%s Coins), only %s click(s) in 30 days', v_wallet_spendable, v_clicks_30d);
      v_next_action := 'Review titles, lead photos, location tags & Promote Listing speed.';
    ELSE
      v_group := 'promo_healthy';
      v_reason := format('Full catalogue (%s/%s) with %s clicks/30d and %s Coins', v_published_total, v_catalogue_target, v_clicks_30d, v_wallet_spendable);
      v_next_action := 'Maintain momentum and monitor Coin balance.';
    END IF;
    v_legacy_status := 'paid_and_active';

  ELSE
    -- Stage 6: Growth & Retention (Founder-restricted accounts cleanly grouped in do_not_touch)
    v_stage := 'growth_retention';
    IF v_is_do_not_touch THEN
      v_group := 'do_not_touch';
      v_reason := coalesce(nullif(btrim(v_existing.protected_reason), ''), 'Founder Do Not Touch restriction active');
      v_next_action := 'Do Not Touch enforced — outreach disabled unless Founder grants explicit Contact Authorisation.';
    ELSIF coalesce(v_last_inventory_at, v_seller.created_at) < now() - make_interval(days => v_dormancy_days) THEN
      v_group := 'dormancy_risk';
      v_reason := format('Established showroom with no inventory updates in %s+ days', v_dormancy_days);
      v_next_action := 'Check in on stock availability, pricing freshness, and seasonal collections.';
    ELSIF v_sleeping_count = 0 AND v_wallet_spendable >= v_min_wallet_coins THEN
      v_group := 'top_performer';
      v_reason := format('%s items published, %s clicks in 30d, wallet healthy (%s Coins)', v_published_total, v_clicks_30d, v_wallet_spendable);
      v_next_action := 'Maintain quarterly growth relationship and highlight campaign performance.';
    ELSE
      v_group := 'scaling_inventory';
      v_reason := format('%s items live/stored with active promotion', v_published_total);
      v_next_action := 'Support bulk organization, seasonal categories, and Coin headroom.';
    END IF;
    v_legacy_status := 'paid_and_active';
  END IF;

  IF v_is_do_not_touch AND v_stage <> 'growth_retention' THEN
    v_next_action := format(
      'Founder Do Not Touch: %s (stage preserved: %s; outreach restricted without authorisation)',
      coalesce(nullif(btrim(v_existing.protected_reason), ''), 'Restricted account'),
      replace(v_stage, '_', ' ')
    );
  END IF;

  -- Attention / escalation timing clock (preserve existing baseline cleanly)
  IF coalesce((v_cfg->'attention'->>'use_stage_specific_intervals')::boolean, false) THEN
    v_interval_days := greatest(coalesce((v_cfg->'attention'->'stage_intervals'->>v_stage)::int, v_interval_days), 1);
  END IF;

  v_last_action_at := coalesce(
    v_existing.attention_last_action_at,
    v_existing.last_contact_at,
    v_existing.last_feedback_at,
    v_seller.created_at,
    v_prof.created_at,
    now()
  );
  v_warning_at := v_last_action_at + make_interval(days => least(v_due_soon_day, greatest(v_interval_days - 1, 1)));
  v_due_at := v_last_action_at + make_interval(days => v_interval_days);
  IF v_next_pending_fu IS NOT NULL AND v_next_pending_fu < v_due_at THEN
    v_due_at := v_next_pending_fu;
    v_warning_at := least(v_warning_at, v_due_at - interval '2 days');
  END IF;

  v_att_state := CASE
    WHEN coalesce(v_existing.customer_opted_out, false) OR coalesce(v_existing.do_not_contact, false) THEN 'opted_out'
    WHEN v_open_esc OR v_open_support THEN 'escalated'
    WHEN v_is_do_not_touch THEN 'do_not_touch'
    WHEN now() >= v_due_at THEN 'overdue'
    WHEN now() >= v_warning_at THEN 'due_soon'
    ELSE 'on_track'
  END;

  IF v_open_esc OR v_open_support THEN
    v_legacy_status := 'support_escalation';
  ELSIF coalesce(v_existing.customer_opted_out, false) OR coalesce(v_existing.do_not_contact, false) THEN
    v_legacy_status := 'do_not_contact';
  END IF;

  RETURN jsonb_build_object(
    'subject_kind', v_subject_kind,
    'is_staff', v_is_staff,
    'lifecycle_stage', v_stage,
    'stage_group', v_group,
    'stage_reason', v_reason,
    'completed_requirements', v_completed,
    'outstanding_requirements', v_outstanding,
    'customer_blocker', v_cust_blocker,
    'zitro_blocker', v_zitro_blocker,
    'next_recommended_action', v_next_action,
    'attention_state', v_att_state,
    'attention_last_action_at', v_last_action_at,
    'attention_warning_at', v_warning_at,
    'attention_due_at', v_due_at,
    'legacy_cs_status', v_legacy_status,
    'assigned_agent_id', v_assigned_agent,
    'resolved_country_code', v_loc.country_code,
    'resolved_region_id', v_loc.region_id,
    'resolved_city_id', v_loc.city_id,
    'resolved_locality_id', v_loc.locality_id,
    'location_source', v_loc.location_source,
    'has_open_escalation', v_open_esc,
    'has_open_support_case', v_open_support,
    'metrics_snapshot', jsonb_build_object(
      'seller_id', v_seller.id,
      'niche_name', v_niche_name,
      'setup_complete', v_setup_complete,
      'has_display_name', v_has_display_name,
      'has_avatar', v_has_avatar,
      'has_cover', v_has_cover,
      'has_bio', v_has_bio,
      'has_location', v_has_location,
      'has_phone', v_has_phone,
      'active_count', v_active_count,
      'sleeping_count', v_sleeping_count,
      'published_total', v_published_total,
      'qualifying_count', v_qualifying_count,
      'qualifying_visible_count', v_qualifying_visible_count,
      'draft_count', v_draft_count,
      'rejected_count', v_rejected_count,
      'min_qualifying', v_min_qualifying,
      'catalogue_target', v_catalogue_target,
      'wallet_balance', v_wallet_balance,
      'wallet_reserved', v_wallet_reserved,
      'wallet_spendable', v_wallet_spendable,
      'pending_coin_order', v_pending_coin_order,
      'has_active_promo', v_has_active_promo,
      'has_paused_promo', v_has_paused_promo,
      'has_legacy_paid_sub', v_has_legacy_paid_sub,
      'is_protected_sub', v_is_protected_sub,
      'wallet_promo_complete', v_wallet_promo_complete,
      'clicks_30d', v_clicks_30d,
      'last_inventory_at', v_last_inventory_at
    )
  );
END;
$$;

-- 8. Update worker so Founder Do Not Touch stays 'do_not_touch' (never reverted to 'completed' or notified)
CREATE OR REPLACE FUNCTION public.run_customer_service_attention_worker()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cfg jsonb := public._cs_active_config();
  v_row record;
  v_updated int := 0;
  v_notified int := 0;
  v_cooldown_hours int := greatest(coalesce((v_cfg->'attention'->>'notification_cooldown_hours')::int, 24), 1);
BEGIN
  WITH computed AS (
    SELECT
      wf.business_owner_id,
      wf.assigned_agent_id,
      wf.attention_state AS prev_state,
      CASE
        WHEN wf.customer_opted_out OR wf.do_not_contact THEN 'opted_out'
        WHEN wf.has_open_escalation OR wf.has_open_support_case THEN 'escalated'
        WHEN wf.is_protected THEN 'do_not_touch'
        WHEN now() >= coalesce(
          least(wf.attention_due_at, (SELECT min(fu.scheduled_at) FROM public.customer_service_follow_ups fu WHERE fu.target_user_id = wf.business_owner_id AND fu.status = 'pending')),
          wf.attention_due_at
        ) THEN 'overdue'
        WHEN now() >= wf.attention_warning_at THEN 'due_soon'
        ELSE 'on_track'
      END AS next_state
    FROM public.customer_service_workflow_states wf
  ),
  upd AS (
    UPDATE public.customer_service_workflow_states wf
       SET attention_state = c.next_state,
           attention_is_unread = CASE
             WHEN wf.is_protected THEN false
             WHEN c.next_state IN ('due_soon', 'overdue', 'escalated') AND c.prev_state IS DISTINCT FROM c.next_state
             THEN true ELSE wf.attention_is_unread
           END,
           updated_at = now()
      FROM computed c
     WHERE wf.business_owner_id = c.business_owner_id
       AND wf.attention_state IS DISTINCT FROM c.next_state
    RETURNING wf.business_owner_id
  )
  SELECT count(*) INTO v_updated FROM upd;

  FOR v_row IN
    WITH ranked AS (
      SELECT
        wf.business_owner_id,
        wf.assigned_agent_id,
        wf.lifecycle_stage,
        wf.stage_group,
        wf.attention_state,
        wf.next_recommended_action,
        wf.stage_reason,
        coalesce(st.display_name, p.display_name, 'Customer') AS target_label,
        row_number() OVER (
          PARTITION BY wf.assigned_agent_id
          ORDER BY
            CASE wf.attention_state WHEN 'escalated' THEN 1 WHEN 'overdue' THEN 2 WHEN 'due_soon' THEN 3 ELSE 4 END,
            wf.attention_due_at ASC NULLS LAST
        ) AS rn
      FROM public.customer_service_workflow_states wf
      JOIN public.customer_service_assignments a
        ON a.agent_user_id = wf.assigned_agent_id AND a.is_enabled = true AND a.revoked_at IS NULL
      JOIN public.profiles p ON p.id = wf.business_owner_id
      LEFT JOIN public.sellers s ON s.owner_id = wf.business_owner_id
      LEFT JOIN public.storefronts st ON st.seller_id = s.id
      WHERE wf.subject_kind <> 'customer'
        AND wf.customer_opted_out = false
        AND wf.do_not_contact = false
        AND wf.is_protected = false
        AND wf.attention_state IN ('escalated', 'overdue', 'due_soon')
        AND NOT EXISTS (
          SELECT 1 FROM public.notifications n
          WHERE n.user_id = wf.assigned_agent_id
            AND n.entity_type = 'customer_service_attention'
            AND n.entity_id = wf.business_owner_id
            AND n.created_at > now() - make_interval(hours => v_cooldown_hours)
        )
    )
    SELECT * FROM ranked WHERE rn <= 5
  LOOP
    INSERT INTO public.notifications (
      user_id, type, title, body, entity_type, entity_id, category, action_url, idempotency_key, metadata
    ) VALUES (
      v_row.assigned_agent_id,
      'cs_attention',
      CASE v_row.attention_state
        WHEN 'escalated' THEN 'Urgent Case: ' || v_row.target_label
        WHEN 'overdue' THEN 'Attention Due: ' || v_row.target_label
        ELSE 'Follow-up Due Soon: ' || v_row.target_label
      END,
      left(format('%s — %s', replace(v_row.lifecycle_stage, '_', ' '), coalesce(nullif(v_row.next_recommended_action, ''), v_row.stage_reason)), 180),
      'customer_service_attention',
      v_row.business_owner_id,
      'zitro',
      '/customer-service?focus=' || v_row.business_owner_id::text,
      'cs_att:' || v_row.assigned_agent_id::text || ':' || v_row.business_owner_id::text || ':' || v_row.attention_state || ':' || to_char(date_trunc('day', now()), 'YYYYMMDD'),
      jsonb_build_object('lifecycle_stage', v_row.lifecycle_stage, 'attention_state', v_row.attention_state, 'stage_group', v_row.stage_group)
    )
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
    v_notified := v_notified + 1;
  END LOOP;

  RETURN jsonb_build_object('attention_updated', v_updated, 'notifications_dispatched', v_notified);
END;
$$;

-- 9. Update Workspace Summary & Stage Directory + Profile Dossier RPCs cleanly
CREATE OR REPLACE FUNCTION public.cs_stage_workspace_summary()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_is_admin boolean := public.is_admin();
  v_is_owner boolean := public.is_owner();
  v_cfg jsonb := public._cs_active_config();
  v_cs_display_name text;
  v_stages jsonb;
  v_support_groups jsonb;
  v_counters jsonb;
  v_overview jsonb;
  v_include_customers boolean := coalesce((v_cfg->'attention'->>'include_non_sellers_in_stage_queues')::boolean, false);
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN
    RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED';
  END IF;

  SELECT nullif(btrim(p.customer_service_display_name), '')
    INTO v_cs_display_name
    FROM public.profiles p WHERE p.id = a.agent_user_id;

  WITH scoped AS (
    SELECT wf.*
      FROM public.customer_service_workflow_states wf
     WHERE wf.business_owner_id <> a.agent_user_id
       AND public._cs_in_scope_v2(
         a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id
       )
  ),
  stage_rows AS (
    SELECT
      st.key,
      st.display_label,
      st.description,
      st.sort_order,
      st.is_visible,
      (SELECT count(*) FROM scoped s WHERE s.lifecycle_stage = st.key AND (v_include_customers OR s.subject_kind <> 'customer')) AS total_count,
      (SELECT count(*) FROM scoped s WHERE s.lifecycle_stage = st.key AND (v_include_customers OR s.subject_kind <> 'customer') AND s.attention_state = 'overdue') AS overdue_count,
      (SELECT count(*) FROM scoped s WHERE s.lifecycle_stage = st.key AND (v_include_customers OR s.subject_kind <> 'customer') AND s.attention_state = 'due_soon') AS due_soon_count,
      (SELECT count(*) FROM scoped s WHERE s.lifecycle_stage = st.key AND (v_include_customers OR s.subject_kind <> 'customer') AND s.attention_is_unread = true) AS unread_count,
      (SELECT count(*) FROM scoped s WHERE s.lifecycle_stage = st.key AND (v_include_customers OR s.subject_kind <> 'customer') AND s.attention_state = 'escalated') AS escalated_count,
      (
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'group_key', g.group_key,
          'display_label', g.display_label,
          'description', g.description,
          'count', (SELECT count(*) FROM scoped s WHERE s.lifecycle_stage = st.key AND s.stage_group = g.group_key AND (v_include_customers OR s.subject_kind <> 'customer'))
        ) ORDER BY g.sort_order, g.display_label), '[]'::jsonb)
        FROM public.cs_lifecycle_groups g
        WHERE g.stage_key = st.key AND g.is_active = true
      ) AS groups
    FROM public.cs_lifecycle_stages st
    WHERE st.is_visible = true
    ORDER BY st.sort_order
  )
  SELECT coalesce(jsonb_agg(to_jsonb(sr)), '[]'::jsonb) INTO v_stages FROM stage_rows sr;

  WITH scoped_support AS (
    SELECT wf.*
      FROM public.customer_service_workflow_states wf
     WHERE wf.business_owner_id <> a.agent_user_id
       AND public._cs_in_scope_v2(
         a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id
       )
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'group_key', g.group_key,
    'display_label', g.display_label,
    'description', g.description,
    'count', (
      CASE g.group_key
        WHEN 'open_support_case' THEN (SELECT count(*) FROM scoped_support s WHERE s.has_open_support_case = true)
        WHEN 'active_escalation' THEN (SELECT count(*) FROM scoped_support s WHERE s.has_open_escalation = true)
        WHEN 'customer_account' THEN (SELECT count(*) FROM scoped_support s WHERE s.subject_kind = 'customer')
        WHEN 'opted_out' THEN (SELECT count(*) FROM scoped_support s WHERE s.customer_opted_out = true OR s.do_not_contact = true)
        ELSE 0
      END
    )
  ) ORDER BY g.sort_order), '[]'::jsonb)
  INTO v_support_groups
  FROM public.cs_lifecycle_groups g
  WHERE g.stage_key = 'customer_support' AND g.is_active = true;

  SELECT jsonb_build_object(
    'follow_ups_due_today', (
      SELECT count(*) FROM public.customer_service_follow_ups fu
      WHERE fu.agent_user_id = a.agent_user_id AND fu.status = 'pending'
        AND fu.scheduled_at >= date_trunc('day', now()) AND fu.scheduled_at < date_trunc('day', now()) + interval '1 day'
    ),
    'follow_ups_overdue', (
      SELECT count(*) FROM public.customer_service_follow_ups fu
      WHERE fu.agent_user_id = a.agent_user_id AND fu.status = 'pending' AND fu.scheduled_at < now()
    ),
    'follow_ups_upcoming', (
      SELECT count(*) FROM public.customer_service_follow_ups fu
      WHERE fu.agent_user_id = a.agent_user_id AND fu.status = 'pending' AND fu.scheduled_at >= date_trunc('day', now()) + interval '1 day'
    ),
    'open_escalations', (
      SELECT count(*) FROM public.customer_service_escalations esc
      WHERE (esc.agent_user_id = a.agent_user_id OR v_is_admin)
        AND esc.status IN ('open', 'under_review', 'assigned', 'awaiting_info')
    ),
    'open_support_cases', (
      SELECT count(*) FROM public.support_cases sc
      WHERE sc.status IN ('new', 'open', 'in_progress', 'awaiting_customer', 'awaiting_support', 'escalated')
    ),
    'unread_total', (
      SELECT count(*) FROM public.customer_service_workflow_states wf
      WHERE wf.business_owner_id <> a.agent_user_id
        AND public._cs_in_scope_v2(a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id)
        AND wf.subject_kind <> 'customer' AND wf.attention_is_unread = true
    ),
    'due_soon_total', (
      SELECT count(*) FROM public.customer_service_workflow_states wf
      WHERE wf.business_owner_id <> a.agent_user_id
        AND public._cs_in_scope_v2(a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id)
        AND wf.subject_kind <> 'customer' AND wf.attention_state = 'due_soon'
    ),
    'overdue_total', (
      SELECT count(*) FROM public.customer_service_workflow_states wf
      WHERE wf.business_owner_id <> a.agent_user_id
        AND public._cs_in_scope_v2(a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id)
        AND wf.subject_kind <> 'customer' AND wf.attention_state = 'overdue'
    ),
    'do_not_touch_total', (
      SELECT count(*) FROM public.customer_service_workflow_states wf
      WHERE wf.business_owner_id <> a.agent_user_id
        AND public._cs_in_scope_v2(a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id)
        AND wf.is_protected = true
    ),
    'my_assigned_total', (
      SELECT count(*) FROM public.customer_service_workflow_states wf
      WHERE wf.assigned_agent_id = a.agent_user_id AND wf.subject_kind <> 'customer'
    )
  ) INTO v_counters;

  SELECT jsonb_build_object(
    'interactions_7d', (
      SELECT count(*) FROM public.cs_interaction_entries ie
      WHERE ie.actor_user_id = a.agent_user_id AND ie.entry_type = 'customer_interaction'
        AND ie.created_at > now() - interval '7 days'
    ),
    'interactions_30d', (
      SELECT count(*) FROM public.cs_interaction_entries ie
      WHERE ie.actor_user_id = a.agent_user_id AND ie.entry_type = 'customer_interaction'
        AND ie.created_at > now() - interval '30 days'
    ),
    'reached_30d', (
      SELECT count(*) FROM public.cs_interaction_entries ie
      WHERE ie.actor_user_id = a.agent_user_id AND ie.entry_type = 'customer_interaction'
        AND ie.outcome = 'reached' AND ie.created_at > now() - interval '30 days'
    ),
    'feedback_30d', (
      SELECT count(*) FROM public.cs_interaction_entries ie
      WHERE ie.actor_user_id = a.agent_user_id AND (ie.entry_type = 'customer_feedback' OR ie.feedback_category IS NOT NULL)
        AND ie.created_at > now() - interval '30 days'
    ),
    'completed_follow_ups_30d', (
      SELECT count(*) FROM public.customer_service_follow_ups fu
      WHERE fu.agent_user_id = a.agent_user_id AND fu.status = 'completed'
        AND fu.completed_at > now() - interval '30 days'
    ),
    'in_scope_businesses', (
      SELECT count(*) FROM public.customer_service_workflow_states wf
      WHERE wf.business_owner_id <> a.agent_user_id
        AND public._cs_in_scope_v2(a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id)
        AND wf.subject_kind <> 'customer'
    ),
    'on_track_count', (
      SELECT count(*) FROM public.customer_service_workflow_states wf
      WHERE wf.business_owner_id <> a.agent_user_id
        AND public._cs_in_scope_v2(a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id)
        AND wf.subject_kind <> 'customer' AND wf.attention_state = 'on_track'
    )
  ) INTO v_overview;

  RETURN jsonb_build_object(
    'identity', jsonb_build_object(
      'agent_user_id', a.agent_user_id,
      'is_agent', true,
      'is_admin', v_is_admin,
      'is_owner', v_is_owner,
      'cs_display_name', v_cs_display_name,
      'assignment_role', a.assignment_role,
      'country_codes', a.country_codes,
      'region_ids', a.region_ids,
      'region_names', ARRAY(SELECT g.name FROM public.regions g WHERE g.id = ANY (a.region_ids) ORDER BY g.name),
      'city_ids', a.city_ids,
      'city_names', ARRAY(SELECT ci.name FROM public.cities ci WHERE ci.id = ANY (a.city_ids) ORDER BY ci.name),
      'locality_ids', a.locality_ids,
      'locality_names', ARRAY(SELECT gl.name FROM public.geo_localities gl WHERE gl.id = ANY (a.locality_ids) ORDER BY gl.name)
    ),
    'stages', v_stages,
    'support_groups', v_support_groups,
    'counters', v_counters,
    'overview', v_overview,
    'settings_attention', v_cfg->'attention'
  );
END;
$$;

-- Drop 9-arg overload before creating backwards-compatible 10-arg function so no ambiguous overload exists
DROP FUNCTION IF EXISTS public.cs_stage_directory(text, text, text, text, boolean, text, integer, integer, boolean);

CREATE OR REPLACE FUNCTION public.cs_stage_directory(
  p_stage text DEFAULT NULL,
  p_group text DEFAULT NULL,
  p_subject_kind text DEFAULT NULL,
  p_attention text DEFAULT NULL,
  p_unread_only boolean DEFAULT false,
  p_q text DEFAULT NULL,
  p_limit integer DEFAULT 30,
  p_offset integer DEFAULT 0,
  p_support_view boolean DEFAULT false,
  p_protected_only boolean DEFAULT false
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
  v_limit int := least(greatest(coalesce(p_limit, 30), 1), 100);
  v_offset int := greatest(coalesce(p_offset, 0), 0);
  v_total bigint := 0;
  v_items jsonb := '[]'::jsonb;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;

  WITH base AS (
    SELECT
      wf.business_owner_id AS user_id,
      wf.subject_kind,
      coalesce(nullif(btrim(st.display_name), ''), nullif(btrim(p.display_name), ''), split_part(coalesce(u.email::text, ''), '@', 1), 'Unnamed') AS display_name,
      st.display_name AS store_name,
      st.slug AS store_slug,
      u.email::text AS email,
      coalesce(s.whatsapp_e164, s.call_phone_e164, p.phone) AS phone,
      wf.resolved_country_code AS country_code,
      rg.name AS region_name,
      ci.name AS city_name,
      gl.name AS locality_name,
      concat_ws(', ', nullif(gl.name, ''), nullif(ci.name, ''), nullif(rg.name, ''), nullif(wf.resolved_country_code, '')) AS location_label,
      wf.lifecycle_stage,
      st_cfg.display_label AS lifecycle_stage_label,
      wf.stage_group,
      coalesce(grp_cfg.display_label, initcap(replace(wf.stage_group, '_', ' '))) AS stage_group_label,
      wf.stage_reason,
      wf.completed_requirements,
      wf.outstanding_requirements,
      jsonb_array_length(coalesce(wf.completed_requirements, '[]'::jsonb)) AS completed_count,
      jsonb_array_length(coalesce(wf.completed_requirements, '[]'::jsonb)) + jsonb_array_length(coalesce(wf.outstanding_requirements, '[]'::jsonb)) AS total_req_count,
      wf.customer_blocker,
      wf.zitro_blocker,
      wf.next_recommended_action,
      wf.attention_state,
      wf.attention_is_unread,
      wf.attention_opened_at,
      wf.attention_last_action_at,
      wf.attention_warning_at,
      wf.attention_due_at,
      wf.stage_entered_at,
      wf.last_contact_at,
      wf.last_contact_outcome,
      wf.last_contact_channel,
      wf.last_feedback_category,
      wf.last_feedback_summary,
      wf.customer_opted_out,
      wf.do_not_contact,
      wf.is_protected,
      wf.protected_reason,
      wf.protected_by,
      coalesce(nullif(btrim(pb.display_name), ''), CASE WHEN wf.protected_by IS NOT NULL THEN 'Founder' END) AS protected_by_name,
      wf.protected_at,
      (
        SELECT jsonb_build_object(
          'id', ca.id,
          'allowed_channels', ca.allowed_channels,
          'is_single_use', ca.is_single_use,
          'status', ca.status,
          'reason', ca.reason,
          'expires_at', ca.expires_at,
          'launched_at', ca.launched_at
        )
        FROM public.cs_contact_authorisations ca
        WHERE ca.target_user_id = wf.business_owner_id
          AND ca.agent_user_id = a.agent_user_id
          AND ca.expires_at > now()
          AND (
            ca.status = 'active'
            OR (ca.status = 'launched' AND ca.is_single_use = true AND ca.launched_at > now() - interval '2 hours')
          )
        ORDER BY CASE ca.status WHEN 'launched' THEN 0 ELSE 1 END, ca.expires_at ASC
        LIMIT 1
      ) AS my_active_authorisation,
      wf.has_open_escalation,
      wf.has_open_support_case,
      wf.assigned_agent_id,
      coalesce(nullif(btrim(ag.customer_service_display_name), ''), ag.display_name) AS assigned_agent_name,
      wf.metrics_snapshot,
      coalesce((wf.metrics_snapshot->>'active_count')::int, 0) AS active_count,
      coalesce((wf.metrics_snapshot->>'sleeping_count')::int, 0) AS sleeping_count,
      coalesce((wf.metrics_snapshot->>'draft_count')::int, 0) AS draft_count,
      coalesce((wf.metrics_snapshot->>'rejected_count')::int, 0) AS rejected_count,
      coalesce((wf.metrics_snapshot->>'wallet_spendable')::bigint, 0) AS wallet_spendable,
      coalesce((wf.metrics_snapshot->>'has_active_promo')::boolean, false) AS has_active_promo,
      coalesce((wf.metrics_snapshot->>'pending_coin_order')::boolean, false) AS pending_coin_order,
      coalesce((wf.metrics_snapshot->>'clicks_30d')::int, 0) AS clicks_30d,
      wf.metrics_snapshot->>'niche_name' AS niche_name,
      p.created_at AS joined_at,
      wf.next_follow_up_at
    FROM public.customer_service_workflow_states wf
    JOIN public.profiles p ON p.id = wf.business_owner_id
    LEFT JOIN auth.users u ON u.id = wf.business_owner_id
    LEFT JOIN public.sellers s ON s.owner_id = wf.business_owner_id
    LEFT JOIN public.storefronts st ON st.seller_id = s.id
    LEFT JOIN public.regions rg ON rg.id = wf.resolved_region_id
    LEFT JOIN public.cities ci ON ci.id = wf.resolved_city_id
    LEFT JOIN public.geo_localities gl ON gl.id = wf.resolved_locality_id
    LEFT JOIN public.profiles ag ON ag.id = wf.assigned_agent_id
    LEFT JOIN public.profiles pb ON pb.id = wf.protected_by
    LEFT JOIN public.cs_lifecycle_stages st_cfg ON st_cfg.key = wf.lifecycle_stage
    LEFT JOIN public.cs_lifecycle_groups grp_cfg ON grp_cfg.stage_key = wf.lifecycle_stage AND grp_cfg.group_key = wf.stage_group
    WHERE wf.business_owner_id <> a.agent_user_id
      AND public._cs_in_scope_v2(
        a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id
      )
      AND (
        CASE
          WHEN coalesce(p_protected_only, false) THEN wf.is_protected = true
          WHEN p_support_view THEN (
            wf.subject_kind = 'customer'
            OR wf.has_open_support_case = true
            OR wf.has_open_escalation = true
            OR wf.customer_opted_out = true
            OR wf.do_not_contact = true
          )
          ELSE (
            (p_subject_kind IS NOT NULL AND wf.subject_kind = p_subject_kind)
            OR (p_subject_kind IS NULL AND wf.subject_kind <> 'customer')
          )
        END
      )
      AND (coalesce(p_protected_only, false) OR p_stage IS NULL OR p_stage = '' OR wf.lifecycle_stage = p_stage)
      AND (
        coalesce(p_protected_only, false)
        OR p_group IS NULL OR p_group = ''
        OR (
          CASE WHEN p_support_view THEN
            (p_group = 'open_support_case' AND wf.has_open_support_case = true)
            OR (p_group = 'active_escalation' AND wf.has_open_escalation = true)
            OR (p_group = 'customer_account' AND wf.subject_kind = 'customer')
            OR (p_group = 'opted_out' AND (wf.customer_opted_out OR wf.do_not_contact))
          ELSE
            wf.stage_group = p_group
          END
        )
      )
      AND (p_attention IS NULL OR p_attention = '' OR wf.attention_state = p_attention)
      AND (NOT coalesce(p_unread_only, false) OR wf.attention_is_unread = true)
      AND (
        v_q IS NULL
        OR st.display_name ILIKE '%' || v_q || '%'
        OR p.display_name ILIKE '%' || v_q || '%'
        OR u.email ILIKE '%' || v_q || '%'
        OR coalesce(s.whatsapp_e164, p.phone, '') ILIKE '%' || v_q || '%'
        OR coalesce(ci.name, '') ILIKE '%' || v_q || '%'
        OR coalesce(gl.name, '') ILIKE '%' || v_q || '%'
        OR coalesce(st.slug, '') ILIKE '%' || v_q || '%'
      )
  ),
  counted AS (
    SELECT b.*, count(*) OVER () AS full_count
    FROM base b
    ORDER BY
      CASE b.attention_state
        WHEN 'escalated' THEN 1
        WHEN 'overdue' THEN 2
        WHEN 'due_soon' THEN 3
        WHEN 'on_track' THEN 4
        WHEN 'completed' THEN 5
        WHEN 'do_not_touch' THEN 6
        ELSE 7
      END ASC,
      b.attention_is_unread DESC,
      b.attention_due_at ASC NULLS LAST,
      b.last_contact_at ASC NULLS FIRST,
      b.joined_at DESC
    LIMIT v_limit OFFSET v_offset
  )
  SELECT
    coalesce(max(c.full_count), 0),
    coalesce(jsonb_agg(to_jsonb(c) - 'full_count'), '[]'::jsonb)
  INTO v_total, v_items
  FROM counted c;

  RETURN jsonb_build_object(
    'items', v_items,
    'total_count', v_total,
    'limit', v_limit,
    'offset', v_offset
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.cs_customer_profile_dossier(p_target uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_is_admin boolean := public.is_admin();
  v_is_owner boolean := public.is_owner();
  v_wf record;
  v_identity jsonb;
  v_progress jsonb;
  v_situation jsonb;
  v_timeline jsonb;
  v_follow_ups jsonb;
  v_escalations jsonb;
  v_support_cases jsonb;
  v_stage_history jsonb;
  v_auths jsonb;
  v_protection_logs jsonb;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT v_is_admin THEN
    RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED';
  END IF;

  SELECT * INTO v_wf FROM public.customer_service_workflow_states WHERE business_owner_id = p_target;
  IF v_wf.business_owner_id IS NULL THEN
    RAISE EXCEPTION 'CUSTOMER_LIFECYCLE_NOT_FOUND';
  END IF;

  IF NOT v_is_admin AND (
    p_target = a.agent_user_id
    OR NOT public._cs_in_scope_v2(
      a, v_wf.resolved_country_code, v_wf.resolved_region_id, v_wf.resolved_city_id, v_wf.resolved_locality_id
    )
  ) THEN
    RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE';
  END IF;

  SELECT jsonb_build_object(
    'user_id', p.id,
    'subject_kind', v_wf.subject_kind,
    'display_name', p.display_name,
    'email', u.email::text,
    'phone', coalesce(s.whatsapp_e164, s.call_phone_e164, p.phone),
    'whatsapp_e164', s.whatsapp_e164,
    'call_phone_e164', coalesce(s.call_phone_e164, p.phone),
    'seller_id', s.id,
    'seller_status', s.status::text,
    'is_verified', coalesce(s.is_verified, false),
    'niche_name', n.name,
    'store_name', st.display_name,
    'store_slug', st.slug,
    'store_bio', st.bio,
    'country_code', v_wf.resolved_country_code,
    'region_name', rg.name,
    'city_name', ci.name,
    'locality_name', gl.name,
    'location_source', v_wf.location_source,
    'assigned_agent_id', v_wf.assigned_agent_id,
    'assigned_agent_name', coalesce(nullif(btrim(ag.customer_service_display_name), ''), ag.display_name),
    'marketer_name', mp_prof.display_name,
    'acquisition_code', mba.acquisition_code_used,
    'customer_opted_out', v_wf.customer_opted_out OR v_wf.do_not_contact,
    'is_protected', v_wf.is_protected,
    'protected_reason', v_wf.protected_reason,
    'protected_by', v_wf.protected_by,
    'protected_by_name', coalesce(nullif(btrim(pb.display_name), ''), CASE WHEN v_wf.protected_by IS NOT NULL THEN 'Founder' END),
    'protected_at', v_wf.protected_at,
    'can_manage_do_not_touch', v_is_owner,
    'my_active_authorisation', (
      SELECT jsonb_build_object(
        'id', ca.id,
        'allowed_channels', ca.allowed_channels,
        'is_single_use', ca.is_single_use,
        'status', ca.status,
        'reason', ca.reason,
        'expires_at', ca.expires_at,
        'launched_at', ca.launched_at,
        'launched_channel', ca.launched_channel
      )
      FROM public.cs_contact_authorisations ca
      WHERE ca.target_user_id = p_target
        AND ca.agent_user_id = auth.uid()
        AND ca.expires_at > now()
        AND (
          ca.status = 'active'
          OR (ca.status = 'launched' AND ca.is_single_use = true AND ca.launched_at > now() - interval '2 hours')
        )
      ORDER BY CASE ca.status WHEN 'launched' THEN 0 ELSE 1 END, ca.expires_at ASC
      LIMIT 1
    ),
    'joined_at', p.created_at
  )
  INTO v_identity
  FROM public.profiles p
  LEFT JOIN auth.users u ON u.id = p.id
  LEFT JOIN public.sellers s ON s.owner_id = p.id
  LEFT JOIN public.niches n ON n.id = s.niche_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  LEFT JOIN public.regions rg ON rg.id = v_wf.resolved_region_id
  LEFT JOIN public.cities ci ON ci.id = v_wf.resolved_city_id
  LEFT JOIN public.geo_localities gl ON gl.id = v_wf.resolved_locality_id
  LEFT JOIN public.profiles ag ON ag.id = v_wf.assigned_agent_id
  LEFT JOIN public.profiles pb ON pb.id = v_wf.protected_by
  LEFT JOIN public.marketer_business_attributions mba ON mba.owner_user_id = p.id
  LEFT JOIN public.marketer_profiles mp ON mp.id = mba.marketer_id
  LEFT JOIN public.profiles mp_prof ON mp_prof.id = mp.user_id
  WHERE p.id = p_target;

  SELECT jsonb_build_object(
    'metrics', v_wf.metrics_snapshot,
    'account_promo', (
      SELECT to_jsonb(sap) FROM public.seller_account_promotions sap
      JOIN public.sellers s ON s.id = sap.seller_id
      WHERE s.owner_id = p_target LIMIT 1
    ),
    'recent_coin_orders', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', o.id,
        'total_coins', o.total_coins,
        'price_amount', o.price_amount,
        'currency_code', o.currency_code,
        'status', o.status,
        'created_at', o.created_at
      ) ORDER BY o.created_at DESC), '[]'::jsonb)
      FROM (
        SELECT id, total_coins, price_amount, currency_code, status, created_at
        FROM public.coin_purchase_orders
        WHERE user_id = p_target
        ORDER BY created_at DESC LIMIT 5
      ) o
    )
  ) INTO v_progress;

  v_situation := jsonb_build_object(
    'lifecycle_stage', v_wf.lifecycle_stage,
    'stage_label', coalesce((SELECT display_label FROM public.cs_lifecycle_stages WHERE key = v_wf.lifecycle_stage), v_wf.lifecycle_stage),
    'stage_group', v_wf.stage_group,
    'stage_group_label', coalesce((SELECT display_label FROM public.cs_lifecycle_groups WHERE stage_key = v_wf.lifecycle_stage AND group_key = v_wf.stage_group), replace(v_wf.stage_group, '_', ' ')),
    'stage_reason', v_wf.stage_reason,
    'completed_requirements', v_wf.completed_requirements,
    'outstanding_requirements', v_wf.outstanding_requirements,
    'customer_blocker', v_wf.customer_blocker,
    'zitro_blocker', v_wf.zitro_blocker,
    'next_recommended_action', v_wf.next_recommended_action,
    'stage_entered_at', v_wf.stage_entered_at,
    'attention_state', v_wf.attention_state,
    'attention_is_unread', v_wf.attention_is_unread,
    'attention_opened_at', v_wf.attention_opened_at,
    'attention_last_action_at', v_wf.attention_last_action_at,
    'attention_warning_at', v_wf.attention_warning_at,
    'attention_due_at', v_wf.attention_due_at,
    'last_evaluated_at', v_wf.last_evaluated_at
  );

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', ie.id,
    'entry_type', ie.entry_type,
    'actor_user_id', ie.actor_user_id,
    'actor_display_name', ie.actor_display_name,
    'channel', ie.channel,
    'outcome', ie.outcome,
    'feedback_category', ie.feedback_category,
    'lifecycle_stage', ie.lifecycle_stage,
    'stage_group', ie.stage_group,
    'summary', ie.summary,
    'details', ie.details,
    'follow_up_id', ie.follow_up_id,
    'escalation_id', ie.escalation_id,
    'corrects_entry_id', ie.corrects_entry_id,
    'created_at', ie.created_at
  ) ORDER BY ie.created_at DESC), '[]'::jsonb)
  INTO v_timeline
  FROM (
    SELECT * FROM public.cs_interaction_entries
    WHERE target_user_id = p_target
    ORDER BY created_at DESC
    LIMIT 60
  ) ie;

  SELECT coalesce(jsonb_agg(to_jsonb(fu) ORDER BY fu.created_at DESC), '[]'::jsonb)
    INTO v_follow_ups
    FROM (
      SELECT id, scheduled_at, preferred_time, reason, stage, status, completed_at, outcome, notes, created_at
      FROM public.customer_service_follow_ups
      WHERE target_user_id = p_target
      ORDER BY created_at DESC LIMIT 20
    ) fu;

  SELECT coalesce(jsonb_agg(to_jsonb(esc) ORDER BY esc.created_at DESC), '[]'::jsonb)
    INTO v_escalations
    FROM (
      SELECT id, case_number, category, priority, status, title, description, transaction_reference, resolution_notes, resolved_at, created_at
      FROM public.customer_service_escalations
      WHERE target_user_id = p_target
      ORDER BY created_at DESC LIMIT 20
    ) esc;

  SELECT coalesce(jsonb_agg(to_jsonb(sc) ORDER BY sc.created_at DESC), '[]'::jsonb)
    INTO v_support_cases
    FROM (
      SELECT sc.id, sc.reference_code, sc.category, sc.subject, sc.initial_message, sc.status, sc.preferred_contact_method, sc.created_at, sc.resolved_at
      FROM public.support_cases sc
      WHERE sc.user_id = p_target
         OR sc.seller_id IN (SELECT id FROM public.sellers WHERE owner_id = p_target)
      ORDER BY sc.created_at DESC LIMIT 10
    ) sc;

  SELECT coalesce(jsonb_agg(to_jsonb(sh) ORDER BY sh.created_at DESC), '[]'::jsonb)
    INTO v_stage_history
    FROM (
      SELECT id, from_stage, to_stage, from_group, to_group, reason, trigger_source, created_at
      FROM public.cs_stage_history
      WHERE business_owner_id = p_target
      ORDER BY created_at DESC LIMIT 30
    ) sh;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', ca.id,
    'agent_user_id', ca.agent_user_id,
    'agent_name', coalesce(nullif(btrim(rp.customer_service_display_name), ''), rp.display_name),
    'granted_by_name', coalesce(nullif(btrim(gp.display_name), ''), 'Founder'),
    'reason', ca.reason,
    'allowed_channels', ca.allowed_channels,
    'is_single_use', ca.is_single_use,
    'status', CASE WHEN ca.status IN ('active', 'launched') AND ca.expires_at <= now() THEN 'expired' ELSE ca.status END,
    'expires_at', ca.expires_at,
    'launched_at', ca.launched_at,
    'used_at', ca.used_at,
    'revoked_at', ca.revoked_at,
    'created_at', ca.created_at
  ) ORDER BY ca.created_at DESC), '[]'::jsonb)
  INTO v_auths
  FROM public.cs_contact_authorisations ca
  LEFT JOIN public.profiles rp ON rp.id = ca.agent_user_id
  LEFT JOIN public.profiles gp ON gp.id = ca.granted_by
  WHERE ca.target_user_id = p_target
    AND (v_is_owner OR ca.agent_user_id = auth.uid());

  IF v_is_owner THEN
    SELECT coalesce(jsonb_agg(jsonb_build_object(
      'id', al.id,
      'action_type', al.action_type,
      'actor_name', al.actor_name,
      'agent_user_id', al.agent_user_id,
      'reason', al.reason,
      'details', al.details,
      'created_at', al.created_at
    ) ORDER BY al.created_at DESC), '[]'::jsonb)
    INTO v_protection_logs
    FROM (
      SELECT * FROM public.cs_protection_audit_logs
      WHERE target_user_id = p_target
      ORDER BY created_at DESC LIMIT 20
    ) al;
  ELSE
    v_protection_logs := '[]'::jsonb;
  END IF;

  RETURN jsonb_build_object(
    'identity', v_identity,
    'progress', v_progress,
    'situation', v_situation,
    'timeline', v_timeline,
    'follow_ups', v_follow_ups,
    'escalations', v_escalations,
    'support_cases', v_support_cases,
    'stage_history', v_stage_history,
    'authorisations', v_auths,
    'protection_audit_logs', v_protection_logs
  );
END;
$$;

-- 10. Server-enforced outreach checks across EVERY rep contact & follow-up RPC
CREATE OR REPLACE FUNCTION public.customer_service_log_contact_launch(
  p_target uuid,
  p_channel text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_dir text;
  v_wf record;
  v_rep_name text;
  v_entry_id uuid;
  v_perm jsonb;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF p_channel NOT IN ('whatsapp_chat', 'whatsapp_call', 'phone_call', 'email') THEN
    RAISE EXCEPTION 'INVALID_CHANNEL';
  END IF;
  v_dir := public._cs_target_directory(a, p_target);
  IF v_dir IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;

  v_perm := public._cs_consume_outreach_permission(p_target, a.agent_user_id, p_channel, 'launch', NULL);

  SELECT * INTO v_wf FROM public.customer_service_workflow_states WHERE business_owner_id = p_target;
  SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name, 'CS Representative')
    INTO v_rep_name FROM public.profiles WHERE id = a.agent_user_id;

  INSERT INTO public.customer_service_contact_logs (
    agent_user_id, target_user_id, directory, channel, outcome, note, stage
  ) VALUES (
    a.agent_user_id, p_target, v_dir, p_channel, 'attempted',
    'Launched ' || replace(p_channel, '_', ' ') || ' from workspace.',
    v_wf.lifecycle_stage
  );

  INSERT INTO public.cs_interaction_entries (
    target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome,
    lifecycle_stage, stage_group, summary, details
  ) VALUES (
    p_target, a.agent_user_id, v_rep_name, 'customer_interaction', p_channel, 'attempted',
    v_wf.lifecycle_stage, v_wf.stage_group,
    format('Initiated %s outreach', replace(p_channel, '_', ' ')),
    jsonb_strip_nulls(jsonb_build_object(
      'auto_launched', true,
      'authorisation_id', v_perm->>'authorisation_id',
      'authorised_do_not_touch', CASE WHEN coalesce((v_perm->>'protected')::boolean, false) THEN true ELSE NULL END
    ))
  ) RETURNING id INTO v_entry_id;

  IF (v_perm->>'authorisation_id') IS NOT NULL THEN
    UPDATE public.cs_contact_authorisations
       SET launched_entry_id = v_entry_id
     WHERE id = (v_perm->>'authorisation_id')::uuid AND launched_entry_id IS NULL;
  END IF;

  UPDATE public.customer_service_workflow_states
     SET last_contact_at = now(),
         last_contact_outcome = 'attempted',
         last_contact_channel = p_channel,
         last_contact_by = a.agent_user_id,
         attention_is_unread = false,
         updated_at = now()
   WHERE business_owner_id = p_target;

  RETURN v_entry_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.customer_service_record_interaction(
  p_target uuid,
  p_entry_type text,
  p_channel text DEFAULT NULL,
  p_outcome text DEFAULT NULL,
  p_summary text DEFAULT '',
  p_feedback_category text DEFAULT NULL,
  p_feedback_text text DEFAULT NULL,
  p_next_follow_up_at timestamptz DEFAULT NULL,
  p_follow_up_reason text DEFAULT NULL,
  p_opt_out boolean DEFAULT false,
  p_corrects_entry_id uuid DEFAULT NULL,
  p_reset_attention boolean DEFAULT true
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_is_admin boolean := public.is_admin();
  v_actor_id uuid := auth.uid();
  v_dir text;
  v_wf record;
  v_rep_name text;
  v_summary text := btrim(coalesce(p_summary, ''));
  v_fb_text text := nullif(btrim(coalesce(p_feedback_text, '')), '');
  v_fb_cat text := nullif(btrim(coalesce(p_feedback_category, '')), '');
  v_follow_up_id uuid;
  v_entry_id uuid;
  v_eff_channel text;
  v_eff_outcome text;
  v_should_reset_clock boolean := false;
  v_eval jsonb;
  v_perm jsonb := jsonb_build_object('protected', false);
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT v_is_admin THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;

  IF NOT v_is_admin THEN
    v_dir := public._cs_target_directory(a, p_target);
    IF v_dir IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;
  ELSE
    SELECT CASE mode WHEN 'service' THEN 'service_provider' WHEN 'product' THEN 'product_merchant' ELSE 'customer' END
      INTO v_dir FROM public.sellers WHERE owner_id = p_target LIMIT 1;
    v_dir := coalesce(v_dir, 'customer');
  END IF;

  IF p_entry_type NOT IN ('customer_interaction', 'customer_feedback', 'internal_observation') THEN
    RAISE EXCEPTION 'INVALID_ENTRY_TYPE';
  END IF;

  IF v_summary = '' AND v_fb_text IS NOT NULL THEN
    v_summary := v_fb_text;
  END IF;
  IF v_summary = '' THEN
    RAISE EXCEPTION 'SUMMARY_REQUIRED';
  END IF;

  IF p_corrects_entry_id IS NOT NULL THEN
    IF NOT EXISTS (SELECT 1 FROM public.cs_interaction_entries e WHERE e.id = p_corrects_entry_id AND e.target_user_id = p_target) THEN
      RAISE EXCEPTION 'CORRECTION_TARGET_NOT_FOUND';
    END IF;
  END IF;

  SELECT * INTO v_wf FROM public.customer_service_workflow_states WHERE business_owner_id = p_target FOR UPDATE;
  IF v_wf.business_owner_id IS NULL THEN
    PERFORM public.cs_evaluate_business_lifecycle(p_target, false, 'init_before_interaction');
    SELECT * INTO v_wf FROM public.customer_service_workflow_states WHERE business_owner_id = p_target FOR UPDATE;
  END IF;

  v_eff_channel := CASE
    WHEN p_entry_type = 'internal_observation' THEN 'internal'
    ELSE coalesce(nullif(p_channel, ''), 'whatsapp_chat')
  END;

  v_eff_outcome := CASE
    WHEN p_entry_type = 'internal_observation' THEN 'logged'
    WHEN p_entry_type = 'customer_feedback' THEN coalesce(nullif(p_outcome, ''), 'reached')
    ELSE coalesce(nullif(p_outcome, ''), 'reached')
  END;

  -- Enforce both Customer Opt-Out and Founder Do Not Touch on any direct outreach/feedback submission (non-correction)
  IF p_entry_type IN ('customer_interaction', 'customer_feedback') AND p_corrects_entry_id IS NULL THEN
    v_perm := public._cs_consume_outreach_permission(p_target, v_actor_id, v_eff_channel, 'record', NULL);
  END IF;

  SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name, 'CS Representative')
    INTO v_rep_name FROM public.profiles WHERE id = v_actor_id;

  IF p_entry_type IN ('customer_interaction', 'customer_feedback') AND p_corrects_entry_id IS NULL THEN
    INSERT INTO public.customer_service_contact_logs (
      agent_user_id, target_user_id, directory, channel, outcome, note,
      customer_response, next_follow_up_at, stage
    ) VALUES (
      v_actor_id,
      p_target,
      v_dir,
      CASE WHEN v_eff_channel IN ('whatsapp_chat', 'whatsapp_call', 'phone_call', 'email', 'other') THEN v_eff_channel ELSE 'other' END,
      CASE WHEN v_eff_outcome IN ('attempted', 'reached', 'no_answer', 'follow_up', 'resolved', 'declined', 'wrong_number')
           THEN v_eff_outcome
           WHEN v_eff_outcome = 'callback_scheduled' THEN 'follow_up'
           ELSE 'reached'
      END,
      left(v_summary, 1000),
      left(coalesce(v_fb_text, v_summary), 1000),
      p_next_follow_up_at,
      v_wf.lifecycle_stage
    );
  END IF;

  IF v_fb_cat IS NOT NULL AND v_fb_text IS NOT NULL AND p_corrects_entry_id IS NULL THEN
    INSERT INTO public.customer_service_feedback (
      agent_user_id, target_user_id, category, feedback_text
    ) VALUES (
      v_actor_id, p_target, v_fb_cat, v_fb_text
    );
  END IF;

  IF p_next_follow_up_at IS NOT NULL AND NOT coalesce(p_opt_out, false) THEN
    INSERT INTO public.customer_service_follow_ups (
      agent_user_id, target_user_id, scheduled_at, reason, stage
    ) VALUES (
      v_actor_id,
      p_target,
      p_next_follow_up_at,
      coalesce(nullif(btrim(p_follow_up_reason), ''), left(v_summary, 400), 'Scheduled follow-up'),
      'customer_requested'
    ) RETURNING id INTO v_follow_up_id;
  END IF;

  INSERT INTO public.cs_interaction_entries (
    target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome,
    feedback_category, lifecycle_stage, stage_group, summary, details, follow_up_id, corrects_entry_id
  ) VALUES (
    p_target,
    v_actor_id,
    v_rep_name,
    p_entry_type,
    v_eff_channel,
    v_eff_outcome,
    v_fb_cat,
    v_wf.lifecycle_stage,
    v_wf.stage_group,
    v_summary,
    jsonb_strip_nulls(jsonb_build_object(
      'feedback_text', v_fb_text,
      'next_follow_up_at', p_next_follow_up_at,
      'opt_out_requested', CASE WHEN p_opt_out THEN true ELSE NULL END,
      'is_correction', CASE WHEN p_corrects_entry_id IS NOT NULL THEN true ELSE NULL END,
      'authorisation_id', v_perm->>'authorisation_id',
      'authorised_do_not_touch', CASE WHEN coalesce((v_perm->>'protected')::boolean, false) THEN true ELSE NULL END
    )),
    v_follow_up_id,
    p_corrects_entry_id
  ) RETURNING id INTO v_entry_id;

  IF (v_perm->>'authorisation_id') IS NOT NULL THEN
    UPDATE public.cs_contact_authorisations
       SET used_entry_id = v_entry_id
     WHERE id = (v_perm->>'authorisation_id')::uuid AND used_entry_id IS NULL;
  END IF;

  v_should_reset_clock := p_reset_attention
    AND p_corrects_entry_id IS NULL
    AND (p_entry_type IN ('customer_interaction', 'customer_feedback') AND v_eff_outcome <> 'attempted');

  IF p_opt_out THEN
    UPDATE public.customer_service_follow_ups
       SET status = 'cancelled',
           completed_at = coalesce(completed_at, now()),
           notes = concat_ws(E'\n', nullif(notes, ''), 'Cancelled automatically because customer opted out.')
     WHERE target_user_id = p_target AND status = 'pending';
  END IF;

  -- Note: is_protected / protected_reason are NEVER modified by outreach RPCs
  UPDATE public.customer_service_workflow_states
     SET customer_opted_out = coalesce(customer_opted_out, false) OR coalesce(p_opt_out, false),
         do_not_contact = coalesce(do_not_contact, false) OR coalesce(p_opt_out, false),
         next_follow_up_at = CASE WHEN p_opt_out THEN NULL ELSE coalesce(p_next_follow_up_at, next_follow_up_at) END,
         last_contact_at = CASE WHEN p_entry_type = 'customer_interaction' AND p_corrects_entry_id IS NULL THEN now() ELSE last_contact_at END,
         last_contact_outcome = CASE WHEN p_entry_type = 'customer_interaction' AND p_corrects_entry_id IS NULL THEN v_eff_outcome ELSE last_contact_outcome END,
         last_contact_channel = CASE WHEN p_entry_type = 'customer_interaction' AND p_corrects_entry_id IS NULL THEN v_eff_channel ELSE last_contact_channel END,
         last_contact_by = CASE WHEN p_entry_type = 'customer_interaction' AND p_corrects_entry_id IS NULL THEN v_actor_id ELSE last_contact_by END,
         last_feedback_at = CASE WHEN v_fb_cat IS NOT NULL AND v_fb_text IS NOT NULL THEN now() ELSE last_feedback_at END,
         last_feedback_category = coalesce(v_fb_cat, last_feedback_category),
         last_feedback_summary = coalesce(left(v_fb_text, 300), last_feedback_summary),
         attention_last_action_at = CASE WHEN v_should_reset_clock THEN now() ELSE attention_last_action_at END,
         attention_is_unread = false,
         attention_opened_at = now(),
         updated_at = now()
   WHERE business_owner_id = p_target;

  v_eval := public.cs_evaluate_business_lifecycle(p_target, false, 'interaction_recorded');

  RETURN jsonb_build_object(
    'entry_id', v_entry_id,
    'follow_up_id', v_follow_up_id,
    'lifecycle', v_eval
  );
END;
$$;

-- Harden legacy CS outreach RPCs against bypassing Do Not Touch
CREATE OR REPLACE FUNCTION public.customer_service_log_contact(
  p_target uuid,
  p_channel text,
  p_outcome text,
  p_template text DEFAULT NULL,
  p_note text DEFAULT NULL,
  p_customer_response text DEFAULT NULL,
  p_questions text DEFAULT NULL,
  p_subscription_interest text DEFAULT NULL,
  p_next_follow_up timestamptz DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_dir text;
  v_id uuid;
  v_follow_up_id uuid;
  v_next_status text;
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

  PERFORM public._cs_consume_outreach_permission(p_target, a.agent_user_id, p_channel, 'record', NULL);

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
END;
$$;

CREATE OR REPLACE FUNCTION public.customer_service_schedule_follow_up(
  p_target uuid,
  p_scheduled_at timestamptz,
  p_reason text,
  p_preferred_time text DEFAULT NULL,
  p_stage text DEFAULT 'first_contact'
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_id uuid;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF public._cs_target_directory(a, p_target) IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;

  INSERT INTO public.customer_service_workflow_states
    (business_owner_id, cs_status, assigned_agent_id, do_not_contact, updated_at)
  VALUES (p_target, 'new_registration', a.agent_user_id, false, now())
  ON CONFLICT (business_owner_id) DO NOTHING;

  PERFORM public._cs_consume_outreach_permission(p_target, a.agent_user_id, NULL, 'record', NULL);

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
    ) VALUES (
      a.agent_user_id, p_target, p_scheduled_at, nullif(btrim(p_preferred_time), ''),
      p_reason, coalesce(p_stage, 'first_contact')
    )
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
END;
$$;

-- 11. Founder-only Do Not Touch & Contact Authorisation RPCs + Command Center Updates
CREATE OR REPLACE FUNCTION public.admin_cs_set_protection(
  p_target_user_id uuid,
  p_is_protected boolean,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_actor_name text;
  v_clean_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_enable boolean := coalesce(p_is_protected, false);
  v_revoked_cnt int := 0;
BEGIN
  IF NOT public.is_owner() THEN
    RAISE EXCEPTION 'FOUNDER_OR_OWNER_REQUIRED';
  END IF;

  IF v_enable AND v_clean_reason IS NULL THEN
    RAISE EXCEPTION 'DO_NOT_TOUCH_REASON_REQUIRED';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_target_user_id) THEN
    RAISE EXCEPTION 'ACCOUNT_NOT_FOUND';
  END IF;

  PERFORM 1 FROM public.customer_service_workflow_states WHERE business_owner_id = p_target_user_id FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM public.cs_evaluate_business_lifecycle(p_target_user_id, false, 'init_before_do_not_touch');
  END IF;

  SELECT coalesce(nullif(btrim(display_name), ''), 'Founder') INTO v_actor_name
    FROM public.profiles WHERE id = auth.uid();

  UPDATE public.customer_service_workflow_states
     SET is_protected = v_enable,
         protected_reason = CASE WHEN v_enable THEN v_clean_reason ELSE NULL END,
         protected_by = CASE WHEN v_enable THEN auth.uid() ELSE NULL END,
         protected_at = CASE WHEN v_enable THEN now() ELSE NULL END,
         attention_is_unread = CASE WHEN v_enable THEN false ELSE attention_is_unread END,
         updated_at = now()
   WHERE business_owner_id = p_target_user_id;

  IF NOT v_enable THEN
    WITH rev AS (
      UPDATE public.cs_contact_authorisations
         SET status = 'revoked',
             revoked_at = now(),
             revoked_by = auth.uid(),
             revoke_reason = 'Account removed from Do Not Touch'
       WHERE target_user_id = p_target_user_id
         AND status IN ('active', 'launched')
      RETURNING id
    )
    SELECT count(*) INTO v_revoked_cnt FROM rev;
  END IF;

  INSERT INTO public.cs_interaction_entries (
    target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome, summary, details
  ) VALUES (
    p_target_user_id, auth.uid(), v_actor_name, 'admin_action', 'system', 'logged',
    CASE
      WHEN v_enable THEN format('Founder marked account Do Not Touch: %s', v_clean_reason)
      ELSE coalesce(nullif(format('Founder removed Do Not Touch restriction%s', CASE WHEN v_clean_reason IS NOT NULL THEN ' (' || v_clean_reason || ')' ELSE '' END), ''), 'Founder removed Do Not Touch restriction')
    END,
    jsonb_strip_nulls(jsonb_build_object(
      'is_protected', v_enable,
      'reason', v_clean_reason,
      'revoked_authorisations', CASE WHEN NOT v_enable AND v_revoked_cnt > 0 THEN v_revoked_cnt ELSE NULL END
    ))
  );

  INSERT INTO public.cs_protection_audit_logs (
    target_user_id, actor_user_id, actor_name, action_type, reason, details
  ) VALUES (
    p_target_user_id, auth.uid(), v_actor_name,
    CASE WHEN v_enable THEN 'marked_do_not_touch' ELSE 'unmarked_do_not_touch' END,
    v_clean_reason,
    jsonb_build_object('is_protected', v_enable, 'revoked_authorisations', v_revoked_cnt)
  );

  PERFORM public.cs_evaluate_business_lifecycle(
    p_target_user_id,
    false,
    CASE WHEN v_enable THEN 'do_not_touch_enabled' ELSE 'do_not_touch_disabled' END
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cs_grant_contact_authorisation(
  p_target_user_id uuid,
  p_agent_user_id uuid,
  p_reason text,
  p_channels text[] DEFAULT ARRAY['whatsapp_chat', 'whatsapp_call', 'phone_call', 'email', 'in_app']::text[],
  p_is_single_use boolean DEFAULT true,
  p_expires_in_hours integer DEFAULT 24
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_wf public.customer_service_workflow_states;
  v_clean_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_channels text[] := coalesce(p_channels, ARRAY[]::text[]);
  v_hours int := least(greatest(coalesce(p_expires_in_hours, 24), 1), 720);
  v_actor_name text;
  v_rep_name text;
  v_store_name text;
  v_auth_id uuid;
BEGIN
  IF NOT public.is_owner() THEN
    RAISE EXCEPTION 'FOUNDER_OR_OWNER_REQUIRED';
  END IF;

  IF v_clean_reason IS NULL OR char_length(v_clean_reason) < 3 THEN
    RAISE EXCEPTION 'AUTHORISATION_REASON_REQUIRED';
  END IF;

  IF coalesce(array_length(v_channels, 1), 0) = 0
     OR EXISTS (
       SELECT 1 FROM unnest(v_channels) ch
       WHERE ch NOT IN ('whatsapp_chat', 'whatsapp_call', 'phone_call', 'email', 'in_app')
     ) THEN
    RAISE EXCEPTION 'INVALID_CHANNEL';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.customer_service_assignments a
    WHERE a.agent_user_id = p_agent_user_id AND a.is_enabled = true AND a.revoked_at IS NULL
  ) THEN
    RAISE EXCEPTION 'ACTIVE_AGENT_REQUIRED';
  END IF;

  SELECT * INTO v_wf FROM public.customer_service_workflow_states WHERE business_owner_id = p_target_user_id FOR UPDATE;
  IF v_wf.business_owner_id IS NULL OR NOT coalesce(v_wf.is_protected, false) THEN
    RAISE EXCEPTION 'TARGET_NOT_DO_NOT_TOUCH';
  END IF;

  SELECT coalesce(nullif(btrim(display_name), ''), 'Founder') INTO v_actor_name FROM public.profiles WHERE id = auth.uid();
  SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name, 'CS Representative') INTO v_rep_name FROM public.profiles WHERE id = p_agent_user_id;
  SELECT coalesce(st.display_name, pr.display_name, 'Account') INTO v_store_name
    FROM public.profiles pr LEFT JOIN public.sellers s ON s.owner_id = pr.id LEFT JOIN public.storefronts st ON st.seller_id = s.id
   WHERE pr.id = p_target_user_id LIMIT 1;

  INSERT INTO public.cs_contact_authorisations (
    target_user_id, agent_user_id, granted_by, reason, allowed_channels, is_single_use, expires_at
  ) VALUES (
    p_target_user_id,
    p_agent_user_id,
    auth.uid(),
    v_clean_reason,
    v_channels,
    coalesce(p_is_single_use, true),
    now() + make_interval(hours => v_hours)
  ) RETURNING id INTO v_auth_id;

  INSERT INTO public.cs_interaction_entries (
    target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome, summary, details
  ) VALUES (
    p_target_user_id, auth.uid(), v_actor_name, 'admin_action', 'system', 'logged',
    format(
      'Founder granted %s contact authorisation to %s (%sh): %s',
      CASE WHEN coalesce(p_is_single_use, true) THEN 'single-use' ELSE 'time-window' END,
      v_rep_name,
      v_hours,
      v_clean_reason
    ),
    jsonb_build_object(
      'authorisation_id', v_auth_id,
      'agent_user_id', p_agent_user_id,
      'allowed_channels', v_channels,
      'is_single_use', coalesce(p_is_single_use, true),
      'expires_in_hours', v_hours
    )
  );

  INSERT INTO public.cs_protection_audit_logs (
    target_user_id, actor_user_id, actor_name, action_type, authorisation_id, agent_user_id, reason, details
  ) VALUES (
    p_target_user_id, auth.uid(), v_actor_name, 'authorisation_granted', v_auth_id, p_agent_user_id, v_clean_reason,
    jsonb_build_object('allowed_channels', v_channels, 'is_single_use', coalesce(p_is_single_use, true), 'expires_in_hours', v_hours)
  );

  INSERT INTO public.notifications (
    user_id, type, title, body, entity_type, entity_id, category, action_url, idempotency_key, metadata
  ) VALUES (
    p_agent_user_id,
    'cs_attention',
    'Contact Authorisation Granted: ' || v_store_name,
    left(format('%s access (%sh) for %s: %s', CASE WHEN coalesce(p_is_single_use, true) THEN 'Single-use' ELSE 'Time-window' END, v_hours, v_store_name, v_clean_reason), 180),
    'cs_contact_authorisation',
    v_auth_id,
    'zitro',
    '/customer-service?focus=' || p_target_user_id::text,
    'cs_auth:' || v_auth_id::text,
    jsonb_build_object('target_user_id', p_target_user_id, 'allowed_channels', v_channels, 'is_single_use', coalesce(p_is_single_use, true))
  )
  ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;

  RETURN v_auth_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cs_revoke_contact_authorisation(
  p_authorisation_id uuid,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_auth public.cs_contact_authorisations;
  v_actor_name text;
  v_rep_name text;
  v_clean_reason text := nullif(btrim(coalesce(p_reason, '')), '');
BEGIN
  IF NOT public.is_owner() THEN
    RAISE EXCEPTION 'FOUNDER_OR_OWNER_REQUIRED';
  END IF;

  SELECT * INTO v_auth FROM public.cs_contact_authorisations WHERE id = p_authorisation_id FOR UPDATE;
  IF v_auth.id IS NULL THEN
    RAISE EXCEPTION 'AUTHORISATION_NOT_FOUND';
  END IF;

  IF v_auth.status IN ('revoked', 'used') THEN
    RETURN;
  END IF;

  SELECT coalesce(nullif(btrim(display_name), ''), 'Founder') INTO v_actor_name FROM public.profiles WHERE id = auth.uid();
  SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name, 'CS Representative') INTO v_rep_name FROM public.profiles WHERE id = v_auth.agent_user_id;

  UPDATE public.cs_contact_authorisations
     SET status = 'revoked',
         revoked_at = now(),
         revoked_by = auth.uid(),
         revoke_reason = v_clean_reason
   WHERE id = v_auth.id;

  INSERT INTO public.cs_interaction_entries (
    target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome, summary, details
  ) VALUES (
    v_auth.target_user_id, auth.uid(), v_actor_name, 'admin_action', 'system', 'logged',
    format('Founder revoked contact authorisation for %s%s', v_rep_name, CASE WHEN v_clean_reason IS NOT NULL THEN ' (' || v_clean_reason || ')' ELSE '' END),
    jsonb_build_object('authorisation_id', v_auth.id, 'agent_user_id', v_auth.agent_user_id)
  );

  INSERT INTO public.cs_protection_audit_logs (
    target_user_id, actor_user_id, actor_name, action_type, authorisation_id, agent_user_id, reason, details
  ) VALUES (
    v_auth.target_user_id, auth.uid(), v_actor_name, 'authorisation_revoked', v_auth.id, v_auth.agent_user_id,
    coalesce(v_clean_reason, v_auth.reason),
    jsonb_build_object('previous_status', v_auth.status)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cs_do_not_touch_ledger()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_accounts jsonb;
  v_opted_out jsonb;
  v_auths jsonb;
  v_logs jsonb;
BEGIN
  IF NOT public.is_owner() THEN
    RAISE EXCEPTION 'FOUNDER_OR_OWNER_REQUIRED';
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'user_id', wf.business_owner_id,
    'subject_kind', wf.subject_kind,
    'display_name', p.display_name,
    'store_name', st.display_name,
    'email', u.email::text,
    'phone', coalesce(s.whatsapp_e164, s.call_phone_e164, p.phone),
    'lifecycle_stage', wf.lifecycle_stage,
    'lifecycle_stage_label', coalesce(stg.display_label, wf.lifecycle_stage),
    'stage_group', wf.stage_group,
    'stage_group_label', coalesce(grp.display_label, replace(wf.stage_group, '_', ' ')),
    'attention_state', wf.attention_state,
    'protected_reason', wf.protected_reason,
    'protected_by', wf.protected_by,
    'protected_by_name', coalesce(nullif(btrim(pb.display_name), ''), CASE WHEN wf.protected_by IS NOT NULL THEN 'Founder' END),
    'protected_at', wf.protected_at,
    'active_authorisations_count', (
      SELECT count(*) FROM public.cs_contact_authorisations ca
      WHERE ca.target_user_id = wf.business_owner_id
        AND ca.expires_at > now()
        AND (
          ca.status = 'active'
          OR (ca.status = 'launched' AND ca.is_single_use = true AND ca.launched_at > now() - interval '2 hours')
        )
    )
  ) ORDER BY wf.protected_at DESC NULLS LAST, coalesce(st.display_name, p.display_name)), '[]'::jsonb)
  INTO v_accounts
  FROM public.customer_service_workflow_states wf
  JOIN public.profiles p ON p.id = wf.business_owner_id
  LEFT JOIN auth.users u ON u.id = wf.business_owner_id
  LEFT JOIN public.sellers s ON s.owner_id = wf.business_owner_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  LEFT JOIN public.profiles pb ON pb.id = wf.protected_by
  LEFT JOIN public.cs_lifecycle_stages stg ON stg.key = wf.lifecycle_stage
  LEFT JOIN public.cs_lifecycle_groups grp ON grp.stage_key = wf.lifecycle_stage AND grp.group_key = wf.stage_group
  WHERE wf.is_protected = true;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'user_id', wf.business_owner_id,
    'store_name', coalesce(st.display_name, p.display_name),
    'lifecycle_stage', wf.lifecycle_stage,
    'updated_at', wf.updated_at
  ) ORDER BY wf.updated_at DESC), '[]'::jsonb)
  INTO v_opted_out
  FROM public.customer_service_workflow_states wf
  JOIN public.profiles p ON p.id = wf.business_owner_id
  LEFT JOIN public.sellers s ON s.owner_id = wf.business_owner_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  WHERE wf.customer_opted_out = true OR wf.do_not_contact = true;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', ca.id,
    'target_user_id', ca.target_user_id,
    'target_label', coalesce(st.display_name, tp.display_name, 'Account'),
    'agent_user_id', ca.agent_user_id,
    'agent_name', coalesce(nullif(btrim(rp.customer_service_display_name), ''), rp.display_name, 'Rep'),
    'granted_by_name', coalesce(nullif(btrim(gp.display_name), ''), 'Founder'),
    'reason', ca.reason,
    'allowed_channels', ca.allowed_channels,
    'is_single_use', ca.is_single_use,
    'status', CASE WHEN ca.status IN ('active', 'launched') AND ca.expires_at <= now() THEN 'expired' ELSE ca.status END,
    'expires_at', ca.expires_at,
    'launched_at', ca.launched_at,
    'used_at', ca.used_at,
    'revoked_at', ca.revoked_at,
    'created_at', ca.created_at
  ) ORDER BY ca.created_at DESC), '[]'::jsonb)
  INTO v_auths
  FROM (
    SELECT * FROM public.cs_contact_authorisations ORDER BY created_at DESC LIMIT 100
  ) ca
  JOIN public.profiles tp ON tp.id = ca.target_user_id
  LEFT JOIN public.sellers s ON s.owner_id = ca.target_user_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  LEFT JOIN public.profiles rp ON rp.id = ca.agent_user_id
  LEFT JOIN public.profiles gp ON gp.id = ca.granted_by;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'id', al.id,
    'target_user_id', al.target_user_id,
    'target_label', coalesce(st.display_name, tp.display_name, 'Account'),
    'action_type', al.action_type,
    'actor_name', al.actor_name,
    'agent_name', coalesce(nullif(btrim(rp.customer_service_display_name), ''), rp.display_name),
    'reason', al.reason,
    'details', al.details,
    'created_at', al.created_at
  ) ORDER BY al.created_at DESC), '[]'::jsonb)
  INTO v_logs
  FROM (
    SELECT * FROM public.cs_protection_audit_logs ORDER BY created_at DESC LIMIT 100
  ) al
  JOIN public.profiles tp ON tp.id = al.target_user_id
  LEFT JOIN public.sellers s ON s.owner_id = al.target_user_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  LEFT JOIN public.profiles rp ON rp.id = al.agent_user_id;

  RETURN jsonb_build_object(
    'accounts', v_accounts,
    'opted_out_accounts', v_opted_out,
    'authorisations', v_auths,
    'audit_logs', v_logs
  );
END;
$$;

-- Update Command Center overview & intelligence cleanly so Do Not Touch & Opt-Outs remain separate
CREATE OR REPLACE FUNCTION public.admin_cs_command_center_overview(p_since timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_stages jsonb;
  v_attention jsonb;
  v_ops jsonb;
  v_cfg record;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  SELECT version, updated_reason, created_at INTO v_cfg
    FROM public.cs_lifecycle_settings WHERE is_active = true ORDER BY version DESC LIMIT 1;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'key', st.key,
    'display_label', st.display_label,
    'sort_order', st.sort_order,
    'count', (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.lifecycle_stage = st.key AND wf.subject_kind <> 'customer'),
    'overdue', (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.lifecycle_stage = st.key AND wf.subject_kind <> 'customer' AND wf.attention_state = 'overdue'),
    'due_soon', (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.lifecycle_stage = st.key AND wf.subject_kind <> 'customer' AND wf.attention_state = 'due_soon')
  ) ORDER BY st.sort_order), '[]'::jsonb)
  INTO v_stages
  FROM public.cs_lifecycle_stages st;

  SELECT jsonb_build_object(
    'on_track', (SELECT count(*) FROM public.customer_service_workflow_states WHERE subject_kind <> 'customer' AND attention_state = 'on_track'),
    'due_soon', (SELECT count(*) FROM public.customer_service_workflow_states WHERE subject_kind <> 'customer' AND attention_state = 'due_soon'),
    'overdue', (SELECT count(*) FROM public.customer_service_workflow_states WHERE subject_kind <> 'customer' AND attention_state = 'overdue'),
    'escalated', (SELECT count(*) FROM public.customer_service_workflow_states WHERE subject_kind <> 'customer' AND attention_state = 'escalated'),
    'opted_out', (SELECT count(*) FROM public.customer_service_workflow_states WHERE customer_opted_out = true OR do_not_contact = true),
    'do_not_touch', (SELECT count(*) FROM public.customer_service_workflow_states WHERE is_protected = true),
    'protected_accounts', (SELECT count(*) FROM public.customer_service_workflow_states WHERE is_protected = true),
    'unread_alerts', (SELECT count(*) FROM public.customer_service_workflow_states WHERE subject_kind <> 'customer' AND attention_is_unread = true)
  ) INTO v_attention;

  SELECT jsonb_build_object(
    'total_representatives', (SELECT count(*) FROM public.customer_service_assignments),
    'active_representatives', (SELECT count(*) FROM public.customer_service_assignments WHERE is_enabled AND revoked_at IS NULL),
    'operational_representatives', (SELECT count(*) FROM public.customer_service_assignments WHERE is_enabled AND revoked_at IS NULL AND assignment_role = 'operational'),
    'oversight_representatives', (SELECT count(*) FROM public.customer_service_assignments WHERE is_enabled AND revoked_at IS NULL AND assignment_role = 'national_oversight'),
    'total_sellers', (SELECT count(*) FROM public.customer_service_workflow_states WHERE subject_kind <> 'customer'),
    'total_customers', (SELECT count(*) FROM public.customer_service_workflow_states WHERE subject_kind = 'customer'),
    'unassigned_sellers', (SELECT count(*) FROM public.customer_service_workflow_states WHERE subject_kind <> 'customer' AND assigned_agent_id IS NULL),
    'unlocated_accounts', (SELECT count(*) FROM public.customer_service_workflow_states WHERE resolved_country_code IS NULL),
    'pending_follow_ups', (SELECT count(*) FROM public.customer_service_follow_ups WHERE status = 'pending'),
    'overdue_follow_ups', (SELECT count(*) FROM public.customer_service_follow_ups WHERE status = 'pending' AND scheduled_at < now()),
    'open_escalations', (SELECT count(*) FROM public.customer_service_escalations WHERE status IN ('open', 'under_review', 'assigned', 'awaiting_info')),
    'open_support_cases', (SELECT count(*) FROM public.support_cases WHERE status IN ('new', 'open', 'in_progress', 'awaiting_customer', 'awaiting_support', 'escalated')),
    'interactions_7d', (SELECT count(*) FROM public.cs_interaction_entries WHERE entry_type IN ('customer_interaction', 'customer_feedback') AND created_at > now() - interval '7 days'),
    'config_version', v_cfg.version,
    'config_updated_at', v_cfg.created_at
  ) INTO v_ops;

  RETURN jsonb_build_object(
    'stages', v_stages,
    'attention', v_attention,
    'operations', v_ops
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cs_intelligence_report(p_days integer DEFAULT 30)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_days int := least(greatest(coalesce(p_days, 30), 7), 365);
  v_rep_perf jsonb;
  v_stage_bottlenecks jsonb;
  v_feedback_patterns jsonb;
  v_top_blockers jsonb;
  v_unassigned jsonb;
  v_protected jsonb;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'agent_user_id', a.agent_user_id,
    'cs_display_name', coalesce(nullif(btrim(p.customer_service_display_name), ''), p.display_name),
    'assignment_role', a.assignment_role,
    'assigned_businesses', (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.assigned_agent_id = a.agent_user_id AND wf.subject_kind <> 'customer'),
    'overdue_items', (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.assigned_agent_id = a.agent_user_id AND wf.subject_kind <> 'customer' AND wf.attention_state = 'overdue'),
    'interactions_period', (SELECT count(*) FROM public.cs_interaction_entries ie WHERE ie.actor_user_id = a.agent_user_id AND ie.entry_type = 'customer_interaction' AND ie.created_at > now() - make_interval(days => v_days)),
    'reached_period', (SELECT count(*) FROM public.cs_interaction_entries ie WHERE ie.actor_user_id = a.agent_user_id AND ie.entry_type = 'customer_interaction' AND ie.outcome = 'reached' AND ie.created_at > now() - make_interval(days => v_days)),
    'feedback_period', (SELECT count(*) FROM public.cs_interaction_entries ie WHERE ie.actor_user_id = a.agent_user_id AND (ie.entry_type = 'customer_feedback' OR ie.feedback_category IS NOT NULL) AND ie.created_at > now() - make_interval(days => v_days)),
    'pending_follow_ups', (SELECT count(*) FROM public.customer_service_follow_ups fu WHERE fu.agent_user_id = a.agent_user_id AND fu.status = 'pending'),
    'promo_active_sellers', (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.assigned_agent_id = a.agent_user_id AND wf.lifecycle_stage IN ('visibility_promo', 'growth_retention'))
  ) ORDER BY a.assignment_role, p.display_name), '[]'::jsonb)
  INTO v_rep_perf
  FROM public.customer_service_assignments a
  JOIN public.profiles p ON p.id = a.agent_user_id
  WHERE a.is_enabled = true AND a.revoked_at IS NULL;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'stage', st.key,
    'stage_label', st.display_label,
    'total', (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.lifecycle_stage = st.key AND wf.subject_kind <> 'customer'),
    'avg_days_in_stage', coalesce((SELECT round(avg(extract(epoch FROM (now() - wf.stage_entered_at)) / 86400.0)::numeric, 1) FROM public.customer_service_workflow_states wf WHERE wf.lifecycle_stage = st.key AND wf.subject_kind <> 'customer'), 0),
    'overdue_count', (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.lifecycle_stage = st.key AND wf.subject_kind <> 'customer' AND wf.attention_state = 'overdue'),
    'top_group', (
      SELECT wf.stage_group FROM public.customer_service_workflow_states wf
      WHERE wf.lifecycle_stage = st.key AND wf.subject_kind <> 'customer'
      GROUP BY wf.stage_group ORDER BY count(*) DESC LIMIT 1
    )
  ) ORDER BY st.sort_order), '[]'::jsonb)
  INTO v_stage_bottlenecks
  FROM public.cs_lifecycle_stages st;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'category', f.category,
    'count', f.cnt
  ) ORDER BY f.cnt DESC), '[]'::jsonb)
  INTO v_feedback_patterns
  FROM (
    SELECT fb.category, count(*) AS cnt
    FROM public.customer_service_feedback fb
    WHERE fb.created_at > now() - make_interval(days => v_days)
    GROUP BY fb.category
  ) f;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'blocker', b.req,
    'affected_sellers', b.cnt
  ) ORDER BY b.cnt DESC), '[]'::jsonb)
  INTO v_top_blockers
  FROM (
    SELECT elem::text AS req, count(*) AS cnt
    FROM public.customer_service_workflow_states wf
    CROSS JOIN LATERAL jsonb_array_elements_text(wf.outstanding_requirements) AS elem
    WHERE wf.subject_kind <> 'customer'
    GROUP BY elem::text
    ORDER BY cnt DESC
    LIMIT 10
  ) b;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'user_id', wf.business_owner_id,
    'store_name', coalesce(st.display_name, p.display_name),
    'subject_kind', wf.subject_kind,
    'lifecycle_stage', wf.lifecycle_stage,
    'location_label', concat_ws(', ', gl.name, ci.name, rg.name, wf.resolved_country_code),
    'attention_state', wf.attention_state
  ) ORDER BY wf.attention_state = 'escalated' DESC, wf.attention_due_at ASC NULLS LAST), '[]'::jsonb)
  INTO v_unassigned
  FROM public.customer_service_workflow_states wf
  JOIN public.profiles p ON p.id = wf.business_owner_id
  LEFT JOIN public.sellers s ON s.owner_id = wf.business_owner_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  LEFT JOIN public.regions rg ON rg.id = wf.resolved_region_id
  LEFT JOIN public.cities ci ON ci.id = wf.resolved_city_id
  LEFT JOIN public.geo_localities gl ON gl.id = wf.resolved_locality_id
  WHERE wf.subject_kind <> 'customer' AND wf.assigned_agent_id IS NULL;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'user_id', wf.business_owner_id,
    'store_name', coalesce(st.display_name, p.display_name),
    'is_protected', wf.is_protected,
    'customer_opted_out', wf.customer_opted_out OR wf.do_not_contact,
    'protected_reason', wf.protected_reason,
    'protected_at', wf.protected_at
  )), '[]'::jsonb)
  INTO v_protected
  FROM public.customer_service_workflow_states wf
  JOIN public.profiles p ON p.id = wf.business_owner_id
  LEFT JOIN public.sellers s ON s.owner_id = wf.business_owner_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  WHERE wf.is_protected = true OR wf.customer_opted_out = true OR wf.do_not_contact = true;

  RETURN jsonb_build_object(
    'window_days', v_days,
    'rep_performance', v_rep_perf,
    'stage_bottlenecks', v_stage_bottlenecks,
    'feedback_patterns', v_feedback_patterns,
    'top_blockers', v_top_blockers,
    'unassigned_sellers', v_unassigned,
    'protected_and_opted_out', v_protected
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cs_preview_config_impact(p_proposed_config jsonb DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_cfg jsonb := coalesce(p_proposed_config, public._cs_active_config());
  v_min_p int := coalesce((v_cfg->'product_activation'->>'min_qualifying_products')::int, 2);
  v_min_s int := coalesce((v_cfg->'product_activation'->>'min_qualifying_services')::int, 1);
  v_target_p int := coalesce((v_cfg->'catalogue_growth'->>'default_product_target')::int, 12);
  v_target_s int := coalesce((v_cfg->'catalogue_growth'->>'default_service_target')::int, 3);
  v_due_soon int := coalesce((v_cfg->'attention'->>'due_soon_day')::int, 5);
  v_overdue int := coalesce((v_cfg->'attention'->>'overdue_day')::int, 7);
  v_current jsonb;
  v_projected jsonb;
  v_changes int := 0;
  v_samples jsonb;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF v_min_p < 1 OR v_min_s < 1 THEN RAISE EXCEPTION 'INVALID_CONFIG: Activation minimums must be >= 1.'; END IF;
  IF v_target_p < v_min_p OR v_target_s < v_min_s THEN RAISE EXCEPTION 'INVALID_CONFIG: Catalogue target must be >= activation minimum.'; END IF;
  IF v_due_soon < 1 OR v_overdue <= v_due_soon THEN RAISE EXCEPTION 'INVALID_CONFIG: Attention overdue day must exceed warning day.'; END IF;

  WITH sim AS (
    SELECT
      wf.business_owner_id,
      coalesce(st.display_name, pr.display_name, 'Account') AS label,
      wf.lifecycle_stage AS current_stage,
      (public._cs_evaluate_account_state(wf.business_owner_id, v_cfg))->>'lifecycle_stage' AS projected_stage
    FROM public.customer_service_workflow_states wf
    JOIN public.profiles pr ON pr.id = wf.business_owner_id
    LEFT JOIN public.sellers s ON s.owner_id = wf.business_owner_id
    LEFT JOIN public.storefronts st ON st.seller_id = s.id
    WHERE wf.subject_kind <> 'customer'
  )
  SELECT
    (SELECT jsonb_object_agg(k, cnt) FROM (SELECT current_stage AS k, count(*) AS cnt FROM sim GROUP BY current_stage) c),
    (SELECT jsonb_object_agg(k, cnt) FROM (SELECT projected_stage AS k, count(*) AS cnt FROM sim GROUP BY projected_stage) p),
    (SELECT count(*) FROM sim WHERE current_stage IS DISTINCT FROM projected_stage),
    (SELECT coalesce(jsonb_agg(jsonb_build_object(
      'business_owner_id', business_owner_id,
      'label', label,
      'from_stage', current_stage,
      'to_stage', projected_stage
    )), '[]'::jsonb) FROM (SELECT * FROM sim WHERE current_stage IS DISTINCT FROM projected_stage LIMIT 50) mv)
  INTO v_current, v_projected, v_changes, v_samples;

  RETURN jsonb_build_object(
    'current_counts', coalesce(v_current, '{}'::jsonb),
    'projected_counts', coalesce(v_projected, '{}'::jsonb),
    'changes_count', v_changes,
    'sample_moves', v_samples
  );
END;
$$;

GRANT EXECUTE ON FUNCTION public.admin_cs_grant_contact_authorisation(uuid, uuid, text, text[], boolean, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_cs_revoke_contact_authorisation(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_cs_do_not_touch_ledger() TO authenticated;
GRANT EXECUTE ON FUNCTION public.cs_stage_directory(text, text, text, text, boolean, text, integer, integer, boolean, boolean) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_cs_preview_config_impact(jsonb) TO authenticated;
