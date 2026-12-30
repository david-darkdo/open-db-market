import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';

// ============================================================================
// TYPES — 6-STAGE CUSTOMER LIFECYCLE, ATTENTION ENGINE & COMMAND CENTER
// ============================================================================

export type LifecycleStageKey =
  | 'business_setup'
  | 'product_activation'
  | 'wallet_promo'
  | 'catalogue_growth'
  | 'visibility_promo'
  | 'growth_retention';

export type SubjectKind = 'product_merchant' | 'service_provider' | 'customer';

export type AttentionState =
  | 'on_track'
  | 'due_soon'
  | 'overdue'
  | 'escalated'
  | 'opted_out'
  | 'completed'
  | 'do_not_touch';

export type AssignmentRole = 'operational' | 'national_oversight';

export type TimelineEntryType =
  | 'customer_interaction'
  | 'customer_feedback'
  | 'internal_observation'
  | 'system_activity'
  | 'admin_action';

export type InteractionChannel =
  | 'whatsapp_chat'
  | 'whatsapp_call'
  | 'phone_call'
  | 'in_app'
  | 'email';

export type InteractionOutcome =
  | 'attempted'
  | 'reached'
  | 'no_answer'
  | 'callback_scheduled'
  | 'resolved'
  | 'declined'
  | 'wrong_number'
  | 'logged';

export interface CsIdentity {
  agent_user_id?: string | null;
  is_agent: boolean;
  is_admin?: boolean;
  is_owner?: boolean;
  cs_display_name?: string | null;
  assignment_role?: AssignmentRole;
  country_codes: string[];
  region_ids?: string[];
  region_names: string[];
  city_ids?: string[];
  city_names: string[];
  locality_ids?: string[];
  locality_names?: string[];
}

export interface CsGroupSummary {
  group_key: string;
  display_label: string;
  description: string;
  count: number;
}

export interface CsStageSummary {
  key: LifecycleStageKey;
  display_label: string;
  description: string;
  sort_order: number;
  is_visible: boolean;
  total_count: number;
  overdue_count: number;
  due_soon_count: number;
  unread_count: number;
  escalated_count: number;
  groups: CsGroupSummary[];
}

export interface CsWorkspaceSummary {
  identity: CsIdentity;
  stages: CsStageSummary[];
  support_groups: CsGroupSummary[];
  counters: {
    follow_ups_due_today: number;
    follow_ups_overdue: number;
    follow_ups_upcoming: number;
    open_escalations: number;
    open_support_cases: number;
    unread_total: number;
    due_soon_total: number;
    overdue_total: number;
    do_not_touch_total?: number;
    my_assigned_total: number;
  };
  overview: {
    interactions_7d: number;
    interactions_30d: number;
    reached_30d: number;
    feedback_30d: number;
    completed_follow_ups_30d: number;
    in_scope_businesses: number;
    on_track_count: number;
  };
  settings_attention: {
    default_interval_days: number;
    due_soon_day: number;
    overdue_day: number;
    due_soon_hours?: number;
    notification_cooldown_hours?: number;
    use_stage_specific_intervals?: boolean;
    stage_intervals?: Record<string, number>;
    include_non_sellers_in_stage_queues?: boolean;
  };
}

export interface CsActiveAuthorisation {
  id: string;
  allowed_channels: InteractionChannel[];
  is_single_use: boolean;
  status: 'active' | 'launched' | 'used' | 'revoked' | 'expired';
  reason: string;
  expires_at: string;
  launched_at?: string | null;
  launched_channel?: string | null;
}

export interface CsContactAuthorisationRow {
  id: string;
  target_user_id?: string;
  target_label?: string;
  agent_user_id: string;
  agent_name: string | null;
  granted_by_name: string | null;
  reason: string;
  allowed_channels: InteractionChannel[];
  is_single_use: boolean;
  status: 'active' | 'launched' | 'used' | 'revoked' | 'expired';
  expires_at: string;
  launched_at: string | null;
  used_at: string | null;
  revoked_at: string | null;
  created_at: string;
}

export interface CsProtectionAuditLogRow {
  id: string;
  target_user_id?: string;
  target_label?: string;
  action_type:
    | 'marked_do_not_touch'
    | 'unmarked_do_not_touch'
    | 'authorisation_granted'
    | 'authorisation_revoked'
    | 'authorised_contact_launched'
    | 'authorised_interaction_recorded';
  actor_name: string;
  agent_user_id?: string | null;
  agent_name?: string | null;
  reason: string | null;
  details: Record<string, any>;
  created_at: string;
}

export interface AdminCsDoNotTouchLedger {
  accounts: Array<{
    user_id: string;
    subject_kind: SubjectKind;
    display_name: string | null;
    store_name: string | null;
    email: string | null;
    phone: string | null;
    lifecycle_stage: LifecycleStageKey;
    lifecycle_stage_label: string;
    stage_group: string;
    stage_group_label: string;
    attention_state: AttentionState;
    protected_reason: string | null;
    protected_by: string | null;
    protected_by_name: string | null;
    protected_at: string | null;
    active_authorisations_count: number;
  }>;
  opted_out_accounts: Array<{
    user_id: string;
    store_name: string | null;
    lifecycle_stage: LifecycleStageKey;
    updated_at: string;
  }>;
  authorisations: CsContactAuthorisationRow[];
  audit_logs: CsProtectionAuditLogRow[];
}

export interface CsStageDirectoryItem {
  user_id: string;
  subject_kind: SubjectKind;
  display_name: string;
  store_name: string | null;
  store_slug: string | null;
  email: string | null;
  phone: string | null;
  country_code: string | null;
  region_name: string | null;
  city_name: string | null;
  locality_name: string | null;
  location_label: string | null;
  lifecycle_stage: LifecycleStageKey;
  lifecycle_stage_label: string;
  stage_group: string;
  stage_group_label: string;
  stage_reason: string;
  completed_requirements: string[];
  outstanding_requirements: string[];
  completed_count: number;
  total_req_count: number;
  customer_blocker: string | null;
  zitro_blocker: string | null;
  next_recommended_action: string;
  attention_state: AttentionState;
  attention_is_unread: boolean;
  attention_opened_at: string | null;
  attention_last_action_at: string | null;
  attention_warning_at: string | null;
  attention_due_at: string | null;
  stage_entered_at: string | null;
  last_contact_at: string | null;
  last_contact_outcome: string | null;
  last_contact_channel: string | null;
  last_feedback_category: string | null;
  last_feedback_summary: string | null;
  customer_opted_out: boolean;
  do_not_contact: boolean;
  is_protected: boolean;
  protected_reason?: string | null;
  protected_by?: string | null;
  protected_by_name?: string | null;
  protected_at?: string | null;
  my_active_authorisation?: CsActiveAuthorisation | null;
  has_open_escalation: boolean;
  has_open_support_case: boolean;
  assigned_agent_id: string | null;
  assigned_agent_name: string | null;
  active_count: number;
  sleeping_count: number;
  draft_count: number;
  rejected_count: number;
  wallet_spendable: number;
  has_active_promo: boolean;
  pending_coin_order: boolean;
  clicks_30d: number;
  niche_name: string | null;
  joined_at: string;
  next_follow_up_at: string | null;
  metrics_snapshot: Record<string, any>;
}

