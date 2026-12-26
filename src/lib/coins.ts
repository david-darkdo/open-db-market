import { supabase } from '@/integrations/supabase/client';

export interface WalletSummary {
  wallet_id?: string;
  user_id: string;
  wallet_type: 'personal' | 'business';
  seller_id?: string | null;
  billing_country_code?: string | null;
  billing_country_confirmed_at?: string | null;
  purchase_hold?: boolean;
  purchase_hold_reason?: string | null;
  balance: number;
  reserved_balance: number;
  spendable_balance: number;
  purchased_balance: number;
  free_balance: number;
  expired_coins?: number;
  next_expiring_at?: string | null;
  next_expiring_coins?: number;
  total_purchased: number;
  total_earned: number;
  total_received: number;
  total_spent: number;
  status: 'active' | 'frozen' | 'closed' | 'none';
  created_at?: string;
  updated_at?: string;
}

export interface CoinTransaction {
  id: string;
  transaction_type: string;
  user_id: string;
  beneficiary_user_id?: string | null;
  amount: number;
  status: 'pending' | 'completed' | 'failed' | 'cancelled' | 'reversed';
  idempotency_key: string;
  reference?: string | null;
  reversal_of_transaction_id?: string | null;
  metadata: Record<string, any>;
  created_at: string;
}

export interface CoinLedgerEntry {
  id: string;
  transaction_id: string;
  account_type: string;
  wallet_id?: string | null;
  user_id?: string | null;
  entry_type: 'debit' | 'credit';
  amount: number;
  currency_code?: string;
  created_at: string;
}

export interface CoinPackage {
  id: string;
  title: string;
  coin_amount: number;
  bonus_coins: number;
  currency_code: string;
  price_amount: number;
  badge_text?: string | null;
  is_popular: boolean;
  is_active: boolean;
  sort_order: number;
}

export interface CoinCurrencyRate {
  id: string;
  country_code: string;
  country_name?: string;
  currency_code: string;
  currency_symbol: string;
  price_per_coin: number;
  min_coins_purchase: number;
  max_coins_purchase: number | null;
  is_active: boolean;
  purchases_enabled?: boolean;
  promotions_enabled?: boolean;
  effective_from: string;
  effective_to?: string | null;
}

export interface CoinEligibilityState {
  wallet_type: 'personal' | 'business';
  billing_country_code: string | null;
  billing_country_confirmed: boolean;
  billing_country_confirmed_at?: string | null;
  requires_country_confirmation: boolean;
  active_rate: CoinCurrencyRate | null;
  purchases_enabled: boolean;
  promotions_enabled: boolean;
  eligible_countries: CoinCurrencyRate[];
}

export type CoinClickActionKey = 'whatsapp_contact' | 'website' | 'social';

export interface CoinClickPricingRule {
  id: string;
  country_code: string;
  action_key: CoinClickActionKey;
  display_name: string;
  description?: string | null;
  coin_cost: number | null;
  is_active: boolean;
  effective_from: string;
  effective_to?: string | null;
}

export interface CoinPromotionTier {
  id: string;
  country_code: string;
  tuner_step_order: number;
  click_price_fiat: number;
  click_coin_cost: number | null;
  refresh_interval_hours: number | null;
  tier_code: string;
  tier_label: string;
  ring_key: string;
  banner_label: string;
  is_active: boolean;
  effective_from?: string;
  effective_to?: string | null;
}

export const NIGERIA_PROMOTION_REFRESH_HOURS: readonly number[] = [
  48, 46, 43, 41, 38, 36, 33, 31, 28, 26,
  23, 21, 18, 16, 13, 11, 8, 6, 3, 1,
] as const;

export const PROMOTION_ZONE_ICON_MAP: Record<string, string | null> = {
  entry_promotion: null,
  engraved_gold_priority: 'boxes',
  rose_gold_featured: 'package-check',
  imperial_gold_spotlight: 'gem',
  imperial_crown_sovereign: 'crown',
};

export function resolvePromotionTierIconKey(tierCode?: string | null): string | null {
  if (!tierCode) return null;
  return Object.prototype.hasOwnProperty.call(PROMOTION_ZONE_ICON_MAP, tierCode)
    ? PROMOTION_ZONE_ICON_MAP[tierCode]
    : null;
}

/**
 * Restore a seller's last saved account-wide CPC choice only when that exact
 * click price is still active for the current billing country. Otherwise use
 * the configured Nigerian Entry Promotion (₦50) when available, then the
 * first active configured tier. No tier pricing is invented client-side.
 */
export function resolveRestoredPromotionTunerIndex(
  tiers: CoinPromotionTier[],
  saved: Pick<AccountPromotionRecord, 'country_code' | 'click_price_fiat'> | null,
  countryCode?: string | null,
): number {
  const country = (countryCode || '').trim().toUpperCase();
  if (saved && country && saved.country_code?.toUpperCase() === country) {
    const savedIndex = tiers.findIndex((tier) =>
      tier.is_active &&
      tier.country_code?.toUpperCase() === country &&
      Number(tier.click_price_fiat) === Number(saved.click_price_fiat)
    );
    if (savedIndex >= 0) return savedIndex;
  }

  const entryIndex = tiers.findIndex((tier) =>
    tier.is_active &&
    tier.tier_code === 'entry_promotion' &&
    Number(tier.click_price_fiat) === 50 &&
    (!country || tier.country_code?.toUpperCase() === country)
  );
  if (entryIndex >= 0) return entryIndex;

  const firstActiveIndex = tiers.findIndex((tier) =>
    tier.is_active && (!country || tier.country_code?.toUpperCase() === country)
  );
  return firstActiveIndex >= 0 ? firstActiveIndex : 0;
}

export interface PromotionTunerStepSpec {
  tuner_step_order: number;
  click_price_fiat: number;
  click_coin_cost: number;
  refresh_interval_hours: number;
  tier_code: string;
  tier_label: string;
  ring_key: string;
  banner_label: string;
  is_active: boolean;
}

export function buildNigeriaPromotionTunerSpec(): PromotionTunerStepSpec[] {
  return NIGERIA_PROMOTION_REFRESH_HOURS.map((refreshHours, index) => {
    const step = index + 1;
    const clickPriceFiat = step * 50;
    if (step <= 5) {
      return {
        tuner_step_order: step,
        click_price_fiat: clickPriceFiat,
        click_coin_cost: step,
        refresh_interval_hours: refreshHours,
        tier_code: 'entry_promotion',
        tier_label: 'Entry Promotion',
        ring_key: 'none',
        banner_label: '',
        is_active: true,
      };
    }
    if (step <= 10) {
      return {
        tuner_step_order: step,
        click_price_fiat: clickPriceFiat,
        click_coin_cost: step,
        refresh_interval_hours: refreshHours,
        tier_code: 'engraved_gold_priority',
        tier_label: 'Engraved Gold Priority',
        ring_key: 'engraved_gold',
        banner_label: 'Priority Discovery',
        is_active: true,
      };
    }
    if (step <= 15) {
      return {
        tuner_step_order: step,
        click_price_fiat: clickPriceFiat,
        click_coin_cost: step,
        refresh_interval_hours: refreshHours,
        tier_code: 'rose_gold_featured',
        tier_label: 'Rose Gold Featured',
        ring_key: 'rose_gold',
        banner_label: 'Featured Placement',
        is_active: true,
      };
    }
    if (step <= 19) {
      return {
        tuner_step_order: step,
        click_price_fiat: clickPriceFiat,
        click_coin_cost: step,
        refresh_interval_hours: refreshHours,
        tier_code: 'imperial_gold_spotlight',
        tier_label: 'Imperial Gold Spotlight',
        ring_key: 'gold_dark',
        banner_label: 'Top Discovery Spotlight',
        is_active: true,
      };
    }
    return {
      tuner_step_order: step,
      click_price_fiat: clickPriceFiat,
      click_coin_cost: step,
      refresh_interval_hours: refreshHours,
      tier_code: 'imperial_crown_sovereign',
      tier_label: 'Imperial Crown Sovereign',
      ring_key: 'double_gold',
      banner_label: 'Imperial Crown Sovereign',
      is_active: true,
    };
  });
}

export interface CoinPromotionTunerConfig {
  country_code: string | null;
  currency_code?: string | null;
  currency_symbol?: string | null;
  price_per_coin?: number | null;
  promotions_enabled: boolean;
  requires_country_confirmation: boolean;
  configured_active_count: number;
  tiers: CoinPromotionTier[];
}

