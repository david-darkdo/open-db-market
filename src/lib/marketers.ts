import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { getPrivacySafeDeviceSignal } from '@/lib/referrals';

export type MarketerStatus = 'pending' | 'active' | 'suspended' | 'terminated';

export type MarketerContractStatus =
  | 'active'
  | 'expired'
  | 'renewed'
  | 'suspended'
  | 'cancelled';

export type MarketerMilestoneType =
  | 'verified_registration'
  | 'six_published_products'
  | 'paid_subscription';

export type MarketerMilestoneStatus =
  | 'pending'
  | 'in_progress'
  | 'awaiting_verification'
  | 'verified'
  | 'rejected'
  | 'reversed';

export type MarketerEarningStatus =
  | 'pending_verification'
  | 'verified'
  | 'awaiting_approval'
  | 'approved'
  | 'available'
  | 'payment_requested'
  | 'paid'
  | 'rejected'
  | 'reversed';

export type MarketerBusinessStage =
  | 'attributed'
  | 'registered'
  | 'awaiting_verification'
  | 'verified'
  | 'onboarding_products'
  | 'six_products_completed'
  | 'subscription_pending_or_active'
  | 'fully_onboarded'
  | 'suspended_or_rejected';

export type MarketerPaymentRequestStatus =
  | 'requested'
  | 'under_review'
  | 'approved'
  | 'rejected'
  | 'paid'
  | 'cancelled';

export type MarketerFraudFlagStatus =
  | 'open'
  | 'under_review'
  | 'cleared'
  | 'confirmed_fraud'
  | 'dismissed';

export interface StoredMarketerCapture {
  code: string;
  source: 'link' | 'manual_code';
  capturedAt: number;
  landingPath: string;
}

export interface MarketerAccessState {
  authenticated: boolean;
  is_marketer: boolean;
  is_admin: boolean;
  marketer_id?: string;
  status?: MarketerStatus;
  acquisition_code?: string;
  contract_status?: MarketerContractStatus | null;
  contract_ends_at?: string | null;
}

export interface MarketerContractRuleSummary {
  id?: string;
  contract_id?: string;
  milestone_type: MarketerMilestoneType;
  amount: number | null;
  currency_code: string;
  is_enabled: boolean;
  notes?: string | null;
  updated_at?: string;
}

export interface MarketerContractRow {
  id: string;
  marketer_id: string;
  period_number: number;
  status: MarketerContractStatus;
  starts_at: string;
  ends_at: string;
  currency_code: string;
  notes: string | null;
  renewed_from_contract_id: string | null;
  ended_at: string | null;
  end_reason: string | null;
  created_at: string;
  acquired_count?: number;
  total_earned?: number;
  rules?: MarketerContractRuleSummary[];
}

export interface MarketerCurrencyBalance {
  currency_code: string;
  period_total_earned: number;
  total_earned: number;
  pending_earnings: number;
  available_for_payout: number;
  requested_earnings: number;
  paid_out: number;
}

export interface MarketerEarningRow {
  id: string;
  contract_id: string | null;
  business_attribution_id: string;
  milestone_id: string;
  seller_id: string;
  milestone_type: MarketerMilestoneType;
  status: MarketerEarningStatus;
  amount: number;
  currency_code: string;
  rule_snapshot: Record<string, any>;
  payment_request_id: string | null;
  approved_at: string | null;
  available_at: string | null;
  paid_at: string | null;
  rejection_reason: string | null;
  reversal_reason: string | null;
  created_at: string;
  business_name?: string;
  business_slug?: string | null;
}

export interface MarketerPaymentRequestRow {
  id: string;
  marketer_id?: string;
  contract_id: string | null;
  amount: number;
  currency_code: string;
  status: MarketerPaymentRequestStatus;
  earning_count?: number;
  earning_ids?: string[];
  payout_destination_snapshot: Record<string, any>;
  marketer_note: string | null;
  admin_note: string | null;
  reviewed_at: string | null;
  paid_at: string | null;
  created_at: string;
  payout_reference?: string | null;
  payout_method?: string | null;
  payment_reference?: string | null;
  payout_completed_at?: string | null;
  acquisition_code?: string;
  marketer_name?: string;
  marketer_email?: string;
}

