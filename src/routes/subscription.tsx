import { supabase } from '@/integrations/supabase/client';
import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useState, useEffect } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Building, Check, CheckCircle2, Clock, Coins, Copy, CreditCard, RefreshCw, Sparkles, Store, UploadCloud, X } from 'lucide-react';
import { useAuth } from '@/lib/auth';
import { useMySeller, uploadMedia, IMAGE_ACCEPT } from '@/lib/seller';
import { Button } from '@/components/ui/button';
import { formatMoney } from '@/lib/format';
import { pageHead } from '@/lib/seo';
import {
  createPaymentSubmissionFn,
  getAvailablePlansFn,
  getReceivingAccountsFn,
} from '@/lib/subscription.functions';
import { useSubscriptionState } from '@/lib/use-subscription-state';
import { finalizeMediaUpload, signMediaUpload } from '@/lib/media.functions';
import { PRODUCT_ENTITLEMENT_KEYS, SERVICE_ENTITLEMENT_KEYS } from '@/lib/admin';
import { PlanIcon } from '@/components/PlanIcon';
import { MetallicCardWrapper } from '@/components/MetallicPromotionRing';
import {
  fetchWalletSummary,
  fetchActiveCurrencyRates,
  reserveCoinsForSubscription,
  finalizeCoinSubscription,
  releaseCoinReservation,
} from '@/lib/coins';


async function fetchAvailablePlans(mode: 'product' | 'service') {
  try {
    const plans = await getAvailablePlansFn({ data: { mode } });
    if (Array.isArray(plans) && plans.length > 0) return plans;
  } catch (err) {
    console.warn('[subscription] getAvailablePlansFn fallback to client:', err);
  }

  try {
    const { data, error } = await (supabase as any)
      .from('plans')
      .select('*, plan_entitlements(*)')
      .eq('is_active', true)
      .eq('target_mode', mode)
      .order('sort_order', { ascending: true });

    if (error) {
      console.error('[subscription] failed to fetch plans:', error);
      return [];
    }
    return Array.isArray(data) ? data : [];
  } catch {
    return [];
  }
}

async function fetchReceivingAccounts() {
  try {
    const accs = await getReceivingAccountsFn({ data: { currencyCode: 'NGN' } });
    if (Array.isArray(accs) && accs.length > 0) return accs;
  } catch (err) {
    console.warn('[subscription] getReceivingAccountsFn fallback to client:', err);
  }

  try {
    const { data, error } = await (supabase as any)
      .from('receiving_bank_accounts')
      .select('*')
      .eq('is_active', true)
      .eq('currency_code', 'NGN')
      .order('sort_order', { ascending: true });

    if (error) {
      console.error('[subscription] failed to fetch receiving accounts:', error);
      return [];
    }
    return Array.isArray(data) ? data : [];
  } catch {
    return [];
  }
}

function SubscriptionError({ error, reset }: { error?: unknown; reset: () => void }) {
  console.error('[subscription-page-error]', error);
  return (
    <main className="mx-auto max-w-xl px-4 py-16 text-center">
      <div className="mx-auto grid size-12 place-items-center rounded-full bg-primary/10 text-primary mb-3">
        <CreditCard className="size-6" />
      </div>
      <h1 className="text-xl font-bold">Could not load subscriptions</h1>
      <p className="mt-2 text-sm text-muted-foreground">
        We encountered a temporary issue loading your subscription details.
      </p>
      <div className="mt-6 flex justify-center gap-3">
        <Button onClick={() => reset()}>Try again</Button>
        <Button variant="outline" asChild><Link to="/">Return to Feed</Link></Button>
      </div>
    </main>
  );
}

function formatDateSafe(iso: string | null | undefined, fallback = 'No expiry') {
  if (!iso) return fallback;
  try {
    const d = new Date(iso);
    if (isNaN(d.getTime())) return fallback;
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return `${d.getUTCDate()} ${months[d.getUTCMonth()]} ${d.getUTCFullYear()}`;
  } catch {
    return fallback;
  }
}

export const Route = createFileRoute('/subscription')({
  head: () => pageHead('Subscriptions', 'Upgrade your Zitro Market showroom plan.', { noindex: true }),
  errorComponent: SubscriptionError,
  component: SubscriptionPage,
});

