import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/lib/auth';

export type CsDirectory = 'service_provider' | 'product_merchant' | 'customer';
export type CsChannel = 'whatsapp_chat' | 'whatsapp_call' | 'phone_call' | 'email' | 'other';
export type CsOutcome = 'attempted' | 'reached' | 'no_answer' | 'follow_up' | 'resolved' | 'declined' | 'wrong_number';

export type CsWorkflowStatus =
  | 'new_registration'
  | 'awaiting_review'
  | 'review_in_progress'
  | 'incomplete_showroom'
  | 'ready_for_contact'
  | 'contacted'
  | 'awaiting_customer_response'
  | 'completion_in_progress'
  | 'free_showroom_complete'
  | 'subscription_interested'
  | 'awaiting_payment'
  | 'paid_and_active'
  | 'follow_up_scheduled'
  | 'support_escalation'
  | 'unreachable'
  | 'not_interested'
  | 'do_not_contact';

export const CS_STATUS_META: Record<CsWorkflowStatus, { label: string; variant: 'default' | 'success' | 'warning' | 'destructive' | 'outline' }> = {
  new_registration: { label: 'New Registration', variant: 'outline' },
  awaiting_review: { label: 'Awaiting Review', variant: 'warning' },
  review_in_progress: { label: 'Review in Progress', variant: 'warning' },
  incomplete_showroom: { label: 'Incomplete Showroom', variant: 'destructive' },
  ready_for_contact: { label: 'Ready for Contact', variant: 'outline' },
  contacted: { label: 'Contacted', variant: 'default' },
  awaiting_customer_response: { label: 'Awaiting Response', variant: 'outline' },
  completion_in_progress: { label: 'Completion in Progress', variant: 'warning' },
  free_showroom_complete: { label: 'Free Showroom Complete', variant: 'success' },
  subscription_interested: { label: 'Subscription Interested', variant: 'default' },
  awaiting_payment: { label: 'Awaiting Payment', variant: 'warning' },
  paid_and_active: { label: 'Paid & Active', variant: 'success' },
  follow_up_scheduled: { label: 'Follow-Up Scheduled', variant: 'outline' },
  support_escalation: { label: 'Support Escalation', variant: 'destructive' },
  unreachable: { label: 'Unreachable', variant: 'destructive' },
  not_interested: { label: 'Not Interested', variant: 'outline' },
  do_not_contact: { label: 'Do Not Contact', variant: 'destructive' },
};

export const CS_DIRECTORIES: { id: CsDirectory; label: string }[] = [
  { id: 'service_provider', label: 'Service Providers' },
  { id: 'product_merchant', label: 'Product Merchants' },
  { id: 'customer', label: 'Customers' },
];

export const CS_OUTCOMES: { id: CsOutcome; label: string }[] = [
  { id: 'reached', label: 'Reached' },
  { id: 'attempted', label: 'Attempted' },
  { id: 'no_answer', label: 'No answer' },
  { id: 'follow_up', label: 'Follow up required' },
  { id: 'resolved', label: 'Resolved' },
  { id: 'declined', label: 'Declined' },
  { id: 'wrong_number', label: 'Wrong number' },
];

export type CsEscalationCategory =
  | 'technical_issue'
  | 'showroom_not_opening'
  | 'listings_not_displaying'
  | 'incorrect_info'
  | 'failed_payment'
  | 'subscription_not_activating'
  | 'login_account_issue'
  | 'duplicate_business'
  | 'fraudulent_account'
  | 'wrong_category'
  | 'customer_complaint'
  | 'privacy_security'
  | 'other';