export interface MarketerPayoutRow {
  id: string;
  payment_request_id: string;
  amount: number;
  currency_code: string;
  payment_reference: string;
  payment_method: string;
  paid_at: string;
  note: string | null;
}

export interface MarketerDashboardData {
  profile: {
    id: string;
    user_id: string;
    display_name: string | null;
    status: MarketerStatus;
    acquisition_code: string;
    assigned_at: string;
    suspended_at: string | null;
    suspension_reason: string | null;
    preferred_currency: string;
    payout_method: 'bank_transfer' | 'mobile_money' | 'other' | null;
    payout_bank_name: string | null;
    payout_account_name: string | null;
    payout_account_number: string | null;
  };
  active_contract: MarketerContractRow | null;
  selected_contract: MarketerContractRow | null;
  summary: {
    link_visits: number;
    total_businesses: number;
    lifetime_businesses: number;
    verified_businesses: number;
    six_products_completed: number;
    paid_subscriptions: number;
    fully_onboarded_businesses: number;
  };
  earnings_by_currency: MarketerCurrencyBalance[];
  compensation_rules: MarketerContractRuleSummary[];
  contracts: MarketerContractRow[];
  earnings: MarketerEarningRow[];
  payment_requests: MarketerPaymentRequestRow[];
  payouts: MarketerPayoutRow[];
}

export interface MarketerBusinessItem {
  business_attribution_id: string;
  seller_id: string;
  owner_user_id: string;
  contract_id: string | null;
  acquisition_code_used: string | null;
  attribution_source: 'link' | 'manual_code' | 'admin_assigned';
  attribution_state: string;
  attributed_at: string;
  seller_mode: 'product' | 'service';
  seller_status: 'active' | 'suspended';
  is_verified: boolean;
  business_name: string;
  storefront_slug: string | null;
  city: string;
  state: string;
  owner_name: string | null;
  contact_masked: string | null;
  latest_verification_state: string | null;
  qualifying_products_count: number;
  total_published_products: number;
  current_plan_name: string | null;
  has_active_paid_subscription: boolean;
  has_pending_subscription_payment: boolean;
  m1_status: MarketerMilestoneStatus;
  m2_status: MarketerMilestoneStatus;
  m3_status: MarketerMilestoneStatus;
  total_earning_amount: number;
  earning_currency_code: string;
  onboarding_stage: MarketerBusinessStage;
  last_activity_at: string;
}

export interface MarketerBusinessDetailData {
  business: {
    business_attribution_id: string;
    seller_id: string;
    contract_id: string | null;
    business_name: string;
    slug: string | null;
    owner_name: string | null;
    seller_mode: string;
    seller_status: string;
    is_verified: boolean;
    city: string | null;
    state: string | null;
    attributed_at: string;
    attribution_source: string;
    attribution_state: string;
    qualifying_products_count: number;
    total_listings_count: number;
    published_listings_count: number;
    draft_listings_count: number;
  };
  verification: {
    workflow_state: string;
    legacy_status: string;
    review_note: string | null;
    reviewed_at: string | null;
    created_at: string;
  } | null;
  subscription: {
    id: string;
    status: string;
    starts_at: string;
    expires_at: string;
    change_reason: string | null;
    plan_code: string;
    plan_name: string;
    amount_monthly: number;
    currency_code: string;
    is_default: boolean;
  } | null;
  milestones: Array<{
    id: string;
    milestone_type: MarketerMilestoneType;
    status: MarketerMilestoneStatus;
    progress_count: number;
    threshold_count: number;
    achieved_at: string | null;
    verified_at: string | null;
    review_note: string | null;
    evidence: Record<string, any>;
  }>;
  earnings: MarketerEarningRow[];
  notes: Array<{
    id: string;
    author_role: 'admin' | 'marketer';
    note: string;
    created_at: string;
    author_name: string | null;
  }>;
  timeline: Array<{
    event_type: string;
    occurred_at: string;
    summary: string;
  }>;
}

export interface AdminMarketerListItem {
  id: string;
  user_id: string;
  status: MarketerStatus;
  acquisition_code: string;
  preferred_currency: string;
  assigned_at: string;
  display_name: string | null;
  email: string | null;
  phone: string | null;
  current_contract_id: string | null;
  current_period_number: number | null;
  current_contract_status: MarketerContractStatus | null;
  current_contract_starts_at: string | null;
  current_contract_ends_at: string | null;
  current_contract_currency: string | null;
  total_businesses: number;
  verified_businesses: number;
  six_products_count: number;
  paid_subs_count: number;
  total_earned: number;
  unpaid_obligation: number;
  open_flags_count: number;
}

