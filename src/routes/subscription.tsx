import { createFileRoute, Link, useNavigate } from '@tanstack/react-router';
import { useState, useEffect } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { Building, Check, CheckCircle2, Clock, Copy, CreditCard, Sparkles, Store, UploadCloud, X } from 'lucide-react';
import { useAuth } from '@/lib/auth';
import { useMySeller, uploadMedia } from '@/lib/seller';
import { Button } from '@/components/ui/button';
import { formatMoney } from '@/lib/format';
import { pageHead } from '@/lib/seo';
import {
  createPaymentSubmissionFn,
  getAvailablePlansFn,
  getReceivingAccountsFn,
  getSellerSubscriptionStateFn,
} from '@/lib/subscription.functions';
import { finalizeMediaUpload, signMediaUpload } from '@/lib/media.functions';
import { PRODUCT_ENTITLEMENT_KEYS, SERVICE_ENTITLEMENT_KEYS } from '@/lib/admin';
import { PlanIcon } from '@/components/PlanIcon';

export const Route = createFileRoute('/subscription')({
  head: () => pageHead('Subscriptions', 'Upgrade your Zitro Market showroom plan.', { noindex: true }),
  component: SubscriptionPage,
});

function planCapacity(plan: any, mode: 'product' | 'service'): number | null {
  const key = mode === 'service' ? 'max_active_services' : 'max_active_listings';
  const value = (plan?.plan_entitlements ?? []).find((item: any) => item.key === key)?.int_value;
  return typeof value === 'number' && Number.isFinite(value) ? value : null;
}