export interface CsStageDirectoryResponse {
  items: CsStageDirectoryItem[];
  total_count: number;
  limit: number;
  offset: number;
}

export interface CsTimelineEntry {
  id: string;
  entry_type: TimelineEntryType;
  actor_user_id: string | null;
  actor_display_name: string;
  channel: string | null;
  outcome: string | null;
  feedback_category: string | null;
  lifecycle_stage: string | null;
  stage_group: string | null;
  summary: string;
  details: Record<string, any>;
  follow_up_id: string | null;
  escalation_id: string | null;
  corrects_entry_id: string | null;
  created_at: string;
}

export interface CsCustomerDossier {
  identity: {
    user_id: string;
    subject_kind: SubjectKind;
    display_name: string | null;
    email: string | null;
    phone: string | null;
    whatsapp_e164: string | null;
    call_phone_e164: string | null;
    seller_id: string | null;
    seller_status: string | null;
    is_verified: boolean;
    niche_name: string | null;
    store_name: string | null;
    store_slug: string | null;
    store_bio: string | null;
    country_code: string | null;
    region_name: string | null;
    city_name: string | null;
    locality_name: string | null;
    location_source: string | null;
    assigned_agent_id: string | null;
    assigned_agent_name: string | null;
    marketer_name: string | null;
    acquisition_code: string | null;
    customer_opted_out: boolean;
    is_protected: boolean;
    protected_reason: string | null;
    protected_by?: string | null;
    protected_by_name?: string | null;
    protected_at?: string | null;
    can_manage_do_not_touch?: boolean;
    my_active_authorisation?: CsActiveAuthorisation | null;
    joined_at: string;
  };
  progress: {
    metrics: Record<string, any>;
    account_promo: Record<string, any> | null;
    recent_coin_orders: Array<{
      id: string;
      total_coins: number;
      price_amount: number;
      currency_code: string;
      status: string;
      created_at: string;
    }>;
  };
  situation: {
    lifecycle_stage: LifecycleStageKey;
    stage_label: string;
    stage_group: string;
    stage_group_label: string;
    stage_reason: string;
    completed_requirements: string[];
    outstanding_requirements: string[];
    customer_blocker: string | null;
    zitro_blocker: string | null;
    next_recommended_action: string;
    stage_entered_at: string;
    attention_state: AttentionState;
    attention_is_unread: boolean;
    attention_opened_at: string | null;
    attention_last_action_at: string | null;
    attention_warning_at: string | null;
    attention_due_at: string | null;
    last_evaluated_at: string | null;
  };
  timeline: CsTimelineEntry[];
  follow_ups: Array<{
    id: string;
    scheduled_at: string;
    preferred_time: string | null;
    reason: string;
    stage: string;
    status: string;
    completed_at: string | null;
    outcome: string | null;
    notes: string | null;
    created_at: string;
  }>;
  escalations: Array<{
    id: string;
    case_number: string;
    category: string;
    priority: string;
    status: string;
    title: string;
    description: string;
    transaction_reference: string | null;
    resolution_notes: string | null;
    resolved_at: string | null;
    created_at: string;
  }>;
  support_cases: Array<{
    id: string;
    reference_code: string;
    category: string;
    subject: string | null;
    initial_message: string;
    status: string;
    preferred_contact_method: string;
    created_at: string;
    resolved_at: string | null;
  }>;
  stage_history: Array<{
    id: string;
    from_stage: string | null;
    to_stage: string;
    from_group: string | null;
    to_group: string;
    reason: string;
    trigger_source: string;
    created_at: string;
  }>;
  authorisations?: CsContactAuthorisationRow[];
  protection_audit_logs?: CsProtectionAuditLogRow[];
}

export interface CsInternalGuide {
  id: string;
  slug: string;
  category: string;
  title: string;
  summary: string;
  content_md: string;
  sort_order: number;
  updated_at: string;
}

export interface CsSupportCaseRow {
  id: string;
  reference_code: string;
  user_id: string | null;
  seller_id: string | null;
  requester_role: string;
  contact_name: string | null;
  contact_email: string | null;
  contact_phone: string | null;
  category: string;
  subject: string | null;
  initial_message: string;
  status: string;
  preferred_contact_method: string;
  callback_requested: boolean;
  callback_phone: string | null;
  store_name: string | null;
  store_slug: string | null;
  country_code: string | null;
  created_at: string;
  resolved_at: string | null;
}

export interface CsFollowUpRow {
  id: string;
  target_user_id: string;
  target_name: string | null;
  target_phone: string | null;
  target_store: string | null;
  target_slug: string | null;
  target_location: string | null;
  scheduled_at: string;
  preferred_time: string | null;
  reason: string;
  stage: string;
  status: string;
  created_at: string;
  is_overdue: boolean;
  is_due_today: boolean;
}

export interface CsEscalationRow {
  id: string;
  case_number: string;
  target_user_id: string | null;
  target_name: string | null;
  target_email?: string | null;
  agent_user_id?: string | null;
  agent_name?: string | null;
  category: string;
  priority: string;
  status: string;
  title: string;
  description: string;
  transaction_reference: string | null;
  resolution_notes: string | null;
  resolved_at: string | null;
  created_at: string;
  assigned_to?: string | null;
  assigned_name?: string | null;
}

export interface CsGeoReferenceOptions {
  countries: Array<{ code: string; name: string; currency_code: string }>;
  regions: Array<{ id: string; country_code: string; name: string }>;
  cities: Array<{ id: string; region_id: string; region_name: string; name: string; is_major_hub: boolean }>;
  localities: Array<{ id: string; city_id: string; city_name: string; name: string; locality_type: string }>;
}