export interface AdminMarketerOverviewData {
  kpis: {
    total_marketers: number;
    active_marketers: number;
    suspended_marketers: number;
    active_contracts: number;
    expired_contracts: number;
    attributed_businesses: number;
    verified_businesses: number;
    six_products_achieved: number;
    paid_subscriptions_attributed: number;
    pending_verifications: number;
    pending_earnings_count: number;
    pending_payout_requests: number;
    open_fraud_flags: number;
  };
  currency_totals: Array<{
    currency_code: string;
    pending_approval_amount: number;
    payable_amount: number;
    total_paid_amount: number;
  }>;
  marketers: AdminMarketerListItem[];
  milestone_and_earning_queue: Array<{
    milestone_id: string;
    business_attribution_id: string;
    marketer_id: string;
    seller_id: string;
    milestone_type: MarketerMilestoneType;
    status: MarketerMilestoneStatus;
    progress_count: number;
    threshold_count: number;
    evidence: Record<string, any>;
    achieved_at: string | null;
    verified_at: string | null;
    updated_at: string;
    acquisition_code: string;
    marketer_name: string | null;
    business_name: string;
    storefront_slug: string | null;
    seller_is_verified: boolean;
    earning_id: string | null;
    earning_status: MarketerEarningStatus | null;
    earning_amount: number | null;
    earning_currency_code: string | null;
  }>;
  payment_requests: MarketerPaymentRequestRow[];
  fraud_flags: Array<{
    id: string;
    flag_type: string;
    severity: 'low' | 'medium' | 'high' | 'critical';
    status: MarketerFraudFlagStatus;
    marketer_id: string | null;
    business_attribution_id: string | null;
    seller_id: string | null;
    evidence: Record<string, any>;
    resolution_note: string | null;
    reviewed_at: string | null;
    created_at: string;
    acquisition_code: string | null;
    marketer_name: string | null;
    business_name: string;
  }>;
  audit_logs: Array<{
    id: string;
    actor_user_id: string | null;
    actor_role: string;
    actor_name: string | null;
    action: string;
    entity_type: string;
    entity_id: string | null;
    marketer_id: string | null;
    marketer_code: string | null;
    details: Record<string, any>;
    created_at: string;
  }>;
}

export interface AdminMarketerDetailData {
  profile: MarketerDashboardData['profile'] & {
    email: string | null;
    phone: string | null;
    activated_at: string | null;
    notes: string | null;
  };
  contracts: MarketerContractRow[];
  businesses: Array<{
    business_attribution_id: string;
    seller_id: string;
    contract_id: string | null;
    attribution_source: string;
    attribution_state: string;
    attributed_at: string;
    separate_referrer_user_id: string | null;
    business_name: string;
    storefront_slug: string | null;
    seller_status: string;
    is_verified: boolean;
    owner_name: string | null;
    whatsapp_e164: string | null;
    m1_status: MarketerMilestoneStatus;
    m2_status: MarketerMilestoneStatus;
    qualifying_products_count: number;
    m3_status: MarketerMilestoneStatus;
  }>;
  earnings: MarketerEarningRow[];
  payment_requests: MarketerPaymentRequestRow[];
  payouts: MarketerPayoutRow[];
  fraud_flags: AdminMarketerOverviewData['fraud_flags'];
  audit_logs: AdminMarketerOverviewData['audit_logs'];
}

export const STAGE_META: Record<
  MarketerBusinessStage,
  { label: string; tone: string }
> = {
  attributed: { label: 'Attributed', tone: 'bg-slate-100 text-slate-700' },
  registered: { label: 'Registered', tone: 'bg-sky-50 text-sky-700' },
  awaiting_verification: {
    label: 'Awaiting Verification',
    tone: 'bg-amber-50 text-amber-800',
  },
  verified: { label: 'Verified', tone: 'bg-emerald-50 text-emerald-700' },
  onboarding_products: {
    label: 'Onboarding Products',
    tone: 'bg-blue-50 text-blue-700',
  },
  six_products_completed: {
    label: '6 Products Done',
    tone: 'bg-indigo-50 text-indigo-700',
  },
  subscription_pending_or_active: {
    label: 'Sub Pending / Active',
    tone: 'bg-violet-50 text-violet-700',
  },
  fully_onboarded: {
    label: 'Fully Onboarded',
    tone: 'bg-emerald-100 text-emerald-800',
  },
  suspended_or_rejected: {
    label: 'Suspended / Rejected',
    tone: 'bg-rose-50 text-rose-700',
  },
};