export type CampaignObjective = 'showroom_promotion' | 'product_card_promotion';
export type CampaignGeoScopeLevel = 'locality' | 'city' | 'region' | 'country';

export interface CoinCampaignRule {
  id: string;
  country_code: string;
  objective: CampaignObjective;
  geo_scope_level: CampaignGeoScopeLevel;
  min_starting_coins_base: number | null;
  per_product_coins_increment: number;
  max_products_allowed: number;
  click_coin_cost: number | null;
  quote_ttl_minutes: number;
  is_active: boolean;
  effective_from: string;
  effective_to?: string | null;
}

export interface CoinCampaignQuoteResult {
  quote_id: string;
  required_starting_coins: number;
  estimated_click_coin_cost: number;
  geo_scope_level: CampaignGeoScopeLevel;
  expires_at: string;
  pricing_snapshot: Record<string, any>;
  spendable_balance: number;
  has_sufficient_coins: boolean;
}

export interface CoinActivityRule {
  id: string;
  activity_key: string;
  name: string;
  description?: string | null;
  rule_kind: 'cost' | 'reward';
  coin_amount: number;
  is_active: boolean;
  country_code: string;
  effective_from: string;
  effective_to?: string | null;
}

export type CoinPurchaseOrderStatus =
  | 'pending'
  | 'proof_submitted'
  | 'under_review'
  | 'awaiting_second_review'
  | 'completed'
  | 'rejected'
  | 'cancelled'
  | 'expired'
  | 'processing'
  | 'failed';

export interface CoinPurchaseOrder {
  id: string;
  user_id: string;
  package_id?: string | null;
  is_custom_amount?: boolean;
  country_code?: string | null;
  locked_rate_per_coin?: number | null;
  rate_locked_until?: string | null;
  coins_purchased: number;
  bonus_coins: number;
  total_coins: number;
  currency_code: string;
  price_amount: number;
  payment_channel: string;
  payment_reference: string;
  customer_narration?: string | null;
  status: CoinPurchaseOrderStatus;
  proof_media_id?: string | null;
  proof_submitted_at?: string | null;
  claimed_by?: string | null;
  claimed_at?: string | null;
  first_reviewed_by?: string | null;
  first_reviewed_at?: string | null;
  second_reviewed_by?: string | null;
  second_reviewed_at?: string | null;
  requires_second_review?: boolean;
  verified_at?: string | null;
  verified_by?: string | null;
  verified_amount?: number | null;
  verified_currency?: string | null;
  calculated_coins?: number | null;
  uncredited_fiat_remainder?: number | null;
  discrepancy_coins?: number | null;
  discrepancy_review_required?: boolean;
  discrepancy_status?: string | null;
  bank_settlement_reference?: string | null;
  rejection_reason?: string | null;
  sla_45m_notified_at?: string | null;
  sla_1h_customer_notified_at?: string | null;
  sla_2h_owner_escalated_at?: string | null;
  credit_transaction_id?: string | null;
  verification_notes?: string | null;
  bank_verified?: boolean;
  bank_verification_source?: string | null;
  bank_verified_at?: string | null;
  bank_verified_amount?: number | null;
  bank_verified_currency?: string | null;
  approval_source?: string | null;
  auto_approval_enabled_snapshot?: boolean | null;
  auto_approval_duration_seconds?: number | null;
  auto_approval_started_at?: string | null;
  auto_approval_eligible_at?: string | null;
  auto_approval_error?: string | null;
  created_at: string;
  updated_at: string;
  coin_packages?: CoinPackage | null;
  package?: CoinPackage | null;
  media_assets?: {
    id: string;
    public_url?: string | null;
    storage_path?: string | null;
    provider?: string | null;
  } | null;
  profiles?: {
    display_name?: string | null;
    account_name?: string | null;
    store_name?: string | null;
    email?: string | null;
    phone?: string | null;
    wallet_type?: string | null;
  } | null;
}

export interface CoinOverviewMetrics {
  total_wallets: number;
  business_wallets?: number;
  personal_wallets?: number;
  total_circulating_balance: number;
  total_reserved_balance: number;
  purchased_coins_outstanding_liability?: number;
  free_coins_outstanding?: number;
  cash_received_ngn?: number;
  total_coins_purchased: number;
  total_coins_rewarded: number;
  total_coins_spent: number;
  total_coins_expired?: number;
  total_transactions_count: number;
  pending_purchase_orders: number;
  review_queue_orders?: number;
  second_review_orders?: number;
  failed_purchase_orders: number;
  flagged_discrepancies?: number;
  stuck_reservations?: number;
  pending_outbox_events?: number;
  dlq_outbox_events?: number;
}

export interface CoinAuditEntry {
  id: string;
  admin_id: string;
  action: string;
  target_type: string;
  target_id: string;
  previous_data: any;
  new_data: any;
  reason: string;
  created_at: string;
}

export interface CoinAdminAccess {
  authenticated: boolean;
  user_id?: string;
  is_owner: boolean;
  is_payment_reviewer: boolean;
  is_support: boolean;
  roles: string[];
}

export interface CoinEmergencyFlags {
  coin_issuance_frozen: boolean;
  coin_spending_frozen: boolean;
  coin_purchases_held: boolean;
  coin_live_click_charging_enabled?: boolean;
  details?: Record<string, { enabled: boolean; reason?: string | null; updated_at?: string | null }>;
}

export interface CoinStaffRoleEntry {
  id: string;
  user_id: string;
  email?: string | null;
  display_name?: string | null;
  role: 'owner' | 'payment_reviewer' | 'support';
  is_active: boolean;
  reason: string;
  created_at: string;
  revoked_at?: string | null;
}

// ----------------------------------------------------
// Pure Spec 1 Financial & Purchase Calculators
// ----------------------------------------------------

export interface CustomPurchaseCalculation {
  valid: boolean;
  coins: number;
  amount: number;
  error?: string;
}

/**
 * Pure 1:1 whole-coin calculator matching `create_coin_purchase_order`:
 * - Exact minor-unit arithmetic avoids floating-point drift on decimal rates (e.g. $0.10/coin).
 * - Rejects non-divisible fiat amounts without silent rounding or flooring.
 * - Enforces rate min_coins_purchase with no arbitrary maximum cap.
 */
export function calculateCustomCoinPurchase(params: {
  mode: 'by_amount' | 'by_coins';
  inputValue: number;
  pricePerCoin: number;
  minCoins: number;
  maxCoins?: number | null;
  currencySymbol?: string;
}): CustomPurchaseCalculation {
  const { mode, inputValue, pricePerCoin, minCoins, maxCoins = null, currencySymbol = '₦' } = params;
  if (!Number.isFinite(pricePerCoin) || pricePerCoin <= 0) {
    return { valid: false, coins: 0, amount: 0, error: 'Active currency rate is unavailable.' };
  }
  if (!Number.isFinite(inputValue) || inputValue <= 0) {
    return { valid: false, coins: 0, amount: 0, error: 'Enter a positive whole-coin purchase value.' };
  }

  const rateMinor = Math.round(pricePerCoin * 100);
  if (mode === 'by_coins') {
    if (!Number.isInteger(inputValue)) {
      return { valid: false, coins: 0, amount: 0, error: 'Coins must be a whole integer.' };
    }
    if (inputValue < minCoins) {
      return {
        valid: false,
        coins: inputValue,
        amount: Number(((inputValue * rateMinor) / 100).toFixed(2)),
        error: `Minimum purchase is ${minCoins.toLocaleString()} coins (${currencySymbol}${((minCoins * rateMinor) / 100).toLocaleString()}).`,
      };
    }
    if (maxCoins != null && inputValue > maxCoins) {
      return {
        valid: false,
        coins: inputValue,
        amount: Number(((inputValue * rateMinor) / 100).toFixed(2)),
        error: `Maximum purchase is ${maxCoins.toLocaleString()} coins (${currencySymbol}${((maxCoins * rateMinor) / 100).toLocaleString()}).`,
      };
    }
    return {
      valid: true,
      coins: inputValue,
      amount: Number(((inputValue * rateMinor) / 100).toFixed(2)),
    };
  }

  const amountMinor = Math.round(inputValue * 100);
  if (Math.abs(amountMinor - inputValue * 100) > 1e-6) {
    return {
      valid: false,
      coins: 0,
      amount: inputValue,
      error: `Amount must be a clean multiple of ${currencySymbol}${pricePerCoin.toLocaleString()} per coin.`,
    };
  }
  if (rateMinor <= 0 || amountMinor % rateMinor !== 0) {
    return {
      valid: false,
      coins: 0,
      amount: inputValue,
      error: `Amount must be an exact multiple of ${currencySymbol}${pricePerCoin.toLocaleString()} per coin (whole coins only; no silent rounding).`,
    };
  }
  const coins = Math.trunc(amountMinor / rateMinor);
  if (coins < minCoins) {
    return {
      valid: false,
      coins,
      amount: inputValue,
      error: `Minimum purchase is ${minCoins.toLocaleString()} coins (${currencySymbol}${((minCoins * rateMinor) / 100).toLocaleString()}).`,
    };
  }
  if (maxCoins != null && coins > maxCoins) {
    return {
      valid: false,
      coins,
      amount: inputValue,
      error: `Maximum purchase is ${maxCoins.toLocaleString()} coins (${currencySymbol}${((maxCoins * rateMinor) / 100).toLocaleString()}).`,
    };
  }
  return { valid: true, coins, amount: Number((amountMinor / 100).toFixed(2)) };
}

