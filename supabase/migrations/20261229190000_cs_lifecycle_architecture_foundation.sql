-- Zitro Market: Customer Lifecycle, Development, Support & Retention System
-- Replaces the flat 17-status CS operating model with an automated 6-stage lifecycle,
-- territory exclusivity + national oversight, immutable chronological timeline,
-- 7-day attention deadline clock, and founder-configurable Command Center rules.

BEGIN;

-- ============================================================================
-- 1. REPRESENTATIVE ASSIGNMENT GEOGRAPHY & ROLE EXTENSIONS
-- ============================================================================
ALTER TABLE public.customer_service_assignments
  ADD COLUMN IF NOT EXISTS assignment_role text NOT NULL DEFAULT 'operational',
  ADD COLUMN IF NOT EXISTS locality_ids uuid[] NOT NULL DEFAULT '{}'::uuid[];

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'customer_service_assignments_role_check'
      AND conrelid = 'public.customer_service_assignments'::regclass
  ) THEN
    ALTER TABLE public.customer_service_assignments
      ADD CONSTRAINT customer_service_assignments_role_check
      CHECK (assignment_role IN ('operational', 'national_oversight'));
  END IF;
END $$;

-- Normalize known existing active assignments cleanly before enforcing exclusivity:
-- Founder/owner account becomes National Oversight (NG); operational rep retains Enugu & FCT.
UPDATE public.customer_service_assignments
   SET assignment_role = 'national_oversight',
       country_codes = ARRAY['NG'],
       region_ids = '{}'::uuid[],
       city_ids = '{}'::uuid[],
       locality_ids = '{}'::uuid[],
       note = coalesce(nullif(note, ''), 'Founder / National Oversight'),
       updated_at = now()
 WHERE agent_user_id = '5d4444d2-14ab-4cb3-84ff-fdcdc2b479a7'::uuid;

UPDATE public.customer_service_assignments
   SET assignment_role = 'operational',
       updated_at = now()
 WHERE agent_user_id = 'eca957e9-d686-450a-90a1-f262ec8775bc'::uuid;