export const MILESTONE_LABELS: Record<MarketerMilestoneType, string> = {
  verified_registration: 'Verified Registration',
  six_published_products: '6 Published Products',
  paid_subscription: 'Confirmed Paid Subscription',
};

export const EARNING_STATUS_META: Record<
  MarketerEarningStatus,
  { label: string; tone: string }
> = {
  pending_verification: {
    label: 'Pending Verification',
    tone: 'bg-amber-50 text-amber-800',
  },
  verified: { label: 'Verified', tone: 'bg-sky-50 text-sky-700' },
  awaiting_approval: {
    label: 'Awaiting Approval',
    tone: 'bg-indigo-50 text-indigo-700',
  },
  approved: { label: 'Approved', tone: 'bg-teal-50 text-teal-700' },
  available: { label: 'Available', tone: 'bg-emerald-100 text-emerald-800' },
  payment_requested: {
    label: 'Payment Requested',
    tone: 'bg-violet-50 text-violet-700',
  },
  paid: { label: 'Paid', tone: 'bg-green-100 text-green-800' },
  rejected: { label: 'Rejected', tone: 'bg-rose-50 text-rose-700' },
  reversed: { label: 'Reversed', tone: 'bg-red-100 text-red-800' },
};

export function formatMarketerMoney(
  amount: number | null | undefined,
  currencyCode = 'NGN'
): string {
  const num = Number(amount ?? 0);
  const code = (currencyCode || 'NGN').toUpperCase();
  try {
    return new Intl.NumberFormat('en-NG', {
      style: 'currency',
      currency: code,
      maximumFractionDigits: num % 1 === 0 ? 0 : 2,
    }).format(num);
  } catch {
    return `${code} ${num.toLocaleString()}`;
  }
}

export function buildMarketerAcquisitionLink(acquisitionCode: string): string {
  const origin =
    typeof window !== 'undefined' && window.location?.origin
      ? window.location.origin
      : 'https://zitromarket.com';
  return `${origin}/auth?mkt=${encodeURIComponent(acquisitionCode)}`;
}

// ---------------------------------------------------------------------------
// Acquisition Link Capture & Persistent Attribution Sync
// ---------------------------------------------------------------------------

const MARKETER_STORAGE_KEY = 'zitromarket:marketer_attribution:v1';
const MARKETER_SESSION_KEY = 'zitromarket:marketer_session:v1';
const MARKETER_TTL_MS = 14 * 24 * 60 * 60 * 1000;

export function normalizeMarketerCodeInput(
  raw: string | null | undefined
): string {
  if (!raw) return '';
  return raw
    .trim()
    .toUpperCase()
    .replace(/[^A-Z0-9-]/g, '')
    .slice(0, 24);
}

function getOrCreateMarketerSessionId(): string {
  if (typeof window === 'undefined') return 'server';
  try {
    let sid = window.localStorage.getItem(MARKETER_SESSION_KEY);
    if (!sid || sid.length < 8) {
      sid =
        'zmkt_' +
        Math.random().toString(36).slice(2, 10) +
        '_' +
        Date.now().toString(36);
      window.localStorage.setItem(MARKETER_SESSION_KEY, sid);
    }
    return sid;
  } catch {
    return 'zmkt_fallback_' + Date.now();
  }
}

export function storeMarketerCapture(
  code: string,
  source: 'link' | 'manual_code' = 'link',
  landingPath = '/auth'
): StoredMarketerCapture | null {
  const clean = normalizeMarketerCodeInput(code);
  if (!clean || clean.length < 4) return null;
  const payload: StoredMarketerCapture = {
    code: clean,
    source,
    capturedAt: Date.now(),
    landingPath,
  };
  if (typeof window !== 'undefined') {
    try {
      window.localStorage.setItem(MARKETER_STORAGE_KEY, JSON.stringify(payload));
    } catch {
      // ignore
    }
  }
  return payload;
}