export interface AdminCsAssignmentRow {
  agent_user_id: string;
  display_name: string | null;
  cs_display_name: string | null;
  email: string | null;
  is_enabled: boolean;
  assignment_role: AssignmentRole;
  country_codes: string[];
  region_ids: string[];
  city_ids: string[];
  locality_ids: string[];
  region_names: string[];
  city_names: string[];
  locality_names: string[];
  note: string | null;
  updated_at: string;
  created_at: string;
  contacts_total: number;
  contacts_30d: number;
  inspections_count: number;
  showrooms_completed: number;
  conversions_count: number;
  open_escalations: number;
  overdue_follow_ups: number;
  assigned_businesses_count: number;
  overdue_attention_count: number;
  last_activity_at: string | null;
}

export interface AdminCsOverview {
  stages: Array<{
    key: LifecycleStageKey;
    display_label: string;
    sort_order: number;
    count: number;
    overdue: number;
    due_soon: number;
  }>;
  attention: {
    on_track: number;
    due_soon: number;
    overdue: number;
    escalated: number;
    opted_out: number;
    do_not_touch?: number;
    protected_accounts: number;
    unread_alerts: number;
  };
  operations: {
    total_representatives: number;
    active_representatives: number;
    operational_representatives: number;
    oversight_representatives: number;
    total_sellers: number;
    total_customers: number;
    unassigned_sellers: number;
    unlocated_accounts: number;
    pending_follow_ups: number;
    overdue_follow_ups: number;
    open_escalations: number;
    open_support_cases: number;
    interactions_7d: number;
    config_version: number;
    config_updated_at: string;
  };
}

export interface CsLifecycleConfig {
  setup: {
    require_display_name: boolean;
    require_avatar: boolean;
    require_cover: boolean;
    require_bio: boolean;
    require_location: boolean;
    require_phone: boolean;
  };
  product_activation: {
    min_qualifying_products: number;
    min_qualifying_services: number;
    require_published: boolean;
    count_sleeping_toward_readiness: boolean;
    require_media: boolean;
  };
  catalogue_growth: {
    default_product_target: number;
    default_service_target: number;
    niche_targets: Record<string, number>;
  };
  wallet_promo: {
    require_positive_wallet_or_active_promo: boolean;
    min_recommended_wallet_coins: number;
  };
  visibility_promo: {
    low_clicks_threshold_30d: number;
    inactivity_days: number;
  };
  growth_retention: {
    min_active_days_for_retention: number;
    dormancy_check_in_days: number;
  };
  attention: {
    default_interval_days: number;
    due_soon_day: number;
    overdue_day: number;
    due_soon_hours: number;
    notification_cooldown_hours: number;
    use_stage_specific_intervals: boolean;
    stage_intervals: Record<string, number>;
    include_non_sellers_in_stage_queues: boolean;
  };
}

export interface AdminCsLifecycleConfigBundle {
  settings_version: number;
  config: CsLifecycleConfig;
  updated_reason: string;
  updated_at: string;
  stages: Array<{
    key: LifecycleStageKey;
    display_label: string;
    description: string;
    sort_order: number;
    is_visible: boolean;
  }>;
  groups: Array<{
    id: string;
    stage_key: string;
    group_key: string;
    display_label: string;
    description: string;
    sort_order: number;
    is_active: boolean;
  }>;
  niches: Array<{ id: string; name: string; mode: string }>;
  audit_logs: Array<{
    id: string;
    settings_version: number;
    change_type: string;
    actor_name: string;
    reason: string;
    previous_snapshot: Record<string, any>;
    new_snapshot: Record<string, any>;
    created_at: string;
  }>;
}

export interface AdminCsIntelligenceReport {
  window_days: number;
  rep_performance: Array<{
    agent_user_id: string;
    cs_display_name: string;
    assignment_role: AssignmentRole;
    assigned_businesses: number;
    overdue_items: number;
    interactions_period: number;
    reached_period: number;
    feedback_period: number;
    pending_follow_ups: number;
    promo_active_sellers: number;
  }>;
  stage_bottlenecks: Array<{
    stage: LifecycleStageKey;
    stage_label: string;
    total: number;
    avg_days_in_stage: number;
    overdue_count: number;
    top_group: string | null;
  }>;
  feedback_patterns: Array<{ category: string; count: number }>;
  top_blockers: Array<{ blocker: string; affected_sellers: number }>;
  unassigned_sellers: Array<{
    user_id: string;
    store_name: string | null;
    subject_kind: SubjectKind;
    lifecycle_stage: LifecycleStageKey;
    location_label: string;
    attention_state: AttentionState;
  }>;
  protected_and_opted_out: Array<{
    user_id: string;
    store_name: string | null;
    is_protected: boolean;
    customer_opted_out: boolean;
    protected_reason: string | null;
    protected_at?: string | null;
  }>;
}

// ============================================================================
// CONSTANTS & PRESENTATION METADATA
// ============================================================================

export const LIFECYCLE_STAGE_META: Record<
  LifecycleStageKey,
  {
    key: LifecycleStageKey;
    shortLabel: string;
    fullLabel: string;
    goal: string;
    badgeClass: string;
  }
> = {
  business_setup: {
    key: 'business_setup',
    shortLabel: 'Business Setup',
    fullLabel: 'Business Setup & Verification',
    goal: 'Complete business photo, cover banner, bio, phone & verified location.',
    badgeClass: 'bg-sky-500/15 text-sky-400 border-sky-500/30',
  },
  product_activation: {
    key: 'product_activation',
    shortLabel: 'Product Activation',
    fullLabel: 'First Listings & Activation',
    goal: 'Publish minimum qualifying listings with real photos.',
    badgeClass: 'bg-amber-500/15 text-amber-400 border-amber-500/30',
  },
  wallet_promo: {
    key: 'wallet_promo',
    shortLabel: 'Wallet & Promo',
    fullLabel: 'Zitro Coin Funding & Promotion Setup',
    goal: 'Fund Zitro Coin Wallet and activate Promote Listing tuner.',
    badgeClass: 'bg-orange-500/15 text-orange-400 border-orange-500/30',
  },
  catalogue_growth: {
    key: 'catalogue_growth',
    shortLabel: 'Catalogue Growth',
    fullLabel: 'Catalogue Depth & Readiness',
    goal: 'Grow full product depth across categories (sleeping stock counts toward effort).',
    badgeClass: 'bg-indigo-500/15 text-indigo-400 border-indigo-500/30',
  },
  visibility_promo: {
    key: 'visibility_promo',
    shortLabel: 'Visibility & Promo',
    fullLabel: 'Active Promotion & Click Traction',
    goal: 'Ensure active PPC visibility, clicks, and regular store updates.',
    badgeClass: 'bg-emerald-500/15 text-emerald-400 border-emerald-500/30',
  },
  growth_retention: {
    key: 'growth_retention',
    shortLabel: 'Growth & Retention',
    fullLabel: 'Established Growth & Retention',
    goal: 'Retain top sellers and expand seasonal categories & coin budgets.',
    badgeClass: 'bg-teal-500/15 text-teal-400 border-teal-500/30',
  },
};