export const CS_ESCALATION_CATEGORIES: { id: CsEscalationCategory; label: string }[] = [
  { id: 'technical_issue', label: 'Technical issue' },
  { id: 'showroom_not_opening', label: 'Showroom not opening' },
  { id: 'listings_not_displaying', label: 'Products or services not displaying' },
  { id: 'incorrect_info', label: 'Incorrect business information' },
  { id: 'failed_payment', label: 'Failed payment' },
  { id: 'subscription_not_activating', label: 'Subscription not activating' },
  { id: 'login_account_issue', label: 'Login or account-access problem' },
  { id: 'duplicate_business', label: 'Duplicate business' },
  { id: 'fraudulent_account', label: 'Suspected fraudulent account' },
  { id: 'wrong_category', label: 'Incorrect product category' },
  { id: 'customer_complaint', label: 'Customer complaint' },
  { id: 'privacy_security', label: 'Privacy or security concern' },
  { id: 'other', label: 'Other issue requiring management attention' },
];

export type CsFeedbackCategory =
  | 'hesitation_reason'
  | 'feature_request'
  | 'upload_problem'
  | 'platform_confusion'
  | 'category_confusion'
  | 'technical_issue'
  | 'pricing_objection'
  | 'demand_signal'
  | 'retention_risk'
  | 'general_feedback';

export const CS_FEEDBACK_CATEGORIES: { id: CsFeedbackCategory; label: string }[] = [
  { id: 'hesitation_reason', label: 'Reasons businesses hesitate to subscribe' },
  { id: 'feature_request', label: 'Features requested by business owners' },
  { id: 'upload_problem', label: 'Problems preventing product uploads' },
  { id: 'platform_confusion', label: 'Difficulties understanding the marketplace' },
  { id: 'category_confusion', label: 'Confusing product categories' },
  { id: 'technical_issue', label: 'Repeated technical problems' },
  { id: 'pricing_objection', label: 'Common subscription objections' },
  { id: 'demand_signal', label: 'Product-category demand' },
  { id: 'retention_risk', label: 'Retention concerns' },
  { id: 'general_feedback', label: 'General customer feedback' },
];

export interface CsDirectoryRow {
  user_id: string;
  directory: CsDirectory;
  display_name: string | null;
  email: string | null;
  phone: string | null;
  store_name: string | null;
  store_slug: string | null;
  seller_status: string | null;
  is_verified: boolean | null;
  country_code: string | null;
  region_name: string | null;
  city_name: string | null;
  has_bio: boolean;
  has_avatar: boolean;
  has_cover: boolean;
  has_location: boolean;
  published_count: number;
  qualifying_count: number;
  has_three_products: boolean;
  draft_count: number;
  rejected_count: number;
  joined_at: string;
  last_contact_at: string | null;
  last_outcome: CsOutcome | null;
  last_channel: CsChannel | null;
  cs_status: CsWorkflowStatus;
  next_follow_up_at: string | null;
  do_not_contact: boolean;
  marketer_id: string | null;
  marketer_name: string | null;
  acquisition_code: string | null;
  active_plan_id: string | null;
  active_plan_name: string | null;
  niche_name: string | null;
  display_plan_name: string | null;
  is_paid_active: boolean;
  last_inspection_outcome: string | null;
  last_inspection_at: string | null;
  open_escalations_count: number;
  total_count: number;
}

export interface CsOverviewMetrics {
  total_assigned_scope: number;
  awaiting_review: number;
  reviewed: number;
  incomplete_showrooms: number;
  awaiting_first_contact: number;
  successfully_contacted: number;
  showrooms_completed: number;
  subscription_interested: number;
  awaiting_payment: number;
  verified_paid_subscribers: number;
  follow_ups_due_today: number;
  overdue_follow_ups: number;
  open_escalations: number;
}

export interface CsFollowUpItem {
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
  status: 'pending' | 'completed' | 'cancelled' | 'rescheduled';
  created_at: string;
  is_overdue: boolean;
  is_due_today: boolean;
}

export interface CsEscalationItem {
  id: string;
  case_number: string;
  target_user_id: string | null;
  target_name: string | null;
  category: CsEscalationCategory;
  priority: 'low' | 'medium' | 'high' | 'critical';
  status: 'open' | 'under_review' | 'assigned' | 'awaiting_info' | 'resolved' | 'closed';
  title: string;
  description: string;
  transaction_reference: string | null;
  resolution_notes: string | null;
  resolved_at: string | null;
  created_at: string;
}