export interface BankVerificationPreview {
  calculatedCoins: number;
  uncreditedFiatRemainder: number;
  discrepancyCoins: number;
  discrepancyReviewRequired: boolean;
  requiresSecondReview: boolean;
}

/**
 * Pure mirror of `verify_and_credit_purchase_order`:
 * - Floors verified fiat received by locked rate into whole coins.
 * - Preserves any non-divisible fiat remainder explicitly.
 * - Flags absolute discrepancy > 20 coins for review (non-blocking).
 * - Requires independent second review when verified or expected NGN >= 100,000.
 */
export function calculateBankVerificationDiscrepancy(params: {
  expectedAmount: number;
  expectedCoins: number;
  lockedRatePerCoin: number;
  verifiedAmount: number;
  currencyCode?: string;
}): BankVerificationPreview {
  const rateMinor = Math.round(params.lockedRatePerCoin * 100);
  const verifiedMinor = Math.round(params.verifiedAmount * 100);
  const calculatedCoins = rateMinor > 0 && verifiedMinor > 0 ? Math.floor(verifiedMinor / rateMinor) : 0;
  const remainderMinor = verifiedMinor - calculatedCoins * rateMinor;
  const uncreditedFiatRemainder = Number((Math.max(0, remainderMinor) / 100).toFixed(2));
  const discrepancyCoins = calculatedCoins - Number(params.expectedCoins || 0);
  const discrepancyReviewRequired = Math.abs(discrepancyCoins) > 20;
  const currency = (params.currencyCode || 'NGN').toUpperCase();
  const requiresSecondReview =
    currency === 'NGN' && (params.verifiedAmount >= 100000 || params.expectedAmount >= 100000);

  return {
    calculatedCoins,
    uncreditedFiatRemainder,
    discrepancyCoins,
    discrepancyReviewRequired,
    requiresSecondReview,
  };
}

// ----------------------------------------------------
// User Wallet Methods
// ----------------------------------------------------

export async function fetchWalletSummary(userId: string): Promise<WalletSummary> {
  const { data, error } = await supabase.rpc('get_wallet_summary' as any, { p_user_id: userId });
  if (error) {
    console.error('Failed to get wallet summary:', error);
    return {
      user_id: userId,
      wallet_type: 'personal',
      balance: 0,
      reserved_balance: 0,
      spendable_balance: 0,
      purchased_balance: 0,
      free_balance: 0,
      total_purchased: 0,
      total_earned: 0,
      total_received: 0,
      total_spent: 0,
      purchase_hold: false,
      status: 'active',
    };
  }
  return data as WalletSummary;
}

export async function fetchUserCoinTransactions(userId: string, limit: number = 50): Promise<CoinTransaction[]> {
  const { data, error } = await supabase
    .from('coin_transactions' as any)
    .select('*')
    .or(`user_id.eq.${userId},beneficiary_user_id.eq.${userId}`)
    .order('created_at', { ascending: false })
    .limit(limit);

  if (error) {
    console.error('Failed to fetch transactions:', error);
    return [];
  }
  return (data || []) as unknown as CoinTransaction[];
}

export async function fetchActiveCoinPackages(): Promise<CoinPackage[]> {
  const { data, error } = await supabase
    .from('coin_packages' as any)
    .select('*')
    .eq('is_active', true)
    .order('sort_order', { ascending: true });

  if (error) {
    console.error('Failed to fetch coin packages:', error);
    return [];
  }
  return (data || []) as unknown as CoinPackage[];
}

export function isEffectiveActiveRow(
  row: { is_active?: boolean; effective_from?: string | null; effective_to?: string | null },
  nowMs: number = Date.now()
): boolean {
  if (!row.is_active) return false;
  if (row.effective_from && new Date(row.effective_from).getTime() > nowMs) return false;
  if (row.effective_to && new Date(row.effective_to).getTime() <= nowMs) return false;
  return true;
}

export async function fetchActiveCurrencyRates(): Promise<CoinCurrencyRate[]> {
  const { data, error } = await supabase
    .from('coin_currency_rates' as any)
    .select('*')
    .eq('is_active', true)
    .is('effective_to', null)
    .order('country_code', { ascending: true });

  if (error) {
    console.error('Failed to fetch currency rates:', error);
    return [];
  }
  const nowMs = Date.now();
  return ((data || []) as unknown as CoinCurrencyRate[]).filter((r) => isEffectiveActiveRow(r, nowMs));
}

export async function fetchConfiguredCurrencyRates(): Promise<CoinCurrencyRate[]> {
  return fetchActiveCurrencyRates();
}

export async function adminFetchAllCurrencyRates(): Promise<CoinCurrencyRate[]> {
  const { data, error } = await supabase
    .from('coin_currency_rates' as any)
    .select('*')
    .order('is_active', { ascending: false })
    .order('effective_from', { ascending: false })
    .order('country_code', { ascending: true });

  if (error) {
    console.error('Failed to fetch all currency rates:', error);
    return [];
  }
  return (data || []) as unknown as CoinCurrencyRate[];
}

export async function fetchMyCoinEligibility(): Promise<CoinEligibilityState> {
  const { data, error } = await supabase.rpc('get_my_coin_eligibility' as any);
  if (error) throw error;
  return data as CoinEligibilityState;
}

export async function confirmWalletBillingCountry(countryCode: string): Promise<WalletSummary> {
  const { data, error } = await supabase.rpc('confirm_wallet_billing_country' as any, {
    p_country_code: countryCode.trim().toUpperCase(),
  });
  if (error) throw error;
  return data as WalletSummary;
}

export async function fetchPromotionTunerConfig(countryCode?: string | null): Promise<CoinPromotionTunerConfig> {
  const { data, error } = await supabase.rpc('get_promotion_tuner_config' as any, {
    p_country_code: countryCode ? countryCode.trim().toUpperCase() : null,
  });
  if (error) throw error;
  return data as CoinPromotionTunerConfig;
}

export async function fetchActiveClickPricing(countryCode: string = 'NG'): Promise<CoinClickPricingRule[]> {
  const { data, error } = await supabase
    .from('coin_click_pricing' as any)
    .select('*')
    .eq('country_code', countryCode.trim().toUpperCase())
    .eq('is_active', true)
    .is('effective_to', null)
    .order('action_key', { ascending: true });

  if (error) {
    console.error('Failed to fetch active click pricing:', error);
    return [];
  }
  const nowMs = Date.now();
  return ((data || []) as unknown as CoinClickPricingRule[]).filter((r) => isEffectiveActiveRow(r, nowMs));
}

export async function fetchActiveCampaignRules(countryCode: string = 'NG'): Promise<CoinCampaignRule[]> {
  const { data, error } = await supabase
    .from('coin_campaign_rules' as any)
    .select('*')
    .eq('country_code', countryCode.trim().toUpperCase())
    .eq('is_active', true)
    .is('effective_to', null);

  if (error) {
    console.error('Failed to fetch active campaign rules:', error);
    return [];
  }
  const nowMs = Date.now();
  return ((data || []) as unknown as CoinCampaignRule[]).filter((r) => isEffectiveActiveRow(r, nowMs));
}

