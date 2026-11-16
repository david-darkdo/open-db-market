import { useState } from 'react';
import { createFileRoute } from '@tanstack/react-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  BadgeCheck,
  Briefcase,
  Check,
  CheckCircle2,
  Download,
  FileText,
  Landmark,
  Loader2,
  Plus,
  RefreshCw,
  Search,
  ShieldAlert,
  UserPlus,
  XCircle,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { pageHead } from '@/lib/seo';
import { AdminMarketerDetailDrawer } from '@/components/admin/AdminMarketerDetailDrawer';
import {
  adminAssignMarketer,
  adminCompleteMarketerPayout,
  adminFetchMarketerOverview,
  adminReviewMarketerEarning,
  adminReviewMarketerFraudFlag,
  adminReviewMarketerMilestone,
  adminReviewMarketerPaymentRequest,
  adminSearchAccountsForMarketer,
  adminVerifyAttributedBusiness,
  buildMarketersReportCsv,
  downloadCsvFile,
  EARNING_STATUS_META,
  formatMarketerMoney,
  MILESTONE_LABELS,
} from '@/lib/marketers';

export const Route = createFileRoute('/admin/marketers')({
  head: () =>
    pageHead(
      'Marketers & Acquisitions',
      'Executive Command Center for Zitro Market marketer contracts, milestones, cash payouts, and risk governance.',
      { noindex: true }
    ),
  component: AdminMarketersPage,
});

type AdminTab = 'directory' | 'milestones' | 'payouts' | 'fraud' | 'audit';

