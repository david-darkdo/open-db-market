import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  BadgeCheck,
  Briefcase,
  CalendarClock,
  CheckCircle2,
  Loader2,
  RefreshCw,
  ShieldAlert,
  Sliders,
  Users,
  X,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import {
  adminCreateOrRenewMarketerContract,
  adminFetchMarketerDetail,
  adminSetMarketerStatus,
  adminUpdateMarketerCompensationRule,
  adminVerifyAttributedBusiness,
  EARNING_STATUS_META,
  formatMarketerMoney,
  MILESTONE_LABELS,
  type MarketerMilestoneType,
  type MarketerStatus,
} from '@/lib/marketers';

interface Props {
  marketerId: string | null;
  onClose: () => void;
  onChanged: () => void;
}

export function AdminMarketerDetailDrawer({
  marketerId,
  onClose,
  onChanged,
}: Props) {
  const qc = useQueryClient();
  const [renewOpen, setRenewOpen] = useState(false);
  const [renewCurrency, setRenewCurrency] = useState('NGN');
  const [renewDays, setRenewDays] = useState('30');
  const [renewM1, setRenewM1] = useState('');
  const [renewM2, setRenewM2] = useState('');
  const [renewM3, setRenewM3] = useState('');
  const [renewNotes, setRenewNotes] = useState('');

  const [ruleEdits, setRuleEdits] = useState<Record<string, { amount: string; currency: string; enabled: boolean }>>({});
  const [statusReason, setStatusReason] = useState('');

  const { data, isLoading, error } = useQuery({
    queryKey: ['admin-marketer-detail', marketerId],
    queryFn: () => adminFetchMarketerDetail(marketerId!),
    enabled: !!marketerId,
  });

  const refreshAll = () => {
    void qc.invalidateQueries({ queryKey: ['admin-marketer-detail', marketerId] });
    onChanged();
  };

  const statusMut = useMutation({
    mutationFn: (nextStatus: MarketerStatus) =>
      adminSetMarketerStatus(marketerId!, nextStatus, statusReason.trim() || undefined),
    onSuccess: (res) => {
      toast.success(`Marketer status updated to ${res.status}`);
      setStatusReason('');
      refreshAll();
    },
    onError: (err: any) => toast.error(err?.message || 'Status update failed'),
  });

  const renewMut = useMutation({
    mutationFn: () =>
      adminCreateOrRenewMarketerContract({
        marketerId: marketerId!,
        durationDays: Number(renewDays) || 30,
        currencyCode: renewCurrency,
        verifiedRegAmount: renewM1.trim() === '' ? null : Number(renewM1),
        sixProductsAmount: renewM2.trim() === '' ? null : Number(renewM2),
        paidSubAmount: renewM3.trim() === '' ? null : Number(renewM3),
        notes: renewNotes.trim() || null,
      }),
    onSuccess: (res) => {
      toast.success(`Contract Period #${res.period_number} activated`);
      setRenewOpen(false);
      refreshAll();
    },
    onError: (err: any) => toast.error(err?.message || 'Contract creation failed'),
  });

  const saveRuleMut = useMutation({
    mutationFn: (params: {
      contractId: string;
      milestoneType: MarketerMilestoneType;
      amount: number | null;
      currencyCode: string;
      isEnabled: boolean;
    }) => adminUpdateMarketerCompensationRule(params),
    onSuccess: () => {
      toast.success('Compensation rule updated prospectively (historical snapshots unchanged)');
      refreshAll();
    },
    onError: (err: any) => toast.error(err?.message || 'Could not update rule'),
  });

  const verifyBizMut = useMutation({
    mutationFn: (params: { businessAttributionId: string; decision: 'approve' | 'reject' }) =>
      adminVerifyAttributedBusiness({
        businessAttributionId: params.businessAttributionId,
        decision: params.decision,
        note: 'Verified from Marketer Command Center',
        releaseAvailable: true,
      }),
    onSuccess: () => {
      toast.success('Attributed business verification updated');
      refreshAll();
    },
    onError: (err: any) => toast.error(err?.message || 'Verification action failed'),
  });

  if (!marketerId) return null;

  const activeContract = data?.contracts.find((c) => c.status === 'active') || data?.contracts[0] || null;

  return (
    <div
      className="fixed inset-0 z-50 flex justify-end bg-black/60"
      role="dialog"
      aria-modal="true"
      aria-label="Marketer Admin Command Detail"
    >
      <div className="h-full w-full max-w-4xl overflow-y-auto border-l border-border bg-card shadow-2xl">
        <div className="sticky top-0 z-10 flex items-center justify-between border-b border-border bg-card/95 px-6 py-4 backdrop-blur">
          <div className="min-w-0">
            <h2 className="truncate font-display text-xl font-extrabold text-foreground">
              {data?.profile.display_name || 'Marketer Profile'}
            </h2>
            <p className="text-xs text-muted-foreground">
              {data?.profile.email} • Code: <strong className="font-mono">{data?.profile.acquisition_code}</strong> • Status: <strong className="uppercase">{data?.profile.status}</strong>
            </p>
          </div>
          <Button variant="ghost" size="icon" onClick={onClose} aria-label="Close marketer drawer">
            <X className="size-5" />
          </Button>
        </div>

        <div className="space-y-6 p-6">
          {isLoading ? (
            <div className="flex items-center justify-center py-14 text-sm text-muted-foreground">
              <Loader2 className="mr-2 size-4 animate-spin" /> Loading Marketer Command Detail…
            </div>
          ) : error || !data ? (
            <div className="rounded-xl border border-destructive/30 bg-destructive/10 p-4 text-sm text-destructive">
              {(error as any)?.message || 'Unable to load marketer detail.'}
            </div>
          ) : (
            <>
              {/* Account Governance & Status Controls */}
              <section className="rounded-2xl border border-border bg-background/60 p-4 space-y-3">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex items-center gap-2 text-sm font-bold">
                    <Briefcase className="size-4 text-primary" /> Marketer Account Governance
                  </div>
                  <div className="text-xs text-muted-foreground">
                    Payout Dest:{' '}
                    {data.profile.payout_bank_name
                      ? `${data.profile.payout_bank_name} • ${data.profile.payout_account_name} (${data.profile.payout_account_number})`
                      : 'Not configured by marketer'}
                  </div>
                </div>

                <div className="flex flex-wrap items-center gap-2">
                  <Input
                    value={statusReason}
                    onChange={(e) => setStatusReason(e.target.value)}
                    placeholder="Reason for status change (optional audit note)…"
                    className="max-w-xs text-xs"
                  />
                  {data.profile.status !== 'active' && (
                    <Button size="sm" onClick={() => statusMut.mutate('active')} disabled={statusMut.isPending}>
                      Activate
                    </Button>
                  )}
                  {data.profile.status === 'active' && (
                    <Button
                      size="sm"
                      variant="outline"
                      onClick={() => statusMut.mutate('suspended')}
                      disabled={statusMut.isPending}
                    >
                      Suspend
                    </Button>
                  )}
                  {data.profile.status !== 'terminated' && (
                    <Button
                      size="sm"
                      variant="destructive"
                      onClick={() => statusMut.mutate('terminated')}
                      disabled={statusMut.isPending}
                    >
                      Terminate
                    </Button>
                  )}
                </div>
              </section>

              {/* 30-Day Contract & Individual Compensation Configurator */}
              <section className="rounded-2xl border border-border bg-background/60 p-4 space-y-4">
                <div className="flex flex-wrap items-center justify-between gap-2">
                  <div className="flex items-center gap-2">
                    <CalendarClock className="size-4 text-primary" />
                    <h3 className="font-display text-base font-bold">
                      30-Day Contracts & Individual Milestone Compensation
                    </h3>
                  </div>
                  <Button
                    size="sm"
                    onClick={() => {
                      setRenewCurrency(data.profile.preferred_currency || 'NGN');
                      setRenewOpen((v) => !v);
                    }}
                    className="gap-1.5"
                  >
                    <RefreshCw className="size-3.5" />
                    {activeContract ? 'Renew 30-Day Contract' : 'Create 30-Day Contract'}
                  </Button>
                </div>

                {renewOpen && (
                  <form
                    onSubmit={(e) => {
                      e.preventDefault();
                      renewMut.mutate();
                    }}
                    className="rounded-xl border border-primary/30 bg-primary/5 p-4 space-y-3"
                  >
                    <p className="text-xs font-bold text-foreground">
                      Start New Contract Period (retains previous period history & earnings intact)
                    </p>
                    <div className="grid grid-cols-2 gap-3 sm:grid-cols-5">
                      <div>
                        <Label className="text-[11px]">Duration (Days)</Label>
                        <Input value={renewDays} onChange={(e) => setRenewDays(e.target.value)} type="number" min={1} max={365} />
                      </div>
                      <div>
                        <Label className="text-[11px]">Currency</Label>
                        <select
                          value={renewCurrency}
                          onChange={(e) => setRenewCurrency(e.target.value)}
                          className="w-full rounded-md border border-input bg-background px-2.5 py-2 text-xs"
                        >
                          {['NGN', 'USD', 'GBP', 'EUR', 'GHS', 'KES', 'CNY'].map((c) => (
                            <option key={c} value={c}>{c}</option>
                          ))}
                        </select>
                      </div>
                      <div>
                        <Label className="text-[11px]">M1 Verified Reg Rate</Label>
                        <Input value={renewM1} onChange={(e) => setRenewM1(e.target.value)} type="number" step="0.01" placeholder="Unset (0)" />
                      </div>
                      <div>
                        <Label className="text-[11px]">M2 6 Products Rate</Label>
                        <Input value={renewM2} onChange={(e) => setRenewM2(e.target.value)} type="number" step="0.01" placeholder="Unset (0)" />
                      </div>
                      <div>
                        <Label className="text-[11px]">M3 Paid Plan Rate</Label>
                        <Input value={renewM3} onChange={(e) => setRenewM3(e.target.value)} type="number" step="0.01" placeholder="Unset (0)" />
                      </div>
                    </div>
                    <div className="flex flex-wrap items-center gap-2">
                      <Input
                        value={renewNotes}
                        onChange={(e) => setRenewNotes(e.target.value)}
                        placeholder="Contract terms or period notes…"
                        className="max-w-md text-xs"
                      />
                      <Button type="submit" size="sm" disabled={renewMut.isPending}>
                        {renewMut.isPending ? 'Activating…' : 'Activate Period'}
                      </Button>
                      <Button type="button" size="sm" variant="ghost" onClick={() => setRenewOpen(false)}>
                        Cancel
                      </Button>
                    </div>
                  </form>
                )}

                {activeContract && (
                  <div className="space-y-3 rounded-xl border border-border bg-card p-4">
                    <div className="flex flex-wrap items-center justify-between gap-2 text-xs">
                      <span>
                        Selected Contract: <strong>Period #{activeContract.period_number}</strong> ({activeContract.status.toUpperCase()})
                      </span>
                      <span className="text-muted-foreground">
                        {new Date(activeContract.starts_at).toLocaleDateString()} → {new Date(activeContract.ends_at).toLocaleDateString()}
                      </span>
                    </div>

                    <div className="space-y-2">
                      {(['verified_registration', 'six_published_products', 'paid_subscription'] as const).map(
                        (mType) => {
                          const existing = activeContract.rules?.find((r) => r.milestone_type === mType);
                          const editKey = `${activeContract.id}:${mType}`;
                          const draft = ruleEdits[editKey] || {
                            amount: existing?.amount != null ? String(existing.amount) : '',
                            currency: existing?.currency_code || activeContract.currency_code || 'NGN',
                            enabled: existing?.is_enabled ?? false,
                          };
                          return (
                            <div
                              key={mType}
                              className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-border bg-background/50 px-3 py-2 text-xs"
                            >
                              <div className="min-w-[180px] font-semibold">
                                <Sliders className="mr-1.5 inline size-3.5 text-primary" />
                                {MILESTONE_LABELS[mType]}
                              </div>
                              <div className="flex flex-wrap items-center gap-2">
                                <select
                                  value={draft.currency}
                                  onChange={(e) =>
                                    setRuleEdits((prev) => ({
                                      ...prev,
                                      [editKey]: { ...draft, currency: e.target.value },
                                    }))
                                  }
                                  className="rounded border border-input bg-background px-2 py-1 text-xs"
                                >
                                  {['NGN', 'USD', 'GBP', 'EUR', 'GHS', 'KES', 'CNY'].map((c) => (
                                    <option key={c} value={c}>{c}</option>
                                  ))}
                                </select>
                                <Input
                                  type="number"
                                  step="0.01"
                                  placeholder="Not configured"
                                  value={draft.amount}
                                  onChange={(e) =>
                                    setRuleEdits((prev) => ({
                                      ...prev,
                                      [editKey]: {
                                        ...draft,
                                        amount: e.target.value,
                                        enabled: e.target.value.trim() !== '' && Number(e.target.value) > 0,
                                      },
                                    }))
                                  }
                                  className="h-8 w-32 text-xs"
                                />
                                <label className="flex items-center gap-1 font-medium">
                                  <input
                                    type="checkbox"
                                    checked={draft.enabled}
                                    onChange={(e) =>
                                      setRuleEdits((prev) => ({
                                        ...prev,
                                        [editKey]: { ...draft, enabled: e.target.checked },
                                      }))
                                    }
                                  />
                                  Active
                                </label>
                                <Button
                                  size="sm"
                                  variant="outline"
                                  disabled={saveRuleMut.isPending}
                                  onClick={() =>
                                    saveRuleMut.mutate({
                                      contractId: activeContract.id,
                                      milestoneType: mType,
                                      amount: draft.amount.trim() === '' ? null : Number(draft.amount),
                                      currencyCode: draft.currency,
                                      isEnabled: draft.enabled,
                                    })
                                  }
                                >
                                  Save Rate
                                </Button>
                              </div>
                            </div>
                          );
                        }
                      )}
                    </div>
                  </div>
                )}
              </section>

              {/* Attributed Businesses Owned by Marketer */}
              <section className="rounded-2xl border border-border bg-background/60 p-4 space-y-3">
                <div className="flex items-center gap-2 font-display text-base font-bold">
                  <Users className="size-4 text-primary" /> Attributed Businesses ({data.businesses.length})
                </div>
                {data.businesses.length === 0 ? (
                  <p className="text-xs text-muted-foreground">No businesses attributed yet.</p>
                ) : (
                  <div className="space-y-2">
                    {data.businesses.map((b) => (
                      <div
                        key={b.business_attribution_id}
                        className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-border bg-card px-3.5 py-2.5 text-xs"
                      >
                        <div>
                          <p className="font-bold text-foreground">
                            {b.business_name} {b.storefront_slug ? `(/${b.storefront_slug})` : ''}
                          </p>
                          <p className="text-muted-foreground">
                            Owner: {b.owner_name} • WA: {b.whatsapp_e164 || '—'} • Products: {b.qualifying_products_count}/6 • Verified: {b.is_verified ? 'Yes' : 'No'}
                          </p>
                          {b.separate_referrer_user_id && (
                            <p className="text-[10px] font-semibold text-amber-700">
                              Audit Note: Account also holds separate user referral entry
                            </p>
                          )}
                        </div>
                        <div className="flex items-center gap-1.5">
                          {!b.is_verified && (
                            <Button
                              size="sm"
                              onClick={() =>
                                verifyBizMut.mutate({
                                  businessAttributionId: b.business_attribution_id,
                                  decision: 'approve',
                                })
                              }
                              disabled={verifyBizMut.isPending}
                              className="gap-1"
                            >
                              <BadgeCheck className="size-3.5" /> Verify Business
                            </Button>
                          )}
                          <span className="rounded bg-muted px-2 py-0.5 font-mono text-[10px]">
                            M1:{b.m1_status} | M2:{b.m2_status} | M3:{b.m3_status}
                          </span>
                        </div>
                      </div>
                    ))}
                  </div>
                )}
              </section>

              {/* Financials & Private Fraud Summary */}
              <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
                <section className="rounded-2xl border border-border bg-background/60 p-4 space-y-2">
                  <h3 className="flex items-center gap-1.5 font-display text-sm font-bold">
                    <CheckCircle2 className="size-4 text-emerald-600" /> Earnings Ledger ({data.earnings.length})
                  </h3>
                  <div className="max-h-60 space-y-1.5 overflow-y-auto text-xs">
                    {data.earnings.length === 0 ? (
                      <p className="text-muted-foreground">No earnings yet.</p>
                    ) : (
                      data.earnings.map((e) => {
                        const meta = EARNING_STATUS_META[e.status];
                        return (
                          <div
                            key={e.id}
                            className="flex items-center justify-between rounded-lg border border-border bg-card px-3 py-2"
                          >
                            <div>
                              <p className="font-semibold">{e.business_name} • {MILESTONE_LABELS[e.milestone_type]}</p>
                              <p className="font-bold text-primary">{formatMarketerMoney(e.amount, e.currency_code)}</p>
                            </div>
                            <span className={`rounded-full px-2 py-0.5 text-[10px] font-bold ${meta?.tone || ''}`}>
                              {meta?.label || e.status}
                            </span>
                          </div>
                        );
                      })
                    )}
                  </div>
                </section>

                <section className="rounded-2xl border border-border bg-background/60 p-4 space-y-2">
                  <h3 className="flex items-center gap-1.5 font-display text-sm font-bold text-rose-700">
                    <ShieldAlert className="size-4" /> Private Risk Signals ({data.fraud_flags.length})
                  </h3>
                  <div className="max-h-60 space-y-1.5 overflow-y-auto text-xs">
                    {data.fraud_flags.length === 0 ? (
                      <p className="text-muted-foreground">Zero risk flags associated with this marketer.</p>
                    ) : (
                      data.fraud_flags.map((f) => (
                        <div key={f.id} className="rounded-lg border border-rose-500/20 bg-rose-500/5 px-3 py-2">
                          <div className="flex items-center justify-between font-bold">
                            <span>{f.flag_type.replace(/_/g, ' ')}</span>
                            <span className="uppercase">{f.severity} • {f.status}</span>
                          </div>
                          <p className="mt-1 text-[11px] text-muted-foreground">
                            {new Date(f.created_at).toLocaleString()} {f.resolution_note ? `• ${f.resolution_note}` : ''}
                          </p>
                        </div>
                      ))
                    )}
                  </div>
                </section>
              </div>
            </>
          )}
        </div>
      </div>
    </div>
  );
}