export async function createCampaignQuote(params: {
  objective: CampaignObjective;
  targetCountryCode: string;
  targetRegionId?: string | null;
  targetCityId?: string | null;
  targetLocalityId?: string | null;
  targetCategoryId: string;
  productQuantity: number;
  selectedListingIds: string[];
}): Promise<CoinCampaignQuoteResult> {
  const { data, error } = await supabase.rpc('create_campaign_quote' as any, {
    p_objective: params.objective,
    p_target_country_code: params.targetCountryCode,
    p_target_region_id: params.targetRegionId || null,
    p_target_city_id: params.targetCityId || null,
    p_target_locality_id: params.targetLocalityId || null,
    p_target_category_id: params.targetCategoryId,
    p_product_quantity: params.productQuantity,
    p_selected_listing_ids: params.selectedListingIds,
  });
  if (error) throw error;
  return data as CoinCampaignQuoteResult;
}

export async function launchCoinCampaign(params: {
  quoteId: string;
  budgetCoins: number;
  title?: string;
}): Promise<any> {
  const { data, error } = await supabase.rpc('launch_coin_campaign' as any, {
    p_quote_id: params.quoteId,
    p_budget_coins: params.budgetCoins,
    p_title: params.title?.trim() || null,
  });
  if (error) throw error;
  return data;
}

export async function fetchActiveActivityRules(): Promise<CoinActivityRule[]> {
  const { data, error } = await supabase
    .from('coin_activity_rules' as any)
    .select('*')
    .eq('is_active', true);

  if (error) {
    console.error('Failed to fetch activity rules:', error);
    return [];
  }
  return (data || []) as unknown as CoinActivityRule[];
}

export async function fetchCoinEmergencyFlags(): Promise<CoinEmergencyFlags> {
  const { data, error } = await supabase.rpc('get_coin_emergency_flags' as any);
  if (error) {
    return {
      coin_issuance_frozen: false,
      coin_spending_frozen: false,
      coin_purchases_held: false,
      coin_live_click_charging_enabled: false,
    };
  }
  return data as CoinEmergencyFlags;
}

// ----------------------------------------------------
// Coin Purchases & Verification (Spec 1 Lifecycle)
// ----------------------------------------------------

export async function createCoinPurchaseOrder(
  _userId: string,
  options:
    | CoinPackage
    | {
        packageId?: string;
        customAmount?: number;
        customCoins?: number;
        countryCode?: string;
        channel?: string;
        idempotencyKey?: string;
      },
  channelArg: string = 'bank_transfer'
): Promise<{
  orderId: string;
  reference: string;
  packageTitle: string;
  totalCoins: number;
  amount: number;
  currency: string;
  countryCode: string;
  lockedRatePerCoin: number;
  rateLockedUntil: string;
  receivingAccounts: Array<{
    id: string;
    bank_name: string;
    account_name: string;
    account_number: string;
    currency_code: string;
    instructions?: string | null;
  }>;
}> {
  const isLegacyPkg = 'coin_amount' in options;
  const payload = isLegacyPkg
    ? {
        p_package_id: options.id,
        p_payment_channel: channelArg,
      }
    : {
        p_package_id: options.packageId ?? null,
        p_custom_amount: options.customAmount ?? null,
        p_custom_coins: options.customCoins ?? null,
        p_country_code: options.countryCode ?? null,
        p_payment_channel: options.channel ?? channelArg,
        p_idempotency_key: options.idempotencyKey ?? null,
      };

  const { data, error } = await supabase.rpc('create_coin_purchase_order' as any, payload);

  if (error) throw error;
  const res = data as any;
  return {
    orderId: res.order_id,
    reference: res.reference,
    packageTitle: res.package_title || 'Coin Purchase',
    totalCoins: Number(res.total_coins),
    amount: Number(res.price_amount),
    currency: res.currency_code,
    countryCode: res.country_code,
    lockedRatePerCoin: Number(res.locked_rate_per_coin),
    rateLockedUntil: res.rate_locked_until,
    receivingAccounts: Array.isArray(res.receiving_accounts) ? res.receiving_accounts : [],
  };
}

export async function cancelCoinPurchaseOrder(orderId: string, reason?: string): Promise<{ success: boolean }> {
  const { error } = await supabase.rpc('cancel_coin_purchase_order' as any, {
    p_order_id: orderId,
    p_reason: reason || 'Cancelled by user before payment',
  });
  if (error) throw error;
  return { success: true };
}

export async function submitCoinPurchasePaymentProof(
  orderId: string,
  proofMediaId: string,
  narration?: string
): Promise<{ success: boolean }> {
  const { error } = await supabase.rpc('submit_coin_purchase_proof' as any, {
    p_order_id: orderId,
    p_proof_media_id: proofMediaId,
    p_customer_narration: narration || null,
  });

  if (error) throw error;
  return { success: true };
}

export async function fetchUserCoinOrders(userId: string): Promise<CoinPurchaseOrder[]> {
  const { data, error } = await supabase
    .from('coin_purchase_orders' as any)
    .select('*, coin_packages(*), media_assets:proof_media_id(*)')
    .eq('user_id', userId)
    .order('created_at', { ascending: false });

  if (error) {
    console.error('Failed to fetch user coin orders:', error);
    return [];
  }
  return (data || []) as unknown as CoinPurchaseOrder[];
}

// ----------------------------------------------------
// Subscription Coin Payment Operations
// ----------------------------------------------------

export async function reserveCoinsForSubscription(
  userId: string,
  sellerId: string,
  planId: string,
  coinAmount: number,
  fiatValue: number,
  currency: string = 'NGN',
  remainingCash: number = 0,
  paymentMode: 'full_coin' | 'partial_coin' = 'full_coin'
): Promise<{ reservationId: string; expiresAt: string }> {
  const idempotencyKey = `sub_res_${userId}_${planId}_${Date.now()}`;
  const { data, error } = await supabase.rpc('reserve_coins' as any, {
    p_user_id: userId,
    p_seller_id: sellerId,
    p_plan_id: planId,
    p_coin_amount: coinAmount,
    p_fiat_value: fiatValue,
    p_currency: currency,
    p_remaining_cash: remainingCash,
    p_payment_mode: paymentMode,
    p_idempotency_key: idempotencyKey,
  });

  if (error) throw error;
  return {
    reservationId: (data as any).id,
    expiresAt: (data as any).expires_at,
  };
}

export async function finalizeCoinSubscription(
  reservationId: string,
  paymentSubmissionId?: string
): Promise<{ success: boolean; subscriptionId: string; coinsDeducted: number }> {
  const { data, error } = await supabase.rpc('finalize_coin_subscription' as any, {
    p_reservation_id: reservationId,
    p_payment_submission_id: paymentSubmissionId || null,
  });

  if (error) throw error;
  const res = data as any;
  if (!res.success) {
    throw new Error(res.error || res.message || 'Failed to finalize coin subscription');
  }
  return {
    success: res.success,
    subscriptionId: res.subscription_id,
    coinsDeducted: res.coins_deducted,
  };
}

export async function releaseCoinReservation(
  reservationId: string,
  reason: string = 'user_cancelled'
): Promise<boolean> {
  const { data, error } = await supabase.rpc('release_coin_reservation' as any, {
    p_reservation_id: reservationId,
    p_reason: reason,
  });

  if (error) {
    console.error('Failed to release coin reservation:', error);
    return false;
  }
  return (data as any)?.success === true || data === true;
}

// ----------------------------------------------------
// Server-Enforced Activity Spending Adapter
// ----------------------------------------------------

export async function spendCoinsOnPromotion(
  userId: string,
  activityKey: string,
  entityId: string,
  entityType: 'product' | 'service',
  referenceTitle?: string
): Promise<{ success: boolean; transactionId: string; amount: number }> {
  const { data, error } = await supabase.rpc('spend_coins_for_activity' as any, {
    p_user_id: userId,
    p_activity_key: activityKey,
    p_target_id: entityId,
    p_metadata: {
      entity_type: entityType,
      reference_title: referenceTitle,
    },
  });

  if (error) throw error;
  const res = data as any;
  return {
    success: res.success,
    transactionId: res.transaction_id,
    amount: res.coins_debited,
  };
}

// ----------------------------------------------------
// Admin & Staff RBAC Command Center Methods (Spec 1)
// ----------------------------------------------------

export async function fetchCoinAdminAccess(): Promise<CoinAdminAccess> {
  const { data, error } = await supabase.rpc('get_my_coin_admin_access' as any);
  if (error) {
    return {
      authenticated: false,
      is_owner: false,
      is_payment_reviewer: false,
      is_support: false,
      roles: [],
    };
  }
  return data as CoinAdminAccess;
}