function SubscriptionPage() {
  const { user, loading: authLoading } = useAuth();
  const { data: seller, isLoading: sellerLoading } = useMySeller(user?.id);
  const qc = useQueryClient();
  const navigate = useNavigate();

  const [selectedPlan, setSelectedPlan] = useState<any | null>(null);
  const [step, setStep] = useState<'method' | 'details' | 'upload' | 'processing'>('method');
  const [copied, setCopied] = useState(false);
  const [uploading, setUploading] = useState(false);
  const [uploadStatus, setUploadStatus] = useState<string | null>(null);
  const [proofMediaId, setProofMediaId] = useState<string | null>(null);
  const [proofPreview, setProofPreview] = useState<string | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [activeSubmission, setActiveSubmission] = useState<any | null>(null);
  const [countdown, setCountdown] = useState<number>(120);

  // 1. Fetch Subscription State
  const { data: subState, refetch: refetchState } = useQuery({
    queryKey: ['seller-subscription-state', seller?.id],
    enabled: !!seller?.id,
    queryFn: () => getSellerSubscriptionStateFn({ data: { sellerId: seller?.id } }),
    refetchInterval: (query) => (query.state.data?.processingSubmission ? 4000 : 60_000),
    staleTime: 0,
  });

  // 2. Fetch Available Plans matching mode
  const { data: availablePlans = [], isLoading: plansLoading } = useQuery({
    queryKey: ['available-plans', seller?.mode],
    enabled: !!seller?.mode,
    queryFn: () => getAvailablePlansFn({ data: { mode: seller.mode as 'product' | 'service' } }),
  });

  // 3. Fetch Receiving Bank Accounts
  const { data: receivingAccounts = [] } = useQuery({
    queryKey: ['receiving-bank-accounts'],
    queryFn: () => getReceivingAccountsFn({ data: { currencyCode: 'NGN' } }),
  });

  const activeSub = subState?.activeSubscription;
  // The active subscription row is the single source of truth for plan-card locks.
  // Never infer eligibility from the card click or from a stale cached plan object.
  const activePlan = (activeSub?.plans ? (Array.isArray(activeSub.plans) ? activeSub.plans[0] : activeSub.plans) : null) ?? (subState?.activePlan as any) ?? null;


  const activePlanId = subState?.activePlanId ?? activeSub?.plan_id ?? activePlan?.id ?? null;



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
    if (selectedPlan && subState?.activePlanId === selectedPlan.id) {
      setSelectedPlan(null);
      setStep('method');
      setProofMediaId(null);
      setProofPreview(null);
    }
  }, [selectedPlan, subState?.activePlanId]);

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

  const primaryAccount = receivingAccounts[0] ?? {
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

  const handleFileUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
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

  const activeKeys = seller.mode === 'service' ? SERVICE_ENTITLEMENT_KEYS : PRODUCT_ENTITLEMENT_KEYS;

  return (
    <main className="mx-auto max-w-5xl px-4 pb-24 pt-8">
      {/* Header */}
      <div className="mb-8 text-center sm:text-left">
        <span className="rounded-full bg-primary/10 px-3 py-1 text-xs font-bold uppercase tracking-wider text-primary">
          {seller.mode === 'product' ? 'Product Merchant' : 'Service Provider'} Showroom
        </span>
        <h1 className="mt-2 font-display text-2xl font-extrabold sm:text-3xl">
          {seller.mode === 'product' ? 'Product Seller Subscriptions' : 'Service Provider Subscriptions'}
        </h1>
        <p className="mt-1 text-sm text-muted-foreground">
          Select a verified subscription plan to increase your active showroom limits, media capacity, and marketplace priority.
        </p>
      </div>

      {/* Processing Status Banner */}
      {processingSub && processingSub.status === 'processing' && (
        <section aria-label="Processing submission" className="mb-8 rounded-2xl border-2 border-amber-500/30 bg-amber-500/5 p-6">
          <div className="flex flex-col gap-4 sm:flex-row sm:items-center sm:justify-between">
            <div className="space-y-1">
              <div className="flex items-center gap-2">
                <span className="flex size-2.5 rounded-full bg-amber-500 animate-ping" />
                <span className="rounded bg-amber-500/20 px-2 py-0.5 text-xs font-bold uppercase text-amber-500">
                  Payment Processing
                </span>
                <span className="font-mono text-xs font-semibold text-muted-foreground">
                  Ref: {processingSub.reference}
                </span>
              </div>
              <h2 className="font-display text-lg font-bold">
                Confirming Your {processingSub.plans?.name ?? 'Plan'} Subscription
              </h2>
              <p className="text-xs text-muted-foreground">
                We are processing your manual bank transfer submission. Payment verification and automatic plan activation are in progress.
              </p>
            </div>
            <div className="flex flex-col items-start rounded-xl border bg-card p-3 sm:items-end">
              <div className="flex items-center gap-1.5 text-xs text-muted-foreground">
                <Clock className="size-4 text-amber-500" />
                <span>Estimated activation:</span>
              </div>
              <p className="font-mono text-xl font-extrabold text-amber-500">
                {countdown > 0 ? `${Math.floor(countdown / 60)}m ${countdown % 60}s` : 'Activating now…'}
              </p>
            </div>
          </div>
        </section>
      )}

      {/* Current Active Subscription Status */}
      {activeSub && (
        <section aria-label="Active subscription" className="mb-8 rounded-2xl border bg-card p-6 shadow-sm">
          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between border-b pb-4">
            <div>
              <div className="flex items-center gap-2">
                <span className="rounded bg-emerald-500/10 px-2 py-0.5 text-xs font-bold uppercase text-emerald-600 border border-emerald-500/20">
                  Active Subscription
                </span>
                <h2 className="font-display text-xl font-extrabold">{activeSub.plans?.name}</h2>
              </div>
              <p className="mt-1 text-xs text-muted-foreground">
                Active since {new Date(activeSub.starts_at).toLocaleDateString()} · Renews / Expires:{' '}
                <span className="font-semibold text-foreground">
                  {new Date(activeSub.expires_at).toLocaleDateString(undefined, { dateStyle: 'medium' })}
                </span>
              </p>
            </div>
            <div className="text-right">
              <p className="text-lg font-extrabold text-primary">
                {formatMoney(Number(activeSub.plans?.amount_monthly) || 0, activeSub.plans?.currency_code)}{' '}
                <span className="text-xs font-normal text-muted-foreground">/ month</span>
              </p>
            </div>
          </div>

          {/* Current Entitlements Grid */}
          <div className="mt-4 grid grid-cols-2 gap-3 sm:grid-cols-4">
            {(activeSub.plans?.plan_entitlements ?? []).map((e: any) => (
              <div key={e.key} className="rounded-lg bg-secondary/50 p-2.5">
                <p className="text-[10px] uppercase tracking-wider text-muted-foreground">
                  {activeKeys.find(k => k.key === e.key)?.label ?? e.key}
                </p>
                <p className="mt-0.5 font-display text-base font-bold text-primary">{e.int_value}</p>
              </div>
            ))}
          </div>
        </section>
      )}

      {/* Available Plans Grid */}
      <h2 className="mb-4 font-display text-xl font-bold">Available Plans</h2>

      {plansLoading ? (
        <p className="text-sm text-muted-foreground">Loading available plans…</p>
      ) : availablePlans.length === 0 ? (
        <div className="rounded-xl border border-dashed p-8 text-center text-sm text-muted-foreground">
          No plans currently available for your business mode.
        </div>
      ) : (
        <div className="grid gap-6 md:grid-cols-3">
          {availablePlans.map((plan: any) => {
            const isCurrent = Boolean(activePlanId && activePlanId === plan.id);
            const isFree = Number(plan.amount_monthly) === 0;
            const currentAmount = Number(activePlan?.amount_monthly ?? 0);
            const currentCapacity = planCapacity(activePlan, seller.mode);
            const candidateCapacity = planCapacity(plan, seller.mode);
            // A plan is upgradeable only when its configured capacity is strictly greater.
            // Missing capacity is treated as unconfigured, never as unlimited.
            const canUpgrade = !activeSub
              ? candidateCapacity !== null && candidateCapacity > 0
              : plan.currency_code === activePlan?.currency_code
                && candidateCapacity !== null
                && currentCapacity !== null
                && candidateCapacity > currentCapacity
                && Number(plan.amount_monthly) > currentAmount;
            const isLowerOrSameTier = !isCurrent && !isFree && Boolean(activePlanId && activePlan) && !canUpgrade;
            const isPurchaseBlocked = isCurrent || isLowerOrSameTier || isFree || (!!processingSub && processingSub.status === 'processing');

            return (
              <div
                key={plan.id}
                className={`relative flex flex-col justify-between rounded-2xl border bg-card p-6 transition-all hover:shadow-md ${
                  isCurrent ? 'border-primary ring-2 ring-primary/20' : 'border-border'
                }`}
              >
                {isCurrent && (
                  <span className="absolute -top-3 right-6 rounded-full bg-primary px-3 py-0.5 text-[10px] font-extrabold uppercase tracking-wide text-primary-foreground shadow">
                    Current Plan
                  </span>
                )}

                <div>
                  <div className="flex items-center gap-2"><span className="grid size-9 shrink-0 place-items-center rounded-lg bg-primary/10 text-primary"><PlanIcon iconKey={plan.icon_key} className="size-5" /></span><h3 className="font-display text-xl font-extrabold">{plan.name}</h3></div>
                  <p className="mt-1 text-xs text-muted-foreground min-h-8">{plan.description}</p>

                  <div className="mt-4 flex items-baseline gap-1">
                    <span className="text-2xl font-black text-foreground">
                      {isFree ? 'Free' : formatMoney(Number(plan.amount_monthly), plan.currency_code)}
                    </span>
                    {!isFree && <span className="text-xs text-muted-foreground">/ month</span>}
                  </div>

                  {/* Entitlement limits */}
                  <div className="mt-6 space-y-2 border-t pt-4 text-xs">
                    {(plan.plan_entitlements ?? []).map((e: any) => (
                      <div key={e.key} className="flex items-center gap-2">
                        <Check className="size-3.5 text-primary shrink-0" />
                        <span>
                          <strong className="text-foreground">{e.int_value}</strong>{' '}
                          {activeKeys.find(k => k.key === e.key)?.label ?? e.key}
                        </span>
                      </div>
                    ))}
                    {(plan.benefits ?? []).map((b: string, i: number) => (
                      <div key={i} className="flex items-center gap-2">
                        <Sparkles className="size-3.5 text-primary shrink-0" />
                        <span>{b}</span>
                      </div>
                    ))}
                  </div>
                </div>

                <div className="mt-8 pt-4 border-t">
                  {isCurrent ? (
                    <Button type="button" variant="ghost" disabled aria-disabled="true" tabIndex={-1} className="pointer-events-none w-full cursor-not-allowed border border-emerald-500/30 bg-emerald-500/10 text-emerald-500 opacity-100 shadow-none hover:bg-emerald-500/10 hover:text-emerald-500 font-bold">
                      ACTIVE
                    </Button>
                  ) : isFree ? (
                    <Button variant="outline" disabled className="w-full">
                      Included
                    </Button>
                  ) : isLowerOrSameTier ? (
                    <Button variant="outline" disabled className="w-full">
                      {plan.currency_code !== activeSub?.plans?.currency_code ? 'Unavailable' : candidateCapacity === null ? 'Plan limit not configured' : 'Unavailable'}
                    </Button>
                  ) : (
                    <Button
                      className="w-full"
                      disabled={isPurchaseBlocked}
                      aria-disabled={isPurchaseBlocked}
                      onClick={() => {
                        if (isPurchaseBlocked) return;
                        // Recheck against the latest subscription state before opening checkout.
                        void refetchState();
                        setSelectedPlan(plan);
                        setStep('method');
                        setProofMediaId(null);
                        setProofPreview(null);
                        setUploadStatus(null);
                      }}
                    >
                      Choose Plan
                    </Button>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}

      {/* Manual Checkout Flow Modal */}
      {selectedPlan && !availablePlans.some((p: any) => p.id === activePlanId && p.id === selectedPlan.id) && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4">
          <div className="relative w-full max-w-lg rounded-2xl border bg-card p-6 shadow-2xl">
            <button
              type="button"
              onClick={() => setSelectedPlan(null)}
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
                    Choose your preferred payment method for {selectedPlan.name} ({formatMoney(Number(selectedPlan.amount_monthly), selectedPlan.currency_code)}/month).
                  </p>
                </div>

                <div className="space-y-3 pt-1">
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
            {step === 'details' && (
              <div className="space-y-4">
                <div>
                  <span className="rounded bg-primary/10 px-2 py-0.5 text-xs font-bold uppercase text-primary">
                    Step 2 of 3 · Bank Transfer Details
                  </span>
                  <h2 className="mt-1 font-display text-xl font-bold">Pay with Bank Transfer</h2>
                  <p className="text-xs text-muted-foreground">
                    Transfer the exact plan amount to our official receiving account below.
                  </p>
                </div>

                <div className="rounded-xl border bg-secondary/30 p-4 space-y-3">
                  <div className="flex items-center justify-between border-b pb-2">
                    <span className="text-xs text-muted-foreground">Plan Selected</span>
                    <span className="font-bold">{selectedPlan.name}</span>
                  </div>
                  <div className="flex items-center justify-between border-b pb-2">
                    <span className="text-xs text-muted-foreground">Amount to Transfer</span>
                    <span className="font-mono text-lg font-extrabold text-primary">
                      {formatMoney(Number(selectedPlan.amount_monthly), selectedPlan.currency_code)}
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
                  Important: Please make the transfer now and save a screenshot of your successful debit or transfer receipt before clicking Next.
                </div>

                <div className="flex gap-2">
                  <Button variant="outline" className="w-1/3 text-xs" onClick={() => setStep('method')}>
                    ← Back
                  </Button>
                  <Button className="w-2/3 text-xs" onClick={() => setStep('upload')}>
                    Next: Upload Transfer Receipt →
                  </Button>
                </div>
              </div>
            )}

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
                  <label className="flex flex-col items-center justify-center rounded-xl border-2 border-dashed border-primary/40 bg-secondary/20 p-8 text-center cursor-pointer hover:bg-secondary/40 transition-colors">
                    <UploadCloud className="size-10 text-primary mb-2" />
                    <span className="text-sm font-bold">Click to select receipt screenshot</span>
                    <span className="text-xs text-muted-foreground mt-1">PNG, JPG, or WEBP up to 10MB</span>
                    <input
                      type="file"
                      accept="image/*"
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
                    We are confirming your payment. Your subscription will be activated automatically once payment is verified.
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
                      Processing
                    </span>
                  </div>
                  <div className="flex justify-between border-t pt-2">
                    <span className="text-muted-foreground">Auto-Activation Countdown:</span>
                    <span className="font-mono font-bold text-amber-500">
                      {countdown > 0 ? `${Math.floor(countdown / 60)}m ${countdown % 60}s` : 'Activating…'}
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
          </div>
        </div>
      )}
    </main>
  );
}
