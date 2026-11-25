-- ========================================================================
-- 0060_customer_service_operations_and_command_center.sql
-- Zitro Market: Complete Customer Service System & Founder Command Center
-- ========================================================================

-- 1. BASE TABLES & EXTENSIONS
-- ------------------------------------------------------------------------

-- Ensure customer_service_assignments exists and has all required fields
CREATE TABLE IF NOT EXISTS public.customer_service_assignments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  agent_user_id uuid NOT NULL UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
  is_enabled boolean NOT NULL DEFAULT true,
  country_codes text[] NOT NULL CHECK (cardinality(country_codes) > 0),
  region_ids uuid[] NOT NULL DEFAULT '{}',
  city_ids uuid[] NOT NULL DEFAULT '{}',
  note text,
  created_by uuid,
  updated_by uuid,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_assignments_enabled ON public.customer_service_assignments (agent_user_id) WHERE is_enabled;
GRANT SELECT ON public.customer_service_assignments TO authenticated;
GRANT ALL ON public.customer_service_assignments TO service_role;
ALTER TABLE public.customer_service_assignments ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_assignments_read ON public.customer_service_assignments;
CREATE POLICY cs_assignments_read ON public.customer_service_assignments FOR SELECT TO authenticated
  USING (agent_user_id = auth.uid() OR public.is_admin());

-- Ensure customer_service_contact_logs exists and has extended columns
CREATE TABLE IF NOT EXISTS public.customer_service_contact_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  agent_user_id uuid NOT NULL,
  target_user_id uuid NOT NULL,
  directory text NOT NULL CHECK (directory IN ('service_provider','product_merchant','customer')),
  channel text NOT NULL CHECK (channel IN ('whatsapp_chat','whatsapp_call','phone_call','email','other')),
  template_key text,
  outcome text NOT NULL CHECK (outcome IN ('attempted','reached','no_answer','follow_up','resolved','declined','wrong_number')),
  note text CHECK (note IS NULL OR length(note) <= 1000),
  customer_response text,
  questions_raised text,
  subscription_interest text,
  next_follow_up_at timestamptz,
  stage text,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.customer_service_contact_logs ADD COLUMN IF NOT EXISTS customer_response text;
ALTER TABLE public.customer_service_contact_logs ADD COLUMN IF NOT EXISTS questions_raised text;
ALTER TABLE public.customer_service_contact_logs ADD COLUMN IF NOT EXISTS subscription_interest text;
ALTER TABLE public.customer_service_contact_logs ADD COLUMN IF NOT EXISTS next_follow_up_at timestamptz;
ALTER TABLE public.customer_service_contact_logs ADD COLUMN IF NOT EXISTS stage text;

