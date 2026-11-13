import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  Coins,
  DollarSign,
  TrendingUp,
  Package,
  Layers,
  History,
  FileText,
  Search,
  CheckCircle2,
  AlertCircle,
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
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { AdminHeader } from '@/components/AdminUI';
import { pageHead } from '@/lib/seo';
import { supabase } from '@/integrations/supabase/client';
import {
  adminFetchCoinOverview,
  adminAdjustWallet,
  adminFetchAuditLogs,
  adminFetchCoinOrders,
  adminVerifyCoinPurchaseOrder,
  adminReconcileWallets,
  CoinPurchaseOrder,
  CoinPackage,
  CoinCurrencyRate,
  CoinActivityRule,
  CoinTransaction,
} from '@/lib/coins';

export const Route = createFileRoute('/admin/coins')({
  head: () => pageHead('Coin Economy & Wallets', 'Configure coin economics, rates, and transaction ledger.', { noindex: true }),
  component: AdminCoinsPage,
});

function AdminCoinsPage() {
  const qc = useQueryClient();
  const [activeTab, setActiveTab] = useState<'overview' | 'rates' | 'packages' | 'rules' | 'orders' | 'transactions' | 'reconciliation' | 'audit'>('overview');

  // Overview Query
  const { data: overview, isLoading: isOverviewLoading, refetch: refetchOverview } = useQuery({
    queryKey: ['admin-coin-overview'],
    queryFn: () => adminFetchCoinOverview(),
  });

  // Rates Query
  const { data: rates = [], refetch: refetchRates } = useQuery({
    queryKey: ['admin-coin-rates'],
    queryFn: async () => {
      const { data, error } = await supabase.from('coin_currency_rates' as any).select('*').order('country_code');
      if (error) throw error;
      return (data || []) as unknown as CoinCurrencyRate[];
    },
  });

  // Packages Query
  const { data: packages = [], refetch: refetchPackages } = useQuery({
    queryKey: ['admin-coin-packages'],
    queryFn: async () => {
      const { data, error } = await supabase.from('coin_packages' as any).select('*').order('sort_order');
      if (error) throw error;
      return (data || []) as unknown as CoinPackage[];
    },
  });

  // Activity Rules Query
  const { data: rules = [], refetch: refetchRules } = useQuery({
    queryKey: ['admin-coin-rules'],
    queryFn: async () => {
      const { data, error } = await supabase.from('coin_activity_rules' as any).select('*').order('rule_kind', { ascending: false });
      if (error) throw error;
      return (data || []) as unknown as CoinActivityRule[];
    },
  });

  // Transactions Explorer Query
  const [txSearch, setTxSearch] = useState('');
  const [txTypeFilter, setTxTypeFilter] = useState('all');
  const { data: transactions = [], refetch: refetchTxs } = useQuery({
    queryKey: ['admin-coin-transactions', txSearch, txTypeFilter],
    queryFn: async () => {
      let q = supabase.from('coin_transactions' as any).select('*').order('created_at', { ascending: false }).limit(50);
      if (txTypeFilter !== 'all') {
        q = q.eq('transaction_type', txTypeFilter);
      }
      if (txSearch.trim()) {
        q = q.or(`user_id.eq.${txSearch.trim()},reference.ilike.%${txSearch.trim()}%`);
      }
      const { data, error } = await q;
      if (error) throw error;
      return (data || []) as unknown as CoinTransaction[];
    },
  });

  // Audit Logs Query
  const { data: auditLogs = [], refetch: refetchAudit } = useQuery({
    queryKey: ['admin-coin-audit-logs'],
    queryFn: () => adminFetchAuditLogs(50),
  });

  // Coin Purchase Orders Query
  const [orderStatusFilter, setOrderStatusFilter] = useState('all');
  const { data: coinOrders = [], isLoading: isOrdersLoading, refetch: refetchOrders } = useQuery({
    queryKey: ['admin-coin-orders'],
    queryFn: () => adminFetchCoinOrders(),
  });

  // Order Verification Modal State
  const [verifyingOrder, setVerifyingOrder] = useState<CoinPurchaseOrder | null>(null);
  const [verifiedAmount, setVerifiedAmount] = useState('');
  const [verificationNotes, setVerificationNotes] = useState('');
  const [isVerifying, setIsVerifying] = useState(false);

  // Reconciliation State
  const [reconcileReport, setReconcileReport] = useState<any | null>(null);
  const [isReconciling, setIsReconciling] = useState(false);

  const handleRunReconciliation = async () => {
    setIsReconciling(true);
    try {
      const report = await adminReconcileWallets();
      setReconcileReport(report);
    } catch (err: any) {
      alert(err.message || 'Failed to run ledger reconciliation');
    } finally {
      setIsReconciling(false);
    }
  };

  const handleVerifyOrder = async () => {
    if (!verifyingOrder) return;
    setIsVerifying(true);
    try {
      const amt = parseFloat(verifiedAmount || String(verifyingOrder.price_amount));
      await adminVerifyCoinPurchaseOrder(
        verifyingOrder.id,
        amt,
        verifyingOrder.currency_code,
        verificationNotes.trim() || 'Verified bank transfer payment'
      );
      setVerifyingOrder(null);
      setVerificationNotes('');
      await Promise.all([refetchOrders(), refetchOverview(), refetchTxs(), refetchAudit()]);
    } catch (err: any) {
      alert(err.message || 'Failed to verify and credit order');
    } finally {
      setIsVerifying(false);
    }
  };

  // Edit Rate Modal State
  const [editingRate, setEditingRate] = useState<CoinCurrencyRate | null>(null);
  const [ratePriceInput, setRatePriceInput] = useState('');
  const [rateMinInput, setRateMinInput] = useState('');
  const [rateReason, setRateReason] = useState('');
  const [isSavingRate, setIsSavingRate] = useState(false);

  // Edit Package State
  const [editingPackage, setEditingPackage] = useState<CoinPackage | null>(null);
  const [pkgPriceInput, setPkgPriceInput] = useState('');
  const [pkgBonusInput, setPkgBonusInput] = useState('');
  const [pkgPopular, setPkgPopular] = useState(false);
  const [isSavingPkg, setIsSavingPkg] = useState(false);

  // Edit Activity Rule State
  const [editingRule, setEditingRule] = useState<CoinActivityRule | null>(null);
  const [ruleAmountInput, setRuleAmountInput] = useState('');
  const [ruleActiveInput, setRuleActiveInput] = useState(true);
  const [isSavingRule, setIsSavingRule] = useState(false);

  // Manual Adjustment Modal State
  const [showAdjustModal, setShowAdjustModal] = useState(false);
  const [adjUserId, setAdjUserId] = useState('');
  const [adjAmount, setAdjAmount] = useState('');
  const [adjDirection, setAdjDirection] = useState<'credit' | 'debit'>('credit');
  const [adjReason, setAdjReason] = useState('');
  const [isAdjusting, setIsAdjusting] = useState(false);
  const [adjustMessage, setAdjustMessage] = useState('');
  const [adjustError, setAdjustError] = useState('');

  // Handlers
  const handleSaveRate = async () => {
    if (!editingRate || !rateReason.trim()) return;
    setIsSavingRate(true);
    try {
      const price = parseFloat(ratePriceInput);
      const min = parseInt(rateMinInput);
      const { error } = await supabase
        .from('coin_currency_rates' as any)
        .update({
          price_per_coin: price,
          min_coins_purchase: min,
          updated_at: new Date().toISOString(),
        })
        .eq('id', editingRate.id);

      if (error) throw error;

      // Log in audit table
      await supabase.from('coin_audit_logs' as any).insert({
        admin_id: (await supabase.auth.getUser()).data.user?.id,
        action: 'update_currency_rate',
        target_type: 'coin_currency_rate',
        target_id: editingRate.id,
        previous_data: { price_per_coin: editingRate.price_per_coin, min_coins: editingRate.min_coins_purchase },
        new_data: { price_per_coin: price, min_coins: min },
        reason: rateReason,
      });

      setEditingRate(null);
      setRateReason('');
      await refetchRates();
      await refetchAudit();
    } catch (err: any) {
      alert(`Error updating rate: ${err.message}`);
    } finally {
      setIsSavingRate(false);
    }
  };

  const handleSavePackage = async () => {
    if (!editingPackage) return;
    setIsSavingPkg(true);
    try {
      const price = parseFloat(pkgPriceInput);
      const bonus = parseInt(pkgBonusInput);
      const { error } = await supabase
        .from('coin_packages' as any)
        .update({
          price_amount: price,
          bonus_coins: bonus,
          is_popular: pkgPopular,
          updated_at: new Date().toISOString(),
        })
        .eq('id', editingPackage.id);

      if (error) throw error;

      setEditingPackage(null);
      await refetchPackages();
    } catch (err: any) {
      alert(`Error updating package: ${err.message}`);
    } finally {
      setIsSavingPkg(false);
    }
  };

  const handleSaveRule = async () => {
    if (!editingRule) return;
    setIsSavingRule(true);
    try {
      const amount = parseInt(ruleAmountInput);
      const { error } = await supabase
        .from('coin_activity_rules' as any)
        .update({
          coin_amount: amount,
          is_active: ruleActiveInput,
          updated_at: new Date().toISOString(),
        })
        .eq('id', editingRule.id);

      if (error) throw error;

      setEditingRule(null);
      await refetchRules();
    } catch (err: any) {
      alert(`Error updating activity rule: ${err.message}`);
    } finally {
      setIsSavingRule(false);
    }
  };

  const handleExecuteAdjustment = async (e: React.FormEvent) => {
    e.preventDefault();
    setAdjustError('');
    setAdjustMessage('');
    if (!adjUserId.trim() || !adjAmount.trim() || !adjReason.trim()) {
      setAdjustError('Please fill out all required fields.');
      return;
    }
    const amt = parseInt(adjAmount);
    if (isNaN(amt) || amt <= 0) {
      setAdjustError('Enter a valid positive coin amount.');
      return;
    }
    if (adjReason.trim().length < 5) {
      setAdjustError('Reason must be at least 5 characters long.');
      return;
    }

    setIsAdjusting(true);
    try {
      const res = await adminAdjustWallet(adjUserId.trim(), amt, adjDirection, adjReason.trim());
      setAdjustMessage(`Successfully applied ${adjDirection} of ${amt} coins! User new balance: ${res.newBalance} coins.`);
      setAdjAmount('');
      setAdjReason('');
      await refetchOverview();
      await refetchTxs();
      await refetchAudit();
    } catch (err: any) {
      setAdjustError(err.message || 'Failed to adjust wallet');
    } finally {
      setIsAdjusting(false);
    }
  };

  return (
    <div className="container mx-auto space-y-6 px-4 py-8">
      <AdminHeader
        title="Digital Coin Economy & Wallet Architecture"
        description="Manage platform utility coins, currency pricing schedules, activity costs, and immutable ledger transactions."
      />

      {/* Navigation Tabs */}
      <div className="flex flex-wrap items-center justify-between gap-4 border-b pb-2">
        <div className="flex flex-wrap gap-2">
          <Button
            variant={activeTab === 'overview' ? 'default' : 'outline'}
            size="sm"
            onClick={() => setActiveTab('overview')}
            className="gap-1.5 text-xs"
          >
            <TrendingUp className="h-4 w-4" /> Overview
          </Button>
          <Button
            variant={activeTab === 'rates' ? 'default' : 'outline'}
            size="sm"
            onClick={() => setActiveTab('rates')}
            className="gap-1.5 text-xs"
          >
            <DollarSign className="h-4 w-4" /> Currency Pricing
          </Button>
          <Button
            variant={activeTab === 'packages' ? 'default' : 'outline'}
            size="sm"
            onClick={() => setActiveTab('packages')}
            className="gap-1.5 text-xs"
          >
            <Package className="h-4 w-4" /> Coin Packages
          </Button>
          <Button
            variant={activeTab === 'rules' ? 'default' : 'outline'}
            size="sm"
            onClick={() => setActiveTab('rules')}
            className="gap-1.5 text-xs"
          >
            <Sliders className="h-4 w-4" /> Activity Economics
          </Button>
          <Button
            variant={activeTab === 'transactions' ? 'default' : 'outline'}
            size="sm"
            onClick={() => setActiveTab('transactions')}
            className="gap-1.5 text-xs"
          >
            <History className="h-4 w-4" /> Transaction Explorer
          </Button>
          <Button
            variant={activeTab === 'audit' ? 'default' : 'outline'}
            size="sm"
            onClick={() => setActiveTab('audit')}
            className="gap-1.5 text-xs"
          >
            <Shield className="h-4 w-4" /> Audit History
          </Button>
        </div>

        <Button
          variant="outline"
          size="sm"
          onClick={() => setShowAdjustModal(true)}
          className="border-amber-500/40 bg-amber-500/10 text-amber-600 hover:bg-amber-500/20 gap-1.5 text-xs font-semibold"
        >
          <PlusCircle className="h-4 w-4" /> Manual Adjustment
        </Button>
      </div>

      {/* TAB 1: OVERVIEW */}
      {activeTab === 'overview' && (
        <div className="space-y-6">
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            <div className="rounded-xl border bg-card p-5 shadow-sm">
              <div className="flex items-center justify-between text-muted-foreground">
                <span className="text-xs font-medium uppercase tracking-wider">Circulating Balance</span>
                <Coins className="h-5 w-5 text-amber-500" />
              </div>
              <p className="mt-2 font-display text-2xl font-bold text-foreground">
                {overview?.total_circulating_balance?.toLocaleString() ?? 0}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">Spendable coins held across users</p>
            </div>

            <div className="rounded-xl border bg-card p-5 shadow-sm">
              <div className="flex items-center justify-between text-muted-foreground">
                <span className="text-xs font-medium uppercase tracking-wider">Purchased Volume</span>
                <ArrowDownLeft className="h-5 w-5 text-emerald-500" />
              </div>
              <p className="mt-2 font-display text-2xl font-bold text-foreground">
                {overview?.total_coins_purchased?.toLocaleString() ?? 0}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">Real-money coin acquisitions</p>
            </div>

            <div className="rounded-xl border bg-card p-5 shadow-sm">
              <div className="flex items-center justify-between text-muted-foreground">
                <span className="text-xs font-medium uppercase tracking-wider">Rewarded Volume</span>
                <TrendingUp className="h-5 w-5 text-blue-500" />
              </div>
              <p className="mt-2 font-display text-2xl font-bold text-foreground">
                {overview?.total_coins_rewarded?.toLocaleString() ?? 0}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">Onboarding, subscription & platform bonuses</p>
            </div>

            <div className="rounded-xl border bg-card p-5 shadow-sm">
              <div className="flex items-center justify-between text-muted-foreground">
                <span className="text-xs font-medium uppercase tracking-wider">Spent on Platform</span>
                <ArrowUpRight className="h-5 w-5 text-purple-500" />
              </div>
              <p className="mt-2 font-display text-2xl font-bold text-foreground">
                {overview?.total_coins_spent?.toLocaleString() ?? 0}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">Subscription payments & promotions</p>
            </div>
          </div>

          <div className="grid gap-4 sm:grid-cols-3">
            <div className="rounded-xl border bg-card p-4">
              <span className="text-xs text-muted-foreground">Active User Wallets</span>
              <p className="font-display text-xl font-bold">{overview?.total_wallets ?? 0}</p>
            </div>
            <div className="rounded-xl border bg-card p-4">
              <span className="text-xs text-muted-foreground">Total Ledger Transactions</span>
              <p className="font-display text-xl font-bold">{overview?.total_transactions_count ?? 0}</p>
            </div>
            <div className="rounded-xl border bg-card p-4">
              <span className="text-xs text-muted-foreground">Reserved in Checkout</span>
              <p className="font-display text-xl font-bold text-amber-600">
                {overview?.total_reserved_balance?.toLocaleString() ?? 0}
              </p>
            </div>
          </div>
        </div>
      )}

      {/* TAB 2: CURRENCY PRICING */}
      {activeTab === 'rates' && (
        <div className="space-y-4">
          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="border-b px-4 py-3 bg-muted/20">
              <h3 className="font-semibold text-sm">Country & Currency Coin Pricing Schedules</h3>
              <p className="text-xs text-muted-foreground">Configure the commercial exchange rate per coin without redeploying code.</p>
            </div>
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground">
                  <tr>
                    <th className="p-3">Country</th>
                    <th className="p-3">Currency</th>
                    <th className="p-3">Rate (Price per Coin)</th>
                    <th className="p-3">Min Purchase</th>
                    <th className="p-3">Max Purchase</th>
                    <th className="p-3">Status</th>
                    <th className="p-3 text-right">Action</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {rates.map((r) => (
                    <tr key={r.id} className="hover:bg-muted/10">
                      <td className="p-3 font-semibold">{r.country_code}</td>
                      <td className="p-3">{r.currency_code} ({r.currency_symbol})</td>
                      <td className="p-3 font-mono font-medium">
                        {r.currency_symbol}{Number(r.price_per_coin).toFixed(2)}
                      </td>
                      <td className="p-3">{r.min_coins_purchase} coins</td>
                      <td className="p-3">{r.max_coins_purchase.toLocaleString()} coins</td>
                      <td className="p-3">
                        <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-[10px] font-semibold ${r.is_active ? 'bg-emerald-500/10 text-emerald-600' : 'bg-muted text-muted-foreground'}`}>
                          {r.is_active ? 'Active' : 'Inactive'}
                        </span>
                      </td>
                      <td className="p-3 text-right">
                        <Button
                          variant="ghost"
                          size="sm"
                          onClick={() => {
                            setEditingRate(r);
                            setRatePriceInput(r.price_per_coin.toString());
                            setRateMinInput(r.min_coins_purchase.toString());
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
          </div>

          {/* Edit Rate Dialog */}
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
                    <Label className="text-xs">Price Per Coin ({editingRate.currency_symbol})</Label>
                    <Input
                      type="number"
                      step="0.01"
                      value={ratePriceInput}
                      onChange={(e) => setRatePriceInput(e.target.value)}
                      className="mt-1"
                    />
                  </div>
                  <div>
                    <Label className="text-xs">Minimum Coins Purchase</Label>
                    <Input
                      type="number"
                      value={rateMinInput}
                      onChange={(e) => setRateMinInput(e.target.value)}
                      className="mt-1"
                    />
                  </div>
                  <div>
                    <Label className="text-xs">Mandatory Audit Reason</Label>
                    <Input
                      placeholder="Why is this exchange rate changing?"
                      value={rateReason}
                      onChange={(e) => setRateReason(e.target.value)}
                      className="mt-1"
                    />
                  </div>
                </div>
                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setEditingRate(null)}>Cancel</Button>
                  <Button size="sm" onClick={handleSaveRate} disabled={isSavingRate || !rateReason.trim()}>
                    <Save className="h-4 w-4 mr-1" /> Save & Audit
                  </Button>
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* TAB 3: COIN PACKAGES */}
      {activeTab === 'packages' && (
        <div className="space-y-4">
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            {packages.map((pkg) => (
              <div key={pkg.id} className="relative rounded-xl border bg-card p-5 shadow-sm space-y-3">
                {pkg.badge_text && (
                  <span className="absolute top-3 right-3 rounded-full bg-primary/10 px-2 py-0.5 text-[10px] font-bold text-primary">
                    {pkg.badge_text}
                  </span>
                )}
                <div>
                  <h4 className="font-bold text-base">{pkg.title}</h4>
                  <p className="text-xs text-muted-foreground">{pkg.coin_amount.toLocaleString()} Coins</p>
                </div>
                {pkg.bonus_coins > 0 && (
                  <p className="text-xs font-semibold text-emerald-600">+{pkg.bonus_coins} Bonus Coins Free</p>
                )}
                <div className="pt-2 border-t">
                  <p className="font-display text-xl font-bold">₦{Number(pkg.price_amount).toLocaleString()}</p>
                </div>
                <Button
                  variant="outline"
                  size="sm"
                  onClick={() => {
                    setEditingPackage(pkg);
                    setPkgPriceInput(pkg.price_amount.toString());
                    setPkgBonusInput(pkg.bonus_coins.toString());
                    setPkgPopular(pkg.is_popular);
                  }}
                  className="w-full text-xs"
                >
                  <Edit2 className="h-3.5 w-3.5 mr-1" /> Edit Package
                </Button>
              </div>
            ))}
          </div>

          {/* Edit Package Modal */}
          {editingPackage && (
            <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
              <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
                <div className="flex items-center justify-between border-b pb-3">
                  <h3 className="font-bold text-sm">Edit Package: {editingPackage.title}</h3>
                  <button onClick={() => setEditingPackage(null)} className="text-muted-foreground hover:text-foreground">
                    <X className="h-5 w-5" />
                  </button>
                </div>
                <div className="space-y-3">
                  <div>
                    <Label className="text-xs">Price Amount (NGN)</Label>
                    <Input
                      type="number"
                      value={pkgPriceInput}
                      onChange={(e) => setPkgPriceInput(e.target.value)}
                      className="mt-1"
                    />
                  </div>
                  <div>
                    <Label className="text-xs">Bonus Coins</Label>
                    <Input
                      type="number"
                      value={pkgBonusInput}
                      onChange={(e) => setPkgBonusInput(e.target.value)}
                      className="mt-1"
                    />
                  </div>
                  <div className="flex items-center gap-2 pt-1">
                    <input
                      type="checkbox"
                      id="pkg-pop"
                      checked={pkgPopular}
                      onChange={(e) => setPkgPopular(e.target.checked)}
                      className="rounded border"
                    />
                    <Label htmlFor="pkg-pop" className="text-xs cursor-pointer">Mark as 'Most Popular'</Label>
                  </div>
                </div>
                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setEditingPackage(null)}>Cancel</Button>
                  <Button size="sm" onClick={handleSavePackage} disabled={isSavingPkg}>
                    <Save className="h-4 w-4 mr-1" /> Save Package
                  </Button>
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* TAB 4: ACTIVITY ECONOMICS */}
      {activeTab === 'rules' && (
        <div className="rounded-xl border bg-card overflow-hidden">
          <div className="border-b px-4 py-3 bg-muted/20">
            <h3 className="font-semibold text-sm">Platform Activity Costs & Reward Rules</h3>
            <p className="text-xs text-muted-foreground">Every platform action has an editable coin cost or reward amount.</p>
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
                    <td className="p-3 font-display font-bold text-sm">
                      {rule.coin_amount} Coins
                    </td>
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
                          setRuleAmountInput(rule.coin_amount.toString());
                          setRuleActiveInput(rule.is_active);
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

          {/* Edit Rule Modal */}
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
                    <Input
                      type="number"
                      value={ruleAmountInput}
                      onChange={(e) => setRuleAmountInput(e.target.value)}
                      className="mt-1"
                    />
                  </div>
                  <div className="flex items-center gap-2 pt-1">
                    <input
                      type="checkbox"
                      id="rule-active"
                      checked={ruleActiveInput}
                      onChange={(e) => setRuleActiveInput(e.target.checked)}
                      className="rounded border"
                    />
                    <Label htmlFor="rule-active" className="text-xs cursor-pointer">Rule is Active</Label>
                  </div>
                </div>
                <div className="flex justify-end gap-2 pt-2 border-t">
                  <Button variant="outline" size="sm" onClick={() => setEditingRule(null)}>Cancel</Button>
                  <Button size="sm" onClick={handleSaveRule} disabled={isSavingRule}>
                    <Save className="h-4 w-4 mr-1" /> Save Rule
                  </Button>
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* TAB 5: TRANSACTION EXPLORER */}
      {activeTab === 'transactions' && (
        <div className="space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-2 flex-1 max-w-md">
              <Search className="h-4 w-4 text-muted-foreground" />
              <Input
                placeholder="Search by User ID or Reference..."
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
              <option value="coin_purchase">Coin Purchases</option>
              <option value="subscription_payment">Subscription Payments</option>
              <option value="subscription_partial_payment">Partial Coin Subscriptions</option>
              <option value="promotion_spend">Promotion Spends</option>
              <option value="onboarding_reward">Onboarding Rewards</option>
              <option value="admin_adjustment">Admin Adjustments</option>
            </select>
          </div>

          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/30 text-muted-foreground">
                  <tr>
                    <th className="p-3">Date</th>
                    <th className="p-3">Type</th>
                    <th className="p-3">Amount</th>
                    <th className="p-3">User ID</th>
                    <th className="p-3">Reference</th>
                    <th className="p-3">Status</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {transactions.map((tx) => (
                    <tr key={tx.id} className="hover:bg-muted/10">
                      <td className="p-3 text-muted-foreground">
                        {new Date(tx.created_at).toLocaleString()}
                      </td>
                      <td className="p-3 font-semibold">{tx.transaction_type}</td>
                      <td className="p-3 font-display font-bold">
                        {tx.amount} Coins
                      </td>
                      <td className="p-3 font-mono text-[11px] text-muted-foreground">
                        {tx.user_id.slice(0, 8)}...
                      </td>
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

      {/* TAB 6: AUDIT HISTORY */}
      {activeTab === 'audit' && (
        <div className="rounded-xl border bg-card overflow-hidden">
          <div className="border-b px-4 py-3 bg-muted/20">
            <h3 className="font-semibold text-sm">Permanent Administrative Audit Trail</h3>
            <p className="text-xs text-muted-foreground">Immutable history of wallet adjustments and rate modifications.</p>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full text-left text-xs">
              <thead className="border-b bg-muted/30 text-muted-foreground">
                <tr>
                  <th className="p-3">Timestamp</th>
                  <th className="p-3">Action</th>
                  <th className="p-3">Target</th>
                  <th className="p-3">Mandatory Reason</th>
                  <th className="p-3">Admin</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {auditLogs.map((log) => (
                  <tr key={log.id} className="hover:bg-muted/10">
                    <td className="p-3 text-muted-foreground">
                      {new Date(log.created_at).toLocaleString()}
                    </td>
                    <td className="p-3 font-semibold">{log.action}</td>
                    <td className="p-3 font-mono text-[11px] text-muted-foreground">
                      {log.target_type}: {log.target_id.slice(0, 8)}...
                    </td>
                    <td className="p-3 font-medium text-foreground">{log.reason}</td>
                    <td className="p-3 font-mono text-[11px] text-muted-foreground">
                      {log.admin_id?.slice(0, 8)}...
                    </td>
                  </tr>
                ))}
                {auditLogs.length === 0 && (
                  <tr>
                    <td colSpan={5} className="p-6 text-center text-muted-foreground">
                      No administrative audit records logged yet.
                    </td>
                  </tr>
                )}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* COIN PURCHASE ORDERS TAB */}
      {activeTab === 'orders' && (
        <div className="space-y-4">
          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <h2 className="font-bold text-lg">Coin Purchase Orders & Payment Verification</h2>
              <p className="text-xs text-muted-foreground">Inspect bank transfer receipts, confirm payments, and atomically credit user wallets.</p>
            </div>
            <div className="flex items-center gap-2">
              <select
                value={orderStatusFilter}
                onChange={(e) => setOrderStatusFilter(e.target.value)}
                className="rounded-md border bg-card px-3 py-1.5 text-xs"
              >
                <option value="all">All Orders</option>
                <option value="pending">Pending</option>
                <option value="processing">Processing (Receipt Attached)</option>
                <option value="completed">Completed</option>
              </select>
              <Button variant="outline" size="sm" onClick={() => refetchOrders()} className="text-xs gap-1">
                <RefreshCw className="h-3.5 w-3.5" /> Refresh
              </Button>
            </div>
          </div>

          <div className="rounded-xl border bg-card overflow-hidden">
            <div className="overflow-x-auto">
              <table className="w-full text-left text-xs">
                <thead className="border-b bg-muted/40 text-muted-foreground">
                  <tr>
                    <th className="p-3">Reference</th>
                    <th className="p-3">User</th>
                    <th className="p-3">Coins</th>
                    <th className="p-3">Amount</th>
                    <th className="p-3">Channel</th>
                    <th className="p-3">Receipt</th>
                    <th className="p-3">Status</th>
                    <th className="p-3 text-right">Actions</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {coinOrders
                    .filter((ord: any) => orderStatusFilter === 'all' || ord.status === orderStatusFilter)
                    .map((ord: any) => {
                      const isPendingOrProcessing = ord.status === 'pending' || ord.status === 'processing';
                      const proofUrl = ord.media_assets?.public_url || ord.media_assets?.storage_path;
                      return (
                        <tr key={ord.id} className="hover:bg-muted/10">
                          <td className="p-3 font-mono font-bold text-foreground">
                            {ord.payment_reference}
                            <span className="block text-[10px] text-muted-foreground font-normal">
                              {new Date(ord.created_at).toLocaleString()}
                            </span>
                          </td>
                          <td className="p-3">
                            <span className="font-semibold block">{ord.profiles?.display_name || 'User'}</span>
                            <span className="text-[10px] text-muted-foreground">{ord.profiles?.email || ord.user_id.slice(0, 8)}</span>
                          </td>
                          <td className="p-3 font-bold text-amber-600">
                            {Number(ord.total_coins).toLocaleString()} Coins
                          </td>
                          <td className="p-3 font-semibold">
                            ₦{Number(ord.price_amount).toLocaleString()}
                          </td>
                          <td className="p-3 capitalize text-muted-foreground">{ord.payment_channel}</td>
                          <td className="p-3">
                            {proofUrl ? (
                              <a
                                href={proofUrl}
                                target="_blank"
                                rel="noreferrer"
                                className="text-primary underline font-medium hover:text-primary/80 inline-flex items-center gap-1"
                              >
                                View Receipt ↗
                              </a>
                            ) : (
                              <span className="text-muted-foreground text-[11px]">No receipt yet</span>
                            )}
                          </td>
                          <td className="p-3">
                            <span className={`inline-flex items-center rounded-full border px-2 py-0.5 text-[10px] font-bold capitalize ${
                              ord.status === 'completed'
                                ? 'bg-emerald-500/10 text-emerald-600 border-emerald-500/20'
                                : ord.status === 'processing'
                                ? 'bg-blue-500/10 text-blue-600 border-blue-500/20'
                                : 'bg-amber-500/10 text-amber-600 border-amber-500/20'
                            }`}>
                              {ord.status}
                            </span>
                          </td>
                          <td className="p-3 text-right">
                            {isPendingOrProcessing ? (
                              <Button
                                size="sm"
                                className="h-7 text-xs bg-amber-600 hover:bg-amber-700 text-white font-bold"
                                onClick={() => {
                                  setVerifyingOrder(ord);
                                  setVerifiedAmount(String(ord.price_amount));
                                  setVerificationNotes('');
                                }}
                              >
                                Verify & Credit
                              </Button>
                            ) : (
                              <span className="text-[11px] text-muted-foreground font-mono">
                                Credited ✓
                              </span>
                            )}
                          </td>
                        </tr>
                      );
                    })}
                  {coinOrders.length === 0 && (
                    <tr>
                      <td colSpan={8} className="p-6 text-center text-muted-foreground">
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

      {/* LEDGER RECONCILIATION TAB */}
      {activeTab === 'reconciliation' && (
        <div className="space-y-6">
          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
            <div>
              <h2 className="font-bold text-lg">Double-Entry Ledger Integrity & Reconciliation</h2>
              <p className="text-xs text-muted-foreground">Perform automated mathematical auditing between user wallet balances and immutable ledger entries.</p>
            </div>
            <Button
              onClick={handleRunReconciliation}
              disabled={isReconciling}
              className="bg-primary hover:bg-primary/90 text-primary-foreground font-bold text-xs gap-1.5 shadow-sm"
            >
              <ShieldCheck className="h-4 w-4" />
              {isReconciling ? 'Auditing Ledger...' : 'Run Global Ledger Audit'}
            </Button>
          </div>

          {reconcileReport ? (
            <div className="space-y-4">
              <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
                <div className="rounded-xl border bg-card p-4">
                  <span className="text-xs text-muted-foreground">Total Wallets Audited</span>
                  <p className="font-display text-2xl font-bold mt-1 text-foreground">
                    {reconcileReport.total_wallets_audited}
                  </p>
                </div>
                <div className="rounded-xl border bg-card p-4">
                  <span className="text-xs text-muted-foreground">Balanced Wallets</span>
                  <p className="font-display text-2xl font-bold mt-1 text-emerald-600">
                    {reconcileReport.balanced_wallets_count}
                  </p>
                </div>
                <div className="rounded-xl border bg-card p-4">
                  <span className="text-xs text-muted-foreground">Mismatched Wallets</span>
                  <p className="font-display text-2xl font-bold mt-1 text-red-600">
                    {reconcileReport.mismatched_wallets_count}
                  </p>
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

              {!reconcileReport.has_discrepancies && (
                <div className="rounded-xl border border-emerald-500/30 bg-emerald-500/5 p-4 text-xs text-emerald-700 dark:text-emerald-300 flex items-center gap-2">
                  <CheckCircle2 className="h-5 w-5 text-emerald-600 shrink-0" />
                  <span>
                    <strong>Ledger Audit Passed:</strong> Every single wallet in Zitro Market has been proven to match its double-entry ledger credit and debit entries with 0 discrepancies.
                  </span>
                </div>
              )}
            </div>
          ) : (
            <div className="rounded-xl border bg-card p-8 text-center space-y-3">
              <ShieldCheck className="mx-auto h-12 w-12 text-primary/40 animate-pulse" />
              <h3 className="font-bold text-base">Ready to Reconcile All Platform Wallets</h3>
              <p className="text-xs text-muted-foreground max-w-md mx-auto">
                Clicking the button above executes the server-side audit procedure <code className="bg-muted px-1 py-0.5 rounded text-[11px]">admin_reconcile_all_wallets()</code> to mathematically recalculate balances from immutable ledger entries.
              </p>
              <Button onClick={handleRunReconciliation} disabled={isReconciling} className="mt-2 text-xs">
                {isReconciling ? 'Auditing Ledger...' : 'Run Global Ledger Audit Now'}
              </Button>
            </div>
          )}
        </div>
      )}

      {/* VERIFY ORDER MODAL */}
      {verifyingOrder && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
          <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
            <div className="flex items-center justify-between border-b pb-3">
              <div className="flex items-center gap-2">
                <Coins className="h-5 w-5 text-amber-500" />
                <h3 className="font-bold text-sm">Verify Coin Order Payment</h3>
              </div>
              <button onClick={() => setVerifyingOrder(null)} className="text-muted-foreground hover:text-foreground">
                <X className="h-5 w-5" />
              </button>
            </div>

            <div className="rounded-lg border bg-secondary/30 p-3 space-y-1.5 text-xs">
              <div className="flex justify-between">
                <span className="text-muted-foreground">Reference:</span>
                <span className="font-mono font-bold">{verifyingOrder.payment_reference}</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground">Coins to Credit:</span>
                <span className="font-bold text-amber-600">{Number(verifyingOrder.total_coins).toLocaleString()} Coins</span>
              </div>
              <div className="flex justify-between">
                <span className="text-muted-foreground">Order Amount:</span>
                <span className="font-bold">₦{Number(verifyingOrder.price_amount).toLocaleString()}</span>
              </div>
              {verifyingOrder.verification_notes && (
                <div className="flex justify-between border-t pt-1">
                  <span className="text-muted-foreground">Customer Narration:</span>
                  <span className="font-medium text-foreground">{verifyingOrder.verification_notes}</span>
                </div>
              )}
            </div>

            <div className="space-y-3">
              <div>
                <Label className="text-xs">Verified Amount ({verifyingOrder.currency_code})</Label>
                <Input
                  type="number"
                  value={verifiedAmount}
                  onChange={(e) => setVerifiedAmount(e.target.value)}
                  className="mt-1 font-mono text-xs"
                />
              </div>
              <div>
                <Label className="text-xs">Admin Verification Notes</Label>
                <Input
                  placeholder="e.g. Bank transfer verified on Zenith Bank portal"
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
                disabled={isVerifying}
                onClick={handleVerifyOrder}
                className="bg-amber-600 hover:bg-amber-700 text-white font-bold"
              >
                {isVerifying ? 'Verifying & Crediting...' : 'Confirm & Credit Coins'}
              </Button>
            </div>
          </div>
        </div>
      )}

      {/* MANUAL ADJUSTMENT MODAL */}
      {showAdjustModal && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4">
          <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-xl space-y-4">
            <div className="flex items-center justify-between border-b pb-3">
              <div className="flex items-center gap-2">
                <Shield className="h-5 w-5 text-amber-500" />
                <h3 className="font-bold text-sm">Administrative Wallet Adjustment</h3>
              </div>
              <button onClick={() => setShowAdjustModal(false)} className="text-muted-foreground hover:text-foreground">
                <X className="h-5 w-5" />
              </button>
            </div>

            {adjustError && (
              <div className="rounded-lg border border-red-500/20 bg-red-500/10 p-2 text-xs text-red-600">
                {adjustError}
              </div>
            )}
            {adjustMessage && (
              <div className="rounded-lg border border-emerald-500/20 bg-emerald-500/10 p-2 text-xs text-emerald-600">
                {adjustMessage}
              </div>
            )}

            <form onSubmit={handleExecuteAdjustment} className="space-y-3">
              <div>
                <Label className="text-xs">User ID (UUID)</Label>
                <Input
                  placeholder="Paste user UUID here"
                  value={adjUserId}
                  onChange={(e) => setAdjUserId(e.target.value)}
                  className="mt-1 font-mono text-xs"
                />
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <Label className="text-xs">Direction</Label>
                  <select
                    value={adjDirection}
                    onChange={(e) => setAdjDirection(e.target.value as any)}
                    className="mt-1 w-full rounded-md border bg-card px-3 py-2 text-xs"
                  >
                    <option value="credit">Credit (+) Coins</option>
                    <option value="debit">Debit (-) Coins</option>
                  </select>
                </div>
                <div>
                  <Label className="text-xs">Coin Amount</Label>
                  <Input
                    type="number"
                    placeholder="e.g. 50"
                    value={adjAmount}
                    onChange={(e) => setAdjAmount(e.target.value)}
                    className="mt-1"
                  />
                </div>
              </div>

              <div>
                <Label className="text-xs">Mandatory Reason (Required for Audit)</Label>
                <Input
                  placeholder="Why is this balance adjustment required?"
                  value={adjReason}
                  onChange={(e) => setAdjReason(e.target.value)}
                  className="mt-1"
                />
              </div>

              <div className="flex justify-end gap-2 pt-2 border-t">
                <Button type="button" variant="outline" size="sm" onClick={() => setShowAdjustModal(false)}>
                  Close
                </Button>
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