export interface CsInspectionItem {
  id: string;
  agent_name: string | null;
  directory: CsDirectory;
  checklist_results: Record<string, boolean>;
  published_products_count: number;
  qualifying_products_count: number;
  has_three_products: boolean;
  completion_percentage: number;
  deficiencies: string[];
  outcome: string;
  notes: string | null;
  created_at: string;
}

/** Mirror of the database scope rule (public._cs_in_scope) for display and tests. */
export interface CsScope { country_codes: string[]; region_ids: string[]; city_ids: string[] }
export function accountInScope(scope: CsScope, country: string | null, regionId: string | null, cityId: string | null): boolean {
  if (!country || !scope.country_codes.includes(country)) return false;
  // Match the database's hierarchical rule: a selected city narrows selected
  // regions; region-only covers the full region; country-only covers all areas.
  if (scope.city_ids.length > 0) {
    if (!cityId || !scope.city_ids.includes(cityId)) return false;
    return scope.region_ids.length === 0 || (!!regionId && scope.region_ids.includes(regionId));
  }
  if (scope.region_ids.length > 0) return !!regionId && scope.region_ids.includes(regionId);
  return true;
}

/** Digits-only international number for wa.me, or null when unusable. */
export function normalizePhone(raw: string | null | undefined): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  let digits = trimmed.replace(/\D/g, '');
  if (trimmed.startsWith('00')) digits = digits.slice(2);
  if (digits.length < 8 || digits.length > 15) return null;
  if (!trimmed.startsWith('+') && !trimmed.startsWith('00') && digits.startsWith('0')) return null; // local format, country unknown
  return digits;
}

export function whatsappChatUrl(phone: string | null | undefined, text: string): string | null {
  const n = normalizePhone(phone);
  return n ? `https://wa.me/${n}?text=${encodeURIComponent(text)}` : null;
}

export function telUrl(phone: string | null | undefined): string | null {
  const n = normalizePhone(phone);
  return n ? `tel:+${n}` : null;
}

/** Template key logged for the approved representative introduction. */
export const CS_AGENT_INTRO_KEY = 'agent_intro';

/** Collapse whitespace; returns null when nothing meaningful remains. */
export function cleanCsName(raw: string | null | undefined): string | null {
  if (typeof raw !== 'string') return null;
  const v = raw.replace(/\s+/g, ' ').trim();
  return v && v !== 'undefined' && v !== 'null' ? v : null;
}

/**
 * Approved WhatsApp introduction. customerName must be the person's profile display_name
 * (never store_name). Returns null when the representative identity is missing.
 */
export function buildAgentIntroMessage(customerName: string | null | undefined, agentName: string | null | undefined): string | null {
  const agent = cleanCsName(agentName);
  if (!agent) return null;
  const customer = cleanCsName(customerName);
  return [
    customer ? `Hello ${customer},` : 'Hello there,',
    `My name is ${agent}, and I am your assigned Customer Service Representative at Zitro Market.`,
    "I'll be assisting you with your enquiries and making sure you have a smooth experience with our platform.",
    'Please feel free to reach out whenever you need assistance.',
    'Thank you for choosing Zitro Market!',
  ].join('\n\n');
}

/**
 * Outgoing WhatsApp text. The approved introduction is always first; a selected non-intro template
 * is appended with its leading "Hello <name>," greeting removed. Null when identity is missing.
 */
export function buildCsWhatsAppMessage(
  customerName: string | null | undefined,
  agentName: string | null | undefined,
  templateKey: string,
): string | null {
  const intro = buildAgentIntroMessage(customerName, agentName);
  if (!intro || templateKey === CS_AGENT_INTRO_KEY) return intro;
  const tpl = CS_TEMPLATES.find((t) => t.key === templateKey);
  if (!tpl) return intro;
  const body = tpl.body(cleanCsName(customerName) ?? 'there').replace(/^\s*Hello\b[^,]*,\s*/i, '').trim();
  return body ? `${intro}\n\n${body}` : intro;
}