export async function adminFetchCoinOverview(): Promise<CoinOverviewMetrics> {
  const { data, error } = await supabase.rpc('admin_get_coin_overview' as any);
  if (error) throw error;
  return data as CoinOverviewMetrics;
}

export async function adminAdjustWallet(
  userId: string,
  amount: number,
  direction: 'credit' | 'debit',
  reason: string,
  reference: string,
  ownerOverride: boolean = false
): Promise<{ success: boolean; newBalance: number }> {
  const { data, error } = await supabase.rpc('admin_adjust_wallet' as any, {
    p_user_id: userId,
    p_amount: amount,
    p_direction: direction,
    p_reason: reason,
    p_reference: reference,
    p_owner_override: ownerOverride,
  });

  if (error) throw error;
  return {
    success: (data as any).success,
    newBalance: (data as any).new_balance,
  };
}

export async function adminFetchCoinOrders(statusFilter?: string): Promise<CoinPurchaseOrder[]> {
  const { data, error } = await supabase.rpc('admin_list_coin_purchase_orders' as any, {
    p_status: statusFilter && statusFilter !== 'all' ? statusFilter : null,
  });

  if (error) throw error;
  return (Array.isArray(data) ? data : []) as unknown as CoinPurchaseOrder[];
}

export async function adminClaimCoinPurchaseOrder(orderId: string): Promise<any> {
  const { data, error } = await supabase.rpc('claim_coin_purchase_order' as any, {
    p_order_id: orderId,
  });
  if (error) throw error;
  return data;
}

export async function adminVerifyCoinPurchaseOrder(
  orderId: string,
  verifiedAmount: number,
  verifiedCurrency: string,
  bankSettlementReference: string,
  notes?: string
): Promise<{
  success: boolean;
  status: string;
  order_id: string;
  total_coins?: number;
  calculated_coins?: number;
  uncredited_fiat_remainder?: number;
  discrepancy_coins?: number;
  discrepancy_review_required?: boolean;
  requires_second_review?: boolean;
  transaction_id?: string;
  message?: string;
}> {
  const { data, error } = await supabase.rpc('verify_and_credit_purchase_order' as any, {
    p_order_id: orderId,
    p_verified_amount: verifiedAmount,
    p_verified_currency: verifiedCurrency,
    p_bank_settlement_reference: bankSettlementReference,
    p_verification_notes: notes || null,
  });

  if (error) throw error;
  return data as any;
}

export async function adminConfirmSecondReviewPurchaseOrder(orderId: string, notes: string): Promise<any> {
  const { data, error } = await supabase.rpc('confirm_second_review_purchase_order' as any, {
    p_order_id: orderId,
    p_notes: notes,
  });
  if (error) throw error;
  return data;
}

export async function adminResolveOrderDiscrepancy(orderId: string, notes: string): Promise<any> {
  const { data, error } = await supabase.rpc('admin_resolve_order_discrepancy' as any, {
    p_order_id: orderId,
    p_notes: notes,
  });
  if (error) throw error;
  return data;
}

export async function adminRejectCoinPurchaseOrder(orderId: string, reason: string): Promise<any> {
  const { data, error } = await supabase.rpc('admin_reject_coin_purchase_order' as any, {
    p_order_id: orderId,
    p_reason: reason,
  });
  if (error) throw error;
  return data;
}

export async function adminClearPurchaseHold(userId: string, reason: string): Promise<any> {
  const { data, error } = await supabase.rpc('admin_clear_purchase_hold' as any, {
    p_user_id: userId,
    p_reason: reason,
  });
  if (error) throw error;
  return data;
}

export async function adminUpsertCoinRate(params: {
  countryCode: string;
  currencyCode: string;
  currencySymbol: string;
  pricePerCoin: number;
  minCoinsPurchase: number;
  maxCoinsPurchase?: number | null;
  isActive: boolean;
  purchasesEnabled?: boolean;
  promotionsEnabled?: boolean;
  reason: string;
}): Promise<any> {
  const { data, error } = await supabase.rpc('admin_upsert_coin_rate' as any, {
    p_country_code: params.countryCode,
    p_currency_code: params.currencyCode,
    p_currency_symbol: params.currencySymbol,
    p_price_per_coin: params.pricePerCoin,
    p_min_coins_purchase: params.minCoinsPurchase,
    p_is_active: params.isActive,
    p_reason: params.reason,
    p_max_coins_purchase: params.maxCoinsPurchase ?? null,
    p_purchases_enabled: params.purchasesEnabled ?? params.isActive,
    p_promotions_enabled: params.promotionsEnabled ?? params.isActive,
  });
  if (error) throw error;
  return data;
}

export async function adminFetchClickPricing(): Promise<CoinClickPricingRule[]> {
  const { data, error } = await supabase
    .from('coin_click_pricing' as any)
    .select('*')
    .is('effective_to', null)
    .order('country_code', { ascending: true })
    .order('action_key', { ascending: true });
  if (error) throw error;
  return (data || []) as unknown as CoinClickPricingRule[];
}

export async function adminUpsertCoinClickPricing(params: {
  countryCode: string;
  actionKey: CoinClickActionKey;
  coinCost: number | null;
  isActive: boolean;
  reason: string;
  displayName?: string;
  description?: string;
}): Promise<CoinClickPricingRule> {
  const { data, error } = await supabase.rpc('admin_upsert_coin_click_pricing' as any, {
    p_country_code: params.countryCode,
    p_action_key: params.actionKey,
    p_coin_cost: params.coinCost,
    p_is_active: params.isActive,
    p_reason: params.reason,
    p_display_name: params.displayName || null,
    p_description: params.description || null,
  });
  if (error) throw error;
  return data as CoinClickPricingRule;
}

export async function adminFetchPromotionTiers(countryCode: string = 'NG'): Promise<CoinPromotionTier[]> {
  const { data, error } = await supabase
    .from('coin_promotion_tiers' as any)
    .select('*')
    .eq('country_code', countryCode.trim().toUpperCase())
    .is('effective_to', null)
    .order('tuner_step_order', { ascending: true });
  if (error) throw error;
  return (data || []) as unknown as CoinPromotionTier[];
}

export async function adminUpsertCoinPromotionTier(params: {
  countryCode: string;
  clickPriceFiat: number;
  tunerStepOrder: number;
  clickCoinCost: number | null;
  refreshIntervalHours: number | null;
  tierCode: string;
  tierLabel: string;
  ringKey: string;
  bannerLabel: string;
  isActive: boolean;
  reason: string;
}): Promise<CoinPromotionTier> {
  const { data, error } = await supabase.rpc('admin_upsert_coin_promotion_tier' as any, {
    p_country_code: params.countryCode,
    p_click_price_fiat: params.clickPriceFiat,
    p_tuner_step_order: params.tunerStepOrder,
    p_click_coin_cost: params.clickCoinCost,
    p_refresh_interval_hours: params.refreshIntervalHours,
    p_tier_code: params.tierCode,
    p_tier_label: params.tierLabel,
    p_ring_key: params.ringKey,
    p_banner_label: params.bannerLabel,
    p_is_active: params.isActive,
    p_reason: params.reason,
  });
  if (error) throw error;
  return data as CoinPromotionTier;
}

export async function adminFetchCampaignRules(): Promise<CoinCampaignRule[]> {
  const { data, error } = await supabase
    .from('coin_campaign_rules' as any)
    .select('*')
    .is('effective_to', null)
    .order('country_code', { ascending: true })
    .order('objective', { ascending: true })
    .order('geo_scope_level', { ascending: true });
  if (error) throw error;
  return (data || []) as unknown as CoinCampaignRule[];
}

export interface AdminProtectionSellerRow {
  seller_id: string;
  owner_id: string;
  email: string | null;
  storefront_name: string | null;
  storefront_slug: string | null;
  mode: 'product' | 'service';
  status: string;
  country_code: string | null;
  base_plan_id: string | null;
  base_plan_name: string | null;
  products_total: number;
  products_published: number;
  services_total: number;
  services_published: number;
  latest_subscription_status: string | null;
  latest_subscription_plan: string | null;
  latest_subscription_expires_at: string | null;
  keep_showroom_active: boolean;
  keep_showroom_active_until: string | null;
  keep_showroom_active_reason: string | null;
  keep_showroom_active_updated_at: string | null;
  effective_quota: number;
}