-- ============================================================================
-- 2. CONFIGURABLE STAGES, DYNAMIC GROUPS, VERSIONED SETTINGS & AUDIT LOG
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.cs_lifecycle_stages (
  key text PRIMARY KEY CHECK (key IN (
    'business_setup',
    'product_activation',
    'catalogue_growth',
    'wallet_promo',
    'visibility_promo',
    'growth_retention'
  )),
  display_label text NOT NULL,
  description text NOT NULL DEFAULT '',
  sort_order integer NOT NULL,
  is_visible boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS public.cs_lifecycle_groups (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stage_key text NOT NULL CHECK (stage_key IN (
    'business_setup',
    'product_activation',
    'catalogue_growth',
    'wallet_promo',
    'visibility_promo',
    'growth_retention',
    'customer_support'
  )),
  group_key text NOT NULL,
  display_label text NOT NULL,
  description text NOT NULL DEFAULT '',
  sort_order integer NOT NULL DEFAULT 10,
  is_active boolean NOT NULL DEFAULT true,
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  UNIQUE (stage_key, group_key)
);

CREATE TABLE IF NOT EXISTS public.cs_lifecycle_settings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version integer NOT NULL UNIQUE,
  is_active boolean NOT NULL DEFAULT false,
  config jsonb NOT NULL,
  updated_reason text NOT NULL DEFAULT 'Initial seed',
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_cs_lifecycle_settings_active
  ON public.cs_lifecycle_settings (is_active)
  WHERE is_active = true;

CREATE TABLE IF NOT EXISTS public.cs_config_audit_logs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  settings_version integer NOT NULL,
  change_type text NOT NULL CHECK (change_type IN (
    'seed',
    'settings_update',
    'stage_update',
    'group_update',
    'rollback'
  )),
  actor_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  reason text NOT NULL,
  previous_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  new_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.cs_internal_guides (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  slug text NOT NULL UNIQUE,
  category text NOT NULL CHECK (category IN (
    'lifecycle',
    'statuses',
    'workflow',
    'coin_economy',
    'territory',
    'communication',
    'escalation'
  )),
  title text NOT NULL,
  summary text NOT NULL DEFAULT '',
  content_md text NOT NULL,
  sort_order integer NOT NULL DEFAULT 10,
  is_published boolean NOT NULL DEFAULT true,
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- ============================================================================
-- 3. LIFECYCLE WORKFLOW STATE EXTENSIONS + IMMUTABLE HISTORY & TIMELINE
-- ============================================================================
ALTER TABLE public.customer_service_workflow_states
  ADD COLUMN IF NOT EXISTS subject_kind text NOT NULL DEFAULT 'product_merchant',
  ADD COLUMN IF NOT EXISTS lifecycle_stage text NOT NULL DEFAULT 'business_setup',
  ADD COLUMN IF NOT EXISTS stage_group text NOT NULL DEFAULT 'incomplete_profile',
  ADD COLUMN IF NOT EXISTS stage_reason text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS completed_requirements jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS outstanding_requirements jsonb NOT NULL DEFAULT '[]'::jsonb,
  ADD COLUMN IF NOT EXISTS customer_blocker text,
  ADD COLUMN IF NOT EXISTS zitro_blocker text,
  ADD COLUMN IF NOT EXISTS next_recommended_action text NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS metrics_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  ADD COLUMN IF NOT EXISTS stage_entered_at timestamptz NOT NULL DEFAULT now(),
  ADD COLUMN IF NOT EXISTS attention_state text NOT NULL DEFAULT 'on_track',
  ADD COLUMN IF NOT EXISTS attention_is_unread boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS attention_opened_at timestamptz,
  ADD COLUMN IF NOT EXISTS attention_last_action_at timestamptz,
  ADD COLUMN IF NOT EXISTS attention_warning_at timestamptz,
  ADD COLUMN IF NOT EXISTS attention_due_at timestamptz,
  ADD COLUMN IF NOT EXISTS customer_opted_out boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS is_protected boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS protected_reason text,
  ADD COLUMN IF NOT EXISTS last_contact_at timestamptz,
  ADD COLUMN IF NOT EXISTS last_contact_outcome text,
  ADD COLUMN IF NOT EXISTS last_contact_channel text,
  ADD COLUMN IF NOT EXISTS last_contact_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS last_feedback_at timestamptz,
  ADD COLUMN IF NOT EXISTS last_feedback_category text,
  ADD COLUMN IF NOT EXISTS last_feedback_summary text,
  ADD COLUMN IF NOT EXISTS resolved_country_code text,
  ADD COLUMN IF NOT EXISTS resolved_region_id uuid REFERENCES public.regions(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS resolved_city_id uuid REFERENCES public.cities(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS resolved_locality_id uuid REFERENCES public.geo_localities(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS location_source text,
  ADD COLUMN IF NOT EXISTS has_open_escalation boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS has_open_support_case boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS last_evaluated_at timestamptz;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'cs_wf_subject_kind_chk'
      AND conrelid = 'public.customer_service_workflow_states'::regclass
  ) THEN
    ALTER TABLE public.customer_service_workflow_states
      ADD CONSTRAINT cs_wf_subject_kind_chk
      CHECK (subject_kind IN ('product_merchant', 'service_provider', 'customer'));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'cs_wf_lifecycle_stage_chk'
      AND conrelid = 'public.customer_service_workflow_states'::regclass
  ) THEN
    ALTER TABLE public.customer_service_workflow_states
      ADD CONSTRAINT cs_wf_lifecycle_stage_chk
      CHECK (lifecycle_stage IN (
        'business_setup',
        'product_activation',
        'catalogue_growth',
        'wallet_promo',
        'visibility_promo',
        'growth_retention'
      ));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'cs_wf_attention_state_chk'
      AND conrelid = 'public.customer_service_workflow_states'::regclass
  ) THEN
    ALTER TABLE public.customer_service_workflow_states
      ADD CONSTRAINT cs_wf_attention_state_chk
      CHECK (attention_state IN (
        'on_track',
        'due_soon',
        'overdue',
        'escalated',
        'opted_out',
        'completed'
      ));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_cs_wf_stage_attention
  ON public.customer_service_workflow_states (lifecycle_stage, attention_state, attention_due_at)
  WHERE subject_kind <> 'customer';

CREATE INDEX IF NOT EXISTS idx_cs_wf_subject_kind
  ON public.customer_service_workflow_states (subject_kind, lifecycle_stage);

CREATE INDEX IF NOT EXISTS idx_cs_wf_geo
  ON public.customer_service_workflow_states (resolved_country_code, resolved_region_id, resolved_city_id, resolved_locality_id);

CREATE INDEX IF NOT EXISTS idx_cs_wf_unread
  ON public.customer_service_workflow_states (assigned_agent_id, attention_is_unread)
  WHERE attention_is_unread = true;

CREATE TABLE IF NOT EXISTS public.cs_stage_history (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  business_owner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  from_stage text,
  to_stage text NOT NULL,
  from_group text,
  to_group text NOT NULL,
  reason text NOT NULL,
  trigger_source text NOT NULL DEFAULT 'system',
  metrics_snapshot jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_stage_history_owner
  ON public.cs_stage_history (business_owner_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.cs_interaction_entries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  target_user_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  actor_user_id uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  actor_display_name text NOT NULL DEFAULT 'System',
  entry_type text NOT NULL CHECK (entry_type IN (
    'customer_interaction',
    'customer_feedback',
    'internal_observation',
    'system_activity',
    'admin_action'
  )),
  channel text CHECK (channel IS NULL OR channel IN (
    'whatsapp_chat',
    'whatsapp_call',
    'phone_call',
    'in_app',
    'email',
    'internal',
    'system'
  )),
  outcome text CHECK (outcome IS NULL OR outcome IN (
    'attempted',
    'reached',
    'no_answer',
    'callback_scheduled',
    'resolved',
    'declined',
    'wrong_number',
    'logged'
  )),
  feedback_category text,
  lifecycle_stage text,
  stage_group text,
  summary text NOT NULL CHECK (char_length(btrim(summary)) >= 1 AND char_length(summary) <= 2000),
  details jsonb NOT NULL DEFAULT '{}'::jsonb,
  follow_up_id uuid REFERENCES public.customer_service_follow_ups(id) ON DELETE SET NULL,
  escalation_id uuid REFERENCES public.customer_service_escalations(id) ON DELETE SET NULL,
  corrects_entry_id uuid REFERENCES public.cs_interaction_entries(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_cs_interaction_entries_target_created
  ON public.cs_interaction_entries (target_user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_cs_interaction_entries_actor_created
  ON public.cs_interaction_entries (actor_user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_cs_interaction_entries_type_created
  ON public.cs_interaction_entries (entry_type, created_at DESC);

-- Immutability guard: history, audit logs, and interaction entries are append-only.
CREATE OR REPLACE FUNCTION public.cs_immutable_append_only_guard()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    RAISE EXCEPTION 'IMMUTABLE_CS_RECORD: Append a correction addendum instead of editing history.';
  ELSIF TG_OP = 'DELETE' THEN
    -- Allow FK cascade only when parent profile itself is physically removed
    IF pg_trigger_depth() = 0 THEN
      RAISE EXCEPTION 'IMMUTABLE_CS_RECORD: Historical entries cannot be deleted.';
    END IF;
  END IF;
  RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_cs_config_audit_immutable ON public.cs_config_audit_logs;
CREATE TRIGGER trg_cs_config_audit_immutable
  BEFORE UPDATE OR DELETE ON public.cs_config_audit_logs
  FOR EACH ROW EXECUTE FUNCTION public.cs_immutable_append_only_guard();

DROP TRIGGER IF EXISTS trg_cs_stage_history_immutable ON public.cs_stage_history;
CREATE TRIGGER trg_cs_stage_history_immutable
  BEFORE UPDATE OR DELETE ON public.cs_stage_history
  FOR EACH ROW EXECUTE FUNCTION public.cs_immutable_append_only_guard();

DROP TRIGGER IF EXISTS trg_cs_interaction_entries_immutable ON public.cs_interaction_entries;
CREATE TRIGGER trg_cs_interaction_entries_immutable
  BEFORE UPDATE OR DELETE ON public.cs_interaction_entries
  FOR EACH ROW EXECUTE FUNCTION public.cs_immutable_append_only_guard();

-- RLS on new operational/config tables (access primarily via guarded RPCs + admin/CS read)
ALTER TABLE public.cs_lifecycle_stages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cs_lifecycle_groups ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cs_lifecycle_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cs_config_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cs_internal_guides ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cs_stage_history ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cs_interaction_entries ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS cs_stages_read ON public.cs_lifecycle_stages;
CREATE POLICY cs_stages_read ON public.cs_lifecycle_stages
  FOR SELECT TO authenticated USING (public.is_admin() OR public._cs_my_assignment() IS NOT NULL);

DROP POLICY IF EXISTS cs_groups_read ON public.cs_lifecycle_groups;
CREATE POLICY cs_groups_read ON public.cs_lifecycle_groups
  FOR SELECT TO authenticated USING (public.is_admin() OR public._cs_my_assignment() IS NOT NULL);

DROP POLICY IF EXISTS cs_settings_read ON public.cs_lifecycle_settings;
CREATE POLICY cs_settings_read ON public.cs_lifecycle_settings
  FOR SELECT TO authenticated USING (public.is_admin() OR public._cs_my_assignment() IS NOT NULL);

DROP POLICY IF EXISTS cs_config_audit_read ON public.cs_config_audit_logs;
CREATE POLICY cs_config_audit_read ON public.cs_config_audit_logs
  FOR SELECT TO authenticated USING (public.is_admin());

DROP POLICY IF EXISTS cs_guides_read ON public.cs_internal_guides;
CREATE POLICY cs_guides_read ON public.cs_internal_guides
  FOR SELECT TO authenticated USING (public.is_admin() OR (is_published AND public._cs_my_assignment() IS NOT NULL));

DROP POLICY IF EXISTS cs_stage_history_read ON public.cs_stage_history;
CREATE POLICY cs_stage_history_read ON public.cs_stage_history
  FOR SELECT TO authenticated USING (public.is_admin() OR business_owner_id = auth.uid());

DROP POLICY IF EXISTS cs_interaction_entries_read ON public.cs_interaction_entries;
CREATE POLICY cs_interaction_entries_read ON public.cs_interaction_entries
  FOR SELECT TO authenticated USING (public.is_admin() OR actor_user_id = auth.uid());

-- ============================================================================
-- 4. INITIAL CONFIG & GUIDE SEEDS (IDEMPOTENT)
-- ============================================================================
INSERT INTO public.cs_lifecycle_stages (key, display_label, description, sort_order, is_visible)
VALUES
  ('business_setup',     'Business Setup',     'Showroom profile, media, verified location and contact readiness.', 1, true),
  ('product_activation', 'Product Activation', 'Uploading initial qualifying listings or services to activate the storefront.', 2, true),
  ('catalogue_growth',   'Catalogue Growth',   'Expanding inventory depth toward full showroom readiness (including sleeping stock).', 3, true),
  ('wallet_promo',       'Wallet & Promo',     'Zitro Coin funding, purchase verification and promotion setup.', 4, true),
  ('visibility_promo',   'Visibility & Promo', 'Active PPC promotion, click traction, refresh cadence and showroom responsiveness.', 5, true),
  ('growth_retention',   'Growth & Retention', 'Established merchants scaling catalogues, repeat coin top-ups and long-term retention.', 6, true)
ON CONFLICT (key) DO NOTHING;

INSERT INTO public.cs_lifecycle_groups (stage_key, group_key, display_label, description, sort_order, is_active)
VALUES
  ('business_setup',     'incomplete_profile',       'Incomplete Profile & Media',    'Missing logo, cover banner, bio or phone contact.', 1, true),
  ('business_setup',     'missing_location',         'Missing Verified Location',     'No city or marketplace locality resolved yet.', 2, true),
  ('business_setup',     'pending_review',           'Account Needs Review',          'Seller account status paused or needs admin review.', 3, true),
  ('product_activation', 'zero_products',            'Zero Listings Uploaded',        'Showroom setup is complete with 0 published or draft items.', 1, true),
  ('product_activation', 'draft_only',               'Drafts Only (Not Published)',   'Seller saved drafts that have not been published.', 2, true),
  ('product_activation', 'below_minimum',            'Below Activation Minimum',      'Published below configured minimum qualifying items.', 3, true),
  ('catalogue_growth',   'growing_catalogue',        'Building Catalogue',            'Met minimum activation; expanding toward catalogue target.', 1, true),
  ('catalogue_growth',   'near_target',              'Near Catalogue Target',         'More than halfway toward the target product count.', 2, true),
  ('catalogue_growth',   'free_plan_sleeping',       'Extra Stock Sleeping (Free)',   'Extra uploaded items are stored safely in sleeping state pending Coins/Promo.', 3, true),
  ('wallet_promo',       'zero_balance',             'Wallet Empty — Needs Coins',    'Catalogue ready; wallet balance is below recommended Promo level.', 1, true),
  ('wallet_promo',       'payment_pending',          'Coin Purchase Under Review',    'Pending coin transfer or verification awaiting completion.', 2, true),
  ('wallet_promo',       'funded_not_promoted',      'Coins Funded — Promo Off',      'Wallet holds spendable Coins with no active promotion yet.', 3, true),
  ('wallet_promo',       'promo_paused',             'Promo Paused / Budget Used',    'Promotion was saved or paused and needs reactivation or top-up.', 4, true),
  ('visibility_promo',   'low_clicks',               'Active Promo — Low Clicks',     'Promotion active with low recent qualified click traction.', 1, true),
  ('visibility_promo',   'inactive_seller',          'No Recent Store Updates',       'Storefront has not updated items or checked in recently.', 2, true),
  ('visibility_promo',   'legacy_protected',         'Protected / Active Plan',       'Showroom retains legacy protection or active subscription.', 3, true),
  ('visibility_promo',   'promo_healthy',            'Healthy Visibility & Clicks',   'Running active PPC promotion with steady click performance.', 4, true),
  ('growth_retention',   'scaling_inventory',        'Expanding Inventory & Promo',   'Strong catalogue depth with active promotion and healthy clicks.', 1, true),
  ('growth_retention',   'top_performer',            'Consistent Active Merchant',    'Well-maintained showroom with steady traction and responsiveness.', 2, true),
  ('growth_retention',   'dormancy_risk',            'Growth Check-In Needed',        'High-value account overdue for retention check-in or refresh.', 3, true),
  ('customer_support',   'open_support_case',        'Open Support Ticket',           'Customer submitted a support request needing CS handling.', 1, true),
  ('customer_support',   'active_escalation',        'Open Escalation',               'Account currently has an open escalation ticket.', 2, true),
  ('customer_support',   'customer_account',         'Customer / Buyer Account',      'Registered non-seller shopper account in territory.', 3, true),
  ('customer_support',   'opted_out',                'Opted Out / Protected',         'Do Not Contact or protected VIP relationship.', 4, true)
ON CONFLICT (stage_key, group_key) DO NOTHING;

INSERT INTO public.cs_lifecycle_settings (version, is_active, config, updated_reason)
SELECT
  1,
  true,
  '{
    "setup": {
      "require_display_name": true,
      "require_avatar": true,
      "require_cover": true,
      "require_bio": true,
      "require_location": true,
      "require_phone": true
    },
    "product_activation": {
      "min_qualifying_products": 2,
      "min_qualifying_services": 1,
      "require_published": true,
      "count_sleeping_toward_readiness": true,
      "require_media": true
    },
    "catalogue_growth": {
      "default_product_target": 12,
      "default_service_target": 3,
      "niche_targets": {}
    },
    "wallet_promo": {
      "require_positive_wallet_or_active_promo": true,
      "min_recommended_wallet_coins": 50
    },
    "visibility_promo": {
      "low_clicks_threshold_30d": 3,
      "inactivity_days": 21
    },
    "growth_retention": {
      "min_active_days_for_retention": 14,
      "dormancy_check_in_days": 30
    },
    "attention": {
      "default_interval_days": 7,
      "due_soon_day": 5,
      "overdue_day": 7,
      "due_soon_hours": 48,
      "notification_cooldown_hours": 24,
      "use_stage_specific_intervals": false,
      "stage_intervals": {
        "business_setup": 7,
        "product_activation": 7,
        "catalogue_growth": 7,
        "wallet_promo": 7,
        "visibility_promo": 7,
        "growth_retention": 7
      },
      "include_non_sellers_in_stage_queues": false
    }
  }'::jsonb,
  'Initial Lifecycle Engine configuration'
WHERE NOT EXISTS (SELECT 1 FROM public.cs_lifecycle_settings WHERE version = 1);

INSERT INTO public.cs_config_audit_logs (settings_version, change_type, reason, previous_snapshot, new_snapshot)
SELECT
  1,
  'seed',
  'Initial Lifecycle Architecture v1 configuration',
  '{}'::jsonb,
  (SELECT config FROM public.cs_lifecycle_settings WHERE version = 1)
WHERE NOT EXISTS (SELECT 1 FROM public.cs_config_audit_logs);

INSERT INTO public.cs_internal_guides (slug, category, title, summary, content_md, sort_order)
VALUES
  (
    'six-stage-lifecycle-overview',
    'lifecycle',
    'How the 6-Stage Customer Lifecycle Works',
    'Understand why lifecycle stage progression is driven purely by real marketplace activity rather than manual status switches.',
    E'Zitro Market tracks every business owner automatically across six progressive stages:\n\n1. **Business Setup** — Showroom name, bio, profile photo, cover banner, verified city/locality, and WhatsApp/phone contact.\n2. **Product Activation** — Reaching the configured qualifying minimum (default: 2 products with photos or 1 published service).\n3. **Catalogue Growth** — Expanding inventory toward the catalogue target (default: 12 products / 3 services), counting extra items stored as sleeping stock.\n4. **Wallet & Promo** — Funding Zitro Coins into the wallet or completing a coin purchase review, then enabling promotion.\n5. **Visibility & Promo** — Monitoring active pay-per-click promotion performance, search clicks, and regular store freshness.\n6. **Growth & Retention** — Retaining established merchants with deep catalogues, healthy click flow, and repeat expansion.\n\n**Key Rule:** Representatives never drag or manually force a business between stages. When a seller completes an action (uploads photos, buys coins, enables promo) — or when you help them complete it — the backend automatically evaluates and advances their stage.',
    10
  ),
  (
    'attention-clock-and-statuses',
    'statuses',
    'Statuses, Unread Alerts & the 7-Day Attention Clock',
    'What On Track, Due Soon, Overdue, and Unread mean, and what actions actually reset the clock.',
    E'Every actionable account follows a configurable attention interval (default **7 days**):\n\n- **On Track (Days 0–4):** Recently contacted or progressed. No urgent action required.\n- **Due Soon (Day 5–6 / 48h remaining):** Approaching attention window. Schedule outreach before it becomes overdue.\n- **Overdue (Day 7+ or Missed Follow-up):** Past attention deadline or missed callback. Prioritize immediately.\n- **Escalated:** Has an active CS escalation or open customer support ticket.\n- **Opted Out / Protected:** Excluded from automated chase queues (respect Do Not Contact strictly).\n\n**Important Anti-Confusion Rules:**\n- **Opening a profile drawer** clears the Unread badge only — it does **NOT** reset the 7-day attention deadline.\n- **Clicking WhatsApp/Call** logs an automatic *Attempted* entry so nothing goes unrecorded, without resetting the countdown.\n- **Saving a real interaction or customer feedback** (Reached, Callback Scheduled, No Answer outcome logged, Feedback captured) resets the 7-day attention clock cleanly.',
    20
  ),
  (
    'free-plan-and-sleeping-stock',
    'coin_economy',
    'Free Seller Limit & Sleeping Stock Explained',
    'How to explain active vs sleeping inventory accurately when coaching sellers in Product Activation and Catalogue Growth.',
    E'On the free tier, Zitro Market allows **one publicly active listing** at a time while preserving every additional published product safely inside the seller''s account as **Sleeping Stock** (`quota_paused_at`).\n\n**What representatives must know:**\n- Sleeping items are **NOT deleted**. They still count toward Catalogue Growth effort inside the CS workspace (shown clearly alongside Active visible count).\n- Sellers should still upload their full catalogue (6+ products across their category/subcategories) because deeper inventory builds buyer trust and search coverage once promoted.\n- Activating Zitro Coin Promotion or eligible Showroom Protection brings sleeping stock live into public search and local SEO discovery.',
    30
  ),
  (
    'zitro-coin-wallet-and-ppc',
    'coin_economy',
    'Zitro Wallet, Coin Purchases & Pay-Per-Click Promotion',
    'Replace outdated subscription scripts with clear explanation of prepaid Zitro Coins and 20-step Promote Listing tuning.',
    E'Zitro Market runs on **Zitro Coin**, a closed-loop platform credit (1:1 coin accounting). Monthly subscription checkout is retired for new upgrades.\n\n**How to guide merchants in Wallet & Promo:**\n1. **Buy Coins:** Merchants pick coin packages or custom coin top-ups via bank transfer settlement and upload their receipt screenshot. Pending orders show as *Coin Purchase Under Review* in Stage 4.\n2. **Promote Listing Tuner:** Sellers choose their click price (Steps 1–20, from 1 Coin / click upward). Higher steps refresh listings more frequently and boost discovery ranking.\n3. **Pay Per Valid Click:** Coins are deducted only on qualifying buyer clicks — automatic scheduled refreshes cost zero Coins.',
    40
  ),
  (
    'interaction-timeline-and-corrections',
    'communication',
    'Logging Interactions, Observations & Corrections',
    'Keep a trustworthy permanent chronological record for every customer and manager.',
    E'Every Customer Profile contains one unified **Chronological Timeline**:\n\n- **Customer Interaction:** Calls, WhatsApp chats, in-app replies, and follow-up scheduling.\n- **Customer Feedback:** Structured hesitation reasons, pricing objections, category issues, or upload problems logged during the conversation.\n- **Internal Observation:** Private notes for CS teammates or leadership without resetting outreach clocks.\n- **System Activity & Admin Actions:** Automatic stage transitions, escalations, territory reassignments, and protection updates.\n\nTimeline entries are **permanent and append-only**. If you make a mistake in an entry, click **Add Correction** on that item to attach a clear correction addendum linked to the original record.',
    50
  ),
  (
    'territory-exclusivity-and-oversight',
    'territory',
    'Territory Ownership vs National Oversight',
    'How country, state/region, city, and Abuja/sub-city locality boundaries route customers cleanly.',
    E'Customer Service coverage supports two distinct assignment roles:\n\n- **Operational Territory Owner:** Assigned exclusively to one or more states/regions, cities, or neighbourhood localities (e.g., Enugu State, FCT Abuja, or Wuse/Dei-Dei locality). Operational territories never overlap across active representatives so two reps do not message the same merchant twice.\n- **National Oversight:** Leadership / Founder oversight role able to monitor country-wide queues across Nigeria without blocking operational reps from owning local territories.\n\nLocation resolution checks seller locations first (`seller_locations -> storefronts -> sellers`) and falls back to buyer preferences/addresses (`user_location_preferences -> addresses -> notification_preferences`) so customers are never orphaned.',
    60
  ),
  (
    'escalations-support-and-optout',
    'escalation',
    'Handling Support Cases, Escalations & Do-Not-Contact',
    'Proper SLA handling for technical issues, pending payments, and customer opt-outs.',
    E'1. **Customer Support Desk:** Check **More → Customer Support & Relationship** regularly for inbound `support_cases` and non-seller customer inquiries.\n2. **Escalations:** Raise an escalation only when admin engineering, payment verification, or moderation intervention is needed. Resolving an escalation in the Command Center automatically re-evaluates the customer back into their true lifecycle stage.\n3. **Do Not Contact & Protected Accounts:** If a customer asks not to be contacted, mark Opt-Out during interaction logging. Never call or message Do-Not-Contact or Protected VIP accounts; use WhatsApp/Call responsibly.',
    70
  )
ON CONFLICT (slug) DO NOTHING;

-- ============================================================================
-- 5. GEOGRAPHIC LOCATION RESOLUTION, SCOPE CHECKING & TERRITORY EXCLUSIVITY
-- ============================================================================
CREATE OR REPLACE FUNCTION public._cs_account_location_v2(p_user uuid)
RETURNS TABLE(
  country_code text,
  region_id uuid,
  city_id uuid,
  locality_id uuid,
  location_source text
)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT x.country_code, x.region_id, x.city_id, x.locality_id, x.location_source
  FROM (
    -- Seller: 1) Default / active seller_locations
    SELECT
      coalesce(sl.country_code, rg.country_code, 'NG') AS country_code,
      coalesce(sl.region_id, ci.region_id, gl_ci.region_id) AS region_id,
      coalesce(sl.city_id, gl.city_id) AS city_id,
      sl.locality_id AS locality_id,
      'seller_locations'::text AS location_source,
      CASE WHEN sl.is_default THEN 0 ELSE 1 END AS pri,
      sl.updated_at AS ts
    FROM public.sellers s
    JOIN public.seller_locations sl ON sl.seller_id = s.id AND sl.is_active = true
    LEFT JOIN public.geo_localities gl ON gl.id = sl.locality_id
    LEFT JOIN public.cities ci ON ci.id = coalesce(sl.city_id, gl.city_id)
    LEFT JOIN public.cities gl_ci ON gl_ci.id = gl.city_id
    LEFT JOIN public.regions rg ON rg.id = coalesce(sl.region_id, ci.region_id)
    WHERE s.owner_id = p_user

    UNION ALL

    -- Seller: 2) Storefronts
    SELECT
      coalesce(st.country_code, rg.country_code, 'NG'),
      coalesce(st.region_id, ci.region_id),
      st.city_id,
      NULL::uuid,
      'storefronts'::text,
      2 AS pri,
      st.updated_at AS ts
    FROM public.sellers s
    JOIN public.storefronts st ON st.seller_id = s.id
    LEFT JOIN public.cities ci ON ci.id = st.city_id
    LEFT JOIN public.regions rg ON rg.id = coalesce(st.region_id, ci.region_id)
    WHERE s.owner_id = p_user

    UNION ALL

    -- Seller: 3) Sellers row
    SELECT
      coalesce(s.country_code, rg.country_code, 'NG'),
      coalesce(s.region_id, ci.region_id),
      s.city_id,
      NULL::uuid,
      'sellers'::text,
      3 AS pri,
      s.updated_at AS ts
    FROM public.sellers s
    LEFT JOIN public.cities ci ON ci.id = s.city_id
    LEFT JOIN public.regions rg ON rg.id = coalesce(s.region_id, ci.region_id)
    WHERE s.owner_id = p_user

    UNION ALL

    -- Buyer / non-seller: 4) User location preferences
    SELECT
      coalesce(ulp.country_code, rg.country_code, 'NG'),
      coalesce(ulp.region_id, ci.region_id),
      coalesce(ulp.city_id, gl.city_id),
      ulp.locality_id,
      'user_location_preferences'::text,
      4 AS pri,
      ulp.updated_at AS ts
    FROM public.user_location_preferences ulp
    LEFT JOIN public.geo_localities gl ON gl.id = ulp.locality_id
    LEFT JOIN public.cities ci ON ci.id = coalesce(ulp.city_id, gl.city_id)
    LEFT JOIN public.regions rg ON rg.id = coalesce(ulp.region_id, ci.region_id)
    WHERE ulp.user_id = p_user

    UNION ALL

    -- Buyer / non-seller: 5) Saved addresses
    SELECT
      rg.country_code,
      ci.region_id,
      a.city_id,
      NULL::uuid,
      'addresses'::text,
      5 AS pri,
      a.created_at AS ts
    FROM public.addresses a
    JOIN public.cities ci ON ci.id = a.city_id
    JOIN public.regions rg ON rg.id = ci.region_id
    WHERE a.user_id = p_user

    UNION ALL

    -- Buyer / non-seller: 6) Notification preferences
    SELECT
      coalesce(nullif(upper(btrim(np.preferred_country)), ''), rg.country_code, 'NG'),
      coalesce(np.preferred_region_id, ci.region_id),
      coalesce(np.preferred_city_id, gl.city_id),
      np.preferred_locality_id,
      'notification_preferences'::text,
      6 AS pri,
      np.updated_at AS ts
    FROM public.notification_preferences np
    LEFT JOIN public.geo_localities gl ON gl.id = np.preferred_locality_id
    LEFT JOIN public.cities ci ON ci.id = coalesce(np.preferred_city_id, gl.city_id)
    LEFT JOIN public.regions rg ON rg.id = coalesce(np.preferred_region_id, ci.region_id)
    WHERE np.user_id = p_user
      AND (
        np.preferred_country IS NOT NULL
        OR np.preferred_region_id IS NOT NULL
        OR np.preferred_city_id IS NOT NULL
        OR np.preferred_locality_id IS NOT NULL
      )
  ) x
  ORDER BY x.pri ASC, x.ts DESC NULLS LAST
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public._cs_account_location(p_user uuid)
RETURNS TABLE(country_code text, region_id uuid, city_id uuid)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT l.country_code, l.region_id, l.city_id
  FROM public._cs_account_location_v2(p_user) l;
$$;

