import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  Coins,
  ArrowUpRight,
  ArrowDownLeft,
  Sparkles,
  ShoppingBag,
  CreditCard,
  History,
  CheckCircle2,
  Clock,
  ExternalLink,
  ShieldCheck,
  TrendingUp,
  Info,
  Copy,
  UploadCloud,
  X,
  FileText,
  Bell,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { pageHead } from '@/lib/seo';
import { supabase } from '@/integrations/supabase/client';
import {
  fetchWalletSummary,
  fetchUserCoinTransactions,
  fetchActiveCoinPackages,
  fetchActiveCurrencyRates,
  fetchUserCoinOrders,
  createCoinPurchaseOrder,
  submitCoinPurchasePaymentProof,
  describeCoinTransaction,
  CoinPackage,
  CoinTransaction,
  CoinPurchaseOrder,
  WalletSummary,
} from '@/lib/coins';
import { getReceivingAccountsFn } from '@/lib/subscription.functions';
import { uploadMedia, IMAGE_ACCEPT } from '@/lib/seller';

export const Route = createFileRoute('/wallet')({
  head: () => pageHead('Zitro Coins Wallet', 'Manage your platform coins, buy packages, and view transaction history.', { noindex: true }),
  component: WalletPage,
});

function WalletPage() {
  const qc = useQueryClient();
  const [selectedPkg, setSelectedPkg] = useState<CoinPackage | null>(null);
  const [activeOrder, setActiveOrder] = useState<any | null>(null);
  const [isCreatingOrder, setIsCreatingOrder] = useState(false);
  const [uploadingReceipt, setUploadingReceipt] = useState(false);
  const [receiptProofId, setReceiptProofId] = useState<string | null>(null);
  const [receiptPreview, setReceiptPreview] = useState<string | null>(null);
  const [paymentNarration, setPaymentNarration] = useState('');
  const [copiedAccount, setCopiedAccount] = useState(false);
  const [copiedRef, setCopiedRef] = useState(false);
  const [orderModalOpen, setOrderModalOpen] = useState(false);
  const [orderSuccessMessage, setOrderSuccessMessage] = useState<string | null>(null);
  const [orderErrorMessage, setOrderErrorMessage] = useState<string | null>(null);

  // Get current user
  const { data: user } = useQuery({
    queryKey: ['current-user'],
    queryFn: async () => {
      const { data } = await supabase.auth.getUser();
      return data.user;
    },
  });

  const userId = user?.id;

  // Wallet Summary Query
  const { data: wallet, isLoading: isWalletLoading, refetch: refetchWallet } = useQuery({
    queryKey: ['user-wallet-summary', userId],
    enabled: !!userId,
    queryFn: () => fetchWalletSummary(userId!),
  });

  // Coin Packages Query
  const { data: packages = [] } = useQuery({
    queryKey: ['active-coin-packages'],
    queryFn: () => fetchActiveCoinPackages(),
  });

  // Currency Rates Query (Commercial Pricing)
  const { data: currencyRates = [] } = useQuery({
    queryKey: ['active-currency-rates'],
    queryFn: () => fetchActiveCurrencyRates(),
  });

  // Transactions Query
  const { data: transactions = [], isLoading: isTxLoading, refetch: refetchTxs } = useQuery({
    queryKey: ['user-coin-transactions', userId],
    enabled: !!userId,
    queryFn: () => fetchUserCoinTransactions(userId!, 30),
  });

  // User Coin Orders Query
  const { data: userOrders = [], refetch: refetchOrders } = useQuery({
    queryKey: ['user-coin-orders', userId],
    enabled: !!userId,
    queryFn: () => fetchUserCoinOrders(userId!),
  });

  // Receiving Bank Accounts Query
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

  const activeBankAccount = receivingAccounts[0] || null;

  // Strict active currency rate check - NO silent fallback to 50
  const activeRateObj = currencyRates.find((r: any) => r.currency_code === 'NGN') ?? currencyRates[0];
  const primaryRate = activeRateObj && Number(activeRateObj.price_per_coin) > 0 ? Number(activeRateObj.price_per_coin) : null;

  const handleStartPurchase = async (pkg: CoinPackage) => {
    if (!userId) {
      alert('Please sign in to buy coins.');
      return;
    }
    if (!primaryRate) {
      alert('Coin purchases are temporarily unavailable as active currency rates are not configured.');
      return;
    }
    setSelectedPkg(pkg);
    setIsCreatingOrder(true);
    setOrderErrorMessage(null);
    setReceiptProofId(null);
    setReceiptPreview(null);
    setPaymentNarration('');
    try {
      const order = await createCoinPurchaseOrder(userId, pkg, 'bank_transfer');
      setActiveOrder(order);
      setOrderModalOpen(true);
      await refetchOrders();
    } catch (err: any) {
      alert(err.message || 'Failed to initialize purchase order');
    } finally {
      setIsCreatingOrder(false);
    }
  };

  const handleReceiptUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (!file || !userId) return;
    setUploadingReceipt(true);
    try {
      const res = await uploadMedia({
        target: { kind: 'receipt', id: userId },
        file,
      });
      if (!res.ok) throw new Error((res as any).message ?? 'Failed to upload receipt');
      setReceiptProofId((res as any).mediaId);
      setReceiptPreview(URL.createObjectURL(file));
    } catch (err: any) {
      alert(err.message || 'Failed to upload receipt image');
    } finally {
      setUploadingReceipt(false);
      e.target.value = '';
    }
  };

  const handleSubmitProof = async () => {
    if (!activeOrder?.orderId || !receiptProofId) return;
    setUploadingReceipt(true);
    try {
      await submitCoinPurchasePaymentProof(activeOrder.orderId, receiptProofId, paymentNarration);
      setOrderSuccessMessage(`Payment proof submitted for order ${activeOrder.reference}. Our financial desk will verify and credit your coins.`);
      setOrderModalOpen(false);
      setActiveOrder(null);
      await Promise.all([refetchOrders(), refetchWallet()]);
    } catch (err: any) {
      setOrderErrorMessage(err.message || 'Failed to submit payment verification proof');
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
          Hold, spend, and manage your Zitro Coins for subscription discounts, listing promotions, and marketplace rewards.
        </p>
        <Link to="/auth">
          <Button className="mt-2">Sign In to Continue</Button>
        </Link>
      </div>
    );
  }

  const spendable = wallet?.spendable_balance ?? 0;
  const reserved = wallet?.reserved_balance ?? 0;

  return (
    <div className="container mx-auto max-w-5xl space-y-8 px-4 py-8">
      {/* WALLET HERO HEADER */}
      <div className="relative overflow-hidden rounded-2xl border border-amber-500/30 bg-gradient-to-br from-amber-500/10 via-yellow-500/5 to-background p-6 sm:p-8 shadow-sm">
        <div className="flex flex-col gap-6 sm:flex-row sm:items-center sm:justify-between">
          <div className="space-y-2">
            <div className="flex items-center gap-2">
              <span className="inline-flex items-center gap-1 rounded-full border border-amber-500/40 bg-amber-500/20 px-2.5 py-0.5 text-xs font-bold text-amber-700 dark:text-amber-300">
                <Sparkles className="h-3 w-3" /> Zitro Digital Coin
              </span>
              <span className="text-xs text-muted-foreground font-medium">
                {primaryRate ? `Official Commercial Rate: ₦${primaryRate} / Coin` : 'Official Commercial Rate: Unavailable'}
              </span>
            </div>
            <h1 className="font-display text-3xl font-extrabold sm:text-4xl text-foreground">
              {spendable.toLocaleString()} <span className="text-amber-500 text-2xl font-bold">Coins</span>
            </h1>
            <p className="text-xs text-muted-foreground">
              Available Spendable Balance {reserved > 0 && `(${reserved.toLocaleString()} coins currently reserved in checkout)`}
            </p>
          </div>

          <div className="flex flex-wrap gap-2">
            <a href="#packages">
              <Button className="bg-amber-600 hover:bg-amber-700 text-white font-semibold gap-1.5 shadow-md">
                <Coins className="h-4 w-4" /> Top Up Coins
              </Button>
            </a>
            <Link to="/subscription">
              <Button variant="outline" className="border-amber-500/30 hover:bg-amber-500/10 gap-1.5">
                <CreditCard className="h-4 w-4" /> Use on Subscriptions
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

      {/* FEEDBACK BANNERS */}
      {!primaryRate && (
        <div className="rounded-xl border border-amber-500/30 bg-amber-500/10 p-4 text-xs text-amber-800 dark:text-amber-200 flex items-center gap-2">
          <Info className="h-4 w-4 shrink-0 text-amber-600" />
          <span>Coin purchases are temporarily unavailable as active currency exchange rates are being updated. Direct subscriptions remain accessible.</span>
        </div>
      )}
      {orderSuccessMessage && (
        <div className="rounded-xl border border-emerald-500/30 bg-emerald-500/10 p-4 text-xs text-emerald-700 dark:text-emerald-300 flex items-center justify-between">
          <div className="flex items-center gap-2">
            <CheckCircle2 className="h-4 w-4" />
            <span>{orderSuccessMessage}</span>
          </div>
          <button onClick={() => setOrderSuccessMessage(null)} className="text-muted-foreground hover:text-foreground">✕</button>
        </div>
      )}

      {/* BUY COIN PACKAGES SECTION */}
      <section id="packages" className="space-y-4">
        <div>
          <h2 className="font-display text-xl font-bold text-foreground">Top Up Coin Packages</h2>
          <p className="text-xs text-muted-foreground">
            Acquire coins with transparent pricing. Coins never expire and have equal platform utility across all services.
          </p>
        </div>

        <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          {packages.map((pkg) => {
            const isPopular = pkg.is_popular;
            return (
              <div
                key={pkg.id}
                className={`relative flex flex-col justify-between rounded-xl border p-5 shadow-sm transition hover:shadow-md ${isPopular ? 'border-amber-500 bg-amber-500/5 ring-1 ring-amber-500' : 'bg-card'}`}
              >
                {pkg.badge_text && (
                  <span className="absolute -top-2.5 right-4 rounded-full bg-amber-500 px-2 py-0.5 text-[10px] font-bold text-white shadow-sm">
                    {pkg.badge_text}
                  </span>
                )}
                <div className="space-y-2">
                  <h3 className="font-bold text-base">{pkg.title}</h3>
                  <div className="flex items-baseline gap-1">
                    <span className="font-display text-2xl font-black">{pkg.coin_amount.toLocaleString()}</span>
                    <span className="text-xs font-semibold text-muted-foreground">Coins</span>
                  </div>
                  {pkg.bonus_coins > 0 ? (
                    <p className="text-xs font-semibold text-emerald-600">
                      +{pkg.bonus_coins.toLocaleString()} Bonus Coins Free
                    </p>
                  ) : (
                    <p className="text-xs text-muted-foreground">Direct Credit upon Verification</p>
                  )}
                </div>

                <div className="mt-5 pt-4 border-t space-y-3">
                  <p className="font-display text-lg font-bold">₦{Number(pkg.price_amount).toLocaleString()}</p>
                  <Button
                    onClick={() => handleStartPurchase(pkg)}
                    disabled={isCreatingOrder || !primaryRate}
                    className={`w-full text-xs font-semibold ${isPopular ? 'bg-amber-600 hover:bg-amber-700 text-white' : ''}`}
                    variant={isPopular ? 'default' : 'outline'}
                  >
                    {isCreatingOrder && selectedPkg?.id === pkg.id ? 'Creating Order...' : !primaryRate ? 'Rate Unavailable' : 'Buy Package'}
                  </Button>
                </div>
              </div>
            );
          })}
        </div>
      </section>

      {/* RECENT COIN ORDERS (REAL VERIFICATION WORKFLOW) */}
      {userOrders.length > 0 && (
        <section className="space-y-4">
          <div className="flex items-center justify-between">
            <div>
              <h2 className="font-display text-xl font-bold text-foreground">Coin Purchase Orders</h2>
              <p className="text-xs text-muted-foreground">Track verification and crediting status of your coin orders.</p>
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
                    <th className="p-3">Date</th>
                    <th className="p-3">Total Coins</th>
                    <th className="p-3">Amount</th>
                    <th className="p-3">Receipt Proof</th>
                    <th className="p-3 text-right">Status</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {userOrders.map((ord: any) => {
                    const statusColors: Record<string, string> = {
                      pending: 'bg-amber-500/10 text-amber-600 border-amber-500/20',
                      processing: 'bg-blue-500/10 text-blue-600 border-blue-500/20',
                      completed: 'bg-emerald-500/10 text-emerald-600 border-emerald-500/20',
                      failed: 'bg-destructive/10 text-destructive border-destructive/20',
                    };
                    return (
                      <tr key={ord.id} className="hover:bg-muted/10">
                        <td className="p-3 font-mono font-bold">{ord.payment_reference}</td>
                        <td className="p-3 text-muted-foreground whitespace-nowrap">
                          {new Date(ord.created_at).toLocaleDateString()}
                        </td>
                        <td className="p-3 font-bold text-amber-600">
                          {Number(ord.total_coins).toLocaleString()} Coins
                        </td>
                        <td className="p-3 font-semibold">
                          ₦{Number(ord.price_amount).toLocaleString()}
                        </td>
                        <td className="p-3">
                          {ord.proof_media_id ? (
                            <span className="inline-flex items-center gap-1 text-[11px] text-emerald-600">
                              <CheckCircle2 className="h-3.5 w-3.5" /> Uploaded
                            </span>
                          ) : (
                            <button
                              onClick={() => {
                                setActiveOrder({
                                  orderId: ord.id,
                                  reference: ord.payment_reference,
                                  totalCoins: ord.total_coins,
                                  amount: ord.price_amount,
                                  currency: ord.currency_code,
                                });
                                setOrderModalOpen(true);
                              }}
                              className="text-xs text-primary underline hover:text-primary/80 font-medium"
                            >
                              Upload Receipt
                            </button>
                          )}
                        </td>
                        <td className="p-3 text-right">
                          <span className={`inline-flex items-center rounded-full border px-2 py-0.5 text-[10px] font-bold capitalize ${statusColors[ord.status] || 'bg-muted text-muted-foreground'}`}>
                            {ord.status}
                          </span>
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
                        {new Date(tx.created_at).toLocaleDateString()} {new Date(tx.created_at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}
                      </td>
                      <td className="p-3 font-semibold">
                        {info.label}
                      </td>
                      <td className="p-3 font-display font-bold">
                        <span className={info.isCredit ? 'text-emerald-600' : 'text-purple-600'}>
                          {info.isCredit ? '+' : '-'}{tx.amount.toLocaleString()} Coins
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
                  <span className="text-muted-foreground">Coins Credited:</span>
                  <span className="font-bold text-amber-600">{Number(activeOrder.totalCoins).toLocaleString()} Coins</span>
                </div>
                <div className="flex justify-between border-t border-amber-500/20 pt-2 font-bold text-sm">
                  <span>Amount to Transfer:</span>
                  <span className="text-foreground">₦{Number(activeOrder.amount).toLocaleString()}</span>
                </div>
              </div>

              {/* Bank Account Details */}
              <div className="rounded-xl border bg-secondary/30 p-4 space-y-3 text-xs">
                <p className="font-bold text-foreground">Official Receiving Bank Account:</p>
                {activeBankAccount ? (
                  <div className="space-y-1.5 font-mono text-[11px]">
                    <div className="flex justify-between">
                      <span className="text-muted-foreground font-sans">Bank Name:</span>
                      <span className="font-bold text-foreground">{activeBankAccount.bank_name}</span>
                    </div>
                    <div className="flex justify-between">
                      <span className="text-muted-foreground font-sans">Account Name:</span>
                      <span className="font-bold text-foreground">{activeBankAccount.account_name}</span>
                    </div>
                    <div className="flex justify-between items-center bg-card p-2 rounded border">
                      <span className="text-muted-foreground font-sans">Account Number:</span>
                      <div className="flex items-center gap-2">
                        <span className="font-bold text-base text-foreground tracking-wider">{activeBankAccount.account_number}</span>
                        <Button
                          size="sm"
                          variant="ghost"
                          className="h-7 px-2 text-xs gap-1"
                          onClick={() => handleCopyText(activeBankAccount.account_number, 'account')}
                        >
                          {copiedAccount ? <CheckCircle2 className="size-3.5 text-emerald-600" /> : <Copy className="size-3.5" />}
                          {copiedAccount ? 'Copied' : 'Copy'}
                        </Button>
                      </div>
                    </div>
                    {activeBankAccount.instructions && (
                      <p className="text-[10px] text-muted-foreground font-sans pt-1 italic">{activeBankAccount.instructions}</p>
                    )}
                  </div>
                ) : (
                  <div className="p-3 text-center text-muted-foreground bg-muted/30 rounded border">
                    No active receiving bank account configured. Please contact financial operations.
                  </div>
                )}
                <p className="text-[11px] text-muted-foreground">
                  * Important: Include <strong>{activeOrder.reference}</strong> in your transfer narration.
                </p>
              </div>

              {/* Upload Proof of Payment */}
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
                    placeholder="Sender name or transaction ID..."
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
                    I'll Pay Later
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