export function getStoredMarketerCapture(): StoredMarketerCapture | null {
  if (typeof window === 'undefined') return null;
  try {
    const raw = window.localStorage.getItem(MARKETER_STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<StoredMarketerCapture>;
    const clean = normalizeMarketerCodeInput(parsed.code);
    if (!clean || typeof parsed.capturedAt !== 'number') {
      window.localStorage.removeItem(MARKETER_STORAGE_KEY);
      return null;
    }
    if (Date.now() - parsed.capturedAt > MARKETER_TTL_MS) {
      window.localStorage.removeItem(MARKETER_STORAGE_KEY);
      return null;
    }
    return {
      code: clean,
      source: parsed.source === 'manual_code' ? 'manual_code' : 'link',
      capturedAt: parsed.capturedAt,
      landingPath: parsed.landingPath || '/',
    };
  } catch {
    return null;
  }
}

export function clearStoredMarketerCapture(): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.removeItem(MARKETER_STORAGE_KEY);
  } catch {
    // ignore
  }
}

export async function validateMarketerCode(code: string): Promise<{
  valid: boolean;
  acquisition_code?: string;
  marketer_label?: string;
  reason?: string;
}> {
  const clean = normalizeMarketerCodeInput(code);
  if (!clean) return { valid: false, reason: 'EMPTY_CODE' };
  const { data, error } = await (supabase as any).rpc('validate_marketer_code', {
    p_code: clean,
  });
  if (error) return { valid: false, reason: error.message };
  return (data || { valid: false }) as any;
}

export async function recordMarketerVisit(
  code: string,
  landingPath = '/'
): Promise<void> {
  const clean = normalizeMarketerCodeInput(code);
  if (!clean) return;
  const sessionKey = getOrCreateMarketerSessionId();
  try {
    await (supabase as any).rpc('record_marketer_link_visit', {
      p_code: clean,
      p_landing_path: landingPath.slice(0, 120),
      p_session_key: sessionKey,
    });
  } catch {
    // non-blocking telemetry
  }
}

export async function captureMarketerFromCurrentUrl(): Promise<StoredMarketerCapture | null> {
  if (typeof window === 'undefined') return null;
  try {
    const params = new URLSearchParams(window.location.search);
    const mktParam = params.get('mkt');
    const cleanMkt = normalizeMarketerCodeInput(mktParam);
    if (cleanMkt && cleanMkt.length >= 4) {
      const stored = storeMarketerCapture(
        cleanMkt,
        'link',
        window.location.pathname
      );
      void recordMarketerVisit(cleanMkt, window.location.pathname);
      return stored;
    }

    // Also support ?ref=MKT-... safely if a marketer shared ?ref=<ACQUISITION_CODE>
    const refParam = params.get('ref');
    const cleanRef = normalizeMarketerCodeInput(refParam);
    if (cleanRef.startsWith('MKT-')) {
      const check = await validateMarketerCode(cleanRef);
      if (check.valid) {
        const stored = storeMarketerCapture(
          check.acquisition_code || cleanRef,
          'link',
          window.location.pathname
        );
        void recordMarketerVisit(cleanRef, window.location.pathname);
        return stored;
      }
    }
  } catch {
    // ignore
  }
  return getStoredMarketerCapture();
}

export async function syncPendingMarketerAttribution(
  userId?: string
): Promise<void> {
  if (typeof window === 'undefined' || !userId) return;
  const stored = getStoredMarketerCapture();
  if (!stored?.code) return;
  try {
    const { error } = await (supabase as any).rpc(
      'commit_marketer_user_attribution',
      {
        p_code: stored.code,
        p_source: stored.source,
        p_device_signal: getPrivacySafeDeviceSignal(),
        p_network_signal: null,
      }
    );
    if (!error) {
      clearStoredMarketerCapture();
    } else if (
      /ATTRIBUTION_LOCKED|SELF_ACQUISITION_FORBIDDEN|EXISTING_BUSINESS_NOT_ELIGIBLE|INVALID_MARKETER_CODE|MARKETER_INACTIVE/i.test(
        error.message || ''
      )
    ) {
      clearStoredMarketerCapture();
    }
  } catch {
    // keep pending only if transient network issue
  }
}

// ---------------------------------------------------------------------------
// Marketer Dashboard & CRM RPC Client
// ---------------------------------------------------------------------------