-- Scope check v2: supports whole-country oversight & mixed-granularity hierarchies
-- (a city narrows a region if children exist; a locality narrows a city if children exist).
CREATE OR REPLACE FUNCTION public._cs_in_scope_v2(
  a public.customer_service_assignments,
  p_country text,
  p_region uuid,
  p_city uuid,
  p_locality uuid DEFAULT NULL
)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = public, pg_temp
AS $$
  SELECT CASE
    WHEN a.id IS NULL OR NOT a.is_enabled OR a.revoked_at IS NOT NULL THEN false
    WHEN p_country IS NULL OR NOT (upper(p_country) = ANY (a.country_codes)) THEN false
    WHEN a.assignment_role = 'national_oversight'
         AND cardinality(a.region_ids) = 0
         AND cardinality(a.city_ids) = 0
         AND cardinality(a.locality_ids) = 0 THEN true
    WHEN cardinality(a.region_ids) = 0
         AND cardinality(a.city_ids) = 0
         AND cardinality(a.locality_ids) = 0 THEN true
    ELSE (
      -- Direct locality ownership
      (p_locality IS NOT NULL AND p_locality = ANY (a.locality_ids))
      OR
      -- City ownership (only if rep did not narrow that specific city to localities)
      (
        p_city IS NOT NULL
        AND p_city = ANY (a.city_ids)
        AND NOT EXISTS (
          SELECT 1 FROM public.geo_localities gl
          WHERE gl.id = ANY (a.locality_ids) AND gl.city_id = p_city
        )
      )
      OR
      -- Region ownership (only if rep did not narrow that region to cities or localities)
      (
        p_region IS NOT NULL
        AND p_region = ANY (a.region_ids)
        AND NOT EXISTS (
          SELECT 1 FROM public.cities c2
          WHERE c2.id = ANY (a.city_ids) AND c2.region_id = p_region
        )
        AND NOT EXISTS (
          SELECT 1 FROM public.geo_localities gl2
          JOIN public.cities c3 ON c3.id = gl2.city_id
          WHERE gl2.id = ANY (a.locality_ids) AND c3.region_id = p_region
        )
      )
    )
  END;
$$;

CREATE OR REPLACE FUNCTION public._cs_in_scope(
  a public.customer_service_assignments,
  p_country text,
  p_region uuid,
  p_city uuid
)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = public, pg_temp
AS $$
  SELECT public._cs_in_scope_v2(a, p_country, p_region, p_city, NULL);
$$;

CREATE OR REPLACE FUNCTION public._cs_target_directory(
  a public.customer_service_assignments,
  p_target uuid
)
RETURNS text
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_mode public.seller_mode;
  v_cc text;
  v_rid uuid;
  v_cid uuid;
  v_lid uuid;
BEGIN
  IF p_target IS NULL OR a.id IS NULL OR p_target = a.agent_user_id THEN
    RETURN NULL;
  END IF;

  SELECT s.mode INTO v_mode FROM public.sellers s WHERE s.owner_id = p_target LIMIT 1;

  IF v_mode IS NULL AND (
    EXISTS (SELECT 1 FROM public.user_roles r WHERE r.user_id = p_target)
    OR EXISTS (SELECT 1 FROM public.staff_role_grants g WHERE g.user_id = p_target AND g.is_active = true)
    OR EXISTS (SELECT 1 FROM public.customer_service_assignments csa WHERE csa.agent_user_id = p_target AND csa.is_enabled AND csa.revoked_at IS NULL)
  ) THEN
    RETURN NULL;
  END IF;

  SELECT l.country_code, l.region_id, l.city_id, l.locality_id
    INTO v_cc, v_rid, v_cid, v_lid
    FROM public._cs_account_location_v2(p_target) l;

  -- Fallback country scope if customer has no location row yet (default NG or rep country if operational? Wait: only if country is resolved!)
  IF NOT public._cs_in_scope_v2(a, v_cc, v_rid, v_cid, v_lid) THEN
    RETURN NULL;
  END IF;

  RETURN CASE v_mode
    WHEN 'service' THEN 'service_provider'
    WHEN 'product' THEN 'product_merchant'
    ELSE 'customer'
  END;
END;
$$;

-- Overlap detection across operational representatives.
-- Decomposes each operational assignment into effective units:
--   country (if no regions/cities/localities), whole-region (region with no narrower children),
--   whole-city (city with no narrower localities), and locality.
CREATE OR REPLACE FUNCTION public._cs_territories_overlap(
  p_role_a text, p_c_a text[], p_r_a uuid[], p_ci_a uuid[], p_loc_a uuid[],
  p_role_b text, p_c_b text[], p_r_b uuid[], p_ci_b uuid[], p_loc_b uuid[]
)
RETURNS boolean
LANGUAGE sql
STABLE
SET search_path = public, pg_temp
AS $$
  WITH units_a AS (
    -- Country-wide unit
    SELECT upper(c) AS cc, NULL::uuid AS rid, NULL::uuid AS cid, NULL::uuid AS lid, 'country'::text AS lvl
    FROM unnest(coalesce(p_c_a, '{}')) c
    WHERE coalesce(p_role_a, 'operational') = 'operational'
      AND cardinality(coalesce(p_r_a, '{}')) = 0
      AND cardinality(coalesce(p_ci_a, '{}')) = 0
      AND cardinality(coalesce(p_loc_a, '{}')) = 0
    UNION ALL
    -- Whole-region unit (when region is not narrowed further in city_ids/locality_ids)
    SELECT g.country_code, g.id, NULL::uuid, NULL::uuid, 'region'
    FROM public.regions g
    WHERE coalesce(p_role_a, 'operational') = 'operational'
      AND g.id = ANY (coalesce(p_r_a, '{}'))
      AND NOT EXISTS (SELECT 1 FROM public.cities c2 WHERE c2.id = ANY (coalesce(p_ci_a, '{}')) AND c2.region_id = g.id)
      AND NOT EXISTS (SELECT 1 FROM public.geo_localities gl JOIN public.cities c3 ON c3.id = gl.city_id WHERE gl.id = ANY (coalesce(p_loc_a, '{}')) AND c3.region_id = g.id)
    UNION ALL
    -- Whole-city unit (when city is not narrowed further in locality_ids)
    SELECT g.country_code, c.region_id, c.id, NULL::uuid, 'city'
    FROM public.cities c
    JOIN public.regions g ON g.id = c.region_id
    WHERE coalesce(p_role_a, 'operational') = 'operational'
      AND c.id = ANY (coalesce(p_ci_a, '{}'))
      AND NOT EXISTS (SELECT 1 FROM public.geo_localities gl WHERE gl.id = ANY (coalesce(p_loc_a, '{}')) AND gl.city_id = c.id)
    UNION ALL
    -- Locality unit
    SELECT g.country_code, c.region_id, gl.city_id, gl.id, 'locality'
    FROM public.geo_localities gl
    JOIN public.cities c ON c.id = gl.city_id
    JOIN public.regions g ON g.id = c.region_id
    WHERE coalesce(p_role_a, 'operational') = 'operational'
      AND gl.id = ANY (coalesce(p_loc_a, '{}'))
  ),
  units_b AS (
    SELECT upper(c) AS cc, NULL::uuid AS rid, NULL::uuid AS cid, NULL::uuid AS lid, 'country'::text AS lvl
    FROM unnest(coalesce(p_c_b, '{}')) c
    WHERE coalesce(p_role_b, 'operational') = 'operational'
      AND cardinality(coalesce(p_r_b, '{}')) = 0
      AND cardinality(coalesce(p_ci_b, '{}')) = 0
      AND cardinality(coalesce(p_loc_b, '{}')) = 0
    UNION ALL
    SELECT g.country_code, g.id, NULL::uuid, NULL::uuid, 'region'
    FROM public.regions g
    WHERE coalesce(p_role_b, 'operational') = 'operational'
      AND g.id = ANY (coalesce(p_r_b, '{}'))
      AND NOT EXISTS (SELECT 1 FROM public.cities c2 WHERE c2.id = ANY (coalesce(p_ci_b, '{}')) AND c2.region_id = g.id)
      AND NOT EXISTS (SELECT 1 FROM public.geo_localities gl JOIN public.cities c3 ON c3.id = gl.city_id WHERE gl.id = ANY (coalesce(p_loc_b, '{}')) AND c3.region_id = g.id)
    UNION ALL
    SELECT g.country_code, c.region_id, c.id, NULL::uuid, 'city'
    FROM public.cities c
    JOIN public.regions g ON g.id = c.region_id
    WHERE coalesce(p_role_b, 'operational') = 'operational'
      AND c.id = ANY (coalesce(p_ci_b, '{}'))
      AND NOT EXISTS (SELECT 1 FROM public.geo_localities gl WHERE gl.id = ANY (coalesce(p_loc_b, '{}')) AND gl.city_id = c.id)
    UNION ALL
    SELECT g.country_code, c.region_id, gl.city_id, gl.id, 'locality'
    FROM public.geo_localities gl
    JOIN public.cities c ON c.id = gl.city_id
    JOIN public.regions g ON g.id = c.region_id
    WHERE coalesce(p_role_b, 'operational') = 'operational'
      AND gl.id = ANY (coalesce(p_loc_b, '{}'))
  )
  SELECT EXISTS (
    SELECT 1
    FROM units_a ua
    JOIN units_b ub ON ua.cc = ub.cc
    WHERE ua.lvl = 'country'
       OR ub.lvl = 'country'
       OR (ua.lvl = 'region' AND ua.rid = ub.rid)
       OR (ub.lvl = 'region' AND ub.rid = ua.rid)
       OR (ua.lvl = 'city' AND ua.cid = ub.cid)
       OR (ub.lvl = 'city' AND ub.cid = ua.cid)
       OR (ua.lvl = 'locality' AND ub.lvl = 'locality' AND ua.lid = ub.lid)
  );
$$;

-- Hard database guard preventing two enabled operational representatives from overlapping territories.
CREATE OR REPLACE FUNCTION public.customer_service_territory_exclusivity_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_conflict_id uuid;
  v_conflict_name text;
BEGIN
  IF NEW.is_enabled AND NEW.revoked_at IS NULL AND NEW.assignment_role = 'operational' THEN
    SELECT a.agent_user_id, coalesce(nullif(btrim(p.customer_service_display_name), ''), p.display_name, a.agent_user_id::text)
      INTO v_conflict_id, v_conflict_name
      FROM public.customer_service_assignments a
      LEFT JOIN public.profiles p ON p.id = a.agent_user_id
     WHERE a.agent_user_id <> NEW.agent_user_id
       AND a.is_enabled = true
       AND a.revoked_at IS NULL
       AND a.assignment_role = 'operational'
       AND public._cs_territories_overlap(
         NEW.assignment_role, NEW.country_codes, NEW.region_ids, NEW.city_ids, NEW.locality_ids,
         a.assignment_role, a.country_codes, a.region_ids, a.city_ids, a.locality_ids
       )
     LIMIT 1;

    IF v_conflict_id IS NOT NULL THEN
      RAISE EXCEPTION 'CS_TERRITORY_OVERLAP: Overlaps active operational territory of % (%).', v_conflict_name, v_conflict_id;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS customer_service_territory_exclusivity_guard ON public.customer_service_assignments;
CREATE TRIGGER customer_service_territory_exclusivity_guard
  BEFORE INSERT OR UPDATE OF is_enabled, revoked_at, assignment_role, country_codes, region_ids, city_ids, locality_ids
  ON public.customer_service_assignments
  FOR EACH ROW EXECUTE FUNCTION public.customer_service_territory_exclusivity_guard();

-- Resolves most specific active operational owner (locality > city > region > country).
CREATE OR REPLACE FUNCTION public._cs_resolve_operational_owner(
  p_country text,
  p_region uuid,
  p_city uuid,
  p_locality uuid DEFAULT NULL
)
RETURNS uuid
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT a.agent_user_id
  FROM public.customer_service_assignments a
  WHERE a.is_enabled = true
    AND a.revoked_at IS NULL
    AND a.assignment_role = 'operational'
    AND public._cs_in_scope_v2(a, p_country, p_region, p_city, p_locality)
  ORDER BY
    CASE
      WHEN p_locality IS NOT NULL AND p_locality = ANY (a.locality_ids) THEN 4
      WHEN p_city IS NOT NULL AND p_city = ANY (a.city_ids) THEN 3
      WHEN p_region IS NOT NULL AND p_region = ANY (a.region_ids) THEN 2
      ELSE 1
    END DESC,
    a.created_at ASC
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION public.admin_preview_cs_territory_conflicts(
  p_user uuid,
  p_assignment_role text,
  p_country_codes text[],
  p_region_ids uuid[] DEFAULT '{}'::uuid[],
  p_city_ids uuid[] DEFAULT '{}'::uuid[],
  p_locality_ids uuid[] DEFAULT '{}'::uuid[]
)
RETURNS TABLE(
  conflict_agent_id uuid,
  conflict_display_name text,
  conflict_cs_name text,
  conflict_summary text
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_countries text[];
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF coalesce(p_assignment_role, 'operational') <> 'operational' THEN
    RETURN;
  END IF;

  SELECT coalesce(array_agg(DISTINCT upper(btrim(c))), '{}')
    INTO v_countries
    FROM unnest(coalesce(p_country_codes, '{}')) c
   WHERE btrim(c) <> '';

  RETURN QUERY
  SELECT
    a.agent_user_id,
    p.display_name,
    p.customer_service_display_name,
    concat_ws(
      ' • ',
      array_to_string(a.country_codes, ', '),
      nullif((SELECT string_agg(g.name, ', ' ORDER BY g.name) FROM public.regions g WHERE g.id = ANY (a.region_ids)), ''),
      nullif((SELECT string_agg(ci.name, ', ' ORDER BY ci.name) FROM public.cities ci WHERE ci.id = ANY (a.city_ids)), ''),
      nullif((SELECT string_agg(gl.name, ', ' ORDER BY gl.name) FROM public.geo_localities gl WHERE gl.id = ANY (a.locality_ids)), '')
    ) AS conflict_summary
  FROM public.customer_service_assignments a
  JOIN public.profiles p ON p.id = a.agent_user_id
  WHERE a.agent_user_id <> coalesce(p_user, '00000000-0000-0000-0000-000000000000'::uuid)
    AND a.is_enabled = true
    AND a.revoked_at IS NULL
    AND a.assignment_role = 'operational'
    AND public._cs_territories_overlap(
      'operational', v_countries, coalesce(p_region_ids, '{}'), coalesce(p_city_ids, '{}'), coalesce(p_locality_ids, '{}'),
      a.assignment_role, a.country_codes, a.region_ids, a.city_ids, a.locality_ids
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_save_customer_service_representative_v2(
  p_user uuid,
  p_display_name text,
  p_assignment_role text DEFAULT 'operational',
  p_country_codes text[] DEFAULT '{}'::text[],
  p_region_ids uuid[] DEFAULT '{}'::uuid[],
  p_city_ids uuid[] DEFAULT '{}'::uuid[],
  p_locality_ids uuid[] DEFAULT '{}'::uuid[],
  p_note text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_name text;
  v_role text := coalesce(nullif(btrim(p_assignment_role), ''), 'operational');
  v_countries text[];
  v_regions uuid[] := coalesce(p_region_ids, '{}');
  v_cities uuid[] := coalesce(p_city_ids, '{}');
  v_localities uuid[] := coalesce(p_locality_ids, '{}');
  v_bad int;
  v_id uuid;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF p_user IS NULL OR NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_user) THEN
    RAISE EXCEPTION 'USER_NOT_FOUND';
  END IF;
  IF v_role NOT IN ('operational', 'national_oversight') THEN
    RAISE EXCEPTION 'INVALID_ASSIGNMENT_ROLE';
  END IF;

  v_name := btrim(regexp_replace(coalesce(p_display_name, ''), '[[:space:]]+', ' ', 'g'));
  IF v_name = '' THEN RAISE EXCEPTION 'CS_DISPLAY_NAME_REQUIRED'; END IF;
  IF char_length(v_name) > 80 THEN RAISE EXCEPTION 'CS_DISPLAY_NAME_TOO_LONG'; END IF;

  SELECT array_agg(DISTINCT upper(btrim(c)))
    INTO v_countries
    FROM unnest(coalesce(p_country_codes, '{}')) c
   WHERE btrim(c) <> '';
  IF v_countries IS NULL THEN RAISE EXCEPTION 'COUNTRY_REQUIRED'; END IF;

  SELECT count(*) INTO v_bad FROM unnest(v_countries) c WHERE NOT EXISTS (SELECT 1 FROM public.countries k WHERE k.code = c);
  IF v_bad > 0 THEN RAISE EXCEPTION 'UNKNOWN_COUNTRY'; END IF;

  IF v_role = 'national_oversight' THEN
    v_regions := '{}';
    v_cities := '{}';
    v_localities := '{}';
  ELSE
    SELECT count(*) INTO v_bad FROM unnest(v_regions) r
     WHERE NOT EXISTS (SELECT 1 FROM public.regions g WHERE g.id = r AND g.country_code = ANY (v_countries));
    IF v_bad > 0 THEN RAISE EXCEPTION 'REGION_OUTSIDE_COUNTRIES'; END IF;

    SELECT count(*) INTO v_bad FROM unnest(v_cities) ci
     WHERE NOT EXISTS (SELECT 1 FROM public.cities x JOIN public.regions g ON g.id = x.region_id WHERE x.id = ci AND g.country_code = ANY (v_countries));
    IF v_bad > 0 THEN RAISE EXCEPTION 'CITY_OUTSIDE_COUNTRIES'; END IF;

    SELECT count(*) INTO v_bad FROM unnest(v_localities) loc
     WHERE NOT EXISTS (
       SELECT 1 FROM public.geo_localities gl
       JOIN public.cities x ON x.id = gl.city_id
       JOIN public.regions g ON g.id = x.region_id
       WHERE gl.id = loc AND g.country_code = ANY (v_countries)
     );
    IF v_bad > 0 THEN RAISE EXCEPTION 'LOCALITY_OUTSIDE_COUNTRIES'; END IF;
  END IF;

  UPDATE public.profiles
     SET customer_service_display_name = v_name
   WHERE id = p_user;

  INSERT INTO public.customer_service_assignments AS a (
    agent_user_id, is_enabled, assignment_role, country_codes, region_ids, city_ids, locality_ids, note, created_by, updated_by
  ) VALUES (
    p_user, true, v_role, v_countries, v_regions, v_cities, v_localities, nullif(btrim(p_note), ''), auth.uid(), auth.uid()
  )
  ON CONFLICT (agent_user_id) DO UPDATE SET
    is_enabled = true,
    revoked_at = NULL,
    assignment_role = EXCLUDED.assignment_role,
    country_codes = EXCLUDED.country_codes,
    region_ids = EXCLUDED.region_ids,
    city_ids = EXCLUDED.city_ids,
    locality_ids = EXCLUDED.locality_ids,
    note = EXCLUDED.note,
    updated_by = auth.uid(),
    updated_at = now()
  RETURNING a.id INTO v_id;

  -- Reassign in-scope sellers immediately where appropriate
  UPDATE public.customer_service_workflow_states wf
     SET assigned_agent_id = public._cs_resolve_operational_owner(
           wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id
         ),
         updated_at = now()
   WHERE wf.resolved_country_code = ANY (v_countries);

  PERFORM public.write_audit(
    'customer_service.assign_v2',
    'customer_service_assignment',
    v_id,
    jsonb_build_object(
      'agent', p_user,
      'display_name', v_name,
      'role', v_role,
      'countries', v_countries,
      'regions', v_regions,
      'cities', v_cities,
      'localities', v_localities
    )
  );

  RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_save_customer_service_representative(
  p_user uuid,
  p_display_name text,
  p_country_codes text[],
  p_region_ids uuid[] DEFAULT '{}'::uuid[],
  p_city_ids uuid[] DEFAULT '{}'::uuid[],
  p_note text DEFAULT NULL::text
)
RETURNS uuid
LANGUAGE sql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT public.admin_save_customer_service_representative_v2(
    p_user, p_display_name, 'operational', p_country_codes, p_region_ids, p_city_ids, '{}'::uuid[], p_note
  );
$$;

CREATE OR REPLACE FUNCTION public.admin_set_customer_service_assignment(
  p_user uuid,
  p_country_codes text[],
  p_region_ids uuid[] DEFAULT '{}'::uuid[],
  p_city_ids uuid[] DEFAULT '{}'::uuid[],
  p_note text DEFAULT NULL::text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_existing_name text;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  SELECT nullif(btrim(customer_service_display_name), '') INTO v_existing_name
    FROM public.profiles WHERE id = p_user;
  IF v_existing_name IS NULL THEN
    RAISE EXCEPTION 'CS_DISPLAY_NAME_REQUIRED';
  END IF;
  RETURN public.admin_save_customer_service_representative_v2(
    p_user, v_existing_name, 'operational', p_country_codes, p_region_ids, p_city_ids, '{}'::uuid[], p_note
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.cs_geo_reference_options(
  p_country text DEFAULT 'NG',
  p_region_id uuid DEFAULT NULL,
  p_city_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cc text := upper(coalesce(nullif(btrim(p_country), ''), 'NG'));
BEGIN
  IF NOT public.is_admin() AND public._cs_my_assignment() IS NULL THEN
    RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED';
  END IF;

  RETURN jsonb_build_object(
    'countries', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'code', c.code, 'name', c.name, 'currency_code', c.currency_code
      ) ORDER BY c.name), '[]'::jsonb)
      FROM public.countries c WHERE c.is_active = true
    ),
    'regions', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', r.id, 'country_code', r.country_code, 'name', r.name
      ) ORDER BY r.name), '[]'::jsonb)
      FROM public.regions r
      WHERE r.country_code = v_cc AND r.is_active = true
    ),
    'cities', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', ci.id, 'region_id', ci.region_id, 'region_name', r.name, 'name', ci.name, 'is_major_hub', ci.is_major_hub
      ) ORDER BY ci.is_major_hub DESC, ci.name), '[]'::jsonb)
      FROM public.cities ci
      JOIN public.regions r ON r.id = ci.region_id
      WHERE r.country_code = v_cc
        AND ci.is_active = true
        AND (p_region_id IS NULL OR ci.region_id = p_region_id)
    ),
    'localities', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', gl.id, 'city_id', gl.city_id, 'city_name', ci.name, 'name', gl.name, 'locality_type', gl.locality_type
      ) ORDER BY ci.name, gl.name), '[]'::jsonb)
      FROM public.geo_localities gl
      JOIN public.cities ci ON ci.id = gl.city_id
      JOIN public.regions r ON r.id = ci.region_id
      WHERE r.country_code = v_cc
        AND gl.is_active = true
        AND (p_city_id IS NULL OR gl.city_id = p_city_id)
    )
  );
