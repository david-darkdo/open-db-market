import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { CheckCircle2, Clock, Coins, ExternalLink, Filter, Search, ShieldAlert, XCircle } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { AdminHeader } from '@/components/AdminUI';
import {
  adminApproveSubmissionFn,
  adminGetPaymentSubmissionsFn,
  adminRejectSubmissionFn,
  adminGetPaymentAutoApprovalConfigFn,
  adminSavePaymentAutoApprovalConfigFn,
} from '@/lib/subscription.functions';
import { Label } from '@/components/ui/label';
import { Settings, Sparkles, Zap, ShieldCheck } from 'lucide-react';
import { formatMoney, publicMediaUrl } from '@/lib/format';
import { pageHead } from '@/lib/seo';
import { adminFetchCoinOverview } from '@/lib/coins';

export const Route = createFileRoute('/admin/payments')({
  head: () => pageHead('Payment Submissions', 'Review and reconcile seller subscription payments.', { noindex: true }),
  component: PaymentsPage,
});

function formatDurationLabel(totalSeconds: number): string {
  if (totalSeconds < 60) return `${totalSeconds} ${totalSeconds === 1 ? 'second' : 'seconds'}`;
  const h = Math.floor(totalSeconds / 3600);
  const m = Math.floor((totalSeconds % 3600) / 60);
  const s = totalSeconds % 60;
  const parts: string[] = [];
  if (h > 0) parts.push(`${h} ${h === 1 ? 'hour' : 'hours'}`);
  if (m > 0) parts.push(`${m} ${m === 1 ? 'minute' : 'minutes'}`);
  if (s > 0) parts.push(`${s} ${s === 1 ? 'second' : 'seconds'}`);
  return parts.join(', ');
}