CREATE INDEX IF NOT EXISTS idx_cs_logs_target_created ON public.customer_service_contact_logs (target_user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_cs_logs_agent_created ON public.customer_service_contact_logs (agent_user_id, created_at DESC);
GRANT SELECT ON public.customer_service_contact_logs TO authenticated;
GRANT ALL ON public.customer_service_contact_logs TO service_role;
ALTER TABLE public.customer_service_contact_logs ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_logs_read ON public.customer_service_contact_logs;
CREATE POLICY cs_logs_read ON public.customer_service_contact_logs FOR SELECT TO authenticated
  USING (agent_user_id = auth.uid() OR public.is_admin());

-- 2. SHOWROOM INSPECTION SYSTEM (Persistent & Historical)
-- ------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.customer_service_inspections (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  agent_user_id uuid NOT NULL REFERENCES public.profiles(id),
  business_owner_id uuid NOT NULL REFERENCES public.profiles(id),
  directory text NOT NULL CHECK (directory IN ('product_merchant','service_provider','customer')),
  checklist_results jsonb NOT NULL DEFAULT '{}'::jsonb,
  published_products_count int NOT NULL DEFAULT 0,
  qualifying_products_count int NOT NULL DEFAULT 0,
  has_three_products boolean NOT NULL DEFAULT false,
  completion_percentage int NOT NULL DEFAULT 0,
  deficiencies text[] NOT NULL DEFAULT '{}',
  outcome text NOT NULL CHECK (outcome IN ('complete','incomplete','deficiencies_identified','rejected_fraud')),
  notes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_insp_business ON public.customer_service_inspections (business_owner_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_cs_insp_agent ON public.customer_service_inspections (agent_user_id, created_at DESC);
GRANT SELECT ON public.customer_service_inspections TO authenticated;
GRANT ALL ON public.customer_service_inspections TO service_role;
ALTER TABLE public.customer_service_inspections ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_inspections_read ON public.customer_service_inspections;
CREATE POLICY cs_inspections_read ON public.customer_service_inspections FOR SELECT TO authenticated
  USING (agent_user_id = auth.uid() OR business_owner_id = auth.uid() OR public.is_admin());

-- 3. CUSTOMER / BUSINESS WORKFLOW STATUS
-- ------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.customer_service_workflow_states (
  business_owner_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  cs_status text NOT NULL DEFAULT 'new_registration' CHECK (cs_status IN (
    'new_registration', 'awaiting_review', 'review_in_progress', 'incomplete_showroom',
    'ready_for_contact', 'contacted', 'awaiting_customer_response', 'completion_in_progress',
    'free_showroom_complete', 'subscription_interested', 'awaiting_payment', 'paid_and_active',
    'follow_up_scheduled', 'support_escalation', 'unreachable', 'not_interested', 'do_not_contact'
  )),
  assigned_agent_id uuid REFERENCES public.profiles(id),
  interested_plan_id text,
  interested_plan_name text,
  subscription_notes text,
  last_inspection_id uuid REFERENCES public.customer_service_inspections(id),
  next_follow_up_at timestamptz,
  do_not_contact boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_wf_status ON public.customer_service_workflow_states (cs_status);
CREATE INDEX IF NOT EXISTS idx_cs_wf_agent ON public.customer_service_workflow_states (assigned_agent_id);
GRANT SELECT ON public.customer_service_workflow_states TO authenticated;
GRANT ALL ON public.customer_service_workflow_states TO service_role;
ALTER TABLE public.customer_service_workflow_states ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_wf_read ON public.customer_service_workflow_states;
CREATE POLICY cs_wf_read ON public.customer_service_workflow_states FOR SELECT TO authenticated
  USING (assigned_agent_id = auth.uid() OR business_owner_id = auth.uid() OR public.is_admin());

-- 4. FOLLOW-UPS MANAGEMENT
-- ------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.customer_service_follow_ups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  agent_user_id uuid NOT NULL REFERENCES public.profiles(id),
  target_user_id uuid NOT NULL REFERENCES public.profiles(id),
  scheduled_at timestamptz NOT NULL,
  preferred_time text,
  reason text NOT NULL,
  stage text NOT NULL DEFAULT 'first_contact' CHECK (stage IN ('first_contact', 'missing_info', 'subscription_clarification', 'customer_requested', 'other')),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'completed', 'cancelled', 'rescheduled')),
  completed_at timestamptz,
  outcome text,
  notes text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_fu_agent_due ON public.customer_service_follow_ups (agent_user_id, scheduled_at) WHERE status = 'pending';
CREATE INDEX IF NOT EXISTS idx_cs_fu_target ON public.customer_service_follow_ups (target_user_id);
GRANT SELECT ON public.customer_service_follow_ups TO authenticated;
GRANT ALL ON public.customer_service_follow_ups TO service_role;
ALTER TABLE public.customer_service_follow_ups ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_fu_read ON public.customer_service_follow_ups;
CREATE POLICY cs_fu_read ON public.customer_service_follow_ups FOR SELECT TO authenticated
  USING (agent_user_id = auth.uid() OR public.is_admin());

-- 5. ESCALATIONS MANAGEMENT
-- ------------------------------------------------------------------------
CREATE SEQUENCE IF NOT EXISTS public.cs_escalation_seq START 1001;

CREATE TABLE IF NOT EXISTS public.customer_service_escalations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  case_number text NOT NULL UNIQUE DEFAULT ('CS-ESC-' || nextval('public.cs_escalation_seq')::text),
  agent_user_id uuid NOT NULL REFERENCES public.profiles(id),
  target_user_id uuid REFERENCES public.profiles(id),
  category text NOT NULL CHECK (category IN (
    'technical_issue', 'showroom_not_opening', 'listings_not_displaying', 'incorrect_info',
    'failed_payment', 'subscription_not_activating', 'login_account_issue', 'duplicate_business',
    'fraudulent_account', 'wrong_category', 'customer_complaint', 'privacy_security', 'other'
  )),
  priority text NOT NULL DEFAULT 'medium' CHECK (priority IN ('low', 'medium', 'high', 'critical')),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'under_review', 'assigned', 'awaiting_info', 'resolved', 'closed')),
  title text NOT NULL,
  description text NOT NULL,
  evidence_urls text[] NOT NULL DEFAULT '{}',
  transaction_reference text,
  assigned_to uuid REFERENCES public.profiles(id),
  resolution_notes text,
  resolved_at timestamptz,
  resolved_by uuid REFERENCES public.profiles(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_esc_agent ON public.customer_service_escalations (agent_user_id, status);
CREATE INDEX IF NOT EXISTS idx_cs_esc_target ON public.customer_service_escalations (target_user_id);
CREATE INDEX IF NOT EXISTS idx_cs_esc_status ON public.customer_service_escalations (status);
GRANT SELECT ON public.customer_service_escalations TO authenticated;
GRANT ALL ON public.customer_service_escalations TO service_role;
ALTER TABLE public.customer_service_escalations ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_esc_read ON public.customer_service_escalations;
CREATE POLICY cs_esc_read ON public.customer_service_escalations FOR SELECT TO authenticated
  USING (agent_user_id = auth.uid() OR assigned_to = auth.uid() OR public.is_admin());

-- 6. CUSTOMER INTELLIGENCE & FEEDBACK
-- ------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.customer_service_feedback (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  agent_user_id uuid NOT NULL REFERENCES public.profiles(id),
  target_user_id uuid REFERENCES public.profiles(id),
  category text NOT NULL CHECK (category IN (
    'hesitation_reason', 'feature_request', 'upload_problem', 'platform_confusion',
    'category_confusion', 'technical_issue', 'pricing_objection', 'demand_signal', 'retention_risk', 'general_feedback'
  )),
  feedback_text text NOT NULL,
  plan_objection_details text,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_fb_category ON public.customer_service_feedback (category, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_cs_fb_agent ON public.customer_service_feedback (agent_user_id);
GRANT SELECT ON public.customer_service_feedback TO authenticated;
GRANT ALL ON public.customer_service_feedback TO service_role;
ALTER TABLE public.customer_service_feedback ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_fb_read ON public.customer_service_feedback;
CREATE POLICY cs_fb_read ON public.customer_service_feedback FOR SELECT TO authenticated
  USING (agent_user_id = auth.uid() OR public.is_admin());

-- 7. MANAGEMENT QUALITY CONTROL REVIEWS
-- ------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.customer_service_qc_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  reviewed_by uuid NOT NULL REFERENCES public.profiles(id),
  target_user_id uuid NOT NULL REFERENCES public.profiles(id),
  agent_user_id uuid REFERENCES public.profiles(id),
  inspection_id uuid REFERENCES public.customer_service_inspections(id),
  rating int CHECK (rating BETWEEN 1 AND 5),
  is_genuine_business boolean DEFAULT true,
  is_correct_contact boolean DEFAULT true,
  is_showroom_inspected boolean DEFAULT true,
  is_three_product_rule_met boolean DEFAULT true,
  is_accurate_plan_info boolean DEFAULT true,
  is_subscription_status_correct boolean DEFAULT true,
  corrective_action_required text,
  review_notes text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_qc_target ON public.customer_service_qc_reviews (target_user_id);
CREATE INDEX IF NOT EXISTS idx_cs_qc_agent ON public.customer_service_qc_reviews (agent_user_id);
GRANT SELECT ON public.customer_service_qc_reviews TO authenticated;
GRANT ALL ON public.customer_service_qc_reviews TO service_role;
ALTER TABLE public.customer_service_qc_reviews ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS cs_qc_read ON public.customer_service_qc_reviews;
CREATE POLICY cs_qc_read ON public.customer_service_qc_reviews FOR SELECT TO authenticated
  USING (public.is_admin() OR agent_user_id = auth.uid());

-- ========================================================================
-- HELPER FUNCTIONS & GEOGRAPHIC SCOPE ENFORCEMENT
-- ========================================================================

CREATE OR REPLACE FUNCTION public._cs_account_location(p_user uuid)
RETURNS TABLE (country_code text, region_id uuid, city_id uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
  SELECT x.country_code, x.region_id, x.city_id FROM (
    SELECT st.country_code, c.region_id, st.city_id, 0 AS pri, st.updated_at AS ts
      FROM public.sellers s JOIN public.storefronts st ON st.seller_id = s.id
      LEFT JOIN public.cities c ON c.id = st.city_id
     WHERE s.owner_id = p_user
    UNION ALL
    SELECT r.country_code, c.region_id, a.city_id, 1, a.created_at
      FROM public.addresses a JOIN public.cities c ON c.id = a.city_id
      JOIN public.regions r ON r.id = c.region_id
     WHERE a.user_id = p_user
  ) x ORDER BY x.pri, x.ts DESC LIMIT 1
$$;
REVOKE ALL ON FUNCTION public._cs_account_location(uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._cs_in_scope(a public.customer_service_assignments, p_country text, p_region uuid, p_city uuid)
RETURNS boolean LANGUAGE sql IMMUTABLE
AS $$
  SELECT coalesce(p_country IS NOT NULL AND p_country = ANY (a.country_codes)
     AND ((cardinality(a.region_ids) = 0 AND cardinality(a.city_ids) = 0)
       OR (p_region IS NOT NULL AND p_region = ANY (a.region_ids))
       OR (p_city IS NOT NULL AND p_city = ANY (a.city_ids))), false)
$$;
REVOKE ALL ON FUNCTION public._cs_in_scope(public.customer_service_assignments, text, uuid, uuid) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._cs_my_assignment()
RETURNS public.customer_service_assignments
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
  SELECT * FROM public.customer_service_assignments
   WHERE agent_user_id = auth.uid() AND is_enabled AND revoked_at IS NULL
$$;
REVOKE ALL ON FUNCTION public._cs_my_assignment() FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public._cs_target_directory(a public.customer_service_assignments, p_target uuid)
RETURNS text LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE v_mode public.seller_mode; v_cc text; v_rid uuid; v_cid uuid;
BEGIN
  IF p_target IS NULL OR p_target = a.agent_user_id THEN RETURN NULL; END IF;
  SELECT s.mode INTO v_mode FROM public.sellers s WHERE s.owner_id = p_target LIMIT 1;
  IF v_mode IS NULL AND EXISTS (SELECT 1 FROM public.user_roles r WHERE r.user_id = p_target) THEN RETURN NULL; END IF;
  SELECT l.country_code, l.region_id, l.city_id INTO v_cc, v_rid, v_cid FROM public._cs_account_location(p_target) l;
  IF NOT public._cs_in_scope(a, v_cc, v_rid, v_cid) THEN RETURN NULL; END IF;
  RETURN CASE v_mode WHEN 'service' THEN 'service_provider' WHEN 'product' THEN 'product_merchant' ELSE 'customer' END;
END $$;
REVOKE ALL ON FUNCTION public._cs_target_directory(public.customer_service_assignments, uuid) FROM PUBLIC, anon, authenticated;

-- ========================================================================
-- DROP OLD SIGNATURES BEFORE RE-CREATING WITH EXPANDED COLUMNS
-- ========================================================================

DROP FUNCTION IF EXISTS public.admin_list_customer_service_assignments();
DROP FUNCTION IF EXISTS public.customer_service_directory(text, text, integer, integer);
DROP FUNCTION IF EXISTS public.customer_service_directory(text, text, text, integer, integer);
DROP FUNCTION IF EXISTS public.customer_service_log_contact(uuid, text, text, text, text);
DROP FUNCTION IF EXISTS public.customer_service_log_contact(uuid, text, text, text, text, text, text, text, timestamptz);
DROP FUNCTION IF EXISTS public.customer_service_contact_history(uuid, integer);

-- ========================================================================
-- REPRESENTATIVE OPERATIONAL RPCS
-- ========================================================================

-- 1. My Customer Service Assignment
CREATE OR REPLACE FUNCTION public.my_customer_service_assignment()
RETURNS TABLE (is_agent boolean, country_codes text[], region_names text[], city_names text[])
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF auth.uid() IS NULL OR a.id IS NULL THEN
    RETURN QUERY SELECT false, '{}'::text[], '{}'::text[], '{}'::text[];
    RETURN;
  END IF;
  RETURN QUERY SELECT true, a.country_codes,
    ARRAY(SELECT g.name FROM public.regions g WHERE g.id = ANY (a.region_ids) ORDER BY g.name),
    ARRAY(SELECT c.name FROM public.cities c WHERE c.id = ANY (a.city_ids) ORDER BY c.name);
END $$;

-- 2. Enhanced Customer Service Directory with 3-Product Rule, Marketer Attribution, Subscriptions & CS Status
CREATE OR REPLACE FUNCTION public.customer_service_directory(
  p_directory text,
  p_q text DEFAULT NULL,
  p_status text DEFAULT NULL,
  p_limit integer DEFAULT 30,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  user_id uuid,
  directory text,
  display_name text,
  email text,
  phone text,
  store_name text,
  store_slug text,
  seller_status text,
  is_verified boolean,
  country_code text,
  region_name text,
  city_name text,
  has_bio boolean,
  has_avatar boolean,
  has_cover boolean,
  has_location boolean,
  published_count bigint,
  qualifying_count bigint,
  has_three_products boolean,
  draft_count bigint,
  rejected_count bigint,
  joined_at timestamptz,
  last_contact_at timestamptz,
  last_outcome text,
  last_channel text,
  cs_status text,
  next_follow_up_at timestamptz,
  do_not_contact boolean,
  marketer_id uuid,
  marketer_name text,
  acquisition_code text,
  active_plan_id uuid,
  active_plan_name text,
  is_paid_active boolean,
  last_inspection_outcome text,
  last_inspection_at timestamptz,
  open_escalations_count bigint,
  total_count bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, auth, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_q text := nullif(btrim(coalesce(p_q, '')), '');
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF p_directory IS NULL OR p_directory NOT IN ('service_provider','product_merchant','customer') THEN
    RAISE EXCEPTION 'INVALID_DIRECTORY';
  END IF;
  p_limit := least(greatest(coalesce(p_limit, 30), 1), 100);
  p_offset := greatest(coalesce(p_offset, 0), 0);

  IF p_directory <> 'customer' THEN
    RETURN QUERY
    WITH base AS (
      SELECT s.owner_id AS uid, s.id AS sid, s.mode, s.status::text AS sstatus, s.is_verified AS verified, s.whatsapp_e164, s.created_at AS joined,
             st.display_name AS store, st.slug, st.bio, st.avatar_media_id, st.cover_media_id, st.country_code AS cc, st.city_id AS cid,
             c.name AS cname, g.name AS rname
        FROM public.sellers s
        JOIN public.storefronts st ON st.seller_id = s.id
        LEFT JOIN public.cities c ON c.id = st.city_id
        LEFT JOIN public.regions g ON g.id = c.region_id
       WHERE s.mode = (CASE WHEN p_directory = 'service_provider' THEN 'service' ELSE 'product' END)::public.seller_mode
         AND public._cs_in_scope(a, st.country_code, g.id, st.city_id)
         AND s.owner_id <> a.agent_user_id
    ), filtered AS (
      SELECT b.*, p.display_name AS pname, u.email::text AS uemail
        FROM base b
        JOIN public.profiles p ON p.id = b.uid
        LEFT JOIN auth.users u ON u.id = b.uid
       WHERE (v_q IS NULL OR b.store ILIKE '%'||v_q||'%' OR p.display_name ILIKE '%'||v_q||'%' OR u.email ILIKE '%'||v_q||'%'
              OR b.cname ILIKE '%'||v_q||'%' OR b.slug ILIKE '%'||v_q||'%')
    ), counted AS (
      SELECT f.*,
        CASE WHEN f.mode = 'service' THEN (SELECT count(*) FROM public.services v WHERE v.seller_id = f.sid AND v.status = 'published')
             ELSE (SELECT count(*) FROM public.listings l WHERE l.seller_id = f.sid AND l.status = 'published') END AS pub_cnt,
        CASE WHEN f.mode = 'service' THEN (SELECT count(*) FROM public.services v WHERE v.seller_id = f.sid AND v.status = 'published' AND v.title IS NOT NULL AND length(v.title) >= 3)
             ELSE (SELECT count(*) FROM public.listings l WHERE l.seller_id = f.sid AND l.status = 'published' AND l.title IS NOT NULL AND length(l.title) >= 3 AND EXISTS (SELECT 1 FROM public.listing_media lm WHERE lm.listing_id = l.id)) END AS qual_cnt,
        CASE WHEN f.mode = 'service' THEN (SELECT count(*) FROM public.services v WHERE v.seller_id = f.sid AND v.status = 'draft')
             ELSE (SELECT count(*) FROM public.listings l WHERE l.seller_id = f.sid AND l.status = 'draft') END AS drf_cnt,
        CASE WHEN f.mode = 'service' THEN (SELECT count(*) FROM public.services v WHERE v.seller_id = f.sid AND v.status = 'rejected')
             ELSE (SELECT count(*) FROM public.listings l WHERE l.seller_id = f.sid AND l.status = 'rejected') END AS rej_cnt,
        wf.cs_status AS cur_cs_status,
        wf.next_follow_up_at AS cur_next_follow_up,
        coalesce(wf.do_not_contact, false) AS cur_dnc,
        mba.marketer_id AS m_id,
        mp_prof.display_name AS m_name,
        mba.acquisition_code_used AS acq_code,
        sub.plan_id AS sub_plan_id,
        pln.name AS sub_plan_name,
        (sub.status = 'active' AND (sub.expires_at IS NULL OR sub.expires_at > now()) AND coalesce(pln.amount_monthly, 0) > 0) AS sub_paid_active,
        insp.outcome AS last_insp_outcome,
        insp.created_at AS last_insp_at,
        (SELECT count(*) FROM public.customer_service_escalations esc WHERE esc.target_user_id = f.uid AND esc.status IN ('open','under_review','assigned','awaiting_info')) AS esc_cnt
      FROM filtered f
      LEFT JOIN public.customer_service_workflow_states wf ON wf.business_owner_id = f.uid
      LEFT JOIN public.marketer_business_attributions mba ON mba.owner_user_id = f.uid
      LEFT JOIN public.marketer_profiles mp ON mp.id = mba.marketer_id
      LEFT JOIN public.profiles mp_prof ON mp_prof.id = mp.user_id
      LEFT JOIN LATERAL (
        SELECT ss.plan_id, ss.status, ss.expires_at
          FROM public.seller_subscriptions ss
         WHERE ss.seller_id = f.sid AND ss.status = 'active' AND (ss.expires_at IS NULL OR ss.expires_at > now())
         ORDER BY ss.created_at DESC LIMIT 1
      ) sub ON true
      LEFT JOIN public.plans pln ON pln.id = sub.plan_id
      LEFT JOIN LATERAL (
        SELECT i.outcome, i.created_at FROM public.customer_service_inspections i
         WHERE i.business_owner_id = f.uid ORDER BY i.created_at DESC LIMIT 1
      ) insp ON true
    )
    SELECT
      c.uid,
      p_directory,
      coalesce(nullif(c.pname, ''), c.store),
      c.uemail,
      c.whatsapp_e164,
      c.store,
      c.slug,
      c.sstatus,
      c.verified,
      c.cc,
      c.rname,
      c.cname,
      coalesce(btrim(c.bio), '') <> '',
      c.avatar_media_id IS NOT NULL,
      c.cover_media_id IS NOT NULL,
      c.cid IS NOT NULL,
      c.pub_cnt,
      c.qual_cnt,
      (c.qual_cnt >= 3),
      c.drf_cnt,
      c.rej_cnt,
      c.joined,
      lc.created_at,
      lc.outcome,
      lc.channel,
      coalesce(c.cur_cs_status, 'new_registration'),
      c.cur_next_follow_up,
      c.cur_dnc,
      c.m_id,
      c.m_name,
      c.acq_code,
      c.sub_plan_id,
      c.sub_plan_name,
      coalesce(c.sub_paid_active, false),
      c.last_insp_outcome,
      c.last_insp_at,
      c.esc_cnt,
      count(*) OVER ()
    FROM counted c
    LEFT JOIN LATERAL (
      SELECT l.created_at, l.outcome, l.channel FROM public.customer_service_contact_logs l
       WHERE l.target_user_id = c.uid ORDER BY l.created_at DESC LIMIT 1
    ) lc ON true
    WHERE (p_status IS NULL OR p_status = '' OR coalesce(c.cur_cs_status, 'new_registration') = p_status)
    ORDER BY lc.created_at NULLS FIRST, c.joined DESC
    LIMIT p_limit OFFSET p_offset;
  ELSE
    RETURN QUERY
    WITH base AS (
      SELECT p.id AS uid, p.display_name AS pname, p.phone AS pphone, p.created_at AS joined,
             loc.country_code AS cc, loc.region_id AS rid, loc.city_id AS cid
        FROM public.profiles p
        CROSS JOIN LATERAL public._cs_account_location(p.id) loc
       WHERE NOT EXISTS (SELECT 1 FROM public.sellers s WHERE s.owner_id = p.id)
         AND NOT EXISTS (SELECT 1 FROM public.user_roles r WHERE r.user_id = p.id)
         AND p.id <> a.agent_user_id
         AND public._cs_in_scope(a, loc.country_code, loc.region_id, loc.city_id)
    ), filtered AS (
      SELECT b.*, u.email::text AS uemail, c.name AS cname, g.name AS rname
        FROM base b
        LEFT JOIN auth.users u ON u.id = b.uid
        LEFT JOIN public.cities c ON c.id = b.cid
        LEFT JOIN public.regions g ON g.id = b.rid
       WHERE (v_q IS NULL OR b.pname ILIKE '%'||v_q||'%' OR u.email ILIKE '%'||v_q||'%' OR c.name ILIKE '%'||v_q||'%')
    )
    SELECT
      f.uid,
      p_directory,
      coalesce(nullif(f.pname, ''), split_part(f.uemail, '@', 1)),
      f.uemail,
      f.pphone,
      NULL::text,
      NULL::text,
      NULL::text,
      NULL::boolean,
      f.cc,
      f.rname,
      f.cname,
      false,
      false,
      false,
      f.cid IS NOT NULL,
      0::bigint,
      0::bigint,
      false,
      0::bigint,
      0::bigint,
      f.joined,
      lc.created_at,
      lc.outcome,
      lc.channel,
      coalesce(wf.cs_status, 'new_registration'),
      wf.next_follow_up_at,
      coalesce(wf.do_not_contact, false),
      NULL::uuid,
      NULL::text,
      NULL::text,
      NULL::uuid,
      NULL::text,
      false,
      NULL::text,
      NULL::timestamptz,
      (SELECT count(*) FROM public.customer_service_escalations esc WHERE esc.target_user_id = f.uid AND esc.status IN ('open','under_review','assigned','awaiting_info')),
      count(*) OVER ()
    FROM filtered f
    LEFT JOIN public.customer_service_workflow_states wf ON wf.business_owner_id = f.uid
    LEFT JOIN LATERAL (
      SELECT l.created_at, l.outcome, l.channel FROM public.customer_service_contact_logs l
       WHERE l.target_user_id = f.uid ORDER BY l.created_at DESC LIMIT 1
    ) lc ON true
    WHERE (p_status IS NULL OR p_status = '' OR coalesce(wf.cs_status, 'new_registration') = p_status)
    ORDER BY lc.created_at NULLS FIRST, f.joined DESC
    LIMIT p_limit OFFSET p_offset;
  END IF;
END $$;

-- 3. Record Showroom Inspection (Enforces 3-Product Rule for Free Showrooms)
CREATE OR REPLACE FUNCTION public.customer_service_record_inspection(
  p_target uuid,
  p_checklist_results jsonb,
  p_deficiencies text[],
  p_notes text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_dir text;
  v_sid uuid;
  v_mode public.seller_mode;
  v_pub_cnt int := 0;
  v_qual_cnt int := 0;
  v_has_three boolean := false;
  v_pct int := 0;
  v_outcome text;
  v_insp_id uuid;
  v_next_status text;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  v_dir := public._cs_target_directory(a, p_target);
  IF v_dir IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;

  IF v_dir <> 'customer' THEN
    SELECT s.id, s.mode INTO v_sid, v_mode FROM public.sellers s WHERE s.owner_id = p_target LIMIT 1;
    IF v_sid IS NOT NULL THEN
      IF v_mode = 'service' THEN
        SELECT count(*),
               count(*) FILTER (WHERE v.title IS NOT NULL AND length(v.title) >= 3)
          INTO v_pub_cnt, v_qual_cnt
          FROM public.services v WHERE v.seller_id = v_sid AND v.status = 'published';
        v_has_three := (v_qual_cnt >= 1);
      ELSE
        SELECT count(*),
               count(*) FILTER (WHERE l.title IS NOT NULL AND length(l.title) >= 3 AND EXISTS (SELECT 1 FROM public.listing_media lm WHERE lm.listing_id = l.id))
          INTO v_pub_cnt, v_qual_cnt
          FROM public.listings l WHERE l.seller_id = v_sid AND l.status = 'published';
        v_has_three := (v_qual_cnt >= 3);
      END IF;
    END IF;
  END IF;

  IF cardinality(p_deficiencies) = 0 AND (v_dir = 'customer' OR v_has_three) THEN
    v_outcome := 'complete';
    v_pct := 100;
    v_next_status := 'free_showroom_complete';
  ELSE
    v_outcome := 'deficiencies_identified';
    v_pct := greatest(least(100 - (cardinality(p_deficiencies) * 15), 90), 20);
    v_next_status := 'incomplete_showroom';
  END IF;

  INSERT INTO public.customer_service_inspections (
    agent_user_id, business_owner_id, directory, checklist_results,
    published_products_count, qualifying_products_count, has_three_products,
    completion_percentage, deficiencies, outcome, notes
  ) VALUES (
    a.agent_user_id, p_target, v_dir, coalesce(p_checklist_results, '{}'::jsonb),
    v_pub_cnt, v_qual_cnt, v_has_three,
    v_pct, coalesce(p_deficiencies, '{}'), v_outcome, nullif(btrim(p_notes), '')
  ) RETURNING id INTO v_insp_id;

  INSERT INTO public.customer_service_workflow_states (
    business_owner_id, cs_status, assigned_agent_id, last_inspection_id, updated_at
  ) VALUES (
    p_target, v_next_status, a.agent_user_id, v_insp_id, now()
  )
  ON CONFLICT (business_owner_id) DO UPDATE SET
    cs_status = CASE
      WHEN customer_service_workflow_states.cs_status IN ('paid_and_active', 'support_escalation') THEN customer_service_workflow_states.cs_status
      ELSE EXCLUDED.cs_status
    END,
    assigned_agent_id = a.agent_user_id,
    last_inspection_id = v_insp_id,
    updated_at = now();

  RETURN v_insp_id;
END $$;

-- 4. Inspection History
CREATE OR REPLACE FUNCTION public.customer_service_inspection_history(p_target uuid)
RETURNS TABLE (
  id uuid,
  agent_name text,
  directory text,
  checklist_results jsonb,
  published_products_count int,
  qualifying_products_count int,
  has_three_products boolean,
  completion_percentage int,
  deficiencies text[],
  outcome text,
  notes text,
  created_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT public.is_admin() THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF NOT public.is_admin() AND public._cs_target_directory(a, p_target) IS NULL THEN
    RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE';
  END IF;

  RETURN QUERY
  SELECT i.id, p.display_name, i.directory, i.checklist_results,
         i.published_products_count, i.qualifying_products_count, i.has_three_products,
         i.completion_percentage, i.deficiencies, i.outcome, i.notes, i.created_at
    FROM public.customer_service_inspections i
    LEFT JOIN public.profiles p ON p.id = i.agent_user_id
   WHERE i.business_owner_id = p_target
   ORDER BY i.created_at DESC;
END $$;

-- 5. Enhanced Log Contact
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
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_dir text;
  v_id uuid;
  v_next_status text;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  v_dir := public._cs_target_directory(a, p_target);
  IF v_dir IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;

  INSERT INTO public.customer_service_contact_logs (
    agent_user_id, target_user_id, directory, channel, template_key, outcome, note,
    customer_response, questions_raised, subscription_interest, next_follow_up_at
  ) VALUES (
    a.agent_user_id, p_target, v_dir, p_channel, nullif(btrim(p_template), ''),
    p_outcome, nullif(left(btrim(coalesce(p_note, '')), 1000), ''),
    nullif(btrim(p_customer_response), ''), nullif(btrim(p_questions), ''),
    nullif(btrim(p_subscription_interest), ''), p_next_follow_up
  ) RETURNING id INTO v_id;

  IF p_outcome = 'declined' THEN
    v_next_status := 'not_interested';
  ELSIF p_outcome = 'no_answer' OR p_outcome = 'wrong_number' THEN
    v_next_status := 'unreachable';
  ELSIF p_subscription_interest IS NOT NULL AND p_subscription_interest <> '' THEN
    v_next_status := 'subscription_interested';
  ELSIF p_next_follow_up IS NOT NULL THEN
    v_next_status := 'follow_up_scheduled';
  ELSE
    v_next_status := 'contacted';
  END IF;

  INSERT INTO public.customer_service_workflow_states (
    business_owner_id, cs_status, assigned_agent_id, next_follow_up_at,
    interested_plan_name, updated_at
  ) VALUES (
    p_target, v_next_status, a.agent_user_id, p_next_follow_up,
    nullif(btrim(p_subscription_interest), ''), now()
  )
  ON CONFLICT (business_owner_id) DO UPDATE SET
    cs_status = CASE
      WHEN customer_service_workflow_states.cs_status IN ('paid_and_active', 'support_escalation') THEN customer_service_workflow_states.cs_status
      ELSE EXCLUDED.cs_status
    END,
    assigned_agent_id = a.agent_user_id,
    next_follow_up_at = coalesce(EXCLUDED.next_follow_up_at, customer_service_workflow_states.next_follow_up_at),
    interested_plan_name = coalesce(EXCLUDED.interested_plan_name, customer_service_workflow_states.interested_plan_name),
    updated_at = now();

  RETURN v_id;
END $$;

-- Contact History
CREATE OR REPLACE FUNCTION public.customer_service_contact_history(p_target uuid, p_limit integer DEFAULT 20)
RETURNS TABLE (id uuid, agent_name text, channel text, template_key text, outcome text, note text, customer_response text, questions_raised text, subscription_interest text, next_follow_up_at timestamptz, created_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT public.is_admin() THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF NOT public.is_admin() AND public._cs_target_directory(a, p_target) IS NULL THEN
    RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE';
  END IF;

  RETURN QUERY
  SELECT l.id, p.display_name, l.channel, l.template_key, l.outcome, l.note,
         l.customer_response, l.questions_raised, l.subscription_interest, l.next_follow_up_at, l.created_at
    FROM public.customer_service_contact_logs l
    LEFT JOIN public.profiles p ON p.id = l.agent_user_id
   WHERE l.target_user_id = p_target
   ORDER BY l.created_at DESC
   LIMIT least(greatest(coalesce(p_limit, 20), 1), 100);
END $$;

-- 6. Schedule Follow-Up
CREATE OR REPLACE FUNCTION public.customer_service_schedule_follow_up(
  p_target uuid,
  p_scheduled_at timestamptz,
  p_reason text,
  p_preferred_time text DEFAULT NULL,
  p_stage text DEFAULT 'first_contact'
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_id uuid;
  v_dnc boolean;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF public._cs_target_directory(a, p_target) IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;

  SELECT do_not_contact INTO v_dnc FROM public.customer_service_workflow_states WHERE business_owner_id = p_target;
  IF coalesce(v_dnc, false) THEN
    RAISE EXCEPTION 'CUSTOMER_MARKED_DO_NOT_CONTACT';
  END IF;

  INSERT INTO public.customer_service_follow_ups (
    agent_user_id, target_user_id, scheduled_at, preferred_time, reason, stage
  ) VALUES (
    a.agent_user_id, p_target, p_scheduled_at, nullif(btrim(p_preferred_time), ''),
    p_reason, coalesce(p_stage, 'first_contact')
  ) RETURNING id INTO v_id;

  UPDATE public.customer_service_workflow_states
     SET cs_status = CASE WHEN cs_status IN ('paid_and_active','support_escalation') THEN cs_status ELSE 'follow_up_scheduled' END,
         next_follow_up_at = p_scheduled_at,
         updated_at = now()
   WHERE business_owner_id = p_target;

  RETURN v_id;
END $$;

-- 7. Complete Follow-Up
CREATE OR REPLACE FUNCTION public.customer_service_complete_follow_up(
  p_follow_up_id uuid,
  p_outcome text,
  p_notes text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_target uuid;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;

  UPDATE public.customer_service_follow_ups
     SET status = 'completed',
         completed_at = now(),
         outcome = p_outcome,
         notes = nullif(btrim(p_notes), '')
   WHERE id = p_follow_up_id AND (agent_user_id = a.agent_user_id OR public.is_admin())
  RETURNING target_user_id INTO v_target;

  IF v_target IS NULL THEN RAISE EXCEPTION 'FOLLOW_UP_NOT_FOUND'; END IF;

  UPDATE public.customer_service_workflow_states
     SET next_follow_up_at = NULL, updated_at = now()
   WHERE business_owner_id = v_target;
END $$;

-- 8. Representative Follow-ups Queue
CREATE OR REPLACE FUNCTION public.customer_service_my_follow_ups(p_filter text DEFAULT 'all')
RETURNS TABLE (
  id uuid,
  target_user_id uuid,
  target_name text,
  target_phone text,
  target_store text,
  target_slug text,
  target_location text,
  scheduled_at timestamptz,
  preferred_time text,
  reason text,
  stage text,
  status text,
  created_at timestamptz,
  is_overdue boolean,
  is_due_today boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;

  RETURN QUERY
  SELECT
    fu.id,
    fu.target_user_id,
    p.display_name,
    p.phone,
    st.display_name,
    st.slug,
    coalesce(c.name || ', ' || st.country_code, st.country_code),
    fu.scheduled_at,
    fu.preferred_time,
    fu.reason,
    fu.stage,
    fu.status,
    fu.created_at,
    (fu.status = 'pending' AND fu.scheduled_at < now()),
    (fu.status = 'pending' AND fu.scheduled_at >= date_trunc('day', now()) AND fu.scheduled_at < date_trunc('day', now()) + interval '1 day')
  FROM public.customer_service_follow_ups fu
  JOIN public.profiles p ON p.id = fu.target_user_id
  LEFT JOIN public.sellers s ON s.owner_id = fu.target_user_id
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  LEFT JOIN public.cities c ON c.id = st.city_id
  WHERE fu.agent_user_id = a.agent_user_id
    AND (
      p_filter = 'all'
      OR (p_filter = 'due_today' AND fu.status = 'pending' AND fu.scheduled_at >= date_trunc('day', now()) AND fu.scheduled_at < date_trunc('day', now()) + interval '1 day')
      OR (p_filter = 'overdue' AND fu.status = 'pending' AND fu.scheduled_at < now())
      OR (p_filter = 'upcoming' AND fu.status = 'pending' AND fu.scheduled_at >= date_trunc('day', now()) + interval '1 day')
    )
  ORDER BY fu.scheduled_at ASC;
END $$;

-- 9. Raise Escalation Case
CREATE OR REPLACE FUNCTION public.customer_service_raise_escalation(
  p_target uuid,
  p_category text,
  p_priority text,
  p_title text,
  p_description text,
  p_transaction_ref text DEFAULT NULL,
  p_evidence_urls text[] DEFAULT '{}'
)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_case_num text;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF p_target IS NOT NULL AND public._cs_target_directory(a, p_target) IS NULL THEN
    RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE';
  END IF;

  INSERT INTO public.customer_service_escalations (
    agent_user_id, target_user_id, category, priority, title, description,
    transaction_reference, evidence_urls
  ) VALUES (
    a.agent_user_id, p_target, p_category, coalesce(p_priority, 'medium'),
    p_title, p_description, nullif(btrim(p_transaction_ref), ''), coalesce(p_evidence_urls, '{}')
  ) RETURNING case_number INTO v_case_num;

  IF p_target IS NOT NULL THEN
    UPDATE public.customer_service_workflow_states
       SET cs_status = 'support_escalation', updated_at = now()
     WHERE business_owner_id = p_target;
  END IF;

  RETURN v_case_num;
END $$;

-- 10. Representative's Escalations
CREATE OR REPLACE FUNCTION public.customer_service_my_escalations()
RETURNS TABLE (
  id uuid,
  case_number text,
  target_user_id uuid,
  target_name text,
  category text,
  priority text,
  status text,
  title text,
  description text,
  transaction_reference text,
  resolution_notes text,
  resolved_at timestamptz,
  created_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;

  RETURN QUERY
  SELECT
    e.id, e.case_number, e.target_user_id, p.display_name,
    e.category, e.priority, e.status, e.title, e.description,
    e.transaction_reference, e.resolution_notes, e.resolved_at, e.created_at
  FROM public.customer_service_escalations e
  LEFT JOIN public.profiles p ON p.id = e.target_user_id
  WHERE e.agent_user_id = a.agent_user_id
  ORDER BY e.created_at DESC;
END $$;

-- 11. Record Customer Feedback / Intelligence
CREATE OR REPLACE FUNCTION public.customer_service_record_feedback(
  p_target uuid,
  p_category text,
  p_feedback text,
  p_plan_objections text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_id uuid;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF p_target IS NOT NULL AND public._cs_target_directory(a, p_target) IS NULL THEN
    RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE';
  END IF;

  INSERT INTO public.customer_service_feedback (
    agent_user_id, target_user_id, category, feedback_text, plan_objection_details
  ) VALUES (
    a.agent_user_id, p_target, p_category, p_feedback, nullif(btrim(p_plan_objections), '')
  ) RETURNING id INTO v_id;

  RETURN v_id;
END $$;

-- 12. Representative Dashboard Operational Indicators
CREATE OR REPLACE FUNCTION public.customer_service_overview_metrics()
RETURNS TABLE (
  total_assigned_scope bigint,
  awaiting_review bigint,
  reviewed bigint,
  incomplete_showrooms bigint,
  awaiting_first_contact bigint,
  successfully_contacted bigint,
  showrooms_completed bigint,
  subscription_interested bigint,
  awaiting_payment bigint,
  verified_paid_subscribers bigint,
  follow_ups_due_today bigint,
  overdue_follow_ups bigint,
  open_escalations bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE a public.customer_service_assignments;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;

  RETURN QUERY
  WITH in_scope_sellers AS (
    SELECT s.owner_id AS uid, s.id AS sid, s.mode
      FROM public.sellers s
      JOIN public.storefronts st ON st.seller_id = s.id
      LEFT JOIN public.cities c ON c.id = st.city_id
      LEFT JOIN public.regions g ON g.id = c.region_id
     WHERE public._cs_in_scope(a, st.country_code, g.id, st.city_id)
       AND s.owner_id <> a.agent_user_id
  )
  SELECT
    (SELECT count(*) FROM in_scope_sellers),
    (SELECT count(*) FROM in_scope_sellers iss LEFT JOIN public.customer_service_inspections i ON i.business_owner_id = iss.uid WHERE i.id IS NULL),
    (SELECT count(DISTINCT business_owner_id) FROM public.customer_service_inspections WHERE business_owner_id IN (SELECT uid FROM in_scope_sellers)),
    (SELECT count(*) FROM in_scope_sellers iss JOIN public.customer_service_workflow_states wf ON wf.business_owner_id = iss.uid WHERE wf.cs_status = 'incomplete_showroom'),
    (SELECT count(*) FROM in_scope_sellers iss LEFT JOIN public.customer_service_contact_logs l ON l.target_user_id = iss.uid WHERE l.id IS NULL),
    (SELECT count(DISTINCT target_user_id) FROM public.customer_service_contact_logs WHERE agent_user_id = a.agent_user_id AND outcome = 'reached'),
    (SELECT count(*) FROM in_scope_sellers iss JOIN public.customer_service_workflow_states wf ON wf.business_owner_id = iss.uid WHERE wf.cs_status = 'free_showroom_complete'),
    (SELECT count(*) FROM in_scope_sellers iss JOIN public.customer_service_workflow_states wf ON wf.business_owner_id = iss.uid WHERE wf.cs_status = 'subscription_interested'),
    (SELECT count(*) FROM in_scope_sellers iss JOIN public.customer_service_workflow_states wf ON wf.business_owner_id = iss.uid WHERE wf.cs_status = 'awaiting_payment'),
    (SELECT count(DISTINCT ss.seller_id) FROM in_scope_sellers iss
       JOIN public.seller_subscriptions ss ON ss.seller_id = iss.sid
       JOIN public.plans p ON p.id = ss.plan_id
      WHERE ss.status = 'active' AND (ss.expires_at IS NULL OR ss.expires_at > now()) AND coalesce(p.amount_monthly, 0) > 0),
    (SELECT count(*) FROM public.customer_service_follow_ups fu
      WHERE fu.agent_user_id = a.agent_user_id AND fu.status = 'pending' AND fu.scheduled_at >= date_trunc('day', now()) AND fu.scheduled_at < date_trunc('day', now()) + interval '1 day'),
    (SELECT count(*) FROM public.customer_service_follow_ups fu
      WHERE fu.agent_user_id = a.agent_user_id AND fu.status = 'pending' AND fu.scheduled_at < now()),
    (SELECT count(*) FROM public.customer_service_escalations esc
      WHERE esc.agent_user_id = a.agent_user_id AND esc.status IN ('open','under_review','assigned','awaiting_info'));
END $$;

-- 13. Update Customer Service Status (Enforces Financial Safeguard)
CREATE OR REPLACE FUNCTION public.customer_service_update_status(
  p_target uuid,
  p_status text,
  p_interested_plan_id text DEFAULT NULL,
  p_interested_plan_name text DEFAULT NULL,
  p_notes text DEFAULT NULL,
  p_do_not_contact boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_is_paid boolean := false;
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
       WHERE s.owner_id = p_target
         AND ss.status = 'active'
         AND (ss.expires_at IS NULL OR ss.expires_at > now())
         AND coalesce(p.amount_monthly, 0) > 0
    ) INTO v_is_paid;

    IF NOT v_is_paid AND NOT public.is_admin() THEN
      RAISE EXCEPTION 'CANNOT_MANUALLY_CONFIRM_PAYMENT: Target account does not have a verified active paid subscription in system.';
    END IF;
  END IF;

  INSERT INTO public.customer_service_workflow_states (
    business_owner_id, cs_status, assigned_agent_id, interested_plan_id,
    interested_plan_name, subscription_notes, do_not_contact, updated_at
  ) VALUES (
    p_target, p_status, a.agent_user_id, p_interested_plan_id,
    p_interested_plan_name, nullif(btrim(p_notes), ''), coalesce(p_do_not_contact, false), now()
  )
  ON CONFLICT (business_owner_id) DO UPDATE SET
    cs_status = EXCLUDED.cs_status,
    interested_plan_id = coalesce(EXCLUDED.interested_plan_id, customer_service_workflow_states.interested_plan_id),
    interested_plan_name = coalesce(EXCLUDED.interested_plan_name, customer_service_workflow_states.interested_plan_name),
    subscription_notes = coalesce(EXCLUDED.subscription_notes, customer_service_workflow_states.subscription_notes),
    do_not_contact = coalesce(EXCLUDED.do_not_contact, customer_service_workflow_states.do_not_contact),
    updated_at = now();
END $$;

-- ========================================================================
-- FOUNDER COMMAND CENTER MANAGEMENT RPCS
-- ========================================================================

-- 1. Founder Department Overview Metrics
CREATE OR REPLACE FUNCTION public.admin_customer_service_overview(p_since timestamptz DEFAULT NULL)
RETURNS TABLE (
  total_representatives bigint,
  active_representatives bigint,
  revoked_representatives bigint,
  total_businesses_pipeline bigint,
  new_registrations bigint,
  awaiting_review bigint,
  incomplete_showrooms bigint,
  completed_showrooms bigint,
  businesses_contacted bigint,
  awaiting_response bigint,
  interested_businesses bigint,
  awaiting_payment bigint,
  verified_paid_subscribers bigint,
  follow_ups_due bigint,
  overdue_follow_ups bigint,
  open_escalations bigint,
  resolved_escalations bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  RETURN QUERY
  SELECT
    (SELECT count(*) FROM public.customer_service_assignments),
    (SELECT count(*) FROM public.customer_service_assignments WHERE is_enabled AND revoked_at IS NULL),
    (SELECT count(*) FROM public.customer_service_assignments WHERE NOT is_enabled OR revoked_at IS NOT NULL),
    (SELECT count(*) FROM public.sellers WHERE p_since IS NULL OR created_at >= p_since),
    (SELECT count(*) FROM public.sellers s LEFT JOIN public.customer_service_workflow_states wf ON wf.business_owner_id = s.owner_id
      WHERE (p_since IS NULL OR s.created_at >= p_since) AND (wf.cs_status IS NULL OR wf.cs_status = 'new_registration')),
    (SELECT count(*) FROM public.sellers s LEFT JOIN public.customer_service_inspections i ON i.business_owner_id = s.owner_id
      WHERE (p_since IS NULL OR s.created_at >= p_since) AND i.id IS NULL),
    (SELECT count(*) FROM public.customer_service_workflow_states WHERE cs_status = 'incomplete_showroom' AND (p_since IS NULL OR created_at >= p_since)),
    (SELECT count(*) FROM public.customer_service_workflow_states WHERE cs_status = 'free_showroom_complete' AND (p_since IS NULL OR created_at >= p_since)),
    (SELECT count(DISTINCT target_user_id) FROM public.customer_service_contact_logs WHERE outcome = 'reached' AND (p_since IS NULL OR created_at >= p_since)),
    (SELECT count(*) FROM public.customer_service_workflow_states WHERE cs_status = 'awaiting_customer_response' AND (p_since IS NULL OR created_at >= p_since)),
    (SELECT count(*) FROM public.customer_service_workflow_states WHERE cs_status = 'subscription_interested' AND (p_since IS NULL OR created_at >= p_since)),
    (SELECT count(*) FROM public.customer_service_workflow_states WHERE cs_status = 'awaiting_payment' AND (p_since IS NULL OR created_at >= p_since)),
    (SELECT count(DISTINCT ss.seller_id) FROM public.seller_subscriptions ss
       JOIN public.plans p ON p.id = ss.plan_id
      WHERE ss.status = 'active' AND (ss.expires_at IS NULL OR ss.expires_at > now()) AND coalesce(p.amount_monthly, 0) > 0
        AND (p_since IS NULL OR ss.created_at >= p_since)),
    (SELECT count(*) FROM public.customer_service_follow_ups WHERE status = 'pending' AND scheduled_at >= date_trunc('day', now())),
    (SELECT count(*) FROM public.customer_service_follow_ups WHERE status = 'pending' AND scheduled_at < now()),
    (SELECT count(*) FROM public.customer_service_escalations WHERE status IN ('open','under_review','assigned','awaiting_info') AND (p_since IS NULL OR created_at >= p_since)),
    (SELECT count(*) FROM public.customer_service_escalations WHERE status IN ('resolved','closed') AND (p_since IS NULL OR created_at >= p_since));
END $$;

-- 2. Founder Representative List with Deep Counters
CREATE OR REPLACE FUNCTION public.admin_list_customer_service_assignments()
RETURNS TABLE (
  agent_user_id uuid,
  display_name text,
  email text,
  is_enabled boolean,
  country_codes text[],
  region_ids uuid[],
  city_ids uuid[],
  region_names text[],
  city_names text[],
  note text,
  updated_at timestamptz,
  created_at timestamptz,
  contacts_total bigint,
  contacts_30d bigint,
  inspections_count bigint,
  showrooms_completed bigint,
  conversions_count bigint,
  open_escalations bigint,
  overdue_follow_ups bigint,
  last_activity_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, auth, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  RETURN QUERY
  SELECT
    a.agent_user_id,
    p.display_name,
    u.email::text,
    a.is_enabled,
    a.country_codes,
    a.region_ids,
    a.city_ids,
    ARRAY(SELECT g.name FROM public.regions g WHERE g.id = ANY (a.region_ids) ORDER BY g.name),
    ARRAY(SELECT c.name FROM public.cities c WHERE c.id = ANY (a.city_ids) ORDER BY c.name),
    a.note,
    a.updated_at,
    a.created_at,
    (SELECT count(*) FROM public.customer_service_contact_logs l WHERE l.agent_user_id = a.agent_user_id),
    (SELECT count(*) FROM public.customer_service_contact_logs l WHERE l.agent_user_id = a.agent_user_id AND l.created_at > now() - interval '30 days'),
    (SELECT count(*) FROM public.customer_service_inspections i WHERE i.agent_user_id = a.agent_user_id),
    (SELECT count(*) FROM public.customer_service_inspections i WHERE i.agent_user_id = a.agent_user_id AND i.outcome = 'complete'),
    (SELECT count(DISTINCT ss.seller_id) FROM public.customer_service_contact_logs l
       JOIN public.sellers s ON s.owner_id = l.target_user_id
       JOIN public.seller_subscriptions ss ON ss.seller_id = s.id
       JOIN public.plans pl ON pl.id = ss.plan_id
      WHERE l.agent_user_id = a.agent_user_id AND ss.status = 'active' AND coalesce(pl.amount_monthly, 0) > 0 AND ss.created_at >= l.created_at),
    (SELECT count(*) FROM public.customer_service_escalations e WHERE e.agent_user_id = a.agent_user_id AND e.status IN ('open','under_review','assigned','awaiting_info')),
    (SELECT count(*) FROM public.customer_service_follow_ups f WHERE f.agent_user_id = a.agent_user_id AND f.status = 'pending' AND f.scheduled_at < now()),
    (SELECT greatest(
       (SELECT max(l.created_at) FROM public.customer_service_contact_logs l WHERE l.agent_user_id = a.agent_user_id),
       (SELECT max(i.created_at) FROM public.customer_service_inspections i WHERE i.agent_user_id = a.agent_user_id)
     ))
  FROM public.customer_service_assignments a
  JOIN public.profiles p ON p.id = a.agent_user_id
  LEFT JOIN auth.users u ON u.id = a.agent_user_id
  ORDER BY a.is_enabled DESC, a.updated_at DESC;
END $$;

-- 3. Founder Single Representative Deep Dossier View
CREATE OR REPLACE FUNCTION public.admin_customer_service_rep_dossier(p_agent_id uuid)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_agent record;
  v_metrics jsonb;
  v_inspections jsonb;
  v_contacts jsonb;
  v_follow_ups jsonb;
  v_escalations jsonb;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  SELECT a.*, p.display_name, u.email::text INTO v_agent
    FROM public.customer_service_assignments a
    JOIN public.profiles p ON p.id = a.agent_user_id
    LEFT JOIN auth.users u ON u.id = a.agent_user_id
   WHERE a.agent_user_id = p_agent_id;

  IF v_agent.id IS NULL THEN RAISE EXCEPTION 'AGENT_NOT_FOUND'; END IF;

  SELECT jsonb_build_object(
    'total_contacts', (SELECT count(*) FROM public.customer_service_contact_logs WHERE agent_user_id = p_agent_id),
    'reached_contacts', (SELECT count(*) FROM public.customer_service_contact_logs WHERE agent_user_id = p_agent_id AND outcome = 'reached'),
    'inspections_count', (SELECT count(*) FROM public.customer_service_inspections WHERE agent_user_id = p_agent_id),
    'showrooms_completed', (SELECT count(*) FROM public.customer_service_inspections WHERE agent_user_id = p_agent_id AND outcome = 'complete'),
    'pending_follow_ups', (SELECT count(*) FROM public.customer_service_follow_ups WHERE agent_user_id = p_agent_id AND status = 'pending'),
    'overdue_follow_ups', (SELECT count(*) FROM public.customer_service_follow_ups WHERE agent_user_id = p_agent_id AND status = 'pending' AND scheduled_at < now()),
    'open_escalations', (SELECT count(*) FROM public.customer_service_escalations WHERE agent_user_id = p_agent_id AND status IN ('open','under_review','assigned','awaiting_info'))
  ) INTO v_metrics;

  SELECT coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_inspections
  FROM (
    SELECT i.id, i.business_owner_id, p.display_name AS business_name, i.directory,
           i.published_products_count, i.has_three_products, i.completion_percentage,
           i.outcome, i.notes, i.created_at
      FROM public.customer_service_inspections i
      LEFT JOIN public.profiles p ON p.id = i.business_owner_id
     WHERE i.agent_user_id = p_agent_id
     ORDER BY i.created_at DESC LIMIT 10
  ) t;

  SELECT coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_contacts
  FROM (
    SELECT c.id, c.target_user_id, p.display_name AS target_name, c.channel, c.outcome,
           c.template_key, c.note, c.created_at
      FROM public.customer_service_contact_logs c
      LEFT JOIN public.profiles p ON p.id = c.target_user_id
     WHERE c.agent_user_id = p_agent_id
     ORDER BY c.created_at DESC LIMIT 10
  ) t;

  SELECT coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_follow_ups
  FROM (
    SELECT f.id, f.target_user_id, p.display_name AS target_name, f.scheduled_at,
           f.preferred_time, f.reason, f.stage, f.status, f.created_at
      FROM public.customer_service_follow_ups f
      LEFT JOIN public.profiles p ON p.id = f.target_user_id
     WHERE f.agent_user_id = p_agent_id AND f.status = 'pending'
     ORDER BY f.scheduled_at ASC LIMIT 10
  ) t;

  SELECT coalesce(jsonb_agg(to_jsonb(t)), '[]'::jsonb) INTO v_escalations
  FROM (
    SELECT e.id, e.case_number, e.target_user_id, p.display_name AS target_name,
           e.category, e.priority, e.status, e.title, e.created_at
      FROM public.customer_service_escalations e
      LEFT JOIN public.profiles p ON p.id = e.target_user_id
     WHERE e.agent_user_id = p_agent_id
     ORDER BY e.created_at DESC LIMIT 10
  ) t;

  RETURN jsonb_build_object(
    'agent_user_id', v_agent.agent_user_id,
    'display_name', v_agent.display_name,
    'email', v_agent.email,
    'is_enabled', v_agent.is_enabled,
    'country_codes', v_agent.country_codes,
    'region_names', ARRAY(SELECT g.name FROM public.regions g WHERE g.id = ANY (v_agent.region_ids)),
    'city_names', ARRAY(SELECT c.name FROM public.cities c WHERE c.id = ANY (v_agent.city_ids)),
    'note', v_agent.note,
    'created_at', v_agent.created_at,
    'updated_at', v_agent.updated_at,
    'metrics', v_metrics,
    'recent_inspections', v_inspections,
    'recent_contacts', v_contacts,
    'pending_follow_ups', v_follow_ups,
    'escalations', v_escalations
  );
END $$;

-- 4. Founder Department-Wide Business Oversight Directory
CREATE OR REPLACE FUNCTION public.admin_customer_service_directory(
  p_agent_id uuid DEFAULT NULL,
  p_directory text DEFAULT NULL,
  p_status text DEFAULT NULL,
  p_country text DEFAULT NULL,
  p_q text DEFAULT NULL,
  p_limit integer DEFAULT 30,
  p_offset integer DEFAULT 0
)
RETURNS TABLE (
  user_id uuid,
  directory text,
  display_name text,
  email text,
  phone text,
  store_name text,
  store_slug text,
  country_code text,
  region_name text,
  city_name text,
  published_count bigint,
  qualifying_count bigint,
  has_three_products boolean,
  joined_at timestamptz,
  last_contact_at timestamptz,
  last_outcome text,
  cs_status text,
  assigned_agent_id uuid,
  assigned_agent_name text,
  marketer_id uuid,
  marketer_name text,
  active_plan_name text,
  is_paid_active boolean,
  last_inspection_outcome text,
  total_count bigint
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, auth, pg_temp
AS $$
DECLARE v_q text := nullif(btrim(coalesce(p_q, '')), '');
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  p_limit := least(greatest(coalesce(p_limit, 30), 1), 100);
  p_offset := greatest(coalesce(p_offset, 0), 0);

  RETURN QUERY
  WITH base AS (
    SELECT s.owner_id AS uid, s.id AS sid, s.mode::text AS dir, s.whatsapp_e164 AS phone, s.created_at AS joined,
           st.display_name AS store, st.slug, st.country_code AS cc, c.name AS cname, g.name AS rname
      FROM public.sellers s
      JOIN public.storefronts st ON st.seller_id = s.id
      LEFT JOIN public.cities c ON c.id = st.city_id
      LEFT JOIN public.regions g ON g.id = c.region_id
    UNION ALL
    SELECT p.id, NULL::uuid, 'customer', p.phone, p.created_at, NULL, NULL, loc.country_code, ci.name, rg.name
      FROM public.profiles p
      CROSS JOIN LATERAL public._cs_account_location(p.id) loc
      LEFT JOIN public.cities ci ON ci.id = loc.city_id
      LEFT JOIN public.regions rg ON rg.id = loc.region_id
     WHERE NOT EXISTS (SELECT 1 FROM public.sellers s WHERE s.owner_id = p.id)
       AND NOT EXISTS (SELECT 1 FROM public.user_roles r WHERE r.user_id = p.id)
  ), filtered AS (
    SELECT b.*, p.display_name AS pname, u.email::text AS uemail
      FROM base b
      JOIN public.profiles p ON p.id = b.uid
      LEFT JOIN auth.users u ON u.id = b.uid
     WHERE (p_directory IS NULL OR b.dir = p_directory OR (p_directory = 'product_merchant' AND b.dir = 'product') OR (p_directory = 'service_provider' AND b.dir = 'service'))
       AND (p_country IS NULL OR b.cc = p_country)
       AND (v_q IS NULL OR b.store ILIKE '%'||v_q||'%' OR p.display_name ILIKE '%'||v_q||'%' OR u.email ILIKE '%'||v_q||'%' OR b.cname ILIKE '%'||v_q||'%')
  ), aggregated AS (
    SELECT f.*,
      CASE WHEN f.dir = 'service' THEN (SELECT count(*) FROM public.services v WHERE v.seller_id = f.sid AND v.status = 'published')
           WHEN f.dir = 'product' THEN (SELECT count(*) FROM public.listings l WHERE l.seller_id = f.sid AND l.status = 'published')
           ELSE 0 END AS pub_cnt,
      CASE WHEN f.dir = 'service' THEN (SELECT count(*) FROM public.services v WHERE v.seller_id = f.sid AND v.status = 'published' AND v.title IS NOT NULL AND length(v.title) >= 3)
           WHEN f.dir = 'product' THEN (SELECT count(*) FROM public.listings l WHERE l.seller_id = f.sid AND l.status = 'published' AND l.title IS NOT NULL AND length(l.title) >= 3 AND EXISTS (SELECT 1 FROM public.listing_media lm WHERE lm.listing_id = l.id))
           ELSE 0 END AS qual_cnt,
      wf.cs_status AS cur_cs_status,
      wf.assigned_agent_id AS a_agent_id,
      ag_prof.display_name AS a_agent_name,
      mba.marketer_id AS m_id,
      m_prof.display_name AS m_name,
      pln.name AS sub_plan_name,
      (sub.status = 'active' AND (sub.expires_at IS NULL OR sub.expires_at > now()) AND coalesce(pln.amount_monthly, 0) > 0) AS sub_paid_active,
      insp.outcome AS last_insp_outcome
    FROM filtered f
    LEFT JOIN public.customer_service_workflow_states wf ON wf.business_owner_id = f.uid
    LEFT JOIN public.profiles ag_prof ON ag_prof.id = wf.assigned_agent_id
    LEFT JOIN public.marketer_business_attributions mba ON mba.owner_user_id = f.uid
    LEFT JOIN public.marketer_profiles mp ON mp.id = mba.marketer_id
    LEFT JOIN public.profiles m_prof ON m_prof.id = mp.user_id
    LEFT JOIN LATERAL (
      SELECT ss.plan_id, ss.status, ss.expires_at FROM public.seller_subscriptions ss
       WHERE ss.seller_id = f.sid AND ss.status = 'active' AND (ss.expires_at IS NULL OR ss.expires_at > now())
       ORDER BY ss.created_at DESC LIMIT 1
    ) sub ON true
    LEFT JOIN public.plans pln ON pln.id = sub.plan_id
    LEFT JOIN LATERAL (
      SELECT i.outcome FROM public.customer_service_inspections i
       WHERE i.business_owner_id = f.uid ORDER BY i.created_at DESC LIMIT 1
    ) insp ON true
    WHERE (p_agent_id IS NULL OR wf.assigned_agent_id = p_agent_id)
      AND (p_status IS NULL OR p_status = '' OR coalesce(wf.cs_status, 'new_registration') = p_status)
  )
  SELECT
    a.uid,
    a.dir,
    coalesce(nullif(a.pname, ''), a.store),
    a.uemail,
    a.phone,
    a.store,
    a.slug,
    a.cc,
    a.rname,
    a.cname,
    a.pub_cnt,
    a.qual_cnt,
    (a.qual_cnt >= CASE WHEN a.dir = 'service' THEN 1 ELSE 3 END),
    a.joined,
    lc.created_at,
    lc.outcome,
    coalesce(a.cur_cs_status, 'new_registration'),
    a.a_agent_id,
    a.a_agent_name,
    a.m_id,
    a.m_name,
    a.sub_plan_name,
    coalesce(a.sub_paid_active, false),
    a.last_insp_outcome,
    count(*) OVER ()
  FROM aggregated a
  LEFT JOIN LATERAL (
    SELECT l.created_at, l.outcome FROM public.customer_service_contact_logs l
     WHERE l.target_user_id = a.uid ORDER BY l.created_at DESC LIMIT 1
  ) lc ON true
  ORDER BY a.joined DESC
  LIMIT p_limit OFFSET p_offset;
END $$;

-- 5. Founder Escalation Management
CREATE OR REPLACE FUNCTION public.admin_customer_service_escalations(
  p_status text DEFAULT NULL,
  p_category text DEFAULT NULL,
  p_priority text DEFAULT NULL
)
RETURNS TABLE (
  id uuid,
  case_number text,
  agent_user_id uuid,
  agent_name text,
  target_user_id uuid,
  target_name text,
  target_email text,
  category text,
  priority text,
  status text,
  title text,
  description text,
  evidence_urls text[],
  transaction_reference text,
  assigned_to uuid,
  assigned_name text,
  resolution_notes text,
  resolved_at timestamptz,
  created_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, auth, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  RETURN QUERY
  SELECT
    e.id, e.case_number, e.agent_user_id, ag.display_name,
    e.target_user_id, tg.display_name, u.email::text,
    e.category, e.priority, e.status, e.title, e.description,
    e.evidence_urls, e.transaction_reference,
    e.assigned_to, asg.display_name,
    e.resolution_notes, e.resolved_at, e.created_at
  FROM public.customer_service_escalations e
  LEFT JOIN public.profiles ag ON ag.id = e.agent_user_id
  LEFT JOIN public.profiles tg ON tg.id = e.target_user_id
  LEFT JOIN auth.users u ON u.id = e.target_user_id
  LEFT JOIN public.profiles asg ON asg.id = e.assigned_to
  WHERE (p_status IS NULL OR e.status = p_status)
    AND (p_category IS NULL OR e.category = p_category)
    AND (p_priority IS NULL OR e.priority = p_priority)
  ORDER BY e.created_at DESC;
END $$;

-- 6. Founder Resolve or Assign Escalation
CREATE OR REPLACE FUNCTION public.admin_customer_service_resolve_escalation(
  p_escalation_id uuid,
  p_status text,
  p_assigned_to uuid DEFAULT NULL,
  p_resolution_notes text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  UPDATE public.customer_service_escalations
     SET status = p_status,
         assigned_to = coalesce(p_assigned_to, assigned_to),
         resolution_notes = nullif(btrim(p_resolution_notes), ''),
         resolved_at = CASE WHEN p_status IN ('resolved', 'closed') THEN now() ELSE resolved_at END,
         resolved_by = CASE WHEN p_status IN ('resolved', 'closed') THEN auth.uid() ELSE resolved_by END,
         updated_at = now()
   WHERE id = p_escalation_id;
END $$;

-- 7. Founder Log Quality Control Review
CREATE OR REPLACE FUNCTION public.admin_customer_service_log_qc_review(
  p_target uuid,
  p_agent uuid,
  p_inspection_id uuid DEFAULT NULL,
  p_rating int DEFAULT 5,
  p_is_genuine boolean DEFAULT true,
  p_is_contact_correct boolean DEFAULT true,
  p_is_showroom_inspected boolean DEFAULT true,
  p_is_three_product boolean DEFAULT true,
  p_is_plan_accurate boolean DEFAULT true,
  p_is_sub_status_correct boolean DEFAULT true,
  p_notes text DEFAULT '',
  p_corrective_action text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp
AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  INSERT INTO public.customer_service_qc_reviews (
    reviewed_by, target_user_id, agent_user_id, inspection_id, rating,
    is_genuine_business, is_correct_contact, is_showroom_inspected,
    is_three_product_rule_met, is_accurate_plan_info, is_subscription_status_correct,
    review_notes, corrective_action_required
  ) VALUES (
    auth.uid(), p_target, p_agent, p_inspection_id, p_rating,
    p_is_genuine, p_is_contact_correct, p_is_showroom_inspected,
    p_is_three_product, p_is_plan_accurate, p_is_sub_status_correct,
    p_notes, nullif(btrim(p_corrective_action), '')
  ) RETURNING id INTO v_id;

  RETURN v_id;
END $$;

-- 8. Founder Customer Intelligence Feedback List
CREATE OR REPLACE FUNCTION public.admin_customer_service_feedback_list(
  p_category text DEFAULT NULL,
  p_agent_id uuid DEFAULT NULL
)
RETURNS TABLE (
  id uuid,
  agent_user_id uuid,
  agent_name text,
  target_user_id uuid,
  target_name text,
  category text,
  feedback_text text,
  plan_objection_details text,
  created_at timestamptz
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  RETURN QUERY
  SELECT
    fb.id, fb.agent_user_id, ag.display_name,
    fb.target_user_id, tg.display_name,
    fb.category, fb.feedback_text, fb.plan_objection_details, fb.created_at
  FROM public.customer_service_feedback fb
  LEFT JOIN public.profiles ag ON ag.id = fb.agent_user_id
  LEFT JOIN public.profiles tg ON tg.id = fb.target_user_id
  WHERE (p_category IS NULL OR fb.category = p_category)
    AND (p_agent_id IS NULL OR fb.agent_user_id = p_agent_id)
  ORDER BY fb.created_at DESC;
END $$;

-- ========================================================================
-- GRANTS & REVOKES
-- ========================================================================

REVOKE ALL ON FUNCTION public.customer_service_directory(text, text, text, integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_record_inspection(uuid, jsonb, text[], text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_inspection_history(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_log_contact(uuid, text, text, text, text, text, text, text, timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_contact_history(uuid, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_schedule_follow_up(uuid, timestamptz, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_complete_follow_up(uuid, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_my_follow_ups(text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_raise_escalation(uuid, text, text, text, text, text, text[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_my_escalations() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_record_feedback(uuid, text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_overview_metrics() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_service_update_status(uuid, text, text, text, text, boolean) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.customer_service_directory(text, text, text, integer, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_record_inspection(uuid, jsonb, text[], text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_inspection_history(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_log_contact(uuid, text, text, text, text, text, text, text, timestamptz) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_contact_history(uuid, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_schedule_follow_up(uuid, timestamptz, text, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_complete_follow_up(uuid, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_my_follow_ups(text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_raise_escalation(uuid, text, text, text, text, text, text[]) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_my_escalations() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_record_feedback(uuid, text, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_overview_metrics() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.customer_service_update_status(uuid, text, text, text, text, boolean) TO authenticated, service_role;

REVOKE ALL ON FUNCTION public.admin_customer_service_overview(timestamptz) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_rep_dossier(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_directory(uuid, text, text, text, text, integer, integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_escalations(text, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_resolve_escalation(uuid, text, uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_log_qc_review(uuid, uuid, uuid, int, boolean, boolean, boolean, boolean, boolean, boolean, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_customer_service_feedback_list(text, uuid) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.admin_customer_service_overview(timestamptz) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_rep_dossier(uuid) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_directory(uuid, text, text, text, text, integer, integer) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_escalations(text, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_resolve_escalation(uuid, text, uuid, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_log_qc_review(uuid, uuid, uuid, int, boolean, boolean, boolean, boolean, boolean, boolean, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_customer_service_feedback_list(text, uuid) TO authenticated, service_role;
