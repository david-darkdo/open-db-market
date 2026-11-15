import { supabase } from '@/integrations/supabase/client';

export type ReferralMilestoneKey =
  | 'registered'
  | 'profile_completed'
  | 'onboarding_6_products'
  | 'subscription_confirmed';

export type ReferralRecipientRole = 'referrer' | 'referred_user';

export type ReferralRiskClassification =
  | 'normal'
  | 'low_risk'
  | 'needs_review'
  | 'high_risk'
  | 'confirmed_fraud';

export type ReferralRewardStatus =
  | 'pending'
  | 'under_review'
  | 'credited'
  | 'rejected'
  | 'reversed'
  | 'failed';

export interface StoredReferralCapture {
  code: string;
  method: 'link' | 'manual_code';
  capturedAt: number;
  landingPath: string;
}

export interface ReferralIdentity {
  id: string;
  user_id: string;
  code: string;
  status: 'active' | 'suspended';
  is_active: boolean;
  visit_count: number;
  referral_link: string;
  created_at: string;
}

export interface ReferralDashboardStats {
  total_visits: number;
  total_registered: number;
  profile_completed_count: number;
  six_products_count: number;
  subscribed_count: number;
  total_coins_earned: number;
  pending_rewards_coins: number;
  credited_rewards_count: number;
}

export interface ReferredUserProgress {
  attribution_id: string;
  display_name: string;
  seller_mode: 'product' | 'service' | null;
  registered_at: string;
  attribution_method: 'link' | 'manual_code';
  highest_milestone: ReferralMilestoneKey;
  product_progress: number;
  product_threshold: number;
  profile_completed: boolean;
  six_products_completed: boolean;
  subscription_confirmed: boolean;
  coins_earned: number;
}

export interface UserReferralRewardRecord {
  id: string;
  milestone_key: ReferralMilestoneKey;
  recipient_role: ReferralRecipientRole;
  coin_amount: number;
  status: ReferralRewardStatus;
  wallet_transaction_id: string | null;
  reversal_transaction_id: string | null;
  reversal_reason: string | null;
  created_at: string;
  settled_at: string | null;
  reversed_at: string | null;
  referred_display_name?: string | null;
  rule_name?: string | null;
  status_explanation?: string | null;
}

export interface OnboardingMilestoneItem {
  milestone_key: ReferralMilestoneKey;
  status: string;
  progress_count: number;
  threshold_count: number;
  completed_at: string | null;
}

export interface UserOnboardingJourney {
  was_referred: boolean;
  referrer_display_name: string | null;
  referral_code_used: string | null;
  attributed_at: string | null;
  has_seller: boolean;
  seller_mode: 'product' | 'service' | null;
  has_display_name?: boolean;
  profile_completed_ok?: boolean;
  published_products_count: number;
  product_threshold: number;
  free_plan_limit: number;
  milestones: OnboardingMilestoneItem[];
}

export interface EnabledReferralRuleSummary {
  rule_key: string;
  name: string;
  milestone_key: ReferralMilestoneKey;
  recipient_role: ReferralRecipientRole;
  reward_coins: number;
  product_threshold: number;
}

export interface MyReferralDashboardData {
  identity: ReferralIdentity;
  stats: ReferralDashboardStats;
  referred_users: ReferredUserProgress[];
  reward_history: UserReferralRewardRecord[];
  my_onboarding: UserOnboardingJourney;
  enabled_rules: EnabledReferralRuleSummary[];
}

export interface AdminReferralRewardRule {
  id: string;
  rule_key: string;
  name: string;
  description: string | null;
  milestone_key: ReferralMilestoneKey;
  recipient_role: ReferralRecipientRole;
  reward_coins: number;
  is_enabled: boolean;
  product_threshold: number;
  first_paid_subscription_only: boolean;
  min_subscription_amount: number;
  requires_manual_review: boolean;
  auto_hold_on_risk: boolean;
  config_version: number;
  admin_notes: string | null;
  effective_from: string;
  effective_to: string | null;
  updated_by: string | null;
  created_at: string;
  updated_at: string;
}

export interface AdminReferralAttributionRow {
  id: string;
  referred_user_id: string;
  referred_display_name: string;
  referrer_user_id: string;
  referrer_display_name: string;
  referral_code_id: string;
  referral_code_used: string;
  attribution_method: 'link' | 'manual_code';
  attribution_state: string;
  risk_classification: ReferralRiskClassification;
  risk_score: number;
  risk_reasons: string[];
  attributed_at: string;
  registered_at: string;
  review_note: string | null;
  profile_completed: boolean;
  product_progress: number;
  six_products_completed: boolean;
  subscription_confirmed: boolean;
  total_coins_credited: number;
}

