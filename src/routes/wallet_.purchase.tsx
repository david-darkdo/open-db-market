import { createFileRoute, Link } from '@tanstack/react-router';
import { useEffect, useMemo, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  ArrowLeft,
  Building2,
  CheckCircle2,
  Coins,
  Copy,
  Edit3,
  Globe2,
  History,
  Info,
  ShieldAlert,
  X,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { FileDropzone } from '@/components/FileDropzone';
import { pageHead } from '@/lib/seo';
import { formatMoney } from '@/lib/format';
import { supabase } from '@/integrations/supabase/client';
import { uploadMedia, validateImage, IMAGE_ACCEPT } from '@/lib/seller';
import { getReceivingAccountsFn } from '@/lib/subscription.functions';
import {
  calculateCustomCoinPurchase,
  cancelCoinPurchaseOrder,
  confirmWalletBillingCountry,
  createCoinPurchaseOrder,
  fetchActiveCoinPackages,
  fetchCoinEmergencyFlags,
  fetchMyCoinEligibility,
  fetchUserCoinOrders,
  fetchWalletSummary,
  getPurchaseOrderCustomerStatusMeta,
  submitCoinPurchasePaymentProof,
  CoinPackage,
} from '@/lib/coins';

export const Route = createFileRoute('/wallet_/purchase')({
  head: () =>
    pageHead('Purchase Zitro Coins', 'Buy Zitro Coins at your country rate and submit bank settlement proof.', {
      noindex: true,
    }),
  component: WalletPurchasePage,
});

function WalletPurchasePage() {
  const [selectedCoins, setSelectedCoins] = useState<number>(150);
  const [showCustomInput, setShowCustomInput] = useState(false);
  const [customInputMode, setCustomInputMode] = useState<'coins' | 'amount'>('coins');
  const [customRawInput, setCustomRawInput] = useState<string>('150');
  const [selectedCountryPick, setSelectedCountryPick] = useState<string>('');
  const [isConfirmingCountry, setIsConfirmingCountry] = useState(false);

  const [selectedPkg, setSelectedPkg] = useState<CoinPackage | null>(null);
  const [activeOrder, setActiveOrder] = useState<any | null>(null);
  const [orderModalOpen, setOrderModalOpen] = useState(false);
  const [isCreatingOrder, setIsCreatingOrder] = useState(false);
  const [cancellingOrderId, setCancellingOrderId] = useState<string | null>(null);
  const [uploadingReceipt, setUploadingReceipt] = useState(false);
  const [receiptProofId, setReceiptProofId] = useState<string | null>(null);
  const [receiptPreview, setReceiptPreview] = useState<string | null>(null);
  const [paymentNarration, setPaymentNarration] = useState('');
  const [copiedAccount, setCopiedAccount] = useState(false);
  const [copiedRef, setCopiedRef] = useState(false);
  const [errorBanner, setErrorBanner] = useState<string | null>(null);
  const [successBanner, setSuccessBanner] = useState<string | null>(null);

  const { data: user, isLoading: isLoadingUser } = useQuery({
    queryKey: ['current-user'],
    queryFn: async () => {
      const { data } = await supabase.auth.getUser();
      return data.user;
    },
  });

  const userId = user?.id;

  const { data: eligibility, refetch: refetchEligibility, isLoading: isLoadingEligibility } = useQuery({
    queryKey: ['coin-eligibility', userId],
    enabled: !!userId,
    queryFn: () => fetchMyCoinEligibility(),
  });

  const { data: wallet, refetch: refetchWallet } = useQuery({
    queryKey: ['user-wallet-summary', userId],
    enabled: !!userId,
    queryFn: () => fetchWalletSummary(userId!),
  });

  const { data: emergencyFlags } = useQuery({
    queryKey: ['coin-emergency-flags'],
    queryFn: () => fetchCoinEmergencyFlags(),
  });

  const { data: packages = [] } = useQuery({
    queryKey: ['active-coin-packages'],
    queryFn: () => fetchActiveCoinPackages(),
  });

  const { data: orders = [], refetch: refetchOrders } = useQuery({
    queryKey: ['user-coin-orders', userId],
    enabled: !!userId,
    queryFn: () => fetchUserCoinOrders(userId!),
  });

  const { data: fallbackReceivingAccounts = [] } = useQuery({
    queryKey: ['receiving-bank-accounts'],
    queryFn: () => getReceivingAccountsFn(),
  });

  useEffect(() => {
    const eligibleList = (eligibility?.eligible_countries || []).filter((c) => c.purchases_enabled);
    if (!selectedCountryPick && eligibleList.length > 0) {
      setSelectedCountryPick(eligibleList[0].country_code);
    }
  }, [eligibility, selectedCountryPick]);

  const activeRate = eligibility?.active_rate ?? null;
  const pricePerCoin = Number(activeRate?.price_per_coin ?? 50);
  const minCoins = Number(activeRate?.min_coins_purchase ?? 20);
  const maxCoins = Number(activeRate?.max_coins_purchase ?? 4000);
  const currencyCode = activeRate?.currency_code ?? 'NGN';
  const minAmount = minCoins * pricePerCoin;
  const maxAmount = maxCoins * pricePerCoin;

  useEffect(() => {
    if (selectedCoins < minCoins) {
      setSelectedCoins(minCoins);
      setCustomRawInput(String(customInputMode === 'coins' ? minCoins : minCoins * pricePerCoin));
    } else if (selectedCoins > maxCoins) {
      setSelectedCoins(maxCoins);
      setCustomRawInput(String(customInputMode === 'coins' ? maxCoins : maxCoins * pricePerCoin));
    }
  }, [minCoins, maxCoins, pricePerCoin]);

  const currentCalculation = useMemo(() => {
    return calculateCustomCoinPurchase({
      mode: 'by_coins',
      inputValue: selectedCoins,
      pricePerCoin,
      minCoins,
      maxCoins,
      currencySymbol: activeRate?.currency_symbol ?? '₦',
    });
  }, [selectedCoins, pricePerCoin, minCoins, maxCoins, activeRate?.currency_symbol]);

  const sliderPercent = maxCoins > minCoins
    ? Math.min(100, Math.max(0, ((selectedCoins - minCoins) / (maxCoins - minCoins)) * 100))
    : 0;

  const activeOpenOrder = useMemo(
    () => orders.find((o) => ['pending', 'processing', 'proof_submitted', 'under_review', 'awaiting_second_review'].includes(o.status)),
    [orders]
  );

  const matchingPackages = useMemo(
    () => packages.filter((p) => p.is_active && Number(p.bonus_coins || 0) === 0 && p.currency_code === currencyCode),
    [packages, currencyCode]
  );

  const openBankModalFromOrder = (order: any) => {
    setActiveOrder({
      orderId: order.order_id ?? order.id,
      reference: order.reference ?? order.payment_reference,
      coinsPurchased: order.coins_purchased,
      totalCoins: order.total_coins,
      priceAmount: order.price_amount,
      currencyCode: order.currency_code,
      packageTitle: order.package_title || 'Zitro Coins',
      receivingAccounts: order.receiving_accounts || fallbackReceivingAccounts,
    });
    setOrderModalOpen(true);
  };

  const handleConfirmCountry = async () => {
    if (!selectedCountryPick) return;
    setIsConfirmingCountry(true);
    setErrorBanner(null);
    try {
      await confirmWalletBillingCountry(selectedCountryPick);
      await Promise.all([refetchEligibility(), refetchWallet()]);
      setSuccessBanner(`Wallet billing country confirmed (${selectedCountryPick}). You can now purchase Zitro Coins.`);
    } catch (err: any) {
      setErrorBanner(err.message || 'Could not confirm billing country.');
    } finally {
      setIsConfirmingCountry(false);
    }
  };

  const applyCoinQuantity = (coins: number) => {
    const clamped = Math.max(minCoins, Math.min(maxCoins, Math.round(coins)));
    setSelectedCoins(clamped);
    setCustomRawInput(String(customInputMode === 'coins' ? clamped : clamped * pricePerCoin));
    setSelectedPkg(null);
  };

  const handleCustomRawChange = (val: string) => {
    setCustomRawInput(val);
    const parsed = Number(val);
    if (!Number.isFinite(parsed) || parsed <= 0) return;
    if (customInputMode === 'coins') {
      if (Number.isInteger(parsed) && parsed >= minCoins && parsed <= maxCoins) {
        setSelectedCoins(parsed);
        setSelectedPkg(null);
      }
    } else {
      if (parsed % pricePerCoin === 0) {
        const computedCoins = parsed / pricePerCoin;
        if (computedCoins >= minCoins && computedCoins <= maxCoins) {
          setSelectedCoins(computedCoins);
          setSelectedPkg(null);
        }
      }
    }
  };

  const handleStartOrder = async (pkgOverride?: CoinPackage) => {
    if (!userId || !eligibility?.purchases_enabled) return;
    setErrorBanner(null);
    setSuccessBanner(null);
    setIsCreatingOrder(true);
    setReceiptProofId(null);
    setReceiptPreview(null);
    setPaymentNarration('');

    try {
      const targetPkg = pkgOverride || selectedPkg;
      const order = await createCoinPurchaseOrder(userId, targetPkg
        ? { packageId: targetPkg.id, channel: 'bank_transfer' }
        : { customAmount: currentCalculation.amount, customCoins: currentCalculation.coins, channel: 'bank_transfer' }
      );
      openBankModalFromOrder(order);
      await refetchOrders();
    } catch (err: any) {
      setErrorBanner(err.message || 'Unable to create purchase order.');
    } finally {
      setIsCreatingOrder(false);
    }
  };

  const handleCancelOrder = async (orderId: string) => {
    setCancellingOrderId(orderId);
    setErrorBanner(null);
    try {
      await cancelCoinPurchaseOrder(orderId, 'Cancelled by user before proof submission');
      setSuccessBanner('Open purchase order cancelled.');
      await refetchOrders();
    } catch (err: any) {
      setErrorBanner(err.message || 'Unable to cancel open order.');
    } finally {
      setCancellingOrderId(null);
    }
  };

  const handleSubmitProof = async () => {
    if (!activeOrder?.orderId || !receiptProofId) return;
    setUploadingReceipt(true);
    setErrorBanner(null);
    try {
      await submitCoinPurchasePaymentProof(activeOrder.orderId, receiptProofId, paymentNarration);
      setOrderModalOpen(false);
      setActiveOrder(null);
      setSuccessBanner(
        `Your payment proof has been submitted for verification (${activeOrder.reference}). Bank verification is in progress. Coins are credited only after verified bank settlement.`
      );
      await Promise.all([refetchOrders(), refetchWallet()]);
    } catch (err: any) {
      setErrorBanner(err.message || 'Failed to submit payment verification proof.');
    } finally {
      setUploadingReceipt(false);
    }
  };

  const handleCopyText = async (text: string, type: 'account' | 'ref') => {
    try {
      await navigator.clipboard.writeText(text);
      if (type === 'account') {
        setCopiedAccount(true);
        setTimeout(() => setCopiedAccount(false), 2000);
      } else {
        setCopiedRef(true);
        setTimeout(() => setCopiedRef(false), 2000);
      }
    } catch {
      // Clipboard ignored gracefully
    }
  };

  if (isLoadingUser || (userId && isLoadingEligibility)) {
    return (
      <div className="mx-auto max-w-4xl px-4 py-12 space-y-4">
        <div className="h-10 w-48 animate-pulse rounded-xl bg-muted" />
        <div className="h-64 animate-pulse rounded-2xl border bg-card" />
      </div>
    );
  }

  if (!userId) {
    return (
      <div className="mx-auto max-w-xl px-4 py-16 text-center space-y-4">
        <div className="mx-auto flex size-16 items-center justify-center rounded-2xl bg-amber-500/15 text-amber-500">
          <Coins className="size-8" />
        </div>
        <h1 className="font-display text-2xl font-extrabold text-foreground">Purchase Zitro Coins</h1>
        <p className="text-sm text-muted-foreground">
          Sign in to confirm your billing country and purchase Zitro Coins for listing promotions and campaigns.
        </p>
        <div className="flex justify-center gap-3 pt-2">
          <Link to="/auth" search={{ redirect: '/wallet/purchase' }}>
            <Button className="bg-amber-600 hover:bg-amber-700 text-white font-semibold">Sign In</Button>
          </Link>
          <Link to="/wallet">
            <Button variant="outline">Back to Wallet</Button>
          </Link>
        </div>
      </div>
    );
  }

  const purchasesHeld = Boolean(emergencyFlags?.coin_purchases_held || wallet?.purchase_hold);
  const modalBankAccount = (activeOrder?.receivingAccounts || fallbackReceivingAccounts || []).find(
    (b: any) => !activeOrder?.currencyCode || b.currency_code === activeOrder.currencyCode
  );
  const activeOrdersPreview = activeOpenOrder ? getPurchaseOrderCustomerStatusMeta(activeOpenOrder) : null;

  return (
    <div className="mx-auto max-w-4xl px-4 py-8 pb-24 sm:px-6 space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <Link
          to="/wallet"
          className="inline-flex items-center gap-1.5 text-xs font-semibold text-muted-foreground hover:text-foreground transition"
        >
          <ArrowLeft className="size-4" />
          Back to Zitro Wallet
        </Link>
        <Link
          to="/activity"
          search={{ section: 'orders' } as any}
          className="inline-flex items-center gap-1.5 rounded-full border bg-card px-3 py-1.5 text-xs font-semibold text-foreground hover:border-primary/40 transition"
        >
          <History className="size-3.5 text-primary" />
          Track Order History in Activity
        </Link>
      </div>

      <div className="space-y-1">
        <h1 className="font-display text-2xl font-extrabold tracking-tight text-foreground sm:text-3xl">
          Purchase Zitro Coins
        </h1>
        <p className="text-sm text-muted-foreground">
          Choose your coin quantity with your confirmed country rate and submit bank transfer verification.
        </p>
      </div>

      {errorBanner && (
        <div className="flex items-start gap-2 rounded-xl border border-destructive/30 bg-destructive/10 p-4 text-xs text-destructive">
          <ShieldAlert className="size-4 shrink-0 mt-0.5" />
          <div className="flex-1 font-medium">{errorBanner}</div>
          <button onClick={() => setErrorBanner(null)}><X className="size-4" /></button>
        </div>
      )}

      {successBanner && (
        <div className="flex items-start gap-3 rounded-xl border border-emerald-500/30 bg-emerald-500/10 p-4 text-xs text-emerald-800 dark:text-emerald-200">
          <CheckCircle2 className="size-4 shrink-0 mt-0.5 text-emerald-600" />
          <div className="flex-1 space-y-2">
            <p className="font-medium leading-relaxed">{successBanner}</p>
            <Link to="/activity" search={{ section: 'orders' } as any} className="inline-block font-bold underline">
              View Verification Status in Activity →
            </Link>
          </div>
          <button onClick={() => setSuccessBanner(null)}><X className="size-4" /></button>
        </div>
      )}

      {purchasesHeld && (
        <div className="flex items-start gap-3 rounded-xl border border-destructive/30 bg-destructive/10 p-4 text-xs text-destructive">
          <ShieldAlert className="size-4 shrink-0 mt-0.5" />
          <div>
            <p className="font-bold">Coin Purchases Temporarily Restricted</p>
            <p className="mt-0.5">{wallet?.purchase_hold_reason || 'Coin purchases are temporarily held by operations.'}</p>
          </div>
        </div>
      )}

      {/* Personal Wallet Country Confirmation Gate */}
      {eligibility?.requires_country_confirmation ? (
        <div className="rounded-2xl border-2 border-amber-500/40 bg-amber-500/5 p-6 space-y-4">
          <div className="flex items-start gap-3">
            <div className="flex size-10 shrink-0 items-center justify-center rounded-xl bg-amber-500/20 text-amber-600">
              <Globe2 className="size-5" />
            </div>
            <div>
              <h2 className="font-display text-lg font-bold text-foreground">Confirm Your Wallet Country</h2>
              <p className="text-xs text-muted-foreground mt-0.5">
                Confirm your billing country before purchasing Zitro Coins. Only active coin markets are selectable.
              </p>
            </div>
          </div>

          <div className="flex flex-col sm:flex-row gap-3 items-stretch sm:items-end">
            <div className="flex-1">
              <label className="text-xs font-semibold text-foreground block mb-1.5">Active Zitro Coin Country</label>
              <select
                value={selectedCountryPick}
                onChange={(e) => setSelectedCountryPick(e.target.value)}
                className="w-full rounded-xl border bg-background px-3 py-2.5 text-sm font-medium outline-none focus:border-amber-500"
              >
                {(eligibility.eligible_countries || [])
                  .filter((c) => c.purchases_enabled)
                  .map((c) => (
                    <option key={c.country_code} value={c.country_code}>
                      {c.country_name || c.country_code} — {formatMoney(Number(c.price_per_coin), c.currency_code)} per coin
                    </option>
                  ))}
              </select>
            </div>
            <Button
              onClick={handleConfirmCountry}
              disabled={isConfirmingCountry || !selectedCountryPick}
              className="bg-amber-600 hover:bg-amber-700 text-white font-bold px-6"
            >
              {isConfirmingCountry ? 'Confirming...' : 'Confirm Billing Country'}
            </Button>
          </div>
        </div>
      ) : !eligibility?.purchases_enabled || !activeRate ? (
        <div className="rounded-2xl border bg-card p-6 space-y-2 text-center">
          <Globe2 className="mx-auto size-8 text-muted-foreground" />
          <h2 className="font-display text-base font-bold">
            Coin Purchases Not Active in {eligibility?.billing_country_code || 'Your Region'}
          </h2>
          <p className="text-xs text-muted-foreground max-w-md mx-auto">
            Coin checkout is currently inactive for your confirmed country pending local settlement readiness.
          </p>
        </div>
      ) : (
        <>
          {/* Active Open Order Notice */}
          {activeOpenOrder && activeOrdersPreview && (
            <div className="rounded-2xl border border-amber-500/40 bg-amber-500/10 p-4 flex flex-wrap items-center justify-between gap-3">
              <div className="space-y-0.5 text-xs">
                <p className="font-bold text-foreground">
                  Active Order {activeOpenOrder.payment_reference}: {activeOrdersPreview.label}
                </p>
                <p className="text-muted-foreground">
                  {activeOpenOrder.total_coins.toLocaleString()} Coins · {formatMoney(Number(activeOpenOrder.price_amount), activeOpenOrder.currency_code)} — {activeOrdersPreview.hint}
                </p>
              </div>
              <div className="flex items-center gap-2">
                {activeOpenOrder.status === 'pending' && (
                  <>
                    <Button
                      size="sm"
                      className="bg-amber-600 hover:bg-amber-700 text-white text-xs font-bold"
                      onClick={() => openBankModalFromOrder(activeOpenOrder)}
                    >
                      Submit Bank Proof
                    </Button>
                    <Button
                      size="sm"
                      variant="outline"
                      className="text-xs"
                      disabled={cancellingOrderId === activeOpenOrder.id}
                      onClick={() => handleCancelOrder(activeOpenOrder.id)}
                    >
                      Cancel
                    </Button>
                  </>
                )}
                {activeOpenOrder.status !== 'pending' && (
                  <Link to="/activity" search={{ section: 'orders' } as any}>
                    <Button size="sm" variant="outline" className="text-xs">View Status</Button>
                  </Link>
                )}
              </div>
            </div>
          )}

          {/* Primary Interactive Volume-Style Coin Tuner */}
          <div className="rounded-2xl border bg-card p-6 shadow-sm space-y-6">
            <div className="flex flex-wrap items-start justify-between gap-4">
              <div className="space-y-1">
                <span className="inline-flex items-center gap-1.5 rounded-full bg-amber-500/10 px-2.5 py-0.5 text-[11px] font-bold text-amber-700 dark:text-amber-300">
                  <Building2 className="size-3.5" />
                  {activeRate.country_code} Verified Rate · {formatMoney(pricePerCoin, currencyCode)} / Coin
                </span>
                <div className="flex items-baseline gap-3 pt-1">
                  <span className="font-display text-3xl sm:text-4xl font-extrabold text-foreground">
                    {currentCalculation.coins.toLocaleString()} Coins
                  </span>
                  <span className="font-display text-xl sm:text-2xl font-bold text-amber-600">
                    {formatMoney(currentCalculation.amount, currencyCode)}
                  </span>
                </div>
              </div>

              <button
                type="button"
                aria-label="Toggle exact coin or amount entry"
                title="Enter exact whole coins or amount"
                onClick={() => {
                  setShowCustomInput((v) => !v);
                  setCustomRawInput(String(customInputMode === 'coins' ? selectedCoins : selectedCoins * pricePerCoin));
                }}
                className={`inline-flex items-center gap-1.5 rounded-xl border px-3 py-2 text-xs font-semibold transition ${
                  showCustomInput ? 'border-amber-500 bg-amber-500/10 text-amber-700' : 'border-border hover:bg-muted text-muted-foreground hover:text-foreground'
                }`}
              >
                <Edit3 className="size-3.5" />
                <span>Exact Amount</span>
              </button>
            </div>

            {showCustomInput && (
              <div className="flex flex-wrap items-center gap-2 rounded-xl border bg-muted/30 p-3 text-xs">
                <div className="flex rounded-lg border bg-background p-0.5">
                  <button
                    type="button"
                    onClick={() => {
                      setCustomInputMode('coins');
                      setCustomRawInput(String(selectedCoins));
                    }}
                    className={`rounded-md px-2.5 py-1 font-semibold ${customInputMode === 'coins' ? 'bg-amber-600 text-white' : 'text-muted-foreground'}`}
                  >
                    Coins
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setCustomInputMode('amount');
                      setCustomRawInput(String(selectedCoins * pricePerCoin));
                    }}
                    className={`rounded-md px-2.5 py-1 font-semibold ${customInputMode === 'amount' ? 'bg-amber-600 text-white' : 'text-muted-foreground'}`}
                  >
                    {currencyCode}
                  </button>
                </div>
                <input
                  type="number"
                  min={customInputMode === 'coins' ? minCoins : minAmount}
                  max={customInputMode === 'coins' ? maxCoins : maxAmount}
                  step={customInputMode === 'coins' ? 1 : pricePerCoin}
                  value={customRawInput}
                  onChange={(e) => handleCustomRawChange(e.target.value)}
                  className="w-40 rounded-lg border bg-background px-3 py-1.5 font-mono text-sm font-bold outline-none focus:border-amber-500"
                />
                <span className="text-[11px] text-muted-foreground">
                  Whole coins only ({formatMoney(pricePerCoin, currencyCode)} multiples)
                </span>
              </div>
            )}

            {/* Draggable / Scrollable Volume-Style Tuner Bar */}
            <div className="space-y-2.5 pt-1">
              <input
                type="range"
                aria-label="Select coin quantity"
                min={minCoins}
                max={maxCoins}
                step={1}
                value={selectedCoins}
                onChange={(e) => applyCoinQuantity(Number(e.target.value))}
                style={{
                  background: `linear-gradient(to right, rgb(217 119 6) 0%, rgb(245 158 11) ${sliderPercent}%, hsl(var(--muted)) ${sliderPercent}%, hsl(var(--muted)) 100%)`,
                }}
                className="h-3.5 w-full cursor-pointer appearance-none rounded-full outline-none accent-amber-500"
              />
              <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
                <span>Min: {formatMoney(minAmount, currencyCode)}</span>
                <span>Max: {formatMoney(maxAmount, currencyCode)}</span>
              </div>
            </div>

            {currentCalculation.amount >= 100000 && (
              <div className="flex items-center gap-2 rounded-xl border border-purple-500/30 bg-purple-500/5 px-3 py-2 text-[11px] text-purple-700 dark:text-purple-300">
                <Info className="size-3.5 shrink-0" />
                <span>Orders of {formatMoney(100000, currencyCode)} or more require independent dual verification before coins are credited.</span>
              </div>
            )}

            <div className="pt-2">
              <Button
                className="w-full h-11 bg-amber-600 hover:bg-amber-700 text-white font-bold text-sm shadow-sm"
                disabled={isCreatingOrder || purchasesHeld || Boolean(activeOpenOrder) || !currentCalculation.valid}
                onClick={() => handleStartOrder()}
              >
                {isCreatingOrder
                  ? 'Creating Purchase Order...'
                  : activeOpenOrder
                    ? `Complete or Cancel Open Order (${activeOpenOrder.payment_reference})`
                    : `Continue to Bank Transfer · ${formatMoney(currentCalculation.amount, currencyCode)}`}
              </Button>
            </div>
          </div>

          {/* Secondary Quick-Purchase Shortcuts in Footer */}
          {matchingPackages.length > 0 && (
            <div className="rounded-2xl border bg-card/70 p-5 space-y-3">
              <div className="flex items-center justify-between gap-2">
                <h2 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                  Quick-Purchase Shortcuts
                </h2>
                <span className="text-[11px] text-muted-foreground">Zero bonus · Direct 1:1 coin rate</span>
              </div>
              <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5">
                {matchingPackages.map((pkg) => {
                  const isActive = selectedCoins === pkg.coin_amount;
                  return (
                    <button
                      key={pkg.id}
                      type="button"
                      onClick={() => {
                        setSelectedCoins(pkg.coin_amount);
                        setCustomRawInput(String(customInputMode === 'coins' ? pkg.coin_amount : pkg.price_amount));
                        setSelectedPkg(pkg);
                      }}
                      className={`rounded-xl border p-3 text-left transition ${
                        isActive ? 'border-amber-500 bg-amber-500/10 ring-1 ring-amber-500/40' : 'border-border bg-background hover:border-amber-500/40'
                      }`}
                    >
                      <div className="flex items-center justify-between gap-1">
                        <span className="font-display text-sm font-extrabold text-foreground">
                          {pkg.coin_amount.toLocaleString()} Coins
                        </span>
                        {pkg.badge_text && (
                          <span className="rounded-full bg-amber-500/15 px-1.5 py-0.5 text-[9px] font-bold text-amber-700">
                            {pkg.badge_text}
                          </span>
                        )}
                      </div>
                      <p className="text-xs font-semibold text-amber-600 mt-0.5">
                        {formatMoney(Number(pkg.price_amount), pkg.currency_code)}
                      </p>
                    </button>
                  );
                })}
              </div>
            </div>
          )}
        </>
      )}

      {/* Bank Transfer & Receipt Proof Modal */}
      {orderModalOpen && activeOrder && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 backdrop-blur-xs p-4 overflow-y-auto">
          <div className="w-full max-w-lg rounded-2xl border bg-card p-6 shadow-2xl space-y-4 my-auto">
            <div className="flex items-start justify-between border-b pb-3">
              <div>
                <h3 className="font-display text-lg font-bold text-foreground">Bank Settlement Verification</h3>
                <p className="text-xs text-muted-foreground mt-0.5">
                  Order Reference: <strong className="font-mono text-foreground">{activeOrder.reference}</strong>
                </p>
              </div>
              <button onClick={() => setOrderModalOpen(false)} className="text-muted-foreground hover:text-foreground">
                <X className="size-5" />
              </button>
            </div>

            <div className="rounded-xl border bg-muted/30 p-4 space-y-3 text-xs">
              <div className="flex items-center justify-between border-b pb-2.5">
                <div>
                  <span className="text-muted-foreground block">Exact Amount to Transfer</span>
                  <span className="font-display text-xl font-extrabold text-amber-600">
                    {formatMoney(Number(activeOrder.priceAmount), activeOrder.currencyCode)}
                  </span>
                </div>
                <div className="text-right">
                  <span className="text-muted-foreground block">Coins to Credit</span>
                  <span className="font-display text-lg font-bold text-foreground">
                    {Number(activeOrder.totalCoins).toLocaleString()} Coins
                  </span>
                </div>
              </div>

              {modalBankAccount ? (
                <div className="space-y-1.5 font-mono">
                  <div className="flex justify-between">
                    <span className="text-muted-foreground font-sans">Bank Name:</span>
                    <span className="font-bold">{modalBankAccount.bank_name}</span>
                  </div>
                  <div className="flex justify-between">
                    <span className="text-muted-foreground font-sans">Account Name:</span>
                    <span className="font-bold">{modalBankAccount.account_name}</span>
                  </div>
                  <div className="flex items-center justify-between rounded-lg border bg-card p-2">
                    <span className="text-muted-foreground font-sans">Account Number:</span>
                    <div className="flex items-center gap-2">
                      <span className="font-bold text-sm tracking-wider">{modalBankAccount.account_number}</span>
                      <Button
                        size="sm"
                        variant="ghost"
                        className="h-7 px-2 text-xs gap-1"
                        onClick={() => handleCopyText(modalBankAccount.account_number, 'account')}
                      >
                        {copiedAccount ? <CheckCircle2 className="size-3.5 text-emerald-600" /> : <Copy className="size-3.5" />}
                        {copiedAccount ? 'Copied' : 'Copy'}
                      </Button>
                    </div>
                  </div>
                  <div className="flex items-center justify-between rounded-lg border bg-card p-2">
                    <span className="text-muted-foreground font-sans">Narration / Ref:</span>
                    <div className="flex items-center gap-2">
                      <span className="font-bold text-xs">{activeOrder.reference}</span>
                      <Button
                        size="sm"
                        variant="ghost"
                        className="h-7 px-2 text-xs gap-1"
                        onClick={() => handleCopyText(activeOrder.reference, 'ref')}
                      >
                        {copiedRef ? <CheckCircle2 className="size-3.5 text-emerald-600" /> : <Copy className="size-3.5" />}
                        {copiedRef ? 'Copied' : 'Copy'}
                      </Button>
                    </div>
                  </div>
                </div>
              ) : (
                <p className="text-center text-muted-foreground">No active receiving bank account found for {activeOrder.currencyCode}.</p>
              )}

              <p className="text-[11px] text-muted-foreground">
                Coins are credited only after verified bank settlement using your locked exchange rate.
              </p>
            </div>

            <div className="space-y-3">
              {receiptPreview ? (
                <div className="flex items-center gap-3 rounded-xl border bg-muted/20 p-3">
                  <img src={receiptPreview} alt="Receipt preview" className="size-16 rounded object-cover border" />
                  <div className="flex-1 text-xs">
                    <p className="font-bold text-emerald-600 flex items-center gap-1">
                      <CheckCircle2 className="size-3.5" /> Receipt Uploaded
                    </p>
                    <p className="text-[11px] text-muted-foreground">Ready for payment review submission</p>
                  </div>
                  <Button
                    size="sm"
                    variant="ghost"
                    className="text-xs"
                    onClick={() => {
                      setReceiptProofId(null);
                      setReceiptPreview(null);
                    }}
                  >
                    Change
                  </Button>
                </div>
              ) : (
                <FileDropzone
                  title="Drag & drop transfer receipt screenshot"
                  mobileTitle="Tap to upload payment receipt"
                  guidance="PNG, JPG, JPEG or WebP up to 10 MB"
                  accept={IMAGE_ACCEPT}
                  disabled={uploadingReceipt}
                  validate={validateImage}
                  onFiles={async (files, report) => {
                    const file = files[0];
                    if (!file || !userId) return;
                    setUploadingReceipt(true);
                    setErrorBanner(null);
                    report(file, { state: 'uploading' });
                    try {
                      const res = await uploadMedia({ target: { kind: 'receipt', id: userId }, file });
                      if (!res.ok) throw new Error((res as any).message ?? 'Failed to upload receipt');
                      setReceiptProofId((res as any).mediaId);
                      setReceiptPreview(URL.createObjectURL(file));
                      report(file, { state: 'completed' });
                    } catch (err: any) {
                      report(file, { state: 'failed', message: err.message || 'Receipt upload failed.' });
                      setErrorBanner(err.message || 'Receipt upload failed.');
                    } finally {
                      setUploadingReceipt(false);
                    }
                  }}
                />
              )}

              <div>
                <label className="text-[11px] font-semibold text-muted-foreground">Optional Transfer Notes / Narration</label>
                <input
                  type="text"
                  value={paymentNarration}
                  onChange={(e) => setPaymentNarration(e.target.value)}
                  placeholder="Sender name or bank session ID..."
                  className="mt-1 w-full rounded-lg border bg-background px-3 py-2 text-xs outline-none focus:border-amber-500"
                />
              </div>

              <div className="flex gap-2 pt-2">
                <Button variant="outline" className="w-1/2 text-xs" onClick={() => setOrderModalOpen(false)}>
                  Pay Later
                </Button>
                <Button
                  className="w-1/2 bg-amber-600 hover:bg-amber-700 text-white font-bold text-xs"
                  disabled={!receiptProofId || uploadingReceipt}
                  onClick={handleSubmitProof}
                >
                  {uploadingReceipt ? 'Submitting...' : 'Submit Payment Proof'}
                </Button>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
