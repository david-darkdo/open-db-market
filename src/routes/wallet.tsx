import { createFileRoute, Link } from '@tanstack/react-router';
import { useEffect, useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import {
  Coins,
  Sparkles,
  CreditCard,
  History,
  CheckCircle2,
  Clock,
  Info,
  Copy,
  UploadCloud,
  X,
  Bell,
  ShieldAlert,
  Building2,
  User as UserIcon,
  Calculator,
  Ban,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { pageHead } from '@/lib/seo';
import { formatMoney } from '@/lib/format';
import { supabase } from '@/integrations/supabase/client';
import {
  fetchWalletSummary,
  fetchUserCoinTransactions,
  fetchActiveCoinPackages,
  fetchConfiguredCurrencyRates,
  fetchCoinEmergencyFlags,
  fetchUserCoinOrders,
  createCoinPurchaseOrder,
  cancelCoinPurchaseOrder,
  submitCoinPurchasePaymentProof,
  calculateCustomCoinPurchase,
  describeCoinTransaction,
  CoinPackage,
  CoinCurrencyRate,
} from '@/lib/coins';
import { getReceivingAccountsFn } from '@/lib/subscription.functions';
import { uploadMedia, IMAGE_ACCEPT } from '@/lib/seller';

export const Route = createFileRoute('/wallet')({
  head: () =>
    pageHead('Zitro Coins Wallet', 'Manage your platform coins, buy custom or quick packages, and view transaction history.', {
      noindex: true,
    }),
  component: WalletPage,
});

function formatStatusLabel(status: string): string {
  return status.replace(/_/g, ' ').replace(/\b\w/g, (c) => c.toUpperCase());
}

function WalletPage() {
  const [selectedPkg, setSelectedPkg] = useState<CoinPackage | null>(null);
  const [selectedCountryCode, setSelectedCountryCode] = useState<string>('NG');
  const [customMode, setCustomMode] = useState<'by_amount' | 'by_coins'>('by_amount');
  const [customAmountInput, setCustomAmountInput] = useState<string>('7500');
  const [customCoinsInput, setCustomCoinsInput] = useState<string>('150');

  const [activeOrder, setActiveOrder] = useState<any | null>(null);
  const [isCreatingOrder, setIsCreatingOrder] = useState(false);
  const [cancellingOrderId, setCancellingOrderId] = useState<string | null>(null);
  const [uploadingReceipt, setUploadingReceipt] = useState(false);
  const [receiptProofId, setReceiptProofId] = useState<string | null>(null);
  const [receiptPreview, setReceiptPreview] = useState<string | null>(null);
  const [paymentNarration, setPaymentNarration] = useState('');
  const [copiedAccount, setCopiedAccount] = useState(false);
  const [copiedRef, setCopiedRef] = useState(false);
  const [orderModalOpen, setOrderModalOpen] = useState(false);
  const [orderSuccessMessage, setOrderSuccessMessage] = useState<string | null>(null);
  const [orderErrorMessage, setOrderErrorMessage] = useState<string | null>(null);

  const { data: user } = useQuery({
    queryKey: ['current-user'],
    queryFn: async () => {
      const { data } = await supabase.auth.getUser();
      return data.user;
    },
  });

  const userId = user?.id;

  const { data: wallet, refetch: refetchWallet } = useQuery({
    queryKey: ['user-wallet-summary', userId],
    enabled: !!userId,
    queryFn: () => fetchWalletSummary(userId!),
  });

  const { data: packages = [] } = useQuery({
    queryKey: ['active-coin-packages'],
    queryFn: () => fetchActiveCoinPackages(),
  });

  const { data: configuredRates = [] } = useQuery({
    queryKey: ['configured-currency-rates'],
    queryFn: () => fetchConfiguredCurrencyRates(),
  });

  const { data: emergencyFlags } = useQuery({
    queryKey: ['coin-emergency-flags'],
    enabled: !!userId,
    queryFn: () => fetchCoinEmergencyFlags(),
  });

  const { data: transactions = [], refetch: refetchTxs } = useQuery({
    queryKey: ['user-coin-transactions', userId],
    enabled: !!userId,
    queryFn: () => fetchUserCoinTransactions(userId!, 40),
  });

  const { data: userOrders = [], refetch: refetchOrders } = useQuery({
    queryKey: ['user-coin-orders', userId],
    enabled: !!userId,
    queryFn: () => fetchUserCoinOrders(userId!),
  });

  const { data: receivingAccounts = [] } = useQuery({
    queryKey: ['receiving-bank-accounts-wallet'],
    queryFn: async () => {
      try {
        const accs = await getReceivingAccountsFn({ data: { currencyCode: 'NGN' } });
        if (Array.isArray(accs) && accs.length > 0) return accs;
      } catch (err) {
        console.warn('[wallet] getReceivingAccountsFn fallback to client:', err);
      }
      try {
        const { data, error } = await (supabase as any)
          .from('receiving_bank_accounts')
          .select('*')
          .eq('is_active', true)
          .eq('currency_code', 'NGN')
          .order('sort_order', { ascending: true });
        if (error) throw error;
        return Array.isArray(data) ? data : [];
      } catch {
        return [];
      }
    },
  });

  useEffect(() => {
    if (wallet?.billing_country_code) {
      setSelectedCountryCode(wallet.billing_country_code);
    } else if (configuredRates.length > 0 && !configuredRates.some((r) => r.country_code === selectedCountryCode)) {
      const firstActive = configuredRates.find((r) => r.is_active) ?? configuredRates[0];
      if (firstActive) setSelectedCountryCode(firstActive.country_code);
    }
  }, [wallet?.billing_country_code, configuredRates]);

  const selectedRate: CoinCurrencyRate | undefined =
    configuredRates.find((r) => r.country_code === selectedCountryCode) ??
    configuredRates.find((r) => r.is_active) ??
    configuredRates[0];

  const isSelectedCountryActive = Boolean(selectedRate?.is_active && Number(selectedRate.price_per_coin) > 0);
  const pricePerCoin = selectedRate ? Number(selectedRate.price_per_coin) : 50;
  const minCoins = selectedRate ? Number(selectedRate.min_coins_purchase || 20) : 20;
  const currencyCode = selectedRate?.currency_code || 'NGN';
  const currencySymbol = selectedRate?.currency_symbol || '₦';

  const customCalculation = calculateCustomCoinPurchase({
    mode: customMode,
    inputValue: Number(customMode === 'by_amount' ? customAmountInput : customCoinsInput),
    pricePerCoin,
    minCoins,
    currencySymbol,
  });

  const handleAmountChange = (raw: string) => {
    setCustomMode('by_amount');
    setCustomAmountInput(raw);
    const parsed = Number(raw);
    if (Number.isFinite(parsed) && parsed > 0) {
      const calc = calculateCustomCoinPurchase({
        mode: 'by_amount',
        inputValue: parsed,
        pricePerCoin,
        minCoins,
        currencySymbol,
      });
      if (calc.coins > 0 && calc.valid) {
        setCustomCoinsInput(String(calc.coins));
      } else {
        setCustomCoinsInput('');
      }
    } else {
      setCustomCoinsInput('');
    }
  };

  const handleCoinsChange = (raw: string) => {
    setCustomMode('by_coins');
    setCustomCoinsInput(raw);
    const parsed = Number(raw);
    if (Number.isFinite(parsed) && parsed > 0 && Number.isInteger(parsed)) {
      const calc = calculateCustomCoinPurchase({
        mode: 'by_coins',
        inputValue: parsed,
        pricePerCoin,
        minCoins,
        currencySymbol,
      });
      setCustomAmountInput(String(calc.amount));
    } else {
      setCustomAmountInput('');
    }
  };

  const openBankModalFromOrder = (order: Awaited<ReturnType<typeof createCoinPurchaseOrder>>) => {
    setActiveOrder(order);
    setOrderModalOpen(true);
  };

  const handleStartPackagePurchase = async (pkg: CoinPackage) => {
    if (!userId) return;
    setOrderErrorMessage(null);
    setOrderSuccessMessage(null);
    setSelectedPkg(pkg);
    setIsCreatingOrder(true);
    setReceiptProofId(null);
    setReceiptPreview(null);
    setPaymentNarration('');
    try {
      const order = await createCoinPurchaseOrder(userId, {
        packageId: pkg.id,
        countryCode: selectedCountryCode,
        channel: 'bank_transfer',
      });
      openBankModalFromOrder(order);
      await refetchOrders();
    } catch (err: any) {
      setOrderErrorMessage(err.message || 'Failed to create purchase order.');
    } finally {
      setIsCreatingOrder(false);
    }
  };

  const handleStartCustomPurchase = async () => {
    if (!userId || !customCalculation.valid || !isSelectedCountryActive) return;
    setOrderErrorMessage(null);
    setOrderSuccessMessage(null);
    setSelectedPkg(null);
    setIsCreatingOrder(true);
    setReceiptProofId(null);
    setReceiptPreview(null);
    setPaymentNarration('');
    try {
      const order = await createCoinPurchaseOrder(userId, {
        customAmount: customCalculation.amount,
        customCoins: customCalculation.coins,
        countryCode: selectedCountryCode,
        channel: 'bank_transfer',
      });
      openBankModalFromOrder(order);
      await refetchOrders();
    } catch (err: any) {
      setOrderErrorMessage(err.message || 'Failed to create custom coin purchase order.');
    } finally {
      setIsCreatingOrder(false);
    }
  };

  const handleCancelPendingOrder = async (orderId: string) => {
    if (!confirm('Cancel this unpaid purchase order?')) return;
    setCancellingOrderId(orderId);
    setOrderErrorMessage(null);
    try {
      await cancelCoinPurchaseOrder(orderId, 'Cancelled by user before payment');
      setOrderSuccessMessage('Purchase order cancelled.');
      await refetchOrders();
    } catch (err: any) {
      setOrderErrorMessage(err.message || 'Unable to cancel order.');
    } finally {
      setCancellingOrderId(null);
    }
  };

  const handleReceiptUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file || !userId) return;
    setUploadingReceipt(true);
    setOrderErrorMessage(null);
    try {
      const res = await uploadMedia({
        target: { kind: 'receipt', id: userId },
        file,
      });
      if (!res.ok) throw new Error((res as any).message ?? 'Failed to upload receipt');
      setReceiptProofId((res as any).mediaId);
      setReceiptPreview(URL.createObjectURL(file));
    } catch (err: any) {
      setOrderErrorMessage(err.message || 'Failed to upload receipt image.');
    } finally {
      setUploadingReceipt(false);
      e.target.value = '';
    }
  };

  const handleSubmitProof = async () => {
    if (!activeOrder?.orderId || !receiptProofId) return;
    setUploadingReceipt(true);
    setOrderErrorMessage(null);
    try {
      await submitCoinPurchasePaymentProof(activeOrder.orderId, receiptProofId, paymentNarration);
      setOrderSuccessMessage(
        `Payment proof submitted for order ${activeOrder.reference}. Our review desk will verify actual bank settlement and credit your account wallet.`
      );
      setOrderModalOpen(false);
      setActiveOrder(null);
      await Promise.all([refetchOrders(), refetchWallet()]);
    } catch (err: any) {
      setOrderErrorMessage(err.message || 'Failed to submit payment verification proof.');
    } finally {
      setUploadingReceipt(false);
    }
  };

  const handleCopyText = (text: string, type: 'account' | 'ref') => {
    void navigator.clipboard.writeText(text);
    if (type === 'account') {
      setCopiedAccount(true);
      setTimeout(() => setCopiedAccount(false), 2000);
    } else {
      setCopiedRef(true);
      setTimeout(() => setCopiedRef(false), 2000);
    }
  };

  if (!userId) {
    return (
      <div className="container mx-auto max-w-lg px-4 py-16 text-center space-y-4">
        <Coins className="mx-auto h-12 w-12 text-amber-500 animate-pulse" />
        <h2 className="font-display text-xl font-bold">Sign In to Access Your Wallet</h2>
        <p className="text-sm text-muted-foreground">
          Manage your Zitro Coins for marketplace subscriptions, promotions, and gifting across your Zitro Market account.
        </p>
        <Link to="/auth">
          <Button className="mt-2">Sign In to Continue</Button>
        </Link>
      </div>
    );
  }

  const spendable = wallet?.spendable_balance ?? 0;
  const reserved = wallet?.reserved_balance ?? 0;
  const purchasedBalance = wallet?.purchased_balance ?? 0;
  const freeBalance = wallet?.free_balance ?? 0;
  const isBusinessWallet = wallet?.wallet_type === 'business';
  const purchasesBlocked =
    wallet?.status === 'frozen' ||
    wallet?.status === 'closed' ||
    Boolean(wallet?.purchase_hold) ||
    Boolean(emergencyFlags?.coin_purchases_held) ||
    Boolean(emergencyFlags?.coin_issuance_frozen);

  const modalBankAccount = activeOrder?.receivingAccounts?.[0] || receivingAccounts[0] || null;

  return (
    <div className="container mx-auto max-w-5xl space-y-8 px-4 py-8">
      {/* WALLET HERO HEADER */}
      <div className="relative overflow-hidden rounded-2xl border border-amber-500/30 bg-gradient-to-br from-amber-500/10 via-yellow-500/5 to-background p-6 sm:p-8 shadow-sm">
        <div className="flex flex-col gap-6 sm:flex-row sm:items-center sm:justify-between">
          <div className="space-y-2">
            <div className="flex flex-wrap items-center gap-2">
              <span className="inline-flex items-center gap-1 rounded-full border border-amber-500/40 bg-amber-500/20 px-2.5 py-0.5 text-xs font-bold text-amber-700 dark:text-amber-300">
                <Sparkles className="h-3 w-3" /> Zitro Coin (1:1 Whole Coins)
              </span>
              <span className="inline-flex items-center gap-1 rounded-full border bg-background/80 px-2.5 py-0.5 text-xs font-semibold text-foreground">
                {isBusinessWallet ? <Building2 className="h-3 w-3 text-primary" /> : <UserIcon className="h-3 w-3 text-primary" />}
                {isBusinessWallet ? 'Business Account Wallet' : 'Personal Account Wallet'}
              </span>
              <span className="text-xs text-muted-foreground font-medium">
                {selectedRate
                  ? `Rate (${selectedRate.country_code}): ${formatMoney(Number(selectedRate.price_per_coin), selectedRate.currency_code)} / Coin${selectedRate.is_active ? '' : ' (Inactive)'}`
                  : 'Rate Unavailable'}
              </span>
            </div>

            <h1 className="font-display text-3xl font-extrabold sm:text-4xl text-foreground">
              {spendable.toLocaleString()} <span className="text-amber-500 text-2xl font-bold">Coins</span>
            </h1>

            <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-muted-foreground">
              <span>
                Purchased (never expires): <strong className="text-foreground">{purchasedBalance.toLocaleString()}</strong>
              </span>
              <span>
                Promo / Rewards (90-day expiry): <strong className="text-foreground">{freeBalance.toLocaleString()}</strong>
              </span>
              {reserved > 0 && (
                <span className="text-amber-600 font-semibold">
                  {reserved.toLocaleString()} coins reserved in checkout
                </span>
              )}
            </div>

            {wallet?.next_expiring_at && (wallet?.next_expiring_coins ?? 0) > 0 && (
              <p className="text-[11px] text-amber-700 dark:text-amber-300 flex items-center gap-1">
                <Clock className="h-3 w-3" />
                {wallet.next_expiring_coins} promotional/reward coins expire on{' '}
                {new Date(wallet.next_expiring_at).toLocaleDateString()}.
              </p>
            )}
          </div>

          <div className="flex flex-wrap gap-2">
            <a href="#buy-coins">
              <Button className="bg-amber-600 hover:bg-amber-700 text-white font-semibold gap-1.5 shadow-md">
                <Coins className="h-4 w-4" /> Buy Coins
              </Button>
            </a>
            <Link to="/subscription">
              <Button variant="outline" className="border-amber-500/30 hover:bg-amber-500/10 gap-1.5">
                <CreditCard className="h-4 w-4" /> Subscriptions
              </Button>
            </Link>
            <Link to="/activity">
              <Button variant="outline" className="border-amber-500/30 hover:bg-amber-500/10 gap-1.5">
                <Bell className="h-4 w-4" /> Activity &amp; Gifts
              </Button>
            </Link>
          </div>
        </div>

        {/* Breakdown Stats Grid */}
        <div className="mt-6 grid grid-cols-2 gap-3 pt-6 border-t border-amber-500/20 sm:grid-cols-4">
          <div className="rounded-lg bg-background/60 p-3 backdrop-blur-sm border">
            <span className="text-[11px] text-muted-foreground">Total Purchased</span>
            <p className="font-display font-bold text-base text-foreground mt-0.5">
              {wallet?.total_purchased?.toLocaleString() ?? 0}
            </p>
          </div>
          <div className="rounded-lg bg-background/60 p-3 backdrop-blur-sm border">
            <span className="text-[11px] text-muted-foreground">Rewards Earned</span>
            <p className="font-display font-bold text-base text-emerald-600 mt-0.5">
              +{wallet?.total_earned?.toLocaleString() ?? 0}
            </p>
          </div>
          <div className="rounded-lg bg-background/60 p-3 backdrop-blur-sm border">
            <span className="text-[11px] text-muted-foreground">Coins Spent</span>
            <p className="font-display font-bold text-base text-purple-600 mt-0.5">
              -{wallet?.total_spent?.toLocaleString() ?? 0}
            </p>
          </div>
          <div className="rounded-lg bg-background/60 p-3 backdrop-blur-sm border">
            <span className="text-[11px] text-muted-foreground">Gifts Received</span>
            <p className="font-display font-bold text-base text-blue-600 mt-0.5">
              {wallet?.total_received?.toLocaleString() ?? 0}
            </p>
          </div>
        </div>
      </div>

      {/* SECURITY & ACCOUNT STATUS BANNERS */}
      {wallet?.status === 'frozen' && (
        <div className="rounded-xl border border-destructive/40 bg-destructive/10 p-4 text-xs text-destructive flex items-center gap-2">
          <ShieldAlert className="h-4 w-4 shrink-0" />
          <span>Your wallet is currently frozen. Coin purchases, gifts, and spending are paused pending account review.</span>
        </div>
      )}
      {wallet?.purchase_hold && (
        <div className="rounded-xl border border-amber-500/40 bg-amber-500/10 p-4 text-xs text-amber-800 dark:text-amber-200 flex items-center gap-2">
          <ShieldAlert className="h-4 w-4 shrink-0 text-amber-600" />
          <span>
            New coin purchases are temporarily on hold for your account{' '}
            {wallet.purchase_hold_reason ? `(${wallet.purchase_hold_reason})` : 'following repeated payment rejections'}. Please contact support.
          </span>
        </div>
      )}
      {emergencyFlags?.coin_purchases_held && (
        <div className="rounded-xl border border-amber-500/40 bg-amber-500/10 p-4 text-xs text-amber-800 dark:text-amber-200 flex items-center gap-2">
          <Info className="h-4 w-4 shrink-0 text-amber-600" />
          <span>New coin purchase orders are temporarily paused platform-wide for scheduled maintenance.</span>
        </div>
      )}
      {orderSuccessMessage && (
        <div className="rounded-xl border border-emerald-500/30 bg-emerald-500/10 p-4 text-xs text-emerald-700 dark:text-emerald-300 flex items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <CheckCircle2 className="h-4 w-4 shrink-0" />
            <span>{orderSuccessMessage}</span>
          </div>
          <button onClick={() => setOrderSuccessMessage(null)} className="text-muted-foreground hover:text-foreground">✕</button>
        </div>
      )}
      {orderErrorMessage && (
        <div className="rounded-xl border border-destructive/30 bg-destructive/10 p-4 text-xs text-destructive flex items-center justify-between gap-2">
          <span>{orderErrorMessage}</span>
          <button onClick={() => setOrderErrorMessage(null)} className="text-muted-foreground hover:text-foreground">✕</button>
        </div>
      )}

      {/* BUY COINS: COUNTRY RATE, CUSTOM PURCHASE & QUICK OPTIONS */}
      <section id="buy-coins" className="space-y-6">
        <div className="flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
          <div>
            <h2 className="font-display text-xl font-bold text-foreground">Buy Zitro Coins</h2>
            <p className="text-xs text-muted-foreground">
              Purchased coins never expire and carry zero bonus inflation. Your wallet is funded after bank receipt verification.
            </p>
          </div>
          {configuredRates.length > 0 && (
            <div className="flex items-center gap-2 text-xs">
              <label htmlFor="coin-country-select" className="text-muted-foreground font-medium">
                Country Market:
              </label>
              <select
                id="coin-country-select"
                value={selectedCountryCode}
                onChange={(e) => setSelectedCountryCode(e.target.value)}
                className="rounded-lg border bg-card px-2.5 py-1.5 text-xs font-semibold"
              >
                {configuredRates.map((r) => (
                  <option key={r.id} value={r.country_code}>
                    {r.country_code} ({r.currency_code} {formatMoney(Number(r.price_per_coin), r.currency_code)}/coin)
                    {r.is_active ? '' : ' — Inactive'}
                  </option>
                ))}
              </select>
            </div>
          )}
        </div>

        {!isSelectedCountryActive && selectedRate && (
          <div className="rounded-xl border border-amber-500/30 bg-amber-500/10 p-4 text-xs text-amber-800 dark:text-amber-200 flex items-center gap-2">
            <Info className="h-4 w-4 shrink-0 text-amber-600" />
            <span>
              <strong>{selectedRate.country_code}</strong> is configured at{' '}
              <strong>{formatMoney(Number(selectedRate.price_per_coin), selectedRate.currency_code)} / coin</strong> and is currently inactive pending local payment readiness.
            </span>
          </div>
        )}

        {/* CUSTOM COIN PURCHASE CALCULATOR */}
        <div className="rounded-2xl border bg-card p-5 shadow-sm space-y-4">
          <div className="flex flex-col gap-1 sm:flex-row sm:items-center sm:justify-between">
            <div className="flex items-center gap-2">
              <Calculator className="h-4 w-4 text-amber-600" />
              <h3 className="font-display text-base font-bold">Custom Purchase Amount</h3>
            </div>
            <span className="text-[11px] text-muted-foreground">
              Rate: <strong>{formatMoney(pricePerCoin, currencyCode)}</strong> per whole coin · Minimum{' '}
              <strong>{minCoins.toLocaleString()} coins</strong> ({formatMoney(minCoins * pricePerCoin, currencyCode)}) · No maximum limit
            </span>
          </div>

          <div className="grid gap-4 sm:grid-cols-3 items-end">
            <div>
              <label className="text-xs font-semibold text-muted-foreground block mb-1">
                Amount to Pay ({currencyCode})
              </label>
              <input
                type="number"
                min={0}
                step={pricePerCoin >= 1 ? 1 : 0.1}
                value={customAmountInput}
                onChange={(e) => handleAmountChange(e.target.value)}
                disabled={!isSelectedCountryActive}
                placeholder="e.g. 7500"
                className="w-full rounded-lg border bg-background px-3 py-2 text-sm font-bold"
              />
            </div>

            <div>
              <label className="text-xs font-semibold text-muted-foreground block mb-1">
                Whole Zitro Coins You Receive
              </label>
              <input
                type="number"
                min={minCoins}
                step={1}
                value={customCoinsInput}
                onChange={(e) => handleCoinsChange(e.target.value)}
                disabled={!isSelectedCountryActive}
                placeholder="e.g. 150"
                className="w-full rounded-lg border bg-background px-3 py-2 text-sm font-bold text-amber-600"
              />
            </div>

            <Button
              onClick={handleStartCustomPurchase}
              disabled={isCreatingOrder || purchasesBlocked || !isSelectedCountryActive || !customCalculation.valid}
              className="h-10 bg-amber-600 hover:bg-amber-700 text-white font-bold text-xs"
            >
              {isCreatingOrder && !selectedPkg
                ? 'Creating Order...'
                : !isSelectedCountryActive
                  ? 'Country Inactive'
                  : customCalculation.valid
                    ? `Buy ${customCalculation.coins.toLocaleString()} Coins (${formatMoney(customCalculation.amount, currencyCode)})`
                    : 'Enter Valid Amount'}
            </Button>
          </div>

          {!customCalculation.valid && customCalculation.error && (
            <p className="text-xs text-destructive font-medium">{customCalculation.error}</p>
          )}
          {customCalculation.valid && currencyCode === 'NGN' && customCalculation.amount >= 100000 && (
            <p className="text-[11px] text-amber-700 dark:text-amber-300 flex items-center gap-1.5">
              <ShieldAlert className="h-3.5 w-3.5 shrink-0" />
              Orders of ₦100,000 or more require an independent second verification after first review before coins are credited.
            </p>
          )}
        </div>

        {/* 4 QUICK PURCHASE SHORTCUTS */}
        <div className="space-y-2">
          <p className="text-xs font-semibold text-muted-foreground">Quick Purchase Options</p>
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {packages.map((pkg) => {
              const isPopular = pkg.is_popular;
              const pkgDisabled = isCreatingOrder || purchasesBlocked || !isSelectedCountryActive || pkg.currency_code !== currencyCode;
              return (
                <div
                  key={pkg.id}
                  className={`relative flex flex-col justify-between rounded-xl border p-5 shadow-sm transition hover:shadow-md ${
                    isPopular ? 'border-amber-500 bg-amber-500/5 ring-1 ring-amber-500' : 'bg-card'
                  }`}
                >
                  {pkg.badge_text && (
                    <span className="absolute -top-2.5 right-4 rounded-full bg-amber-500 px-2 py-0.5 text-[10px] font-bold text-white shadow-sm">
                      {pkg.badge_text}
                    </span>
                  )}
                  <div className="space-y-1.5">
                    <h3 className="font-bold text-base">{pkg.title}</h3>
                    <div className="flex items-baseline gap-1">
                      <span className="font-display text-2xl font-black">{pkg.coin_amount.toLocaleString()}</span>
                      <span className="text-xs font-semibold text-muted-foreground">Coins</span>
                    </div>
                    <p className="text-xs text-muted-foreground">1:1 Whole Coins · No Expiry</p>
                  </div>

                  <div className="mt-5 pt-4 border-t space-y-3">
                    <p className="font-display text-lg font-bold">
                      {formatMoney(Number(pkg.price_amount), pkg.currency_code)}
                    </p>
                    <Button
                      onClick={() => handleStartPackagePurchase(pkg)}
                      disabled={pkgDisabled}
                      className={`w-full text-xs font-semibold ${isPopular ? 'bg-amber-600 hover:bg-amber-700 text-white' : ''}`}
                      variant={isPopular ? 'default' : 'outline'}
                    >
                      {isCreatingOrder && selectedPkg?.id === pkg.id
                        ? 'Creating Order...'
                        : !isSelectedCountryActive
                          ? 'Unavailable'
                          : 'Buy Quick Pack'}
                    </Button>
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      </section>

      {/* COIN PURCHASE ORDERS */}
      {userOrders.length > 0 && (
        <section className="space-y-4">
          <div className="flex items-center justify-between">
            <div>
              <h2 className="font-display text-xl font-bold text-foreground">Coin Purchase Orders</h2>
              <p className="text-xs text-muted-foreground">
                Open orders lock the country exchange rate for 24 hours. Upload bank proof once transfer is made.
              </p>
            </div>
            <Button variant="ghost" size="sm" onClick={() => refetchOrders()} className="text-xs gap-1">
              <History className="h-3.5 w-3.5" /> Refresh
            </Button>
          </div>

          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground">
                  <tr>
                    <th className="p-3">Reference</th>
                    <th className="p-3">Date / Rate Lock</th>
                    <th className="p-3">Coins</th>
                    <th className="p-3">Amount</th>
                    <th className="p-3">Receipt / Details</th>
                    <th className="p-3 text-right">Status &amp; Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {userOrders.map((ord) => {
                    const statusColors: Record<string, string> = {
                      pending: 'bg-amber-500/10 text-amber-600 border-amber-500/20',
                      proof_submitted: 'bg-blue-500/10 text-blue-600 border-blue-500/20',
                      under_review: 'bg-indigo-500/10 text-indigo-600 border-indigo-500/20',
                      awaiting_second_review: 'bg-purple-500/10 text-purple-600 border-purple-500/20',
                      processing: 'bg-blue-500/10 text-blue-600 border-blue-500/20',
                      completed: 'bg-emerald-500/10 text-emerald-600 border-emerald-500/20',
                      rejected: 'bg-destructive/10 text-destructive border-destructive/20',
                      failed: 'bg-destructive/10 text-destructive border-destructive/20',
                      cancelled: 'bg-muted text-muted-foreground border-border',
                      expired: 'bg-muted text-muted-foreground border-border',
                    };
                    const displayCoins = ord.calculated_coins ?? ord.total_coins;
                    return (
                      <tr key={ord.id} className="hover:bg-muted/10">
                        <td className="p-3 font-mono font-bold">
                          {ord.payment_reference}
                          {ord.is_custom_amount && (
                            <span className="ml-1.5 rounded bg-muted px-1.5 py-0.5 font-sans text-[10px] font-medium text-muted-foreground">
                              Custom
                            </span>
                          )}
                        </td>
                        <td className="p-3 text-muted-foreground whitespace-nowrap">
                          <span>{new Date(ord.created_at).toLocaleDateString()}</span>
                          {ord.status === 'pending' && ord.rate_locked_until && (
                            <span className="block text-[10px] text-amber-600">
                              Lock until {new Date(ord.rate_locked_until).toLocaleString([], { month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit' })}
                            </span>
                          )}
                        </td>
                        <td className="p-3 font-bold text-amber-600">
                          {Number(displayCoins).toLocaleString()} Coins
                          {ord.status === 'completed' &&
                            ord.calculated_coins != null &&
                            ord.calculated_coins !== ord.total_coins && (
                              <span className="block text-[10px] font-normal text-muted-foreground">
                                Ordered {ord.total_coins} → Verified {ord.calculated_coins}
                              </span>
                            )}
                        </td>
                        <td className="p-3 font-semibold">
                          {formatMoney(Number(ord.verified_amount ?? ord.price_amount), ord.currency_code)}
                          {Number(ord.uncredited_fiat_remainder || 0) > 0 && (
                            <span className="block text-[10px] font-normal text-amber-600">
                              Remainder: {formatMoney(Number(ord.uncredited_fiat_remainder), ord.currency_code)}
                            </span>
                          )}
                        </td>
                        <td className="p-3">
                          {ord.status === 'rejected' && ord.rejection_reason ? (
                            <span className="text-[11px] text-destructive">{ord.rejection_reason}</span>
                          ) : ord.proof_media_id ? (
                            <span className="inline-flex items-center gap-1 text-[11px] text-emerald-600">
                              <CheckCircle2 className="h-3.5 w-3.5" /> Proof Submitted
                            </span>
                          ) : ord.status === 'pending' ? (
                            <button
                              onClick={() => {
                                setActiveOrder({
                                  orderId: ord.id,
                                  reference: ord.payment_reference,
                                  totalCoins: ord.total_coins,
                                  amount: ord.price_amount,
                                  currency: ord.currency_code,
                                  rateLockedUntil: ord.rate_locked_until,
                                });
                                setReceiptProofId(null);
                                setReceiptPreview(null);
                                setOrderModalOpen(true);
                              }}
                              className="text-xs text-primary underline hover:text-primary/80 font-medium"
                            >
                              Upload Receipt
                            </button>
                          ) : (
                            <span className="text-[11px] text-muted-foreground">—</span>
                          )}
                        </td>
                        <td className="p-3 text-right space-x-2 whitespace-nowrap">
                          <span
                            className={`inline-flex items-center rounded-full border px-2 py-0.5 text-[10px] font-bold ${
                              statusColors[ord.status] || 'bg-muted text-muted-foreground'
                            }`}
                          >
                            {formatStatusLabel(ord.status)}
                          </span>
                          {ord.status === 'pending' && (
                            <button
                              onClick={() => handleCancelPendingOrder(ord.id)}
                              disabled={cancellingOrderId === ord.id}
                              className="inline-flex items-center gap-0.5 text-[11px] text-muted-foreground hover:text-destructive underline"
                            >
                              <Ban className="h-3 w-3" />
                              {cancellingOrderId === ord.id ? 'Cancelling...' : 'Cancel'}
                            </button>
                          )}
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </div>
        </section>
      )}

      {/* TRANSACTION LEDGER HISTORY */}
      <section className="space-y-4">
        <div className="flex items-center justify-between">
          <div>
            <h2 className="font-display text-xl font-bold text-foreground">Transaction History</h2>
            <p className="text-xs text-muted-foreground">Complete double-entry audit history of your coin balance.</p>
          </div>
          <Button variant="ghost" size="sm" onClick={() => refetchTxs()} className="text-xs gap-1">
            <History className="h-3.5 w-3.5" /> Refresh
          </Button>
        </div>

        <div className="rounded-xl border bg-card overflow-hidden">
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="border-b bg-muted/30 text-muted-foreground">
                <tr>
                  <th className="p-3">Date</th>
                  <th className="p-3">Activity</th>
                  <th className="p-3">Amount</th>
                  <th className="p-3">Reference</th>
                  <th className="p-3 text-right">Status</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {transactions.map((tx) => {
                  const info = describeCoinTransaction(tx, userId);
                  const statusTone =
                    tx.status === 'reversed' || tx.status === 'failed' || tx.status === 'cancelled'
                      ? 'bg-destructive/10 text-destructive'
                      : tx.status === 'pending'
                        ? 'bg-amber-500/15 text-amber-600'
                        : 'bg-emerald-500/10 text-emerald-600';
                  return (
                    <tr key={tx.id} className="hover:bg-muted/10">
                      <td className="p-3 text-muted-foreground whitespace-nowrap">
                        {new Date(tx.created_at).toLocaleDateString()}{' '}
                        {new Date(tx.created_at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}
                      </td>
                      <td className="p-3 font-semibold">{info.label}</td>
                      <td className="p-3 font-display font-bold">
                        <span className={info.isCredit ? 'text-emerald-600' : 'text-purple-600'}>
                          {info.isCredit ? '+' : '-'}
                          {tx.amount.toLocaleString()} Coins
                        </span>
                      </td>
                      <td className="p-3 text-muted-foreground max-w-xs truncate" title={info.detail}>
                        {info.detail}
                      </td>
                      <td className="p-3 text-right">
                        <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${statusTone}`}>
                          {tx.status}
                        </span>
                      </td>
                    </tr>
                  );
                })}
                {transactions.length === 0 && (
                  <tr>
                    <td colSpan={5} className="p-8 text-center text-muted-foreground">
                      No coin transactions recorded yet.
                    </td>
                  </tr>
                )}
              </tbody>
            </table>
          </div>
        </div>
      </section>

      {/* REAL BANK TRANSFER INVOICE & RECEIPT MODAL */}
      {orderModalOpen && activeOrder && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4">
          <div className="relative max-h-[90vh] w-full max-w-lg overflow-y-auto rounded-2xl border bg-card p-6 shadow-2xl">
            <button
              onClick={() => {
                setOrderModalOpen(false);
                setActiveOrder(null);
              }}
              className="absolute right-4 top-4 rounded-full p-1 text-muted-foreground hover:bg-muted"
            >
              <X className="size-5" />
            </button>

            <div className="space-y-4">
              <div className="flex items-center gap-2 text-amber-600">
                <Coins className="size-6" />
                <h3 className="font-display text-lg font-bold text-foreground">Coin Purchase Invoice</h3>
              </div>

              <div className="rounded-xl border border-amber-500/30 bg-amber-500/5 p-4 space-y-2 text-xs">
                <div className="flex justify-between">
                  <span className="text-muted-foreground">Order Reference:</span>
                  <div className="flex items-center gap-1.5 font-mono font-bold text-foreground">
                    <span>{activeOrder.reference}</span>
                    <button onClick={() => handleCopyText(activeOrder.reference, 'ref')} className="text-primary hover:underline">
                      {copiedRef ? <CheckCircle2 className="size-3.5 text-emerald-600" /> : <Copy className="size-3.5" />}
                    </button>
                  </div>
                </div>
                <div className="flex justify-between">
                  <span className="text-muted-foreground">Expected Coins (Purchased · Never Expire):</span>
                  <span className="font-bold text-amber-600">{Number(activeOrder.totalCoins).toLocaleString()} Coins</span>
                </div>
                {activeOrder.rateLockedUntil && (
                  <div className="flex justify-between">
                    <span className="text-muted-foreground">Rate Lock Expires:</span>
                    <span className="font-medium text-foreground">{new Date(activeOrder.rateLockedUntil).toLocaleString()}</span>
                  </div>
                )}
                <div className="flex justify-between border-t border-amber-500/20 pt-2 font-bold text-sm">
                  <span>Amount to Transfer:</span>
                  <span className="text-foreground">
                    {formatMoney(Number(activeOrder.amount), activeOrder.currency || currencyCode)}
                  </span>
                </div>
              </div>

              <div className="rounded-xl border bg-secondary/30 p-4 space-y-3 text-xs">
                <p className="font-bold text-foreground">Verified Platform Receiving Bank Account:</p>
                {modalBankAccount ? (
                  <div className="space-y-1.5 font-mono text-[11px]">
                    <div className="flex justify-between">
                      <span className="text-muted-foreground font-sans">Bank Name:</span>
                      <span className="font-bold text-foreground">{modalBankAccount.bank_name}</span>
                    </div>
                    <div className="flex justify-between">
                      <span className="text-muted-foreground font-sans">Account Name:</span>
                      <span className="font-bold text-foreground">{modalBankAccount.account_name}</span>
                    </div>
                    <div className="flex justify-between items-center bg-card p-2 rounded border">
                      <span className="text-muted-foreground font-sans">Account Number:</span>
                      <div className="flex items-center gap-2">
                        <span className="font-bold text-base text-foreground tracking-wider">{modalBankAccount.account_number}</span>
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
                    {modalBankAccount.instructions && (
                      <p className="text-[10px] text-muted-foreground font-sans pt-1 italic">{modalBankAccount.instructions}</p>
                    )}
                  </div>
                ) : (
                  <div className="p-3 text-center text-muted-foreground bg-muted/30 rounded border">
                    No active receiving bank account configured. Please contact financial operations.
                  </div>
                )}
                <p className="text-[11px] text-muted-foreground">
                  * Coins are credited based on actual verified funds received in the bank using your locked rate. Target review SLA: 1 hour.
                </p>
              </div>

              <div className="space-y-3 pt-2">
                <p className="text-xs font-bold text-foreground">Upload Transfer Receipt Proof:</p>

                {receiptPreview ? (
                  <div className="relative rounded-xl border p-2 flex items-center gap-3 bg-muted/20">
                    <img src={receiptPreview} alt="Receipt preview" className="size-16 rounded object-cover border" />
                    <div className="text-xs space-y-0.5">
                      <p className="font-bold text-emerald-600 flex items-center gap-1">
                        <CheckCircle2 className="size-3.5" /> Receipt Attached
                      </p>
                      <p className="text-[11px] text-muted-foreground">Ready for financial verification submission</p>
                    </div>
                    <button
                      onClick={() => {
                        setReceiptProofId(null);
                        setReceiptPreview(null);
                      }}
                      className="ml-auto text-xs text-muted-foreground hover:text-foreground"
                    >
                      Change
                    </button>
                  </div>
                ) : (
                  <label className="flex flex-col items-center justify-center rounded-xl border-2 border-dashed border-primary/30 p-6 text-center cursor-pointer hover:bg-primary/5 transition">
                    <UploadCloud className="size-8 text-primary/60 mb-2" />
                    <span className="text-xs font-semibold text-foreground">Click to upload payment receipt</span>
                    <span className="text-[10px] text-muted-foreground mt-0.5">Supports PNG, JPG, JPEG</span>
                    <input
                      type="file"
                      accept={IMAGE_ACCEPT}
                      className="hidden"
                      onChange={handleReceiptUpload}
                      disabled={uploadingReceipt}
                    />
                  </label>
                )}

                <div>
                  <label className="text-[11px] font-semibold text-muted-foreground">Optional Payment Notes / Narration:</label>
                  <input
                    type="text"
                    value={paymentNarration}
                    onChange={(e) => setPaymentNarration(e.target.value)}
                    placeholder="Sender name or bank transaction reference..."
                    className="w-full mt-1 px-3 py-2 text-xs rounded-lg border bg-background"
                  />
                </div>

                <div className="pt-2 flex gap-2">
                  <Button
                    variant="outline"
                    className="w-1/2 text-xs"
                    onClick={() => {
                      setOrderModalOpen(false);
                      setActiveOrder(null);
                    }}
                  >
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
        </div>
      )}
    </div>
  );
}