export interface CsTemplate { key: string; label: string; body: (name: string) => string }
export const CS_TEMPLATES: CsTemplate[] = [
  { key: 'welcome', label: 'Welcome / Onboarding', body: (n) => `Hello ${n}, welcome to Zitro Market! I am your assigned Customer Service representative. I am here to assist you with completing your showroom setup so customers can easily find your business.` },
  { key: 'missing_profile', label: 'Showroom inspection / Missing info', body: (n) => `Hello ${n}, I inspected your Zitro Market showroom. To help buyers trust your business, please upload your profile picture, cover image, and confirm your location.` },
  { key: 'three_products', label: 'Three-product requirement', body: (n) => `Hello ${n}, to qualify as a completed free showroom on Zitro Market, you need at least three genuine published products with clear titles, descriptions, and photos. Can I guide you on uploading them?` },
  { key: 'subscription_education', label: 'Subscription plan explanation', body: (n) => `Hello ${n}, thank you for setting up your showroom! Zitro Market offers verified merchant plans with higher product limits, verified badges, and priority discovery. Would you like me to explain the available options?` },
  { key: 'follow_up', label: 'Scheduled follow-up', body: (n) => `Hello ${n}, following up as agreed to check how your Zitro Market showroom is performing. Is there anything you need help with today?` },
];

export interface CsCheck { label: string; ok: boolean; critical?: boolean }

/**
 * Standard showroom inspection checklist implementing Document A & Document B requirements.
 * Enforces the strict three genuine product listings requirement for product merchants.
 */
export function inspectionChecklist(r: Partial<CsDirectoryRow>): CsCheck[] {
  const contact = !!normalizePhone(r.phone);
  if (r.directory === 'customer') {
    return [
      { label: 'Name recorded', ok: !!r.display_name, critical: true },
      { label: 'Usable contact phone', ok: contact, critical: true },
      { label: 'Location verified', ok: !!r.has_location, critical: false },
    ];
  }

  const isService = r.directory === 'service_provider';
  return [
    { label: 'Showroom bio & description', ok: !!r.has_bio, critical: true },
    { label: 'Profile photo / logo', ok: !!r.has_avatar, critical: true },
    { label: 'Cover banner image', ok: !!r.has_cover, critical: false },
    { label: 'City location verified', ok: !!r.has_location, critical: true },
    { label: 'Usable phone / WhatsApp', ok: contact, critical: true },
    { label: 'Account active status', ok: r.seller_status === 'active', critical: true },
    {
      label: isService ? 'At least 1 active service listing' : '3 genuine qualifying product listings',
      ok: isService ? (r.published_count ?? 0) >= 1 : !!r.has_three_products || (r.qualifying_count ?? 0) >= 3,
      critical: true,
    },
    { label: 'No rejected listings', ok: (r.rejected_count ?? 0) === 0, critical: false },
  ];
}

export function completeness(checks: CsCheck[]): number {
  return checks.length ? Math.round((checks.filter((c) => c.ok).length / checks.length) * 100) : 0;
}

export function regionLabel(r: Pick<CsDirectoryRow, 'city_name' | 'region_name' | 'country_code'>): string {
  return [r.city_name, r.region_name, r.country_code].filter(Boolean).join(', ') || 'Location not set';
}

export const csRpc = (fn: string, args?: Record<string, unknown>) => (supabase as any).rpc(fn, args);

// Representative Hooks & Functions
export function useMyCustomerServiceAccess(enabled = true) {
  return useQuery({
    queryKey: ['customer-service-access'],
    enabled,
    staleTime: 60_000,
    retry: false,
    queryFn: async () => {
      const { data, error } = await csRpc('my_customer_service_assignment');
      if (error) throw error;
      const row = (data as any[])?.[0];
      return {
        is_agent: !!row?.is_agent,
        country_codes: (row?.country_codes ?? []) as string[],
        region_names: (row?.region_names ?? []) as string[],
        city_names: (row?.city_names ?? []) as string[],
      };
    },
  });
}