export const ATTENTION_META: Record<
  AttentionState,
  { label: string; badgeClass: string; priority: number }
> = {
  escalated: {
    label: 'Escalated',
    badgeClass: 'bg-rose-500/15 text-rose-400 border-rose-500/40',
    priority: 1,
  },
  overdue: {
    label: 'Overdue',
    badgeClass: 'bg-red-500/15 text-red-400 border-red-500/40',
    priority: 2,
  },
  due_soon: {
    label: 'Due Soon',
    badgeClass: 'bg-amber-500/15 text-amber-300 border-amber-500/40',
    priority: 3,
  },
  on_track: {
    label: 'On Track',
    badgeClass: 'bg-emerald-500/15 text-emerald-400 border-emerald-500/30',
    priority: 4,
  },
  completed: {
    label: 'Protected',
    badgeClass: 'bg-slate-500/15 text-slate-300 border-slate-500/30',
    priority: 5,
  },
  do_not_touch: {
    label: 'Do Not Touch',
    badgeClass: 'bg-rose-500/15 text-rose-300 border-rose-500/40',
    priority: 6,
  },
  opted_out: {
    label: 'Opted Out',
    badgeClass: 'bg-zinc-500/15 text-zinc-400 border-zinc-500/30',
    priority: 7,
  },
};

export const CS_FEEDBACK_CATEGORIES: Array<{ value: string; label: string }> = [
  { value: 'hesitation_reason', label: 'Hesitation / Adoption Objection' },
  { value: 'upload_problem', label: 'Product Upload Problem' },
  { value: 'platform_confusion', label: 'Coin / Promotion Confusion' },
  { value: 'category_confusion', label: 'Category or Subcategory Issue' },
  { value: 'pricing_objection', label: 'Coin / Click Pricing Concern' },
  { value: 'technical_issue', label: 'Technical / App Issue' },
  { value: 'feature_request', label: 'Feature Request' },
  { value: 'demand_signal', label: 'Buyer Demand / Market Signal' },
  { value: 'retention_risk', label: 'Dormancy / Retention Risk' },
  { value: 'general_feedback', label: 'General Feedback' },
];

export const CS_ESCALATION_CATEGORIES: Array<{ value: string; label: string }> = [
  { value: 'technical_issue', label: 'Technical Issue' },
  { value: 'showroom_not_opening', label: 'Showroom Not Opening' },
  { value: 'listings_not_displaying', label: 'Listings Not Displaying / Sleeping Issue' },
  { value: 'failed_payment', label: 'Coin Purchase / Bank Proof Delay' },
  { value: 'subscription_not_activating', label: 'Legacy Protection / Promo Not Activating' },
  { value: 'login_account_issue', label: 'Login or Account Access Issue' },
  { value: 'incorrect_info', label: 'Incorrect Storefront Info' },
  { value: 'wrong_category', label: 'Wrong Category / Taxonomy Request' },
  { value: 'duplicate_business', label: 'Duplicate Business Account' },
  { value: 'fraudulent_account', label: 'Suspicious or Fraudulent Account' },
  { value: 'customer_complaint', label: 'Buyer / Customer Complaint' },
  { value: 'privacy_security', label: 'Privacy or Security Concern' },
  { value: 'other', label: 'Other Escalation' },
];

export const INTERACTION_CHANNEL_OPTIONS: Array<{ value: InteractionChannel; label: string }> = [
  { value: 'whatsapp_chat', label: 'WhatsApp Message' },
  { value: 'whatsapp_call', label: 'WhatsApp Call' },
  { value: 'phone_call', label: 'Phone Call' },
  { value: 'in_app', label: 'In-App Support Message' },
  { value: 'email', label: 'Email' },
];

export const INTERACTION_OUTCOME_OPTIONS: Array<{
  value: Exclude<InteractionOutcome, 'attempted' | 'logged'>;
  label: string;
}> = [
  { value: 'reached', label: 'Spoke / Connected' },
  { value: 'callback_scheduled', label: 'Callback / Follow-up Requested' },
  { value: 'no_answer', label: 'No Answer / Unreachable' },
  { value: 'resolved', label: 'Issue Resolved' },
  { value: 'declined', label: 'Declined / Opt Out' },
  { value: 'wrong_number', label: 'Wrong / Invalid Number' },
];

export const CS_TEMPLATES: Record<
  LifecycleStageKey,
  { key: string; title: string; buildMessage: (item: Pick<CsStageDirectoryItem, 'display_name' | 'store_name' | 'sleeping_count' | 'active_count' | 'outstanding_requirements' | 'wallet_spendable'>, csDisplayName: string) => string }
> = {
  business_setup: {
    key: 'stage_business_setup',
    title: 'Complete Showroom Setup',
    buildMessage: (item, csName) => {
      const store = item.store_name || item.display_name;
      const missing = item.outstanding_requirements.slice(0, 2).join(', ') || 'profile photo, bio and banner';
      return `Hello ${item.display_name}, I'm ${csName} from Zitro Market. I reviewed your showroom "${store}" and noticed a quick setup step remaining (${missing}). Completing this makes your business look trustworthy to buyers in your area. Would you like me to guide you through it in 2 minutes?`;
    },
  },
  product_activation: {
    key: 'stage_product_activation',
    title: 'Upload First Listings',
    buildMessage: (item, csName) => {
      const store = item.store_name || item.display_name;
      return `Hello ${item.display_name}, I'm ${csName} from Zitro Market. Your showroom "${store}" profile is ready! Adding clear products with bright photos using the Upload (+) button helps local buyers discover you immediately. Can I walk you through adding your next item?`;
    },
  },
  catalogue_growth: {
    key: 'stage_catalogue_growth',
    title: 'Grow Catalogue & Explain Sleeping Stock',
    buildMessage: (item, csName) => {
      const store = item.store_name || item.display_name;
      const sleepingNote =
        item.sleeping_count > 0
          ? ` Good news: your ${item.sleeping_count} extra uploaded item(s) are safely preserved in your showroom and ready to go live as soon as you enable Zitro Coin Promotion.`
          : '';
      return `Hello ${item.display_name}, I'm ${csName} from Zitro Market checking in on "${store}". You currently have ${item.active_count} live item(s).${sleepingNote} Building out your full catalogue improves search visibility and buyer trust. How is uploading going?`;
    },
  },
  wallet_promo: {
    key: 'stage_wallet_promo',
    title: 'Fund Zitro Coins & Activate Promotion',
    buildMessage: (item, csName) => {
      const store = item.store_name || item.display_name;
      return `Hello ${item.display_name}, I'm ${csName} from Zitro Market. Your showroom "${store}" catalogue is ready for wider visibility! With Zitro Coins (you currently have ${item.wallet_spendable} Coins), you only pay per valid buyer click and your listings refresh automatically in search. Would you like help funding Coins or switching on Promote Listing?`;
    },
  },
  visibility_promo: {
    key: 'stage_visibility_promo',
    title: 'Optimize Visibility & Click Performance',
    buildMessage: (item, csName) => {
      const store = item.store_name || item.display_name;
      return `Hello ${item.display_name}, I'm ${csName} from Zitro Market checking on your active promotion for "${store}". Let's review your recent buyer clicks, cover images, and Promote Listing tuner speed to make sure you are getting the best enquiries per Coin.`;
    },
  },
  growth_retention: {
    key: 'stage_growth_retention',
    title: 'Growth Partner Check-In',
    buildMessage: (item, csName) => {
      const store = item.store_name || item.display_name;
      return `Hello ${item.display_name}, I'm ${csName} from Zitro Market. Thank you for keeping "${store}" strong on Zitro! Checking in to see if you are adding new arrivals or need support reaching more customers this week.`;
    },
  },
};

