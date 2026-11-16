import { useEffect, useState } from 'react';
import { createFileRoute, Link } from '@tanstack/react-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  ArrowUpRight,
  BadgeCheck,
  Briefcase,
  Building2,
  CalendarClock,
  Check,
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Coins,
  Copy,
  CreditCard,
  DollarSign,
  ExternalLink,
  Landmark,
  Loader2,
  Package,
  RefreshCw,
  Search,
  ShieldAlert,
  TrendingUp,
  Users,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { useAuth } from '@/lib/auth';
import { pageHead } from '@/lib/seo';
import { MarketerBusinessDetailModal } from '@/components/marketer/MarketerBusinessDetailModal';
import {
  buildMarketerAcquisitionLink,
  EARNING_STATUS_META,
  fetchMyMarketerBusinesses,
  fetchMyMarketerDashboard,
  formatMarketerMoney,
  MILESTONE_LABELS,
  requestMarketerPayout,
  STAGE_META,
  updateMyMarketerPayoutDetails,
  useMyMarketerAccess,
  type MarketerBusinessStage,
} from '@/lib/marketers';

export const Route = createFileRoute('/marketer')({
  head: () =>
    pageHead(
      'Marketer Partner Portal',
      'Track attributed businesses, 30-day contract performance, milestones, and cash payouts.',
      { noindex: true }
    ),
  component: MarketerDashboardPage,
});

type MarketerTab = 'overview' | 'businesses' | 'earnings' | 'contract';

