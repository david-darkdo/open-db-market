import { createFileRoute, Link } from '@tanstack/react-router';
import { useEffect, useMemo, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  ArrowLeft,
  Building2,
  CheckCircle2,
  Coins,
  Copy,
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
  fetchCoinEmergencyFlags,
  fetchMyCoinEligibility,
  fetchUserCoinOrders,
  fetchWalletSummary,
  getPurchaseOrderCustomerStatusMeta,
  submitCoinPurchasePaymentProof,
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
  const [customInputMode, setCustomInputMode] = useState<'coins' | 'amount'>('amount');
  const [customRawInput, setCustomRawInput] = useState<string>('7500');
  const [selectedCountryPick, setSelectedCountryPick] = useState<string>('');
  const [isConfirmingCountry, setIsConfirmingCountry] = useState(false);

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
    queryKey: ['coin-emergency-flags', userId],
    enabled: !!userId,
    queryFn: () => fetchCoinEmergencyFlags(),
  });

  const { data: orders = [], refetch: refetchOrders } = useQuery({
    queryKey: ['user-coin-orders', userId],
    enabled: !!userId,
    queryFn: () => fetchUserCoinOrders(userId!),
  });

  const { data: fallbackReceivingAccounts = [] } = useQuery({
    queryKey: ['receiving-bank-accounts', userId],
    enabled: !!userId,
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
    const parsedRaw = Number(customRawInput);
    const hasCustomText = customRawInput.trim().length > 0;
    if (hasCustomText) {
      return calculateCustomCoinPurchase({
        mode: customInputMode === 'coins' ? 'by_coins' : 'by_amount',
        inputValue: parsedRaw,
        pricePerCoin,
        minCoins,
        maxCoins,
        currencySymbol: activeRate?.currency_symbol ?? '₦',
      });
    }
    return calculateCustomCoinPurchase({
      mode: 'by_coins',
      inputValue: selectedCoins,
      pricePerCoin,
      minCoins,
      maxCoins,
      currencySymbol: activeRate?.currency_symbol ?? '₦',
    });
  }, [customRawInput, customInputMode, selectedCoins, pricePerCoin, minCoins, maxCoins, activeRate?.currency_symbol]);

  const sliderPercent = maxCoins > minCoins
    ? Math.min(100, Math.max(0, ((selectedCoins - minCoins) / (maxCoins - minCoins)) * 100))
    : 0;

  const activeOpenOrder = useMemo(
    () => orders.find((o) => ['pending', 'processing', 'proof_submitted', 'under_review', 'awaiting_second_review'].includes(o.status)),
    [orders]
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
  };

  const handleCustomRawChange = (val: string) => {
    setCustomRawInput(val);
    const parsed = Number(val);
    if (!Number.isFinite(parsed) || parsed <= 0) return;
    if (customInputMode === 'coins') {
      if (Number.isInteger(parsed) && parsed >= minCoins && parsed <= maxCoins) {
        setSelectedCoins(parsed);
      }
    } else {
      if (parsed % pricePerCoin === 0) {
        const computedCoins = parsed / pricePerCoin;
        if (computedCoins >= minCoins && computedCoins <= maxCoins) {
          setSelectedCoins(computedCoins);
        }
      }
    }
  };

  const handleStartOrder = async () => {
    if (!userId || !eligibility?.purchases_enabled || !currentCalculation.valid) return;
    setErrorBanner(null);
    setSuccessBanner(null);
    setIsCreatingOrder(true);
    setReceiptProofId(null);
    setReceiptPreview(null);
    setPaymentNarration('');

    try {
      const order = await createCoinPurchaseOrder(userId, {
        customAmount: currentCalculation.amount,
        customCoins: currentCalculation.coins,
        channel: 'bank_transfer',
      });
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

          {/* Primary Purchase Card — Stable Layout + Immediate Amount Editor */}
          <div className="rounded-2xl border bg-card p-6 shadow-sm space-y-6">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <span className="inline-flex items-center gap-1.5 rounded-full bg-orange-500/10 px-2.5 py-0.5 text-[11px] font-bold text-orange-400">
                <Building2 className="size-3.5" />
                {activeRate.country_code} Rate · {formatMoney(pricePerCoin, currencyCode)} / Coin
              </span>
              <span className="text-[11px] text-muted-foreground tabular-nums">
                {minCoins.toLocaleString()} – {maxCoins.toLocaleString()} Coins
              </span>
            </div>

            {/* Locked two-column amount readout: never shifts/wraps between ₦1,000 and ₦200,000 */}
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 rounded-xl border bg-background/60 p-4">
              <div className="min-w-0">
                <span className="text-[11px] font-medium text-muted-foreground block">Coin Quantity</span>
                <div className="flex items-baseline gap-2 mt-1 whitespace-nowrap">
                  <span className="font-display text-3xl font-extrabold tabular-nums text-foreground">
                    {currentCalculation.valid
                      ? currentCalculation.coins.toLocaleString()
                      : selectedCoins.toLocaleString()}
                  </span>
                  <span className="font-display text-base font-bold text-muted-foreground">Coins</span>
                </div>
              </div>
              <div className="min-w-0 sm:text-right">
                <span className="text-[11px] font-medium text-muted-foreground block">Amount Payable</span>
                <p className="font-display text-3xl font-extrabold tabular-nums text-orange-500 whitespace-nowrap mt-1">
                  {formatMoney(
                    currentCalculation.valid ? currentCalculation.amount : selectedCoins * pricePerCoin,
                    currencyCode
                  )}
                </p>
              </div>
            </div>

            {/* Immediate Amount Editor (visible on load, zero toggle required) */}
            <div className="space-y-2 rounded-xl border bg-muted/25 p-3.5 text-xs">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <label htmlFor="buy-coins-amount-input" className="font-semibold text-foreground">
                  Enter Amount
                </label>
                <div className="flex rounded-lg border bg-background p-0.5" role="group" aria-label="Entry mode">
                  <button
                    type="button"
                    onClick={() => {
                      setCustomInputMode('amount');
                      setCustomRawInput(String(selectedCoins * pricePerCoin));
                    }}
                    className={`rounded-md px-2.5 py-1 font-semibold transition ${
                      customInputMode === 'amount' ? 'bg-orange-500 text-white' : 'text-muted-foreground hover:text-foreground'
                    }`}
                  >
                    {currencyCode} (₦)
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setCustomInputMode('coins');
                      setCustomRawInput(String(selectedCoins));
                    }}
                    className={`rounded-md px-2.5 py-1 font-semibold transition ${
                      customInputMode === 'coins' ? 'bg-orange-500 text-white' : 'text-muted-foreground hover:text-foreground'
                    }`}
                  >
                    Coins
                  </button>
                </div>
              </div>

              <div className="flex flex-wrap items-center gap-3">
                <input
                  id="buy-coins-amount-input"
                  type="number"
                  min={customInputMode === 'coins' ? minCoins : minAmount}
                  max={customInputMode === 'coins' ? maxCoins : maxAmount}
                  step={customInputMode === 'coins' ? 1 : pricePerCoin}
                  value={customRawInput}
                  onChange={(e) => handleCustomRawChange(e.target.value)}
                  className="w-44 rounded-lg border bg-background px-3 py-2 font-mono text-sm font-bold tabular-nums outline-none focus:border-orange-500"
                />
                <span className="text-[11px] text-muted-foreground">
                  Whole coins only ({formatMoney(pricePerCoin, currencyCode)} per coin)
                </span>
              </div>

              {!currentCalculation.valid && currentCalculation.error && (
                <p className="text-[11px] font-medium text-destructive">{currentCalculation.error}</p>
              )}
            </div>

            {/* Draggable / Scrollable Range Selector */}
            <div className="space-y-2.5 pt-1">
              <div className="relative flex h-10 items-center">
                <div className="absolute inset-x-0 h-[3px] overflow-hidden rounded-full bg-muted" aria-hidden="true">
                  <div
                    className="h-full rounded-full bg-orange-500 transition-[width] duration-75"
                    style={{ width: `${sliderPercent}%` }}
                  />
                </div>
                <div
                  aria-hidden="true"
                  className="pointer-events-none absolute size-5 rounded-full border-2 border-orange-300 bg-orange-500 ring-4 ring-orange-500/20 shadow-md transition-[left] duration-75"
                  style={{ left: `calc(${sliderPercent}% - 10px)` }}
                />
                <input
                  type="range"
                  aria-label="Select coin quantity"
                  min={minCoins}
                  max={maxCoins}
                  step={1}
                  value={selectedCoins}
                  onChange={(e) => applyCoinQuantity(Number(e.target.value))}
                  className="absolute inset-0 h-full w-full cursor-pointer opacity-0"
                />
              </div>
              <div className="flex items-center justify-between text-xs font-semibold tabular-nums text-muted-foreground">
                <span>Min: {formatMoney(minAmount, currencyCode)}</span>
                <span>Max: {formatMoney(maxAmount, currencyCode)}</span>
              </div>
            </div>

            <div className="pt-1">
              <Button
                className="w-full h-11 bg-orange-500 hover:bg-orange-600 text-white font-bold text-sm shadow-sm"
                disabled={isCreatingOrder || purchasesHeld || Boolean(activeOpenOrder) || !currentCalculation.valid}
                onClick={() => handleStartOrder()}
              >
                {isCreatingOrder
                  ? 'Creating Purchase Order...'
                  : activeOpenOrder
                    ? `Complete or Cancel Open Order (${activeOpenOrder.payment_reference})`
                    : 'Continue to Checkout'}
              </Button>
            </div>
          </div>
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