export interface AdminReferralRewardRow {
  id: string;
  referred_user_id: string;
  referred_display_name: string;
  recipient_user_id: string;
  recipient_display_name: string;
  recipient_role: ReferralRecipientRole;
  milestone_key: ReferralMilestoneKey;
  rule_key_snapshot: string;
  rule_version_snapshot: number;
  coin_amount: number;
  status: ReferralRewardStatus;
  idempotency_key: string;
  wallet_transaction_id: string | null;
  reversal_transaction_id: string | null;
  reversal_reason: string | null;
  review_note: string | null;
  created_at: string;
  settled_at: string | null;
  reversed_at: string | null;
}

export interface AdminReferralCodeRow {
  id: string;
  user_id: string;
  owner_display_name: string;
  code: string;
  status: 'active' | 'suspended';
  is_active: boolean;
  visit_count: number;
  suspension_reason: string | null;
  created_at: string;
  total_attributions: number;
}

export interface AdminReferralAuditLogRow {
  id: string;
  actor_id: string | null;
  actor_name: string;
  action: string;
  target_type: string;
  target_id: string;
  previous_data: Record<string, any> | null;
  new_data: Record<string, any> | null;
  reason: string;
  created_at: string;
}

export interface AdminReferralOverviewData {
  summary: {
    total_codes: number;
    total_visits: number;
    registered_referrals: number;
    profile_completed_referrals: number;
    six_product_completions: number;
    confirmed_paid_subscriptions: number;
    visit_to_register_rate: number;
    register_to_subscribe_rate: number;
    total_referral_coins_credited: number;
    pending_rewards_count: number;
    pending_rewards_coins: number;
    reversed_rewards_count: number;
    reversed_rewards_coins: number;
    referrals_under_review: number;
  };
  rules: AdminReferralRewardRule[];
  attributions: AdminReferralAttributionRow[];
  rewards: AdminReferralRewardRow[];
  codes: AdminReferralCodeRow[];
  audit_logs: AdminReferralAuditLogRow[];
}

const REFERRAL_STORAGE_KEY = 'zitromarket:referral_attribution:v1';
const REFERRAL_SESSION_KEY = 'zitromarket:referral_session:v1';
const REFERRAL_TTL_MS = 14 * 24 * 60 * 60 * 1000; // 14 days

export function normalizeReferralCodeInput(raw: string | null | undefined): string {
  if (!raw) return '';
  return raw.trim().toUpperCase().replace(/[^A-Z0-9-]/g, '').slice(0, 24);
}

export function getOrCreateReferralSessionId(): string {
  if (typeof window === 'undefined') return 'server-session';
  try {
    let sid = window.localStorage.getItem(REFERRAL_SESSION_KEY);
    if (!sid || sid.length < 8) {
      sid = 'zref_' + Math.random().toString(36).slice(2, 12) + '_' + Date.now().toString(36);
      window.localStorage.setItem(REFERRAL_SESSION_KEY, sid);
    }
    return sid;
  } catch {
    return 'zref_fallback_' + Date.now();
  }
}

export function getPrivacySafeDeviceSignal(): string {
  if (typeof window === 'undefined' || typeof navigator === 'undefined') return '';
  const parts = [
    navigator.language || '',
    Intl.DateTimeFormat().resolvedOptions().timeZone || '',
    typeof screen !== 'undefined' ? `${screen.width}x${screen.height}` : '',
  ];
  return parts.join('|');
}

export function storeReferralAttribution(
  code: string,
  method: 'link' | 'manual_code' = 'link',
  landingPath = '/auth'
): StoredReferralCapture | null {
  const clean = normalizeReferralCodeInput(code);
  if (!clean || clean.length < 4) return null;
  const payload: StoredReferralCapture = {
    code: clean,
    method,
    capturedAt: Date.now(),
    landingPath,
  };
  if (typeof window !== 'undefined') {
    try {
      window.localStorage.setItem(REFERRAL_STORAGE_KEY, JSON.stringify(payload));
    } catch {
      // ignore storage errors
    }
  }
  return payload;
}