function planCapacity(plan: any, mode: 'product' | 'service'): number | null {
  if (!plan) return null;
  const key = mode === 'service' ? 'max_active_services' : 'max_active_listings';
  const entitlements = Array.isArray(plan?.plan_entitlements) ? plan.plan_entitlements : [];
  const value = entitlements.find((item: any) => item && item.key === key)?.int_value;
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

function planAutoRefreshHours(plan: any): number {
  const entitlements = Array.isArray(plan?.plan_entitlements) ? plan.plan_entitlements : [];
  const value = entitlements.find((item: any) => item && item.key === 'auto_refresh_interval_hours')?.int_value;
  return typeof value === 'number' && Number.isFinite(value) && value > 0 ? value : 48;
}

function SubscriptionPage() {
  const { user, loading: authLoading } = useAuth();
  const { data: seller, isLoading: sellerLoading } = useMySeller(user?.id);
  const qc = useQueryClient();
  const navigate = useNavigate();

  const [selectedPlan, setSelectedPlan] = useState<any | null>(null);
  const [step, setStep] = useState<'method' | 'details' | 'upload' | 'processing' | 'coin_success'>('method');
  const [copied, setCopied] = useState(false);
  const [uploading, setUploading] = useState(false);
  const [uploadStatus, setUploadStatus] = useState<string | null>(null);
  const [proofMediaId, setProofMediaId] = useState<string | null>(null);
  const [proofPreview, setProofPreview] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [activeSubmission, setActiveSubmission] = useState<any | null>(null);
  const [countdown, setCountdown] = useState<number>(120);
  const [isDraggingReceipt, setIsDraggingReceipt] = useState(false);

  // Zitro Coin Payment State
  const [coinPaying, setCoinPaying] = useState(false);
  const [coinError, setCoinError] = useState<string | null>(null);
  const [activeCoinReservation, setActiveCoinReservation] = useState<{
    reservationId: string;
    coinsApplied: number;
    discountAmount: number;
    remainingCash: number;
  } | null>(null);

  // 1. Fetch Subscription State
  const { data: subState, refetch: refetchState, activeSubscription: activeSub, activePlan, activePlanId, isPending: subscriptionLoading, error: subscriptionError } = useSubscriptionState(user?.id, seller?.id);

  // 2. Fetch Available Plans matching mode
  const { data: availablePlans = [], isLoading: plansLoading } = useQuery({
    queryKey: ['available-plans', seller?.mode],
    enabled: !!seller?.mode,
    queryFn: () => {
      if (!seller) return [];
      return fetchAvailablePlans(seller.mode);
    },
  });

  // 3. Fetch Receiving Bank Accounts
  const { data: receivingAccounts = [] } = useQuery({
    queryKey: ['receiving-bank-accounts'],
    queryFn: () => fetchReceivingAccounts(),
  });

  // 4. Fetch User Wallet Summary for Coin Payments
  const { data: walletSummary, refetch: refetchWallet } = useQuery({
    queryKey: ['user-wallet-summary', user?.id],
    enabled: !!user?.id,
    queryFn: () => (user?.id ? fetchWalletSummary(user.id) : null),
  });

  // 5. Fetch Active Coin Currency Rates (Dynamic commercial rate)
  const { data: currencyRates = [] } = useQuery({
    queryKey: ['coin-currency-rates'],
    queryFn: () => fetchActiveCurrencyRates(),
  });

  const getActiveRateForPlan = (plan: any): number | null => {
    const currency = plan?.currency_code || 'NGN';
    const match = currencyRates.find((r: any) => r.currency_code === currency);
    return match && Number(match.price_per_coin) > 0 ? Number(match.price_per_coin) : null;
  };

  const handleCloseModal = async () => {
    if (activeCoinReservation) {
      try {
        await releaseCoinReservation(activeCoinReservation.reservationId, 'Modal closed by user');
        void refetchWallet();
      } catch (err) {
        console.warn('Failed to release reservation on modal close:', err);
      }
      setActiveCoinReservation(null);
    }
    setSelectedPlan(null);
    setStep('method');
    setProofMediaId(null);
    setProofPreview(null);
    setActiveSubmission(null);
    setCoinError(null);
  };

  const handlePayWithCoinsFull = async () => {
    if (!selectedPlan || !user?.id || !seller?.id) return;
    setCoinPaying(true);
    setCoinError(null);
    try {
      const effectiveAmount = selectedPlan.is_promo_active && selectedPlan.promo_amount_monthly != null
        ? Number(selectedPlan.promo_amount_monthly)
        : Number(selectedPlan.amount_monthly);
      const coinRate = getActiveRateForPlan(selectedPlan);
      if (!coinRate || coinRate <= 0) {
        setCoinError('Coin payments are currently unavailable because no active currency exchange rate is configured.');
        setCoinPaying(false);
        return;
      }
      const requiredCoins = Math.ceil(effectiveAmount / coinRate);

      const reservation = await reserveCoinsForSubscription(
        user.id,
        seller.id,
        selectedPlan.id,
        requiredCoins,
        effectiveAmount,
        selectedPlan.currency_code || 'NGN',
        0,
        'full_coin'
      );

      await finalizeCoinSubscription(reservation.reservationId);
      await Promise.all([refetchState(), refetchWallet()]);
      setStep('coin_success');
    } catch (err: any) {
      console.error('Full coin payment failed:', err);
      setCoinError(err?.message || 'Coin payment failed. Please check your balance or try again.');
    } finally {
      setCoinPaying(false);
    }
  };

  const handleApplyCoinsPartial = async (coinsToApply: number) => {
    if (!selectedPlan || !user?.id || !seller?.id) return;
    setCoinPaying(true);
    setCoinError(null);
    try {
      const effectiveAmount = selectedPlan.is_promo_active && selectedPlan.promo_amount_monthly != null
        ? Number(selectedPlan.promo_amount_monthly)
        : Number(selectedPlan.amount_monthly);
      const coinRate = getActiveRateForPlan(selectedPlan);
      if (!coinRate || coinRate <= 0) {
        setCoinError('Coin payments are currently unavailable because no active currency exchange rate is configured.');
        setCoinPaying(false);
        return;
      }
      const coinValue = coinsToApply * coinRate;
      const remainingCash = Math.max(0, effectiveAmount - coinValue);

      const reservation = await reserveCoinsForSubscription(
        user.id,
        seller.id,
        selectedPlan.id,
        coinsToApply,
        coinValue,
        selectedPlan.currency_code || 'NGN',
        remainingCash,
        'partial_coin'
      );

      setActiveCoinReservation({
        reservationId: reservation.reservationId,
        coinsApplied: coinsToApply,
        discountAmount: coinValue,
        remainingCash,
      });
      setStep('details');
      void refetchWallet();
    } catch (err: any) {
      console.error('Partial coin reservation failed:', err);
      setCoinError(err?.message || 'Failed to apply coins.');
    } finally {
      setCoinPaying(false);
    }
  };

  const processingSub = subState?.processingSubmission || activeSubmission;

  // Handle countdown timer for processing submission
  useEffect(() => {
    if (!processingSub || processingSub.status === 'active') return;

    const calcRemaining = () => {
      if (!processingSub.auto_activate_at) return 0;
      const target = new Date(processingSub.auto_activate_at).getTime();
      const diff = Math.max(0, Math.round((target - Date.now()) / 1000));
      return diff;
    };

    setCountdown(calcRemaining());

    const interval = setInterval(() => {
      const rem = calcRemaining();
      setCountdown(rem);
      if (rem <= 0) {
        void refetchState();
      }
    }, 1000);

    return () => clearInterval(interval);
  }, [processingSub, refetchState]);

  // If a pending checkout was open when the plan activated elsewhere, close it immediately.
  useEffect(() => {
    if (selectedPlan && activePlanId === selectedPlan.id) {
      setSelectedPlan(null);
      setStep('method');
      setProofMediaId(null);
      setProofPreview(null);
      setActiveSubmission(null);
    }
  }, [selectedPlan, activePlanId]);

  // Auth & Seller Checks
  if (authLoading || sellerLoading) {
    return <main className="p-10 text-center text-sm text-muted-foreground">Loading subscription details…</main>;
  }

  if (!user) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <CreditCard className="mx-auto size-12 text-primary" />
        <h1 className="mt-4 text-2xl font-bold">Seller Subscriptions</h1>
        <p className="mt-2 text-sm text-muted-foreground">Sign in to your Zitro Market account to manage or upgrade your showroom plan.</p>
        <Button asChild className="mt-6">
          <Link to="/auth" search={{ redirect: '/subscription' }}>Sign in</Link>
        </Button>
      </main>
    );
  }

  if (!seller) {
    return (
      <main className="mx-auto max-w-md px-5 py-20 text-center">
        <Store className="mx-auto size-12 text-primary" />
        <h1 className="mt-4 text-2xl font-bold">Open Your Showroom First</h1>
        <p className="mt-2 text-sm text-muted-foreground">You need an active seller account to subscribe to product or service plans.</p>
        <Button asChild className="mt-6">
          <Link to="/sell">Open Seller Centre</Link>
        </Button>
      </main>
    );
  }

  const accountsList = Array.isArray(receivingAccounts) ? receivingAccounts : [];
  const primaryAccount = accountsList[0] ?? {
    bank_name: 'Zenith Bank',
    account_name: 'Zitro Market Global Ltd',
    account_number: '1012345678',
    instructions: 'Include your showroom name in narration and upload your transfer receipt.',
  };

  const handleCopy = (text: string) => {
    void navigator.clipboard.writeText(text);
    setCopied(true);
    setTimeout(() => setCopied(false), 2000);
  };

  const processReceiptFile = async (file: File) => {
    if (!file) return;

    setUploading(true);
    setUploadStatus('Uploading receipt screenshot…');
    try {
      const res = await uploadMedia({
        target: { kind: 'receipt', id: seller.id },
        file,
      });

      if (!res.ok) throw new Error((res as any).message ?? 'Failed to upload receipt');

      setProofMediaId((res as any).mediaId);
      setProofPreview(URL.createObjectURL(file));
      setUploadStatus('Receipt uploaded successfully');
    } catch (err: any) {
      setUploadStatus(null);
      alert(err?.message ?? 'Failed to upload receipt screenshot.');
    } finally {
      setUploading(false);
    }
  };

  const handleFileUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (file) void processReceiptFile(file);
    e.target.value = '';
  };

  const handleSubmitPayment = async () => {
    if (!selectedPlan) return;
    setSubmitting(true);
    try {
      const sub = await createPaymentSubmissionFn({
        data: {
          planId: selectedPlan.id,
          accountId: primaryAccount.id ?? null,
          proofMediaId: proofMediaId ?? null,
          delayMinutes: 2,
          coinReservationId: activeCoinReservation?.reservationId ?? null,
        },
      });
      setActiveSubmission(sub);
      setStep('processing');
      void qc.invalidateQueries({ queryKey: ['seller-subscription-state'] });
    } catch (err: any) {
      alert(err?.message ?? 'Failed to submit payment details.');
    } finally {
      setSubmitting(false);
    }
  };

  const sellerMode: 'product' | 'service' = seller?.mode === 'service' ? 'service' : 'product';
  const activeKeys = sellerMode === 'service' ? SERVICE_ENTITLEMENT_KEYS : PRODUCT_ENTITLEMENT_KEYS;
  const activeRefreshHours = planAutoRefreshHours(activePlan);

  return (
    <main className="mx-auto max-w-5xl px-4 pb-24 pt-8">
      {/* Header */}
      <div className="mb-8 text-center sm:text-left">
        <span className="rounded-full bg-primary/10 px-3 py-1 text-xs font-bold uppercase tracking-wider text-primary">
          {sellerMode === 'product' ? 'Product Merchant' : 'Service Provider'} Showroom
        </span>
        <h1 className="mt-2 font-display text-2xl font-extrabold sm:text-3xl">
          {sellerMode === 'product' ? 'Product Seller Subscriptions' : 'Service Provider Subscriptions'}
        </h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Select a verified subscription plan to increase your active showroom limits, media capacity, and automatic marketplace refresh cadence.
        </p>
      </div>

      {subscriptionError && (
        <div className="mb-6 rounded-xl border border-destructive/40 bg-destructive/10 p-4 text-sm text-destructive flex items-center justify-between">
          <span>Failed to load subscription status.</span>
          <Button variant="outline" size="sm" onClick={() => void refetchState()}>Retry</Button>
        </div>
      )}

      {/* Processing or Awaiting Approval Status Banner */}
      {processingSub && (processingSub.status === 'processing' || processingSub.status === 'awaiting_approval') && (
        <section aria-label="Processing submission" className="mb-8 rounded-2xl border-2 border-amber-500/30 bg-amber-500/5 p-6">
          <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
            <div className="space-y-1">
              <div className="flex items-center gap-2">
                <span className={`flex size-2.5 rounded-full ${countdown > 0 ? 'bg-amber-500 animate-ping' : 'bg-amber-500'}`} />
                <span className="rounded bg-amber-500/20 px-2 py-0.5 text-xs font-bold uppercase text-amber-500">
                  Payment Processing
                </span>
                <span className="font-mono text-xs font-semibold text-muted-foreground">
                  Ref: {processingSub.reference}
                </span>
              </div>
              <h2 className="font-display text-lg font-bold">
                Payment Processing
              </h2>
              <p className="text-xs text-muted-foreground">
                Your payment is being processed. Please wait while we complete the process.
              </p>
            </div>
            {countdown > 0 ? (
              <div className="flex flex-col items-start rounded-xl border bg-card p-3 sm:items-end">
                <div className="flex items-center gap-1.5 text-xs text-muted-foreground">
                  <Clock className="size-4 text-amber-500" />
                  <span>Processing timer:</span>
                </div>
                <p className="font-mono text-xl font-extrabold text-amber-500">
                  {Math.floor(countdown / 60)}m {countdown % 60}s
                </p>
              </div>
            ) : (
              <div className="flex items-center gap-2 rounded-xl border border-amber-500/30 bg-card px-4 py-3 text-xs font-medium text-amber-600">
                <Clock className="size-5 shrink-0 text-amber-500 animate-pulse" />
                <span>Processing in progress</span>
              </div>
            )}
          </div>
        </section>
      )}

      {/* Current Active Subscription Status */}
      {(activeSub || activePlan) && (
        <section aria-label="Active subscription" className="mb-8 rounded-2xl border bg-card p-6 shadow-sm">
          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between border-b pb-4">
            <div>
              <div className="flex items-center gap-2">
                <span className="rounded bg-emerald-500/10 px-2 py-0.5 text-xs font-bold uppercase text-emerald-600 border border-emerald-500/20">
                  Active Subscription
                </span>
                <h2 className="font-display text-xl font-extrabold">{activePlan?.name}</h2>
              </div>
              <p className="mt-1 text-xs text-muted-foreground">
                Active since {formatDateSafe(activeSub?.starts_at, 'Account setup')} · Renews / Expires:{' '}
                <span className="font-semibold text-foreground">
                  {formatDateSafe(activeSub?.expires_at, 'No expiry')}
                </span>
              </p>
            </div>
            <div className="text-right">
              <p className="text-lg font-extrabold text-primary">
                {formatMoney(Number(activePlan?.amount_monthly) || 0, activePlan?.currency_code)}{' '}
                <span className="text-xs font-normal text-muted-foreground">/ month</span>
              </p>
            </div>
          </div>

          {/* Dedicated Automatic Listing Refresh Banner */}
          <div className="mt-4 flex flex-col gap-2 rounded-xl border border-primary/25 bg-primary/5 p-3.5 sm:flex-row sm:items-center sm:justify-between">
            <div className="flex items-center gap-2.5">
              <span className="grid size-8 shrink-0 place-items-center rounded-lg bg-primary/15 text-primary">
                <RefreshCw className="size-4" />
              </span>
              <div>
                <p className="text-xs font-bold uppercase tracking-wider text-primary">
                  Automatic Listing Refresh
                </p>
                <p className="text-xs font-medium text-foreground">
                  Your listings are automatically refreshed every <strong>{activeRefreshHours} hours</strong>.
                </p>
              </div>
            </div>
            <span className="w-fit rounded-full bg-primary/15 px-3 py-1 text-[11px] font-bold text-primary">
              Every {activeRefreshHours} hours
            </span>
          </div>

          {/* Current Entitlements Grid */}
          <div className="mt-4 grid grid-cols-2 gap-3 sm:grid-cols-4">
            {(Array.isArray(activePlan?.plan_entitlements) ? activePlan.plan_entitlements : [])
              .filter((e: any) => e?.key !== 'auto_refresh_interval_hours')
              .map((e: any) => (
                <div key={e?.key || String(Math.random())} className="rounded-lg bg-secondary/50 p-2.5">
                  <p className="text-[10px] uppercase tracking-wider text-muted-foreground">
                    {activeKeys.find(k => k.key === e?.key)?.label ?? e?.key}
                  </p>
                  <p className="mt-0.5 font-display text-base font-bold text-primary">{e?.int_value}</p>
                </div>
              ))}
          </div>
        </section>
      )}

      {/* Available Plans Grid */}
      <h2 className="mb-4 font-display text-xl font-bold">Available Plans</h2>

      {plansLoading ? (
        <p className="text-sm text-muted-foreground">Loading available plans…</p>
      ) : (Array.isArray(availablePlans) ? availablePlans.length : 0) === 0 ? (
        <div className="rounded-xl border border-dashed p-8 text-center text-sm text-muted-foreground">
          No plans currently available for your business mode.
        </div>
      ) : (
        <div className="grid gap-6 md:grid-cols-3">
          {(Array.isArray(availablePlans) ? availablePlans : []).map((plan: any) => {
            const isCurrent = Boolean(activePlanId && activePlanId === plan.id);
            const isFree = Number(plan.amount_monthly) === 0;
            const currentAmount = Number(activePlan?.amount_monthly ?? 0);
            const currentCapacity = planCapacity(activePlan, sellerMode);
            const candidateCapacity = planCapacity(plan, sellerMode);
            const candidateAmount = Number(plan.amount_monthly ?? 0);
            const refreshHours = planAutoRefreshHours(plan);

            // Promotional pricing evaluation
            const isPromo = Boolean(
              plan.is_promo_active &&
              plan.promo_amount_monthly != null &&
              Number(plan.promo_amount_monthly) > 0 &&
              Number(plan.promo_amount_monthly) < Number(plan.amount_monthly)
            );
            const payableAmount = isPromo ? Number(plan.promo_amount_monthly) : Number(plan.amount_monthly);
            const normalAmount = Number(plan.amount_monthly);
            const discountPct = isPromo && normalAmount > 0 ? Math.round(((normalAmount - payableAmount) / normalAmount) * 100) : 0;

            // A plan is upgradeable only when its configured capacity is strictly greater.
            // Missing capacity is treated as unconfigured, never as unlimited.
            const canUpgrade = !activeSub && !activePlan
              ? candidateCapacity !== null && candidateCapacity > 0
              : plan.currency_code === activePlan?.currency_code
                && candidateCapacity !== null
                && currentCapacity !== null
                && candidateCapacity > currentCapacity
                && candidateAmount > currentAmount;
            const isLowerOrSameTier = !isCurrent && !isFree && Boolean(activePlanId && activePlan) && !canUpgrade;
            const isPurchaseBlocked = subscriptionLoading || isCurrent || isLowerOrSameTier || isFree || (!!processingSub && (processingSub.status === 'processing' || processingSub.status === 'awaiting_approval'));

            return (
              <MetallicCardWrapper key={plan.id} ringKey={plan.promo_ring_key} isPromoActive={isPromo} className="h-full">
                <div
                  className={`relative flex h-full flex-col justify-between rounded-2xl border p-6 transition-all ${
                    isCurrent
                      ? 'border-emerald-500 bg-emerald-500/5 ring-2 ring-emerald-500/20 pointer-events-none select-none'
                      : 'border-border bg-card hover:shadow-md'
                  }`}
                >
                {isCurrent && (
                  <span className="absolute -top-3 right-6 rounded-full border border-emerald-500 bg-background px-3 py-0.5 text-[10px] font-extrabold text-emerald-600 shadow">
                    ACTIVE
                  </span>
                )}

                <div>
                  <div className="flex items-center gap-2">
                    <span className="grid size-9 shrink-0 place-items-center rounded-lg bg-primary/10 text-primary">
                      <PlanIcon iconKey={plan.icon_key} className="size-5" />
                    </span>
                    <h3 className="font-display text-xl font-extrabold">{plan.name}</h3>
                  </div>
                  <p className="mt-1 text-xs text-muted-foreground min-h-8">{plan.description}</p>

                  {isFree ? (
                    <div className="mt-4 flex items-baseline gap-1">
                      <span className="text-2xl font-black text-foreground">Free</span>
                    </div>
                  ) : isPromo ? (
                    <div className="mt-4 space-y-0.5">
                      <div className="flex items-center gap-2">
                        <span className="text-xs line-through text-muted-foreground font-semibold">
                          {formatMoney(normalAmount, plan.currency_code)}
                        </span>
                        <span className="rounded-full bg-amber-500/15 border border-amber-500/30 px-2 py-0.5 text-[10px] font-black text-amber-500">
                          {discountPct}% OFF
                        </span>
                      </div>
                      <div className="flex items-baseline gap-1">
                        <span className="text-2xl font-black text-foreground">
                          {formatMoney(payableAmount, plan.currency_code)}
                        </span>
                        <span className="text-xs text-muted-foreground">/ 30 days</span>
                      </div>
                    </div>
                  ) : (
                    <div className="mt-4 flex items-baseline gap-1">
                      <span className="text-2xl font-black text-foreground">
                        {formatMoney(normalAmount, plan.currency_code)}
                      </span>
                      <span className="text-xs text-muted-foreground">/ 30 days</span>
                    </div>
                  )}

                  {/* Dedicated Automatic Listing Refresh Section */}
                  <div className="mt-4 rounded-xl border border-primary/25 bg-primary/5 p-3">
                    <div className="flex items-center gap-1.5 text-[11px] font-bold uppercase tracking-wider text-primary">
                      <RefreshCw className="size-3.5 shrink-0" />
                      <span>Automatic Listing Refresh</span>
                    </div>
                    <p className="mt-1 text-xs font-bold text-foreground">
                      Automatic Listing Refresh: Every {refreshHours} hours
                    </p>
                  </div>

                  {/* Entitlement limits */}
                  <div className="mt-4 space-y-2 border-t pt-4 text-xs">
                    {(Array.isArray(plan?.plan_entitlements) ? plan.plan_entitlements : [])
                      .filter((e: any) => e?.key !== 'auto_refresh_interval_hours')
                      .map((e: any) => (
                        <div key={e?.key || String(Math.random())} className="flex items-center gap-2">
                          <Check className="size-3.5 text-primary shrink-0" />
                          <span>
                            <strong className="text-foreground">{e?.int_value}</strong>{' '}
                            {activeKeys.find(k => k.key === e?.key)?.label ?? e?.key}
                          </span>
                        </div>
                      ))}
                    {(Array.isArray(plan?.benefits) ? plan.benefits : []).map((b: string, i: number) => (
                      <div key={i} className="flex items-center gap-2">
                        <Sparkles className="size-3.5 text-primary shrink-0" />
                        <span>{b}</span>
                      </div>
                    ))}
                  </div>
                </div>

                <div className="mt-8 pt-4 border-t">
                  {isCurrent ? (
                    <Button
                      type="button"
                      variant="ghost"
                      disabled
                      aria-disabled="true"
                      tabIndex={-1}
                      className="pointer-events-none w-full cursor-not-allowed border border-emerald-500/30 bg-emerald-500/10 text-emerald-600 font-bold shadow-none disabled:opacity-100"
                    >
                      ACTIVE
                    </Button>
                  ) : isFree ? (
                    <Button variant="outline" disabled className="w-full cursor-not-allowed">
                      Included
                    </Button>
                  ) : isLowerOrSameTier ? (
                    <Button variant="outline" disabled className="w-full cursor-not-allowed">
                      Unavailable
                    </Button>
                  ) : (
                    <Button
                      className="w-full"
                      disabled={isPurchaseBlocked}
                      aria-disabled={isPurchaseBlocked}
                      onClick={() => {
                        if (isPurchaseBlocked) return;
                        void refetchState();
                        setSelectedPlan(plan);
                        setStep('method');
                        setProofMediaId(null);
                        setProofPreview(null);
                        setUploadStatus(null);
                      }}
                    >
                      {activePlan ? 'Upgrade Plan' : 'Choose Plan'}
                    </Button>
                  )}
                </div>
              </div>
              </MetallicCardWrapper>
            );
          })}
        </div>
      )}

      {/* Manual Checkout Flow Modal */}
      {selectedPlan && !(Array.isArray(availablePlans) ? availablePlans : []).some((p: any) => p.id === activePlanId && p.id === selectedPlan.id) && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4">
          <div className="relative w-full max-w-lg rounded-2xl border bg-card p-6 shadow-2xl">
            <button
              type="button"
              onClick={() => void handleCloseModal()}
              className="absolute right-4 top-4 rounded-full p-1 text-muted-foreground hover:bg-secondary hover:text-foreground"
            >
              <X className="size-5" />
            </button>

            {/* STEP 1: Payment Method Selection */}
            {step === 'method' && (
              <div className="space-y-4">
                <div>
                  <span className="rounded bg-primary/10 px-2 py-0.5 text-xs font-bold uppercase text-primary">
                    Step 1 of 3 · Payment Method
                  </span>
                  <h2 className="mt-1 font-display text-xl font-bold">Select Payment Method</h2>
                  <p className="text-xs text-muted-foreground">
                    Choose your preferred payment method for {selectedPlan.name} ({formatMoney(selectedPlan.is_promo_active && selectedPlan.promo_amount_monthly != null ? Number(selectedPlan.promo_amount_monthly) : Number(selectedPlan.amount_monthly), selectedPlan.currency_code)} for 30 days).
                  </p>
                </div>

                <div className="space-y-3 pt-1">
                  {/* Zitro Coins Option */}
                  {(() => {
                    const effectivePrice = selectedPlan.is_promo_active && selectedPlan.promo_amount_monthly != null
                      ? Number(selectedPlan.promo_amount_monthly)
                      : Number(selectedPlan.amount_monthly);
                    const coinRate = getActiveRateForPlan(selectedPlan);
                    if (!coinRate || coinRate <= 0) {
                      return (
                        <div className="rounded-xl border border-dashed border-border/60 bg-secondary/10 p-4 text-center">
                          <p className="font-semibold text-xs text-foreground">Coin Payments Temporarily Unavailable</p>
                          <p className="text-[11px] text-muted-foreground mt-0.5">
                            Active exchange rates for {selectedPlan.currency_code || 'NGN'} are currently undergoing updates. Please proceed with Direct Bank Transfer below.
                          </p>
                        </div>
                      );
                    }
                    const requiredCoins = Math.ceil(effectivePrice / coinRate);
                    const spendableCoins = walletSummary?.spendable_balance ?? 0;
                    const canPayFull = spendableCoins >= requiredCoins;
                    const hasPartial = spendableCoins > 0 && spendableCoins < requiredCoins;

                    return (
                      <div className={`rounded-xl border-2 p-4 transition-all ${
                        canPayFull
                          ? 'border-amber-500/60 bg-amber-500/10'
                          : hasPartial
                          ? 'border-amber-500/30 bg-amber-500/5'
                          : 'border-border/60 bg-secondary/20'
                      }`}>
                        <div className="flex items-center justify-between">
                          <div className="flex items-center gap-3">
                            <div className="grid size-10 place-items-center rounded-lg bg-amber-500 text-black">
                              <Coins className="size-5" />
                            </div>
                            <div>
                              <div className="flex items-center gap-2">
                                <p className="font-bold text-sm">Pay with Zitro Coins</p>
                                {canPayFull && (
                                  <span className="rounded-full bg-amber-500/20 px-2 py-0.5 text-[10px] font-bold text-amber-500">
                                    Instant 0s
                                  </span>
                                )}
                              </div>
                              <p className="text-xs text-muted-foreground">
                                Your balance: <span className="font-semibold text-foreground">{spendableCoins.toLocaleString()} Coins</span>
                              </p>
                            </div>
                          </div>
                          <div className="text-right">
                            <p className="font-mono text-sm font-extrabold text-amber-500">
                              {requiredCoins.toLocaleString()} Coins
                            </p>
                            <span className="text-[10px] text-muted-foreground">(= {formatMoney(effectivePrice, selectedPlan.currency_code)})</span>
                          </div>
                        </div>

                        {coinError && (
                          <p className="mt-2 text-xs font-semibold text-destructive">{coinError}</p>
                        )}

                        {canPayFull ? (
                          <div className="mt-3">
                            <p className="text-[11px] text-muted-foreground mb-2">
                              You have sufficient coins! Upgrade instantly without bank transfers or awaiting verification.
                            </p>
                            <Button
                              className="w-full bg-amber-500 hover:bg-amber-600 text-black font-bold text-xs"
                              disabled={coinPaying}
                              onClick={() => void handlePayWithCoinsFull()}
                            >
                              {coinPaying ? (
                                <span className="flex items-center gap-1.5"><Clock className="size-3.5 animate-spin" /> Activating Showroom…</span>
                              ) : (
                                <span className="flex items-center gap-1.5"><Sparkles className="size-3.5" /> Pay {requiredCoins.toLocaleString()} Coins & Activate Now</span>
                              )}
                            </Button>
                          </div>
                        ) : hasPartial ? (
                          <div className="mt-3 space-y-2 border-t border-amber-500/20 pt-2.5">
                            <p className="text-[11px] text-muted-foreground">
                              You have <strong className="text-foreground">{spendableCoins.toLocaleString()} coins</strong> (worth <strong>{formatMoney(spendableCoins * coinRate, selectedPlan.currency_code)}</strong>). Apply your coins to discount your bank transfer!
                            </p>
                            <Button
                              variant="outline"
                              className="w-full border-amber-500/40 text-amber-500 hover:bg-amber-500/10 text-xs font-semibold"
                              disabled={coinPaying}
                              onClick={() => void handleApplyCoinsPartial(spendableCoins)}
                            >
                              {coinPaying ? (
                                'Applying Coins…'
                              ) : (
                                `Apply ${spendableCoins.toLocaleString()} Coins (-${formatMoney(spendableCoins * coinRate, selectedPlan.currency_code)}) + Pay Remainder →`
                              )}
                            </Button>
                          </div>
                        ) : (
                          <div className="mt-2.5 flex items-center justify-between text-[11px] text-muted-foreground border-t pt-2">
                            <span>Need coins? Top up your Zitro Coins wallet.</span>
                            <Link to="/wallet" className="font-bold text-amber-500 hover:underline">
                              Top Up Coins →
                            </Link>
                          </div>
                        )}
                      </div>
                    );
                  })()}

                  {/* Card Payment (Coming Soon) */}
                  <div className="relative rounded-xl border border-dashed border-border/80 bg-secondary/30 p-4 opacity-80">
                    <div className="flex items-center justify-between">
                      <div className="flex items-center gap-3">
                        <div className="grid size-10 place-items-center rounded-lg bg-secondary text-muted-foreground">
                          <CreditCard className="size-5" />
                        </div>
                        <div>
                          <p className="font-bold text-sm">Pay with Card</p>
                          <p className="text-xs text-muted-foreground">Mastercard, Visa, Verve</p>
                        </div>
                      </div>
                      <span className="rounded-full bg-amber-500/10 border border-amber-500/20 px-2.5 py-0.5 text-[10px] font-bold uppercase tracking-wider text-amber-500">
                        Coming Soon
                      </span>
                    </div>
                    <p className="mt-2 text-[11px] text-muted-foreground">
                      Direct automated card processing is currently being integrated and will be enabled shortly.
                    </p>
                  </div>

                  {/* Bank Transfer (Active & Recommended) */}
                  <div
                    onClick={() => setStep('details')}
                    className="cursor-pointer rounded-xl border-2 border-primary/50 bg-primary/5 p-4 transition-all hover:border-primary hover:bg-primary/10"
                  >
                    <div className="flex items-center justify-between">
                      <div className="flex items-center gap-3">
                        <div className="grid size-10 place-items-center rounded-lg bg-primary text-primary-foreground">
                          <Building className="size-5" />
                        </div>
                        <div>
                          <p className="font-bold text-sm">Pay with Bank Transfer</p>
                          <p className="text-xs text-muted-foreground">Direct account deposit with 2-minute activation</p>
                        </div>
                      </div>
                      <span className="rounded-full bg-emerald-500/10 border border-emerald-500/20 px-2.5 py-0.5 text-[10px] font-bold uppercase tracking-wider text-emerald-600">
                        Recommended
                      </span>
                    </div>
                    <p className="mt-2 text-[11px] text-muted-foreground">
                      Transfer directly to our designated corporate account and upload your receipt screenshot for instant verification.
                    </p>
                    <Button className="mt-3 w-full text-xs" onClick={() => setStep('details')}>
                      Continue with Bank Transfer →
                    </Button>
                  </div>
                </div>
              </div>
            )}

            {/* STEP 2: Bank Transfer Instructions */}
            {step === 'details' && (() => {
              const effectiveBasePrice = selectedPlan.is_promo_active && selectedPlan.promo_amount_monthly != null
                ? Number(selectedPlan.promo_amount_monthly)
                : Number(selectedPlan.amount_monthly);
              const amountToTransfer = activeCoinReservation ? activeCoinReservation.remainingCash : effectiveBasePrice;

              return (
                <div className="space-y-4">
                  <div>
                    <span className="rounded bg-primary/10 px-2 py-0.5 text-xs font-bold uppercase text-primary">
                      Step 2 of 3 · Bank Transfer Details
                    </span>
                    <h2 className="mt-1 font-display text-xl font-bold">Pay with Bank Transfer</h2>
                    <p className="text-xs text-muted-foreground">
                      Transfer the exact net amount to our official receiving account below.
                    </p>
                  </div>

                  {activeCoinReservation && (
                    <div className="rounded-xl border border-amber-500/30 bg-amber-500/10 p-3 space-y-1.5 text-xs">
                      <div className="flex items-center gap-1.5 font-bold text-amber-500">
                        <Coins className="size-4" />
                        <span>Zitro Coins Discount Applied (Reserved)</span>
                      </div>
                      <div className="flex justify-between text-muted-foreground">
                        <span>Original Plan Price:</span>
                        <span>{formatMoney(effectiveBasePrice, selectedPlan.currency_code)}</span>
                      </div>
                      <div className="flex justify-between font-semibold text-amber-500">
                        <span>Coin Deduction ({activeCoinReservation.coinsApplied.toLocaleString()} Coins):</span>
                        <span>-{formatMoney(activeCoinReservation.discountAmount, selectedPlan.currency_code)}</span>
                      </div>
                      <div className="flex justify-between font-extrabold text-foreground border-t border-amber-500/20 pt-1">
                        <span>Remaining Amount to Transfer:</span>
                        <span className="text-primary font-mono text-sm">{formatMoney(amountToTransfer, selectedPlan.currency_code)}</span>
                      </div>
                    </div>
                  )}

                  <div className="rounded-xl border bg-secondary/30 p-4 space-y-3">
                    <div className="flex items-center justify-between border-b pb-2">
                      <span className="text-xs text-muted-foreground">Plan Selected</span>
                      <span className="font-bold">{selectedPlan.name}</span>
                    </div>
                    <div className="flex items-center justify-between border-b pb-2">
                      <span className="text-xs text-muted-foreground">Amount to Transfer</span>
                      <span className="font-mono text-lg font-extrabold text-primary">
                        {formatMoney(amountToTransfer, selectedPlan.currency_code)}
                      </span>
                    </div>
                    <div>
                      <span className="text-xs text-muted-foreground">Bank Name</span>
                      <p className="font-bold">{primaryAccount.bank_name}</p>
                    </div>
                    <div>
                      <span className="text-xs text-muted-foreground">Account Name</span>
                      <p className="font-bold">{primaryAccount.account_name}</p>
                    </div>
                    <div>
                      <span className="text-xs text-muted-foreground">Account Number</span>
                      <div className="flex items-center justify-between">
                        <span className="font-mono text-xl font-black tracking-wider text-primary">
                          {primaryAccount.account_number}
                        </span>
                        <Button
                          type="button"
                          size="sm"
                          variant="secondary"
                          onClick={() => handleCopy(primaryAccount.account_number)}
                          className="text-xs"
                        >
                          {copied ? <Check className="mr-1 size-3.5 text-primary" /> : <Copy className="mr-1 size-3.5" />}
                          {copied ? 'Copied' : 'Copy'}
                        </Button>
                      </div>
                    </div>
                    {primaryAccount.instructions && (
                      <p className="text-xs italic text-muted-foreground border-t pt-2">
                        {primaryAccount.instructions}
                      </p>
                    )}
                  </div>

                  <div className="rounded-lg bg-primary/5 border border-primary/20 p-3 text-xs text-primary font-medium">
                    Important: Please make the transfer of {formatMoney(amountToTransfer, selectedPlan.currency_code)} now and save a screenshot of your successful debit or transfer receipt before clicking Next.
                  </div>

                  <div className="flex gap-2">
                    <Button
                      variant="outline"
                      className="w-1/3 text-xs"
                      onClick={async () => {
                        if (activeCoinReservation) {
                          try {
                            await releaseCoinReservation(activeCoinReservation.reservationId, 'User changed payment method');
                            void refetchWallet();
                          } catch (err) {
                            console.warn('Failed to release reservation:', err);
                          }
                          setActiveCoinReservation(null);
                        }
                        setStep('method');
                      }}
                    >
                      ← Back
                    </Button>
                    <Button className="w-2/3 text-xs" onClick={() => setStep('upload')}>
                      Next: Upload Transfer Receipt →
                    </Button>
                  </div>
                </div>
              );
            })()}

            {/* STEP 3: Upload Payment Proof */}
            {step === 'upload' && (
              <div className="space-y-4">
                <div>
                  <span className="rounded bg-primary/10 px-2 py-0.5 text-xs font-bold uppercase text-primary">
                    Step 3 of 3 · Payment Receipt
                  </span>
                  <h2 className="mt-1 font-display text-xl font-bold">Upload Transfer Receipt</h2>
                  <p className="text-xs text-muted-foreground">
                    Upload a clear screenshot of your successful bank transfer receipt. Make sure the transaction amount, date and payment details are visible.
                  </p>
                </div>

                {proofPreview ? (
                  <div className="space-y-3">
                    <div className="relative max-h-56 overflow-hidden rounded-xl border bg-black/10">
                      <img src={proofPreview} alt="Receipt Screenshot" className="size-full object-contain" />
                    </div>
                    {uploadStatus && (
                      <p className="flex items-center justify-center gap-1.5 text-xs font-bold text-emerald-600">
                        <CheckCircle2 className="size-4" /> {uploadStatus}
                      </p>
                    )}
                    <Button
                      type="button"
                      variant="outline"
                      size="sm"
                      className="w-full text-xs"
                      onClick={() => {
                        setProofPreview(null);
                        setProofMediaId(null);
                        setUploadStatus(null);
                      }}
                    >
                      Remove and Select Different Image
                    </Button>
                  </div>
                ) : (
                  <label
                    onDragOver={(e) => { e.preventDefault(); e.stopPropagation(); setIsDraggingReceipt(true); }}
                    onDragEnter={(e) => { e.preventDefault(); e.stopPropagation(); setIsDraggingReceipt(true); }}
                    onDragLeave={(e) => { e.preventDefault(); e.stopPropagation(); setIsDraggingReceipt(false); }}
                    onDrop={(e) => {
                      e.preventDefault();
                      e.stopPropagation();
                      setIsDraggingReceipt(false);
                      const file = e.dataTransfer?.files?.[0];
                      if (file) void processReceiptFile(file);
                    }}
                    className={`flex flex-col items-center justify-center rounded-xl border-2 border-dashed p-8 text-center cursor-pointer transition-colors ${
                      isDraggingReceipt ? 'border-primary bg-primary/15' : 'border-primary/40 bg-secondary/20 hover:bg-secondary/40'
                    }`}
                  >
                    <UploadCloud className="size-10 text-primary mb-2" />
                    <span className="text-sm font-bold">Drag and drop or click to select receipt screenshot</span>
                    <span className="text-xs text-muted-foreground mt-1">Supports JPG, JFIF, PNG, WebP, GIF, BMP, TIFF, AVIF, HEIC up to 10MB</span>
                    <input
                      type="file"
                      accept={IMAGE_ACCEPT}
                      className="hidden"
                      onChange={handleFileUpload}
                      disabled={uploading}
                    />
                    {uploading && (
                      <p className="mt-2 text-xs font-bold text-primary animate-pulse">
                        {uploadStatus ?? 'Uploading receipt screenshot…'}
                      </p>
                    )}
                  </label>
                )}

                <div className="flex gap-2 pt-2">
                  <Button variant="outline" className="w-1/3" onClick={() => setStep('details')}>
                    ← Back
                  </Button>
                  <Button
                    className="w-2/3"
                    disabled={!proofMediaId || submitting}
                    onClick={handleSubmitPayment}
                  >
                    {submitting ? 'Submitting…' : 'Submit Payment'}
                  </Button>
                </div>
              </div>
            )}

            {/* STEP 3: Immediate Processing Screen */}
            {step === 'processing' && activeSubmission && (
              <div className="text-center space-y-4 py-2">
                <div className="mx-auto grid size-16 place-items-center rounded-full bg-amber-500/10 text-amber-500">
                  <Clock className="size-8 animate-pulse" />
                </div>
                <div>
                  <h2 className="font-display text-2xl font-extrabold">Payment Processing</h2>
                  <p className="mt-1 text-xs text-muted-foreground">
                    Your payment is being processed. Please wait while we complete the process.
                  </p>
                </div>

                <div className="rounded-xl border bg-secondary/30 p-4 text-left text-xs space-y-2">
                  <div className="flex justify-between">
                    <span className="text-muted-foreground">Selected Plan:</span>
                    <span className="font-bold">{selectedPlan.name}</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-muted-foreground">Amount:</span>
                    <span className="font-bold">
                      {formatMoney(Number(selectedPlan.amount_monthly), selectedPlan.currency_code)}
                    </span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-muted-foreground">Payment Reference:</span>
                    <span className="font-mono font-bold text-primary">{activeSubmission.reference}</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-muted-foreground">Current Status:</span>
                    <span className="rounded bg-amber-500/20 px-1.5 py-0.5 text-[10px] font-bold uppercase text-amber-500">
                      Payment Processing
                    </span>
                  </div>
                  <div className="flex justify-between border-t pt-2">
                    <span className="text-muted-foreground">Processing timer:</span>
                    <span className="font-mono font-bold text-amber-500">
                      {countdown > 0 ? `${Math.floor(countdown / 60)}m ${countdown % 60}s` : 'Processing…'}
                    </span>
                  </div>
                </div>

                <Button
                  className="w-full"
                  onClick={() => {
                    setSelectedPlan(null);
                    void refetchState();
                  }}
                >
                  Return to Subscription Dashboard
                </Button>
              </div>
            )}

            {/* STEP 4: Instant Coin Success Screen */}
            {step === 'coin_success' && (
              <div className="text-center space-y-4 py-4">
                <div className="mx-auto grid size-16 place-items-center rounded-full bg-amber-500/10 text-amber-500 border border-amber-500/30">
                  <Sparkles className="size-8 animate-pulse text-amber-500" />
                </div>
                <div>
                  <h2 className="font-display text-2xl font-extrabold text-foreground">Showroom Plan Activated!</h2>
                  <p className="mt-1 text-xs text-muted-foreground">
                    Your subscription to <span className="font-bold text-foreground">{selectedPlan.name}</span> has been instantly activated using Zitro Coins.
                  </p>
                </div>

                <div className="rounded-xl border bg-secondary/30 p-4 text-left text-xs space-y-2">
                  <div className="flex justify-between">
                    <span className="text-muted-foreground">Activated Plan:</span>
                    <span className="font-bold">{selectedPlan.name}</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-muted-foreground">Payment Method:</span>
                    <span className="font-semibold text-amber-500">Zitro Coins (Instant 0s)</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-muted-foreground">Status:</span>
                    <span className="rounded bg-emerald-500/20 px-1.5 py-0.5 text-[10px] font-bold uppercase text-emerald-600">
                      ACTIVE
                    </span>
                  </div>
                  <div className="flex justify-between border-t pt-2">
                    <span className="text-muted-foreground">Validity:</span>
                    <span className="font-semibold">30 Days</span>
                  </div>
                </div>

                <Button
                  className="w-full bg-primary hover:bg-primary/90 text-primary-foreground font-bold"
                  onClick={() => {
                    setSelectedPlan(null);
                    setStep('method');
                    void refetchState();
                    void refetchWallet();
                  }}
                >
                  Done & Return to Showroom
                </Button>
              </div>
            )}
          </div>
        </div>
      )}
    </main>
  );
}