// ============================================================================
// PHONE, URL & SCOPE UTILITIES
// ============================================================================

export function normalizePhone(phone: string | null | undefined): string | null {
  if (!phone) return null;
  const trimmed = phone.trim();
  const digits = trimmed.replace(/\D/g, '');
  if (!digits || digits.length < 8) return null;
  if (trimmed.startsWith('+')) return digits;
  if (digits.startsWith('0') && digits.length === 11) {
    return `234${digits.slice(1)}`;
  }
  return digits;
}

export function whatsappChatUrl(phone: string | null | undefined, message?: string): string | null {
  const digits = normalizePhone(phone);
  if (!digits) return null;
  const base = `https://wa.me/${digits}`;
  return message ? `${base}?text=${encodeURIComponent(message)}` : base;
}

export function telUrl(phone: string | null | undefined): string | null {
  if (!phone) return null;
  const trimmed = phone.trim();
  const digits = normalizePhone(trimmed);
  if (!digits) return null;
  return `tel:+${digits}`;
}

/**
 * Client mirror of SQL public._cs_in_scope_v2 for instant UI hints & unit verification.
 * Real data authorization is always enforced in Postgres SECURITY DEFINER RPCs.
 */
export function accountInScope(
  scope: {
    assignment_role?: AssignmentRole | null;
    country_codes?: string[] | null;
    region_ids?: string[] | null;
    city_ids?: string[] | null;
    locality_ids?: string[] | null;
  } | null | undefined,
  countryCode: string | null | undefined,
  regionId: string | null | undefined,
  cityId: string | null | undefined,
  localityId?: string | null | undefined,
): boolean {
  if (!scope || !countryCode) return false;
  const countries = (scope.country_codes ?? []).map((c) => c.toUpperCase());
  if (!countries.includes(countryCode.toUpperCase())) return false;

  const regions = scope.region_ids ?? [];
  const cities = scope.city_ids ?? [];
  const localities = scope.locality_ids ?? [];

  if (
    scope.assignment_role === 'national_oversight'
    && regions.length === 0
    && cities.length === 0
    && localities.length === 0
  ) {
    return true;
  }

  if (regions.length === 0 && cities.length === 0 && localities.length === 0) {
    return true;
  }

  if (localityId && localities.includes(localityId)) {
    return true;
  }
  if (cityId && cities.includes(cityId)) {
    return true;
  }
  if (regionId && regions.includes(regionId)) {
    return true;
  }
  return false;
}

export function formatAttentionTiming(
  attentionState: AttentionState,
  dueAt: string | null | undefined,
  nowMs = Date.now(),
): string {
  if (attentionState === 'opted_out') return 'Opted Out';
  if (attentionState === 'do_not_touch') return 'Do Not Touch';
  if (attentionState === 'completed') return 'Protected Account';
  if (attentionState === 'escalated') return 'Escalation / Ticket Open';
  if (!dueAt) return 'Active';

  const diffMs = Date.parse(dueAt) - nowMs;
  if (Number.isNaN(diffMs)) return 'Active';
  const absHours = Math.round(Math.abs(diffMs) / 3_600_000);
  const absDays = Math.floor(absHours / 24);

  if (diffMs <= 0) {
    if (absHours < 24) return `${Math.max(absHours, 1)}h overdue`;
    return `${absDays}d overdue`;
  }
  if (absHours <= 48) {
    return `${Math.max(absHours, 1)}h left`;
  }
  return `${absDays}d left`;
}

export function friendlyCsError(err: unknown): string {
  const raw = err instanceof Error ? err.message : String(err ?? 'Request failed');
  if (raw.includes('CS_DISPLAY_NAME_REQUIRED')) {
    return 'Enter the representative’s CS Display Name (e.g. Lois) before saving this assignment.';
  }
  if (raw.includes('CS_TERRITORY_OVERLAP')) {
    return 'This territory overlaps another active operational representative. Select an unassigned state, city, or locality, or use National Oversight.';
  }
  if (raw.includes('DO_NOT_TOUCH_RESTRICTED')) {
    return 'This account is marked Do Not Touch by the Founder. Outreach is disabled unless the Founder grants explicit Contact Authorisation.';
  }
  if (raw.includes('FOUNDER_OR_OWNER_REQUIRED')) {
    return 'Only the Founder / Owner can manage Do Not Touch restrictions and Contact Authorisations.';
  }
  if (raw.includes('DO_NOT_TOUCH_REASON_REQUIRED')) {
    return 'Enter a clear reason before marking an account Do Not Touch.';
  }
  if (raw.includes('AUTHORISATION_REASON_REQUIRED')) {
    return 'Enter a clear authorisation reason (minimum 3 characters).';
  }
  if (raw.includes('TARGET_NOT_DO_NOT_TOUCH')) {
    return 'Contact Authorisation applies only to accounts currently marked Do Not Touch.';
  }
  if (raw.includes('CUSTOMER_MARKED_DO_NOT_CONTACT')) {
    return 'Outreach is disabled because this customer opted out (Do Not Contact). You can still log an Internal Observation.';
  }
  if (raw.includes('IMMUTABLE_CS_RECORD')) {
    return 'Timeline entries are immutable. Use Add Correction to append a correction addendum.';
  }
  if (raw.includes('CUSTOMER_SERVICE_REQUIRED')) {
    return 'An active Customer Service assignment is required to view this workspace.';
  }
  if (raw.includes('ADMIN_REQUIRED')) {
    return 'Founder or Administrator permission is required.';
  }
  if (raw.includes('INVALID_CONFIG')) {
    return raw.replace(/^.*INVALID_CONFIG:\s*/i, '');
  }
  return raw;
}