export function getStoredReferralAttribution(): StoredReferralCapture | null {
  if (typeof window === 'undefined') return null;
  try {
    const raw = window.localStorage.getItem(REFERRAL_STORAGE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<StoredReferralCapture>;
    const clean = normalizeReferralCodeInput(parsed.code);
    if (!clean || typeof parsed.capturedAt !== 'number') {
      window.localStorage.removeItem(REFERRAL_STORAGE_KEY);
      return null;
    }
    if (Date.now() - parsed.capturedAt > REFERRAL_TTL_MS) {
      window.localStorage.removeItem(REFERRAL_STORAGE_KEY);
      return null;
    }
    return {
      code: clean,
      method: parsed.method === 'manual_code' ? 'manual_code' : 'link',
      capturedAt: parsed.capturedAt,
      landingPath: typeof parsed.landingPath === 'string' ? parsed.landingPath : '/auth',
    };
  } catch {
    return null;
  }
}

export function clearStoredReferralAttribution(): void {
  if (typeof window === 'undefined') return;
  try {
    window.localStorage.removeItem(REFERRAL_STORAGE_KEY);
  } catch {
    // ignore
  }
}

/**
 * Captures `?ref=CODE` from the current browser URL (if present), persists it
 * across navigation/redirects, and records a deduplicated link visit.
 */
export async function captureReferralFromCurrentUrl(): Promise<StoredReferralCapture | null> {
  if (typeof window === 'undefined') return null;
  try {
    const params = new URLSearchParams(window.location.search);
    const rawRef = params.get('ref') || params.get('referral');
    const clean = normalizeReferralCodeInput(rawRef);
    if (!clean || clean.length < 4) {
      return getStoredReferralAttribution();
    }

    const stored = storeReferralAttribution(clean, 'link', window.location.pathname || '/');
    const sessionId = getOrCreateReferralSessionId();
    const deviceSignal = getPrivacySafeDeviceSignal();

    await (supabase as any).rpc('record_referral_link_visit', {
      p_code: clean,
      p_session_id: sessionId,
      p_landing_path: window.location.pathname || '/auth',
      p_device_signal: deviceSignal || null,
    });

    return stored;
  } catch {
    return getStoredReferralAttribution();
  }
}

/**
 * Validates a referral code server-side without committing attribution.
 */
export async function validateReferralCode(code: string): Promise<{
  valid: boolean;
  code?: string;
  referrer_display_name?: string;
  error?: string;
  message?: string;
}> {
  const clean = normalizeReferralCodeInput(code);
  if (!clean || clean.length < 4) {
    return { valid: false, error: 'INVALID_CODE', message: 'Please enter a valid referral code.' };
  }
  const { data, error } = await (supabase as any).rpc('validate_referral_code', {
    p_code: clean,
  });
  if (error) throw new Error(error.message);
  return data;
}

/**
 * Commits a referral attribution for an authenticated user and clears local storage
 * once accepted or permanently locked.
 */
export async function commitReferralAttribution(
  userId: string,
  code: string,
  method: 'link' | 'manual_code' = 'link'
): Promise<any> {
  const clean = normalizeReferralCodeInput(code);
  if (!clean) throw new Error('Referral code is required');

  const deviceSignal = getPrivacySafeDeviceSignal();
  const { data, error } = await (supabase as any).rpc('commit_referral_attribution', {
    p_referred_user_id: userId,
    p_code: clean,
    p_method: method,
    p_device_signal: deviceSignal || null,
    p_network_signal: null,
  });

  if (error) {
    // If attribution is already locked or account is pre-existing, clear stale storage
    if (
      /ATTRIBUTION_LOCKED|EXISTING_ACCOUNT_NOT_ELIGIBLE|SELF_REFERRAL_FORBIDDEN/i.test(error.message)
    ) {
      clearStoredReferralAttribution();
    }
    throw new Error(error.message);
  }

  clearStoredReferralAttribution();
  return data;
}

/**
 * Automatically finalizes any pending pre-registration referral code stored in browser storage
 * once the user is authenticated (e.g. after OTP verification or email callback).
 */
export async function syncPendingReferralAttribution(userId: string | undefined): Promise<boolean> {
  if (!userId) return false;
  const pending = getStoredReferralAttribution();
  if (!pending) return false;

  try {
    await commitReferralAttribution(userId, pending.code, pending.method);
    return true;
  } catch {
    return false;
  }
}

/**
 * Fetches the authenticated user's complete referral dashboard and onboarding progress.
 */
export async function fetchMyReferralDashboard(): Promise<MyReferralDashboardData> {
  const { data, error } = await (supabase as any).rpc('get_my_referral_dashboard');
  if (error) throw new Error(error.message);
  return data as MyReferralDashboardData;
}

/**
 * Fetches the Admin Command Center referral overview, rules, attributions, rewards, and audit logs.
 */
export async function adminFetchReferralOverview(params?: {
  search?: string;
  riskFilter?: string;
  limit?: number;
  offset?: number;
}): Promise<AdminReferralOverviewData> {
  const { data, error } = await (supabase as any).rpc('admin_get_referral_overview', {
    p_search: params?.search || null,
    p_risk_filter: params?.riskFilter || 'all',
    p_limit: params?.limit ?? 50,
    p_offset: params?.offset ?? 0,
  });
  if (error) throw new Error(error.message);
  return data as AdminReferralOverviewData;
}

/**
 * Updates a referral reward rule in the Admin Command Center.
 */
export async function adminUpdateReferralRewardRule(params: {
  ruleId: string;
  rewardCoins: number;
  isEnabled: boolean;
  productThreshold?: number;
  minSubscriptionAmount?: number;
  requiresManualReview?: boolean;
  autoHoldOnRisk?: boolean;
  adminNotes?: string;
  reason: string;
}): Promise<AdminReferralRewardRule> {
  const { data, error } = await (supabase as any).rpc('admin_update_referral_reward_rule', {
    p_rule_id: params.ruleId,
    p_reward_coins: params.rewardCoins,
    p_is_enabled: params.isEnabled,
    p_product_threshold: params.productThreshold ?? 6,
    p_min_subscription_amount: params.minSubscriptionAmount ?? 0,
    p_requires_manual_review: params.requiresManualReview ?? false,
    p_auto_hold_on_risk: params.autoHoldOnRisk ?? true,
    p_admin_notes: params.adminNotes ?? null,
    p_reason: params.reason,
  });
  if (error) throw new Error(error.message);
  return data as AdminReferralRewardRule;
}

/**
 * Approves or rejects a held / under-review referral reward.
 */
export async function adminReviewReferralReward(
  rewardId: string,
  decision: 'approve' | 'reject',
  reason: string
): Promise<any> {
  const { data, error } = await (supabase as any).rpc('admin_review_referral_reward', {
    p_reward_id: rewardId,
    p_decision: decision,
    p_reason: reason,
  });
  if (error) throw new Error(error.message);
  return data;
}

/**
 * Reverses a credited referral reward through a compensating wallet transaction.
 */
export async function adminReverseReferralReward(
  rewardId: string,
  reason: string
): Promise<any> {
  const { data, error } = await (supabase as any).rpc('admin_reverse_referral_reward', {
    p_reward_id: rewardId,
    p_reason: reason,
  });
  if (error) throw new Error(error.message);
  return data;
}

/**
 * Updates the fraud/risk classification of a referral attribution and optionally suspends the referrer's code.
 */
export async function adminUpdateReferralRiskStatus(params: {
  attributionId: string;
  riskClassification: ReferralRiskClassification;
  reason: string;
  suspendReferrerCode?: boolean;
}): Promise<any> {
  const { data, error } = await (supabase as any).rpc('admin_update_referral_risk_status', {
    p_attribution_id: params.attributionId,
    p_risk_classification: params.riskClassification,
    p_reason: params.reason,
    p_suspend_referrer_code: params.suspendReferrerCode ?? false,
  });
  if (error) throw new Error(error.message);
  return data;
}

/**
 * Suspends or reactivates a referral code.
 */
export async function adminSetReferralCodeStatus(
  codeId: string,
  status: 'active' | 'suspended',
  reason: string
): Promise<any> {
  const { data, error } = await (supabase as any).rpc('admin_set_referral_code_status', {
    p_code_id: codeId,
    p_status: status,
    p_reason: reason,
  });
  if (error) throw new Error(error.message);
  return data;
}

export function formatMilestoneLabel(key: ReferralMilestoneKey | string): string {
  switch (key) {
    case 'registered':
      return 'Account Registered';
    case 'profile_completed':
      return 'Business Profile Completed';
    case 'onboarding_6_products':
      return '6 Active Products Published';
    case 'subscription_confirmed':
      return 'Confirmed Paid Subscription';
    default:
      return key.replace(/_/g, ' ');
  }
}

export function buildReferralShareMessage(referralLink: string, code: string): {
  shareText: string;
  whatsappUrl: string;
} {
  const shareText = `Join Zitro Market, create your business presence, upload your products, and grow your visibility. Use my referral link (${referralLink}) or code (${code}) when you register.`;
  const whatsappUrl = `https://wa.me/?text=${encodeURIComponent(shareText)}`;
  return { shareText, whatsappUrl };
}