export async function fetchMyMarketerAccess(): Promise<MarketerAccessState> {
  const { data: sessionData } = await supabase.auth.getSession();
  if (!sessionData?.session?.user) {
    return { authenticated: false, is_marketer: false, is_admin: false };
  }
  const { data, error } = await (supabase as any).rpc('get_my_marketer_access');
  if (error) {
    return { authenticated: true, is_marketer: false, is_admin: false };
  }
  return (data || {
    authenticated: true,
    is_marketer: false,
    is_admin: false,
  }) as MarketerAccessState;
}

export function useMyMarketerAccess(enabled = true) {
  return useQuery({
    queryKey: ['marketer-access'],
    queryFn: fetchMyMarketerAccess,
    enabled,
    staleTime: 60_000,
    retry: false,
  });
}

export async function fetchMyMarketerDashboard(
  contractId?: string | null
): Promise<MarketerDashboardData> {
  const { data, error } = await (supabase as any).rpc(
    'get_my_marketer_dashboard',
    {
      p_contract_id: contractId || null,
    }
  );
  if (error) throw new Error(error.message);
  return data as MarketerDashboardData;
}

export async function fetchMyMarketerBusinesses(params: {
  search?: string;
  stage?: string;
  verificationStatus?: string;
  milestoneStatus?: string;
  subscriptionStatus?: string;
  contractId?: string | null;
  sort?: string;
  page?: number;
  pageSize?: number;
}): Promise<{
  total: number;
  page: number;
  page_size: number;
  items: MarketerBusinessItem[];
}> {
  const { data, error } = await (supabase as any).rpc(
    'list_my_marketer_businesses',
    {
      p_search: params.search || null,
      p_stage: params.stage || null,
      p_verification_status: params.verificationStatus || null,
      p_milestone_status: params.milestoneStatus || null,
      p_subscription_status: params.subscriptionStatus || null,
      p_contract_id: params.contractId || null,
      p_sort: params.sort || 'newest',
      p_page: params.page ?? 1,
      p_page_size: params.pageSize ?? 20,
    }
  );
  if (error) throw new Error(error.message);
  return data as any;
}

export async function fetchMyMarketerBusinessDetail(
  businessAttributionId: string
): Promise<MarketerBusinessDetailData> {
  const { data, error } = await (supabase as any).rpc(
    'get_my_marketer_business_detail',
    {
      p_business_attribution_id: businessAttributionId,
    }
  );
  if (error) throw new Error(error.message);
  return data as MarketerBusinessDetailData;
}

export async function addMyMarketerBusinessNote(
  businessAttributionId: string,
  note: string
): Promise<string> {
  const { data, error } = await (supabase as any).rpc(
    'add_my_marketer_business_note',
    {
      p_business_attribution_id: businessAttributionId,
      p_note: note,
    }
  );
  if (error) throw new Error(error.message);
  return data as string;
}