// ============================================================================
// SUPABASE RPC CALLERS (SECURITY DEFINER GATEWAY)
// ============================================================================

async function csRpc<T>(fn: string, params?: Record<string, unknown>): Promise<T> {
  const { data, error } = await (supabase.rpc as any)(fn, params ?? {});
  if (error) {
    throw new Error(error.message || `RPC ${fn} failed`);
  }
  return data as T;
}

export async function fetchMyCustomerServiceAccess(): Promise<CsIdentity> {
  const { data: sessionData } = await supabase.auth.getSession();
  if (!sessionData.session) {
    return { is_agent: false, country_codes: [], region_names: [], city_names: [] };
  }
  try {
    const summary = await csRpc<CsWorkspaceSummary>('cs_stage_workspace_summary');
    return summary.identity;
  } catch {
    try {
      const rows = await csRpc<Array<{ is_agent: boolean; country_codes: string[]; region_names: string[]; city_names: string[] }>>(
        'my_customer_service_assignment',
      );
      const row = rows?.[0];
      if (row?.is_agent) {
        return {
          is_agent: true,
          country_codes: row.country_codes ?? [],
          region_names: row.region_names ?? [],
          city_names: row.city_names ?? [],
        };
      }
    } catch {
      // Not an active CS agent
    }
    return { is_agent: false, country_codes: [], region_names: [], city_names: [] };
  }
}

export function useMyCustomerServiceAccess(enabledOrUserId?: string | boolean) {
  const isEnabled =
    typeof enabledOrUserId === 'boolean'
      ? enabledOrUserId
      : enabledOrUserId === undefined
        ? true
        : Boolean(enabledOrUserId);
  const keyPart =
    typeof enabledOrUserId === 'string' ? enabledOrUserId : isEnabled ? 'auth' : 'anon';
  return useQuery({
    queryKey: ['customer-service-access', keyPart],
    enabled: isEnabled,
    staleTime: 60_000,
    queryFn: fetchMyCustomerServiceAccess,
  });
}

// --- Rep Workspace RPCs ---

export function fetchCsWorkspaceSummary(): Promise<CsWorkspaceSummary> {
  return csRpc<CsWorkspaceSummary>('cs_stage_workspace_summary');
}

export function fetchCsStageDirectory(params: {
  stage?: LifecycleStageKey | null;
  group?: string | null;
  subject_kind?: SubjectKind | null;
  attention?: AttentionState | null;
  unread_only?: boolean;
  protected_only?: boolean;
  q?: string | null;
  limit?: number;
  offset?: number;
  support_view?: boolean;
}): Promise<CsStageDirectoryResponse> {
  return csRpc<CsStageDirectoryResponse>('cs_stage_directory', {
    p_stage: params.stage ?? null,
    p_group: params.group ?? null,
    p_subject_kind: params.subject_kind ?? null,
    p_attention: params.attention ?? null,
    p_unread_only: params.unread_only ?? false,
    p_q: params.q?.trim() || null,
    p_limit: params.limit ?? 30,
    p_offset: params.offset ?? 0,
    p_support_view: params.support_view ?? false,
    p_protected_only: params.protected_only ?? false,
  });
}

export function fetchCsCustomerDossier(targetUserId: string): Promise<CsCustomerDossier> {
  return csRpc<CsCustomerDossier>('cs_customer_profile_dossier', { p_target: targetUserId });
}

export function markCsProfileOpened(targetUserId: string): Promise<void> {
  return csRpc<void>('customer_service_mark_opened', { p_target: targetUserId });
}

export function logCsContactLaunch(
  targetUserId: string,
  channel: 'whatsapp_chat' | 'whatsapp_call' | 'phone_call' | 'email',
): Promise<string> {
  return csRpc<string>('customer_service_log_contact_launch', {
    p_target: targetUserId,
    p_channel: channel,
  });
}

export function recordCsInteraction(input: {
  targetUserId: string;
  entryType: 'customer_interaction' | 'customer_feedback' | 'internal_observation';
  channel?: InteractionChannel | null;
  outcome?: InteractionOutcome | null;
  summary: string;
  feedbackCategory?: string | null;
  feedbackText?: string | null;
  nextFollowUpAt?: string | null;
  followUpReason?: string | null;
  optOut?: boolean;
  correctsEntryId?: string | null;
  resetAttention?: boolean;
}): Promise<{ entry_id: string; follow_up_id: string | null; lifecycle: Record<string, any> }> {
  return csRpc('customer_service_record_interaction', {
    p_target: input.targetUserId,
    p_entry_type: input.entryType,
    p_channel: input.channel ?? null,
    p_outcome: input.outcome ?? null,
    p_summary: input.summary,
    p_feedback_category: input.feedbackCategory ?? null,
    p_feedback_text: input.feedbackText ?? null,
    p_next_follow_up_at: input.nextFollowUpAt ?? null,
    p_follow_up_reason: input.followUpReason ?? null,
    p_opt_out: Boolean(input.optOut),
    p_corrects_entry_id: input.correctsEntryId ?? null,
    p_reset_attention: input.resetAttention ?? true,
  });
}

export function fetchCsGuides(): Promise<CsInternalGuide[]> {
  return csRpc<CsInternalGuide[]>('customer_service_get_guides');
}

export function fetchCsSupportCases(status?: string | null): Promise<CsSupportCaseRow[]> {
  return csRpc<CsSupportCaseRow[]>('customer_service_support_cases_list', {
    p_status: status || null,
  });
}

export function updateCsSupportCase(
  caseId: string,
  status: string,
  note?: string | null,
): Promise<void> {
  return csRpc<void>('customer_service_update_support_case', {
    p_case_id: caseId,
    p_status: status,
    p_note: note ?? null,
  });
}

export function fetchCsMyFollowUps(
  filter: 'all' | 'due_today' | 'overdue' | 'upcoming' = 'all',
): Promise<CsFollowUpRow[]> {
  return csRpc<CsFollowUpRow[]>('customer_service_my_follow_ups', { p_filter: filter });
}