/** Cache key partitioned by session user; the ID is never sent to the RPC or used as identity. */
export const csIdentityQueryKey = (userId: string | null | undefined) =>
  ['customer-service-identity', userId ?? null] as const;

/** Session representative's customer-facing name, resolved server-side from auth.uid(). */
export function useMyCustomerServiceIdentity(enabled = true) {
  const { user, loading } = useAuth();
  return useQuery({
    queryKey: csIdentityQueryKey(user?.id),
    enabled: enabled && !loading && !!user,
    staleTime: 0,
    refetchOnMount: 'always',
    refetchOnWindowFocus: true,
    retry: false,
    queryFn: async () => {
      const { data, error } = await csRpc('my_customer_service_identity');
      if (error) throw error;
      const row = (data as any[])?.[0];
      return { is_agent: !!row?.is_agent, display_name: cleanCsName(row?.customer_service_display_name) };
    },
  });
}

export async function fetchDirectory(
  directory: CsDirectory,
  q: string,
  status: string | null,
  limit: number,
  offset: number
): Promise<CsDirectoryRow[]> {
  const { data, error } = await csRpc('customer_service_directory', {
    p_directory: directory,
    p_q: q || null,
    p_status: status || null,
    p_limit: limit,
    p_offset: offset,
  });
  if (error) throw error;
  const rows = (data ?? []) as CsDirectoryRow[];
  if (rows.length === 0) return rows;
  const { data: metadata, error: metadataError } = await csRpc('customer_service_directory_metadata', {
    p_targets: rows.map((row) => row.user_id),
  });
  if (metadataError) throw metadataError;
  const byTarget = new Map((metadata ?? []).map((item: any) => [item.target_user_id, item]));
  return rows.map((row) => {
    const item = byTarget.get(row.user_id) as { niche_name?: string | null; display_plan_name?: string | null } | undefined;
    return { ...row, niche_name: item?.niche_name ?? null, display_plan_name: item?.display_plan_name ?? row.active_plan_name ?? null };
  });
}

export async function fetchCsOverviewMetrics(): Promise<CsOverviewMetrics> {
  const { data, error } = await csRpc('customer_service_overview_metrics');
  if (error) throw error;
  const row = (data as any[])?.[0];
  return {
    total_assigned_scope: Number(row?.total_assigned_scope ?? 0),
    awaiting_review: Number(row?.awaiting_review ?? 0),
    reviewed: Number(row?.reviewed ?? 0),
    incomplete_showrooms: Number(row?.incomplete_showrooms ?? 0),
    awaiting_first_contact: Number(row?.awaiting_first_contact ?? 0),
    successfully_contacted: Number(row?.successfully_contacted ?? 0),
    showrooms_completed: Number(row?.showrooms_completed ?? 0),
    subscription_interested: Number(row?.subscription_interested ?? 0),
    awaiting_payment: Number(row?.awaiting_payment ?? 0),
    verified_paid_subscribers: Number(row?.verified_paid_subscribers ?? 0),
    follow_ups_due_today: Number(row?.follow_ups_due_today ?? 0),
    overdue_follow_ups: Number(row?.overdue_follow_ups ?? 0),
    open_escalations: Number(row?.open_escalations ?? 0),
  };
}

export async function recordInspection(args: {
  target: string;
  checklistResults: Record<string, boolean>;
  deficiencies: string[];
  notes?: string | null;
}) {
  const { data, error } = await csRpc('customer_service_record_inspection', {
    p_target: args.target,
    p_checklist_results: args.checklistResults,
    p_deficiencies: args.deficiencies,
    p_notes: args.notes ?? null,
  });
  if (error) throw error;
  return data as string;
}

export async function fetchInspectionHistory(target: string): Promise<CsInspectionItem[]> {
  const { data, error } = await csRpc('customer_service_inspection_history', { p_target: target });
  if (error) throw error;
  return (data ?? []) as CsInspectionItem[];
}