END;
$$;

-- ============================================================================
-- 6. AUTOMATED 6-STAGE LIFECYCLE & ATTENTION EVALUATOR (SHARED PURE ENGINE)
-- ============================================================================
CREATE OR REPLACE FUNCTION public._cs_active_config()
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT config
  FROM public.cs_lifecycle_settings
  WHERE is_active = true
  ORDER BY version DESC
  LIMIT 1;
$$;

-- Pure single-account evaluation helper used identically by live triggers AND Command Center preview.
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
    -- Preserve valid manually assigned operational/oversight owner if still enabled & in scope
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
  v_low_clicks_threshold := greatest(coalesce((v_cfg->'visibility_promo'->>'low_clicks_threshold_30d')::int, 3), 1);
  v_inactivity_days := greatest(coalesce((v_cfg->'visibility_promo'->>'inactivity_days')::int, 21), 1);
  v_dormancy_days := greatest(coalesce((v_cfg->'growth_retention'->>'dormancy_check_in_days')::int, 30), 1);
  v_interval_days := greatest(coalesce((v_cfg->'attention'->>'default_interval_days')::int, 7), 1);
  v_due_soon_day := greatest(coalesce((v_cfg->'attention'->>'due_soon_day')::int, 5), 1);
  v_overdue_day := greatest(coalesce((v_cfg->'attention'->>'overdue_day')::int, v_interval_days), v_due_soon_day + 1);

  -- Non-seller Buyer evaluation
  IF v_seller.id IS NULL THEN
    v_has_display_name := btrim(coalesce(v_prof.display_name, '')) <> '';
    v_has_phone := coalesce(v_prof.phone, '') ~ '^\+[1-9][0-9]{7,14}$';
    v_has_location := v_loc.city_id IS NOT NULL OR v_loc.region_id IS NOT NULL;
    v_stage := 'business_setup';
    v_group := CASE
      WHEN coalesce(v_existing.customer_opted_out, false) OR coalesce(v_existing.do_not_contact, false) OR coalesce(v_existing.is_protected, false) THEN 'opted_out'
      WHEN v_open_esc THEN 'active_escalation'
      WHEN v_open_support THEN 'open_support_case'
      ELSE 'customer_account'
    END;
    v_reason := CASE
      WHEN v_open_support THEN 'Open customer support case requires assistance'
      WHEN v_open_esc THEN 'Customer has an active escalation ticket'
      ELSE 'Non-seller customer account tracked under Customer Support & Relationship'
    END;
    v_next_action := CASE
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
      WHEN coalesce(v_existing.is_protected, false) THEN 'completed'
      WHEN v_open_esc OR v_open_support THEN 'escalated'
      ELSE 'on_track'
    END;

    RETURN jsonb_build_object(
      'subject_kind', v_subject_kind,
      'is_staff', v_is_staff,
      'lifecycle_stage', v_stage,
      'stage_group', v_group,
      'stage_reason', v_reason,
      'completed_requirements', v_completed,
      'outstanding_requirements', '[]'::jsonb,
      'customer_blocker', NULL,
      'zitro_blocker', CASE WHEN v_open_esc THEN 'Open CS escalation' WHEN v_open_support THEN 'Open support ticket' ELSE NULL END,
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

  IF v_published_total >= v_catalogue_target THEN
    v_completed := v_completed || jsonb_build_array(format('Catalogue target reached (%s/%s)', v_published_total, v_catalogue_target));
  ELSE
    v_outstanding := v_outstanding || jsonb_build_array(format('Catalogue growth (%s/%s target items)', v_published_total, v_catalogue_target));
  END IF;

  IF v_wallet_spendable >= v_min_wallet_coins OR v_has_active_promo OR v_has_legacy_paid_sub OR v_is_protected_sub THEN
    v_completed := v_completed || '["Wallet or visibility readiness"]'::jsonb;
  ELSE
    v_outstanding := v_outstanding || jsonb_build_array(format('Fund Zitro Wallet (%s+ Coins recommended)', v_min_wallet_coins));
  END IF;

  IF v_has_active_promo OR v_has_legacy_paid_sub OR v_is_protected_sub THEN
    v_completed := v_completed || '["Active showroom promotion / visibility"]'::jsonb;
  ELSE
    v_outstanding := v_outstanding || '["Enable Promote Listing"]'::jsonb;
  END IF;

  -- Deterministic Stage & Group resolution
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

  ELSIF v_has_active_promo OR v_has_legacy_paid_sub OR v_is_protected_sub THEN
    -- Already running visibility or protected: evaluate Stage 6 vs Stage 5
    IF v_published_total >= v_catalogue_target AND v_clicks_30d >= v_low_clicks_threshold AND v_has_active_promo THEN
      v_stage := 'growth_retention';
      IF coalesce(v_last_inventory_at, v_seller.created_at) < now() - make_interval(days => v_dormancy_days) THEN
        v_group := 'dormancy_risk';
        v_reason := format('Established showroom with no inventory updates in %s+ days', v_dormancy_days);
        v_next_action := 'Check in on stock availability, pricing freshness, and seasonal collections.';
      ELSIF v_sleeping_count = 0 AND v_wallet_spendable >= v_min_wallet_coins THEN
        v_group := 'top_performer';
        v_reason := format('%s items published, %s clicks in 30d, wallet healthy (%s Coins)', v_published_total, v_clicks_30d, v_wallet_spendable);
        v_next_action := 'Maintain quarterly growth relationship and highlight campaign performance.';
      ELSE
        v_group := 'scaling_inventory';
        v_reason := format('%s items live/stored with active PPC promo (%s clicks in 30d)', v_published_total, v_clicks_30d);
        v_next_action := 'Review click traction and help expand new subcategories or seasonal stock.';
      END IF;
    ELSE
      v_stage := 'visibility_promo';
      IF NOT v_has_active_promo AND (v_has_legacy_paid_sub OR v_is_protected_sub) THEN
        v_group := 'legacy_protected';
        v_reason := 'Active showroom protection / legacy plan active; ready to introduce Coin PPC tools';
        v_next_action := 'Educate merchant on Zitro Coin Promote Listing tuner alongside current protection.';
      ELSIF coalesce(v_last_inventory_at, v_seller.created_at) < now() - make_interval(days => v_inactivity_days) THEN
        v_group := 'inactive_seller';
        v_cust_blocker := format('No listing or showroom updates in %s+ days', v_inactivity_days);
        v_reason := v_cust_blocker;
        v_next_action := 'Check if stock prices are current and nudge merchant to refresh top items.';
      ELSIF v_clicks_30d < v_low_clicks_threshold THEN
        v_group := 'low_clicks';
        v_reason := format('Promo active, only %s charged clicks in last 30 days', v_clicks_30d);
        v_next_action := 'Review listing cover photos, titles, pricing and Coin tuner step with seller.';
      ELSE
        v_group := 'promo_healthy';
        v_reason := format('Active promo generating %s clicks in last 30 days (%s Coins balance)', v_clicks_30d, v_wallet_spendable);
        v_next_action := 'Share traction update and encourage reaching full catalogue depth.';
      END IF;
    END IF;
    v_legacy_status := 'paid_and_active';

  ELSIF v_pending_coin_order OR v_has_paused_promo OR v_wallet_spendable >= v_min_wallet_coins OR v_published_total >= v_catalogue_target THEN
    -- Either funding/promo underway OR catalogue target reached awaiting Wallet & Promo!
    v_stage := 'wallet_promo';
    IF v_pending_coin_order THEN
      v_group := 'payment_pending';
      v_zitro_blocker := 'Coin purchase order pending verification / settlement';
      v_reason := v_zitro_blocker;
      v_next_action := 'Monitor pending coin purchase proof or assist seller if upload is incomplete.';
      v_legacy_status := 'awaiting_payment';
    ELSIF v_has_paused_promo THEN
      v_group := 'promo_paused';
      v_cust_blocker := format('Promotion saved/paused; %s spendable Coins available', v_wallet_spendable);
      v_reason := v_cust_blocker;
      v_next_action := 'Help merchant reactivate or top up Coins to resume unlocking visibility.';
      v_legacy_status := 'subscription_interested';
    ELSIF v_wallet_spendable >= v_min_wallet_coins THEN
      v_group := 'funded_not_promoted';
      v_cust_blocker := format('Wallet has %s Coins but Promote Listing is off', v_wallet_spendable);
      v_reason := v_cust_blocker;
      v_next_action := 'Walk merchant through selecting a Promote Listing step to unlock visibility.';
      v_legacy_status := 'subscription_interested';
    ELSE
      v_group := 'zero_balance';
      v_cust_blocker := format('Catalogue ready (%s items, %s sleeping); wallet balance is %s Coins', v_published_total, v_sleeping_count, v_wallet_spendable);
      v_reason := v_cust_blocker;
      v_next_action := 'Present Zitro Coin Wallet & Promote Listing benefits to unlock full catalogue visibility.';
      v_legacy_status := 'free_showroom_complete';
    END IF;

  ELSE
    -- Catalogue Growth (2..11 products or 1..2 services without coins/promo yet)
    v_stage := 'catalogue_growth';
    IF v_sleeping_count > 0 THEN
      v_group := 'free_plan_sleeping';
      v_reason := format('%s active + %s sleeping items saved (target %s); ready to grow & explain Coin unlock', v_active_count, v_sleeping_count, v_catalogue_target);
      v_next_action := 'Explain that sleeping items are safe and encourage completing catalogue + funding Zitro Coins.';
    ELSIF v_published_total >= greatest(ceil(v_catalogue_target / 2.0)::int, v_min_qualifying + 1) THEN
      v_group := 'near_target';
      v_reason := format('%s/%s items published — near catalogue target', v_published_total, v_catalogue_target);
      v_next_action := format('Encourage uploading %s more items before promoting.', v_catalogue_target - v_published_total);
    ELSE
      v_group := 'growing_catalogue';
      v_reason := format('%s/%s items published (%s active visible)', v_published_total, v_catalogue_target, v_active_count);
      v_next_action := 'Coach merchant on building product variety across categories/subcategories.';
    END IF;
    v_legacy_status := 'free_showroom_complete';
  END IF;

  -- Escalations & support tickets elevate legacy status & attention state cleanly without losing stage metrics
  IF v_open_esc THEN
    v_zitro_blocker := coalesce(v_zitro_blocker || '; ', '') || 'Open CS escalation requires resolution';
    v_legacy_status := 'support_escalation';
  ELSIF v_open_support THEN
    v_zitro_blocker := coalesce(v_zitro_blocker || '; ', '') || 'Open customer support case requires response';
  END IF;

  -- Attention interval computation (stage interval if enabled, else uniform default 7d)
  IF coalesce((v_cfg->'attention'->>'use_stage_specific_intervals')::boolean, false) THEN
    v_interval_days := greatest(coalesce((v_cfg->'attention'->'stage_intervals'->>v_stage)::int, v_interval_days), 1);
    v_overdue_day := v_interval_days;
    v_due_soon_day := greatest(v_interval_days - 2, 1);
  END IF;

  v_last_action_at := coalesce(
    v_existing.attention_last_action_at,
    v_existing.last_contact_at,
    v_existing.last_feedback_at,
    v_seller.created_at,
    v_prof.created_at,
    now()
  );
  v_warning_at := v_last_action_at + make_interval(days => v_due_soon_day);
  v_due_at := v_last_action_at + make_interval(days => v_overdue_day);

  -- Factor pending follow-ups into warning/due windows
  IF v_next_pending_fu IS NOT NULL THEN
    IF v_next_pending_fu < v_due_at THEN
      v_due_at := v_next_pending_fu;
      v_warning_at := least(v_warning_at, v_next_pending_fu - interval '48 hours');
    END IF;
  END IF;

  v_att_state := CASE
    WHEN coalesce(v_existing.customer_opted_out, false) OR coalesce(v_existing.do_not_contact, false) THEN 'opted_out'
    WHEN coalesce(v_existing.is_protected, false) THEN 'completed'
    WHEN v_open_esc OR v_open_support THEN 'escalated'
    WHEN now() >= v_due_at THEN 'overdue'
    WHEN now() >= v_warning_at THEN 'due_soon'
    ELSE 'on_track'
  END;

  IF coalesce(v_existing.customer_opted_out, false) OR coalesce(v_existing.do_not_contact, false) THEN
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
      'clicks_30d', v_clicks_30d,
      'last_inventory_at', v_last_inventory_at
    )
  );