export async function adminListSellersForProtection(): Promise<AdminProtectionSellerRow[]> {
  const { data, error } = await supabase.rpc('admin_list_sellers_for_protection' as any);
  if (error) throw error;
  return (Array.isArray(data) ? data : []) as AdminProtectionSellerRow[];
}

export async function adminSetKeepShowroomActive(params: {
  sellerId: string;
  enabled: boolean;
  planId?: string | null;
  until?: string | null;
  standardPrice?: number | null;
  standardDurationDays?: number | null;
  reason: string;
}): Promise<any> {
  const { data, error } = await supabase.rpc('admin_set_keep_showroom_active' as any, {
    p_seller_id: params.sellerId,
    p_enabled: params.enabled,
    p_plan_id: params.planId ?? null,
    p_until: params.until ?? null,
    p_standard_price: params.standardPrice ?? null,
    p_standard_duration_days: params.standardDurationDays ?? null,
    p_reason: params.reason,
  });
  if (error) throw error;
  return data;
}

export async function adminUpsertCoinCampaignRule(params: {
  countryCode: string;
  objective: CampaignObjective;
  geoScopeLevel: CampaignGeoScopeLevel;
  minStartingCoinsBase: number | null;
  perProductCoinsIncrement: number;
  maxProductsAllowed: number;
  clickCoinCost: number | null;
  isActive: boolean;
  reason: string;
}): Promise<CoinCampaignRule> {
  const { data, error } = await supabase.rpc('admin_upsert_coin_campaign_rule' as any, {
    p_country_code: params.countryCode,
    p_objective: params.objective,
    p_geo_scope_level: params.geoScopeLevel,
    p_min_starting_coins_base: params.minStartingCoinsBase,
    p_per_product_coins_increment: params.perProductCoinsIncrement,
    p_max_products_allowed: params.maxProductsAllowed,
    p_click_coin_cost: params.clickCoinCost,
    p_is_active: params.isActive,
    p_reason: params.reason,
  });
  if (error) throw error;
  return data as CoinCampaignRule;
}

export async function adminUpdateCoinPackage(params: {
  packageId: string;
  priceAmount: number;
  isPopular: boolean;
  isActive: boolean;
  reason: string;
}): Promise<any> {
  const { data, error } = await supabase.rpc('admin_update_coin_package' as any, {
    p_package_id: params.packageId,
    p_price_amount: params.priceAmount,
    p_is_popular: params.isPopular,
    p_is_active: params.isActive,
    p_reason: params.reason,
  });
  if (error) throw error;
  return data;
}

export async function adminUpdateCoinActivityRule(params: {
  ruleId: string;
  coinAmount: number;
  isActive: boolean;
  reason: string;
}): Promise<any> {
  const { data, error } = await supabase.rpc('admin_update_coin_activity_rule' as any, {
    p_rule_id: params.ruleId,
    p_coin_amount: params.coinAmount,
    p_is_active: params.isActive,
    p_reason: params.reason,
  });
  if (error) throw error;
  return data;
}

export async function adminSetCoinEmergencyFlag(key: string, enabled: boolean, reason: string): Promise<any> {
  const { data, error } = await supabase.rpc('admin_set_coin_emergency_flag' as any, {
    p_key: key,
    p_enabled: enabled,
    p_reason: reason,
  });
  if (error) throw error;
  return data;
}

export async function adminSetWalletStatus(userId: string, status: 'active' | 'frozen' | 'closed', reason: string): Promise<any> {
  const { data, error } = await supabase.rpc('admin_set_wallet_status' as any, {
    p_user_id: userId,
    p_status: status,
    p_reason: reason,
  });
  if (error) throw error;
  return data;
}

export async function adminManageStaffRole(params: {
  targetUserId: string;
  role: 'payment_reviewer' | 'support' | 'owner';
  active: boolean;
  reason: string;
}): Promise<any> {
  const { data, error } = await supabase.rpc('admin_manage_staff_role' as any, {
    p_target_user_id: params.targetUserId,
    p_role: params.role,
    p_active: params.active,
    p_reason: params.reason,
  });
  if (error) throw error;
  return data;
}

export async function adminListCoinStaffRoles(): Promise<CoinStaffRoleEntry[]> {
  const { data, error } = await supabase.rpc('admin_list_coin_staff_roles' as any);
  if (error) throw error;
  return (Array.isArray(data) ? data : []) as CoinStaffRoleEntry[];
}

export async function adminReconcileWallets(): Promise<{
  total_wallets_audited: number;
  balanced_wallets_count: number;
  mismatched_wallets_count: number;
  has_discrepancies: boolean;
  mismatches: any[];
  audited_at: string;
}> {
  const { data, error } = await supabase.rpc('admin_reconcile_all_wallets' as any);
  if (error) throw error;
  return data as any;
}

export async function adminFetchAuditLogs(limit: number = 100): Promise<CoinAuditEntry[]> {
  const { data, error } = await supabase
    .from('coin_audit_logs' as any)
    .select('*')
    .order('created_at', { ascending: false })
    .limit(limit);

  if (error) throw error;
  return (data || []) as unknown as CoinAuditEntry[];
}

const TX_TYPE_LABELS: Record<string, string> = {
  purchase: 'Coin Top-Up',
  coin_purchase: 'Coin Top-Up',
  reward: 'Platform Reward',
  onboarding_reward: 'Onboarding Milestone Reward',
  referral_reward: 'Referral Reward',
  gift_sent: 'Coin Gift Sent',
  gift_received: 'Coin Gift Received',
  transfer_sent: 'Coin Transfer Sent',
  transfer_received: 'Coin Transfer Received',
  spend: 'Wallet Spend',
  activity_spend: 'Platform Activity',
  subscription_reward: 'Subscription Bonus Coins',
  subscription_payment: 'Subscription Coin Payment',
  subscription_partial_payment: 'Subscription Coin Discount',
  promotion_spend: 'Listing Promotion',
  subscription_discount: 'Subscription Discount',
  listing_promotion: 'Listing Promotion',
  coin_expiry: 'Promotional Coin Expiry',
  legacy_cleanup: 'Legacy Balance Cleanup',
  refund: 'Coin Refund',
  reversal: 'Transaction Reversal',
  admin_adjustment: 'Owner Adjustment',
};

const ALWAYS_CREDIT_TYPES = new Set([
  'purchase',
  'coin_purchase',
  'reward',
  'subscription_reward',
  'onboarding_reward',
  'referral_reward',
  'gift_received',
  'transfer_received',
  'refund',
  'admin_adjustment',
]);

export function describeCoinTransaction(
  tx: Pick<CoinTransaction, 'transaction_type' | 'user_id' | 'beneficiary_user_id' | 'reference' | 'metadata' | 'status'>,
  currentUserId?: string
): { label: string; isCredit: boolean; detail: string } {
  const meta = (tx.metadata || {}) as Record<string, any>;
  const giftContext = typeof meta.gift_context === 'string' ? meta.gift_context : null;
  let label =
    TX_TYPE_LABELS[tx.transaction_type] ||
    tx.transaction_type.replace(/_/g, ' ').replace(/\b\w/g, (c) => c.toUpperCase());

  if (tx.transaction_type === 'gift_sent') {
    if (giftContext === 'seller_listing') {
      label = 'Gift Sent to Seller';
    } else if (giftContext === 'listing_comment' || giftContext === 'comment_reply') {
      label = 'Gift Sent to Commenter';
    }
  } else if (tx.transaction_type === 'gift_received') {
    if (giftContext === 'seller_listing') {
      label = 'Seller Gift Received';
    } else if (giftContext === 'listing_comment' || giftContext === 'comment_reply') {
      label = 'Comment Gift Received';
    }
  }

  let isCredit = ALWAYS_CREDIT_TYPES.has(tx.transaction_type);
  if (tx.transaction_type === 'reversal' || tx.transaction_type === 'legacy_cleanup') {
    isCredit =
      meta.direction === 'credit' ||
      (Boolean(currentUserId) && tx.beneficiary_user_id === currentUserId && tx.user_id !== currentUserId);
  } else if (tx.transaction_type === 'admin_adjustment' && meta.direction === 'debit') {
    isCredit = false;
  }

  const note = typeof meta.note === 'string' && meta.note.trim() ? `"${meta.note.trim()}"` : null;
  const targetName =
    typeof meta.recipient_display_name === 'string' && tx.transaction_type === 'gift_sent'
      ? `To ${meta.recipient_display_name}`
      : typeof meta.sender_display_name === 'string' && tx.transaction_type === 'gift_received'
        ? `From ${meta.sender_display_name}`
        : null;

  const parts = [targetName, note, tx.reference].filter((v): v is string => Boolean(v && v.trim()));
  const detail = parts.length > 0 ? parts.join(' • ') : '—';

  return { label, isCredit, detail };
}