function PaymentsPage() {
  const qc = useQueryClient();
  const [statusFilter, setStatusFilter] = useState<'all' | 'awaiting_approval' | 'processing' | 'active' | 'rejected'>('all');
  const [searchTerm, setSearchTerm] = useState('');
  const [selectedProofUrl, setSelectedProofUrl] = useState<string | null>(null);
  const [rejectingId, setRejectingId] = useState<string | null>(null);
  const [rejectReason, setRejectReason] = useState('');
  const [busy, setBusy] = useState(false);

  // FEATURE C: Configurable Automatic Payment Approval
  const { data: autoApprovalCfg } = useQuery({
    queryKey: ['admin-payment-auto-approval-config'],
    queryFn: () => adminGetPaymentAutoApprovalConfigFn(),
  });

  const [autoEnabled, setAutoEnabled] = useState(false);
  const [autoHours, setAutoHours] = useState(0);
  const [autoMinutes, setAutoMinutes] = useState(1);
  const [autoSeconds, setAutoSeconds] = useState(10);
  const [savingConfig, setSavingConfig] = useState(false);
  const [configMessage, setConfigMessage] = useState('');
  const [configError, setConfigError] = useState('');

  // Sync state when config loads
  const [hasInitializedConfig, setHasInitializedConfig] = useState(false);
  if (autoApprovalCfg && !hasInitializedConfig) {
    setAutoEnabled(Boolean(autoApprovalCfg.enabled));
    setAutoHours(Number(autoApprovalCfg.hours) || 0);
    setAutoMinutes(Number(autoApprovalCfg.minutes) || 0);
    setAutoSeconds(Number(autoApprovalCfg.seconds) || 0);
    setHasInitializedConfig(true);
  }

  const calculatedTotalSeconds = (Number(autoHours) || 0) * 3600 + (Number(autoMinutes) || 0) * 60 + (Number(autoSeconds) || 0);

  const handleSaveConfig = async (e?: React.FormEvent) => {
    if (e) e.preventDefault();
    setConfigMessage('');
    setConfigError('');

    if (calculatedTotalSeconds <= 0) {
      setConfigError('Duration must be greater than 0 seconds.');
      return;
    }

    setSavingConfig(true);
    try {
      await adminSavePaymentAutoApprovalConfigFn({
        data: {
          enabled: autoEnabled,
          hours: Number(autoHours) || 0,
          minutes: Number(autoMinutes) || 0,
          seconds: Number(autoSeconds) || 0,
        },
      });
      setConfigMessage(`Configuration saved successfully. Automatic Approval is ${autoEnabled ? 'ON' : 'OFF'} (${formatDurationLabel(calculatedTotalSeconds)}).`);
      void qc.invalidateQueries({ queryKey: ['admin-payment-auto-approval-config'] });
    } catch (err: any) {
      setConfigError(err?.message ?? 'Failed to save configuration');
    } finally {
      setSavingConfig(false);
    }
  };

  const { data: submissions = [], isLoading } = useQuery({
    queryKey: ['admin-payment-submissions', statusFilter, searchTerm],
    queryFn: () => adminGetPaymentSubmissionsFn({ data: { status: statusFilter, search: searchTerm } }),
    refetchInterval: 15_000, // Refresh automatically
  });

  const handleApprove = async (id: string) => {
    if (!confirm('Are you sure you want to approve this payment and activate the paid entitlement for this seller?')) return;
    setBusy(true);
    try {
      await adminApproveSubmissionFn({ data: { submissionId: id, reason: 'Manually verified and approved by Administrator' } });
      void qc.invalidateQueries({ queryKey: ['admin-payment-submissions'] });
    } catch (e: any) {
      alert(e?.message ?? 'Failed to approve payment');
    } finally {
      setBusy(false);
    }
  };

  const handleReject = async (id: string) => {
    if (!rejectReason.trim()) {
      alert('Please enter a rejection reason.');
      return;
    }
    setBusy(true);
    try {
      await adminRejectSubmissionFn({ data: { submissionId: id, reason: rejectReason.trim() } });
      setRejectingId(null);
      setRejectReason('');
      void qc.invalidateQueries({ queryKey: ['admin-payment-submissions'] });
    } catch (e: any) {
      alert(e?.message ?? 'Failed to reject payment');
    } finally {
      setBusy(false);
    }
  };

  const { data: coinOverview } = useQuery({
    queryKey: ['admin-coin-overview'],
    queryFn: () => adminFetchCoinOverview(),
  });
  const pendingCoinProofs = (coinOverview?.review_queue_orders ?? 0) + (coinOverview?.second_review_orders ?? 0);

  return (
    <main>
      <AdminHeader
        title="Payment Submissions & Approvals"
        description="Review seller manual bank transfer submissions, inspect receipt screenshots, and configure server-side automatic payment approval."
      />

      {pendingCoinProofs > 0 && (
        <div className="mb-6 flex flex-wrap items-center justify-between gap-3 rounded-xl border border-amber-500/40 bg-amber-500/10 p-4 text-xs">
          <div className="flex items-center gap-2 text-amber-800 dark:text-amber-200">
            <Coins className="size-4 shrink-0 text-amber-600" />
            <span>
              <strong>{pendingCoinProofs}</strong> Zitro Coin purchase {pendingCoinProofs === 1 ? 'order has' : 'orders have'} payment proof awaiting bank verification.
            </span>
          </div>
          <Button asChild size="sm" className="h-7 bg-amber-600 hover:bg-amber-700 text-white text-xs font-bold">
            <Link to="/admin/coins" search={{ tab: 'orders' } as any}>Open Coin Review Queue →</Link>
          </Button>
        </div>
      )}

      {/* FEATURE C: Configurable Automatic Payment Approval Panel */}
      <section aria-label="Automatic Payment Approval Configuration" className="mb-6 rounded-2xl border-2 border-primary/25 bg-card p-5 shadow-sm">
        <div className="flex flex-col gap-3 border-b pb-4 sm:flex-row sm:items-center sm:justify-between">
          <div className="flex items-center gap-2.5">
            <span className="grid size-10 place-items-center rounded-xl bg-primary/10 text-primary">
              <Zap className="size-5" />
            </span>
            <div>
              <h2 className="font-display text-base font-bold">Automatic Payment Approval</h2>
              <p className="text-xs text-muted-foreground">
                Configurable server-side automatic subscription approval. Operates 24/7 in the background without requiring user browsers.
              </p>
            </div>
          </div>

          {/* Current Saved State Badge */}
          {autoApprovalCfg && (
            <div className="flex items-center gap-2 rounded-xl border bg-secondary/50 px-3 py-2 text-xs">
              <span className={`size-2.5 rounded-full ${autoApprovalCfg.enabled ? 'bg-emerald-500 animate-pulse' : 'bg-muted-foreground'}`} />
              <div>
                <p className="font-bold text-foreground">
                  Status:{' '}
                  <span className={autoApprovalCfg.enabled ? 'text-emerald-600' : 'text-muted-foreground'}>
                    {autoApprovalCfg.enabled ? 'ON (Active)' : 'OFF (Manual Only)'}
                  </span>
                </p>
                <p className="text-[11px] text-muted-foreground">
                  Configured Duration: <strong>{formatDurationLabel(autoApprovalCfg.duration_seconds ?? 70)}</strong>
                </p>
              </div>
            </div>
          )}
        </div>

        <form onSubmit={handleSaveConfig} className="mt-4 space-y-4">
          <div className="grid gap-4 sm:grid-cols-4 items-end">
            {/* Toggle ON/OFF */}
            <div>
              <Label className="text-xs font-bold">Automatic Approval Toggle</Label>
              <div className="mt-1.5 flex items-center gap-2">
                <button
                  type="button"
                  onClick={() => setAutoEnabled(!autoEnabled)}
                  className={`relative inline-flex h-6 w-11 shrink-0 cursor-pointer rounded-full border-2 border-transparent transition-colors duration-200 ease-in-out focus:outline-none ${
                    autoEnabled ? 'bg-emerald-500' : 'bg-muted'
                  }`}
                >
                  <span
                    className={`pointer-events-none inline-block size-5 transform rounded-full bg-white shadow ring-0 transition duration-200 ease-in-out ${
                      autoEnabled ? 'translate-x-5' : 'translate-x-0'
                    }`}
                  />
                </button>
                <span className={`text-xs font-extrabold uppercase ${autoEnabled ? 'text-emerald-600' : 'text-muted-foreground'}`}>
                  {autoEnabled ? 'ON' : 'OFF'}
                </span>
              </div>
            </div>

            {/* Hours */}
            <div>
              <Label htmlFor="auto-hours" className="text-xs font-medium">Hours</Label>
              <Input
                id="auto-hours"
                type="number"
                min={0}
                max={168}
                value={autoHours}
                onChange={e => setAutoHours(Math.max(0, parseInt(e.target.value, 10) || 0))}
                className="mt-1 text-xs"
              />
            </div>

            {/* Minutes */}
            <div>
              <Label htmlFor="auto-mins" className="text-xs font-medium">Minutes</Label>
              <Input
                id="auto-mins"
                type="number"
                min={0}
                max={59}
                value={autoMinutes}
                onChange={e => setAutoMinutes(Math.max(0, Math.min(59, parseInt(e.target.value, 10) || 0)))}
                className="mt-1 text-xs"
              />
            </div>

            {/* Seconds */}
            <div>
              <Label htmlFor="auto-secs" className="text-xs font-medium">Seconds</Label>
              <Input
                id="auto-secs"
                type="number"
                min={0}
                max={59}
                value={autoSeconds}
                onChange={e => setAutoSeconds(Math.max(0, Math.min(59, parseInt(e.target.value, 10) || 0)))}
                className="mt-1 text-xs"
              />
            </div>
          </div>

          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between border-t pt-3">
            <div className="text-xs text-muted-foreground">
              Total Duration:{' '}
              <strong className="text-foreground">
                {calculatedTotalSeconds} seconds ({formatDurationLabel(calculatedTotalSeconds)})
              </strong>
            </div>

            <Button type="submit" disabled={savingConfig} size="sm" className="font-bold text-xs sm:w-auto">
              {savingConfig ? 'Saving Configuration…' : 'Save Configuration'}
            </Button>
          </div>

          {configError && <p role="alert" className="text-xs font-semibold text-destructive">{configError}</p>}
          {configMessage && <p role="status" className="text-xs font-semibold text-emerald-600">{configMessage}</p>}
        </form>
      </section>

      {/* Filter and Search Bar */}
      <div className="mb-6 flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap rounded-lg border bg-secondary/50 p-1 text-xs font-semibold">
          <button
            type="button"
            onClick={() => setStatusFilter('all')}
            className={`rounded px-3 py-1.5 ${statusFilter === 'all' ? 'bg-primary text-primary-foreground shadow-sm' : 'text-muted-foreground'}`}
          >
            All Submissions
          </button>
          <button
            type="button"
            onClick={() => setStatusFilter('awaiting_approval')}
            className={`flex items-center gap-1.5 rounded px-3 py-1.5 ${statusFilter === 'awaiting_approval' ? 'bg-primary text-primary-foreground shadow-sm' : 'text-muted-foreground'}`}
          >
            <ShieldAlert className="size-3" /> Awaiting Approval
          </button>
          <button
            type="button"
            onClick={() => setStatusFilter('processing')}
            className={`flex items-center gap-1.5 rounded px-3 py-1.5 ${statusFilter === 'processing' ? 'bg-primary text-primary-foreground shadow-sm' : 'text-muted-foreground'}`}
          >
            <Clock className="size-3" /> Processing
          </button>
          <button
            type="button"
            onClick={() => setStatusFilter('active')}
            className={`flex items-center gap-1.5 rounded px-3 py-1.5 ${statusFilter === 'active' ? 'bg-primary text-primary-foreground shadow-sm' : 'text-muted-foreground'}`}
          >
            <CheckCircle2 className="size-3" /> Active (Approved)
          </button>
          <button
            type="button"
            onClick={() => setStatusFilter('rejected')}
            className={`flex items-center gap-1.5 rounded px-3 py-1.5 ${statusFilter === 'rejected' ? 'bg-primary text-primary-foreground shadow-sm' : 'text-muted-foreground'}`}
          >
            <XCircle className="size-3" /> Rejected
          </button>
        </div>

        <div className="relative w-full sm:w-64">
          <Search className="absolute left-3 top-2.5 size-4 text-muted-foreground" />
          <Input
            placeholder="Search by reference…"
            className="pl-9 text-xs"
            value={searchTerm}
            onChange={e => setSearchTerm(e.target.value)}
          />
        </div>
      </div>

      {isLoading ? (
        <p className="text-sm text-muted-foreground">Loading submissions…</p>
      ) : submissions.length === 0 ? (
        <div className="rounded-xl border border-dashed p-10 text-center">
          <Filter className="mx-auto size-10 text-muted-foreground" />
          <h3 className="mt-2 text-base font-bold">No Submissions Found</h3>
          <p className="mt-1 text-xs text-muted-foreground">
            {statusFilter !== 'all' ? `No submissions with status "${statusFilter}".` : 'No seller has submitted payment proof yet.'}
          </p>
        </div>
      ) : (
        <div className="space-y-3">
          {submissions.map((sub: any) => {
            const proofPath = sub.media_assets?.storage_path;
            const proofUrl = sub.proof_url || (proofPath ? publicMediaUrl(proofPath) : null);
            const isAwaitingApproval = sub.status === 'awaiting_approval';
            const isProcessing = sub.status === 'processing';
            const isEligibleForApproval = isAwaitingApproval || isProcessing || sub.status === 'pending';
            const autoDueIn = sub.auto_activate_at ? Math.max(0, Math.round((new Date(sub.auto_activate_at).getTime() - Date.now()) / 1000)) : 0;

            return (
              <div
                key={sub.id}
                className="flex flex-col gap-4 rounded-xl border bg-card p-4 transition-colors hover:border-primary/50 sm:flex-row sm:items-center sm:justify-between"
              >
                <div className="space-y-1 sm:max-w-md">
                  <div className="flex items-center gap-2">
                    <span className="font-mono text-xs font-bold text-primary">{sub.reference}</span>
                    <span
                      className={`rounded px-1.5 py-0.5 text-[10px] font-bold uppercase tracking-wider ${
                        sub.status === 'active'
                          ? 'bg-emerald-500/10 text-emerald-500 border border-emerald-500/20'
                          : sub.status === 'awaiting_approval'
                          ? 'bg-amber-500/10 text-amber-500 border border-amber-500/30 font-extrabold'
                          : sub.status === 'processing'
                          ? 'bg-blue-500/10 text-blue-500 border border-blue-500/20'
                          : 'bg-rose-500/10 text-rose-500 border border-rose-500/20'
                      }`}
                    >
                      {sub.status === 'awaiting_approval' ? 'Awaiting Approval' : sub.status}
                    </span>
                    {sub.status === 'active' && sub.approval_source === 'automatic' && (
                      <span className="rounded bg-purple-500/10 px-1.5 py-0.5 text-[10px] font-bold text-purple-600 border border-purple-500/20">
                        ⚡ Auto-Approved
                      </span>
                    )}
                    <span className="rounded bg-secondary px-1.5 py-0.5 text-[10px] font-semibold uppercase text-muted-foreground">
                      {sub.sellers?.mode ?? 'Seller'}
                    </span>
                  </div>

                  <p className="font-display text-sm font-bold">
                    {sub.sellers?.storefronts?.display_name ?? 'Showroom'}{' '}
                    <span className="text-xs font-normal text-muted-foreground">
                      ({sub.plans?.name ?? 'Plan'})
                    </span>
                  </p>

                  <p className="text-xs text-muted-foreground">
                    Amount:{' '}
                    <span className="font-semibold text-foreground">
                      {formatMoney(Number(sub.amount), sub.currency_code)}
                    </span>{' '}
                    · Submitted: {new Date(sub.created_at).toLocaleString(undefined, { dateStyle: 'short', timeStyle: 'short' })}
                  </p>

                  {isAwaitingApproval && (
                    <p className="text-xs text-amber-500 font-semibold flex items-center gap-1">
                      <Clock className="size-3.5" />
                      <span>Processing completed · Ready for Administrator Approval</span>
                      {sub.processing_completed_at && (
                        <span className="text-muted-foreground font-normal">
                          ({new Date(sub.processing_completed_at).toLocaleTimeString()})
                        </span>
                      )}
                    </p>
                  )}

                  {isProcessing && (
                    <p className="text-xs text-blue-500 font-medium">
                      {sub.approval_source === 'automatic' ? (
                        <>⏱ Auto-approval in: <strong>{autoDueIn > 0 ? `${autoDueIn}s remaining` : 'Activating now…'}</strong> (Configured: {sub.auto_approval_duration_seconds ?? 70}s)</>
                      ) : (
                        <>⏱ Manual approval: {autoDueIn > 0 ? `${autoDueIn}s countdown` : 'Ready for admin review'}</>
                      )}
                    </p>
                  )}

                  {sub.review_note && (
                    <p className="text-xs italic text-muted-foreground">Note: {sub.review_note}</p>
                  )}
                </div>

                <div className="flex flex-wrap items-center gap-3">
                  {/* Proof thumbnail */}
                  {proofUrl ? (
                    <button
                      type="button"
                      onClick={() => setSelectedProofUrl(proofUrl)}
                      className="group relative flex size-14 shrink-0 items-center justify-center overflow-hidden rounded-lg border bg-secondary hover:border-primary"
                      title="Click to view full receipt"
                    >
                      <img src={proofUrl} alt="Transfer Receipt" className="size-full object-cover" />
                      <div className="absolute inset-0 flex items-center justify-center bg-black/40 opacity-0 transition-opacity group-hover:opacity-100">
                        <ExternalLink className="size-4 text-white" />
                      </div>
                    </button>
                  ) : (
                    <span className="text-xs text-muted-foreground italic">No receipt attached</span>
                  )}

                  {/* Actions */}
                  {isEligibleForApproval && (
                    <div className="flex items-center gap-1.5">
                      <Button
                        size="sm"
                        disabled={busy}
                        onClick={() => handleApprove(sub.id)}
                        className="bg-emerald-600 hover:bg-emerald-700 text-xs font-semibold"
                      >
                        Approve Payment
                      </Button>
                      <Button
                        size="sm"
                        variant="destructive"
                        disabled={busy}
                        onClick={() => setRejectingId(sub.id)}
                        className="text-xs"
                      >
                        Reject
                      </Button>
                    </div>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}

      {/* Proof Viewer Modal */}
      {selectedProofUrl && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/80 p-4">
          <div className="relative max-h-[90vh] max-w-2xl overflow-hidden rounded-xl bg-card p-4 shadow-2xl">
            <div className="mb-2 flex items-center justify-between">
              <h3 className="text-sm font-bold">Bank Transfer Receipt Screenshot</h3>
              <Button variant="ghost" size="sm" onClick={() => setSelectedProofUrl(null)}>
                Close
              </Button>
            </div>
            <div className="max-h-[80vh] overflow-auto rounded border">
              <img src={selectedProofUrl} alt="Transfer Proof" className="w-full object-contain" />
            </div>
          </div>
        </div>
      )}

      {/* Rejection Modal */}
      {rejectingId && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4">
          <div className="w-full max-w-md rounded-xl border bg-card p-6 shadow-2xl">
            <h3 className="font-display text-base font-bold text-destructive">Reject Payment Submission</h3>
            <p className="mt-1 text-xs text-muted-foreground">
              Explain why this submission was rejected (e.g., incorrect transfer amount, unreadable receipt image).
            </p>
            <textarea
              className="mt-3 min-h-24 w-full rounded-md border bg-secondary p-3 text-sm"
              placeholder="Rejection reason…"
              value={rejectReason}
              onChange={e => setRejectReason(e.target.value)}
            />
            <div className="mt-4 flex justify-end gap-2">
              <Button variant="outline" size="sm" onClick={() => { setRejectingId(null); setRejectReason(''); }}>
                Cancel
              </Button>
              <Button variant="destructive" size="sm" disabled={busy} onClick={() => handleReject(rejectingId)}>
                Confirm Rejection
              </Button>
            </div>
          </div>
        </div>
      )}
    </main>
  );
}