function AdminMarketersPage() {
  const qc = useQueryClient();
  const [tab, setTab] = useState<AdminTab>('directory');
  const [statusFilter, setStatusFilter] = useState('');
  const [dateFrom, setDateFrom] = useState('');
  const [dateTo, setDateTo] = useState('');
  const [directorySearch, setDirectorySearch] = useState('');
  const [selectedMarketerId, setSelectedMarketerId] = useState<string | null>(null);

  // Assign Marketer Panel state
  const [assignOpen, setAssignOpen] = useState(false);
  const [accountQuery, setAccountQuery] = useState('');
  const [chosenUserId, setChosenUserId] = useState('');
  const [customCode, setCustomCode] = useState('');
  const [assignCurrency, setAssignCurrency] = useState('NGN');
  const [assignM1, setAssignM1] = useState('');
  const [assignM2, setAssignM2] = useState('');
  const [assignM3, setAssignM3] = useState('');
  const [assignNotes, setAssignNotes] = useState('');

  // Payout reference inputs keyed by payment_request_id
  const [payoutRefs, setPayoutRefs] = useState<Record<string, string>>({});
  const [actionNotes, setActionNotes] = useState<Record<string, string>>({});

  const { data: overview, isLoading, error, refetch } = useQuery({
    queryKey: ['admin-marketers-overview', dateFrom, dateTo, statusFilter],
    queryFn: () =>
      adminFetchMarketerOverview({
        dateFrom: dateFrom ? new Date(dateFrom).toISOString() : null,
        dateTo: dateTo ? new Date(dateTo + 'T23:59:59Z').toISOString() : null,
        status: statusFilter || null,
      }),
  });

  const { data: accountHits } = useQuery({
    queryKey: ['admin-marketer-account-search', accountQuery],
    queryFn: () => adminSearchAccountsForMarketer(accountQuery, 15),
    enabled: assignOpen,
  });

  const refreshOverview = () => {
    void qc.invalidateQueries({ queryKey: ['admin-marketers-overview'] });
  };

  const assignMut = useMutation({
    mutationFn: () =>
      adminAssignMarketer({
        userId: chosenUserId,
        acquisitionCode: customCode.trim() || null,
        status: 'active',
        preferredCurrency: assignCurrency,
        notes: assignNotes.trim() || null,
        createInitialContract: true,
        contractDays: 30,
        verifiedRegAmount: assignM1.trim() === '' ? null : Number(assignM1),
        sixProductsAmount: assignM2.trim() === '' ? null : Number(assignM2),
        paidSubAmount: assignM3.trim() === '' ? null : Number(assignM3),
      }),
    onSuccess: (res) => {
      toast.success(`Marketer assigned cleanly (Code: ${res.acquisition_code})`);
      setAssignOpen(false);
      setChosenUserId('');
      setCustomCode('');
      setAssignM1('');
      setAssignM2('');
      setAssignM3('');
      setAssignNotes('');
      refreshOverview();
    },
    onError: (err: any) => toast.error(err?.message || 'Failed to assign marketer'),
  });

  const verifyBizMut = useMutation({
    mutationFn: (p: { baId: string; decision: 'approve' | 'reject' }) =>
      adminVerifyAttributedBusiness({
        businessAttributionId: p.baId,
        decision: p.decision,
        releaseAvailable: true,
      }),
    onSuccess: () => {
      toast.success('Business verification decision recorded');
      refreshOverview();
    },
    onError: (err: any) => toast.error(err?.message || 'Action failed'),
  });

  const milestoneMut = useMutation({
    mutationFn: (p: { milestoneId: string; decision: 'verify' | 'reject' | 'reverse' }) =>
      adminReviewMarketerMilestone({
        milestoneId: p.milestoneId,
        decision: p.decision,
        note: actionNotes[p.milestoneId] || undefined,
        releaseAvailable: true,
      }),
    onSuccess: () => {
      toast.success('Milestone review saved');
      refreshOverview();
    },
    onError: (err: any) => toast.error(err?.message || 'Milestone action failed'),
  });

  const earningMut = useMutation({
    mutationFn: (p: { earningId: string; decision: 'approve' | 'release_available' | 'reject' | 'reverse' }) =>
      adminReviewMarketerEarning({
        earningId: p.earningId,
        decision: p.decision,
        note: actionNotes[p.earningId] || undefined,
      }),
    onSuccess: () => {
      toast.success('Earning status updated');
      refreshOverview();
    },
    onError: (err: any) => toast.error(err?.message || 'Earning action failed'),
  });

  const reviewPayReqMut = useMutation({
    mutationFn: (p: { id: string; decision: 'under_review' | 'approve' | 'reject' }) =>
      adminReviewMarketerPaymentRequest({
        paymentRequestId: p.id,
        decision: p.decision,
        note: actionNotes[p.id] || undefined,
      }),
    onSuccess: () => {
      toast.success('Payout request updated');
      refreshOverview();
    },
    onError: (err: any) => toast.error(err?.message || 'Request review failed'),
  });

  const completePayoutMut = useMutation({
    mutationFn: (p: { id: string; ref: string }) =>
      adminCompleteMarketerPayout({
        paymentRequestId: p.id,
        paymentReference: p.ref,
        paymentMethod: 'bank_transfer',
        note: actionNotes[p.id] || undefined,
      }),
    onSuccess: () => {
      toast.success('Cash payout marked paid with permanent reference');
      refreshOverview();
    },
    onError: (err: any) => toast.error(err?.message || 'Could not complete payout'),
  });

  const fraudMut = useMutation({
    mutationFn: (p: { id: string; status: 'under_review' | 'cleared' | 'confirmed_fraud' | 'dismissed' }) =>
      adminReviewMarketerFraudFlag({
        flagId: p.id,
        status: p.status,
        note: actionNotes[p.id] || undefined,
      }),
    onSuccess: () => {
      toast.success('Risk signal status updated');
      refreshOverview();
    },
    onError: (err: any) => toast.error(err?.message || 'Risk review failed'),
  });

  if (isLoading) {
    return (
      <div className="flex items-center justify-center py-20 text-sm text-muted-foreground">
        <Loader2 className="mr-2 size-4 animate-spin" /> Loading Marketer Command Center…
      </div>
    );
  }

  if (error || !overview) {
    return (
      <div className="rounded-2xl border border-destructive/30 bg-destructive/10 p-6 text-sm text-destructive">
        <p className="font-bold">Unable to load Marketer Command Center</p>
        <p className="mt-1 text-xs">{(error as any)?.message}</p>
        <Button size="sm" variant="outline" className="mt-4" onClick={() => void refetch()}>
          Retry
        </Button>
      </div>
    );
  }

  const filteredMarketers = overview.marketers.filter((m) => {
    const q = directorySearch.trim().toLowerCase();
    if (!q) return true;
    return (
      (m.display_name || '').toLowerCase().includes(q) ||
      (m.email || '').toLowerCase().includes(q) ||
      m.acquisition_code.toLowerCase().includes(q)
    );
  });

  const k = overview.kpis;

  return (
    <div className="space-y-6">
      {/* Command Header */}
      <div className="flex flex-col gap-4 rounded-2xl border border-border bg-card p-5 lg:flex-row lg:items-center lg:justify-between">
        <div>
          <span className="inline-flex items-center gap-1.5 rounded-full bg-primary/10 px-3 py-0.5 text-[11px] font-bold uppercase text-primary">
            <Briefcase className="size-3.5" /> Executive Marketer Operations
          </span>
          <h1 className="mt-2 font-display text-2xl font-extrabold text-foreground">
            Marketers, 30-Day Contracts & Cash Payouts
          </h1>
          <p className="mt-1 text-xs text-muted-foreground">
            Assign marketers from existing user accounts, configure individual milestone compensation rules, verify businesses, approve cash settlements, and audit acquisition integrity.
          </p>
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <Button
            variant="outline"
            size="sm"
            onClick={() => {
              const csv = buildMarketersReportCsv(overview.marketers);
              downloadCsvFile(
                `zitro-marketers-${new Date().toISOString().slice(0, 10)}.csv`,
                csv
              );
              toast.success('Marketer performance CSV exported');
            }}
            className="gap-1.5"
          >
            <Download className="size-4" /> Export CSV
          </Button>
          <Button size="sm" onClick={() => setAssignOpen((v) => !v)} className="gap-1.5">
            <UserPlus className="size-4" /> Assign New Marketer
          </Button>
          <Button size="icon" variant="ghost" onClick={refreshOverview} aria-label="Refresh overview">
            <RefreshCw className="size-4" />
          </Button>
        </div>
      </div>

      {/* Assign Marketer Drawer/Panel */}
      {assignOpen && (
        <form
          onSubmit={(e) => {
            e.preventDefault();
            if (!chosenUserId) {
              toast.error('Select a Zitro account first');
              return;
            }
            assignMut.mutate();
          }}
          className="rounded-2xl border border-primary/30 bg-primary/5 p-5 space-y-4"
        >
          <div className="flex items-center justify-between">
            <h2 className="font-display text-base font-bold">
              Assign Existing Account as Official Marketer
            </h2>
            <Button type="button" variant="ghost" size="sm" onClick={() => setAssignOpen(false)}>
              Close
            </Button>
          </div>

          <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <div className="space-y-2">
              <Label className="text-xs font-semibold">1. Search Existing Zitro Account</Label>
              <Input
                value={accountQuery}
                onChange={(e) => setAccountQuery(e.target.value)}
                placeholder="Search by display name, email, or phone…"
              />
              <div className="max-h-48 overflow-y-auto rounded-xl border border-border bg-card divide-y divide-border text-xs">
                {(accountHits || []).length === 0 ? (
                  <p className="p-3 text-muted-foreground">Type to search user accounts…</p>
                ) : (
                  (accountHits || []).map((acc) => {
                    const already = !!acc.existing_marketer_id;
                    return (
                      <button
                        key={acc.user_id}
                        type="button"
                        disabled={already}
                        onClick={() => setChosenUserId(acc.user_id)}
                        className={`flex w-full items-center justify-between px-3 py-2 text-left transition-colors ${
                          chosenUserId === acc.user_id
                            ? 'bg-primary/10 font-bold'
                            : 'hover:bg-muted/50'
                        } disabled:opacity-50`}
                      >
                        <div className="min-w-0">
                          <p className="truncate font-semibold">{acc.display_name || 'Unnamed User'}</p>
                          <p className="truncate text-[11px] text-muted-foreground">{acc.email}</p>
                        </div>
                        {already ? (
                          <span className="rounded bg-muted px-2 py-0.5 text-[10px] font-bold">
                            {acc.existing_acquisition_code}
                          </span>
                        ) : chosenUserId === acc.user_id ? (
                          <Check className="size-4 text-primary" />
                        ) : null}
                      </button>
                    );
                  })
                )}
              </div>
            </div>

            <div className="space-y-3">
              <Label className="text-xs font-semibold">
                2. Configure Initial 30-Day Contract & Milestone Rates (leave blank = unset/zero)
              </Label>
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <Label className="text-[11px]">Custom Code (optional)</Label>
                  <Input
                    value={customCode}
                    onChange={(e) => setCustomCode(e.target.value.toUpperCase())}
                    placeholder="Auto e.g. MKT-8A9B2C"
                    className="font-mono uppercase"
                  />
                </div>
                <div>
                  <Label className="text-[11px]">Currency</Label>
                  <select
                    value={assignCurrency}
                    onChange={(e) => setAssignCurrency(e.target.value)}
                    className="w-full rounded-md border border-input bg-background px-2.5 py-2 text-xs"
                  >
                    {['NGN', 'USD', 'GBP', 'EUR', 'GHS', 'KES', 'CNY'].map((c) => (
                      <option key={c} value={c}>{c}</option>
                    ))}
                  </select>
                </div>
              </div>
              <div className="grid grid-cols-3 gap-2">
                <div>
                  <Label className="text-[11px]">M1 Verified Reg</Label>
                  <Input value={assignM1} onChange={(e) => setAssignM1(e.target.value)} type="number" step="0.01" placeholder="Unset" />
                </div>
                <div>
                  <Label className="text-[11px]">M2 6 Products</Label>
                  <Input value={assignM2} onChange={(e) => setAssignM2(e.target.value)} type="number" step="0.01" placeholder="Unset" />
                </div>
                <div>
                  <Label className="text-[11px]">M3 Paid Plan</Label>
                  <Input value={assignM3} onChange={(e) => setAssignM3(e.target.value)} type="number" step="0.01" placeholder="Unset" />
                </div>
              </div>
              <Input
                value={assignNotes}
                onChange={(e) => setAssignNotes(e.target.value)}
                placeholder="Internal assignment notes / region…"
                className="text-xs"
              />
              <Button type="submit" disabled={!chosenUserId || assignMut.isPending} className="w-full">
                {assignMut.isPending ? 'Assigning…' : 'Assign Marketer & Activate 30-Day Contract'}
              </Button>
            </div>
          </div>
        </form>
      )}

      {/* Executive KPI Summary Grid + Date Filter */}
      <div className="space-y-3">
        <div className="flex flex-wrap items-center gap-3 rounded-xl border border-border bg-card px-4 py-2.5 text-xs">
          <span className="font-bold text-muted-foreground">Reporting Window:</span>
          <input
            type="date"
            aria-label="Date from"
            value={dateFrom}
            onChange={(e) => setDateFrom(e.target.value)}
            className="rounded border border-input bg-background px-2 py-1"
          />
          <span>to</span>
          <input
            type="date"
            aria-label="Date to"
            value={dateTo}
            onChange={(e) => setDateTo(e.target.value)}
            className="rounded border border-input bg-background px-2 py-1"
          />
          <select
            aria-label="Filter marketer status"
            value={statusFilter}
            onChange={(e) => setStatusFilter(e.target.value)}
            className="rounded border border-input bg-background px-2.5 py-1"
          >
            <option value="">All Marketer Statuses</option>
            <option value="active">Active</option>
            <option value="pending">Pending</option>
            <option value="suspended">Suspended</option>
            <option value="terminated">Terminated</option>
          </select>
          {(dateFrom || dateTo || statusFilter) && (
            <button
              type="button"
              onClick={() => {
                setDateFrom('');
                setDateTo('');
                setStatusFilter('');
              }}
              className="font-semibold text-primary hover:underline"
            >
              Reset
            </button>
          )}
        </div>

        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4 lg:grid-cols-6">
          <StatTile label="Active Marketers" value={`${k.active_marketers} / ${k.total_marketers}`} />
          <StatTile label="Active Contracts" value={String(k.active_contracts)} sub={`${k.expired_contracts} expired`} />
          <StatTile label="Attributed Businesses" value={String(k.attributed_businesses)} />
          <StatTile label="Verified / 6-Prod / Paid" value={`${k.verified_businesses} / ${k.six_products_achieved} / ${k.paid_subscriptions_attributed}`} />
          <StatTile label="Pending Earnings / Payouts" value={`${k.pending_earnings_count} / ${k.pending_payout_requests}`} />
          <StatTile label="Open Risk Flags" value={String(k.open_fraud_flags)} danger={k.open_fraud_flags > 0} />
        </div>

        {overview.currency_totals.length > 0 && (
          <div className="flex flex-wrap gap-3">
            {overview.currency_totals.map((ct) => (
              <div
                key={ct.currency_code}
                className="flex flex-wrap items-center gap-4 rounded-xl border border-border bg-card px-4 py-2 text-xs"
              >
                <span className="font-extrabold text-foreground">{ct.currency_code} Ledger:</span>
                <span>Pending Approval: <strong>{formatMarketerMoney(ct.pending_approval_amount, ct.currency_code)}</strong></span>
                <span className="text-emerald-700">Payable Obligation: <strong>{formatMarketerMoney(ct.payable_amount, ct.currency_code)}</strong></span>
                <span className="text-green-700">Settled Paid: <strong>{formatMarketerMoney(ct.total_paid_amount, ct.currency_code)}</strong></span>
              </div>
            ))}
          </div>
        )}
      </div>

      {/* Command Center Tabs */}
      <div className="flex flex-wrap gap-2 border-b border-border pb-3">
        {(
          [
            ['directory', `Marketers (${overview.marketers.length})`],
            ['milestones', `Milestone & Earning Queue (${overview.milestone_and_earning_queue.length})`],
            ['payouts', `Payout Queue (${overview.payment_requests.length})`],
            ['fraud', `Private Risk Queue (${overview.fraud_flags.length})`],
            ['audit', `Audit Trail (${overview.audit_logs.length})`],
          ] as Array<[AdminTab, string]>
        ).map(([key, label]) => (
          <button
            key={key}
            type="button"
            onClick={() => setTab(key)}
            className={`rounded-xl px-4 py-2 text-xs font-bold transition-colors sm:text-sm ${
              tab === key
                ? 'bg-primary text-primary-foreground shadow-sm'
                : 'bg-card text-muted-foreground hover:bg-muted hover:text-foreground'
            }`}
          >
            {label}
          </button>
        ))}
      </div>

      {/* TAB 1: DIRECTORY */}
      {tab === 'directory' && (
        <div className="space-y-4">
          <div className="relative max-w-sm">
            <Search className="pointer-events-none absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
            <Input
              value={directorySearch}
              onChange={(e) => setDirectorySearch(e.target.value)}
              placeholder="Filter marketers by name, email, or code…"
              className="pl-9"
            />
          </div>

          {filteredMarketers.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-border bg-card p-10 text-center text-sm text-muted-foreground">
              No marketers match your filters. Click <strong>Assign New Marketer</strong> above to onboard one.
            </div>
          ) : (
            <div className="overflow-x-auto rounded-2xl border border-border bg-card">
              <table className="w-full text-left text-xs">
                <thead className="border-b border-border bg-muted/40 text-[11px] uppercase tracking-wider text-muted-foreground">
                  <tr>
                    <th className="px-4 py-3">Marketer</th>
                    <th className="px-4 py-3">Status & Code</th>
                    <th className="px-4 py-3">30-Day Contract</th>
                    <th className="px-4 py-3">Funnel (Acq/Ver/6P/Sub)</th>
                    <th className="px-4 py-3">Earned / Unpaid</th>
                    <th className="px-4 py-3">Flags</th>
                    <th className="px-4 py-3 text-right">Actions</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border">
                  {filteredMarketers.map((m) => (
                    <tr key={m.id} className="hover:bg-muted/20">
                      <td className="px-4 py-3">
                        <p className="font-bold text-foreground">{m.display_name || 'Marketer'}</p>
                        <p className="text-[11px] text-muted-foreground">{m.email}</p>
                      </td>
                      <td className="px-4 py-3">
                        <span className="rounded-full bg-muted px-2 py-0.5 text-[10px] font-bold uppercase">
                          {m.status}
                        </span>
                        <p className="mt-1 font-mono text-[11px] font-bold">{m.acquisition_code}</p>
                      </td>
                      <td className="px-4 py-3">
                        {m.current_period_number ? (
                          <div>
                            <span className="font-semibold">Period #{m.current_period_number}</span>{' '}
                            <span className="uppercase text-muted-foreground">({m.current_contract_status})</span>
                            <p className="text-[10px] text-muted-foreground">
                              Ends {m.current_contract_ends_at ? new Date(m.current_contract_ends_at).toLocaleDateString() : '—'}
                            </p>
                          </div>
                        ) : (
                          <span className="text-muted-foreground">No contract</span>
                        )}
                      </td>
                      <td className="px-4 py-3 font-mono font-semibold">
                        {m.total_businesses} / {m.verified_businesses} / {m.six_products_count} / {m.paid_subs_count}
                      </td>
                      <td className="px-4 py-3">
                        <p className="font-bold text-primary">
                          {formatMarketerMoney(m.total_earned, m.preferred_currency)}
                        </p>
                        <p className="text-[10px] text-muted-foreground">
                          Unpaid: {formatMarketerMoney(m.unpaid_obligation, m.preferred_currency)}
                        </p>
                      </td>
                      <td className="px-4 py-3">
                        {m.open_flags_count > 0 ? (
                          <span className="inline-flex items-center gap-1 rounded-full bg-rose-100 px-2 py-0.5 text-[10px] font-bold text-rose-800">
                            <ShieldAlert className="size-3" /> {m.open_flags_count}
                          </span>
                        ) : (
                          <span className="text-muted-foreground">0</span>
                        )}
                      </td>
                      <td className="px-4 py-3 text-right">
                        <Button size="sm" variant="outline" onClick={() => setSelectedMarketerId(m.id)}>
                          Manage
                        </Button>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </div>
      )}

      {/* TAB 2: MILESTONE & EARNING QUEUE */}
      {tab === 'milestones' && (
        <div className="space-y-3">
          {overview.milestone_and_earning_queue.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-border bg-card p-10 text-center text-sm text-muted-foreground">
              All attributed business milestones and earnings are verified and up to date.
            </div>
          ) : (
            overview.milestone_and_earning_queue.map((q) => {
              const eMeta = q.earning_status ? EARNING_STATUS_META[q.earning_status] : null;
              return (
                <div
                  key={q.milestone_id}
                  className="flex flex-col gap-3 rounded-2xl border border-border bg-card p-4 lg:flex-row lg:items-center lg:justify-between"
                >
                  <div className="space-y-1 text-xs">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="font-bold text-sm text-foreground">{q.business_name}</span>
                      <span className="rounded-full bg-muted px-2 py-0.5 text-[10px] font-bold">
                        {MILESTONE_LABELS[q.milestone_type]} ({q.progress_count}/{q.threshold_count})
                      </span>
                      <span className="rounded bg-blue-50 px-2 py-0.5 text-[10px] font-bold text-blue-700">
                        MS: {q.status.replace(/_/g, ' ')}
                      </span>
                      {eMeta && (
                        <span className={`rounded-full px-2 py-0.5 text-[10px] font-bold ${eMeta.tone}`}>
                          Earning: {formatMarketerMoney(q.earning_amount, q.earning_currency_code || 'NGN')} ({eMeta.label})
                        </span>
                      )}
                    </div>
                    <p className="text-muted-foreground">
                      Marketer: <strong>{q.marketer_name}</strong> ({q.acquisition_code}) • Seller Verified: {q.seller_is_verified ? 'Yes' : 'No'}
                    </p>
                  </div>

                  <div className="flex flex-wrap items-center gap-2">
                    <Input
                      value={actionNotes[q.earning_id || q.milestone_id] || ''}
                      onChange={(e) =>
                        setActionNotes((prev) => ({
                          ...prev,
                          [q.earning_id || q.milestone_id]: e.target.value,
                        }))
                      }
                      placeholder="Review note (optional)"
                      className="h-8 w-44 text-xs"
                    />
                    {q.milestone_type === 'verified_registration' && !q.seller_is_verified && (
                      <Button
                        size="sm"
                        onClick={() => verifyBizMut.mutate({ baId: q.business_attribution_id, decision: 'approve' })}
                        disabled={verifyBizMut.isPending}
                        className="gap-1"
                      >
                        <BadgeCheck className="size-3.5" /> Verify Business
                      </Button>
                    )}
                    {q.earning_id ? (
                      <>
                        <Button
                          size="sm"
                          onClick={() => earningMut.mutate({ earningId: q.earning_id!, decision: 'release_available' })}
                          disabled={earningMut.isPending}
                        >
                          Approve & Release Available
                        </Button>
                        <Button
                          size="sm"
                          variant="destructive"
                          onClick={() => earningMut.mutate({ earningId: q.earning_id!, decision: 'reject' })}
                          disabled={earningMut.isPending}
                        >
                          Reject
                        </Button>
                      </>
                    ) : (
                      <Button
                        size="sm"
                        variant="outline"
                        onClick={() => milestoneMut.mutate({ milestoneId: q.milestone_id, decision: 'verify' })}
                        disabled={milestoneMut.isPending}
                      >
                        Verify Milestone
                      </Button>
                    )}
                  </div>
                </div>
              );
            })
          )}
        </div>
      )}

      {/* TAB 3: PAYOUT QUEUE */}
      {tab === 'payouts' && (
        <div className="space-y-3">
          {overview.payment_requests.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-border bg-card p-10 text-center text-sm text-muted-foreground">
              No marketer cash payout requests submitted yet.
            </div>
          ) : (
            overview.payment_requests.map((pr) => {
              const dest = pr.payout_destination_snapshot || {};
              return (
                <div
                  key={pr.id}
                  className="rounded-2xl border border-border bg-card p-4 space-y-3"
                >
                  <div className="flex flex-wrap items-start justify-between gap-3">
                    <div>
                      <div className="flex flex-wrap items-center gap-2">
                        <Landmark className="size-4 text-primary" />
                        <span className="font-bold text-foreground">
                          {pr.marketer_name} ({pr.acquisition_code})
                        </span>
                        <span className="rounded-full bg-primary/10 px-2.5 py-0.5 text-xs font-extrabold text-primary">
                          {formatMarketerMoney(pr.amount, pr.currency_code)}
                        </span>
                        <span className="rounded-full bg-muted px-2 py-0.5 text-[10px] font-bold uppercase">
                          {pr.status.replace(/_/g, ' ')}
                        </span>
                      </div>
                      <p className="mt-1 text-xs text-muted-foreground">
                        Destination: {dest.payout_method || 'bank'} • {dest.bank_name} • {dest.account_name} ({dest.account_number})
                      </p>
                      {pr.marketer_note && (
                        <p className="mt-1 text-xs text-muted-foreground">Note: {pr.marketer_note}</p>
                      )}
                      {pr.payment_reference && (
                        <p className="mt-1 font-mono text-xs font-bold text-green-700">
                          Paid Ref: {pr.payment_reference} ({pr.payout_completed_at ? new Date(pr.payout_completed_at).toLocaleString() : ''})
                        </p>
                      )}
                    </div>

                    {pr.status !== 'paid' && pr.status !== 'rejected' && (
                      <div className="flex flex-wrap items-center gap-2">
                        <Input
                          value={payoutRefs[pr.id] || ''}
                          onChange={(e) => setPayoutRefs((p) => ({ ...p, [pr.id]: e.target.value }))}
                          placeholder="Bank payment reference #"
                          className="h-8 w-44 font-mono text-xs"
                        />
                        {pr.status === 'requested' && (
                          <Button
                            size="sm"
                            variant="outline"
                            onClick={() => reviewPayReqMut.mutate({ id: pr.id, decision: 'approve' })}
                            disabled={reviewPayReqMut.isPending}
                          >
                            Approve
                          </Button>
                        )}
                        <Button
                          size="sm"
                          onClick={() => {
                            const ref = (payoutRefs[pr.id] || '').trim();
                            if (!ref) {
                              toast.error('Enter the bank payment reference first');
                              return;
                            }
                            completePayoutMut.mutate({ id: pr.id, ref });
                          }}
                          disabled={completePayoutMut.isPending}
                        >
                          <CheckCircle2 className="mr-1 size-3.5" /> Mark Paid
                        </Button>
                        <Button
                          size="sm"
                          variant="destructive"
                          onClick={() => reviewPayReqMut.mutate({ id: pr.id, decision: 'reject' })}
                          disabled={reviewPayReqMut.isPending}
                        >
                          <XCircle className="mr-1 size-3.5" /> Reject
                        </Button>
                      </div>
                    )}
                  </div>
                </div>
              );
            })
          )}
        </div>
      )}

      {/* TAB 4: PRIVATE RISK & FRAUD QUEUE */}
      {tab === 'fraud' && (
        <div className="space-y-3">
          <div className="flex items-center gap-2 rounded-xl border border-rose-500/30 bg-rose-500/10 px-4 py-2.5 text-xs font-semibold text-rose-800 dark:text-rose-200">
            <AlertTriangle className="size-4 shrink-0" />
            Private Admin Governance Queue: Marketers and sellers never see internal risk diagnostics unless explicitly actioned.
          </div>

          {overview.fraud_flags.length === 0 ? (
            <div className="rounded-2xl border border-dashed border-border bg-card p-10 text-center text-sm text-muted-foreground">
              Zero marketer acquisition fraud flags recorded.
            </div>
          ) : (
            overview.fraud_flags.map((ff) => (
              <div key={ff.id} className="rounded-2xl border border-border bg-card p-4 space-y-2">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="rounded bg-rose-100 px-2 py-0.5 text-[11px] font-extrabold uppercase text-rose-800">
                      {ff.severity}
                    </span>
                    <span className="font-bold text-foreground">
                      {ff.flag_type.replace(/_/g, ' ')}
                    </span>
                    <span className="rounded-full bg-muted px-2 py-0.5 text-[10px] font-bold uppercase">
                      {ff.status.replace(/_/g, ' ')}
                    </span>
                  </div>
                  <span className="text-xs text-muted-foreground">
                    {new Date(ff.created_at).toLocaleString()}
                  </span>
                </div>
                <p className="text-xs text-muted-foreground">
                  Marketer: <strong>{ff.marketer_name || 'N/A'}</strong> ({ff.acquisition_code || '—'}) • Business: <strong>{ff.business_name}</strong>
                </p>
                <pre className="overflow-x-auto rounded-lg bg-muted/50 p-2 font-mono text-[11px] text-muted-foreground">
                  {JSON.stringify(ff.evidence)}
                </pre>
                <div className="flex flex-wrap items-center gap-2 pt-1">
                  <Input
                    value={actionNotes[ff.id] || ''}
                    onChange={(e) => setActionNotes((p) => ({ ...p, [ff.id]: e.target.value }))}
                    placeholder="Resolution / investigation note…"
                    className="h-8 max-w-xs text-xs"
                  />
                  <Button
                    size="sm"
                    variant="outline"
                    onClick={() => fraudMut.mutate({ id: ff.id, status: 'cleared' })}
                    disabled={fraudMut.isPending}
                  >
                    Clear Flag
                  </Button>
                  <Button
                    size="sm"
                    variant="destructive"
                    onClick={() => fraudMut.mutate({ id: ff.id, status: 'confirmed_fraud' })}
                    disabled={fraudMut.isPending}
                  >
                    Confirm Fraud & Reverse Unpaid
                  </Button>
                  <Button
                    size="sm"
                    variant="ghost"
                    onClick={() => fraudMut.mutate({ id: ff.id, status: 'dismissed' })}
                    disabled={fraudMut.isPending}
                  >
                    Dismiss
                  </Button>
                </div>
              </div>
            ))
          )}
        </div>
      )}

      {/* TAB 5: AUDIT TRAIL */}
      {tab === 'audit' && (
        <div className="overflow-x-auto rounded-2xl border border-border bg-card">
          <table className="w-full text-left text-xs">
            <thead className="border-b border-border bg-muted/40 text-[11px] uppercase text-muted-foreground">
              <tr>
                <th className="px-4 py-3">Timestamp</th>
                <th className="px-4 py-3">Actor</th>
                <th className="px-4 py-3">Action</th>
                <th className="px-4 py-3">Marketer</th>
                <th className="px-4 py-3">Details</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-border">
              {overview.audit_logs.map((log) => (
                <tr key={log.id}>
                  <td className="px-4 py-2.5 text-muted-foreground">
                    {new Date(log.created_at).toLocaleString()}
                  </td>
                  <td className="px-4 py-2.5 font-medium">
                    {log.actor_name || log.actor_role} ({log.actor_role})
                  </td>
                  <td className="px-4 py-2.5 font-mono font-semibold text-foreground">
                    <FileText className="mr-1 inline size-3.5 text-primary" />
                    {log.action}
                  </td>
                  <td className="px-4 py-2.5 font-mono">{log.marketer_code || '—'}</td>
                  <td className="px-4 py-2.5 font-mono text-[11px] text-muted-foreground">
                    {JSON.stringify(log.details)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <AdminMarketerDetailDrawer
        marketerId={selectedMarketerId}
        onClose={() => setSelectedMarketerId(null)}
        onChanged={refreshOverview}
      />
    </div>
  );
}

function StatTile({ label, value, sub, danger }: { label: string; value: string; sub?: string; danger?: boolean }) {
  return (
    <div className={`rounded-2xl border p-3.5 ${danger ? 'border-rose-500/40 bg-rose-500/5' : 'border-border bg-card'}`}>
      <p className="text-[11px] font-semibold text-muted-foreground">{label}</p>
      <p className={`mt-1 font-display text-xl font-extrabold ${danger ? 'text-rose-700' : 'text-foreground'}`}>
        {value}
      </p>
      {sub && <p className="text-[10px] text-muted-foreground">{sub}</p>}
    </div>
  );
}
