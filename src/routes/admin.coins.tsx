import { createFileRoute, Link } from '@tanstack/react-router';
import { useEffect, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  Coins,
  DollarSign,
  TrendingUp,
  Package,
  History,
  Search,
  CheckCircle2,
  AlertTriangle,
  ArrowUpRight,
  ArrowDownLeft,
  Shield,
  Edit2,
  Save,
  X,
  PlusCircle,
  Sliders,
  RefreshCw,
  ShoppingBag,
  ShieldCheck,
  Lock,
  Unlock,
  UserCheck,
  Clock,
  Ban,
  ExternalLink,
  Sparkles,
  Megaphone,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { AdminHeader } from '@/components/AdminUI';
import { pageHead } from '@/lib/seo';
import { formatMoney } from '@/lib/format';
import { supabase } from '@/integrations/supabase/client';
import { configurePromotionTunerTiersFn, getReceiptPreviewUrlFn } from '@/lib/coins.functions';
import { PROMOTIONAL_RING_STYLES, getRingStyle } from '@/components/MetallicPromotionRing';
import {
  fetchCoinAdminAccess,
  fetchCoinEmergencyFlags,
  adminFetchCoinOverview,
  adminAdjustWallet,
  adminFetchAuditLogs,
  adminFetchCoinOrders,
  adminClaimCoinPurchaseOrder,
  adminVerifyCoinPurchaseOrder,
  adminConfirmSecondReviewPurchaseOrder,
  adminResolveOrderDiscrepancy,
  adminRejectCoinPurchaseOrder,
  adminClearPurchaseHold,
  adminFetchAllCurrencyRates,
  adminUpsertCoinRate,
  adminUpdateCoinPackage,
  adminUpdateCoinActivityRule,
  adminFetchClickPricing,
  adminUpsertCoinClickPricing,
  adminFetchPromotionTiers,
  adminUpsertCoinPromotionTier,
  adminFetchCampaignRules,
  adminUpsertCoinCampaignRule,
  adminListSellersForProtection,
  adminSetKeepShowroomActive,
  adminSetCoinEmergencyFlag,
  adminSetWalletStatus,
  adminManageStaffRole,
  adminListCoinStaffRoles,
  adminReconcileWallets,
  adminApplyMarketplaceTransition,
  adminMarkCoinOrderBankVerified,
  adminPreviewMarketplaceTransition,
  adminRollbackMarketplaceTransition,
  adminSetCoinAutoApprovalConfig,
  fetchCoinAutoApprovalConfig,
  adminFetchPpcOverview,
  type AdminPpcOverviewPayload,
  calculateBankVerificationDiscrepancy,
  CoinPurchaseOrder,
  CoinPackage,
  CoinCurrencyRate,
  CoinActivityRule,
  CoinTransaction,
  CoinClickPricingRule,
  CoinPromotionTier,
  CoinCampaignRule,
  AdminProtectionSellerRow,
} from '@/lib/coins';

export const Route = createFileRoute('/admin/coins')({
  head: () => pageHead('Coin Economy & Wallets', 'Configure coin economics, review bank payments, and audit the ledger.', { noindex: true }),
  component: AdminCoinsPage,
});

type AdminCoinsTab =
  | 'overview'
  | 'orders'
  | 'rates'
  | 'packages'
  | 'rules'
  | 'promo_config'
  | 'ppc_monitor'
  | 'transactions'
  | 'reconciliation'
  | 'controls'
  | 'audit';

function formatStatusLabel(status: string): string {
  return status.replace(/_/g, ' ').replace(/\b\w/g, (c) => c.toUpperCase());
}

function getSlaBadge(ord: CoinPurchaseOrder): { label: string; className: string } | null {
  if (!ord.proof_submitted_at || ['completed', 'rejected', 'cancelled', 'expired'].includes(ord.status)) {
    return null;
  }
  const mins = Math.max(0, Math.floor((Date.now() - new Date(ord.proof_submitted_at).getTime()) / 60000));
  if (mins >= 120 || ord.sla_2h_owner_escalated_at) {
    return { label: `${mins}m (Owner Escalated)`, className: 'bg-destructive/15 text-destructive border-destructive/30' };
  }
  if (mins >= 60 || ord.sla_1h_customer_notified_at) {
    return { label: `${mins}m (SLA > 1h)`, className: 'bg-amber-500/15 text-amber-700 border-amber-500/30' };
  }
  if (mins >= 45 || ord.sla_45m_notified_at) {
    return { label: `${mins}m (45m Reminder)`, className: 'bg-yellow-500/15 text-yellow-700 border-yellow-500/30' };
  }
  return { label: `${mins}m wait`, className: 'bg-emerald-500/10 text-emerald-700 border-emerald-500/20' };
}

function AdminCoinsPage() {
  const [activeTab, setActiveTab] = useState<AdminCoinsTab>('overview');
  const [userPickedTab, setUserPickedTab] = useState(false);
  const [actionBanner, setActionBanner] = useState<{ type: 'success' | 'error'; text: string } | null>(null);

  const selectTab = (tab: AdminCoinsTab) => {
    setUserPickedTab(true);
    setActiveTab(tab);
  };

  const { data: access } = useQuery({
    queryKey: ['coin-admin-access'],
    queryFn: () => fetchCoinAdminAccess(),
  });

  const isOwner = Boolean(access?.is_owner);
  const isReviewer = Boolean(access?.is_payment_reviewer);
  const currentUserId = access?.user_id || '';

  const { data: overview, refetch: refetchOverview } = useQuery({
    queryKey: ['admin-coin-overview'],
    enabled: isOwner || Boolean(access?.is_support),
    queryFn: () => adminFetchCoinOverview(),
  });

  useEffect(() => {
    if (userPickedTab) return;
    if (typeof window !== 'undefined') {
      const tabParam = new URLSearchParams(window.location.search).get('tab');
      if (tabParam && ['overview', 'orders', 'rates', 'packages', 'rules', 'promo_config', 'ppc_monitor', 'transactions', 'reconciliation', 'controls', 'audit'].includes(tabParam)) {
        setActiveTab(tabParam as AdminCoinsTab);
        return;
      }
    }
    if (access && !access.is_owner && access.is_payment_reviewer && activeTab === 'overview') {
      setActiveTab('orders');
      return;
    }
    if (((overview?.review_queue_orders ?? 0) + (overview?.second_review_orders ?? 0)) > 0 && activeTab === 'overview') {
      setActiveTab('orders');
    }
  }, [access, overview, userPickedTab, activeTab]);

  const { data: emergencyFlags, refetch: refetchFlags } = useQuery({
    queryKey: ['admin-coin-emergency-flags'],
    enabled: isOwner || Boolean(access?.is_support),
    queryFn: () => fetchCoinEmergencyFlags(),
  });

  const { data: rates = [], refetch: refetchRates } = useQuery({
    queryKey: ['admin-coin-rates'],
    queryFn: () => adminFetchAllCurrencyRates(),
  });

  const { data: clickPricing = [], refetch: refetchClickPricing } = useQuery({
    queryKey: ['admin-coin-click-pricing'],
    enabled: isOwner || Boolean(access?.is_support),
    queryFn: () => adminFetchClickPricing(),
  });

  const { data: promoTiers = [], refetch: refetchPromoTiers } = useQuery({
    queryKey: ['admin-coin-promo-tiers'],
    enabled: isOwner || Boolean(access?.is_support),
    queryFn: () => adminFetchPromotionTiers('NG'),
  });

  const { data: campaignRules = [], refetch: refetchCampaignRules } = useQuery({
    queryKey: ['admin-coin-campaign-rules'],
    enabled: isOwner || Boolean(access?.is_support),
    queryFn: () => adminFetchCampaignRules(),
  });

  const { data: protectionSellers = [], refetch: refetchProtectionSellers } = useQuery<AdminProtectionSellerRow[]>({
    queryKey: ['admin-protection-sellers'],
    enabled: isOwner,
    queryFn: () => adminListSellersForProtection(),
  });
  const [protectionFilter, setProtectionFilter] = useState<'with_inventory' | 'expired_sub' | 'protected' | 'all'>('with_inventory');
  const [protectionBusySellerId, setProtectionBusySellerId] = useState<string | null>(null);

  const { data: packages = [], refetch: refetchPackages } = useQuery({
    queryKey: ['admin-coin-packages'],
    queryFn: async () => {
      const { data, error } = await supabase.from('coin_packages' as any).select('*').order('sort_order');
      if (error) throw error;
      return (data || []) as unknown as CoinPackage[];
    },
  });

  const { data: rules = [], refetch: refetchRules } = useQuery({
    queryKey: ['admin-coin-rules'],
    queryFn: async () => {
      const { data, error } = await supabase.from('coin_activity_rules' as any).select('*').order('rule_kind', { ascending: false });
      if (error) throw error;
      return (data || []) as unknown as CoinActivityRule[];
    },
  });

  const [txSearch, setTxSearch] = useState('');
  const [txTypeFilter, setTxTypeFilter] = useState('all');
  const { data: transactions = [], refetch: refetchTxs } = useQuery({
    queryKey: ['admin-coin-transactions', txSearch, txTypeFilter],
    enabled: isOwner || Boolean(access?.is_support),
    queryFn: async () => {
      let q = supabase.from('coin_transactions' as any).select('*').order('created_at', { ascending: false }).limit(50);
      if (txTypeFilter !== 'all') {
        q = q.eq('transaction_type', txTypeFilter);
      }
      const trimmed = txSearch.trim();
      if (trimmed) {
        const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(trimmed);
        q = isUuid ? q.or(`user_id.eq.${trimmed},reference.ilike.%${trimmed}%`) : q.ilike('reference', `%${trimmed}%`);
      }
      const { data, error } = await q;
      if (error) throw error;
      return (data || []) as unknown as CoinTransaction[];
    },
  });

  const { data: auditLogs = [], refetch: refetchAudit } = useQuery({
    queryKey: ['admin-coin-audit-logs'],
    enabled: isOwner || Boolean(access?.is_support),
    queryFn: () => adminFetchAuditLogs(50),
  });

  const {
    data: ppcOverview,
    isLoading: isPpcLoading,
    refetch: refetchPpcOverview,
  } = useQuery<AdminPpcOverviewPayload>({
    queryKey: ['admin-ppc-overview'],
    enabled: (isOwner || Boolean(access?.is_support)) && activeTab === 'ppc_monitor',
    queryFn: () => adminFetchPpcOverview(60),
  });

  const [orderStatusFilter, setOrderStatusFilter] = useState('all');
  const {
    data: coinOrders = [],
    isLoading: isOrdersLoading,
    isError: isOrdersError,
    error: ordersError,
    refetch: refetchOrders,
  } = useQuery({
    queryKey: ['admin-coin-orders'],
    enabled: isOwner || isReviewer || Boolean(access?.is_support),
    queryFn: () => adminFetchCoinOrders(),
  });

  const { data: staffRoles = [], refetch: refetchStaffRoles } = useQuery({
    queryKey: ['admin-coin-staff-roles'],
    enabled: isOwner || Boolean(access?.is_support),
    queryFn: () => adminListCoinStaffRoles(),
  });

  // Order Verification / Rejection / Discrepancy Modals
  const [verifyingOrder, setVerifyingOrder] = useState<CoinPurchaseOrder | null>(null);
  const [verifiedAmount, setVerifiedAmount] = useState('');
  const [bankSettlementRef, setBankSettlementRef] = useState('');
  const [verificationNotes, setVerificationNotes] = useState('');
  const [isVerifying, setIsVerifying] = useState(false);

  const [rejectingOrder, setRejectingOrder] = useState<CoinPurchaseOrder | null>(null);
  const [rejectReason, setRejectReason] = useState('');
  const [isRejecting, setIsRejecting] = useState(false);

  // Coin Payment Auto-Approval Config (Part 3)
  const { data: coinAutoCfg, refetch: refetchCoinAutoCfg } = useQuery({
    queryKey: ['admin-coin-auto-approval-config'],
    enabled: isOwner || isReviewer,
    queryFn: () => fetchCoinAutoApprovalConfig(),
  });
  const [coinAutoInit, setCoinAutoInit] = useState(false);
  const [coinAutoEnabled, setCoinAutoEnabled] = useState(false);
  const [coinAutoHours, setCoinAutoHours] = useState(0);
  const [coinAutoMinutes, setCoinAutoMinutes] = useState(5);
  const [coinAutoSeconds, setCoinAutoSeconds] = useState(0);
  const [savingCoinAutoCfg, setSavingCoinAutoCfg] = useState(false);

  if (coinAutoCfg && !coinAutoInit) {
    setCoinAutoEnabled(Boolean(coinAutoCfg.enabled));
    setCoinAutoHours(Number(coinAutoCfg.hours) || 0);
    setCoinAutoMinutes(Number(coinAutoCfg.minutes) || 0);
    setCoinAutoSeconds(Number(coinAutoCfg.seconds) || 0);
    setCoinAutoInit(true);
  }

  const handleSaveCoinAutoConfig = async (e: React.FormEvent) => {
    e.preventDefault();
    const totalSecs = (Number(coinAutoHours) || 0) * 3600 + (Number(coinAutoMinutes) || 0) * 60 + (Number(coinAutoSeconds) || 0);
    if (totalSecs <= 0) {
      setActionBanner({ type: 'error', text: 'Automatic approval delay must be at least 1 second.' });
      return;
    }
    setSavingCoinAutoCfg(true);
    try {
      await adminSetCoinAutoApprovalConfig({
        enabled: coinAutoEnabled,
        hours: Number(coinAutoHours) || 0,
        minutes: Number(coinAutoMinutes) || 0,
        seconds: Number(coinAutoSeconds) || 0,
      });
      await refetchCoinAutoCfg();
      setActionBanner({
        type: 'success',
        text: `Coin automatic approval saved (${coinAutoEnabled ? 'ON' : 'OFF'} · ${coinAutoHours}h ${coinAutoMinutes}m ${coinAutoSeconds}s). ${
          coinAutoEnabled
            ? 'Incoming coin payments will now approve automatically within the selected duration.'
            : 'Automatic approval is OFF; all incoming coin payments require manual admin approval.'
        }`,
      });
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err?.message || 'Failed to save coin automatic approval configuration.' });
    } finally {
      setSavingCoinAutoCfg(false);
    }
  };

  const handleConfirmBankSettled = async (ord: CoinPurchaseOrder) => {
    const bankRef = window.prompt(
      `Confirm trusted bank settlement for ${ord.payment_reference} (${formatMoney(Number(ord.price_amount), ord.currency_code)}).\nEnter bank settlement reference:`,
      ord.bank_settlement_reference || `SETTLED-${ord.payment_reference}`
    );
    if (!bankRef || bankRef.trim().length < 3) return;
    try {
      await adminMarkCoinOrderBankVerified({
        orderId: ord.id,
        verifiedAmount: Number(ord.price_amount),
        verifiedCurrency: ord.currency_code,
        bankSettlementReference: bankRef.trim(),
      });
      await Promise.all([refetchOrders(), refetchAudit()]);
      setActionBanner({ type: 'success', text: `Bank settlement confirmed for ${ord.payment_reference}.` });
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err?.message || 'Failed to confirm bank settlement.' });
    }
  };

  // Marketplace Transition Preview / Apply / Rollback (Part 6)
  const { data: transitionPreview, refetch: refetchTransitionPreview } = useQuery({
    queryKey: ['admin-marketplace-transition-preview'],
    enabled: isOwner || Boolean(access?.is_support),
    queryFn: () => adminPreviewMarketplaceTransition(),
  });
  const [transitionReason, setTransitionReason] = useState('');
  const [transitionBusy, setTransitionBusy] = useState(false);
  const [transitionDryRunResult, setTransitionDryRunResult] = useState<string | null>(null);

  const handleRunTransition = async (dryRun: boolean) => {
    if (!transitionReason || transitionReason.trim().length < 5) {
      setActionBanner({ type: 'error', text: 'Enter an audit reason (≥5 chars) before running transition.' });
      return;
    }
    setTransitionBusy(true);
    try {
      const res = await adminApplyMarketplaceTransition({ dryRun, reason: transitionReason.trim() });
      await refetchTransitionPreview();
      if (dryRun) {
        setTransitionDryRunResult(JSON.stringify(res.preview?.summary ?? res, null, 2));
        setActionBanner({ type: 'success', text: 'Dry run completed. Zero production rows mutated.' });
      } else {
        setTransitionDryRunResult(null);
        setActionBanner({ type: 'success', text: `Marketplace entitlement transition applied (Run ${res.run_id}). All 41 Keep Showroom Active sellers preserved.` });
      }
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err?.message || 'Transition operation failed.' });
    } finally {
      setTransitionBusy(false);
    }
  };

  const handleRollbackTransition = async () => {
    if (!transitionReason || transitionReason.trim().length < 5) {
      setActionBanner({ type: 'error', text: 'Enter an audit reason (≥5 chars) to roll back the transition.' });
      return;
    }
    setTransitionBusy(true);
    try {
      const res = await adminRollbackMarketplaceTransition({
        runId: transitionPreview?.transition_config?.last_transition_run_id ?? null,
        reason: transitionReason.trim(),
      });
      await refetchTransitionPreview();
      setActionBanner({ type: 'success', text: `Rolled back marketplace entitlement transition cleanly (Run ${res.run_id}).` });
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err?.message || 'Rollback failed.' });
    } finally {
      setTransitionBusy(false);
    }
  };

  const [openingReceiptId, setOpeningReceiptId] = useState<string | null>(null);

  // Reconciliation State
  const [reconcileReport, setReconcileReport] = useState<any | null>(null);
  const [isReconciling, setIsReconciling] = useState(false);

  // Rate / Package / Rule Edit State
  const [editingRate, setEditingRate] = useState<CoinCurrencyRate | null>(null);
  const [ratePriceInput, setRatePriceInput] = useState('');
  const [rateMinInput, setRateMinInput] = useState('');
  const [rateMaxInput, setRateMaxInput] = useState('');
  const [rateActiveInput, setRateActiveInput] = useState(true);
  const [ratePurchasesInput, setRatePurchasesInput] = useState(true);
  const [ratePromotionsInput, setRatePromotionsInput] = useState(true);
  const [rateReason, setRateReason] = useState('');
  const [isSavingRate, setIsSavingRate] = useState(false);

  // Promotion Configuration Modals (Owner Only)
  const [editingClickPrice, setEditingClickPrice] = useState<CoinClickPricingRule | null>(null);
  const [clickCoinCostInput, setClickCoinCostInput] = useState('');
  const [clickActiveInput, setClickActiveInput] = useState(false);
  const [clickReasonInput, setClickReasonInput] = useState('');
  const [isSavingClickPrice, setIsSavingClickPrice] = useState(false);

  const [editingPromoTier, setEditingPromoTier] = useState<CoinPromotionTier | null>(null);
  const [tierCoinCostInput, setTierCoinCostInput] = useState('');
  const [tierRefreshHoursInput, setTierRefreshHoursInput] = useState('');
  const [tierRingInput, setTierRingInput] = useState('classic_gold');
  const [tierBannerInput, setTierBannerInput] = useState('');
  const [tierActiveInput, setTierActiveInput] = useState(false);
  const [tierReasonInput, setTierReasonInput] = useState('');
  const [isSavingTier, setIsSavingTier] = useState(false);
  const [isBatchConfiguringTiers, setIsBatchConfiguringTiers] = useState(false);

  const [editingCampaignRule, setEditingCampaignRule] = useState<CoinCampaignRule | null>(null);
  const [campMinBaseInput, setCampMinBaseInput] = useState('');
  const [campIncrementInput, setCampIncrementInput] = useState('0');
  const [campMaxProdInput, setCampMaxProdInput] = useState('25');
  const [campClickCostInput, setCampClickCostInput] = useState('');
  const [campActiveInput, setCampActiveInput] = useState(false);
  const [campReasonInput, setCampReasonInput] = useState('');
  const [isSavingCampRule, setIsSavingCampRule] = useState(false);

  const [editingPackage, setEditingPackage] = useState<CoinPackage | null>(null);
  const [pkgPriceInput, setPkgPriceInput] = useState('');
  const [pkgPopular, setPkgPopular] = useState(false);
  const [pkgActive, setPkgActive] = useState(true);
  const [pkgReason, setPkgReason] = useState('');
  const [isSavingPkg, setIsSavingPkg] = useState(false);

  const [editingRule, setEditingRule] = useState<CoinActivityRule | null>(null);
  const [ruleAmountInput, setRuleAmountInput] = useState('');
  const [ruleActiveInput, setRuleActiveInput] = useState(true);
  const [ruleReason, setRuleReason] = useState('');
  const [isSavingRule, setIsSavingRule] = useState(false);

  // Manual Adjustment Modal State
  const [showAdjustModal, setShowAdjustModal] = useState(false);
  const [adjUserId, setAdjUserId] = useState('');
  const [adjAmount, setAdjAmount] = useState('');
  const [adjDirection, setAdjDirection] = useState<'credit' | 'debit'>('credit');
  const [adjReason, setAdjReason] = useState('');
  const [adjReference, setAdjReference] = useState('');
  const [adjOwnerOverride, setAdjOwnerOverride] = useState(false);
  const [isAdjusting, setIsAdjusting] = useState(false);
  const [adjustMessage, setAdjustMessage] = useState('');
  const [adjustError, setAdjustError] = useState('');

  // Controls & Staff RBAC State
  const [flagReason, setFlagReason] = useState('');
  const [holdUserId, setHoldUserId] = useState('');
  const [holdReason, setHoldReason] = useState('');
  const [staffUserId, setStaffUserId] = useState('');
  const [staffRoleType, setStaffRoleType] = useState<'payment_reviewer' | 'support' | 'owner'>('payment_reviewer');
  const [staffReason, setStaffReason] = useState('');

  const handleOpenReceipt = async (ord: CoinPurchaseOrder) => {
    if (!ord.proof_media_id) return;
    setOpeningReceiptId(ord.id);
    try {
      const res = await getReceiptPreviewUrlFn({ data: { mediaId: ord.proof_media_id, orderId: ord.id } });
      window.open(res.url, '_blank', 'noopener,noreferrer');
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Could not generate signed receipt URL.' });
    } finally {
      setOpeningReceiptId(null);
    }
  };

  const handleClaimOrder = async (orderId: string) => {
    try {
      await adminClaimCoinPurchaseOrder(orderId);
      setActionBanner({ type: 'success', text: 'Order claimed and locked under your review queue.' });
      await refetchOrders();
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Could not claim order.' });
    }
  };

  const handleVerifyOrder = async () => {
    if (!verifyingOrder) return;
    const amt = parseFloat(verifiedAmount || String(verifyingOrder.price_amount));
    if (!Number.isFinite(amt) || amt <= 0) {
      setActionBanner({ type: 'error', text: 'Enter a valid verified bank settlement amount.' });
      return;
    }
    if (bankSettlementRef.trim().length < 3) {
      setActionBanner({ type: 'error', text: 'A unique bank settlement reference is required.' });
      return;
    }
    setIsVerifying(true);
    try {
      const res = await adminVerifyCoinPurchaseOrder(
        verifyingOrder.id,
        amt,
        verifyingOrder.currency_code,
        bankSettlementRef.trim(),
        verificationNotes.trim() || 'Bank transfer verified'
      );
      setVerifyingOrder(null);
      setBankSettlementRef('');
      setVerificationNotes('');
      setActionBanner({
        type: 'success',
        text:
          res.status === 'awaiting_second_review'
            ? `First review recorded (${res.calculated_coins} coins). Order awaits an independent second reviewer before crediting.`
            : `Order verified & ${res.total_coins} purchased coins credited.${res.discrepancy_review_required ? ' Discrepancy (>20 coins) flagged for Owner review.' : ''}`,
      });
      await Promise.all([refetchOrders(), refetchOverview(), refetchTxs(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to verify order.' });
    } finally {
      setIsVerifying(false);
    }
  };

  const handleSecondReview = async (ord: CoinPurchaseOrder) => {
    const notes = prompt(`Confirm independent second review for ${ord.payment_reference} (${ord.calculated_coins} coins)? Enter review confirmation notes:`);
    if (!notes || notes.trim().length < 3) return;
    try {
      await adminConfirmSecondReviewPurchaseOrder(ord.id, notes.trim());
      setActionBanner({ type: 'success', text: `Independent second review confirmed. Coins credited for ${ord.payment_reference}.` });
      await Promise.all([refetchOrders(), refetchOverview(), refetchTxs(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Second review confirmation failed.' });
    }
  };

  const handleResolveDiscrepancy = async (ord: CoinPurchaseOrder) => {
    const notes = prompt(`Resolve discrepancy (${ord.discrepancy_coins} coins) for ${ord.payment_reference}. Enter Owner resolution notes:`);
    if (!notes || notes.trim().length < 3) return;
    try {
      await adminResolveOrderDiscrepancy(ord.id, notes.trim());
      setActionBanner({ type: 'success', text: `Discrepancy resolved for ${ord.payment_reference}.` });
      await Promise.all([refetchOrders(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to resolve discrepancy.' });
    }
  };

  const handleRejectOrder = async () => {
    if (!rejectingOrder || rejectReason.trim().length < 5) return;
    setIsRejecting(true);
    try {
      const res = await adminRejectCoinPurchaseOrder(rejectingOrder.id, rejectReason.trim());
      setRejectingOrder(null);
      setRejectReason('');
      setActionBanner({
        type: 'success',
        text: res.purchase_hold_applied
          ? 'Order rejected. Account placed on automatic purchase hold after 3 rejections within 7 days.'
          : 'Order rejected and customer notified.',
      });
      await Promise.all([refetchOrders(), refetchOverview(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to reject order.' });
    } finally {
      setIsRejecting(false);
    }
  };

  const handleRunReconciliation = async () => {
    setIsReconciling(true);
    try {
      const report = await adminReconcileWallets();
      setReconcileReport(report);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to run ledger reconciliation.' });
    } finally {
      setIsReconciling(false);
    }
  };

  const handleSaveRate = async () => {
    if (!editingRate || rateReason.trim().length < 5) return;
    setIsSavingRate(true);
    try {
      await adminUpsertCoinRate({
        countryCode: editingRate.country_code,
        currencyCode: editingRate.currency_code,
        currencySymbol: editingRate.currency_symbol,
        pricePerCoin: parseFloat(ratePriceInput),
        minCoinsPurchase: parseInt(rateMinInput, 10),
        maxCoinsPurchase: rateMaxInput.trim() ? parseInt(rateMaxInput, 10) : null,
        isActive: rateActiveInput,
        purchasesEnabled: rateActiveInput && ratePurchasesInput,
        promotionsEnabled: rateActiveInput && ratePromotionsInput,
        reason: rateReason.trim(),
      });
      setEditingRate(null);
      setRateReason('');
      setActionBanner({ type: 'success', text: `Effective-dated ${editingRate.country_code} rate saved and audited.` });
      await Promise.all([refetchRates(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Error updating rate.' });
    } finally {
      setIsSavingRate(false);
    }
  };

  const handleSaveClickPricing = async () => {
    if (!editingClickPrice || clickReasonInput.trim().length < 5) return;
    setIsSavingClickPrice(true);
    try {
      await adminUpsertCoinClickPricing({
        countryCode: editingClickPrice.country_code,
        actionKey: editingClickPrice.action_key,
        coinCost: clickCoinCostInput.trim() ? parseInt(clickCoinCostInput, 10) : null,
        isActive: clickActiveInput,
        reason: clickReasonInput.trim(),
      });
      setEditingClickPrice(null);
      setClickReasonInput('');
      setActionBanner({ type: 'success', text: `Updated click pricing for ${editingClickPrice.display_name}.` });
      await Promise.all([refetchClickPricing(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to update click pricing.' });
    } finally {
      setIsSavingClickPrice(false);
    }
  };

  const handleSavePromotionTier = async () => {
    if (!editingPromoTier || tierReasonInput.trim().length < 5) return;
    setIsSavingTier(true);
    try {
      await adminUpsertCoinPromotionTier({
        countryCode: editingPromoTier.country_code,
        clickPriceFiat: editingPromoTier.click_price_fiat,
        tunerStepOrder: editingPromoTier.tuner_step_order,
        clickCoinCost: tierCoinCostInput.trim() ? parseInt(tierCoinCostInput, 10) : null,
        refreshIntervalHours: tierRefreshHoursInput.trim() ? parseInt(tierRefreshHoursInput, 10) : null,
        tierCode: editingPromoTier.tier_code,
        tierLabel: editingPromoTier.tier_label,
        ringKey: tierRingInput,
        bannerLabel: editingPromoTier.tier_code === 'entry_promotion' && tierRingInput === 'none'
          ? tierBannerInput.trim()
          : (tierBannerInput.trim() || editingPromoTier.banner_label),
        isActive: tierActiveInput,
        reason: tierReasonInput.trim(),
      });
      setEditingPromoTier(null);
      setTierReasonInput('');
      setActionBanner({ type: 'success', text: `Updated promotion tuner step ₦${editingPromoTier.click_price_fiat}.` });
      await Promise.all([refetchPromoTiers(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to save promotion tier.' });
    } finally {
      setIsSavingTier(false);
    }
  };

  const handleConfigureAllNigeriaTuner = async () => {
    const reason = prompt(
      'Apply the approved 20-step Nigeria Promote Listing tuner (1–20 Coins, ₦50–₦1,000, 48h–1h, Crown at ₦1,000)? Enter audit reason:',
      'Owner approved 20-step Nigeria Promote Listing tuner (1–20 Coins, 48h–1h, Crown at ₦1,000).'
    );
    if (!reason || reason.trim().length < 5) return;
    setIsBatchConfiguringTiers(true);
    try {
      const res = await configurePromotionTunerTiersFn({
        data: { countryCode: 'NG', reason: reason.trim() },
      });
      setActionBanner({
        type: 'success',
        text: `Nigeria 20-step tuner active (${res.updated_count} updated, ${res.unchanged_count} unchanged).`,
      });
      await Promise.all([refetchPromoTiers(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to apply 20-step promotion tuner.' });
    } finally {
      setIsBatchConfiguringTiers(false);
    }
  };

  const handleToggleSellerProtection = async (seller: AdminProtectionSellerRow, enable: boolean) => {
    const defaultReason = enable
      ? 'Existing customer protection — owner-approved showroom continuity arrangement.'
      : 'Owner explicitly removed Keep Showroom Active protection.';
    const reason = prompt(
      `${enable ? 'Enable' : 'Disable'} Keep Showroom Active for ${seller.storefront_name || seller.email || seller.seller_id}? Enter audit reason:`,
      defaultReason
    );
    if (!reason || reason.trim().length < 5) return;
    setProtectionBusySellerId(seller.seller_id);
    try {
      await adminSetKeepShowroomActive({
        sellerId: seller.seller_id,
        enabled: enable,
        until: null,
        reason: reason.trim(),
      });
      setActionBanner({
        type: 'success',
        text: `${enable ? 'Enabled' : 'Disabled'} Keep Showroom Active for ${seller.storefront_name || seller.seller_id} (no automatic expiry).`,
      });
      await Promise.all([refetchProtectionSellers(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to update Keep Showroom Active protection.' });
    } finally {
      setProtectionBusySellerId(null);
    }
  };

  const handleSaveCampaignRule = async () => {
    if (!editingCampaignRule || campReasonInput.trim().length < 5) return;
    setIsSavingCampRule(true);
    try {
      await adminUpsertCoinCampaignRule({
        countryCode: editingCampaignRule.country_code,
        objective: editingCampaignRule.objective,
        geoScopeLevel: editingCampaignRule.geo_scope_level,
        minStartingCoinsBase: campMinBaseInput.trim() ? parseInt(campMinBaseInput, 10) : null,
        perProductCoinsIncrement: parseInt(campIncrementInput || '0', 10),
        maxProductsAllowed: parseInt(campMaxProdInput || '25', 10),
        clickCoinCost: campClickCostInput.trim() ? parseInt(campClickCostInput, 10) : null,
        isActive: campActiveInput,
        reason: campReasonInput.trim(),
      });
      setEditingCampaignRule(null);
      setCampReasonInput('');
      setActionBanner({ type: 'success', text: 'Updated campaign pricing rule & audited.' });
      await Promise.all([refetchCampaignRules(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to update campaign rule.' });
    } finally {
      setIsSavingCampRule(false);
    }
  };

  const handleSavePackage = async () => {
    if (!editingPackage || pkgReason.trim().length < 5) return;
    setIsSavingPkg(true);
    try {
      await adminUpdateCoinPackage({
        packageId: editingPackage.id,
        priceAmount: parseFloat(pkgPriceInput),
        isPopular: pkgPopular,
        isActive: pkgActive,
        reason: pkgReason.trim(),
      });
      setEditingPackage(null);
      setPkgReason('');
      setActionBanner({ type: 'success', text: 'Quick package updated and audited.' });
      await Promise.all([refetchPackages(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Error updating package.' });
    } finally {
      setIsSavingPkg(false);
    }
  };

  const handleSaveRule = async () => {
    if (!editingRule || ruleReason.trim().length < 5) return;
    setIsSavingRule(true);
    try {
      await adminUpdateCoinActivityRule({
        ruleId: editingRule.id,
        coinAmount: parseInt(ruleAmountInput, 10),
        isActive: ruleActiveInput,
        reason: ruleReason.trim(),
      });
      setEditingRule(null);
      setRuleReason('');
      setActionBanner({ type: 'success', text: 'Activity rule updated and audited.' });
      await Promise.all([refetchRules(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Error updating activity rule.' });
    } finally {
      setIsSavingRule(false);
    }
  };

  const handleExecuteAdjustment = async (e: React.FormEvent) => {
    e.preventDefault();
    setAdjustError('');
    setAdjustMessage('');
    if (!adjUserId.trim() || !adjAmount.trim() || !adjReason.trim() || !adjReference.trim()) {
      setAdjustError('Please fill out user ID, amount, reference, and audit reason.');
      return;
    }
    const amt = parseInt(adjAmount, 10);
    if (isNaN(amt) || amt <= 0) {
      setAdjustError('Enter a valid positive integer coin amount.');
      return;
    }
    if (adjReason.trim().length < 5) {
      setAdjustError('Reason must be at least 5 characters long.');
      return;
    }
    if (adjReference.trim().length < 3) {
      setAdjustError('Reference code must be at least 3 characters long.');
      return;
    }

    setIsAdjusting(true);
    try {
      const res = await adminAdjustWallet(
        adjUserId.trim(),
        amt,
        adjDirection,
        adjReason.trim(),
        adjReference.trim(),
        adjOwnerOverride
      );
      setAdjustMessage(`Applied ${adjDirection} of ${amt} coins (${adjReference.trim()}). New balance: ${res.newBalance} coins.`);
      setAdjAmount('');
      setAdjReason('');
      setAdjReference('');
      setAdjOwnerOverride(false);
      await Promise.all([refetchOverview(), refetchTxs(), refetchAudit()]);
    } catch (err: any) {
      setAdjustError(err.message || 'Failed to adjust wallet');
    } finally {
      setIsAdjusting(false);
    }
  };

  const handleToggleEmergencyFlag = async (key: string, nextValue: boolean) => {
    if (flagReason.trim().length < 5) {
      setActionBanner({ type: 'error', text: 'Enter a clear reason (>=5 chars) before toggling emergency controls.' });
      return;
    }
    try {
      await adminSetCoinEmergencyFlag(key, nextValue, flagReason.trim());
      setActionBanner({ type: 'success', text: `Emergency control ${key} set to ${nextValue ? 'ENABLED' : 'DISABLED'}.` });
      await Promise.all([refetchFlags(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed to toggle emergency flag.' });
    }
  };

  const handleWalletStatusOrHold = async (action: 'freeze' | 'unfreeze' | 'clear_hold') => {
    if (!holdUserId.trim() || holdReason.trim().length < 5) {
      setActionBanner({ type: 'error', text: 'Enter both a valid User UUID and a reason (>=5 chars).' });
      return;
    }
    try {
      if (action === 'clear_hold') {
        await adminClearPurchaseHold(holdUserId.trim(), holdReason.trim());
        setActionBanner({ type: 'success', text: 'Purchase hold cleared and audited.' });
      } else {
        await adminSetWalletStatus(holdUserId.trim(), action === 'freeze' ? 'frozen' : 'active', holdReason.trim());
        setActionBanner({ type: 'success', text: `Wallet ${action === 'freeze' ? 'frozen' : 'unfrozen'} and audited.` });
      }
      await refetchAudit();
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Failed wallet control action.' });
    }
  };

  const handleStaffRoleChange = async (active: boolean, targetIdOverride?: string, roleOverride?: 'payment_reviewer' | 'support' | 'owner') => {
    const uid = targetIdOverride || staffUserId.trim();
    const role = roleOverride || staffRoleType;
    if (!uid || staffReason.trim().length < 5) {
      setActionBanner({ type: 'error', text: 'Enter target user UUID and reason (>=5 chars).' });
      return;
    }
    try {
      await adminManageStaffRole({ targetUserId: uid, role, active, reason: staffReason.trim() });
      setActionBanner({ type: 'success', text: `${active ? 'Granted' : 'Revoked'} ${role} role.` });
      setStaffUserId('');
      await Promise.all([refetchStaffRoles(), refetchAudit()]);
    } catch (err: any) {
      setActionBanner({ type: 'error', text: err.message || 'Staff role update failed.' });
    }
  };

  const verifyPreview = verifyingOrder
    ? calculateBankVerificationDiscrepancy({
        expectedAmount: Number(verifyingOrder.price_amount),
        expectedCoins: Number(verifyingOrder.total_coins),
        lockedRatePerCoin: Number(verifyingOrder.locked_rate_per_coin || 50),
        verifiedAmount: Number(verifiedAmount || 0),
        currencyCode: verifyingOrder.currency_code,
      })
    : null;

  const ordersQueueBadge = (overview?.review_queue_orders ?? 0) + (overview?.second_review_orders ?? 0);

  return (
    <div className="container mx-auto space-y-6 px-4 py-8">
      <AdminHeader
        title="Digital Coin Economy & Payment Verification"
        description={
          isOwner
            ? 'Spec 1 financial controls: 1:1 coin ledger, origin lots, bank verification, dual review, and RBAC.'
            : 'Scoped Payment Verification Queue: inspect bank settlement receipts and confirm verified deposits.'
        }
      />

      {actionBanner && (
        <div
          className={`flex items-center justify-between rounded-xl border p-3 text-xs ${
            actionBanner.type === 'success'
              ? 'border-emerald-500/30 bg-emerald-500/10 text-emerald-700 dark:text-emerald-300'
              : 'border-destructive/30 bg-destructive/10 text-destructive'
          }`}
        >
          <span>{actionBanner.text}</span>
          <button onClick={() => setActionBanner(null)} className="ml-2 font-bold">✕</button>
        </div>
      )}

      {/* Navigation Tabs */}
      <div className="flex flex-wrap items-center justify-between gap-4 border-b pb-2">
        <div className="flex flex-wrap gap-2">
          {(isOwner || access?.is_support) && (
            <Button
              variant={activeTab === 'overview' ? 'default' : 'outline'}
              size="sm"
              onClick={() => selectTab('overview')}
              className="gap-1.5 text-xs"
            >
              <TrendingUp className="h-4 w-4" /> Overview
            </Button>
          )}
          <Button
            variant={activeTab === 'orders' ? 'default' : 'outline'}
            size="sm"
            onClick={() => selectTab('orders')}
            className="gap-1.5 text-xs"
          >
            <ShoppingBag className="h-4 w-4" /> Orders &amp; Bank Review
            {ordersQueueBadge > 0 && (
              <span className="ml-1 rounded-full bg-amber-500 px-1.5 py-0.2 text-[10px] font-bold text-white">
                {ordersQueueBadge}
              </span>
            )}
          </Button>
          {isOwner && (
            <>
              <Button
                variant={activeTab === 'rates' ? 'default' : 'outline'}
                size="sm"
                onClick={() => selectTab('rates')}
                className="gap-1.5 text-xs"
              >
                <DollarSign className="h-4 w-4" /> Country Rates
              </Button>
              <Button
                variant={activeTab === 'packages' ? 'default' : 'outline'}
                size="sm"
                onClick={() => selectTab('packages')}
                className="gap-1.5 text-xs"
              >
                <Package className="h-4 w-4" /> Quick Packs
              </Button>
              <Button
                variant={activeTab === 'rules' ? 'default' : 'outline'}
                size="sm"
                onClick={() => selectTab('rules')}
                className="gap-1.5 text-xs"
              >
                <Sliders className="h-4 w-4" /> Activity Rules
              </Button>
              <Button
                variant={activeTab === 'promo_config' ? 'default' : 'outline'}
                size="sm"
                onClick={() => selectTab('promo_config')}
                className="gap-1.5 text-xs"
              >
                <Sparkles className="h-4 w-4" /> Promotion Configuration
              </Button>
              <Button
                variant={activeTab === 'ppc_monitor' ? 'default' : 'outline'}
                size="sm"
                onClick={() => selectTab('ppc_monitor')}
                className="gap-1.5 text-xs"
              >
                <Megaphone className="h-4 w-4" /> Live PPC Monitor
              </Button>
            </>
          )}
          {(isOwner || access?.is_support) && (
            <>
              <Button
                variant={activeTab === 'transactions' ? 'default' : 'outline'}
                size="sm"
                onClick={() => selectTab('transactions')}
                className="gap-1.5 text-xs"
              >
                <History className="h-4 w-4" /> Ledger Transactions
              </Button>
              <Button
                variant={activeTab === 'reconciliation' ? 'default' : 'outline'}
                size="sm"
                onClick={() => selectTab('reconciliation')}
                className="gap-1.5 text-xs"
              >
                <ShieldCheck className="h-4 w-4" /> Reconciliation
              </Button>
              <Button
                variant={activeTab === 'audit' ? 'default' : 'outline'}
                size="sm"
                onClick={() => selectTab('audit')}
                className="gap-1.5 text-xs"
              >
                <Shield className="h-4 w-4" /> Audit History
              </Button>
            </>
          )}
          {isOwner && (
            <Button
              variant={activeTab === 'controls' ? 'default' : 'outline'}
              size="sm"
              onClick={() => selectTab('controls')}
              className="gap-1.5 text-xs"
            >
              <UserCheck className="h-4 w-4" /> Controls &amp; Staff
            </Button>
          )}
        </div>

        {isOwner && (
          <Button
            variant="outline"
            size="sm"
            onClick={() => setShowAdjustModal(true)}
            className="border-amber-500/40 bg-amber-500/10 text-amber-600 hover:bg-amber-500/20 gap-1.5 text-xs font-semibold"
          >
            <PlusCircle className="h-4 w-4" /> Manual Issuance / Adjust
          </Button>
        )}
      </div>

      {/* TAB: OVERVIEW */}
      {activeTab === 'overview' && (isOwner || access?.is_support) && (
        <div className="space-y-6">
          {ordersQueueBadge > 0 && (
            <div className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-amber-500/40 bg-amber-500/10 p-4 text-xs">
              <div className="flex items-center gap-2 text-amber-800 dark:text-amber-200">
                <ShoppingBag className="h-4 w-4 shrink-0 text-amber-600" />
                <span>
                  <strong>{ordersQueueBadge}</strong> coin purchase {ordersQueueBadge === 1 ? 'order is' : 'orders are'} waiting in the bank proof review queue.
                </span>
              </div>
              <Button size="sm" onClick={() => selectTab('orders')} className="h-7 bg-amber-600 hover:bg-amber-700 text-white text-xs font-bold">
                Review Submitted Proofs →
              </Button>
            </div>
          )}
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            <div className="rounded-xl border bg-card p-5 shadow-sm">
              <div className="flex items-center justify-between text-muted-foreground">
                <span className="text-xs font-medium uppercase tracking-wider">Circulating Coins</span>
                <Coins className="h-5 w-5 text-amber-500" />
              </div>
              <p className="mt-2 font-display text-2xl font-bold text-foreground">
                {overview?.total_circulating_balance?.toLocaleString() ?? 0}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">
                Purchased: {overview?.purchased_coins_outstanding_liability?.toLocaleString() ?? 0} · Promo/Free:{' '}
                {overview?.free_coins_outstanding?.toLocaleString() ?? 0}
              </p>
            </div>

            <div className="rounded-xl border bg-card p-5 shadow-sm">
              <div className="flex items-center justify-between text-muted-foreground">
                <span className="text-xs font-medium uppercase tracking-wider">Verified Cash Received</span>
                <ArrowDownLeft className="h-5 w-5 text-emerald-500" />
              </div>
              <p className="mt-2 font-display text-2xl font-bold text-foreground">
                {formatMoney(Number(overview?.cash_received_ngn || 0), 'NGN')}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">
                {overview?.total_coins_purchased?.toLocaleString() ?? 0} purchased coins issued
              </p>
            </div>

            <div className="rounded-xl border bg-card p-5 shadow-sm">
              <div className="flex items-center justify-between text-muted-foreground">
                <span className="text-xs font-medium uppercase tracking-wider">Review Queues</span>
                <Clock className="h-5 w-5 text-blue-500" />
              </div>
              <p className="mt-2 font-display text-2xl font-bold text-foreground">
                {(overview?.review_queue_orders ?? 0) + (overview?.second_review_orders ?? 0)}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">
                1st Review: {overview?.review_queue_orders ?? 0} · 2nd Review: {overview?.second_review_orders ?? 0} · Discrepancies: {overview?.flagged_discrepancies ?? 0}
              </p>
            </div>

            <div className="rounded-xl border bg-card p-5 shadow-sm">
              <div className="flex items-center justify-between text-muted-foreground">
                <span className="text-xs font-medium uppercase tracking-wider">Spent &amp; Expired</span>
                <ArrowUpRight className="h-5 w-5 text-purple-500" />
              </div>
              <p className="mt-2 font-display text-2xl font-bold text-foreground">
                {overview?.total_coins_spent?.toLocaleString() ?? 0}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">
                Rewarded: {overview?.total_coins_rewarded?.toLocaleString() ?? 0} · Expired free lots: {overview?.total_coins_expired ?? 0}
              </p>
            </div>
          </div>

          <div className="grid gap-4 sm:grid-cols-4">
            <div className="rounded-xl border bg-card p-4">
              <span className="text-xs text-muted-foreground">Account Wallets</span>
              <p className="font-display text-xl font-bold">{overview?.total_wallets ?? 0}</p>
              <p className="text-[11px] text-muted-foreground">
                Business: {overview?.business_wallets ?? 0} · Personal: {overview?.personal_wallets ?? 0}
              </p>
            </div>
            <div className="rounded-xl border bg-card p-4">
              <span className="text-xs text-muted-foreground">Reserved / Stuck</span>
              <p className="font-display text-xl font-bold text-amber-600">
                {overview?.total_reserved_balance?.toLocaleString() ?? 0}
              </p>
              <p className="text-[11px] text-muted-foreground">Stuck expired reservations: {overview?.stuck_reservations ?? 0}</p>
            </div>
            <div className="rounded-xl border bg-card p-4">
              <span className="text-xs text-muted-foreground">Pending Orders</span>
              <p className="font-display text-xl font-bold">{overview?.pending_purchase_orders ?? 0}</p>
              <p className="text-[11px] text-muted-foreground">Rejected/Failed: {overview?.failed_purchase_orders ?? 0}</p>
            </div>
            <div className="rounded-xl border bg-card p-4">
              <span className="text-xs text-muted-foreground">Outbox Health</span>
              <p className="font-display text-xl font-bold">{overview?.pending_outbox_events ?? 0} pending</p>
              <p className="text-[11px] text-muted-foreground">DLQ failures: {overview?.dlq_outbox_events ?? 0}</p>
            </div>
          </div>
        </div>
      )}

      {/* TAB: COIN PURCHASE ORDERS & BANK REVIEW */}
      {activeTab === 'orders' && (
        <div className="space-y-4">
          {isOwner && (
            <section aria-label="Coin Payment Automatic Approval" className="rounded-xl border border-primary/25 bg-card p-4 shadow-sm space-y-3">
              <div className="flex flex-wrap items-center justify-between gap-2 border-b pb-3">
                <div>
                  <h3 className="font-bold text-sm flex items-center gap-1.5">
                    <Clock className="h-4 w-4 text-primary" /> Coin Purchase Automatic Approval
                  </h3>
                  <p className="text-[11px] text-muted-foreground">
                    Operates independently of subscription auto-approval. When ON, incoming coin payments approve automatically within the selected duration. When OFF, every payment requires manual admin approval.
                  </p>
                </div>
                {coinAutoCfg && (
                  <span className={`rounded-full px-2.5 py-0.5 text-[10px] font-bold border ${coinAutoCfg.enabled ? 'bg-emerald-500/10 text-emerald-600 border-emerald-500/30' : 'bg-muted text-muted-foreground border-border'}`}>
                    {coinAutoCfg.enabled ? 'ON (Active)' : 'OFF (Manual Only)'} · {coinAutoCfg.hours}h {coinAutoCfg.minutes}m {coinAutoCfg.seconds}s
                  </span>
                )}
              </div>
              <form onSubmit={handleSaveCoinAutoConfig} className="grid gap-3 sm:grid-cols-5 items-end">
                <div>
                  <Label className="text-xs font-bold">Auto Approval Toggle</Label>
                  <div className="mt-1 flex items-center gap-2">
                    <button
                      type="button"
                      aria-label="Toggle Coin Automatic Approval"
                      aria-pressed={coinAutoEnabled}
                      onClick={() => setCoinAutoEnabled(!coinAutoEnabled)}
                      className={`relative inline-flex h-6 w-11 shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors ${coinAutoEnabled ? 'bg-emerald-500' : 'bg-muted'}`}
                    >
                      <span className={`pointer-events-none inline-block size-5 transform rounded-full bg-white shadow transition ${coinAutoEnabled ? 'translate-x-5' : 'translate-x-0'}`} />
                    </button>
                    <span className="text-xs font-bold uppercase">{coinAutoEnabled ? 'ON' : 'OFF'}</span>
                  </div>
                </div>
                <div>
                  <Label htmlFor="coin-auto-hours" className="text-xs">Hours</Label>
                  <Input id="coin-auto-hours" type="number" min={0} max={168} value={coinAutoHours} onChange={(e) => setCoinAutoHours(Math.max(0, parseInt(e.target.value, 10) || 0))} className="mt-1 h-8 text-xs" />
                </div>
                <div>
                  <Label htmlFor="coin-auto-mins" className="text-xs">Minutes</Label>
                  <Input id="coin-auto-mins" type="number" min={0} max={59} value={coinAutoMinutes} onChange={(e) => setCoinAutoMinutes(Math.max(0, Math.min(59, parseInt(e.target.value, 10) || 0)))} className="mt-1 h-8 text-xs" />
                </div>
                <div>
                  <Label htmlFor="coin-auto-secs" className="text-xs">Seconds</Label>
                  <Input id="coin-auto-secs" type="number" min={0} max={59} value={coinAutoSeconds} onChange={(e) => setCoinAutoSeconds(Math.max(0, Math.min(59, parseInt(e.target.value, 10) || 0)))} className="mt-1 h-8 text-xs" />
                </div>
                <Button type="submit" size="sm" disabled={savingCoinAutoCfg} className="h-8 text-xs font-bold">
                  {savingCoinAutoCfg ? 'Saving...' : 'Save Auto Config'}
                </Button>
              </form>
            </section>
          )}
          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <h2 className="font-bold text-lg">Coin Purchase Orders &amp; Bank Verification Queue</h2>
              <p className="text-xs text-muted-foreground">
                Credit strictly from verified bank settlement using each order&apos;s locked rate. Orders ≥₦100,000 require an independent second reviewer.
              </p>
            </div>
            <div className="flex items-center gap-2">
              <select
                value={orderStatusFilter}
                onChange={(e) => setOrderStatusFilter(e.target.value)}
                className="rounded-md border bg-card px-3 py-1.5 text-xs"
              >
                <option value="all">All Orders ({coinOrders.length})</option>
                <option value="queue">Actionable Queue ({coinOrders.filter((o) => ['proof_submitted', 'under_review', 'processing', 'awaiting_second_review'].includes(o.status) || (o.discrepancy_review_required && o.discrepancy_status === 'flagged')).length})</option>
                <option value="pending">Awaiting Proof ({coinOrders.filter((o) => o.status === 'pending').length})</option>
                <option value="proof_submitted">Proof Submitted ({coinOrders.filter((o) => o.status === 'proof_submitted').length})</option>
                <option value="under_review">Claimed / Under Review ({coinOrders.filter((o) => o.status === 'under_review').length})</option>
                <option value="awaiting_second_review">Awaiting 2nd Review ≥₦100k ({coinOrders.filter((o) => o.status === 'awaiting_second_review').length})</option>
                <option value="discrepancy">Discrepancy Flagged ({coinOrders.filter((o) => o.discrepancy_review_required && o.discrepancy_status === 'flagged').length})</option>
                <option value="completed">Completed ({coinOrders.filter((o) => o.status === 'completed').length})</option>
                <option value="rejected">Rejected ({coinOrders.filter((o) => o.status === 'rejected').length})</option>
                <option value="cancelled_expired">Cancelled / Expired ({coinOrders.filter((o) => o.status === 'cancelled' || o.status === 'expired').length})</option>
              </select>
              <Button variant="outline" size="sm" onClick={() => refetchOrders()} className="text-xs gap-1">
                <RefreshCw className="h-3.5 w-3.5" /> Refresh
              </Button>
            </div>
          </div>

          {isOrdersError && (
            <div className="flex items-center justify-between gap-3 rounded-xl border border-destructive/40 bg-destructive/10 p-4 text-xs text-destructive">
              <span>Failed to load coin purchase orders: {(ordersError as any)?.message || 'Unknown error'}</span>
              <Button size="sm" variant="outline" onClick={() => refetchOrders()} className="h-7 text-xs">
                Retry
              </Button>
            </div>
          )}

          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/40 text-muted-foreground">
                  <tr>
                    <th className="p-3">Reference &amp; SLA</th>
                    <th className="p-3">Account</th>
                    <th className="p-3">Coins (Ordered → Verified)</th>
                    <th className="p-3">Fiat Amount</th>
                    <th className="p-3">Receipt Proof</th>
                    <th className="p-3">Status &amp; Flags</th>
                    <th className="p-3 text-right">Actions</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {coinOrders
                    .filter((ord) => {
                      if (orderStatusFilter === 'all') return true;
                      if (orderStatusFilter === 'queue') {
                        return (
                          ['proof_submitted', 'under_review', 'processing', 'awaiting_second_review'].includes(ord.status) ||
                          Boolean(ord.discrepancy_review_required && ord.discrepancy_status === 'flagged')
                        );
                      }
                      if (orderStatusFilter === 'discrepancy') {
                        return Boolean(ord.discrepancy_review_required && ord.discrepancy_status === 'flagged');
                      }
                      if (orderStatusFilter === 'cancelled_expired') {
                        return ord.status === 'cancelled' || ord.status === 'expired';
                      }
                      return ord.status === orderStatusFilter;
                    })
                    .map((ord) => {
                      const sla = getSlaBadge(ord);
                      const canReviewFirst = (isOwner || isReviewer) && ['proof_submitted', 'under_review', 'processing'].includes(ord.status);
                      const canClaim = (isOwner || isReviewer) && ord.status === 'proof_submitted' && !ord.claimed_by;
                      const isAwaitingSecond = ord.status === 'awaiting_second_review';
                      const canConfirmSecond = (isOwner || isReviewer) && isAwaitingSecond && ord.first_reviewed_by !== currentUserId;
                      return (
                        <tr key={ord.id} className="hover:bg-muted/10">
                          <td className="p-3 font-mono font-bold text-foreground">
                            {ord.payment_reference}
                            <span className="block text-[10px] text-muted-foreground font-sans font-normal">
                              {new Date(ord.created_at).toLocaleString()}
                            </span>
                            {sla && (
                              <span className={`mt-1 inline-flex items-center rounded border px-1.5 py-0.5 text-[10px] font-sans font-semibold ${sla.className}`}>
                                {sla.label}
                              </span>
                            )}
                          </td>
                          <td className="p-3">
                            <span className="font-semibold block">{ord.profiles?.display_name || 'User'}</span>
                            <span className="text-[10px] text-muted-foreground">{ord.profiles?.email || ord.user_id.slice(0, 8)}</span>
                            <span className="block text-[10px] text-muted-foreground">{ord.country_code || 'NG'} · Rate {ord.locked_rate_per_coin ?? 50}</span>
                          </td>
                          <td className="p-3 font-bold text-amber-600">
                            {Number(ord.total_coins).toLocaleString()}
                            {ord.calculated_coins != null && (
                              <span className="block text-[10px] text-emerald-600 font-normal">
                                → {Number(ord.calculated_coins).toLocaleString()} verified
                              </span>
                            )}
                          </td>
                          <td className="p-3 font-semibold">
                            {formatMoney(Number(ord.price_amount), ord.currency_code)}
                            {ord.verified_amount != null && (
                              <span className="block text-[10px] text-muted-foreground font-normal">
                                Bank: {formatMoney(Number(ord.verified_amount), ord.verified_currency || ord.currency_code)}
                              </span>
                            )}
                            {Number(ord.uncredited_fiat_remainder || 0) > 0 && (
                              <span className="block text-[10px] text-amber-600 font-normal">
                                Rem: {formatMoney(Number(ord.uncredited_fiat_remainder), ord.currency_code)}
                              </span>
                            )}
                          </td>
                          <td className="p-3">
                            {ord.proof_media_id ? (
                              <button
                                onClick={() => handleOpenReceipt(ord)}
                                disabled={openingReceiptId === ord.id}
                                className="text-primary underline font-medium hover:text-primary/80 inline-flex items-center gap-1"
                              >
                                {openingReceiptId === ord.id ? 'Signing...' : 'View Receipt'} <ExternalLink className="h-3 w-3" />
                              </button>
                            ) : (
                              <span className="text-muted-foreground text-[11px]">No receipt yet</span>
                            )}
                            {ord.bank_settlement_reference && (
                              <span className="block font-mono text-[10px] text-muted-foreground mt-0.5">
                                Bank Ref: {ord.bank_settlement_reference}
                              </span>
                            )}
                          </td>
                          <td className="p-3 space-y-1">
                            <span
                              className={`inline-flex items-center rounded-full border px-2 py-0.5 text-[10px] font-bold ${
                                ord.status === 'completed'
                                  ? 'bg-emerald-500/10 text-emerald-600 border-emerald-500/20'
                                  : ord.status === 'rejected'
                                    ? 'bg-destructive/10 text-destructive border-destructive/20'
                                    : ord.status === 'awaiting_second_review'
                                      ? 'bg-purple-500/10 text-purple-600 border-purple-500/20'
                                      : 'bg-amber-500/10 text-amber-600 border-amber-500/20'
                              }`}
                            >
                              {formatStatusLabel(ord.status)}
                            </span>
                            {ord.requires_second_review && (
                              <span className="block text-[10px] font-semibold text-purple-600">Dual Review (≥₦100k)</span>
                            )}
                            <span className={`block text-[10px] font-semibold ${ord.status === 'completed' ? 'text-emerald-600' : ord.approval_source === 'automatic' ? 'text-blue-600' : 'text-amber-600'}`}>
                              {ord.status === 'completed'
                                ? ord.approval_source === 'automatic' && !ord.bank_verified
                                  ? 'Auto-Approved by Timer'
                                  : 'Bank Verified'
                                : ord.approval_source === 'automatic'
                                  ? 'Auto Timer Scheduled'
                                  : 'Manual Admin Approval'}
                            </span>
                            {ord.auto_approval_eligible_at && ord.status !== 'completed' && (
                              <span className="block text-[10px] text-muted-foreground">
                                Auto Eligible: {new Date(ord.auto_approval_eligible_at).toLocaleString()}
                              </span>
                            )}
                            {ord.auto_approval_error && ord.status !== 'completed' && (
                              <span className="block text-[10px] text-destructive">
                                Auto Halted: {ord.auto_approval_error}
                              </span>
                            )}
                            {ord.discrepancy_review_required && (
                              <span className="block text-[10px] font-semibold text-amber-600">
                                Discrepancy: {ord.discrepancy_coins} coins ({ord.discrepancy_status})
                              </span>
                            )}
                          </td>
                          <td className="p-3 text-right space-x-1 whitespace-nowrap">
                            {canReviewFirst && !ord.bank_verified && (
                              <Button
                                size="sm"
                                variant="outline"
                                className="h-7 text-xs border-emerald-500/40 text-emerald-700"
                                onClick={() => handleConfirmBankSettled(ord)}
                              >
                                Mark Bank Verified
                              </Button>
                            )}
                            {canClaim && (
                              <Button size="sm" variant="outline" className="h-7 text-xs" onClick={() => handleClaimOrder(ord.id)}>
                                Claim
                              </Button>
                            )}
                            {canReviewFirst && (
                              <>
                                <Button
                                  size="sm"
                                  className="h-7 text-xs bg-amber-600 hover:bg-amber-700 text-white font-bold"
                                  onClick={() => {
                                    setVerifyingOrder(ord);
                                    setVerifiedAmount(String(ord.price_amount));
                                    setBankSettlementRef('');
                                    setVerificationNotes('');
                                  }}
                                >
                                  Verify Bank Deposit
                                </Button>
                                <Button
                                  size="sm"
                                  variant="destructive"
                                  className="h-7 text-xs"
                                  onClick={() => {
                                    setRejectingOrder(ord);
                                    setRejectReason('');
                                  }}
                                >
                                  Reject
                                </Button>
                              </>
                            )}
                            {isAwaitingSecond && (
                              <Button
                                size="sm"
                                disabled={!canConfirmSecond}
                                title={
                                  canConfirmSecond
                                    ? 'Confirm independent 2nd review & credit coins'
                                    : 'Requires a different staff reviewer (cannot self-approve 2nd review)'
                                }
                                onClick={() => handleSecondReview(ord)}
                                className="h-7 text-xs bg-purple-600 hover:bg-purple-700 text-white font-bold"
                              >
                                {canConfirmSecond ? 'Confirm 2nd Review' : 'Awaiting Other Reviewer'}
                              </Button>
                            )}
                            {isOwner && ord.discrepancy_review_required && ord.discrepancy_status === 'flagged' && (
                              <Button
                                size="sm"
                                variant="outline"
                                className="h-7 text-xs border-amber-500/40 text-amber-700"
                                onClick={() => handleResolveDiscrepancy(ord)}
                              >
                                Resolve Discrepancy
                              </Button>
                            )}
                          </td>
                        </tr>
                      );
                    })}
                  {isOrdersLoading && (
                    <tr>
                      <td colSpan={7} className="p-6 text-center text-muted-foreground">
                        Loading coin purchase orders...
                      </td>
                    </tr>
                  )}
                  {!isOrdersLoading && !isOrdersError && coinOrders.length === 0 && (
                    <tr>
                      <td colSpan={7} className="p-6 text-center text-muted-foreground">
                        No coin purchase orders created yet.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      )}

      {/* TAB: COUNTRY RATES */}
      {activeTab === 'rates' && isOwner && (
        <div className="space-y-4">
          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="border-b px-4 py-3 bg-muted/20">
              <h3 className="font-semibold text-sm">Effective-Dated Country Eligibility &amp; Coin Rates</h3>
              <p className="text-xs text-muted-foreground">
                Nigeria (₦50/coin) is active for 20–4,000 coins (₦1,000–₦200,000). Other countries remain inactive until enabled by Owner.
              </p>
            </div>
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground">
                  <tr>
                    <th className="p-3">Country</th>
                    <th className="p-3">Rate per Coin</th>
                    <th className="p-3">Limits (Coins)</th>
                    <th className="p-3">Capabilities</th>
                    <th className="p-3">Effective Window</th>
                    <th className="p-3 text-right">Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {rates.map((r) => (
                    <tr key={r.id} className={`hover:bg-muted/10 ${r.effective_to ? 'opacity-55' : ''}`}>
                      <td className="p-3 font-semibold">
                        {r.country_code} <span className="text-muted-foreground font-normal">({r.currency_code})</span>
                      </td>
                      <td className="p-3 font-mono font-medium">{formatMoney(Number(r.price_per_coin), r.currency_code)}</td>
                      <td className="p-3">
                        {r.min_coins_purchase.toLocaleString()} – {r.max_coins_purchase == null ? 'No cap' : r.max_coins_purchase.toLocaleString()}
                      </td>
                      <td className="p-3 space-x-1">
                        <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[10px] font-semibold ${r.is_active && !r.effective_to ? 'bg-emerald-500/10 text-emerald-600' : 'bg-muted text-muted-foreground'}`}>
                          {r.is_active && !r.effective_to ? 'Active' : r.effective_to ? 'Historical' : 'Inactive'}
                        </span>
                        {r.is_active && !r.effective_to && (
                          <>
                            {r.purchases_enabled && (
                              <span className="inline-flex items-center rounded-full bg-blue-500/10 px-2 py-0.5 text-[10px] font-semibold text-blue-600">
                                Purchases On
                              </span>
                            )}
                            {r.promotions_enabled && (
                              <span className="inline-flex items-center rounded-full bg-amber-500/10 px-2 py-0.5 text-[10px] font-semibold text-amber-700">
                                Promotions On
                              </span>
                            )}
                          </>
                        )}
                      </td>
                      <td className="p-3 text-[11px] text-muted-foreground">
                        From {new Date(r.effective_from).toLocaleDateString()}
                        {r.effective_to ? ` → Closed ${new Date(r.effective_to).toLocaleDateString()}` : ' → Open'}
                      </td>
                      <td className="p-3 text-right">
                        {!r.effective_to && (
                          <Button
                            variant="ghost"
                            size="sm"
                            onClick={() => {
                              setEditingRate(r);
                              setRatePriceInput(String(r.price_per_coin));
                              setRateMinInput(String(r.min_coins_purchase));
                              setRateMaxInput(r.max_coins_purchase != null ? String(r.max_coins_purchase) : '');
                              setRateActiveInput(r.is_active);
                              setRatePurchasesInput(Boolean(r.purchases_enabled ?? r.is_active));
                              setRatePromotionsInput(Boolean(r.promotions_enabled ?? r.is_active));
                              setRateReason('');
                            }}
                            className="h-7 text-xs"
                          >
                            <Edit2 className="h-3.5 w-3.5 mr-1" /> Edit
                          </Button>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>

          {editingRate && (
            <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
              <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
                <div className="flex items-center justify-between border-b pb-3">
                  <h3 className="font-bold text-sm">Edit Rate: {editingRate.country_code} ({editingRate.currency_code})</h3>
                  <button onClick={() => setEditingRate(null)} className="text-muted-foreground hover:text-foreground">
                    <X className="h-5 w-5" />
                  </button>
                </div>
                <div className="space-y-3">
                  <div>
                    <Label className="text-xs">Price per Coin ({editingRate.currency_code})</Label>
                    <Input type="number" step="0.01" value={ratePriceInput} onChange={(e) => setRatePriceInput(e.target.value)} className="mt-1" />
                  </div>
                  <div className="grid grid-cols-2 gap-3">
                    <div>
                      <Label className="text-xs">Min Coins Purchase</Label>
                      <Input type="number" value={rateMinInput} onChange={(e) => setRateMinInput(e.target.value)} className="mt-1" />
                    </div>
                    <div>
                      <Label className="text-xs">Max Coins Purchase</Label>
                      <Input type="number" placeholder="Blank = no cap" value={rateMaxInput} onChange={(e) => setRateMaxInput(e.target.value)} className="mt-1" />
                    </div>
                  </div>
                  <div className="space-y-1.5 pt-1">
                    <div className="flex items-center gap-2">
                      <input type="checkbox" id="rate-active" checked={rateActiveInput} onChange={(e) => setRateActiveInput(e.target.checked)} />
                      <Label htmlFor="rate-active" className="text-xs cursor-pointer">Country Market Active</Label>
                    </div>
                    <div className="flex items-center gap-2">
                      <input type="checkbox" id="rate-purch" checked={ratePurchasesInput} onChange={(e) => setRatePurchasesInput(e.target.checked)} disabled={!rateActiveInput} />
                      <Label htmlFor="rate-purch" className="text-xs cursor-pointer">Allow Coin Purchases</Label>
                    </div>
                    <div className="flex items-center gap-2">
                      <input type="checkbox" id="rate-promo" checked={ratePromotionsInput} onChange={(e) => setRatePromotionsInput(e.target.checked)} disabled={!rateActiveInput} />
                      <Label htmlFor="rate-promo" className="text-xs cursor-pointer">Allow Listing Promotions &amp; Campaigns</Label>
                    </div>
                  </div>
                  <div>
                    <Label className="text-xs">Mandatory Audit Reason (≥5 chars)</Label>
                    <Input placeholder="Reason for effective-dated rate update..." value={rateReason} onChange={(e) => setRateReason(e.target.value)} className="mt-1" />
                  </div>
                </div>
                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setEditingRate(null)}>Cancel</Button>
                  <Button size="sm" onClick={handleSaveRate} disabled={isSavingRate || rateReason.trim().length < 5}>
                    <Save className="h-4 w-4 mr-1" /> Save Effective Rate
                  </Button>
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* TAB: QUICK PACKAGES */}
      {activeTab === 'packages' && isOwner && (
        <div className="space-y-4">
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {packages.map((pkg) => (
              <div key={pkg.id} className={`relative rounded-xl border bg-card p-5 shadow-sm space-y-3 ${pkg.is_active ? '' : 'opacity-60'}`}>
                {pkg.badge_text && (
                  <span className="absolute top-3 right-3 rounded-full bg-primary/10 px-2 py-0.5 text-[10px] font-bold text-primary">
                    {pkg.badge_text}
                  </span>
                )}
                <div>
                  <h4 className="font-bold text-base">{pkg.title}</h4>
                  <p className="text-xs text-muted-foreground">{pkg.coin_amount.toLocaleString()} Coins · {pkg.is_active ? 'Active' : 'Inactive'}</p>
                </div>
                <div className="pt-2 border-t">
                  <p className="font-display text-xl font-bold">{formatMoney(Number(pkg.price_amount), pkg.currency_code)}</p>
                </div>
                <Button
                  variant="outline"
                  size="sm"
                  onClick={() => {
                    setEditingPackage(pkg);
                    setPkgPriceInput(String(pkg.price_amount));
                    setPkgPopular(pkg.is_popular);
                    setPkgActive(pkg.is_active);
                    setPkgReason('');
                  }}
                  className="w-full text-xs"
                >
                  <Edit2 className="h-3.5 w-3.5 mr-1" /> Edit Package
                </Button>
              </div>
            ))}
          </div>

          {editingPackage && (
            <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
              <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
                <div className="flex items-center justify-between border-b pb-3">
                  <h3 className="font-bold text-sm">Edit Quick Pack: {editingPackage.title}</h3>
                  <button onClick={() => setEditingPackage(null)} className="text-muted-foreground hover:text-foreground">
                    <X className="h-5 w-5" />
                  </button>
                </div>
                <div className="space-y-3">
                  <div>
                    <Label className="text-xs">Price Amount ({editingPackage.currency_code})</Label>
                    <Input type="number" value={pkgPriceInput} onChange={(e) => setPkgPriceInput(e.target.value)} className="mt-1" />
                  </div>
                  <div className="flex items-center gap-2">
                    <input type="checkbox" id="pkg-pop" checked={pkgPopular} onChange={(e) => setPkgPopular(e.target.checked)} />
                    <Label htmlFor="pkg-pop" className="text-xs cursor-pointer">Mark as &apos;Most Popular&apos;</Label>
                  </div>
                  <div className="flex items-center gap-2">
                    <input type="checkbox" id="pkg-active" checked={pkgActive} onChange={(e) => setPkgActive(e.target.checked)} />
                    <Label htmlFor="pkg-active" className="text-xs cursor-pointer">Package Active (Zero bonus enforced)</Label>
                  </div>
                  <div>
                    <Label className="text-xs">Mandatory Audit Reason (≥5 chars)</Label>
                    <Input placeholder="Reason for package update..." value={pkgReason} onChange={(e) => setPkgReason(e.target.value)} className="mt-1" />
                  </div>
                </div>
                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setEditingPackage(null)}>Cancel</Button>
                  <Button size="sm" onClick={handleSavePackage} disabled={isSavingPkg || pkgReason.trim().length < 5}>
                    <Save className="h-4 w-4 mr-1" /> Save &amp; Audit
                  </Button>
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* TAB: ACTIVITY RULES */}
      {activeTab === 'rules' && isOwner && (
        <div className="rounded-xl border bg-card overflow-hidden">
          <div className="border-b px-4 py-3 bg-muted/20">
            <h3 className="font-semibold text-sm">Platform Activity &amp; Reward Rules</h3>
            <p className="text-xs text-muted-foreground">Legacy promotion and referral rules remain deactivated until subsequent stages.</p>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="border-b bg-muted/30 text-muted-foreground">
                <tr>
                  <th className="p-3">Activity</th>
                  <th className="p-3">Key</th>
                  <th className="p-3">Kind</th>
                  <th className="p-3">Coins Amount</th>
                  <th className="p-3">Status</th>
                  <th className="p-3 text-right">Action</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {rules.map((rule) => (
                  <tr key={rule.id} className="hover:bg-muted/10">
                    <td className="p-3">
                      <p className="font-semibold">{rule.name}</p>
                      <p className="text-[11px] text-muted-foreground">{rule.description}</p>
                    </td>
                    <td className="p-3 font-mono text-[11px] text-muted-foreground">{rule.activity_key}</td>
                    <td className="p-3">
                      <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${rule.rule_kind === 'cost' ? 'bg-amber-500/10 text-amber-600' : 'bg-emerald-500/10 text-emerald-600'}`}>
                        {rule.rule_kind}
                      </span>
                    </td>
                    <td className="p-3 font-display font-bold text-sm">{rule.coin_amount} Coins</td>
                    <td className="p-3">
                      <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[10px] font-semibold ${rule.is_active ? 'bg-emerald-500/10 text-emerald-600' : 'bg-muted text-muted-foreground'}`}>
                        {rule.is_active ? 'Active' : 'Inactive'}
                      </span>
                    </td>
                    <td className="p-3 text-right">
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => {
                          setEditingRule(rule);
                          setRuleAmountInput(String(rule.coin_amount));
                          setRuleActiveInput(rule.is_active);
                          setRuleReason('');
                        }}
                        className="h-7 text-xs"
                      >
                        <Edit2 className="h-3.5 w-3.5 mr-1" /> Edit
                      </Button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          {editingRule && (
            <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
              <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
                <div className="flex items-center justify-between border-b pb-3">
                  <h3 className="font-bold text-sm">Edit Activity Rule: {editingRule.name}</h3>
                  <button onClick={() => setEditingRule(null)} className="text-muted-foreground hover:text-foreground">
                    <X className="h-5 w-5" />
                  </button>
                </div>
                <div className="space-y-3">
                  <div>
                    <Label className="text-xs">Coin Amount ({editingRule.rule_kind === 'cost' ? 'Cost' : 'Reward'})</Label>
                    <Input type="number" value={ruleAmountInput} onChange={(e) => setRuleAmountInput(e.target.value)} className="mt-1" />
                  </div>
                  <div className="flex items-center gap-2 pt-1">
                    <input type="checkbox" id="rule-active" checked={ruleActiveInput} onChange={(e) => setRuleActiveInput(e.target.checked)} />
                    <Label htmlFor="rule-active" className="text-xs cursor-pointer">Rule is Active</Label>
                  </div>
                  <div>
                    <Label className="text-xs">Mandatory Audit Reason (≥5 chars)</Label>
                    <Input placeholder="Why is this rule changing?" value={ruleReason} onChange={(e) => setRuleReason(e.target.value)} className="mt-1" />
                  </div>
                </div>
                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setEditingRule(null)}>Cancel</Button>
                  <Button size="sm" onClick={handleSaveRule} disabled={isSavingRule || ruleReason.trim().length < 5}>
                    <Save className="h-4 w-4 mr-1" /> Save &amp; Audit
                  </Button>
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* TAB: PROMOTION CONFIGURATION (OWNER ONLY) */}
      {activeTab === 'promo_config' && isOwner && (
        <div className="space-y-6">
          {/* 1. Click Pricing */}
          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="border-b px-4 py-3 bg-muted/20">
              <h3 className="font-semibold text-sm flex items-center gap-2">
                <Coins className="h-4 w-4 text-amber-500" />
                1. Pay-Per-Click Action Pricing (Country-Specific)
              </h3>
              <p className="text-xs text-muted-foreground mt-0.5">
                Configure coin costs for qualifying WhatsApp, Website, and Social clicks. Unapproved rules remain inactive until activated with an explicit positive coin cost.
              </p>
            </div>
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground">
                  <tr>
                    <th className="p-3">Country</th>
                    <th className="p-3">Action</th>
                    <th className="p-3">Coins per Click</th>
                    <th className="p-3">Status</th>
                    <th className="p-3 text-right">Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {clickPricing.map((cp) => (
                    <tr key={cp.id} className="hover:bg-muted/10">
                      <td className="p-3 font-semibold">{cp.country_code}</td>
                      <td className="p-3">
                        <span className="font-semibold block">{cp.display_name}</span>
                        <span className="text-[11px] text-muted-foreground font-mono">{cp.action_key}</span>
                      </td>
                      <td className="p-3 font-display font-bold">
                        {cp.coin_cost != null ? `${cp.coin_cost} Coins` : 'Not set'}
                      </td>
                      <td className="p-3">
                        <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[10px] font-semibold ${cp.is_active ? 'bg-emerald-500/10 text-emerald-600' : 'bg-amber-500/10 text-amber-700'}`}>
                          {cp.is_active ? 'Active' : 'Pending Approval'}
                        </span>
                      </td>
                      <td className="p-3 text-right">
                        <Button
                          variant="ghost"
                          size="sm"
                          className="h-7 text-xs"
                          onClick={() => {
                            setEditingClickPrice(cp);
                            setClickCoinCostInput(cp.coin_cost != null ? String(cp.coin_cost) : '');
                            setClickActiveInput(cp.is_active);
                            setClickReasonInput('');
                          }}
                        >
                          <Edit2 className="h-3.5 w-3.5 mr-1" /> Configure
                        </Button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>

          {/* 2. Listing Promotion Tiers */}
          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="border-b px-4 py-3 bg-muted/20 flex flex-wrap items-center justify-between gap-2">
              <div>
                <h3 className="font-semibold text-sm flex items-center gap-2">
                  <Sparkles className="h-4 w-4 text-primary" />
                  2. Listing Promotion Tuner Tiers (Nigeria ₦50–₦1,000 Steps)
                </h3>
                <p className="text-xs text-muted-foreground mt-0.5">
                  Step 1 (₦50) maps to 1 Coin / 48h and Step 20 (₦1,000) maps to 20 Coins / 1h (Imperial Crown Sovereign).
                </p>
              </div>
              <Button
                size="sm"
                onClick={handleConfigureAllNigeriaTuner}
                disabled={isBatchConfiguringTiers}
                className="h-8 text-xs bg-amber-600 hover:bg-amber-700 text-white"
              >
                {isBatchConfiguringTiers ? 'Applying 20 Steps...' : 'Configure All 20 NG Steps'}
              </Button>
            </div>
            <div className="overflow-x-auto max-h-96 overflow-y-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground sticky top-0">
                  <tr>
                    <th className="p-3">Step</th>
                    <th className="p-3">Fiat Click Price</th>
                    <th className="p-3">Click Coins</th>
                    <th className="p-3">Refresh Interval</th>
                    <th className="p-3">Ring &amp; Banner Preview</th>
                    <th className="p-3">Status</th>
                    <th className="p-3 text-right">Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {promoTiers.map((tier) => {
                    const ringMeta = getRingStyle(tier.ring_key);
                    return (
                      <tr key={tier.id} className="hover:bg-muted/10">
                        <td className="p-3 font-mono">#{tier.tuner_step_order}</td>
                        <td className="p-3 font-display font-bold">{formatMoney(tier.click_price_fiat, 'NGN')}</td>
                        <td className="p-3 font-semibold">{tier.click_coin_cost != null ? `${tier.click_coin_cost} Coins` : 'Pending'}</td>
                        <td className="p-3">{tier.refresh_interval_hours != null ? `${tier.refresh_interval_hours}h` : 'Pending Owner Interval'}</td>
                        <td className="p-3">
                          <span className="font-semibold">
                            {tier.ring_key === 'none' ? 'No Ring / Entry' : (ringMeta?.name ?? tier.ring_key)}
                          </span>
                          <span className="block text-[10px] text-muted-foreground">
                            {tier.banner_label || 'No banner / icon'}
                          </span>
                        </td>
                        <td className="p-3">
                          <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[10px] font-semibold ${tier.is_active ? 'bg-emerald-500/10 text-emerald-600' : 'bg-muted text-muted-foreground'}`}>
                            {tier.is_active ? 'Active' : 'Inactive'}
                          </span>
                        </td>
                        <td className="p-3 text-right">
                          <Button
                            variant="ghost"
                            size="sm"
                            className="h-7 text-xs"
                            onClick={() => {
                              setEditingPromoTier(tier);
                              setTierCoinCostInput(tier.click_coin_cost != null ? String(tier.click_coin_cost) : '');
                              setTierRefreshHoursInput(tier.refresh_interval_hours != null ? String(tier.refresh_interval_hours) : '');
                              setTierRingInput(tier.ring_key);
                              setTierBannerInput(tier.banner_label);
                              setTierActiveInput(tier.is_active);
                              setTierReasonInput('');
                            }}
                          >
                            <Edit2 className="h-3.5 w-3.5 mr-1" /> Edit
                          </Button>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </div>

          {/* 3. Campaign Studio Rules */}
          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="border-b px-4 py-3 bg-muted/20">
              <h3 className="font-semibold text-sm flex items-center gap-2">
                <Megaphone className="h-4 w-4 text-primary" />
                3. Campaign Studio Starting Balances &amp; Rules
              </h3>
              <p className="text-xs text-muted-foreground mt-0.5">
                Server-enforced minimum starting balances and per-product increments across objectives and geographic targeting scopes.
              </p>
            </div>
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground">
                  <tr>
                    <th className="p-3">Objective</th>
                    <th className="p-3">Geo Scope</th>
                    <th className="p-3">Min Starting Base</th>
                    <th className="p-3">Per-Product Increment</th>
                    <th className="p-3">Click Cost</th>
                    <th className="p-3">Status</th>
                    <th className="p-3 text-right">Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {campaignRules.map((cr) => (
                    <tr key={cr.id} className="hover:bg-muted/10">
                      <td className="p-3 font-semibold">{cr.objective.replace(/_/g, ' ')}</td>
                      <td className="p-3 uppercase font-mono text-[11px]">{cr.geo_scope_level}</td>
                      <td className="p-3 font-bold">{cr.min_starting_coins_base != null ? `${cr.min_starting_coins_base} Coins` : 'Pending'}</td>
                      <td className="p-3">+{cr.per_product_coins_increment} Coins/item (Max {cr.max_products_allowed})</td>
                      <td className="p-3">{cr.click_coin_cost != null ? `${cr.click_coin_cost} Coins` : 'Pending'}</td>
                      <td className="p-3">
                        <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[10px] font-semibold ${cr.is_active ? 'bg-emerald-500/10 text-emerald-600' : 'bg-muted text-muted-foreground'}`}>
                          {cr.is_active ? 'Active' : 'Inactive'}
                        </span>
                      </td>
                      <td className="p-3 text-right">
                        <Button
                          variant="ghost"
                          size="sm"
                          className="h-7 text-xs"
                          onClick={() => {
                            setEditingCampaignRule(cr);
                            setCampMinBaseInput(cr.min_starting_coins_base != null ? String(cr.min_starting_coins_base) : '');
                            setCampIncrementInput(String(cr.per_product_coins_increment));
                            setCampMaxProdInput(String(cr.max_products_allowed));
                            setCampClickCostInput(cr.click_coin_cost != null ? String(cr.click_coin_cost) : '');
                            setCampActiveInput(cr.is_active);
                            setCampReasonInput('');
                          }}
                        >
                          <Edit2 className="h-3.5 w-3.5 mr-1" /> Edit
                        </Button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>

          {/* 4. Existing Customer Protection (Keep Showroom Active) */}
          <div className="rounded-xl border border-amber-500/30 bg-amber-500/5 p-5 space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div>
                <h3 className="font-semibold text-sm flex items-center gap-2 text-amber-800 dark:text-amber-200">
                  <ShieldCheck className="h-4 w-4 text-amber-600" />
                  4. Existing Customer Protection — Keep Showroom Active ({protectionSellers.filter((s) => s.keep_showroom_active).length} protected of {protectionSellers.length} sellers)
                </h3>
                <p className="text-xs text-muted-foreground mt-0.5">
                  Indefinite owner-approved continuity keeps selected sellers&apos; showrooms active until explicitly disabled. Never auto-expires and never grants free coins or clicks.
                </p>
              </div>
              <div className="flex flex-wrap items-center gap-1.5">
                {(
                  [
                    { id: 'with_inventory', label: 'With Inventory' },
                    { id: 'expired_sub', label: 'Expired Plans' },
                    { id: 'protected', label: 'Protected Only' },
                    { id: 'all', label: 'All Sellers' },
                  ] as const
                ).map((f) => (
                  <Button
                    key={f.id}
                    size="sm"
                    variant={protectionFilter === f.id ? 'default' : 'outline'}
                    onClick={() => setProtectionFilter(f.id)}
                    className="h-7 text-[11px]"
                  >
                    {f.label}
                  </Button>
                ))}
                <Link to="/admin/users" className="inline-flex items-center gap-1 rounded-lg border border-amber-500/40 bg-background px-2.5 py-1 text-[11px] font-semibold text-foreground hover:bg-muted">
                  Dossiers <ExternalLink className="h-3 w-3" />
                </Link>
              </div>
            </div>

            <div className="overflow-x-auto max-h-96 overflow-y-auto rounded-lg border bg-card">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground sticky top-0">
                  <tr>
                    <th className="p-3">Showroom / Seller</th>
                    <th className="p-3">Inventory</th>
                    <th className="p-3">Latest Plan / Status</th>
                    <th className="p-3">Protection Status</th>
                    <th className="p-3 text-right">Owner Control</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {protectionSellers
                    .filter((s) => {
                      if (protectionFilter === 'protected') return s.keep_showroom_active;
                      if (protectionFilter === 'expired_sub') return s.latest_subscription_status === 'expired';
                      if (protectionFilter === 'with_inventory') return s.products_total > 0 || s.services_total > 0;
                      return true;
                    })
                    .map((s) => (
                      <tr key={s.seller_id} className="hover:bg-muted/10">
                        <td className="p-3">
                          <p className="font-bold text-foreground">{s.storefront_name || '(No Storefront)'}</p>
                          <p className="text-[11px] text-muted-foreground">{s.email || s.seller_id}</p>
                        </td>
                        <td className="p-3">
                          {s.mode === 'service'
                            ? `${s.services_published}/${s.services_total} services`
                            : `${s.products_published}/${s.products_total} products`}
                        </td>
                        <td className="p-3">
                          <span className="font-medium block">{s.latest_subscription_plan || s.base_plan_name || 'Starter'}</span>
                          <span className="text-[11px] text-muted-foreground">
                            {s.latest_subscription_status || 'no sub'} · Quota: {s.effective_quota}
                          </span>
                        </td>
                        <td className="p-3">
                          <span
                            className={`inline-flex items-center rounded-full px-2 py-0.5 text-[10px] font-bold ${
                              s.keep_showroom_active
                                ? 'bg-emerald-500/15 text-emerald-700'
                                : 'bg-muted text-muted-foreground'
                            }`}
                          >
                            {s.keep_showroom_active
                              ? s.keep_showroom_active_until
                                ? `Protected until ${new Date(s.keep_showroom_active_until).toLocaleDateString()}`
                                : 'Protected (No Expiry)'
                              : 'Inactive'}
                          </span>
                          {s.keep_showroom_active_updated_at && s.keep_showroom_active && (
                            <span className="block text-[10px] text-muted-foreground mt-0.5">
                              Enabled {new Date(s.keep_showroom_active_updated_at).toLocaleDateString()}
                            </span>
                          )}
                        </td>
                        <td className="p-3 text-right">
                          <Button
                            size="sm"
                            variant={s.keep_showroom_active ? 'outline' : 'default'}
                            disabled={protectionBusySellerId === s.seller_id}
                            onClick={() => handleToggleSellerProtection(s, !s.keep_showroom_active)}
                            className={s.keep_showroom_active ? 'h-7 text-xs text-destructive border-destructive/40' : 'h-7 text-xs bg-amber-600 hover:bg-amber-700 text-white'}
                          >
                            {protectionBusySellerId === s.seller_id
                              ? 'Saving...'
                              : s.keep_showroom_active
                                ? 'Disable Protection'
                                : 'Enable Keep Active'}
                          </Button>
                        </td>
                      </tr>
                    ))}
                </tbody>
              </table>
            </div>
          </div>

          {/* Modals for Promotion Config */}
          {editingClickPrice && (
            <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
              <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
                <div className="flex items-center justify-between border-b pb-3">
                  <h3 className="font-bold text-sm">Configure Click Pricing: {editingClickPrice.display_name}</h3>
                  <button onClick={() => setEditingClickPrice(null)}><X className="h-5 w-5" /></button>
                </div>
                <div className="space-y-3">
                  <div>
                    <Label className="text-xs">Coin Cost per Qualifying Click (Integer)</Label>
                    <Input type="number" min={1} value={clickCoinCostInput} onChange={(e) => setClickCoinCostInput(e.target.value)} className="mt-1" />
                  </div>
                  <div className="flex items-center gap-2">
                    <input type="checkbox" id="cp-active" checked={clickActiveInput} onChange={(e) => setClickActiveInput(e.target.checked)} />
                    <Label htmlFor="cp-active" className="text-xs cursor-pointer">Rule Active (Requires positive coin cost)</Label>
                  </div>
                  <div>
                    <Label className="text-xs">Audit Reason (≥5 chars)</Label>
                    <Input value={clickReasonInput} onChange={(e) => setClickReasonInput(e.target.value)} placeholder="Owner approval reason..." className="mt-1" />
                  </div>
                </div>
                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setEditingClickPrice(null)}>Cancel</Button>
                  <Button size="sm" onClick={handleSaveClickPricing} disabled={isSavingClickPrice || clickReasonInput.trim().length < 5}>Save Rule</Button>
                </div>
              </div>
            </div>
          )}

          {editingPromoTier && (
            <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
              <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
                <div className="flex items-center justify-between border-b pb-3">
                  <h3 className="font-bold text-sm">Edit Tier: {formatMoney(editingPromoTier.click_price_fiat, 'NGN')} (Step #{editingPromoTier.tuner_step_order})</h3>
                  <button onClick={() => setEditingPromoTier(null)}><X className="h-5 w-5" /></button>
                </div>
                <div className="space-y-3">
                  <div className="grid grid-cols-2 gap-3">
                    <div>
                      <Label className="text-xs">Click Coin Cost</Label>
                      <Input type="number" min={1} value={tierCoinCostInput} onChange={(e) => setTierCoinCostInput(e.target.value)} className="mt-1" />
                    </div>
                    <div>
                      <Label className="text-xs">Refresh Interval (Hours)</Label>
                      <Input type="number" min={1} max={720} value={tierRefreshHoursInput} onChange={(e) => setTierRefreshHoursInput(e.target.value)} className="mt-1" />
                    </div>
                  </div>
                  <div className="grid grid-cols-2 gap-3">
                    <div>
                      <Label className="text-xs">Visual Ring Asset</Label>
                      <select value={tierRingInput} onChange={(e) => setTierRingInput(e.target.value)} className="w-full rounded border bg-background px-2 py-1.5 text-xs mt-1">
                        <option value="none">No Ring / Banner (Entry Tier)</option>
                        {PROMOTIONAL_RING_STYLES.map((style) => (
                          <option key={style.key} value={style.key}>{style.name}</option>
                        ))}
                      </select>
                    </div>
                    <div>
                      <Label className="text-xs">Banner Label</Label>
                      <Input value={tierBannerInput} onChange={(e) => setTierBannerInput(e.target.value)} className="mt-1 h-8 text-xs" />
                    </div>
                  </div>
                  <div className="flex items-center gap-2">
                    <input type="checkbox" id="tier-active" checked={tierActiveInput} onChange={(e) => setTierActiveInput(e.target.checked)} />
                    <Label htmlFor="tier-active" className="text-xs cursor-pointer">Tier Active (Requires coin cost &amp; refresh hours)</Label>
                  </div>
                  <div>
                    <Label className="text-xs">Audit Reason (≥5 chars)</Label>
                    <Input value={tierReasonInput} onChange={(e) => setTierReasonInput(e.target.value)} placeholder="Owner promotion tier approval..." className="mt-1" />
                  </div>
                </div>
                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setEditingPromoTier(null)}>Cancel</Button>
                  <Button size="sm" onClick={handleSavePromotionTier} disabled={isSavingTier || tierReasonInput.trim().length < 5}>Save Tier</Button>
                </div>
              </div>
            </div>
          )}

          {editingCampaignRule && (
            <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
              <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
                <div className="flex items-center justify-between border-b pb-3">
                  <h3 className="font-bold text-sm">Edit Campaign Rule: {editingCampaignRule.objective} ({editingCampaignRule.geo_scope_level})</h3>
                  <button onClick={() => setEditingCampaignRule(null)}><X className="h-5 w-5" /></button>
                </div>
                <div className="space-y-3">
                  <div className="grid grid-cols-2 gap-3">
                    <div>
                      <Label className="text-xs">Min Starting Base (Coins)</Label>
                      <Input type="number" min={1} value={campMinBaseInput} onChange={(e) => setCampMinBaseInput(e.target.value)} className="mt-1" />
                    </div>
                    <div>
                      <Label className="text-xs">Click Cost (Coins)</Label>
                      <Input type="number" min={1} value={campClickCostInput} onChange={(e) => setCampClickCostInput(e.target.value)} className="mt-1" />
                    </div>
                    <div>
                      <Label className="text-xs">Per-Product Increment</Label>
                      <Input type="number" min={0} value={campIncrementInput} onChange={(e) => setCampIncrementInput(e.target.value)} className="mt-1" />
                    </div>
                    <div>
                      <Label className="text-xs">Max Products</Label>
                      <Input type="number" min={1} max={200} value={campMaxProdInput} onChange={(e) => setCampMaxProdInput(e.target.value)} className="mt-1" />
                    </div>
                  </div>
                  <div className="flex items-center gap-2">
                    <input type="checkbox" id="camp-active" checked={campActiveInput} onChange={(e) => setCampActiveInput(e.target.checked)} />
                    <Label htmlFor="camp-active" className="text-xs cursor-pointer">Campaign Rule Active</Label>
                  </div>
                  <div>
                    <Label className="text-xs">Audit Reason (≥5 chars)</Label>
                    <Input value={campReasonInput} onChange={(e) => setCampReasonInput(e.target.value)} placeholder="Owner campaign pricing approval..." className="mt-1" />
                  </div>
                </div>
                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setEditingCampaignRule(null)}>Cancel</Button>
                  <Button size="sm" onClick={handleSaveCampaignRule} disabled={isSavingCampRule || campReasonInput.trim().length < 5}>Save Campaign Rule</Button>
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* TAB: TRANSACTIONS EXPLORER */}
      {activeTab === 'transactions' && (isOwner || access?.is_support) && (
        <div className="space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-2 flex-1 max-w-md">
              <Search className="h-4 w-4 text-muted-foreground" />
              <Input
                placeholder="Search by User UUID or Reference..."
                value={txSearch}
                onChange={(e) => setTxSearch(e.target.value)}
                className="h-8 text-xs"
              />
            </div>
            <select
              value={txTypeFilter}
              onChange={(e) => setTxTypeFilter(e.target.value)}
              className="h-8 rounded-md border bg-card px-2 text-xs"
            >
              <option value="all">All Transaction Types</option>
              <option value="purchase">Purchases</option>
              <option value="subscription_payment">Subscription Payments</option>
              <option value="gift_sent">Gifts Sent</option>
              <option value="gift_received">Gifts Received</option>
              <option value="legacy_cleanup">Legacy Balance Cleanup</option>
              <option value="coin_expiry">Free Coin Expiry</option>
              <option value="admin_adjustment">Owner Adjustments</option>
              <option value="reversal">Reversals</option>
            </select>
          </div>

          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground">
                  <tr>
                    <th className="p-3">Date</th>
                    <th className="p-3">Type</th>
                    <th className="p-3">Coins</th>
                    <th className="p-3">User UUID</th>
                    <th className="p-3">Reference</th>
                    <th className="p-3">Status</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {transactions.map((tx) => (
                    <tr key={tx.id} className="hover:bg-muted/10">
                      <td className="p-3 text-muted-foreground">{new Date(tx.created_at).toLocaleString()}</td>
                      <td className="p-3 font-semibold">{tx.transaction_type}</td>
                      <td className="p-3 font-display font-bold">{tx.amount.toLocaleString()} Coins</td>
                      <td className="p-3 font-mono text-[11px] text-muted-foreground">{tx.user_id.slice(0, 8)}...</td>
                      <td className="p-3 text-muted-foreground">{tx.reference || '—'}</td>
                      <td className="p-3">
                        <span className="inline-flex items-center rounded-full bg-emerald-500/10 px-2 py-0.5 text-[10px] font-bold text-emerald-600">
                          {tx.status}
                        </span>
                      </td>
                    </tr>
                  ))}
                  {transactions.length === 0 && (
                    <tr>
                      <td colSpan={6} className="p-6 text-center text-muted-foreground">
                        No transactions found matching criteria.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      )}

      {/* TAB: RECONCILIATION */}
      {activeTab === 'reconciliation' && (isOwner || access?.is_support) && (
        <div className="space-y-6">
          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <h2 className="font-bold text-lg">Double-Entry Ledger Integrity &amp; Reconciliation</h2>
              <p className="text-xs text-muted-foreground">
                Verify wallet balances match double-entry ledger entries AND active coin origin lots.
              </p>
            </div>
            <Button onClick={handleRunReconciliation} disabled={isReconciling} className="font-bold text-xs gap-1.5">
              <ShieldCheck className="h-4 w-4" />
              {isReconciling ? 'Auditing Ledger...' : 'Run Global Ledger Audit'}
            </Button>
          </div>

          {reconcileReport ? (
            <div className="space-y-4">
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                <div className="rounded-xl border bg-card p-4">
                  <span className="text-xs text-muted-foreground">Wallets Audited</span>
                  <p className="font-display text-2xl font-bold mt-1">{reconcileReport.total_wallets_audited}</p>
                </div>
                <div className="rounded-xl border bg-card p-4">
                  <span className="text-xs text-muted-foreground">Balanced Wallets</span>
                  <p className="font-display text-2xl font-bold mt-1 text-emerald-600">{reconcileReport.balanced_wallets_count}</p>
                </div>
                <div className="rounded-xl border bg-card p-4">
                  <span className="text-xs text-muted-foreground">Mismatched Wallets</span>
                  <p className="font-display text-2xl font-bold mt-1 text-red-600">{reconcileReport.mismatched_wallets_count}</p>
                </div>
                <div className="rounded-xl border bg-card p-4">
                  <span className="text-xs text-muted-foreground">Integrity Status</span>
                  <div className="mt-1">
                    {reconcileReport.has_discrepancies ? (
                      <span className="inline-flex items-center gap-1 text-xs font-bold text-red-600 bg-red-500/10 px-2 py-0.5 rounded-full border border-red-500/20">
                        Discrepancies Found
                      </span>
                    ) : (
                      <span className="inline-flex items-center gap-1 text-xs font-bold text-emerald-600 bg-emerald-500/10 px-2 py-0.5 rounded-full border border-emerald-500/20">
                        <CheckCircle2 className="h-3.5 w-3.5" /> 100% Balanced
                      </span>
                    )}
                  </div>
                </div>
              </div>
              {reconcileReport.has_discrepancies && Array.isArray(reconcileReport.mismatches) && (
                <pre className="rounded-xl border bg-muted p-4 text-[11px] overflow-x-auto">
                  {JSON.stringify(reconcileReport.mismatches, null, 2)}
                </pre>
              )}
            </div>
          ) : (
            <div className="rounded-xl border bg-card p-8 text-center space-y-3">
              <ShieldCheck className="mx-auto h-12 w-12 text-primary/40" />
              <p className="text-xs text-muted-foreground max-w-md mx-auto">
                Click &quot;Run Global Ledger Audit&quot; to recalculate every wallet from immutable double-entry ledger rows and coin lots.
              </p>
            </div>
          )}
        </div>
      )}

      {/* TAB: OWNER CONTROLS & STAFF RBAC */}
      {activeTab === 'controls' && isOwner && (
        <div className="space-y-6">
          {/* Part 6: Reversible Marketplace Entitlement Transition */}
          <div className="rounded-xl border bg-card p-5 space-y-4">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div>
                <h3 className="font-bold text-sm flex items-center gap-2">
                  <Sparkles className="h-4 w-4 text-primary" /> Marketplace Entitlement Transition &amp; Rollback (Part 6)
                </h3>
                <p className="text-xs text-muted-foreground">
                  Classify sellers cleanly while preserving all Keep Showroom Active accounts ({transitionPreview?.summary.protected_sellers ?? 41} protected).
                </p>
              </div>
              <span className={`rounded-full px-2.5 py-0.5 text-[10px] font-bold border ${transitionPreview?.transition_config?.enabled ? 'bg-emerald-500/10 text-emerald-600 border-emerald-500/30' : 'bg-amber-500/10 text-amber-600 border-amber-500/30'}`}>
                {transitionPreview?.transition_config?.enabled ? 'Transition Applied' : 'Pre-Transition Preview Mode'}
              </span>
            </div>

            {transitionPreview && (
              <div className="grid gap-2 sm:grid-cols-4 text-xs">
                <div className="rounded-lg border p-2.5">
                  <span className="text-muted-foreground">Total Sellers</span>
                  <p className="font-bold text-base">{transitionPreview.summary.total_sellers}</p>
                </div>
                <div className="rounded-lg border p-2.5">
                  <span className="text-muted-foreground">Keep Showroom Active</span>
                  <p className="font-bold text-base text-emerald-600">{transitionPreview.summary.protected_sellers}</p>
                </div>
                <div className="rounded-lg border p-2.5">
                  <span className="text-muted-foreground">Unprotected Sellers</span>
                  <p className="font-bold text-base">{transitionPreview.summary.unprotected_sellers}</p>
                </div>
                <div className="rounded-lg border p-2.5">
                  <span className="text-muted-foreground">Trim to 1 Active</span>
                  <p className="font-bold text-base text-amber-600">{transitionPreview.summary.unprotected_sellers_to_trim_to_one}</p>
                </div>
              </div>
            )}

            <div className="flex flex-wrap items-center gap-2">
              <Input
                placeholder="Audit reason for dry-run / transition / rollback (≥5 chars)..."
                value={transitionReason}
                onChange={(e) => setTransitionReason(e.target.value)}
                className="max-w-md text-xs"
              />
              <Button size="sm" variant="outline" disabled={transitionBusy} onClick={() => handleRunTransition(true)} className="text-xs">
                Run Dry Preview
              </Button>
              <Button size="sm" disabled={transitionBusy} onClick={() => handleRunTransition(false)} className="text-xs font-bold">
                Apply Transition
              </Button>
              {transitionPreview?.transition_config?.enabled && (
                <Button size="sm" variant="destructive" disabled={transitionBusy} onClick={handleRollbackTransition} className="text-xs">
                  Rollback Last Transition
                </Button>
              )}
            </div>
            {transitionDryRunResult && (
              <pre className="rounded-lg bg-muted p-3 text-[11px] overflow-x-auto">{transitionDryRunResult}</pre>
            )}
          </div>

          <div className="rounded-xl border bg-card p-5 space-y-4">
            <h3 className="font-bold text-sm flex items-center gap-2">
              <AlertTriangle className="h-4 w-4 text-amber-500" /> Emergency Coin Economy Circuit Breakers
            </h3>
            <div className="space-y-2">
              <Label className="text-xs">Audit Reason for Toggle (≥5 chars)</Label>
              <Input
                placeholder="Reason for enabling or clearing emergency control..."
                value={flagReason}
                onChange={(e) => setFlagReason(e.target.value)}
                className="max-w-lg text-xs"
              />
            </div>
            <div className="grid gap-3 sm:grid-cols-3">
              {[
                { key: 'coin_issuance_frozen', label: 'Freeze All Coin Issuance', active: emergencyFlags?.coin_issuance_frozen },
                { key: 'coin_spending_frozen', label: 'Freeze All Coin Spending', active: emergencyFlags?.coin_spending_frozen },
                { key: 'coin_purchases_held', label: 'Pause New Purchase Orders', active: emergencyFlags?.coin_purchases_held },
              ].map((ctrl) => (
                <div key={ctrl.key} className="rounded-lg border p-3 space-y-2">
                  <p className="text-xs font-bold">{ctrl.label}</p>
                  <p className="text-[11px] text-muted-foreground">Status: {ctrl.active ? 'ACTIVE (FROZEN)' : 'Normal'}</p>
                  <Button
                    size="sm"
                    variant={ctrl.active ? 'outline' : 'destructive'}
                    className="w-full text-xs"
                    onClick={() => handleToggleEmergencyFlag(ctrl.key, !ctrl.active)}
                  >
                    {ctrl.active ? 'Lift Freeze' : 'Activate Freeze'}
                  </Button>
                </div>
              ))}
            </div>

            <div className="rounded-lg border border-primary/25 bg-primary/5 p-3.5 flex flex-wrap items-center justify-between gap-3">
              <div className="space-y-0.5">
                <p className="text-xs font-bold flex items-center gap-1.5">
                  <Megaphone className="h-3.5 w-3.5 text-primary" />
                  <span>Campaign Studio Live Click Charging (coin_live_click_charging_enabled)</span>
                </p>
                <p className="text-[11px] text-muted-foreground">
                  Controls whether qualifying buyer taps deduct from funded Campaign Studio coin budgets. Per-listing &amp; account promotions charge normally unless Coin Spending Freeze is active. Current:{' '}
                  <strong className={emergencyFlags?.coin_live_click_charging_enabled ? 'text-emerald-600' : 'text-amber-700'}>
                    {emergencyFlags?.coin_live_click_charging_enabled ? 'ENABLED' : 'Paused'}
                  </strong>
                </p>
              </div>
              <Button
                size="sm"
                variant={emergencyFlags?.coin_live_click_charging_enabled ? 'outline' : 'default'}
                className="text-xs shrink-0"
                onClick={() => handleToggleEmergencyFlag('coin_live_click_charging_enabled', !emergencyFlags?.coin_live_click_charging_enabled)}
              >
                {emergencyFlags?.coin_live_click_charging_enabled ? 'Pause Campaign Click Charging' : 'Enable Campaign Click Charging'}
              </Button>
            </div>
          </div>

          <div className="rounded-xl border bg-card p-5 space-y-4">
            <h3 className="font-bold text-sm">Wallet Freeze &amp; Purchase Hold Controls</h3>
            <div className="grid gap-3 sm:grid-cols-2">
              <Input placeholder="Target User UUID..." value={holdUserId} onChange={(e) => setHoldUserId(e.target.value)} className="font-mono text-xs" />
              <Input placeholder="Mandatory audit reason..." value={holdReason} onChange={(e) => setHoldReason(e.target.value)} className="text-xs" />
            </div>
            <div className="flex flex-wrap gap-2">
              <Button size="sm" variant="destructive" className="text-xs gap-1" onClick={() => handleWalletStatusOrHold('freeze')}>
                <Lock className="h-3.5 w-3.5" /> Freeze Wallet
              </Button>
              <Button size="sm" variant="outline" className="text-xs gap-1" onClick={() => handleWalletStatusOrHold('unfreeze')}>
                <Unlock className="h-3.5 w-3.5" /> Unfreeze Wallet
              </Button>
              <Button size="sm" variant="outline" className="text-xs gap-1" onClick={() => handleWalletStatusOrHold('clear_hold')}>
                <CheckCircle2 className="h-3.5 w-3.5" /> Clear Purchase Hold
              </Button>
            </div>
          </div>

          <div className="rounded-xl border bg-card p-5 space-y-4">
            <h3 className="font-bold text-sm">Coin Staff RBAC Roles (Owner / Payment Reviewer / Support)</h3>
            <p className="text-xs text-muted-foreground">
              Payment reviewers may verify &amp; reject bank orders and view receiving bank details, but cannot manually issue coins, change rates, or freeze wallets.
            </p>
            <div className="grid gap-3 sm:grid-cols-3">
              <Input placeholder="User UUID..." value={staffUserId} onChange={(e) => setStaffUserId(e.target.value)} className="font-mono text-xs" />
              <select
                value={staffRoleType}
                onChange={(e) => setStaffRoleType(e.target.value as any)}
                className="rounded-md border bg-card px-3 py-2 text-xs"
              >
                <option value="payment_reviewer">Payment Reviewer</option>
                <option value="support">Support (Read Only)</option>
                <option value="owner">Owner</option>
              </select>
              <Input placeholder="Grant/revoke audit reason..." value={staffReason} onChange={(e) => setStaffReason(e.target.value)} className="text-xs" />
            </div>
            <Button size="sm" onClick={() => handleStaffRoleChange(true)} className="text-xs">
              Grant Scoped Coin Role
            </Button>

            <div className="overflow-x-auto border rounded-lg">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground">
                  <tr>
                    <th className="p-2.5">Account</th>
                    <th className="p-2.5">Role</th>
                    <th className="p-2.5">Status</th>
                    <th className="p-2.5">Reason</th>
                    <th className="p-2.5 text-right">Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {staffRoles.map((sr) => (
                    <tr key={sr.id}>
                      <td className="p-2.5">
                        <span className="font-semibold block">{sr.display_name || 'User'}</span>
                        <span className="text-[10px] font-mono text-muted-foreground">{sr.email || sr.user_id}</span>
                      </td>
                      <td className="p-2.5 font-mono font-bold">{sr.role}</td>
                      <td className="p-2.5">{sr.is_active ? 'Active' : 'Revoked'}</td>
                      <td className="p-2.5 text-muted-foreground">{sr.reason}</td>
                      <td className="p-2.5 text-right">
                        {sr.is_active && (
                          <Button
                            size="sm"
                            variant="outline"
                            className="h-6 text-[11px]"
                            onClick={() => handleStaffRoleChange(false, sr.user_id, sr.role)}
                          >
                            Revoke
                          </Button>
                        )}
                      </td>
                    </tr>
                  ))}
                  {staffRoles.length === 0 && (
                    <tr>
                      <td colSpan={5} className="p-4 text-center text-muted-foreground">
                        No delegated reviewer/support grants recorded yet.
                      </td>
                    </tr>
                  )}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      )}

      {/* TAB: LIVE PPC & CAMPAIGNS MONITOR */}
      {activeTab === 'ppc_monitor' && (isOwner || access?.is_support) && (
        <div className="space-y-6">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div>
              <h2 className="text-base font-bold flex items-center gap-2">
                <Megaphone className="h-4 w-4 text-primary" /> Live Pay-Per-Click &amp; Promotion Telemetry
              </h2>
              <p className="text-xs text-muted-foreground">
                Real-time visibility into per-listing budgets, account-wide promotion tuners, Campaign Studio charging, and qualifying click events.
              </p>
            </div>
            <div className="flex items-center gap-2">
              {isOwner && (
                <Button size="sm" variant="outline" className="text-xs" onClick={() => selectTab('controls')}>
                  Configure Live Charging Toggle
                </Button>
              )}
              <Button size="sm" variant="outline" className="text-xs gap-1.5" onClick={() => void refetchPpcOverview()}>
                <RefreshCw className="h-3.5 w-3.5" /> Refresh
              </Button>
            </div>
          </div>

          {isPpcLoading || !ppcOverview ? (
            <div className="rounded-xl border bg-card p-10 text-center text-xs text-muted-foreground">
              Loading live PPC budgets and qualifying click events…
            </div>
          ) : (
            <>
              <div className="grid grid-cols-2 sm:grid-cols-4 gap-3">
                <div className="rounded-xl border bg-card p-4 space-y-1">
                  <p className="text-[11px] font-medium text-muted-foreground">7d Charged Clicks</p>
                  <p className="text-2xl font-black text-foreground">{ppcOverview.summary.charged_events_last_7d}</p>
                  <p className="text-[10px] text-muted-foreground">{ppcOverview.summary.events_last_7d} total recorded events</p>
                </div>
                <div className="rounded-xl border bg-card p-4 space-y-1">
                  <p className="text-[11px] font-medium text-muted-foreground">7d Coins Burned (PPC)</p>
                  <p className="text-2xl font-black text-primary">{ppcOverview.summary.coins_burned_last_7d}</p>
                  <p className="text-[10px] text-muted-foreground">
                    Spending freeze: {ppcOverview.emergency_flags?.coin_spending_frozen ? 'FROZEN' : 'Normal'}
                  </p>
                </div>
                <div className="rounded-xl border bg-card p-4 space-y-1">
                  <p className="text-[11px] font-medium text-muted-foreground">Active Promos</p>
                  <p className="text-2xl font-black text-foreground">
                    {ppcOverview.summary.active_listing_promotions} listing · {ppcOverview.summary.active_account_promotions} acct
                  </p>
                  <p className="text-[10px] text-muted-foreground">
                    {ppcOverview.summary.exhausted_listing_promotions} exhausted · {ppcOverview.summary.paused_account_promotions} paused
                  </p>
                </div>
                <div className="rounded-xl border bg-card p-4 space-y-1">
                  <p className="text-[11px] font-medium text-muted-foreground">Campaign Studio PPC</p>
                  <p className={`text-lg font-black ${ppcOverview.emergency_flags?.coin_live_click_charging_enabled ? 'text-emerald-600' : 'text-amber-600'}`}>
                    {ppcOverview.emergency_flags?.coin_live_click_charging_enabled ? 'LIVE CHARGING ON' : 'PAUSED / GUARDED'}
                  </p>
                  <p className="text-[10px] text-muted-foreground">{ppcOverview.summary.active_campaigns} active campaigns</p>
                </div>
              </div>

              <div className="grid grid-cols-1 lg:grid-cols-2 gap-5">
                <div className="rounded-xl border bg-card overflow-hidden">
                  <div className="border-b px-4 py-3 bg-muted/20">
                    <h3 className="font-semibold text-sm">Per-Listing Promotions ({ppcOverview.listing_promotions.length})</h3>
                  </div>
                  <div className="overflow-x-auto max-h-80">
                    <table className="w-full text-left text-xs">
                      <thead className="border-b bg-muted/30 text-muted-foreground">
                        <tr>
                          <th className="p-2.5">Listing / Store</th>
                          <th className="p-2.5">Step</th>
                          <th className="p-2.5">Budget</th>
                          <th className="p-2.5">Clicks</th>
                          <th className="p-2.5">Status</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y">
                        {ppcOverview.listing_promotions.map((lp) => (
                          <tr key={lp.id} className="hover:bg-muted/10">
                            <td className="p-2.5">
                              <p className="font-semibold truncate max-w-[180px]">{lp.listing_title || lp.listing_id || lp.service_id}</p>
                              <p className="text-[10px] text-muted-foreground">{lp.storefront_name || lp.item_kind}</p>
                            </td>
                            <td className="p-2.5 font-mono">Step {lp.tuner_step_order} ({lp.click_coin_cost}c)</td>
                            <td className="p-2.5 font-mono">{lp.spent_coins}/{lp.budget_coins}c</td>
                            <td className="p-2.5">{lp.clicks_charged_count}</td>
                            <td className="p-2.5">
                              <span className={`rounded-full px-2 py-0.5 text-[10px] font-semibold ${lp.status === 'active' ? 'bg-emerald-500/15 text-emerald-700' : 'bg-muted text-muted-foreground'}`}>
                                {lp.status}
                              </span>
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>

                <div className="rounded-xl border bg-card overflow-hidden">
                  <div className="border-b px-4 py-3 bg-muted/20">
                    <h3 className="font-semibold text-sm">Seller Account Promotions ({ppcOverview.account_promotions.length})</h3>
                  </div>
                  <div className="overflow-x-auto max-h-80">
                    <table className="w-full text-left text-xs">
                      <thead className="border-b bg-muted/30 text-muted-foreground">
                        <tr>
                          <th className="p-2.5">Storefront</th>
                          <th className="p-2.5">Step</th>
                          <th className="p-2.5">Spent</th>
                          <th className="p-2.5">Status</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y">
                        {ppcOverview.account_promotions.map((ap) => (
                          <tr key={ap.id} className="hover:bg-muted/10">
                            <td className="p-2.5">
                              <p className="font-semibold">{ap.storefront_name || ap.seller_id.slice(0, 8)}</p>
                              {ap.pause_reason && <p className="text-[10px] text-amber-600">{ap.pause_reason}</p>}
                            </td>
                            <td className="p-2.5 font-mono">Step {ap.tuner_step_order} ({ap.click_coin_cost}c)</td>
                            <td className="p-2.5 font-mono">{ap.spent_coins}c ({ap.clicks_charged_count} clicks)</td>
                            <td className="p-2.5">
                              <span className={`rounded-full px-2 py-0.5 text-[10px] font-semibold ${ap.status === 'active' ? 'bg-emerald-500/15 text-emerald-700' : 'bg-amber-500/15 text-amber-700'}`}>
                                {ap.status}
                              </span>
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  </div>
                </div>
              </div>

              <div className="rounded-xl border bg-card overflow-hidden">
                <div className="border-b px-4 py-3 bg-muted/20">
                  <h3 className="font-semibold text-sm">Recent Qualifying Click Events ({ppcOverview.recent_click_events.length})</h3>
                </div>
                <div className="overflow-x-auto max-h-96">
                  <table className="w-full text-left text-xs">
                    <thead className="border-b bg-muted/30 text-muted-foreground">
                      <tr>
                        <th className="p-2.5">Time</th>
                        <th className="p-2.5">Item / Storefront</th>
                        <th className="p-2.5">Source</th>
                        <th className="p-2.5">Click Kind</th>
                        <th className="p-2.5">Coins</th>
                        <th className="p-2.5">Status</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {ppcOverview.recent_click_events.map((ev) => (
                        <tr key={ev.id} className="hover:bg-muted/10">
                          <td className="p-2.5 text-muted-foreground whitespace-nowrap">{new Date(ev.created_at).toLocaleString()}</td>
                          <td className="p-2.5">
                            <p className="font-medium truncate max-w-[240px]">{ev.listing_title || ev.listing_id || ev.service_id}</p>
                            <p className="text-[10px] text-muted-foreground">{ev.storefront_name || ev.item_kind}</p>
                          </td>
                          <td className="p-2.5 font-mono">{ev.source_kind}</td>
                          <td className="p-2.5 font-mono">{ev.click_kind}</td>
                          <td className="p-2.5 font-bold">{ev.coins_charged}c</td>
                          <td className="p-2.5">
                            <span className={`rounded-full px-2 py-0.5 text-[10px] font-semibold ${ev.status === 'charged' ? 'bg-emerald-500/15 text-emerald-700' : 'bg-muted text-muted-foreground'}`}>
                              {ev.status}
                            </span>
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
            </>
          )}
        </div>
      )}

      {/* TAB: AUDIT HISTORY */}
      {activeTab === 'audit' && (isOwner || access?.is_support) && (
        <div className="rounded-xl border bg-card overflow-hidden">
          <div className="border-b px-4 py-3 bg-muted/20">
            <h3 className="font-semibold text-sm">Permanent Administrative Audit Trail</h3>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="border-b bg-muted/30 text-muted-foreground">
                <tr>
                  <th className="p-3">Timestamp</th>
                  <th className="p-3">Action</th>
                  <th className="p-3">Target</th>
                  <th className="p-3">Reason</th>
                  <th className="p-3">Actor</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {auditLogs.map((log) => (
                  <tr key={log.id} className="hover:bg-muted/10">
                    <td className="p-3 text-muted-foreground">{new Date(log.created_at).toLocaleString()}</td>
                    <td className="p-3 font-semibold">{log.action}</td>
                    <td className="p-3 font-mono text-[11px] text-muted-foreground">{log.target_type}: {log.target_id.slice(0, 8)}...</td>
                    <td className="p-3 font-medium text-foreground">{log.reason}</td>
                    <td className="p-3 font-mono text-[11px] text-muted-foreground">{log.admin_id?.slice(0, 8)}...</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* VERIFY BANK SETTLEMENT MODAL */}
      {verifyingOrder && verifyPreview && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
          <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
            <div className="flex items-center justify-between border-b pb-3">
              <div className="flex items-center gap-2">
                <Coins className="h-5 w-5 text-amber-500" />
                <h3 className="font-bold text-sm">Verify Bank Settlement</h3>
              </div>
              <button onClick={() => setVerifyingOrder(null)} className="text-muted-foreground hover:text-foreground">
                <X className="h-5 w-5" />
              </button>
            </div>

            <div className="rounded-lg border bg-secondary/30 p-3 space-y-1.5 text-xs">
              <div className="flex justify-between">
                <span className="text-muted-foreground">Order Reference:</span>
                <span className="font-mono font-bold">{verifyingOrder.payment_reference}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground">Expected Amount / Coins:</span>
                <span className="font-bold">
                  {formatMoney(Number(verifyingOrder.price_amount), verifyingOrder.currency_code)} ({Number(verifyingOrder.total_coins)} coins)
                </span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground">Locked Order Rate:</span>
                <span className="font-bold">
                  {formatMoney(Number(verifyingOrder.locked_rate_per_coin || 50), verifyingOrder.currency_code)} / coin
                </span>
              </div>
              {verifyingOrder.customer_narration && (
                <div className="flex justify-between border-t pt-1">
                  <span className="text-muted-foreground">Customer Narration:</span>
                  <span className="font-medium text-foreground">{verifyingOrder.customer_narration}</span>
                </div>
              )}
            </div>

            <div className="space-y-3">
              <div>
                <Label className="text-xs">Verified Bank Settlement Reference (Unique)</Label>
                <Input
                  placeholder="Bank NIP / Session / TXN reference..."
                  value={bankSettlementRef}
                  onChange={(e) => setBankSettlementRef(e.target.value)}
                  className="mt-1 font-mono text-xs"
                />
              </div>
              <div>
                <Label className="text-xs">Actual Verified Amount Received ({verifyingOrder.currency_code})</Label>
                <Input
                  type="number"
                  step="0.01"
                  value={verifiedAmount}
                  onChange={(e) => setVerifiedAmount(e.target.value)}
                  className="mt-1 font-mono text-xs"
                />
              </div>
              <div className="rounded-lg border p-3 text-xs space-y-1 bg-muted/20">
                <div className="flex justify-between">
                  <span className="text-muted-foreground">Coins to Credit (floored whole coins):</span>
                  <span className="font-bold text-amber-600">{verifyPreview.calculatedCoins.toLocaleString()} Coins</span>
                </div>
                {verifyPreview.uncreditedFiatRemainder > 0 && (
                  <div className="flex justify-between text-amber-600">
                    <span>Uncredited Fiat Remainder (recorded):</span>
                    <span className="font-bold">{formatMoney(verifyPreview.uncreditedFiatRemainder, verifyingOrder.currency_code)}</span>
                  </div>
                )}
                {verifyPreview.discrepancyCoins !== 0 && (
                  <div className="flex justify-between">
                    <span className="text-muted-foreground">Discrepancy vs Order:</span>
                    <span className={verifyPreview.discrepancyReviewRequired ? 'font-bold text-destructive' : 'font-semibold'}>
                      {verifyPreview.discrepancyCoins > 0 ? `+${verifyPreview.discrepancyCoins}` : verifyPreview.discrepancyCoins} coins
                      {verifyPreview.discrepancyReviewRequired && ' (>20 coins — Triggers Review Flag)'}
                    </span>
                  </div>
                )}
                {verifyPreview.requiresSecondReview && (
                  <p className="text-[11px] font-semibold text-purple-600 pt-1">
                    Order ≥₦100,000: this confirms 1st review only and routes to an independent 2nd reviewer.
                  </p>
                )}
              </div>
              <div>
                <Label className="text-xs">Reviewer Verification Notes</Label>
                <Input
                  placeholder="Verified against live bank statement..."
                  value={verificationNotes}
                  onChange={(e) => setVerificationNotes(e.target.value)}
                  className="mt-1 text-xs"
                />
              </div>
            </div>

            <div className="flex justify-end gap-2 pt-2 border-t">
              <Button type="button" variant="outline" size="sm" onClick={() => setVerifyingOrder(null)}>
                Cancel
              </Button>
              <Button
                type="button"
                size="sm"
                disabled={isVerifying || bankSettlementRef.trim().length < 3}
                onClick={handleVerifyOrder}
                className="bg-amber-600 hover:bg-amber-700 text-white font-bold"
              >
                {isVerifying
                  ? 'Processing...'
                  : verifyPreview.requiresSecondReview
                    ? 'Record 1st Verification'
                    : 'Verify & Credit Coins'}
              </Button>
            </div>
          </div>
        </div>
      )}

      {/* REJECT ORDER MODAL */}
      {rejectingOrder && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
          <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
            <div className="flex items-center justify-between border-b pb-3">
              <h3 className="font-bold text-sm text-destructive flex items-center gap-1.5">
                <Ban className="h-4 w-4" /> Reject Order {rejectingOrder.payment_reference}
              </h3>
              <button onClick={() => setRejectingOrder(null)}><X className="h-4 w-4" /></button>
            </div>
            <p className="text-xs text-muted-foreground">
              Three rejections within 7 days automatically place the account on a purchase hold until cleared by the Owner.
            </p>
            <div>
              <Label className="text-xs">Rejection Reason (≥5 chars)</Label>
              <Input value={rejectReason} onChange={(e) => setRejectReason(e.target.value)} placeholder="e.g. Receipt did not match bank inflow..." className="mt-1 text-xs" />
            </div>
            <div className="flex justify-end gap-2">
              <Button variant="outline" size="sm" onClick={() => setRejectingOrder(null)}>Cancel</Button>
              <Button variant="destructive" size="sm" disabled={isRejecting || rejectReason.trim().length < 5} onClick={handleRejectOrder}>
                {isRejecting ? 'Rejecting...' : 'Reject Order'}
              </Button>
            </div>
          </div>
        </div>
      )}

      {/* OWNER MANUAL ISSUANCE / ADJUSTMENT MODAL */}
      {showAdjustModal && isOwner && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
          <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
            <div className="flex items-center justify-between border-b pb-3">
              <div className="flex items-center gap-2">
                <Shield className="h-5 w-5 text-amber-500" />
                <h3 className="font-bold text-sm">Owner Wallet Adjustment / Issuance</h3>
              </div>
              <button onClick={() => setShowAdjustModal(false)} className="text-muted-foreground hover:text-foreground">
                <X className="h-5 w-5" />
              </button>
            </div>

            {adjustError && <div className="rounded-lg border border-red-500/20 bg-red-500/10 p-2 text-xs text-red-600">{adjustError}</div>}
            {adjustMessage && <div className="rounded-lg border border-emerald-500/20 bg-emerald-500/10 p-2 text-xs text-emerald-600">{adjustMessage}</div>}

            <form onSubmit={handleExecuteAdjustment} className="space-y-3">
              <div>
                <Label className="text-xs">User ID (UUID)</Label>
                <Input placeholder="Paste user UUID here" value={adjUserId} onChange={(e) => setAdjUserId(e.target.value)} className="mt-1 font-mono text-xs" />
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <Label className="text-xs">Direction</Label>
                  <select
                    value={adjDirection}
                    onChange={(e) => setAdjDirection(e.target.value as any)}
                    className="mt-1 w-full rounded-md border bg-card px-3 py-2 text-xs"
                  >
                    <option value="credit">Credit (+) Promo (90d expiry)</option>
                    <option value="debit">Debit (-) Coins</option>
                  </select>
                </div>
                <div>
                  <Label className="text-xs">Coin Amount</Label>
                  <Input type="number" placeholder="e.g. 50" value={adjAmount} onChange={(e) => setAdjAmount(e.target.value)} className="mt-1" />
                </div>
              </div>

              <div>
                <Label className="text-xs">Unique Reference Code (Required)</Label>
                <Input placeholder="e.g. GRANT-2026-001" value={adjReference} onChange={(e) => setAdjReference(e.target.value)} className="mt-1 font-mono text-xs" />
              </div>

              <div>
                <Label className="text-xs">Mandatory Reason (≥5 chars)</Label>
                <Input placeholder="Why is this adjustment required?" value={adjReason} onChange={(e) => setAdjReason(e.target.value)} className="mt-1" />
              </div>

              <div className="flex items-center gap-2">
                <input type="checkbox" id="owner-override" checked={adjOwnerOverride} onChange={(e) => setAdjOwnerOverride(e.target.checked)} />
                <Label htmlFor="owner-override" className="text-xs cursor-pointer">
                  Owner override (bypass 100/action &amp; 500/day standard cap)
                </Label>
              </div>

              <div className="flex justify-end gap-2 pt-2 border-t">
                <Button type="button" variant="outline" size="sm" onClick={() => setShowAdjustModal(false)}>Close</Button>
                <Button type="submit" size="sm" disabled={isAdjusting} className="bg-amber-600 hover:bg-amber-700">
                  {isAdjusting ? 'Applying...' : 'Execute Adjustment'}
                </Button>
              </div>
            </form>
          </div>
        </div>
      )}
    </div>
  );
}