export async function logContact(args: {
  target: string;
  channel: CsChannel;
  outcome: CsOutcome;
  template?: string | null;
  note?: string | null;
  customerResponse?: string | null;
  questions?: string | null;
  subscriptionInterest?: string | null;
  nextFollowUp?: string | null;
}) {
  const { error } = await csRpc('customer_service_log_contact', {
    p_target: args.target,
    p_channel: args.channel,
    p_outcome: args.outcome,
    p_template: args.template ?? null,
    p_note: args.note ?? null,
    p_customer_response: args.customerResponse ?? null,
    p_questions: args.questions ?? null,
    p_subscription_interest: args.subscriptionInterest ?? null,
    p_next_follow_up: args.nextFollowUp ?? null,
  });
  if (error) throw error;
}

export async function fetchContactHistory(target: string) {
  const { data, error } = await csRpc('customer_service_contact_history', { p_target: target, p_limit: 20 });
  if (error) throw error;
  return (data ?? []) as {
    id: string;
    agent_name: string | null;
    channel: CsChannel;
    template_key: string | null;
    outcome: CsOutcome;
    note: string | null;
    customer_response: string | null;
    questions_raised: string | null;
    subscription_interest: string | null;
    next_follow_up_at: string | null;
    created_at: string;
  }[];
}

export async function scheduleFollowUp(args: {
  target: string;
  scheduledAt: string;
  reason: string;
  preferredTime?: string | null;
  stage?: string;
}) {
  const { error } = await csRpc('customer_service_schedule_follow_up', {
    p_target: args.target,
    p_scheduled_at: args.scheduledAt,
    p_reason: args.reason,
    p_preferred_time: args.preferredTime ?? null,
    p_stage: args.stage ?? 'first_contact',
  });
  if (error) throw error;
}

export async function completeFollowUp(args: { followUpId: string; outcome: string; notes?: string | null }) {
  const { error } = await csRpc('customer_service_complete_follow_up', {
    p_follow_up_id: args.followUpId,
    p_outcome: args.outcome,
    p_notes: args.notes ?? null,
  });
  if (error) throw error;
}

export async function fetchMyFollowUps(filter: 'all' | 'due_today' | 'overdue' | 'upcoming' = 'all'): Promise<CsFollowUpItem[]> {
  const { data, error } = await csRpc('customer_service_my_follow_ups', { p_filter: filter });
  if (error) throw error;
  return (data ?? []) as CsFollowUpItem[];
}

export async function raiseEscalation(args: {
  target?: string | null;
  category: CsEscalationCategory;
  priority: 'low' | 'medium' | 'high' | 'critical';
  title: string;
  description: string;
  transactionRef?: string | null;
  evidenceUrls?: string[];
}): Promise<string> {
  const { data, error } = await csRpc('customer_service_raise_escalation', {
    p_target: args.target ?? null,
    p_category: args.category,
    p_priority: args.priority,
    p_title: args.title,
    p_description: args.description,
    p_transaction_ref: args.transactionRef ?? null,
    p_evidence_urls: args.evidenceUrls ?? [],
  });
  if (error) throw error;
  return data as string;
}

export async function fetchMyEscalations(): Promise<CsEscalationItem[]> {
  const { data, error } = await csRpc('customer_service_my_escalations');
  if (error) throw error;
  return (data ?? []) as CsEscalationItem[];
}

export interface CsFeedbackHistoryItem {
  id: string;
  category: string;
  feedback_text: string;
  plan_objection_details: string | null;
  created_at: string;
  agent_name: string | null;
}

export async function fetchFeedbackHistory(target: string): Promise<CsFeedbackHistoryItem[]> {
  const { data, error } = await csRpc('customer_service_feedback_history', { p_target: target, p_limit: 50 });
  if (error) throw error;
  return (data ?? []) as CsFeedbackHistoryItem[];
}

export async function recordFeedback(args: {
  target?: string | null;
  category: CsFeedbackCategory;
  feedback: string;
  planObjections?: string | null;
}) {
  const { error } = await csRpc('customer_service_record_feedback', {
    p_target: args.target ?? null,
    p_category: args.category,
    p_feedback: args.feedback,
    p_plan_objections: args.planObjections ?? null,
  });
  if (error) throw error;
}