export async function updateMyMarketerPayoutDetails(params: {
  payoutMethod: 'bank_transfer' | 'mobile_money' | 'other';
  bankName: string;
  accountName: string;
  accountNumber: string;
  preferredCurrency: string;
}) {
  const { data, error } = await (supabase as any).rpc(
    'update_my_marketer_payout_details',
    {
      p_payout_method: params.payoutMethod,
      p_bank_name: params.bankName,
      p_account_name: params.accountName,
      p_account_number: params.accountNumber,
      p_preferred_currency: params.preferredCurrency,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function requestMarketerPayout(params?: {
  currencyCode?: string | null;
  marketerNote?: string | null;
}) {
  const { data, error } = await (supabase as any).rpc(
    'request_marketer_payout',
    {
      p_currency_code: params?.currencyCode || null,
      p_marketer_note: params?.marketerNote || null,
    }
  );
  if (error) throw new Error(error.message);
  return data as {
    success: boolean;
    payment_request_id: string;
    amount: number;
    currency_code: string;
    earning_count: number;
  };
}

// ---------------------------------------------------------------------------
// Admin Marketer Command Center RPC Client
// ---------------------------------------------------------------------------

export async function adminFetchMarketerOverview(params?: {
  dateFrom?: string | null;
  dateTo?: string | null;
  status?: string | null;
}): Promise<AdminMarketerOverviewData> {
  const { data, error } = await (supabase as any).rpc(
    'admin_get_marketer_overview',
    {
      p_date_from: params?.dateFrom || null,
      p_date_to: params?.dateTo || null,
      p_status: params?.status || null,
    }
  );
  if (error) throw new Error(error.message);
  return data as AdminMarketerOverviewData;
}

export async function adminSearchAccountsForMarketer(
  search: string,
  limit = 20
): Promise<
  Array<{
    user_id: string;
    display_name: string | null;
    email: string | null;
    phone: string | null;
    created_at: string;
    existing_marketer_id: string | null;
    existing_marketer_status: MarketerStatus | null;
    existing_acquisition_code: string | null;
  }>
> {
  const { data, error } = await (supabase as any).rpc(
    'admin_search_accounts_for_marketer',
    {
      p_search: search || null,
      p_limit: limit,
    }
  );
  if (error) throw new Error(error.message);
  return (data || []) as any;
}

export async function adminAssignMarketer(params: {
  userId: string;
  acquisitionCode?: string | null;
  status?: 'pending' | 'active' | 'suspended';
  preferredCurrency?: string;
  notes?: string | null;
  createInitialContract?: boolean;
  contractDays?: number;
  verifiedRegAmount?: number | null;
  sixProductsAmount?: number | null;
  paidSubAmount?: number | null;
}) {
  const { data, error } = await (supabase as any).rpc('admin_assign_marketer', {
    p_user_id: params.userId,
    p_acquisition_code: params.acquisitionCode || null,
    p_status: params.status || 'active',
    p_preferred_currency: params.preferredCurrency || 'NGN',
    p_notes: params.notes || null,
    p_create_initial_contract: params.createInitialContract ?? true,
    p_contract_days: params.contractDays ?? 30,
    p_verified_reg_amount: params.verifiedRegAmount ?? null,
    p_six_products_amount: params.sixProductsAmount ?? null,
    p_paid_sub_amount: params.paidSubAmount ?? null,
  });
  if (error) throw new Error(error.message);
  return data;
}

export async function adminSetMarketerStatus(
  marketerId: string,
  status: MarketerStatus,
  reason?: string
) {
  const { data, error } = await (supabase as any).rpc(
    'admin_set_marketer_status',
    {
      p_marketer_id: marketerId,
      p_status: status,
      p_reason: reason || null,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminCreateOrRenewMarketerContract(params: {
  marketerId: string;
  durationDays?: number;
  currencyCode: string;
  verifiedRegAmount?: number | null;
  sixProductsAmount?: number | null;
  paidSubAmount?: number | null;
  notes?: string | null;
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_create_or_renew_marketer_contract',
    {
      p_marketer_id: params.marketerId,
      p_duration_days: params.durationDays ?? 30,
      p_currency_code: params.currencyCode,
      p_verified_reg_amount: params.verifiedRegAmount ?? null,
      p_six_products_amount: params.sixProductsAmount ?? null,
      p_paid_sub_amount: params.paidSubAmount ?? null,
      p_notes: params.notes || null,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminCancelMarketerContract(
  contractId: string,
  reason?: string
) {
  const { data, error } = await (supabase as any).rpc(
    'admin_cancel_marketer_contract',
    {
      p_contract_id: contractId,
      p_reason: reason || null,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminUpdateMarketerCompensationRule(params: {
  contractId: string;
  milestoneType: MarketerMilestoneType;
  amount: number | null;
  currencyCode: string;
  isEnabled: boolean;
  notes?: string | null;
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_update_marketer_compensation_rule',
    {
      p_contract_id: params.contractId,
      p_milestone_type: params.milestoneType,
      p_amount: params.amount,
      p_currency_code: params.currencyCode,
      p_is_enabled: params.isEnabled,
      p_notes: params.notes || null,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminFetchMarketerDetail(
  marketerId: string
): Promise<AdminMarketerDetailData> {
  const { data, error } = await (supabase as any).rpc(
    'admin_get_marketer_detail',
    {
      p_marketer_id: marketerId,
    }
  );
  if (error) throw new Error(error.message);
  return data as AdminMarketerDetailData;
}

export async function adminVerifyAttributedBusiness(params: {
  businessAttributionId: string;
  decision: 'approve' | 'reject';
  note?: string;
  releaseAvailable?: boolean;
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_verify_attributed_business',
    {
      p_business_attribution_id: params.businessAttributionId,
      p_decision: params.decision,
      p_note: params.note || null,
      p_release_available: params.releaseAvailable ?? true,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminReviewMarketerMilestone(params: {
  milestoneId: string;
  decision: 'verify' | 'reject' | 'reverse';
  note?: string;
  releaseAvailable?: boolean;
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_review_marketer_milestone',
    {
      p_milestone_id: params.milestoneId,
      p_decision: params.decision,
      p_note: params.note || null,
      p_release_available: params.releaseAvailable ?? true,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminReviewMarketerEarning(params: {
  earningId: string;
  decision: 'approve' | 'release_available' | 'reject' | 'reverse';
  note?: string;
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_review_marketer_earning',
    {
      p_earning_id: params.earningId,
      p_decision: params.decision,
      p_note: params.note || null,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminReviewMarketerPaymentRequest(params: {
  paymentRequestId: string;
  decision: 'under_review' | 'approve' | 'reject';
  note?: string;
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_review_marketer_payment_request',
    {
      p_payment_request_id: params.paymentRequestId,
      p_decision: params.decision,
      p_note: params.note || null,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminCompleteMarketerPayout(params: {
  paymentRequestId: string;
  paymentReference: string;
  paymentMethod?: string;
  note?: string;
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_complete_marketer_payout',
    {
      p_payment_request_id: params.paymentRequestId,
      p_payment_reference: params.paymentReference,
      p_payment_method: params.paymentMethod || 'bank_transfer',
      p_note: params.note || null,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminReviewMarketerFraudFlag(params: {
  flagId: string;
  status: 'under_review' | 'cleared' | 'confirmed_fraud' | 'dismissed';
  note?: string;
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_review_marketer_fraud_flag',
    {
      p_flag_id: params.flagId,
      p_status: params.status,
      p_note: params.note || null,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminReassignMarketerAttribution(params: {
  businessAttributionId: string;
  newMarketerId: string;
  reason: string;
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_reassign_marketer_attribution',
    {
      p_business_attribution_id: params.businessAttributionId,
      p_new_marketer_id: params.newMarketerId,
      p_reason: params.reason,
    }
  );
  if (error) throw new Error(error.message);
  return data;
}

export async function adminAddMarketerNote(params: {
  businessAttributionId: string;
  note: string;
  visibility?: 'admin_internal' | 'shared_with_marketer';
}) {
  const { data, error } = await (supabase as any).rpc(
    'admin_add_marketer_note',
    {
      p_business_attribution_id: params.businessAttributionId,
      p_note: params.note,
      p_visibility: params.visibility || 'shared_with_marketer',
    }
  );
  if (error) throw new Error(error.message);
  return data as string;
}

// ---------------------------------------------------------------------------
// Safe CSV Report Export Helpers
// ---------------------------------------------------------------------------

function escapeCsvCell(val: unknown): string {
  const s = val == null ? '' : String(val);
  const safe = /^[=+\-@\t\r]/.test(s) ? `'${s}` : s;
  return `"${safe.replace(/"/g, '""')}"`;
}

export function buildMarketersReportCsv(
  marketers: AdminMarketerListItem[]
): string {
  const headers = [
    'Marketer',
    'Email',
    'Acquisition Code',
    'Status',
    'Contract Period',
    'Contract Status',
    'Contract Ends At',
    'Total Businesses',
    'Verified Businesses',
    '6-Product Completions',
    'Paid Subscriptions',
    'Total Earned',
    'Unpaid Obligation',
    'Currency',
    'Open Risk Flags',
  ];
  const rows = marketers.map((m) => [
    m.display_name || '',
    m.email || '',
    m.acquisition_code,
    m.status,
    m.current_period_number ?? '',
    m.current_contract_status ?? 'none',
    m.current_contract_ends_at ?? '',
    m.total_businesses,
    m.verified_businesses,
    m.six_products_count,
    m.paid_subs_count,
    m.total_earned,
    m.unpaid_obligation,
    m.preferred_currency,
    m.open_flags_count,
  ]);
  return [headers, ...rows]
    .map((line) => line.map(escapeCsvCell).join(','))
    .join('\r\n');
}

export function downloadCsvFile(filename: string, csvContent: string): void {
  if (typeof window === 'undefined') return;
  const blob = new Blob([csvContent], { type: 'text/csv;charset=utf-8;' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(url);
}