export function completeCsFollowUp(
  followUpId: string,
  outcome: string,
  notes?: string | null,
): Promise<void> {
  return csRpc<void>('customer_service_complete_follow_up', {
    p_follow_up_id: followUpId,
    p_outcome: outcome,
    p_notes: notes ?? null,
  });
}

export function scheduleCsFollowUp(input: {
  targetUserId: string;
  scheduledAt: string;
  reason: string;
  preferredTime?: string | null;
  stage?: string;
}): Promise<string> {
  return csRpc<string>('customer_service_schedule_follow_up', {
    p_target: input.targetUserId,
    p_scheduled_at: input.scheduledAt,
    p_reason: input.reason,
    p_preferred_time: input.preferredTime ?? null,
    p_stage: input.stage ?? 'customer_requested',
  });
}

export function fetchCsMyEscalations(): Promise<CsEscalationRow[]> {
  return csRpc<CsEscalationRow[]>('customer_service_my_escalations');
}

export function raiseCsEscalation(input: {
  targetUserId: string;
  category: string;
  priority: 'low' | 'medium' | 'high' | 'critical';
  title: string;
  description: string;
  transactionRef?: string | null;
}): Promise<string> {
  return csRpc<string>('customer_service_raise_escalation', {
    p_target: input.targetUserId,
    p_category: input.category,
    p_priority: input.priority,
    p_title: input.title,
    p_description: input.description,
    p_transaction_ref: input.transactionRef ?? null,
    p_evidence_urls: [],
  });
}

export function fetchCsGeoOptions(
  country = 'NG',
  regionId?: string | null,
  cityId?: string | null,
): Promise<CsGeoReferenceOptions> {
  return csRpc<CsGeoReferenceOptions>('cs_geo_reference_options', {
    p_country: country,
    p_region_id: regionId ?? null,
    p_city_id: cityId ?? null,
  });
}

// --- Admin Command Center RPCs ---

export interface AdminCsUserOption {
  user_id: string;
  display_name: string | null;
  email: string | null;
  phone: string | null;
  store_name: string | null;
  city_name: string | null;
  country_code: string | null;
}

function mapAdminAccountRow(r: any): AdminCsUserOption {
  return {
    user_id: r.user_id,
    display_name: r.display_name || r.full_name || null,
    email: r.email || null,
    phone: r.phone || null,
    store_name: r.store_name || r.storefront_name || null,
    city_name: r.city_name || null,
    country_code: r.country_code || null,
  };
}

export async function searchAdminUsersForCs(query: string): Promise<AdminCsUserOption[]> {
  const q = query.trim();
  if (!q) return [];
  try {
    const rows = await csRpc<any[]>('admin_list_accounts_v2', {
      p_role: 'all',
      p_limit: 25,
      p_offset: 0,
      p_q: q,
      p_search: q,
    });
    return (rows ?? []).map(mapAdminAccountRow);
  } catch {
    const rows = await csRpc<any[]>('admin_list_accounts', {
      p_q: q,
      p_limit: 25,
      p_offset: 0,
    });
    return (rows ?? []).map(mapAdminAccountRow);
  }
}

export async function fetchAllAdminAccountsForCs(): Promise<AdminCsUserOption[]> {
  const pageSize = 100;
  const maxPages = 20;
  const collected: AdminCsUserOption[] = [];
  const seen = new Set<string>();

  for (let page = 0; page < maxPages; page++) {
    const offset = page * pageSize;
    let rows: any[] = [];
    try {
      rows = (await csRpc<any[]>('admin_list_accounts_v2', {
        p_role: 'all',
        p_limit: pageSize,
        p_offset: offset,
        p_q: '',
        p_search: null,
      })) ?? [];
    } catch {
      rows = (await csRpc<any[]>('admin_list_accounts', {
        p_q: '',
        p_limit: pageSize,
        p_offset: offset,
      })) ?? [];
    }

    for (const row of rows) {
      if (row?.user_id && !seen.has(row.user_id)) {
        seen.add(row.user_id);
        collected.push(mapAdminAccountRow(row));
      }
    }

    const totalCount = Number(rows[0]?.total_count ?? collected.length);
    if (rows.length < pageSize || collected.length >= totalCount) {
      break;
    }
  }

  return collected.sort((a, b) => {
    const la = (a.store_name || a.display_name || a.email || '').toLowerCase();
    const lb = (b.store_name || b.display_name || b.email || '').toLowerCase();
    return la.localeCompare(lb);
  });
}

export function fetchAdminCsOverview(since?: string | null): Promise<AdminCsOverview> {
  return csRpc<AdminCsOverview>('admin_cs_command_center_overview', {
    p_since: since ?? null,
  });
}

export function fetchAdminCsAssignments(): Promise<AdminCsAssignmentRow[]> {
  return csRpc<AdminCsAssignmentRow[]>('admin_list_customer_service_assignments');
}

export function previewAdminCsTerritoryConflicts(input: {
  userId?: string | null;
  assignmentRole: AssignmentRole;
  countryCodes: string[];
  regionIds?: string[];
  cityIds?: string[];
  localityIds?: string[];
}): Promise<
  Array<{
    conflict_agent_id: string;
    conflict_display_name: string | null;
    conflict_cs_name: string | null;
    conflict_summary: string;
  }>
> {
  return csRpc('admin_preview_cs_territory_conflicts', {
    p_user: input.userId ?? null,
    p_assignment_role: input.assignmentRole,
    p_country_codes: input.countryCodes,
    p_region_ids: input.regionIds ?? [],
    p_city_ids: input.cityIds ?? [],
    p_locality_ids: input.localityIds ?? [],
  });
}

export function saveAdminCsRepresentativeV2(input: {
  userId: string;
  csDisplayName: string;
  assignmentRole: AssignmentRole;
  countryCodes: string[];
  regionIds?: string[];
  cityIds?: string[];
  localityIds?: string[];
  note?: string | null;
}): Promise<string> {
  return csRpc<string>('admin_save_customer_service_representative_v2', {
    p_user: input.userId,
    p_display_name: input.csDisplayName,
    p_assignment_role: input.assignmentRole,
    p_country_codes: input.countryCodes,
    p_region_ids: input.regionIds ?? [],
    p_city_ids: input.cityIds ?? [],
    p_locality_ids: input.localityIds ?? [],
    p_note: input.note ?? null,
  });
}

export function revokeAdminCsAssignment(userId: string, reason?: string | null): Promise<void> {
  return csRpc<void>('admin_revoke_customer_service_assignment', {
    p_user: userId,
    p_reason: reason ?? null,
  });
}