function MarketerDashboardPage() {
  const { user, loading: authLoading } = useAuth();
  const qc = useQueryClient();
  const {
    data: access,
    isLoading: accessLoading,
    refetch: refetchAccess,
  } = useMyMarketerAccess(!!user?.id);

  const [tab, setTab] = useState<MarketerTab>('overview');
  const [selectedContractId, setSelectedContractId] = useState<string | null>(null);
  const [copiedKey, setCopiedKey] = useState<'link' | 'code' | null>(null);
  const [selectedBusinessId, setSelectedBusinessId] = useState<string | null>(null);

  // CRM filters & pagination
  const [search, setSearch] = useState('');
  const [stageFilter, setStageFilter] = useState('');
  const [verificationFilter, setVerificationFilter] = useState('');
  const [milestoneFilter, setMilestoneFilter] = useState('');
  const [subscriptionFilter, setSubscriptionFilter] = useState('');
  const [crmScope, setCrmScope] = useState<'contract' | 'all'>('contract');
  const [sortBy, setSortBy] = useState('newest');
  const [page, setPage] = useState(1);

  // Payout form state
  const [payoutMethod, setPayoutMethod] = useState<'bank_transfer' | 'mobile_money' | 'other'>('bank_transfer');
  const [bankName, setBankName] = useState('');
  const [accountName, setAccountName] = useState('');
  const [accountNumber, setAccountNumber] = useState('');
  const [preferredCurrency, setPreferredCurrency] = useState('NGN');
  const [payoutNote, setPayoutNote] = useState('');

  const {
    data: dashboard,
    isLoading: dashLoading,
    error: dashError,
    refetch: refetchDashboard,
  } = useQuery({
    queryKey: ['marketer-dashboard', user?.id, selectedContractId],
    queryFn: () => fetchMyMarketerDashboard(selectedContractId),
    enabled: !!user?.id && !!access?.is_marketer,
  });

  useEffect(() => {
    if (dashboard?.profile) {
      setPayoutMethod(dashboard.profile.payout_method || 'bank_transfer');
      setBankName(dashboard.profile.payout_bank_name || '');
      setAccountName(dashboard.profile.payout_account_name || '');
      setAccountNumber(dashboard.profile.payout_account_number || '');
      setPreferredCurrency(dashboard.profile.preferred_currency || 'NGN');
    }
  }, [dashboard?.profile]);

  const effectiveContractScopeId =
    crmScope === 'contract'
      ? selectedContractId || dashboard?.selected_contract?.id || null
      : null;

  const { data: crmData, isLoading: crmLoading } = useQuery({
    queryKey: [
      'marketer-crm-businesses',
      user?.id,
      search,
      stageFilter,
      verificationFilter,
      milestoneFilter,
      subscriptionFilter,
      effectiveContractScopeId,
      sortBy,
      page,
    ],
    queryFn: () =>
      fetchMyMarketerBusinesses({
        search: search.trim() || undefined,
        stage: stageFilter || undefined,
        verificationStatus: verificationFilter || undefined,
        milestoneStatus: milestoneFilter || undefined,
        subscriptionStatus: subscriptionFilter || undefined,
        contractId: effectiveContractScopeId,
        sort: sortBy,
        page,
        pageSize: 15,
      }),
    enabled: !!user?.id && !!access?.is_marketer,
  });

  const savePayoutMut = useMutation({
    mutationFn: () =>
      updateMyMarketerPayoutDetails({
        payoutMethod,
        bankName,
        accountName,
        accountNumber,
        preferredCurrency,
      }),
    onSuccess: () => {
      toast.success('Payout destination saved');
      void qc.invalidateQueries({ queryKey: ['marketer-dashboard'] });
    },
    onError: (err: any) =>
      toast.error(err?.message || 'Could not update payout destination'),
  });

  const requestPayoutMut = useMutation({
    mutationFn: (currencyCode?: string) =>
      requestMarketerPayout({
        currencyCode: currencyCode || null,
        marketerNote: payoutNote.trim() || null,
      }),
    onSuccess: (res) => {
      toast.success(
        `Payout request submitted for ${formatMarketerMoney(res.amount, res.currency_code)}`
      );
      setPayoutNote('');
      void qc.invalidateQueries({ queryKey: ['marketer-dashboard'] });
    },
    onError: (err: any) =>
      toast.error(err?.message || 'Could not submit payout request'),
  });

  function copyValue(text: string, which: 'link' | 'code') {
    navigator.clipboard.writeText(text).then(() => {
      setCopiedKey(which);
      toast.success(which === 'link' ? 'Acquisition link copied' : 'Code copied');
      setTimeout(() => setCopiedKey(null), 1800);
    });
  }

  if (authLoading || accessLoading) {
    return (
      <main className="mx-auto flex min-h-[60vh] max-w-5xl items-center justify-center px-4 py-16 text-sm text-muted-foreground">
        <Loader2 className="mr-2 size-4 animate-spin" /> Loading Marketer Partner Portal…
      </main>
    );
  }

  if (!user) {
    return (
      <main className="mx-auto w-full max-w-md px-5 py-20 text-center">
        <div className="mx-auto grid size-14 place-items-center rounded-full bg-primary/10 text-primary">
          <Briefcase className="size-7" />
        </div>
        <h1 className="mt-4 font-display text-2xl font-bold">Zitro Marketer Portal</h1>
        <p className="mt-2 text-sm text-muted-foreground">
          Sign in with your assigned Zitro Market account to access your marketer CRM, contracts, and payout tools.
        </p>
        <Button asChild className="mt-6">
          <Link to="/auth" search={{ redirect: '/marketer' }}>Sign in to continue</Link>
        </Button>
      </main>
    );
  }

  if (!access?.is_marketer) {
    return (
      <main className="mx-auto w-full max-w-lg px-5 py-20 text-center">
        <div className="mx-auto grid size-14 place-items-center rounded-full bg-amber-500/10 text-amber-600">
          <ShieldAlert className="size-7" />
        </div>
        <h1 className="mt-4 font-display text-2xl font-bold">Marketer Access Required</h1>
        <p className="mt-2 text-sm text-muted-foreground">
          Official marketer portals are enabled only after an administrator assigns marketer status and sets your contract on your Zitro Market account.
        </p>
        <div className="mt-6 flex flex-wrap justify-center gap-3">
          <Button variant="outline" onClick={() => void refetchAccess()}>
            Check Again
          </Button>
          <Button asChild>
            <Link to="/profile">Back to Profile</Link>
          </Button>
        </div>
      </main>
    );
  }

  if (dashLoading || !dashboard) {
    return (
      <main className="mx-auto flex min-h-[60vh] max-w-6xl items-center justify-center px-4 py-16 text-sm text-muted-foreground">
        {dashError ? (
          <div className="max-w-md rounded-xl border border-destructive/30 bg-destructive/10 p-5 text-center text-destructive">
            <p className="font-semibold">Unable to load marketer dashboard</p>
            <p className="mt-1 text-xs">{(dashError as any)?.message}</p>
            <Button variant="outline" size="sm" className="mt-4" onClick={() => void refetchDashboard()}>
              Retry
            </Button>
          </div>
        ) : (
          <>
            <Loader2 className="mr-2 size-4 animate-spin" /> Loading Marketer CRM & Financial Ledger…
          </>
        )}
      </main>
    );
  }

  const profile = dashboard.profile;
  const currentContract = dashboard.selected_contract;
  const acqLink = buildMarketerAcquisitionLink(profile.acquisition_code);

  const daysRemaining = currentContract
    ? Math.max(
        0,
        Math.ceil(
          (new Date(currentContract.ends_at).getTime() - Date.now()) /
            (1000 * 60 * 60 * 24)
        )
      )
    : 0;

  const contractBadge = !currentContract
    ? { label: 'No Active Contract', cls: 'bg-slate-100 text-slate-700' }
    : currentContract.status === 'active'
    ? {
        label: `Active • Period #${currentContract.period_number} (${daysRemaining}d left)`,
        cls: 'bg-emerald-100 text-emerald-800',
      }
    : currentContract.status === 'expired'
    ? {
        label: `Contract Expired • Period #${currentContract.period_number}`,
        cls: 'bg-amber-100 text-amber-800',
      }
    : {
        label: `${currentContract.status.toUpperCase()} • Period #${currentContract.period_number}`,
        cls: 'bg-rose-100 text-rose-800',
      };

  const totalPages = Math.max(1, Math.ceil((crmData?.total || 0) / 15));

  return (
    <main className="mx-auto max-w-7xl px-4 py-6 sm:px-6 lg:py-8">
      {/* Header + Contract Period Banner */}
      <div className="rounded-2xl border border-border bg-card p-5 shadow-sm">
        <div className="flex flex-col gap-4 lg:flex-row lg:items-start lg:justify-between">
          <div>
            <div className="flex flex-wrap items-center gap-2">
              <span className="inline-flex items-center gap-1.5 rounded-full bg-primary/10 px-3 py-1 text-xs font-bold text-primary">
                <Briefcase className="size-3.5" /> Zitro Partner Marketer
              </span>
              <span
                className={`rounded-full px-2.5 py-0.5 text-xs font-bold uppercase ${
                  profile.status === 'active'
                    ? 'bg-emerald-100 text-emerald-800'
                    : profile.status === 'pending'
                    ? 'bg-amber-100 text-amber-800'
                    : 'bg-rose-100 text-rose-800'
                }`}
              >
                {profile.status}
              </span>
              <span className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${contractBadge.cls}`}>
                {contractBadge.label}
              </span>
            </div>

            <h1 className="mt-2.5 font-display text-2xl font-extrabold text-foreground sm:text-3xl">
              {profile.display_name || 'Marketer Partner'} — Acquisition CRM
            </h1>
            <p className="mt-1 text-xs text-muted-foreground">
              Acquire verified businesses using your unique partner link. Cash earnings accrue cleanly per configured contract milestone — completely separate from Zitro Coins.
            </p>
          </div>

          <div className="flex flex-col gap-2 sm:min-w-[320px]">
            <div className="flex items-center justify-between gap-2 rounded-xl border border-border bg-background/80 px-3.5 py-2">
              <div className="min-w-0">
                <p className="text-[10px] font-bold uppercase tracking-wider text-muted-foreground">
                  Acquisition Code
                </p>
                <p className="font-mono text-sm font-extrabold text-foreground">
                  {profile.acquisition_code}
                </p>
              </div>
              <Button
                size="sm"
                variant="outline"
                onClick={() => copyValue(profile.acquisition_code, 'code')}
                className="gap-1.5"
              >
                {copiedKey === 'code' ? <Check className="size-3.5" /> : <Copy className="size-3.5" />}
                Copy Code
              </Button>
            </div>

            <div className="flex items-center justify-between gap-2 rounded-xl border border-primary/20 bg-primary/5 px-3.5 py-2">
              <div className="min-w-0">
                <p className="text-[10px] font-bold uppercase tracking-wider text-primary">
                  Shareable Onboarding Link
                </p>
                <p className="truncate font-mono text-xs text-foreground">{acqLink}</p>
              </div>
              <Button
                size="sm"
                onClick={() => copyValue(acqLink, 'link')}
                className="shrink-0 gap-1.5"
              >
                {copiedKey === 'link' ? <Check className="size-3.5" /> : <Copy className="size-3.5" />}
                Copy Link
              </Button>
            </div>
          </div>
        </div>

        {/* Account suspension or expired contract alert */}
        {(profile.status !== 'active' || currentContract?.status === 'expired') && (
          <div className="mt-4 flex items-start gap-2.5 rounded-xl border border-amber-500/30 bg-amber-500/10 px-4 py-3 text-xs text-amber-900 dark:text-amber-200">
            <AlertTriangle className="mt-0.5 size-4 shrink-0" />
            <div>
              {profile.status !== 'active' ? (
                <p>
                  <strong>Marketer status is {profile.status.toUpperCase()}.</strong>{' '}
                  {profile.suspension_reason || 'New milestone earnings and payout requests are paused until reactivated by an administrator.'}
                </p>
              ) : (
                <p>
                  <strong>Contract Period #{currentContract?.period_number} has expired.</strong>{' '}
                  Previously earned balances remain intact in your ledger. Contact an administrator to renew your 30-day contract period for new milestones.
                </p>
              )}
            </div>
          </div>
        )}

        {/* Active Compensation Rules Strip (zero hardcoded values) */}
        <div className="mt-4 flex flex-wrap items-center justify-between gap-3 border-t border-border pt-4">
          <div className="flex flex-wrap items-center gap-2 text-xs">
            <span className="font-bold text-muted-foreground">Configured Period Rates:</span>
            {(['verified_registration', 'six_published_products', 'paid_subscription'] as const).map(
              (mKey) => {
                const rule = dashboard.compensation_rules.find((r) => r.milestone_type === mKey);
                const configured = rule && rule.is_enabled && rule.amount !== null && rule.amount > 0;
                return (
                  <span
                    key={mKey}
                    className={`rounded-lg border px-2.5 py-1 font-medium ${
                      configured
                        ? 'border-emerald-500/30 bg-emerald-500/5 text-foreground'
                        : 'border-dashed border-border bg-muted/40 text-muted-foreground'
                    }`}
                  >
                    {MILESTONE_LABELS[mKey]}:{' '}
                    <strong className="font-bold">
                      {configured
                        ? formatMarketerMoney(rule!.amount, rule!.currency_code)
                        : 'Not Configured'}
                    </strong>
                  </span>
                );
              }
            )}
          </div>

          {dashboard.contracts.length > 0 && (
            <div className="flex items-center gap-2 text-xs">
              <label htmlFor="contract-select" className="font-semibold text-muted-foreground">
                Contract Period:
              </label>
              <select
                id="contract-select"
                value={selectedContractId || currentContract?.id || ''}
                onChange={(e) => setSelectedContractId(e.target.value || null)}
                className="rounded-lg border border-border bg-background px-2.5 py-1.5 text-xs font-medium"
              >
                {dashboard.contracts.map((c) => (
                  <option key={c.id} value={c.id}>
                    Period #{c.period_number} ({c.status}) • {new Date(c.starts_at).toLocaleDateString()} – {new Date(c.ends_at).toLocaleDateString()}
                  </option>
                ))}
              </select>
              <Button
                variant="ghost"
                size="icon"
                onClick={() => void refetchDashboard()}
                aria-label="Refresh marketer dashboard"
              >
                <RefreshCw className="size-4" />
              </Button>
            </div>
          )}
        </div>
      </div>

      {/* Navigation Tabs */}
      <div className="mt-5 flex flex-wrap gap-2 border-b border-border pb-3">
        {(
          [
            ['overview', 'Overview & Funnel'],
            ['businesses', `My Businesses (${dashboard.summary.lifetime_businesses})`],
            ['earnings', 'Cash Earnings & Payouts'],
            ['contract', `My Contracts (${dashboard.contracts.length})`],
          ] as Array<[MarketerTab, string]>
        ).map(([key, label]) => (
          <button
            key={key}
            type="button"
            onClick={() => setTab(key)}
            className={`rounded-xl px-4 py-2 text-sm font-semibold transition-colors ${
              tab === key
                ? 'bg-primary text-primary-foreground shadow-sm'
                : 'bg-card text-muted-foreground hover:bg-muted hover:text-foreground'
            }`}
          >
            {label}
          </button>
        ))}
      </div>

      {/* TAB 1: OVERVIEW */}
      {tab === 'overview' && (
        <div className="mt-6 space-y-6">
          {/* Performance Funnel KPIs */}
          <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-6">
            <KpiCard
              icon={<ArrowUpRight className="size-4 text-sky-600" />}
              label="Link Visits"
              value={dashboard.summary.link_visits.toLocaleString()}
              hint="Selected contract window"
            />
            <KpiCard
              icon={<Users className="size-4 text-primary" />}
              label="Businesses Acquired"
              value={dashboard.summary.total_businesses.toLocaleString()}
              hint={`Lifetime: ${dashboard.summary.lifetime_businesses}`}
            />
            <KpiCard
              icon={<BadgeCheck className="size-4 text-emerald-600" />}
              label="M1 Verified"
              value={dashboard.summary.verified_businesses.toLocaleString()}
              hint="Trusted verification"
            />
            <KpiCard
              icon={<Package className="size-4 text-blue-600" />}
              label="M2 6 Products"
              value={dashboard.summary.six_products_completed.toLocaleString()}
              hint="Published with media"
            />
            <KpiCard
              icon={<CreditCard className="size-4 text-violet-600" />}
              label="M3 Paid Plan"
              value={dashboard.summary.paid_subscriptions.toLocaleString()}
              hint="Confirmed paid subs"
            />
            <KpiCard
              icon={<CheckCircle2 className="size-4 text-emerald-700" />}
              label="Fully Onboarded"
              value={dashboard.summary.fully_onboarded_businesses.toLocaleString()}
              hint="All 3 milestones done"
            />
          </div>

          {/* Financial Summary by Currency */}
          <div className="rounded-2xl border border-border bg-card p-5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 className="font-display text-lg font-bold">Cash Compensation Summary</h2>
              <Button size="sm" variant="outline" onClick={() => setTab('earnings')}>
                Manage Payouts <ChevronRight className="ml-1 size-4" />
              </Button>
            </div>
            {dashboard.earnings_by_currency.length === 0 ? (
              <p className="mt-3 text-sm text-muted-foreground">
                No cash earnings recorded yet. As your attributed businesses complete verified milestones under active configured rates, balances appear here.
              </p>
            ) : (
              <div className="mt-4 space-y-4">
                {dashboard.earnings_by_currency.map((bal) => (
                  <div
                    key={bal.currency_code}
                    className="grid grid-cols-2 gap-3 rounded-xl border border-border bg-background/50 p-4 sm:grid-cols-5"
                  >
                    <div>
                      <p className="text-[11px] font-semibold uppercase text-muted-foreground">
                        Period Earned ({bal.currency_code})
                      </p>
                      <p className="mt-1 text-lg font-extrabold text-foreground">
                        {formatMarketerMoney(bal.period_total_earned, bal.currency_code)}
                      </p>
                    </div>
                    <div>
                      <p className="text-[11px] font-semibold uppercase text-muted-foreground">
                        Pending Verification
                      </p>
                      <p className="mt-1 text-lg font-bold text-amber-600">
                        {formatMarketerMoney(bal.pending_earnings, bal.currency_code)}
                      </p>
                    </div>
                    <div>
                      <p className="text-[11px] font-semibold uppercase text-muted-foreground">
                        Available to Withdraw
                      </p>
                      <p className="mt-1 text-lg font-extrabold text-emerald-600">
                        {formatMarketerMoney(bal.available_for_payout, bal.currency_code)}
                      </p>
                    </div>
                    <div>
                      <p className="text-[11px] font-semibold uppercase text-muted-foreground">
                        Requested
                      </p>
                      <p className="mt-1 text-lg font-bold text-violet-600">
                        {formatMarketerMoney(bal.requested_earnings, bal.currency_code)}
                      </p>
                    </div>
                    <div>
                      <p className="text-[11px] font-semibold uppercase text-muted-foreground">
                        Total Paid Cash
                      </p>
                      <p className="mt-1 text-lg font-bold text-green-700">
                        {formatMarketerMoney(bal.paid_out, bal.currency_code)}
                      </p>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </div>

          {/* Quick Preview of Latest Attributed Businesses */}
          <div className="rounded-2xl border border-border bg-card p-5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 className="font-display text-lg font-bold">Recent Attributed Businesses</h2>
              <Button size="sm" onClick={() => setTab('businesses')}>
                Open Full CRM Pipeline
              </Button>
            </div>
            <div className="mt-3 space-y-2">
              {(crmData?.items || []).slice(0, 5).map((biz) => {
                const st = STAGE_META[biz.onboarding_stage as MarketerBusinessStage] || STAGE_META.attributed;
                return (
                  <button
                    key={biz.business_attribution_id}
                    type="button"
                    onClick={() => setSelectedBusinessId(biz.business_attribution_id)}
                    className="flex w-full flex-wrap items-center justify-between gap-3 rounded-xl border border-border bg-background/50 px-4 py-3 text-left hover:border-primary/40"
                  >
                    <div className="min-w-0">
                      <p className="font-semibold text-foreground">{biz.business_name}</p>
                      <p className="text-xs text-muted-foreground">
                        Products: {biz.qualifying_products_count}/6 •{' '}
                        {biz.is_verified ? 'Verified' : 'Unverified'} •{' '}
                        {biz.has_active_paid_subscription ? 'Paid Plan Active' : 'Starter/Free'}
                      </p>
                    </div>
                    <span className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${st.tone}`}>
                      {st.label}
                    </span>
                  </button>
                );
              })}
              {crmData && crmData.items.length === 0 && (
                <p className="py-6 text-center text-sm text-muted-foreground">
                  No businesses attributed yet. Share your acquisition link to start onboarding merchants.
                </p>
              )}
            </div>
          </div>
        </div>
      )}

      {/* TAB 2: MY BUSINESSES CRM */}
      {tab === 'businesses' && (
        <div className="mt-6 space-y-4">
          {/* CRM Search & Filter Toolbar */}
          <div className="rounded-2xl border border-border bg-card p-4">
            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-6">
              <div className="relative lg:col-span-2">
                <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
                <Input
                  value={search}
                  onChange={(e) => {
                    setSearch(e.target.value);
                    setPage(1);
                  }}
                  placeholder="Search business, owner, slug…"
                  className="pl-9"
                />
              </div>

              <select
                aria-label="Filter onboarding stage"
                value={stageFilter}
                onChange={(e) => {
                  setStageFilter(e.target.value);
                  setPage(1);
                }}
                className="rounded-md border border-input bg-background px-3 py-2 text-xs font-medium"
              >
                <option value="">All Pipeline Stages</option>
                {Object.entries(STAGE_META).map(([k, v]) => (
                  <option key={k} value={k}>
                    {v.label}
                  </option>
                ))}
              </select>

              <select
                aria-label="Filter verification"
                value={verificationFilter}
                onChange={(e) => {
                  setVerificationFilter(e.target.value);
                  setPage(1);
                }}
                className="rounded-md border border-input bg-background px-3 py-2 text-xs font-medium"
              >
                <option value="">All Verification</option>
                <option value="verified">Verified</option>
                <option value="unverified">Unverified</option>
                <option value="pending">Verification Pending</option>
                <option value="rejected">Rejected</option>
              </select>

              <select
                aria-label="Filter subscription status"
                value={subscriptionFilter}
                onChange={(e) => {
                  setSubscriptionFilter(e.target.value);
                  setPage(1);
                }}
                className="rounded-md border border-input bg-background px-3 py-2 text-xs font-medium"
              >
                <option value="">All Subscriptions</option>
                <option value="paid">Confirmed Paid Plan</option>
                <option value="pending">Pending Payment</option>
                <option value="free">Starter / Free</option>
              </select>

              <select
                aria-label="Sort businesses"
                value={sortBy}
                onChange={(e) => {
                  setSortBy(e.target.value);
                  setPage(1);
                }}
                className="rounded-md border border-input bg-background px-3 py-2 text-xs font-medium"
              >
                <option value="newest">Newest Attributed</option>
                <option value="oldest">Oldest Attributed</option>
                <option value="highest_progress">Highest Progress</option>
                <option value="highest_earnings">Highest Earnings</option>
                <option value="recent_activity">Recent Activity</option>
              </select>
            </div>

            <div className="mt-3 flex flex-wrap items-center justify-between gap-2 text-xs">
              <div className="flex flex-wrap items-center gap-2">
                <select
                  aria-label="Filter product milestone"
                  value={milestoneFilter}
                  onChange={(e) => {
                    setMilestoneFilter(e.target.value);
                    setPage(1);
                  }}
                  className="rounded-md border border-input bg-background px-2.5 py-1.5 text-xs font-medium"
                >
                  <option value="">All Milestone States</option>
                  <option value="needs_products">Needs More Products (&lt;6)</option>
                  <option value="six_products_done">6+ Products Completed</option>
                  <option value="all_verified">All 3 Milestones Verified</option>
                </select>

                <button
                  type="button"
                  onClick={() => {
                    setCrmScope((s) => (s === 'contract' ? 'all' : 'contract'));
                    setPage(1);
                  }}
                  className={`rounded-md border px-2.5 py-1.5 font-semibold ${
                    crmScope === 'all'
                      ? 'border-primary bg-primary/10 text-primary'
                      : 'border-border text-muted-foreground'
                  }`}
                >
                  Scope: {crmScope === 'contract' ? 'Selected Contract Period' : 'All Periods'}
                </button>
              </div>
              <span className="text-muted-foreground">
                Showing {crmData?.items.length ?? 0} of {crmData?.total ?? 0} businesses
              </span>
            </div>
          </div>

          {crmLoading ? (
            <div className="flex items-center justify-center py-12 text-sm text-muted-foreground">
              <Loader2 className="mr-2 size-4 animate-spin" /> Loading CRM pipeline…
            </div>
          ) : !crmData || crmData.items.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-border bg-card p-10 text-center">
              <Building2 className="mx-auto size-8 text-muted-foreground" />
              <p className="mt-2 font-semibold text-foreground">No matching businesses</p>
              <p className="mt-1 text-xs text-muted-foreground">
                Try clearing filters or share your acquisition link (`?mkt={profile.acquisition_code}`) with prospective sellers.
              </p>
            </div>
          ) : (
            <>
              {/* Desktop CRM Table */}
              <div className="hidden overflow-x-auto rounded-2xl border border-border bg-card md:block">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-border bg-muted/40 text-[11px] uppercase tracking-wider text-muted-foreground">
                    <tr>
                      <th className="px-4 py-3">Business & Owner</th>
                      <th className="px-4 py-3">Pipeline Stage</th>
                      <th className="px-4 py-3">M1 Verified</th>
                      <th className="px-4 py-3">M2 Products</th>
                      <th className="px-4 py-3">M3 Paid Plan</th>
                      <th className="px-4 py-3">Earned</th>
                      <th className="px-4 py-3 text-right">CRM</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border">
                    {crmData.items.map((biz) => {
                      const stage = STAGE_META[biz.onboarding_stage] || STAGE_META.attributed;
                      return (
                        <tr key={biz.business_attribution_id} className="hover:bg-muted/20">
                          <td className="px-4 py-3">
                            <p className="font-bold text-foreground">{biz.business_name}</p>
                            <p className="text-[11px] text-muted-foreground">
                              {biz.owner_name || 'Owner'} {biz.contact_masked ? `• ${biz.contact_masked}` : ''}
                            </p>
                            <p className="text-[10px] text-muted-foreground">
                              {biz.seller_mode.toUpperCase()} • {new Date(biz.attributed_at).toLocaleDateString()}
                            </p>
                          </td>
                          <td className="px-4 py-3">
                            <span className={`inline-block rounded-full px-2.5 py-0.5 text-[11px] font-bold ${stage.tone}`}>
                              {stage.label}
                            </span>
                          </td>
                          <td className="px-4 py-3 font-medium">
                            {biz.is_verified ? (
                              <span className="text-emerald-700 font-bold">Verified</span>
                            ) : (
                              <span className="text-amber-700">{biz.latest_verification_state || 'Pending'}</span>
                            )}
                          </td>
                          <td className="px-4 py-3 font-semibold">
                            {biz.qualifying_products_count} / 6
                          </td>
                          <td className="px-4 py-3">
                            {biz.has_active_paid_subscription ? (
                              <span className="font-bold text-violet-700">{biz.current_plan_name || 'Paid Active'}</span>
                            ) : biz.has_pending_subscription_payment ? (
                              <span className="font-semibold text-amber-700">Payment Pending</span>
                            ) : (
                              <span className="text-muted-foreground">{biz.current_plan_name || 'Starter'}</span>
                            )}
                          </td>
                          <td className="px-4 py-3 font-bold text-primary">
                            {formatMarketerMoney(biz.total_earning_amount, biz.earning_currency_code)}
                          </td>
                          <td className="px-4 py-3 text-right">
                            <Button
                              size="sm"
                              variant="outline"
                              onClick={() => setSelectedBusinessId(biz.business_attribution_id)}
                            >
                              Details
                            </Button>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>

              {/* Mobile CRM Cards */}
              <div className="space-y-3 md:hidden">
                {crmData.items.map((biz) => {
                  const stage = STAGE_META[biz.onboarding_stage] || STAGE_META.attributed;
                  return (
                    <div
                      key={biz.business_attribution_id}
                      className="rounded-2xl border border-border bg-card p-4 space-y-2.5"
                    >
                      <div className="flex items-start justify-between gap-2">
                        <div>
                          <p className="font-bold text-foreground">{biz.business_name}</p>
                          <p className="text-xs text-muted-foreground">
                            {biz.owner_name || 'Owner'} {biz.contact_masked ? `• ${biz.contact_masked}` : ''}
                          </p>
                        </div>
                        <span className={`rounded-full px-2.5 py-0.5 text-[11px] font-bold ${stage.tone}`}>
                          {stage.label}
                        </span>
                      </div>

                      <div className="grid grid-cols-3 gap-2 rounded-xl bg-muted/40 p-2.5 text-center text-[11px]">
                        <div>
                          <p className="text-muted-foreground">Verified</p>
                          <p className="font-bold">{biz.is_verified ? 'Yes' : 'No'}</p>
                        </div>
                        <div>
                          <p className="text-muted-foreground">Products</p>
                          <p className="font-bold">{biz.qualifying_products_count}/6</p>
                        </div>
                        <div>
                          <p className="text-muted-foreground">Plan</p>
                          <p className="font-bold">
                            {biz.has_active_paid_subscription ? 'Paid' : 'Free'}
                          </p>
                        </div>
                      </div>

                      <div className="flex items-center justify-between pt-1">
                        <span className="text-xs font-bold text-primary">
                          Earned: {formatMarketerMoney(biz.total_earning_amount, biz.earning_currency_code)}
                        </span>
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => setSelectedBusinessId(biz.business_attribution_id)}
                        >
                          View Details
                        </Button>
                      </div>
                    </div>
                  );
                })}
              </div>

              {/* Pagination */}
              {totalPages > 1 && (
                <div className="flex items-center justify-between rounded-xl border border-border bg-card px-4 py-2.5 text-xs">
                  <Button
                    size="sm"
                    variant="outline"
                    disabled={page <= 1}
                    onClick={() => setPage((p) => Math.max(1, p - 1))}
                  >
                    <ChevronLeft className="mr-1 size-3.5" /> Previous
                  </Button>
                  <span className="font-semibold">
                    Page {page} of {totalPages}
                  </span>
                  <Button
                    size="sm"
                    variant="outline"
                    disabled={page >= totalPages}
                    onClick={() => setPage((p) => Math.min(totalPages, p + 1))}
                  >
                    Next <ChevronRight className="ml-1 size-3.5" />
                  </Button>
                </div>
              )}
            </>
          )}
        </div>
      )}

      {/* TAB 3: CASH EARNINGS & PAYOUT REQUESTS */}
      {tab === 'earnings' && (
        <div className="mt-6 space-y-6">
          <div className="grid grid-cols-1 gap-5 lg:grid-cols-2">
            {/* Payout Request Card */}
            <div className="rounded-2xl border border-border bg-card p-5 space-y-4">
              <div className="flex items-center gap-2">
                <DollarSign className="size-5 text-emerald-600" />
                <h2 className="font-display text-lg font-bold">Request Cash Payout</h2>
              </div>
              <p className="text-xs text-muted-foreground">
                Request settlement for verified, available cash earnings. Marketer cash payouts settle directly to your saved bank or payment account and never convert into Zitro Coins.
              </p>

              <div className="space-y-2">
                {dashboard.earnings_by_currency.filter((c) => c.available_for_payout > 0).length === 0 ? (
                  <div className="rounded-xl border border-dashed border-border p-4 text-xs text-muted-foreground">
                    No available cash balance ready for payout yet. Earnings move to <strong>Available</strong> after admin milestone verification.
                  </div>
                ) : (
                  dashboard.earnings_by_currency
                    .filter((c) => c.available_for_payout > 0)
                    .map((bal) => (
                      <div
                        key={bal.currency_code}
                        className="flex flex-wrap items-center justify-between gap-3 rounded-xl border border-emerald-500/30 bg-emerald-500/5 p-3.5"
                      >
                        <div>
                          <p className="text-[11px] font-bold uppercase text-emerald-800">
                            Available Balance ({bal.currency_code})
                          </p>
                          <p className="text-xl font-extrabold text-emerald-700">
                            {formatMarketerMoney(bal.available_for_payout, bal.currency_code)}
                          </p>
                        </div>
                        <Button
                          disabled={profile.status !== 'active' || requestPayoutMut.isPending}
                          onClick={() => requestPayoutMut.mutate(bal.currency_code)}
                        >
                          {requestPayoutMut.isPending ? 'Submitting…' : `Request ${bal.currency_code} Payout`}
                        </Button>
                      </div>
                    ))
                )}
              </div>

              <div>
                <Label htmlFor="payout-note" className="text-xs">Optional Note for Finance Team</Label>
                <Input
                  id="payout-note"
                  value={payoutNote}
                  onChange={(e) => setPayoutNote(e.target.value)}
                  placeholder="e.g. Monthly commission settlement"
                  className="mt-1"
                />
              </div>
            </div>

            {/* Payout Destination Settings */}
            <form
              onSubmit={(e) => {
                e.preventDefault();
                savePayoutMut.mutate();
              }}
              className="rounded-2xl border border-border bg-card p-5 space-y-3"
            >
              <div className="flex items-center gap-2">
                <Landmark className="size-5 text-primary" />
                <h2 className="font-display text-lg font-bold">Payout Bank / Account Destination</h2>
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <Label htmlFor="pmethod" className="text-xs">Method</Label>
                  <select
                    id="pmethod"
                    value={payoutMethod}
                    onChange={(e) => setPayoutMethod(e.target.value as any)}
                    className="mt-1 w-full rounded-md border border-input bg-background px-3 py-2 text-sm"
                  >
                    <option value="bank_transfer">Bank Transfer</option>
                    <option value="mobile_money">Mobile Money</option>
                    <option value="other">Other Cash Channel</option>
                  </select>
                </div>
                <div>
                  <Label htmlFor="pcurr" className="text-xs">Preferred Currency</Label>
                  <select
                    id="pcurr"
                    value={preferredCurrency}
                    onChange={(e) => setPreferredCurrency(e.target.value)}
                    className="mt-1 w-full rounded-md border border-input bg-background px-3 py-2 text-sm"
                  >
                    {['NGN', 'USD', 'GBP', 'EUR', 'GHS', 'KES', 'CNY'].map((c) => (
                      <option key={c} value={c}>{c}</option>
                    ))}
                  </select>
                </div>
              </div>

              <div>
                <Label htmlFor="pbank" className="text-xs">Bank / Provider Name</Label>
                <Input
                  id="pbank"
                  required
                  value={bankName}
                  onChange={(e) => setBankName(e.target.value)}
                  placeholder="e.g. GTBank / Access Bank / Moniepoint"
                  className="mt-1"
                />
              </div>

              <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
                <div>
                  <Label htmlFor="pacctname" className="text-xs">Account Holder Name</Label>
                  <Input
                    id="pacctname"
                    required
                    value={accountName}
                    onChange={(e) => setAccountName(e.target.value)}
                    placeholder="Legal beneficiary name"
                    className="mt-1"
                  />
                </div>
                <div>
                  <Label htmlFor="pacctnum" className="text-xs">Account / Wallet Number</Label>
                  <Input
                    id="pacctnum"
                    required
                    value={accountNumber}
                    onChange={(e) => setAccountNumber(e.target.value)}
                    placeholder="0123456789"
                    className="mt-1 font-mono"
                  />
                </div>
              </div>

              <Button type="submit" variant="outline" disabled={savePayoutMut.isPending} className="w-full">
                {savePayoutMut.isPending ? 'Saving…' : 'Save Payout Destination'}
              </Button>
            </form>
          </div>

          {/* Payout Requests & Completed Payouts */}
          <div className="rounded-2xl border border-border bg-card p-5">
            <h3 className="font-display text-base font-bold">Payout Request & Settlement History</h3>
            {dashboard.payment_requests.length === 0 ? (
              <p className="mt-3 text-xs text-muted-foreground">No payout requests submitted yet.</p>
            ) : (
              <div className="mt-3 overflow-x-auto">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-border text-[11px] uppercase text-muted-foreground">
                    <tr>
                      <th className="py-2 pr-4">Date</th>
                      <th className="py-2 pr-4">Amount</th>
                      <th className="py-2 pr-4">Earnings</th>
                      <th className="py-2 pr-4">Status</th>
                      <th className="py-2 pr-4">Payment Reference</th>
                      <th className="py-2">Admin Note</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border">
                    {dashboard.payment_requests.map((pr) => (
                      <tr key={pr.id}>
                        <td className="py-2.5 pr-4">{new Date(pr.created_at).toLocaleDateString()}</td>
                        <td className="py-2.5 pr-4 font-bold">{formatMarketerMoney(pr.amount, pr.currency_code)}</td>
                        <td className="py-2.5 pr-4">{pr.earning_count || 0} milestone(s)</td>
                        <td className="py-2.5 pr-4">
                          <span className="rounded-full bg-muted px-2 py-0.5 text-[11px] font-bold uppercase">
                            {pr.status.replace(/_/g, ' ')}
                          </span>
                        </td>
                        <td className="py-2.5 pr-4 font-mono">{pr.payout_reference || '—'}</td>
                        <td className="py-2.5 text-muted-foreground">{pr.admin_note || pr.marketer_note || '—'}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          {/* Detailed Earnings Ledger */}
          <div className="rounded-2xl border border-border bg-card p-5">
            <h3 className="font-display text-base font-bold">Milestone Cash Earnings Ledger</h3>
            {dashboard.earnings.length === 0 ? (
              <p className="mt-3 text-xs text-muted-foreground">No earning rows recorded yet.</p>
            ) : (
              <div className="mt-3 overflow-x-auto">
                <table className="w-full text-left text-xs">
                  <thead className="border-b border-border text-[11px] uppercase text-muted-foreground">
                    <tr>
                      <th className="py-2 pr-4">Business</th>
                      <th className="py-2 pr-4">Milestone</th>
                      <th className="py-2 pr-4">Snapshot Amount</th>
                      <th className="py-2 pr-4">Status</th>
                      <th className="py-2">Recorded</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-border">
                    {dashboard.earnings.map((e) => {
                      const meta = EARNING_STATUS_META[e.status] || {
                        label: e.status,
                        tone: 'bg-slate-100 text-slate-700',
                      };
                      return (
                        <tr key={e.id}>
                          <td className="py-2.5 pr-4 font-semibold">{e.business_name}</td>
                          <td className="py-2.5 pr-4">{MILESTONE_LABELS[e.milestone_type]}</td>
                          <td className="py-2.5 pr-4 font-bold">{formatMarketerMoney(e.amount, e.currency_code)}</td>
                          <td className="py-2.5 pr-4">
                            <span className={`rounded-full px-2 py-0.5 text-[11px] font-bold ${meta.tone}`}>
                              {meta.label}
                            </span>
                          </td>
                          <td className="py-2.5 text-muted-foreground">
                            {new Date(e.created_at).toLocaleDateString()}
                            {e.rejection_reason || e.reversal_reason
                              ? ` • ${e.rejection_reason || e.reversal_reason}`
                              : ''}
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </div>
      )}

      {/* TAB 4: 30-DAY CONTRACTS & HISTORY */}
      {tab === 'contract' && (
        <div className="mt-6 space-y-4">
          {dashboard.contracts.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-border bg-card p-10 text-center text-sm text-muted-foreground">
              No contract periods issued yet. Ask an administrator to configure your 30-day marketer contract.
            </div>
          ) : (
            dashboard.contracts.map((c) => (
              <div
                key={c.id}
                className={`rounded-2xl border bg-card p-5 ${
                  c.id === currentContract?.id ? 'border-primary/40 ring-1 ring-primary/20' : 'border-border'
                }`}
              >
                <div className="flex flex-wrap items-start justify-between gap-3">
                  <div>
                    <div className="flex items-center gap-2">
                      <CalendarClock className="size-4 text-primary" />
                      <h3 className="font-display text-base font-bold">
                        Contract Period #{c.period_number}
                      </h3>
                      <span className="rounded-full bg-muted px-2.5 py-0.5 text-[11px] font-bold uppercase">
                        {c.status}
                      </span>
                    </div>
                    <p className="mt-1 text-xs text-muted-foreground">
                      {new Date(c.starts_at).toLocaleString()} → {new Date(c.ends_at).toLocaleString()}
                      {c.notes ? ` • ${c.notes}` : ''}
                    </p>
                  </div>

                  <div className="flex items-center gap-4 text-xs">
                    <div>
                      <span className="text-muted-foreground">Businesses:</span>{' '}
                      <strong>{c.acquired_count ?? 0}</strong>
                    </div>
                    <div>
                      <span className="text-muted-foreground">Period Earned:</span>{' '}
                      <strong className="text-primary">
                        {formatMarketerMoney(c.total_earned ?? 0, c.currency_code)}
                      </strong>
                    </div>
                    <Button
                      size="sm"
                      variant={c.id === selectedContractId ? 'default' : 'outline'}
                      onClick={() => {
                        setSelectedContractId(c.id);
                        setTab('overview');
                      }}
                    >
                      Inspect Period
                    </Button>
                  </div>
                </div>

                {c.rules && c.rules.length > 0 && (
                  <div className="mt-3 flex flex-wrap gap-2 border-t border-border pt-3 text-xs">
                    {c.rules.map((r) => (
                      <span
                        key={r.milestone_type}
                        className="rounded-lg border border-border bg-background/50 px-2.5 py-1"
                      >
                        {MILESTONE_LABELS[r.milestone_type]}:{' '}
                        <strong>
                          {r.is_enabled && r.amount != null
                            ? formatMarketerMoney(r.amount, r.currency_code)
                            : 'Not Configured'}
                        </strong>
                      </span>
                    ))}
                  </div>
                )}
              </div>
            ))
          )}
        </div>
      )}

      <MarketerBusinessDetailModal
        businessAttributionId={selectedBusinessId}
        onClose={() => setSelectedBusinessId(null)}
      />
    </main>
  );
}

function KpiCard({
  icon,
  label,
  value,
  hint,
}: {
  icon: React.ReactNode;
  label: string;
  value: string;
  hint: string;
}) {
  return (
    <div className="rounded-2xl border border-border bg-card p-4">
      <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
        <span>{label}</span>
        {icon}
      </div>
      <p className="mt-2 font-display text-2xl font-extrabold text-foreground">{value}</p>
      <p className="mt-0.5 text-[11px] text-muted-foreground">{hint}</p>
    </div>
  );
}