export async function updateCsStatus(args: {
  target: string;
  status: CsWorkflowStatus;
  interestedPlanId?: string | null;
  interestedPlanName?: string | null;
  notes?: string | null;
  doNotContact?: boolean;
}) {
  const { error } = await csRpc('customer_service_update_status', {
    p_target: args.target,
    p_status: args.status,
    p_interested_plan_id: args.interestedPlanId ?? null,
    p_interested_plan_name: args.interestedPlanName ?? null,
    p_notes: args.notes ?? null,
    p_do_not_contact: args.doNotContact ?? false,
  });
  if (error) throw error;
}

// Founder Management Functions
export async function fetchAdminCsOverview(since?: string | null) {
  const { data, error } = await csRpc('admin_customer_service_overview', { p_since: since ?? null });
  if (error) throw error;
  return (data as any[])?.[0];
}

export async function fetchAdminRepDossier(agentId: string) {
  const { data, error } = await csRpc('admin_customer_service_rep_dossier', { p_agent_id: agentId });
  if (error) throw error;
  return data as any;
}

export async function fetchAdminCsDirectory(args: {
  agentId?: string | null;
  directory?: string | null;
  status?: string | null;
  country?: string | null;
  q?: string | null;
  limit: number;
  offset: number;
}) {
  const { data, error } = await csRpc('admin_customer_service_directory', {
    p_agent_id: args.agentId ?? null,
    p_directory: args.directory ?? null,
    p_status: args.status ?? null,
    p_country: args.country ?? null,
    p_q: args.q ?? null,
    p_limit: args.limit,
    p_offset: args.offset,
  });
  if (error) throw error;
  return (data ?? []) as any[];
}

export async function fetchAdminEscalations(filters: {
  status?: string | null;
  category?: string | null;
  priority?: string | null;
}) {
  const { data, error } = await csRpc('admin_customer_service_escalations', {
    p_status: filters.status ?? null,
    p_category: filters.category ?? null,
    p_priority: filters.priority ?? null,
  });
  if (error) throw error;
  return (data ?? []) as any[];
}

export async function resolveAdminEscalation(args: {
  escalationId: string;
  status: string;
  assignedTo?: string | null;
  resolutionNotes?: string | null;
}) {
  const { error } = await csRpc('admin_customer_service_resolve_escalation', {
    p_escalation_id: args.escalationId,
    p_status: args.status,
    p_assigned_to: args.assignedTo ?? null,
    p_resolution_notes: args.resolutionNotes ?? null,
  });
  if (error) throw error;
}

export async function logAdminQcReview(args: {
  target: string;
  agent: string;
  inspectionId?: string | null;
  rating: number;
  isGenuine: boolean;
  isContactCorrect: boolean;
  isShowroomInspected: boolean;
  isThreeProduct: boolean;
  isPlanAccurate: boolean;
  isSubStatusCorrect: boolean;
  notes: string;
  correctiveAction?: string | null;
}) {
  const { error } = await csRpc('admin_customer_service_log_qc_review', {
    p_target: args.target,
    p_agent: args.agent,
    p_inspection_id: args.inspectionId ?? null,
    p_rating: args.rating,
    p_is_genuine: args.isGenuine,
    p_is_contact_correct: args.isContactCorrect,
    p_is_showroom_inspected: args.isShowroomInspected,
    p_is_three_product: args.isThreeProduct,
    p_is_plan_accurate: args.isPlanAccurate,
    p_is_sub_status_correct: args.isSubStatusCorrect,
    p_notes: args.notes,
    p_corrective_action: args.correctiveAction ?? null,
  });
  if (error) throw error;
}

export async function fetchAdminFeedback(filters: { category?: string | null; agentId?: string | null }) {
  const { data, error } = await csRpc('admin_customer_service_feedback_list', {
    p_category: filters.category ?? null,
    p_agent_id: filters.agentId ?? null,
  });
  if (error) throw error;
  return (data ?? []) as any[];
}