export function fetchAdminCsRepDossier(agentId: string): Promise<Record<string, any>> {
  return csRpc<Record<string, any>>('admin_customer_service_rep_dossier', {
    p_agent_id: agentId,
  });
}

export function fetchAdminCsLifecycleConfig(): Promise<AdminCsLifecycleConfigBundle> {
  return csRpc<AdminCsLifecycleConfigBundle>('admin_cs_get_lifecycle_config');
}

export function previewAdminCsConfigImpact(config: CsLifecycleConfig): Promise<{
  current_counts: Record<string, number>;
  projected_counts: Record<string, number>;
  changes_count: number;
  sample_moves: Array<{
    business_owner_id: string;
    label: string;
    from_stage: string;
    to_stage: string;
  }>;
}> {
  return csRpc('admin_cs_preview_config_impact', { p_proposed_config: config });
}

export function saveAdminCsLifecycleConfig(input: {
  config: CsLifecycleConfig;
  stages?: AdminCsLifecycleConfigBundle['stages'];
  groups?: AdminCsLifecycleConfigBundle['groups'];
  reason: string;
}): Promise<{ settings_version: number; reevaluated: Record<string, any> }> {
  return csRpc('admin_cs_save_lifecycle_config', {
    p_config: input.config,
    p_stages: input.stages ?? null,
    p_groups: input.groups ?? null,
    p_reason: input.reason,
  });
}

export function rollbackAdminCsLifecycleConfig(
  auditId: string,
  reason = 'Rolled back from Command Center',
): Promise<{ settings_version: number; reevaluated: Record<string, any> }> {
  return csRpc('admin_cs_rollback_lifecycle_config', {
    p_audit_id: auditId,
    p_reason: reason,
  });
}

export function fetchAdminCsIntelligenceReport(days = 30): Promise<AdminCsIntelligenceReport> {
  return csRpc<AdminCsIntelligenceReport>('admin_cs_intelligence_report', { p_days: days });
}

export function reassignAdminCsCustomer(
  targetUserId: string,
  agentUserId: string | null,
  reason?: string | null,
): Promise<void> {
  return csRpc<void>('admin_cs_reassign_customer', {
    p_target_user_id: targetUserId,
    p_agent_user_id: agentUserId,
    p_reason: reason ?? null,
  });
}

export function setAdminCsProtection(
  targetUserId: string,
  isProtected: boolean,
  reason?: string | null,
): Promise<void> {
  return csRpc<void>('admin_cs_set_protection', {
    p_target_user_id: targetUserId,
    p_is_protected: isProtected,
    p_reason: reason ?? null,
  });
}

export function fetchAdminCsDoNotTouchLedger(): Promise<AdminCsDoNotTouchLedger> {
  return csRpc<AdminCsDoNotTouchLedger>('admin_cs_do_not_touch_ledger');
}

export function grantAdminCsContactAuthorisation(input: {
  targetUserId: string;
  agentUserId: string;
  reason: string;
  channels: InteractionChannel[];
  isSingleUse: boolean;
  expiresInHours: number;
}): Promise<string> {
  return csRpc<string>('admin_cs_grant_contact_authorisation', {
    p_target_user_id: input.targetUserId,
    p_agent_user_id: input.agentUserId,
    p_reason: input.reason,
    p_channels: input.channels,
    p_is_single_use: input.isSingleUse,
    p_expires_in_hours: input.expiresInHours,
  });
}

export function revokeAdminCsContactAuthorisation(
  authorisationId: string,
  reason?: string | null,
): Promise<void> {
  return csRpc<void>('admin_cs_revoke_contact_authorisation', {
    p_authorisation_id: authorisationId,
    p_reason: reason ?? null,
  });
}

export function saveAdminCsGuide(input: {
  id?: string | null;
  slug?: string | null;
  category: string;
  title: string;
  summary: string;
  contentMd: string;
  sortOrder?: number;
  isPublished?: boolean;
}): Promise<string> {
  return csRpc<string>('admin_cs_save_guide', {
    p_id: input.id ?? null,
    p_slug: input.slug ?? null,
    p_category: input.category,
    p_title: input.title,
    p_summary: input.summary,
    p_content_md: input.contentMd,
    p_sort_order: input.sortOrder ?? 10,
    p_is_published: input.isPublished ?? true,
  });
}

export function logAdminCsQcReviewV2(input: {
  targetUserId: string;
  agentUserId?: string | null;
  rating: number;
  isGenuine: boolean;
  isContactCorrect: boolean;
  isSetupVerified: boolean;
  isStageAccurate: boolean;
  isCoinInfoAccurate: boolean;
  notes: string;
  correctiveAction?: string | null;
}): Promise<string> {
  return csRpc<string>('admin_cs_qc_review_v2', {
    p_target: input.targetUserId,
    p_agent: input.agentUserId ?? null,
    p_rating: input.rating,
    p_is_genuine: input.isGenuine,
    p_is_contact_correct: input.isContactCorrect,
    p_is_setup_verified: input.isSetupVerified,
    p_is_stage_accurate: input.isStageAccurate,
    p_is_coin_info_accurate: input.isCoinInfoAccurate,
    p_notes: input.notes,
    p_corrective_action: input.correctiveAction ?? null,
  });
}

export function fetchAdminCsEscalations(
  status?: string | null,
  category?: string | null,
  priority?: string | null,
): Promise<CsEscalationRow[]> {
  return csRpc<CsEscalationRow[]>('admin_customer_service_escalations', {
    p_status: status || null,
    p_category: category || null,
    p_priority: priority || null,
  });
}

export function resolveAdminCsEscalation(
  escalationId: string,
  status: string,
  assignedTo?: string | null,
  resolutionNotes?: string | null,
): Promise<void> {
  return csRpc<void>('admin_customer_service_resolve_escalation', {
    p_escalation_id: escalationId,
    p_status: status,
    p_assigned_to: assignedTo ?? null,
    p_resolution_notes: resolutionNotes ?? null,
  });
}

export function fetchAdminCsFeedbackList(
  category?: string | null,
  agentId?: string | null,
): Promise<
  Array<{
    id: string;
    agent_user_id: string;
    agent_name: string | null;
    target_user_id: string | null;
    target_name: string | null;
    category: string;
    feedback_text: string;
    plan_objection_details: string | null;
    created_at: string;
  }>
> {
  return csRpc('admin_customer_service_feedback_list', {
    p_category: category || null,
    p_agent_id: agentId || null,
  });
}