export type CoinActivityGroup = 'purchases' | 'rewards' | 'gifts' | 'spent' | 'other';

export function getTransactionActivityGroup(tx: Pick<CoinTransaction, 'transaction_type' | 'metadata'>): CoinActivityGroup {
  const t = tx.transaction_type;
  if (t === 'purchase' || t === 'coin_purchase') return 'purchases';
  if (t === 'reward' || t === 'onboarding_reward' || t === 'referral_reward' || t === 'subscription_reward') {
    return 'rewards';
  }
  if (t === 'gift_received' || t === 'gift_sent') return 'gifts';
  if (t === 'spend' || t === 'activity_spend' || t === 'promotion_spend' || t === 'listing_promotion' || t === 'subscription_payment' || t === 'subscription_partial_payment') {
    return 'spent';
  }
  return 'other';
}

export function getPurchaseOrderCustomerStatusMeta(ord: Pick<CoinPurchaseOrder, 'status' | 'discrepancy_review_required' | 'rejection_reason'>): {
  label: string;
  hint: string;
  tone: 'emerald' | 'amber' | 'purple' | 'destructive' | 'slate';
} {
  switch (ord.status) {
    case 'pending':
      return {
        label: 'Awaiting Payment',
        hint: 'Transfer the exact order amount and upload your receipt to submit for verification.',
        tone: 'slate',
      };
    case 'proof_submitted':
      return {
        label: 'Receipt Submitted',
        hint: 'Your payment receipt has been received and is queued for bank settlement verification.',
        tone: 'amber',
      };
    case 'under_review':
    case 'processing':
      return {
        label: 'Under Review',
        hint: 'An authorized payment reviewer is confirming receipt in the bank settlement account.',
        tone: 'amber',
      };
    case 'awaiting_second_review':
      return {
        label: 'Verification in Progress',
        hint: 'This order requires final dual confirmation before coins are credited.',
        tone: 'purple',
      };
    case 'completed':
      return {
        label: 'Credited',
        hint: ord.discrepancy_review_required
          ? 'Verified against settled bank amount and credited to your wallet.'
          : 'Verified and credited directly to your wallet.',
        tone: 'emerald',
      };
    case 'rejected':
      return {
        label: 'Rejected',
        hint: ord.rejection_reason || 'Bank deposit could not be verified. Contact support or place a new order.',
        tone: 'destructive',
      };
    case 'cancelled':
      return { label: 'Cancelled', hint: 'Order was cancelled before completion.', tone: 'slate' };
    case 'expired':
      return { label: 'Expired', hint: 'Payment window expired before proof submission.', tone: 'slate' };
    default:
      return { label: String(ord.status), hint: '', tone: 'slate' };
  }
}

// =========================================================================
// Final Economy Activation Wrappers (Migrations 0118 - 0123)
// =========================================================================

export interface SellerEnrichmentCategoryItem {
  category_id: string;
  name: string;
  published_count: number;
  remaining_to_unlock: number;
  is_complete: boolean;
}

export interface SellerEnrichmentSubcategoryItem {
  subcategory_id: string;
  category_id: string;
  name: string;
  published_count: number;
  remaining_to_unlock: number;
  is_complete: boolean;
}

export interface SellerEnrichmentProgress {
  ok: boolean;
  seller_id: string;
  mode: 'product' | 'service' | string;
  draft_count: number;
  published_count: number;
  category_threshold: number;
  subcategory_threshold: number;
  subcategory_free_slots_per_category: number;
  active_categories_count: number;
  can_activate_new_category: boolean;
  incomplete_categories_count: number;
  categories: SellerEnrichmentCategoryItem[];
  subcategories: SellerEnrichmentSubcategoryItem[];
}

export async function fetchSellerEnrichmentProgress(sellerId: string): Promise<SellerEnrichmentProgress | null> {
  if (!sellerId) return null;
  const { data, error } = await (supabase as any).rpc('get_seller_enrichment_progress', {
    p_seller_id: sellerId,
  });
  if (error || !data) return null;
  return data as SellerEnrichmentProgress;
}

export interface CoinPaymentAutoApprovalConfig {
  enabled: boolean;
  duration_seconds: number;
  hours: number;
  minutes: number;
  seconds: number;
  updated_at?: string | null;
  updated_by?: string | null;
}

export async function fetchCoinAutoApprovalConfig(): Promise<CoinPaymentAutoApprovalConfig> {
  const { data, error } = await (supabase as any).rpc('get_coin_payment_auto_approval_config');
  if (error) throw error;
  return (data || { enabled: false, duration_seconds: 300, hours: 0, minutes: 5, seconds: 0 }) as CoinPaymentAutoApprovalConfig;
}

export async function adminSetCoinAutoApprovalConfig(input: {
  enabled: boolean;
  hours: number;
  minutes: number;
  seconds: number;
}): Promise<CoinPaymentAutoApprovalConfig> {
  const { data, error } = await (supabase as any).rpc('set_coin_payment_auto_approval_config', {
    p_enabled: input.enabled,
    p_duration_seconds: null,
    p_hours: input.hours,
    p_minutes: input.minutes,
    p_seconds: input.seconds,
  });
  if (error) throw error;
  return data as CoinPaymentAutoApprovalConfig;
}

export async function adminMarkCoinOrderBankVerified(input: {
  orderId: string;
  verifiedAmount: number;
  verifiedCurrency: string;
  bankSettlementReference: string;
  verificationSource?: string;
  notes?: string;
}) {
  const { data, error } = await (supabase as any).rpc('mark_coin_order_bank_verified', {
    p_order_id: input.orderId,
    p_verified_amount: input.verifiedAmount,
    p_verified_currency: input.verifiedCurrency,
    p_bank_settlement_reference: input.bankSettlementReference,
    p_verification_source: input.verificationSource || 'manual_bank_statement_verified',
    p_notes: input.notes || null,
  });
  if (error) throw error;
  return data;
}

export type ListingPromotionStatus = 'draft' | 'saved' | 'active' | 'paused' | 'exhausted';

export interface ListingPromotionRecord {
  id: string;
  seller_id: string;
  user_id: string;
  item_kind: 'product' | 'service';
  listing_id?: string | null;
  service_id?: string | null;
  country_code: string;
  tuner_step_order: number;
  tier_code: string;
  tier_label: string;
  click_price_fiat: number;
  click_coin_cost: number;
  refresh_interval_hours: number;
  status: ListingPromotionStatus;
  budget_coins: number;
  spent_coins: number;
  clicks_charged_count: number;
  last_saved_at?: string | null;
  activated_at?: string | null;
  paused_at?: string | null;
  exhausted_at?: string | null;
  updated_at?: string | null;
}

export interface SellerPromotionItem {
  id: string;
  kind: 'product' | 'service';
  title: string;
  slug: string;
  status: string;
  is_public_active: boolean;
  is_promoted: boolean;
  promotion_tier_step?: number | null;
}

export interface MyListingPromotionsPayload {
  has_seller: boolean;
  seller_id?: string | null;
  mode?: string | null;
  items: SellerPromotionItem[];
  promotions: ListingPromotionRecord[];
}

export type AccountPromotionStatus = 'saved' | 'active' | 'paused';

export interface AccountPromotionRecord {
  id: string;
  seller_id: string;
  user_id: string;
  tier_id: string;
  country_code: string;
  tuner_step_order: number;
  click_price_fiat: number;
  click_coin_cost: number;
  refresh_interval_hours: number;
  tier_code: string;
  tier_label: string;
  ring_key: string;
  icon_key: string | null;
  banner_label: string;
  status: AccountPromotionStatus;
  pause_reason?: string | null;
  budget_coins: number;
  spent_coins: number;
  clicks_charged_count: number;
  last_saved_at?: string | null;
  activated_at?: string | null;
  paused_at?: string | null;
  updated_at?: string | null;
}

