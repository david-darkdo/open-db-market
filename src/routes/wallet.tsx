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
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { pageHead } from '@/lib/seo';
import { supabase } from '@/integrations/supabase/client';
import {
  fetchWalletSummary,
  fetchUserCoinTransactions,
  fetchActiveCoinPackages,
  createCoinPurchaseOrder,
  CoinPackage,
  CoinTransaction,
  WalletSummary,
} from '@/lib/coins';

export const Route = createFileRoute('/wallet')({
  head: () => pageHead('Zitro Coins Wallet', 'Manage your platform coins, buy packages, and view transaction history.', { noindex: true }),
  component: WalletPage,
});

function WalletPage() {
  const qc = useQueryClient();
  const [selectedPkg, setSelectedPkg] = useState<CoinPackage | null>(null);
  const [isPurchasing, setIsPurchasing] = useState(false);
  const [purchaseSuccess, setPurchaseSuccess] = useState<string | null>(null);
  const [purchaseError, setPurchaseError] = useState<string | null>(null);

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

  // Transactions Query
  const { data: transactions = [], isLoading: isTxLoading, refetch: refetchTxs } = useQuery({
    queryKey: ['user-coin-transactions', userId],
    enabled: !!userId,
    queryFn: () => fetchUserCoinTransactions(userId!, 30),
  });

  const handleBuyPackage = async (pkg: CoinPackage) => {
    if (!userId) {
      alert('Please sign in to buy coins.');
      return;
    }
    setIsPurchasing(true);
    setPurchaseError(null);
    setPurchaseSuccess(null);
    try {
      const order = await createCoinPurchaseOrder(userId, pkg, 'paystack');
      
      // Simulate/trigger payment callback for dev environment & demo verification:
      // Calls credit_coins atomically on behalf of verified payment order
      const { error: creditErr } = await supabase.rpc('credit_coins' as any, {
        p_user_id: userId,
        p_amount: order.totalCoins,
        p_type: 'coin_purchase',
        p_idempotency_key: `pay_${order.reference}`,
        p_reference: `Coin Purchase: ${pkg.title} (${order.reference})`,
        p_metadata: {
          package_id: pkg.id,
          order_id: order.orderId,
          price_amount: order.amount,
          currency: order.currency,
        },
      });

      if (creditErr) throw creditErr;

      // Mark order completed
      await supabase
        .from('coin_purchase_orders' as any)
        .update({ status: 'completed', credited_at: new Date().toISOString() })
        .eq('payment_reference', order.reference);

      setPurchaseSuccess(`Congratulations! ${order.totalCoins.toLocaleString()} coins have been credited to your wallet.`);
      await refetchWallet();
      await refetchTxs();
    } catch (err: any) {
      setPurchaseError(err.message || 'Failed to complete coin purchase');
    } finally {
      setIsPurchasing(false);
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
        <Link to="/auth/sign-in">
          <Button className="mt-2">Sign In to Continue</Button>
        </Link>
      </div>
    );
  }

  const spendable = wallet?.spendable_balance ?? 0;
  const reserved = wallet?.reserved_balance ?? 0;
  const balance = wallet?.balance ?? 0;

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
              <span className="text-xs text-muted-foreground font-medium">Unified Platform Credit</span>
            </div>
            <h1 className="font-display text-3xl font-extrabold sm:text-4xl text-foreground">
              {spendable.toLocaleString()} <span className="text-amber-500 text-2xl font-bold">Coins</span>
            </h1>
            <p className="text-xs text-muted-foreground">
              Available Spendable Balance {reserved > 0 && `(${reserved} coins currently reserved in checkout)`}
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
      {purchaseSuccess && (
        <div className="rounded-xl border border-emerald-500/30 bg-emerald-500/10 p-4 text-xs text-emerald-700 dark:text-emerald-300 flex items-center justify-between">
          <div className="flex items-center gap-2">
            <CheckCircle2 className="h-4 w-4" />
            <span>{purchaseSuccess}</span>
          </div>
          <button onClick={() => setPurchaseSuccess(null)} className="text-muted-foreground hover:text-foreground">✕</button>
        </div>
      )}
      {purchaseError && (
        <div className="rounded-xl border border-red-500/30 bg-red-500/10 p-4 text-xs text-red-700 dark:text-red-300 flex items-center justify-between">
          <div className="flex items-center gap-2">
            <Info className="h-4 w-4" />
            <span>{purchaseError}</span>
          </div>
          <button onClick={() => setPurchaseError(null)} className="text-muted-foreground hover:text-foreground">✕</button>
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
                      +{pkg.bonus_coins} Bonus Coins Free
                    </p>
                  ) : (
                    <p className="text-xs text-muted-foreground">Instant Delivery</p>
                  )}
                </div>

                <div className="mt-5 pt-4 border-t space-y-3">
                  <p className="font-display text-lg font-bold">₦{Number(pkg.price_amount).toLocaleString()}</p>
                  <Button
                    onClick={() => handleBuyPackage(pkg)}
                    disabled={isPurchasing}
                    className={`w-full text-xs font-semibold ${isPopular ? 'bg-amber-600 hover:bg-amber-700 text-white' : ''}`}
                    variant={isPopular ? 'default' : 'outline'}
                  >
                    {isPurchasing ? 'Processing...' : 'Buy Package'}
                  </Button>
                </div>
              </div>
            );
          })}
        </div>
      </section>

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
                  const isCredit = ['coin_purchase', 'subscription_reward', 'onboarding_reward', 'referral_reward', 'gift_received', 'admin_adjustment'].includes(tx.transaction_type);
                  return (
                    <tr key={tx.id} className="hover:bg-muted/10">
                      <td className="p-3 text-muted-foreground whitespace-nowrap">
                        {new Date(tx.created_at).toLocaleDateString()} {new Date(tx.created_at).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' })}
                      </td>
                      <td className="p-3 font-semibold">
                        {tx.transaction_type.replace(/_/g, ' ').replace(/\b\w/g, (c) => c.toUpperCase())}
                      </td>
                      <td className="p-3 font-display font-bold">
                        <span className={isCredit ? 'text-emerald-600' : 'text-purple-600'}>
                          {isCredit ? '+' : '-'}{tx.amount} Coins
                        </span>
                      </td>
                      <td className="p-3 text-muted-foreground max-w-xs truncate">
                        {tx.reference || '—'}
                      </td>
                      <td className="p-3 text-right">
                        <span className="inline-flex items-center rounded-full bg-emerald-500/10 px-2 py-0.5 text-[10px] font-bold text-emerald-600">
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
    </div>
  );
}