END;
$$;

-- Persist evaluated lifecycle state, emit immutable cs_stage_history & system_activity timeline rows when stage/group changes.
CREATE OR REPLACE FUNCTION public.cs_evaluate_business_lifecycle(
  p_owner_id uuid,
  p_emit_notifications boolean DEFAULT true,
  p_reason text DEFAULT 'system_reeval'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_eval jsonb;
  v_prev record;
  v_stage text;
  v_group text;
  v_att text;
  v_changed_stage boolean := false;
  v_mark_unread boolean := false;
  v_agent uuid;
  v_store_name text;
BEGIN
  IF p_owner_id IS NULL THEN RETURN NULL; END IF;
  PERFORM set_config('app.cs_evaluating', '1', true);

  v_eval := public._cs_evaluate_account_state(p_owner_id, NULL);
  IF v_eval IS NULL THEN
    RETURN NULL;
  END IF;

  SELECT * INTO v_prev
    FROM public.customer_service_workflow_states
   WHERE business_owner_id = p_owner_id;

  v_stage := v_eval->>'lifecycle_stage';
  v_group := v_eval->>'stage_group';
  v_att := v_eval->>'attention_state';
  v_agent := NULLIF(v_eval->>'assigned_agent_id', '')::uuid;

  v_changed_stage := (v_prev.business_owner_id IS NULL)
    OR (v_prev.lifecycle_stage IS DISTINCT FROM v_stage)
    OR (v_prev.stage_group IS DISTINCT FROM v_group);

  v_mark_unread := coalesce(v_prev.attention_is_unread, false)
    OR (v_att IN ('due_soon', 'overdue', 'escalated') AND v_prev.attention_state IS DISTINCT FROM v_att);

  INSERT INTO public.customer_service_workflow_states (
    business_owner_id, cs_status, assigned_agent_id,
    subject_kind, lifecycle_stage, stage_group, stage_reason,
    completed_requirements, outstanding_requirements,
    customer_blocker, zitro_blocker, next_recommended_action,
    metrics_snapshot, stage_entered_at,
    attention_state, attention_is_unread, attention_last_action_at,
    attention_warning_at, attention_due_at,
    resolved_country_code, resolved_region_id, resolved_city_id, resolved_locality_id, location_source,
    has_open_escalation, has_open_support_case, last_evaluated_at, updated_at
  ) VALUES (
    p_owner_id,
    v_eval->>'legacy_cs_status',
    v_agent,
    v_eval->>'subject_kind',
    v_stage,
    v_group,
    v_eval->>'stage_reason',
    v_eval->'completed_requirements',
    v_eval->'outstanding_requirements',
    NULLIF(v_eval->>'customer_blocker', ''),
    NULLIF(v_eval->>'zitro_blocker', ''),
    v_eval->>'next_recommended_action',
    v_eval->'metrics_snapshot',
    coalesce(v_prev.stage_entered_at, now()),
    v_att,
    CASE WHEN p_emit_notifications THEN v_mark_unread ELSE false END,
    (v_eval->>'attention_last_action_at')::timestamptz,
    (v_eval->>'attention_warning_at')::timestamptz,
    (v_eval->>'attention_due_at')::timestamptz,
    NULLIF(v_eval->>'resolved_country_code', ''),
    NULLIF(v_eval->>'resolved_region_id', '')::uuid,
    NULLIF(v_eval->>'resolved_city_id', '')::uuid,
    NULLIF(v_eval->>'resolved_locality_id', '')::uuid,
    NULLIF(v_eval->>'location_source', ''),
    (v_eval->>'has_open_escalation')::boolean,
    (v_eval->>'has_open_support_case')::boolean,
    now(),
    now()
  )
  ON CONFLICT (business_owner_id) DO UPDATE SET
    cs_status = EXCLUDED.cs_status,
    assigned_agent_id = EXCLUDED.assigned_agent_id,
    subject_kind = EXCLUDED.subject_kind,
    lifecycle_stage = EXCLUDED.lifecycle_stage,
    stage_group = EXCLUDED.stage_group,
    stage_reason = EXCLUDED.stage_reason,
    completed_requirements = EXCLUDED.completed_requirements,
    outstanding_requirements = EXCLUDED.outstanding_requirements,
    customer_blocker = EXCLUDED.customer_blocker,
    zitro_blocker = EXCLUDED.zitro_blocker,
    next_recommended_action = EXCLUDED.next_recommended_action,
    metrics_snapshot = EXCLUDED.metrics_snapshot,
    stage_entered_at = CASE
      WHEN customer_service_workflow_states.lifecycle_stage IS DISTINCT FROM EXCLUDED.lifecycle_stage
      THEN now() ELSE customer_service_workflow_states.stage_entered_at
    END,
    attention_state = EXCLUDED.attention_state,
    attention_is_unread = CASE
      WHEN p_emit_notifications AND EXCLUDED.attention_state IN ('due_soon', 'overdue', 'escalated')
           AND customer_service_workflow_states.attention_state IS DISTINCT FROM EXCLUDED.attention_state
      THEN true
      ELSE customer_service_workflow_states.attention_is_unread
    END,
    attention_last_action_at = EXCLUDED.attention_last_action_at,
    attention_warning_at = EXCLUDED.attention_warning_at,
    attention_due_at = EXCLUDED.attention_due_at,
    resolved_country_code = EXCLUDED.resolved_country_code,
    resolved_region_id = EXCLUDED.resolved_region_id,
    resolved_city_id = EXCLUDED.resolved_city_id,
    resolved_locality_id = EXCLUDED.resolved_locality_id,
    location_source = EXCLUDED.location_source,
    has_open_escalation = EXCLUDED.has_open_escalation,
    has_open_support_case = EXCLUDED.has_open_support_case,
    last_evaluated_at = now(),
    updated_at = now();

  IF v_changed_stage AND (v_prev.business_owner_id IS NULL OR v_prev.lifecycle_stage IS DISTINCT FROM v_stage OR v_prev.stage_group IS DISTINCT FROM v_group) THEN
    INSERT INTO public.cs_stage_history (
      business_owner_id, from_stage, to_stage, from_group, to_group, reason, trigger_source, metrics_snapshot
    ) VALUES (
      p_owner_id,
      v_prev.lifecycle_stage,
      v_stage,
      v_prev.stage_group,
      v_group,
      coalesce(v_eval->>'stage_reason', p_reason),
      coalesce(p_reason, 'system_reeval'),
      coalesce(v_eval->'metrics_snapshot', '{}'::jsonb)
    );

    IF v_prev.business_owner_id IS NOT NULL AND v_prev.lifecycle_stage IS DISTINCT FROM v_stage AND p_reason <> 'initial_backfill' THEN
      INSERT INTO public.cs_interaction_entries (
        target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome,
        lifecycle_stage, stage_group, summary, details
      ) VALUES (
        p_owner_id,
        NULL,
        'Lifecycle Engine',
        'system_activity',
        'system',
        'logged',
        v_stage,
        v_group,
        format('Stage progressed automatically: %s → %s (%s)', coalesce(v_prev.lifecycle_stage, 'new'), v_stage, coalesce(v_eval->>'stage_reason', '')),
        jsonb_build_object('from_stage', v_prev.lifecycle_stage, 'to_stage', v_stage, 'from_group', v_prev.stage_group, 'to_group', v_group, 'trigger_source', p_reason)
      );
    END IF;
  END IF;

  -- Real-time rep alert on newly transitioned urgent escalation or attention trigger
  IF p_emit_notifications
     AND v_agent IS NOT NULL
     AND (v_eval->>'subject_kind') <> 'customer'
     AND v_att IN ('escalated', 'overdue')
     AND coalesce(v_prev.attention_state, 'on_track') <> v_att
     AND NOT coalesce(v_prev.customer_opted_out, false)
     AND NOT coalesce(v_prev.is_protected, false) THEN
    SELECT coalesce(st.display_name, p.display_name, 'Customer')
      INTO v_store_name
      FROM public.profiles p
      LEFT JOIN public.sellers s ON s.owner_id = p.id
      LEFT JOIN public.storefronts st ON st.seller_id = s.id
     WHERE p.id = p_owner_id
     LIMIT 1;

    INSERT INTO public.notifications (
      user_id, type, title, body, entity_type, entity_id, category, action_url, idempotency_key, metadata
    ) VALUES (
      v_agent,
      'cs_attention',
      CASE WHEN v_att = 'escalated' THEN 'Urgent CS Escalation / Ticket' ELSE 'Customer Attention Needed' END,
      format('%s (%s): %s', v_store_name, replace(v_stage, '_', ' '), left(coalesce(v_eval->>'next_recommended_action', v_eval->>'stage_reason'), 140)),
      'customer_service_attention',
      p_owner_id,
      'zitro',
      '/customer-service?focus=' || p_owner_id::text,
      'cs_att:' || v_agent::text || ':' || p_owner_id::text || ':' || v_att || ':' || to_char(date_trunc('day', now()), 'YYYYMMDD'),
      jsonb_build_object('lifecycle_stage', v_stage, 'attention_state', v_att, 'stage_group', v_group)
    )
    ON CONFLICT (idempotency_key) WHERE idempotency_key IS NOT NULL DO NOTHING;
  END IF;

  RETURN v_eval;
END;
$$;

CREATE OR REPLACE FUNCTION public.cs_evaluate_all_businesses(
  p_emit_notifications boolean DEFAULT false,
  p_reason text DEFAULT 'batch_reeval'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_row record;
  v_total int := 0;
  v_sellers int := 0;
  v_customers int := 0;
BEGIN
  FOR v_row IN
    SELECT p.id, EXISTS (SELECT 1 FROM public.sellers s WHERE s.owner_id = p.id) AS is_seller
    FROM public.profiles p
  LOOP
    PERFORM public.cs_evaluate_business_lifecycle(v_row.id, p_emit_notifications, p_reason);
    v_total := v_total + 1;
    IF v_row.is_seller THEN v_sellers := v_sellers + 1; ELSE v_customers := v_customers + 1; END IF;
  END LOOP;

  RETURN jsonb_build_object('total_evaluated', v_total, 'sellers', v_sellers, 'customers', v_customers);
END;
$$;

-- Attention worker (pg_cron every 15 mins): keeps due_soon / overdue accurate & caps batch alerts cleanly.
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
  v_store_name text;
  v_cooldown_hours int := greatest(coalesce((v_cfg->'attention'->>'notification_cooldown_hours')::int, 24), 1);
BEGIN
  -- Refresh attention_state based on real deadlines + open escalations/follow-ups
  WITH computed AS (
    SELECT
      wf.business_owner_id,
      wf.assigned_agent_id,
      wf.attention_state AS prev_state,
      CASE
        WHEN wf.customer_opted_out OR wf.do_not_contact THEN 'opted_out'
        WHEN wf.is_protected THEN 'completed'
        WHEN wf.has_open_escalation OR wf.has_open_support_case THEN 'escalated'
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

  -- Dispatch up to 5 highest-priority unread/overdue/escalated notifications per run per agent (cooldown-protected)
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

  RETURN jsonb_build_object('attention_updated', v_updated, 'notifications_queued', v_notified);
END;
$$;

-- ============================================================================
-- 7. LIGHTWEIGHT EVENT TRIGGERS (SKIP DURING REFRESH CRON & RECURSION)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.trg_cs_reeval_dispatch()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_owner_id uuid;
  v_seller_id uuid;
  v_listing_id uuid;
  v_service_id uuid;
BEGIN
  IF pg_trigger_depth() > 2
     OR current_setting('app.cs_evaluating', true) = '1'
     OR current_setting('app.in_discovery_refresh', true) = '1' THEN
    RETURN NULL;
  END IF;

  IF TG_TABLE_NAME = 'sellers' THEN
    v_owner_id := coalesce(NEW.owner_id, OLD.owner_id);
  ELSIF TG_TABLE_NAME IN ('storefronts', 'seller_locations', 'seller_account_promotions', 'listing_promotions', 'coin_campaigns', 'seller_subscriptions', 'listings', 'services') THEN
    v_seller_id := coalesce(NEW.seller_id, OLD.seller_id);
    IF v_seller_id IS NOT NULL THEN
      SELECT s.owner_id INTO v_owner_id FROM public.sellers s WHERE s.id = v_seller_id;
    END IF;
  ELSIF TG_TABLE_NAME = 'listing_media' THEN
    v_listing_id := coalesce(NEW.listing_id, OLD.listing_id);
    SELECT s.owner_id INTO v_owner_id
      FROM public.listings l JOIN public.sellers s ON s.id = l.seller_id
     WHERE l.id = v_listing_id;
  ELSIF TG_TABLE_NAME = 'service_media' THEN
    v_service_id := coalesce(NEW.service_id, OLD.service_id);
    SELECT s.owner_id INTO v_owner_id
      FROM public.services sv JOIN public.sellers s ON s.id = sv.seller_id
     WHERE sv.id = v_service_id;
  ELSIF TG_TABLE_NAME IN ('wallets', 'coin_purchase_orders') THEN
    v_owner_id := coalesce(NEW.user_id, OLD.user_id);
  ELSIF TG_TABLE_NAME = 'support_cases' THEN
    v_owner_id := coalesce(NEW.user_id, OLD.user_id);
    IF v_owner_id IS NULL THEN
      v_seller_id := coalesce(NEW.seller_id, OLD.seller_id);
      IF v_seller_id IS NOT NULL THEN
        SELECT s.owner_id INTO v_owner_id FROM public.sellers s WHERE s.id = v_seller_id;
      END IF;
    END IF;
  END IF;

  IF v_owner_id IS NOT NULL THEN
    PERFORM public.cs_evaluate_business_lifecycle(v_owner_id, true, 'trigger:' || TG_TABLE_NAME);
  END IF;

  RETURN NULL;
EXCEPTION WHEN OTHERS THEN
  -- Never block a primary storefront/listing/payment transaction if CS async metrics hit a lock edge
  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS zz_cs_sellers_lifecycle ON public.sellers;
CREATE TRIGGER zz_cs_sellers_lifecycle
  AFTER INSERT OR UPDATE OF status, whatsapp_e164, call_phone_e164, city_id, region_id, keep_showroom_active, keep_showroom_active_until, visibility_mode
  ON public.sellers FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_storefronts_lifecycle ON public.storefronts;
CREATE TRIGGER zz_cs_storefronts_lifecycle
  AFTER INSERT OR UPDATE OF display_name, bio, avatar_media_id, cover_media_id, city_id, region_id, country_code
  ON public.storefronts FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_seller_locations_lifecycle ON public.seller_locations;
CREATE TRIGGER zz_cs_seller_locations_lifecycle
  AFTER INSERT OR UPDATE OF is_default, is_active, country_code, region_id, city_id, locality_id
  ON public.seller_locations FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_listings_lifecycle ON public.listings;
CREATE TRIGGER zz_cs_listings_lifecycle
  AFTER INSERT OR DELETE OR UPDATE OF status, quota_paused_at, title, category_id
  ON public.listings FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_listing_media_lifecycle ON public.listing_media;
CREATE TRIGGER zz_cs_listing_media_lifecycle
  AFTER INSERT OR DELETE ON public.listing_media
  FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_services_lifecycle ON public.services;
CREATE TRIGGER zz_cs_services_lifecycle
  AFTER INSERT OR DELETE OR UPDATE OF status, quota_paused_at, title, category_id
  ON public.services FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_service_media_lifecycle ON public.service_media;
CREATE TRIGGER zz_cs_service_media_lifecycle
  AFTER INSERT OR DELETE ON public.service_media
  FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_wallets_lifecycle ON public.wallets;
CREATE TRIGGER zz_cs_wallets_lifecycle
  AFTER UPDATE OF balance, reserved_balance ON public.wallets
  FOR EACH ROW
  WHEN ((coalesce(OLD.balance - OLD.reserved_balance, 0) <= 0) IS DISTINCT FROM (coalesce(NEW.balance - NEW.reserved_balance, 0) <= 0))
  EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_coin_orders_lifecycle ON public.coin_purchase_orders;
CREATE TRIGGER zz_cs_coin_orders_lifecycle
  AFTER INSERT OR UPDATE OF status ON public.coin_purchase_orders
  FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_account_promos_lifecycle ON public.seller_account_promotions;
CREATE TRIGGER zz_cs_account_promos_lifecycle
  AFTER INSERT OR UPDATE OF status ON public.seller_account_promotions
  FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_listing_promos_lifecycle ON public.listing_promotions;
CREATE TRIGGER zz_cs_listing_promos_lifecycle
  AFTER INSERT OR UPDATE OF status ON public.listing_promotions
  FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_seller_subs_lifecycle ON public.seller_subscriptions;
CREATE TRIGGER zz_cs_seller_subs_lifecycle
  AFTER INSERT OR UPDATE OF status, expires_at ON public.seller_subscriptions
  FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

DROP TRIGGER IF EXISTS zz_cs_support_cases_lifecycle ON public.support_cases;
CREATE TRIGGER zz_cs_support_cases_lifecycle
  AFTER INSERT OR UPDATE OF status, assigned_admin_id ON public.support_cases
  FOR EACH ROW EXECUTE FUNCTION public.trg_cs_reeval_dispatch();

-- ============================================================================
-- 8. REPRESENTATIVE WORKSPACE RPCS
-- ============================================================================
CREATE OR REPLACE FUNCTION public.cs_stage_workspace_summary()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_is_admin boolean := public.is_admin();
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
        WHEN 'opted_out' THEN (SELECT count(*) FROM scoped_support s WHERE s.customer_opted_out = true OR s.do_not_contact = true OR s.is_protected = true)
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

CREATE OR REPLACE FUNCTION public.cs_stage_directory(
  p_stage text DEFAULT NULL,
  p_group text DEFAULT NULL,
  p_subject_kind text DEFAULT NULL,
  p_attention text DEFAULT NULL,
  p_unread_only boolean DEFAULT false,
  p_q text DEFAULT NULL,
  p_limit integer DEFAULT 30,
  p_offset integer DEFAULT 0,
  p_support_view boolean DEFAULT false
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
    LEFT JOIN public.cs_lifecycle_stages st_cfg ON st_cfg.key = wf.lifecycle_stage
    LEFT JOIN public.cs_lifecycle_groups grp_cfg ON grp_cfg.stage_key = wf.lifecycle_stage AND grp_cfg.group_key = wf.stage_group
    WHERE wf.business_owner_id <> a.agent_user_id
      AND public._cs_in_scope_v2(
        a, wf.resolved_country_code, wf.resolved_region_id, wf.resolved_city_id, wf.resolved_locality_id
      )
      AND (
        CASE WHEN p_support_view THEN
          (
            wf.subject_kind = 'customer'
            OR wf.has_open_support_case = true
            OR wf.has_open_escalation = true
            OR wf.customer_opted_out = true
            OR wf.do_not_contact = true
            OR wf.is_protected = true
          )
        ELSE
          (
            (p_subject_kind IS NOT NULL AND wf.subject_kind = p_subject_kind)
            OR (p_subject_kind IS NULL AND wf.subject_kind <> 'customer')
          )
        END
      )
      AND (p_stage IS NULL OR p_stage = '' OR wf.lifecycle_stage = p_stage)
      AND (
        p_group IS NULL OR p_group = ''
        OR (
          CASE WHEN p_support_view THEN
            (p_group = 'open_support_case' AND wf.has_open_support_case = true)
            OR (p_group = 'active_escalation' AND wf.has_open_escalation = true)
            OR (p_group = 'customer_account' AND wf.subject_kind = 'customer')
            OR (p_group = 'opted_out' AND (wf.customer_opted_out OR wf.do_not_contact OR wf.is_protected))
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
        ELSE 6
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
  v_wf record;
  v_identity jsonb;
  v_progress jsonb;
  v_situation jsonb;
  v_timeline jsonb;
  v_follow_ups jsonb;
  v_escalations jsonb;
  v_support_cases jsonb;
  v_stage_history jsonb;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT v_is_admin THEN
    RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED';
  END IF;

  SELECT * INTO v_wf FROM public.customer_service_workflow_states WHERE business_owner_id = p_target;
  IF v_wf.business_owner_id IS NULL THEN
    -- Ensure non-evaluated target has state row if in DB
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

  RETURN jsonb_build_object(
    'identity', v_identity,
    'progress', v_progress,
    'situation', v_situation,
    'timeline', v_timeline,
    'follow_ups', v_follow_ups,
    'escalations', v_escalations,
    'support_cases', v_support_cases,
    'stage_history', v_stage_history
  );
END;
$$;

-- Opening a profile clears unread state ONLY; does NOT reset the 7-day attention deadline!
CREATE OR REPLACE FUNCTION public.customer_service_mark_opened(p_target uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_is_admin boolean := public.is_admin();
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT v_is_admin THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF NOT v_is_admin AND public._cs_target_directory(a, p_target) IS NULL THEN
    RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE';
  END IF;

  UPDATE public.customer_service_workflow_states
     SET attention_is_unread = false,
         attention_opened_at = now(),
         updated_at = now()
   WHERE business_owner_id = p_target;
END;
$$;

-- Logs immediate WhatsApp/Phone attempt automatically; does NOT reset the 7-day attention deadline!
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
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF p_channel NOT IN ('whatsapp_chat', 'whatsapp_call', 'phone_call', 'email') THEN
    RAISE EXCEPTION 'INVALID_CHANNEL';
  END IF;
  v_dir := public._cs_target_directory(a, p_target);
  IF v_dir IS NULL THEN RAISE EXCEPTION 'TARGET_OUT_OF_SCOPE'; END IF;

  SELECT * INTO v_wf FROM public.customer_service_workflow_states WHERE business_owner_id = p_target FOR UPDATE;
  IF coalesce(v_wf.customer_opted_out, false) OR coalesce(v_wf.do_not_contact, false) THEN
    RAISE EXCEPTION 'CUSTOMER_MARKED_DO_NOT_CONTACT';
  END IF;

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
    jsonb_build_object('auto_launched', true)
  ) RETURNING id INTO v_entry_id;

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

-- Unified interaction + optional feedback + optional follow-up + correction addendum logger.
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

  IF (coalesce(v_wf.customer_opted_out, false) OR coalesce(v_wf.do_not_contact, false))
     AND p_entry_type = 'customer_interaction'
     AND p_corrects_entry_id IS NULL THEN
    RAISE EXCEPTION 'CUSTOMER_MARKED_DO_NOT_CONTACT';
  END IF;

  SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name, 'CS Representative')
    INTO v_rep_name FROM public.profiles WHERE id = v_actor_id;

  v_eff_channel := CASE
    WHEN p_entry_type = 'internal_observation' THEN 'internal'
    ELSE coalesce(nullif(p_channel, ''), 'whatsapp_chat')
  END;

  v_eff_outcome := CASE
    WHEN p_entry_type = 'internal_observation' THEN 'logged'
    WHEN p_entry_type = 'customer_feedback' THEN coalesce(nullif(p_outcome, ''), 'reached')
    ELSE coalesce(nullif(p_outcome, ''), 'reached')
  END;

  -- Legacy mirror for backwards metrics/history compatibility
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
      'is_correction', CASE WHEN p_corrects_entry_id IS NOT NULL THEN true ELSE NULL END
    )),
    v_follow_up_id,
    p_corrects_entry_id
  ) RETURNING id INTO v_entry_id;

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

CREATE OR REPLACE FUNCTION public.customer_service_get_guides()
RETURNS TABLE(
  id uuid,
  slug text,
  category text,
  title text,
  summary text,
  content_md text,
  sort_order integer,
  updated_at timestamptz
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() AND public._cs_my_assignment() IS NULL THEN
    RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED';
  END IF;

  RETURN QUERY
  SELECT g.id, g.slug, g.category, g.title, g.summary, g.content_md, g.sort_order, g.updated_at
  FROM public.cs_internal_guides g
  WHERE g.is_published = true OR public.is_admin()
  ORDER BY g.sort_order ASC, g.title ASC;
END;
$$;

CREATE OR REPLACE FUNCTION public.customer_service_support_cases_list(p_status text DEFAULT NULL)
RETURNS TABLE(
  id uuid,
  reference_code text,
  user_id uuid,
  seller_id uuid,
  requester_role text,
  contact_name text,
  contact_email text,
  contact_phone text,
  category text,
  subject text,
  initial_message text,
  status text,
  preferred_contact_method text,
  callback_requested boolean,
  callback_phone text,
  store_name text,
  store_slug text,
  country_code text,
  created_at timestamptz,
  resolved_at timestamptz
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_is_admin boolean := public.is_admin();
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT v_is_admin THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;

  RETURN QUERY
  SELECT
    sc.id, sc.reference_code, sc.user_id, sc.seller_id, sc.requester_role,
    sc.contact_name, sc.contact_email, sc.contact_phone,
    sc.category, sc.subject, sc.initial_message, sc.status,
    sc.preferred_contact_method, sc.callback_requested, sc.callback_phone,
    st.display_name, st.slug, st.country_code, sc.created_at, sc.resolved_at
  FROM public.support_cases sc
  LEFT JOIN public.sellers s ON s.id = sc.seller_id OR (sc.seller_id IS NULL AND s.owner_id = sc.user_id)
  LEFT JOIN public.storefronts st ON st.seller_id = s.id
  LEFT JOIN public.customer_service_workflow_states wf ON wf.business_owner_id = coalesce(sc.user_id, s.owner_id)
  WHERE (p_status IS NULL OR p_status = '' OR sc.status = p_status)
    AND (
      v_is_admin
      OR coalesce(wf.resolved_country_code, st.country_code) IS NULL
      OR public._cs_in_scope_v2(
        a,
        coalesce(wf.resolved_country_code, st.country_code),
        wf.resolved_region_id,
        coalesce(wf.resolved_city_id, st.city_id),
        wf.resolved_locality_id
      )
    )
  ORDER BY
    CASE WHEN sc.status IN ('new', 'open', 'escalated', 'awaiting_support') THEN 0 ELSE 1 END,
    sc.created_at DESC;
END;
$$;

CREATE OR REPLACE FUNCTION public.customer_service_update_support_case(
  p_case_id uuid,
  p_status text,
  p_note text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_is_admin boolean := public.is_admin();
  v_case record;
  v_owner_id uuid;
  v_rep_name text;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT v_is_admin THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;
  IF p_status NOT IN ('new', 'open', 'in_progress', 'awaiting_customer', 'awaiting_support', 'escalated', 'resolved', 'closed') THEN
    RAISE EXCEPTION 'INVALID_SUPPORT_CASE_STATUS';
  END IF;

  SELECT sc.*, s.owner_id AS seller_owner_id
    INTO v_case
    FROM public.support_cases sc
    LEFT JOIN public.sellers s ON s.id = sc.seller_id
   WHERE sc.id = p_case_id;
  IF v_case.id IS NULL THEN RAISE EXCEPTION 'SUPPORT_CASE_NOT_FOUND'; END IF;

  v_owner_id := coalesce(v_case.user_id, v_case.seller_owner_id);

  UPDATE public.support_cases
     SET status = p_status,
         resolved_at = CASE WHEN p_status IN ('resolved', 'closed') THEN coalesce(resolved_at, now()) ELSE NULL END,
         callback_completed_at = CASE WHEN p_status IN ('resolved', 'closed') AND callback_requested THEN coalesce(callback_completed_at, now()) ELSE callback_completed_at END,
         callback_completed_by = CASE WHEN p_status IN ('resolved', 'closed') AND callback_requested THEN coalesce(callback_completed_by, auth.uid()) ELSE callback_completed_by END,
         updated_at = now()
   WHERE id = p_case_id;

  IF nullif(btrim(coalesce(p_note, '')), '') IS NOT NULL THEN
    INSERT INTO public.support_case_messages (
      case_id, sender_user_id, sender_role, is_internal_note, body
    ) VALUES (
      p_case_id, auth.uid(), 'admin', false, btrim(p_note)
    );
  END IF;

  IF v_owner_id IS NOT NULL THEN
    SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name, 'CS Team')
      INTO v_rep_name FROM public.profiles WHERE id = auth.uid();

    INSERT INTO public.cs_interaction_entries (
      target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome, summary, details
    ) VALUES (
      v_owner_id, auth.uid(), v_rep_name, 'customer_interaction', 'in_app',
      CASE WHEN p_status IN ('resolved', 'closed') THEN 'resolved' ELSE 'logged' END,
      format('Support case %s updated to %s%s', v_case.reference_code, p_status, CASE WHEN nullif(btrim(coalesce(p_note, '')), '') IS NOT NULL THEN ': ' || left(btrim(p_note), 200) ELSE '' END),
      jsonb_build_object('support_case_id', p_case_id, 'reference_code', v_case.reference_code, 'status', p_status)
    );

    PERFORM public.cs_evaluate_business_lifecycle(v_owner_id, false, 'support_case_updated');
  END IF;
END;
$$;

-- Upgrade Escalation & Follow-up lifecycle handlers so resolving an escalation re-evaluates lifecycle cleanly!
CREATE OR REPLACE FUNCTION public.customer_service_raise_escalation(
  p_target uuid,
  p_category text,
  p_priority text,
  p_title text,
  p_description text,
  p_transaction_ref text DEFAULT NULL,
  p_evidence_urls text[] DEFAULT '{}'::text[]
)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_case_num text;
  v_esc_id uuid;
  v_rep_name text;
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
  ) RETURNING id, case_number INTO v_esc_id, v_case_num;

  IF p_target IS NOT NULL THEN
    SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name, 'CS Rep')
      INTO v_rep_name FROM public.profiles WHERE id = a.agent_user_id;

    INSERT INTO public.cs_interaction_entries (
      target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome,
      escalation_id, summary, details
    ) VALUES (
      p_target, a.agent_user_id, v_rep_name, 'internal_observation', 'internal', 'logged',
      v_esc_id,
      format('Escalation %s opened (%s / %s): %s', v_case_num, coalesce(p_priority, 'medium'), p_category, p_title),
      jsonb_build_object('case_number', v_case_num, 'category', p_category, 'priority', p_priority)
    );

    PERFORM public.cs_evaluate_business_lifecycle(p_target, true, 'escalation_opened');
  END IF;

  RETURN v_case_num;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_customer_service_resolve_escalation(
  p_escalation_id uuid,
  p_status text,
  p_assigned_to uuid DEFAULT NULL,
  p_resolution_notes text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_target uuid;
  v_case_num text;
  v_actor_name text;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  UPDATE public.customer_service_escalations
     SET status = p_status,
         assigned_to = coalesce(p_assigned_to, assigned_to),
         resolution_notes = nullif(btrim(p_resolution_notes), ''),
         resolved_at = CASE WHEN p_status IN ('resolved', 'closed') THEN now() ELSE resolved_at END,
         resolved_by = CASE WHEN p_status IN ('resolved', 'closed') THEN auth.uid() ELSE resolved_by END,
         updated_at = now()
   WHERE id = p_escalation_id
  RETURNING target_user_id, case_number INTO v_target, v_case_num;

  IF v_target IS NOT NULL THEN
    SELECT coalesce(display_name, 'Admin') INTO v_actor_name FROM public.profiles WHERE id = auth.uid();

    INSERT INTO public.cs_interaction_entries (
      target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome,
      escalation_id, summary, details
    ) VALUES (
      v_target, auth.uid(), v_actor_name, 'admin_action', 'system',
      CASE WHEN p_status IN ('resolved', 'closed') THEN 'resolved' ELSE 'logged' END,
      p_escalation_id,
      format('Escalation %s marked %s%s', v_case_num, p_status, CASE WHEN nullif(btrim(p_resolution_notes), '') IS NOT NULL THEN ' — ' || left(btrim(p_resolution_notes), 200) ELSE '' END),
      jsonb_build_object('status', p_status, 'case_number', v_case_num)
    );

    PERFORM public.cs_evaluate_business_lifecycle(v_target, false, 'escalation_updated');
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.customer_service_complete_follow_up(
  p_follow_up_id uuid,
  p_outcome text,
  p_notes text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  a public.customer_service_assignments;
  v_target uuid;
  v_reason text;
  v_rep_name text;
BEGIN
  a := public._cs_my_assignment();
  IF a.id IS NULL AND NOT public.is_admin() THEN RAISE EXCEPTION 'CUSTOMER_SERVICE_REQUIRED'; END IF;

  UPDATE public.customer_service_follow_ups
     SET status = 'completed',
         completed_at = now(),
         outcome = p_outcome,
         notes = nullif(btrim(p_notes), '')
   WHERE id = p_follow_up_id AND (agent_user_id = a.agent_user_id OR public.is_admin())
  RETURNING target_user_id, reason INTO v_target, v_reason;

  IF v_target IS NULL THEN RAISE EXCEPTION 'FOLLOW_UP_NOT_FOUND'; END IF;

  SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name, 'CS Rep')
    INTO v_rep_name FROM public.profiles WHERE id = auth.uid();

  INSERT INTO public.cs_interaction_entries (
    target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome,
    follow_up_id, summary, details
  ) VALUES (
    v_target, auth.uid(), v_rep_name, 'customer_interaction', 'whatsapp_chat',
    CASE WHEN p_outcome IN ('attempted', 'reached', 'no_answer', 'callback_scheduled', 'resolved', 'declined', 'wrong_number')
         THEN p_outcome ELSE 'resolved' END,
    p_follow_up_id,
    format('Completed scheduled follow-up (%s): %s%s', p_outcome, coalesce(v_reason, ''), CASE WHEN nullif(btrim(p_notes), '') IS NOT NULL THEN ' — ' || btrim(p_notes) ELSE '' END),
    jsonb_build_object('follow_up_outcome', p_outcome)
  );

  UPDATE public.customer_service_workflow_states
     SET next_follow_up_at = (
           SELECT min(fu.scheduled_at) FROM public.customer_service_follow_ups fu
            WHERE fu.target_user_id = v_target AND fu.status = 'pending'
         ),
         attention_last_action_at = now(),
         attention_is_unread = false,
         updated_at = now()
   WHERE business_owner_id = v_target;

  PERFORM public.cs_evaluate_business_lifecycle(v_target, false, 'follow_up_completed');
END;
$$;

-- ============================================================================
-- 9. ADMIN / FOUNDER COMMAND CENTER RPCS
-- ============================================================================
DROP FUNCTION IF EXISTS public.admin_list_customer_service_assignments();
CREATE OR REPLACE FUNCTION public.admin_list_customer_service_assignments()
RETURNS TABLE(
  agent_user_id uuid,
  display_name text,
  cs_display_name text,
  email text,
  is_enabled boolean,
  assignment_role text,
  country_codes text[],
  region_ids uuid[],
  city_ids uuid[],
  locality_ids uuid[],
  region_names text[],
  city_names text[],
  locality_names text[],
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
  assigned_businesses_count bigint,
  overdue_attention_count bigint,
  last_activity_at timestamptz
)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  RETURN QUERY
  SELECT
    a.agent_user_id,
    p.display_name,
    p.customer_service_display_name,
    u.email::text,
    a.is_enabled,
    a.assignment_role,
    a.country_codes,
    a.region_ids,
    a.city_ids,
    a.locality_ids,
    ARRAY(SELECT g.name FROM public.regions g WHERE g.id = ANY (a.region_ids) ORDER BY g.name),
    ARRAY(SELECT ci.name FROM public.cities ci WHERE ci.id = ANY (a.city_ids) ORDER BY ci.name),
    ARRAY(SELECT gl.name FROM public.geo_localities gl WHERE gl.id = ANY (a.locality_ids) ORDER BY gl.name),
    a.note,
    a.updated_at,
    a.created_at,
    (SELECT count(*) FROM public.cs_interaction_entries ie WHERE ie.actor_user_id = a.agent_user_id AND ie.entry_type = 'customer_interaction'),
    (SELECT count(*) FROM public.cs_interaction_entries ie WHERE ie.actor_user_id = a.agent_user_id AND ie.entry_type = 'customer_interaction' AND ie.created_at > now() - interval '30 days'),
    (SELECT count(*) FROM public.customer_service_inspections i WHERE i.agent_user_id = a.agent_user_id),
    (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.assigned_agent_id = a.agent_user_id AND wf.lifecycle_stage IN ('wallet_promo', 'visibility_promo', 'growth_retention')),
    (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.assigned_agent_id = a.agent_user_id AND wf.lifecycle_stage IN ('visibility_promo', 'growth_retention')),
    (SELECT count(*) FROM public.customer_service_escalations e WHERE e.agent_user_id = a.agent_user_id AND e.status IN ('open', 'under_review', 'assigned', 'awaiting_info')),
    (SELECT count(*) FROM public.customer_service_follow_ups f WHERE f.agent_user_id = a.agent_user_id AND f.status = 'pending' AND f.scheduled_at < now()),
    (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.assigned_agent_id = a.agent_user_id AND wf.subject_kind <> 'customer'),
    (SELECT count(*) FROM public.customer_service_workflow_states wf WHERE wf.assigned_agent_id = a.agent_user_id AND wf.subject_kind <> 'customer' AND wf.attention_state = 'overdue'),
    (SELECT greatest(
      (SELECT max(ie.created_at) FROM public.cs_interaction_entries ie WHERE ie.actor_user_id = a.agent_user_id),
      (SELECT max(l.created_at) FROM public.customer_service_contact_logs l WHERE l.agent_user_id = a.agent_user_id)
    ))
  FROM public.customer_service_assignments a
  JOIN public.profiles p ON p.id = a.agent_user_id
  LEFT JOIN auth.users u ON u.id = a.agent_user_id
  ORDER BY a.is_enabled DESC, a.assignment_role DESC, a.updated_at DESC;
END;
$$;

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

CREATE OR REPLACE FUNCTION public.admin_cs_get_lifecycle_config()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cfg record;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;

  SELECT * INTO v_cfg FROM public.cs_lifecycle_settings WHERE is_active = true ORDER BY version DESC LIMIT 1;

  RETURN jsonb_build_object(
    'settings_version', v_cfg.version,
    'config', v_cfg.config,
    'updated_reason', v_cfg.updated_reason,
    'updated_at', v_cfg.created_at,
    'stages', (SELECT coalesce(jsonb_agg(to_jsonb(st) ORDER BY st.sort_order), '[]'::jsonb) FROM public.cs_lifecycle_stages st),
    'groups', (SELECT coalesce(jsonb_agg(to_jsonb(gr) ORDER BY gr.stage_key, gr.sort_order), '[]'::jsonb) FROM public.cs_lifecycle_groups gr),
    'niches', (SELECT coalesce(jsonb_agg(jsonb_build_object('id', n.id, 'name', n.name, 'mode', n.mode::text) ORDER BY n.mode, n.sort_order, n.name), '[]'::jsonb) FROM public.niches n WHERE n.is_active = true),
    'audit_logs', (
      SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', al.id,
        'settings_version', al.settings_version,
        'change_type', al.change_type,
        'actor_name', coalesce(p.display_name, 'System'),
        'reason', al.reason,
        'previous_snapshot', al.previous_snapshot,
        'new_snapshot', al.new_snapshot,
        'created_at', al.created_at
      ) ORDER BY al.created_at DESC), '[]'::jsonb)
      FROM (SELECT * FROM public.cs_config_audit_logs ORDER BY created_at DESC LIMIT 20) al
      LEFT JOIN public.profiles p ON p.id = al.actor_user_id
    )
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cs_preview_config_impact(p_proposed_config jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_min_p int := coalesce((p_proposed_config->'product_activation'->>'min_qualifying_products')::int, 2);
  v_min_s int := coalesce((p_proposed_config->'product_activation'->>'min_qualifying_services')::int, 1);
  v_target_p int := coalesce((p_proposed_config->'catalogue_growth'->>'default_product_target')::int, 12);
  v_target_s int := coalesce((p_proposed_config->'catalogue_growth'->>'default_service_target')::int, 3);
  v_due_soon int := coalesce((p_proposed_config->'attention'->>'due_soon_day')::int, 5);
  v_overdue int := coalesce((p_proposed_config->'attention'->>'overdue_day')::int, 7);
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
      (public._cs_evaluate_account_state(wf.business_owner_id, p_proposed_config))->>'lifecycle_stage' AS projected_stage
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
    )), '[]'::jsonb) FROM (SELECT * FROM sim WHERE current_stage IS DISTINCT FROM projected_stage LIMIT 15) mv)
  INTO v_current, v_projected, v_changes, v_samples;

  RETURN jsonb_build_object(
    'current_counts', coalesce(v_current, '{}'::jsonb),
    'projected_counts', coalesce(v_projected, '{}'::jsonb),
    'changes_count', v_changes,
    'sample_moves', v_samples
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cs_save_lifecycle_config(
  p_config jsonb,
  p_stages jsonb DEFAULT NULL,
  p_groups jsonb DEFAULT NULL,
  p_reason text DEFAULT 'Command Center lifecycle update'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_prev_cfg jsonb := public._cs_active_config();
  v_prev_ver int;
  v_next_ver int;
  v_min_p int := coalesce((p_config->'product_activation'->>'min_qualifying_products')::int, 2);
  v_min_s int := coalesce((p_config->'product_activation'->>'min_qualifying_services')::int, 1);
  v_target_p int := coalesce((p_config->'catalogue_growth'->>'default_product_target')::int, 12);
  v_target_s int := coalesce((p_config->'catalogue_growth'->>'default_service_target')::int, 3);
  v_due_soon int := coalesce((p_config->'attention'->>'due_soon_day')::int, 5);
  v_overdue int := coalesce((p_config->'attention'->>'overdue_day')::int, 7);
  v_item jsonb;
  v_reeval jsonb;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF v_min_p < 1 OR v_min_s < 1 THEN RAISE EXCEPTION 'INVALID_CONFIG: Activation minimums must be >= 1.'; END IF;
  IF v_target_p < v_min_p OR v_target_s < v_min_s THEN RAISE EXCEPTION 'INVALID_CONFIG: Catalogue target must be >= activation minimum.'; END IF;
  IF v_due_soon < 1 OR v_overdue <= v_due_soon THEN RAISE EXCEPTION 'INVALID_CONFIG: Overdue day must exceed warning day.'; END IF;

  SELECT coalesce(max(version), 0) INTO v_prev_ver FROM public.cs_lifecycle_settings;
  v_next_ver := v_prev_ver + 1;

  UPDATE public.cs_lifecycle_settings SET is_active = false WHERE is_active = true;

  INSERT INTO public.cs_lifecycle_settings (version, is_active, config, updated_reason, created_by)
  VALUES (v_next_ver, true, p_config, coalesce(nullif(btrim(p_reason), ''), 'Command Center update'), auth.uid());

  IF p_stages IS NOT NULL AND jsonb_typeof(p_stages) = 'array' THEN
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_stages)
    LOOP
      UPDATE public.cs_lifecycle_stages
         SET display_label = coalesce(nullif(btrim(v_item->>'display_label'), ''), display_label),
             description = coalesce(v_item->>'description', description),
             sort_order = coalesce((v_item->>'sort_order')::int, sort_order),
             is_visible = coalesce((v_item->>'is_visible')::boolean, is_visible),
             updated_at = now(),
             updated_by = auth.uid()
       WHERE key = v_item->>'key';
    END LOOP;
  END IF;

  IF p_groups IS NOT NULL AND jsonb_typeof(p_groups) = 'array' THEN
    FOR v_item IN SELECT * FROM jsonb_array_elements(p_groups)
    LOOP
      UPDATE public.cs_lifecycle_groups
         SET display_label = coalesce(nullif(btrim(v_item->>'display_label'), ''), display_label),
             description = coalesce(v_item->>'description', description),
             sort_order = coalesce((v_item->>'sort_order')::int, sort_order),
             is_active = coalesce((v_item->>'is_active')::boolean, is_active),
             updated_at = now(),
             updated_by = auth.uid()
       WHERE stage_key = v_item->>'stage_key' AND group_key = v_item->>'group_key';
    END LOOP;
  END IF;

  INSERT INTO public.cs_config_audit_logs (
    settings_version, change_type, actor_user_id, reason, previous_snapshot, new_snapshot
  ) VALUES (
    v_next_ver, 'settings_update', auth.uid(),
    coalesce(nullif(btrim(p_reason), ''), 'Command Center update'),
    coalesce(v_prev_cfg, '{}'::jsonb),
    p_config
  );

  v_reeval := public.cs_evaluate_all_businesses(false, 'config_v' || v_next_ver::text);

  RETURN jsonb_build_object('settings_version', v_next_ver, 'reevaluated', v_reeval);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cs_rollback_lifecycle_config(
  p_audit_id uuid,
  p_reason text DEFAULT 'Configuration rollback'
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth, pg_temp
AS $$
DECLARE
  v_audit record;
  v_cur_cfg jsonb := public._cs_active_config();
  v_target_cfg jsonb;
  v_next_ver int;
  v_reeval jsonb;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  SELECT * INTO v_audit FROM public.cs_config_audit_logs WHERE id = p_audit_id;
  IF v_audit.id IS NULL THEN RAISE EXCEPTION 'AUDIT_RECORD_NOT_FOUND'; END IF;

  v_target_cfg := CASE WHEN v_audit.previous_snapshot = '{}'::jsonb THEN v_audit.new_snapshot ELSE v_audit.previous_snapshot END;
  IF v_target_cfg IS NULL OR v_target_cfg = '{}'::jsonb THEN
    RAISE EXCEPTION 'NO_ROLLBACK_SNAPSHOT_AVAILABLE';
  END IF;

  SELECT coalesce(max(version), 0) + 1 INTO v_next_ver FROM public.cs_lifecycle_settings;
  UPDATE public.cs_lifecycle_settings SET is_active = false WHERE is_active = true;

  INSERT INTO public.cs_lifecycle_settings (version, is_active, config, updated_reason, created_by)
  VALUES (v_next_ver, true, v_target_cfg, coalesce(nullif(btrim(p_reason), ''), 'Rollback to prior snapshot'), auth.uid());

  INSERT INTO public.cs_config_audit_logs (
    settings_version, change_type, actor_user_id, reason, previous_snapshot, new_snapshot
  ) VALUES (
    v_next_ver, 'rollback', auth.uid(),
    coalesce(nullif(btrim(p_reason), ''), format('Rollback from audit entry %s', p_audit_id)),
    v_cur_cfg, v_target_cfg
  );

  v_reeval := public.cs_evaluate_all_businesses(false, 'rollback_v' || v_next_ver::text);
  RETURN jsonb_build_object('settings_version', v_next_ver, 'reevaluated', v_reeval);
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
    'protected_reason', wf.protected_reason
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

CREATE OR REPLACE FUNCTION public.admin_cs_reassign_customer(
  p_target_user_id uuid,
  p_agent_user_id uuid,
  p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_admin_name text;
  v_agent_name text;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF p_agent_user_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.customer_service_assignments a
    WHERE a.agent_user_id = p_agent_user_id AND a.is_enabled = true AND a.revoked_at IS NULL
  ) THEN
    RAISE EXCEPTION 'ACTIVE_AGENT_REQUIRED';
  END IF;

  SELECT coalesce(display_name, 'Admin') INTO v_admin_name FROM public.profiles WHERE id = auth.uid();
  IF p_agent_user_id IS NOT NULL THEN
    SELECT coalesce(nullif(btrim(customer_service_display_name), ''), display_name) INTO v_agent_name FROM public.profiles WHERE id = p_agent_user_id;
  END IF;

  UPDATE public.customer_service_workflow_states
     SET assigned_agent_id = p_agent_user_id, updated_at = now()
   WHERE business_owner_id = p_target_user_id;

  INSERT INTO public.cs_interaction_entries (
    target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome, summary, details
  ) VALUES (
    p_target_user_id, auth.uid(), v_admin_name, 'admin_action', 'system', 'logged',
    format('Admin reassigned customer to %s%s', coalesce(v_agent_name, 'Unassigned Queue'), CASE WHEN nullif(btrim(p_reason), '') IS NOT NULL THEN ' (' || btrim(p_reason) || ')' ELSE '' END),
    jsonb_build_object('assigned_agent_id', p_agent_user_id, 'reason', p_reason)
  );
END;
$$;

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
  v_admin_name text;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  SELECT coalesce(display_name, 'Admin') INTO v_admin_name FROM public.profiles WHERE id = auth.uid();

  UPDATE public.customer_service_workflow_states
     SET is_protected = coalesce(p_is_protected, false),
         protected_reason = CASE WHEN coalesce(p_is_protected, false) THEN nullif(btrim(p_reason), '') ELSE NULL END,
         updated_at = now()
   WHERE business_owner_id = p_target_user_id;

  INSERT INTO public.cs_interaction_entries (
    target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome, summary, details
  ) VALUES (
    p_target_user_id, auth.uid(), v_admin_name, 'admin_action', 'system', 'logged',
    CASE WHEN p_is_protected THEN format('Account marked Protected%s', CASE WHEN nullif(btrim(p_reason), '') IS NOT NULL THEN ': ' || btrim(p_reason) ELSE '' END)
         ELSE 'Removed Protected account lock' END,
    jsonb_build_object('is_protected', p_is_protected, 'reason', p_reason)
  );

  PERFORM public.cs_evaluate_business_lifecycle(p_target_user_id, false, 'protection_changed');
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_cs_save_guide(
  p_id uuid DEFAULT NULL,
  p_slug text DEFAULT NULL,
  p_category text DEFAULT 'workflow',
  p_title text DEFAULT '',
  p_summary text DEFAULT '',
  p_content_md text DEFAULT '',
  p_sort_order integer DEFAULT 10,
  p_is_published boolean DEFAULT true
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_id uuid;
  v_slug text := coalesce(nullif(btrim(p_slug), ''), regexp_replace(lower(btrim(p_title)), '[^a-z0-9]+', '-', 'g'));
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  IF btrim(coalesce(p_title, '')) = '' OR btrim(coalesce(p_content_md, '')) = '' THEN
    RAISE EXCEPTION 'GUIDE_TITLE_AND_BODY_REQUIRED';
  END IF;

  IF p_id IS NOT NULL THEN
    UPDATE public.cs_internal_guides
       SET category = coalesce(nullif(p_category, ''), category),
           title = btrim(p_title),
           summary = coalesce(btrim(p_summary), ''),
           content_md = p_content_md,
           sort_order = coalesce(p_sort_order, sort_order),
           is_published = coalesce(p_is_published, is_published),
           updated_by = auth.uid(),
           updated_at = now()
     WHERE id = p_id
    RETURNING id INTO v_id;
  ELSE
    INSERT INTO public.cs_internal_guides (slug, category, title, summary, content_md, sort_order, is_published, updated_by)
    VALUES (v_slug, coalesce(nullif(p_category, ''), 'workflow'), btrim(p_title), coalesce(btrim(p_summary), ''), p_content_md, coalesce(p_sort_order, 10), coalesce(p_is_published, true), auth.uid())
    ON CONFLICT (slug) DO UPDATE SET
      category = EXCLUDED.category,
      title = EXCLUDED.title,
      summary = EXCLUDED.summary,
      content_md = EXCLUDED.content_md,
      sort_order = EXCLUDED.sort_order,
      is_published = EXCLUDED.is_published,
      updated_by = auth.uid(),
      updated_at = now()
    RETURNING id INTO v_id;
  END IF;

  RETURN v_id;
END;
$$;

-- Updated QC Review RPC honoring Coin Economy & Lifecycle instead of obsolete 3-product/subscription checks
CREATE OR REPLACE FUNCTION public.admin_cs_qc_review_v2(
  p_target uuid,
  p_agent uuid DEFAULT NULL,
  p_rating integer DEFAULT 5,
  p_is_genuine boolean DEFAULT true,
  p_is_contact_correct boolean DEFAULT true,
  p_is_setup_verified boolean DEFAULT true,
  p_is_stage_accurate boolean DEFAULT true,
  p_is_coin_info_accurate boolean DEFAULT true,
  p_notes text DEFAULT '',
  p_corrective_action text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_id uuid;
  v_admin_name text;
BEGIN
  IF NOT public.is_admin() THEN RAISE EXCEPTION 'ADMIN_REQUIRED'; END IF;
  SELECT coalesce(display_name, 'Admin') INTO v_admin_name FROM public.profiles WHERE id = auth.uid();

  INSERT INTO public.customer_service_qc_reviews (
    reviewed_by, target_user_id, agent_user_id, inspection_id, rating,
    is_genuine_business, is_correct_contact, is_showroom_inspected,
    is_three_product_rule_met, is_accurate_plan_info, is_subscription_status_correct,
    review_notes, corrective_action_required
  ) VALUES (
    auth.uid(), p_target, p_agent, NULL, least(greatest(coalesce(p_rating, 5), 1), 5),
    coalesce(p_is_genuine, true), coalesce(p_is_contact_correct, true), coalesce(p_is_setup_verified, true),
    coalesce(p_is_stage_accurate, true), coalesce(p_is_coin_info_accurate, true), true,
    btrim(coalesce(p_notes, '')), nullif(btrim(p_corrective_action), '')
  ) RETURNING id INTO v_id;

  INSERT INTO public.cs_interaction_entries (
    target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome, summary, details
  ) VALUES (
    p_target, auth.uid(), v_admin_name, 'admin_action', 'system', 'logged',
    format('QC Review logged (%s/5): %s', coalesce(p_rating, 5), left(coalesce(nullif(btrim(p_notes), ''), 'Reviewed interaction quality'), 200)),
    jsonb_build_object('qc_review_id', v_id, 'rating', p_rating, 'corrective_action', p_corrective_action)
  );

  RETURN v_id;
END;
$$;

-- ============================================================================
-- 10. IDEMPOTENT BACKFILL OF ALL HISTORICAL CS DATA & ACCOUNTS
-- ============================================================================
-- 10a. Ensure every existing profile has a workflow_states row before seeding historical contact/feedback timestamps
INSERT INTO public.customer_service_workflow_states (business_owner_id, cs_status, updated_at)
SELECT p.id, 'new_registration', now()
  FROM public.profiles p
ON CONFLICT (business_owner_id) DO NOTHING;

-- 10b. Seed attention baseline timestamps from actual historical outreach
UPDATE public.customer_service_workflow_states wf
   SET last_contact_at = lc.created_at,
       last_contact_outcome = lc.outcome,
       last_contact_channel = lc.channel,
       last_contact_by = lc.agent_user_id,
       attention_last_action_at = coalesce(wf.attention_last_action_at, lc.created_at),
       customer_opted_out = wf.customer_opted_out OR wf.do_not_contact OR wf.cs_status = 'do_not_contact' OR lc.outcome = 'declined'
  FROM (
    SELECT DISTINCT ON (target_user_id) target_user_id, created_at, outcome, channel, agent_user_id
    FROM public.customer_service_contact_logs
    ORDER BY target_user_id, created_at DESC
  ) lc
 WHERE wf.business_owner_id = lc.target_user_id;

UPDATE public.customer_service_workflow_states wf
   SET last_feedback_at = fb.created_at,
       last_feedback_category = fb.category,
       last_feedback_summary = left(fb.feedback_text, 300),
       attention_last_action_at = greatest(wf.attention_last_action_at, fb.created_at)
  FROM (
    SELECT DISTINCT ON (target_user_id) target_user_id, created_at, category, feedback_text
    FROM public.customer_service_feedback
    ORDER BY target_user_id, created_at DESC
  ) fb
 WHERE wf.business_owner_id = fb.target_user_id;

-- 10b. Backfill immutable cs_interaction_entries cleanly from all historical CS records
INSERT INTO public.cs_interaction_entries (
  target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome,
  summary, details, created_at
)
SELECT
  cl.target_user_id,
  cl.agent_user_id,
  coalesce(nullif(btrim(p.customer_service_display_name), ''), p.display_name, 'CS Rep'),
  'customer_interaction',
  CASE WHEN cl.channel IN ('whatsapp_chat', 'whatsapp_call', 'phone_call', 'email') THEN cl.channel ELSE 'whatsapp_chat' END,
  CASE cl.outcome
    WHEN 'follow_up' THEN 'callback_scheduled'
    ELSE cl.outcome
  END,
  coalesce(nullif(btrim(cl.customer_response), ''), nullif(btrim(cl.note), ''), format('Logged %s contact (%s)', replace(cl.channel, '_', ' '), cl.outcome)),
  jsonb_strip_nulls(jsonb_build_object(
    'legacy_contact_log_id', cl.id,
    'template_key', cl.template_key,
    'note', cl.note,
    'customer_response', cl.customer_response,
    'questions_raised', cl.questions_raised
  )),
  cl.created_at
FROM public.customer_service_contact_logs cl
LEFT JOIN public.profiles p ON p.id = cl.agent_user_id
WHERE cl.target_user_id IS NOT NULL
  AND EXISTS (SELECT 1 FROM public.profiles tg WHERE tg.id = cl.target_user_id)
  AND NOT EXISTS (
    SELECT 1 FROM public.cs_interaction_entries ie WHERE ie.details->>'legacy_contact_log_id' = cl.id::text
  );

INSERT INTO public.cs_interaction_entries (
  target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome,
  feedback_category, summary, details, created_at
)
SELECT
  fb.target_user_id,
  fb.agent_user_id,
  coalesce(nullif(btrim(p.customer_service_display_name), ''), p.display_name, 'CS Rep'),
  'customer_feedback',
  'internal',
  'logged',
  fb.category,
  left(fb.feedback_text, 1900),
  jsonb_strip_nulls(jsonb_build_object(
    'legacy_feedback_id', fb.id,
    'plan_objection_details', fb.plan_objection_details
  )),
  fb.created_at
FROM public.customer_service_feedback fb
LEFT JOIN public.profiles p ON p.id = fb.agent_user_id
WHERE fb.target_user_id IS NOT NULL
  AND EXISTS (SELECT 1 FROM public.profiles tg WHERE tg.id = fb.target_user_id)
  AND NOT EXISTS (
    SELECT 1 FROM public.cs_interaction_entries ie WHERE ie.details->>'legacy_feedback_id' = fb.id::text
  );

INSERT INTO public.cs_interaction_entries (
  target_user_id, actor_user_id, actor_display_name, entry_type, channel, outcome,
  summary, details, created_at
)
SELECT
  insp.business_owner_id,
  insp.agent_user_id,
  coalesce(nullif(btrim(p.customer_service_display_name), ''), p.display_name, 'CS Rep'),
  'internal_observation',
  'internal',
  'logged',
  format('Showroom inspection (%s%% complete — %s): %s', insp.completion_percentage, insp.outcome, coalesce(nullif(btrim(insp.notes), ''), array_to_string(insp.deficiencies, ', '), 'Recorded snapshot')),
  jsonb_build_object('legacy_inspection_id', insp.id, 'deficiencies', insp.deficiencies, 'completion_percentage', insp.completion_percentage),
  insp.created_at
FROM public.customer_service_inspections insp
LEFT JOIN public.profiles p ON p.id = insp.agent_user_id
WHERE EXISTS (SELECT 1 FROM public.profiles tg WHERE tg.id = insp.business_owner_id)
  AND NOT EXISTS (
    SELECT 1 FROM public.cs_interaction_entries ie WHERE ie.details->>'legacy_inspection_id' = insp.id::text
  );

-- 10c. Evaluate all existing marketplace profiles cleanly (no notification flood during backfill)
SELECT public.cs_evaluate_all_businesses(false, 'initial_backfill');

-- ============================================================================
-- 11. SCHEDULE ATTENTION DEADLINE WORKER IN PG_CRON (EVERY 15 MINUTES)
-- ============================================================================
DO $$
DECLARE
  v_job_id bigint;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    SELECT jobid INTO v_job_id FROM cron.job WHERE jobname = 'zitro-cs-attention-worker' LIMIT 1;
    IF v_job_id IS NOT NULL THEN
      PERFORM cron.unschedule(v_job_id);
    END IF;
    PERFORM cron.schedule(
      'zitro-cs-attention-worker',
      '*/15 * * * *',
      'SELECT public.run_customer_service_attention_worker();'
    );
  END IF;
END $$;

-- ============================================================================
-- 12. EXPLICIT PRIVILEGE HARDENING (LEAST-PRIVILEGE GRANTS)
-- ============================================================================
GRANT SELECT ON
  public.cs_lifecycle_stages,
  public.cs_lifecycle_groups,
  public.cs_lifecycle_settings,
  public.cs_config_audit_logs,
  public.cs_internal_guides,
  public.cs_stage_history,
  public.cs_interaction_entries
TO authenticated;

-- Restrict internal engine & cron batch functions to service_role/postgres only
REVOKE ALL ON FUNCTION
  public._cs_active_config(),
  public._cs_account_location_v2(uuid),
  public._cs_in_scope_v2(public.customer_service_assignments, text, uuid, uuid, uuid),
  public._cs_territories_overlap(text, text[], uuid[], uuid[], uuid[], text, text[], uuid[], uuid[], uuid[]),
  public._cs_resolve_operational_owner(text, uuid, uuid, uuid),
  public._cs_evaluate_account_state(uuid, jsonb),
  public.cs_evaluate_business_lifecycle(uuid, boolean, text),
  public.cs_evaluate_all_businesses(boolean, text),
  public.run_customer_service_attention_worker()
FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION
  public._cs_active_config(),
  public._cs_account_location_v2(uuid),
  public._cs_in_scope_v2(public.customer_service_assignments, text, uuid, uuid, uuid),
  public._cs_territories_overlap(text, text[], uuid[], uuid[], uuid[], text, text[], uuid[], uuid[], uuid[]),
  public._cs_resolve_operational_owner(text, uuid, uuid, uuid),
  public._cs_evaluate_account_state(uuid, jsonb),
  public.cs_evaluate_business_lifecycle(uuid, boolean, text),
  public.cs_evaluate_all_businesses(boolean, text),
  public.run_customer_service_attention_worker()
TO postgres, service_role;

-- Grant CS rep & Admin Command Center RPCs strictly to authenticated + service_role (never anon)
REVOKE ALL ON FUNCTION
  public.admin_preview_cs_territory_conflicts(uuid, text, text[], uuid[], uuid[], uuid[]),
  public.admin_save_customer_service_representative_v2(uuid, text, text, text[], uuid[], uuid[], uuid[], text),
  public.admin_save_customer_service_representative(uuid, text, text[], uuid[], uuid[], text),
  public.admin_set_customer_service_assignment(uuid, text[], uuid[], uuid[], text),
  public.admin_list_customer_service_assignments(),
  public.admin_customer_service_resolve_escalation(uuid, text, uuid, text),
  public.admin_cs_command_center_overview(timestamptz),
  public.admin_cs_get_lifecycle_config(),
  public.admin_cs_preview_config_impact(jsonb),
  public.admin_cs_save_lifecycle_config(jsonb, jsonb, jsonb, text),
  public.admin_cs_rollback_lifecycle_config(uuid, text),
  public.admin_cs_intelligence_report(integer),
  public.admin_cs_reassign_customer(uuid, uuid, text),
  public.admin_cs_set_protection(uuid, boolean, text),
  public.admin_cs_save_guide(uuid, text, text, text, text, text, integer, boolean),
  public.admin_cs_qc_review_v2(uuid, uuid, integer, boolean, boolean, boolean, boolean, boolean, text, text),
  public.cs_geo_reference_options(text, uuid, uuid),
  public.cs_stage_workspace_summary(),
  public.cs_stage_directory(text, text, text, text, boolean, text, integer, integer, boolean),
  public.cs_customer_profile_dossier(uuid),
  public.customer_service_mark_opened(uuid),
  public.customer_service_log_contact_launch(uuid, text),
  public.customer_service_record_interaction(uuid, text, text, text, text, text, text, timestamptz, text, boolean, uuid, boolean),
  public.customer_service_get_guides(),
  public.customer_service_support_cases_list(text),
  public.customer_service_update_support_case(uuid, text, text),
  public.customer_service_raise_escalation(uuid, text, text, text, text, text, text[]),
  public.customer_service_complete_follow_up(uuid, text, text)
FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION
  public.admin_preview_cs_territory_conflicts(uuid, text, text[], uuid[], uuid[], uuid[]),
  public.admin_save_customer_service_representative_v2(uuid, text, text, text[], uuid[], uuid[], uuid[], text),
  public.admin_save_customer_service_representative(uuid, text, text[], uuid[], uuid[], text),
  public.admin_set_customer_service_assignment(uuid, text[], uuid[], uuid[], text),
  public.admin_list_customer_service_assignments(),
  public.admin_customer_service_resolve_escalation(uuid, text, uuid, text),
  public.admin_cs_command_center_overview(timestamptz),
  public.admin_cs_get_lifecycle_config(),
  public.admin_cs_preview_config_impact(jsonb),
  public.admin_cs_save_lifecycle_config(jsonb, jsonb, jsonb, text),
  public.admin_cs_rollback_lifecycle_config(uuid, text),
  public.admin_cs_intelligence_report(integer),
  public.admin_cs_reassign_customer(uuid, uuid, text),
  public.admin_cs_set_protection(uuid, boolean, text),
  public.admin_cs_save_guide(uuid, text, text, text, text, text, integer, boolean),
  public.admin_cs_qc_review_v2(uuid, uuid, integer, boolean, boolean, boolean, boolean, boolean, text, text),
  public.cs_geo_reference_options(text, uuid, uuid),
  public.cs_stage_workspace_summary(),
  public.cs_stage_directory(text, text, text, text, boolean, text, integer, integer, boolean),
  public.cs_customer_profile_dossier(uuid),
  public.customer_service_mark_opened(uuid),
  public.customer_service_log_contact_launch(uuid, text),
  public.customer_service_record_interaction(uuid, text, text, text, text, text, text, timestamptz, text, boolean, uuid, boolean),
  public.customer_service_get_guides(),
  public.customer_service_support_cases_list(text),
  public.customer_service_update_support_case(uuid, text, text),
  public.customer_service_raise_escalation(uuid, text, text, text, text, text, text[]),
  public.customer_service_complete_follow_up(uuid, text, text)
TO authenticated, service_role;

COMMIT;