export interface MyAccountPromotionPayload {
  has_seller: boolean;
  seller_id?: string | null;
  mode?: string | null;
  wallet_spendable: number;
  promotion: AccountPromotionRecord | null;
  counts: {
    published_products: number;
    active_products: number;
    paused_products: number;
    published_services: number;
    active_services: number;
    paused_services: number;
  };
}

export async function fetchMyAccountPromotion(): Promise<MyAccountPromotionPayload> {
  const { data, error } = await (supabase as any).rpc('get_my_account_promotion');
  if (error) throw error;
  return (data || {
    has_seller: false,
    wallet_spendable: 0,
    promotion: null,
    counts: {
      published_products: 0,
      active_products: 0,
      paused_products: 0,
      published_services: 0,
      active_services: 0,
      paused_services: 0,
    },
  }) as MyAccountPromotionPayload;
}

export async function saveAndActivateAccountPromotion(input: {
  tunerStepOrder: number;
  countryCode?: string;
}): Promise<{ success: boolean; coins_deducted: number; promotion: AccountPromotionRecord; reconciliation?: any }> {
  const { data, error } = await (supabase as any).rpc('save_and_activate_account_promotion', {
    p_tuner_step_order: input.tunerStepOrder,
    p_country_code: input.countryCode ?? 'NG',
  });
  if (error) throw error;
  return data;
}

export async function pauseAccountPromotion(): Promise<{ success: boolean; promotion: AccountPromotionRecord; reconciliation?: any }> {
  const { data, error } = await (supabase as any).rpc('pause_account_promotion');
  if (error) throw error;
  return data;
}

export async function resumeAccountPromotion(): Promise<{ success: boolean; coins_deducted: number; promotion: AccountPromotionRecord; reconciliation?: any }> {
  const { data, error } = await (supabase as any).rpc('resume_account_promotion');
  if (error) throw error;
  return data;
}

export async function fetchMyListingPromotions(): Promise<MyListingPromotionsPayload> {
  const { data, error } = await (supabase as any).rpc('get_my_listing_promotions');
  if (error) throw error;
  return (data || { has_seller: false, items: [], promotions: [] }) as MyListingPromotionsPayload;
}

export async function saveListingPromotionConfig(input: {
  listingId?: string | null;
  serviceId?: string | null;
  tunerStepOrder: number;
  countryCode?: string;
}): Promise<{ success: boolean; promotion: ListingPromotionRecord; coins_deducted: number }> {
  const { data, error } = await (supabase as any).rpc('save_listing_promotion_config', {
    p_listing_id: input.listingId ?? null,
    p_tuner_step_order: input.tunerStepOrder,
    p_country_code: input.countryCode ?? 'NG',
    p_service_id: input.serviceId ?? null,
  });
  if (error) throw error;
  return data;
}

export async function activateListingPromotion(
  promotionId: string,
  budgetCoins: number
): Promise<{ success: boolean; promotion: ListingPromotionRecord }> {
  const { data, error } = await (supabase as any).rpc('activate_listing_promotion', {
    p_promotion_id: promotionId,
    p_budget_coins: budgetCoins,
  });
  if (error) throw error;
  return data;
}

export async function pauseListingPromotion(
  promotionId: string
): Promise<{ success: boolean; promotion: ListingPromotionRecord }> {
  const { data, error } = await (supabase as any).rpc('pause_listing_promotion', {
    p_promotion_id: promotionId,
  });
  if (error) throw error;
  return data;
}

export async function recordQualifyingPromotionClick(input: {
  listingId?: string | null;
  serviceId?: string | null;
  sessionId: string;
  clickKind?: string;
  idempotencyKey?: string;
  isBot?: boolean;
}): Promise<{ charged: boolean; status: string; coins_charged?: number; promotion_paused?: boolean; promotion_exhausted?: boolean }> {
  const { data, error } = await (supabase as any).rpc('record_qualifying_promotion_click', {
    p_listing_id: input.listingId ?? null,
    p_session_id: input.sessionId,
    p_click_kind: input.clickKind ?? 'card_click',
    p_idempotency_key: input.idempotencyKey ?? null,
    p_is_bot: input.isBot ?? false,
    p_service_id: input.serviceId ?? null,
  });
  if (error) throw error;
  return data;
}

export interface MarketplaceTransitionSellerPreview {
  seller_id: string;
  storefront_name?: string | null;
  storefront_slug?: string | null;
  mode: string;
  keep_showroom_active: boolean;
  visibility_mode: string;
  classification: string;
  published_products: number;
  published_services: number;
  proposed_active_item_id?: string | null;
  proposed_active_item_title?: string | null;
  proposed_selection_reason: string;
}

export interface MarketplaceTransitionPreview {
  transition_config: {
    enabled?: boolean;
    rolled_out_at?: string | null;
    last_transition_run_id?: string | null;
  };
  summary: {
    total_sellers: number;
    protected_sellers: number;
    unprotected_sellers: number;
    product_sellers: number;
    service_sellers: number;
    sellers_with_no_inventory: number;
    sellers_with_multiple_published_products: number;
    sellers_with_multiple_published_services: number;
    unprotected_sellers_to_trim_to_one: number;
  };
  sellers: MarketplaceTransitionSellerPreview[];
}

export async function adminPreviewMarketplaceTransition(): Promise<MarketplaceTransitionPreview> {
  const { data, error } = await (supabase as any).rpc('admin_preview_marketplace_transition');
  if (error) throw error;
  return data as MarketplaceTransitionPreview;
}

export async function adminApplyMarketplaceTransition(input: { dryRun: boolean; reason: string }) {
  const { data, error } = await (supabase as any).rpc('admin_apply_marketplace_transition', {
    p_dry_run: input.dryRun,
    p_reason: input.reason,
  });
  if (error) throw error;
  return data;
}

export async function adminRollbackMarketplaceTransition(input: { runId?: string | null; reason: string }) {
  const { data, error } = await (supabase as any).rpc('admin_rollback_marketplace_transition', {
    p_run_id: input.runId ?? null,
    p_reason: input.reason,
  });
  if (error) throw error;
  return data;
}

export async function adminSetDiscoveryVisibilityWeights(input: {
  freeMultiplier: number;
  protectedMultiplier: number;
  paidBaseline: number;
  promotedStepIncrement: number;
  excludeFreeFromSearch: boolean;
}) {
  const { data, error } = await (supabase as any).rpc('admin_set_discovery_visibility_weights', {
    p_free_multiplier: input.freeMultiplier,
    p_protected_multiplier: input.protectedMultiplier,
    p_paid_baseline: input.paidBaseline,
    p_promoted_step_increment: input.promotedStepIncrement,
    p_exclude_free_from_search: input.excludeFreeFromSearch,
  });
  if (error) throw error;
  return data;
}

export interface AdminPpcOverviewPayload {
  emergency_flags: CoinEmergencyFlags;
  summary: {
    active_listing_promotions: number;
    exhausted_listing_promotions: number;
    active_account_promotions: number;
    paused_account_promotions: number;
    active_campaigns: number;
    events_last_7d: number;
    charged_events_last_7d: number;
    coins_burned_last_7d: number;
  };
  listing_promotions: Array<{
    id: string;
    item_kind: string;
    listing_id?: string | null;
    service_id?: string | null;
    listing_title?: string | null;
    storefront_name?: string | null;
    storefront_slug?: string | null;
    tuner_step_order: number;
    click_coin_cost: number;
    budget_coins: number;
    spent_coins: number;
    clicks_charged_count: number;
    status: string;
    updated_at: string;
  }>;
  account_promotions: Array<{
    id: string;
    seller_id: string;
    storefront_name?: string | null;
    storefront_slug?: string | null;
    tuner_step_order: number;
    click_coin_cost: number;
    budget_coins: number;
    spent_coins: number;
    clicks_charged_count: number;
    status: string;
    pause_reason?: string | null;
    updated_at: string;
  }>;
  recent_click_events: Array<{
    id: string;
    item_kind: string;
    listing_id?: string | null;
    service_id?: string | null;
    listing_title?: string | null;
    storefront_name?: string | null;
    click_kind: string;
    source_kind: string;
    coins_charged: number;
    status: string;
    created_at: string;
  }>;
}

export async function adminFetchPpcOverview(limit = 60): Promise<AdminPpcOverviewPayload> {
  const { data, error } = await (supabase as any).rpc('admin_get_ppc_overview', {
    p_limit: limit,
  });
  if (error) throw error;
  return data as AdminPpcOverviewPayload;
}
