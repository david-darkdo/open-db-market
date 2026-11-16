import { useState } from 'react';
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import {
  BadgeCheck,
  CheckCircle2,
  Clock,
  CreditCard,
  ExternalLink,
  Loader2,
  MessageSquarePlus,
  Package,
  Store,
  X,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import {
  addMyMarketerBusinessNote,
  EARNING_STATUS_META,
  fetchMyMarketerBusinessDetail,
  formatMarketerMoney,
  MILESTONE_LABELS,
} from '@/lib/marketers';

interface Props {
  businessAttributionId: string | null;
  onClose: () => void;
}

export function MarketerBusinessDetailModal({
  businessAttributionId,
  onClose,
}: Props) {
  const qc = useQueryClient();
  const [noteInput, setNoteInput] = useState('');

  const { data, isLoading, error } = useQuery({
    queryKey: ['marketer-business-detail', businessAttributionId],
    queryFn: () => fetchMyMarketerBusinessDetail(businessAttributionId!),
    enabled: !!businessAttributionId,
  });

  const addNoteMut = useMutation({
    mutationFn: () => addMyMarketerBusinessNote(businessAttributionId!, noteInput.trim()),
    onSuccess: () => {
      toast.success('Follow-up note saved');
      setNoteInput('');
      void qc.invalidateQueries({
        queryKey: ['marketer-business-detail', businessAttributionId],
      });
    },
    onError: (err: any) => toast.error(err?.message || 'Could not save note'),
  });

  if (!businessAttributionId) return null;

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-3 sm:p-5"
      role="dialog"
      aria-modal="true"
      aria-label="Attributed Business Details"
    >
      <div className="max-h-[90vh] w-full max-w-3xl overflow-y-auto rounded-2xl border border-border bg-card shadow-2xl">
        <div className="sticky top-0 z-10 flex items-center justify-between border-b border-border bg-card/95 px-5 py-4 backdrop-blur">
          <div className="min-w-0">
            <h2 className="truncate font-display text-lg font-bold text-foreground">
              {data?.business.business_name || 'Business CRM Detail'}
            </h2>
            <p className="text-xs text-muted-foreground">
              {data?.business.owner_name ? `Owner: ${data.business.owner_name}` : 'Attributed Business Record'}
              {data?.business.city ? ` • ${data.business.city}` : ''}
            </p>
          </div>
          <Button variant="ghost" size="icon" onClick={onClose} aria-label="Close details">
            <X className="size-4" />
          </Button>
        </div>

        <div className="space-y-6 p-5">
          {isLoading ? (
            <div className="flex items-center justify-center py-12 text-sm text-muted-foreground">
              <Loader2 className="mr-2 size-4 animate-spin" /> Loading business milestones & history…
            </div>
          ) : error || !data ? (
            <div className="rounded-xl border border-destructive/30 bg-destructive/10 p-4 text-sm text-destructive">
              {(error as any)?.message || 'Unable to load business record.'}
            </div>
          ) : (
            <>
              {/* Quick Summary Cards */}
              <div className="grid grid-cols-1 gap-3 sm:grid-cols-3">
                <div className="rounded-xl border border-border bg-background/60 p-3.5">
                  <div className="flex items-center gap-2 text-xs font-semibold text-muted-foreground">
                    <BadgeCheck className="size-4 text-emerald-600" /> Verification Status
                  </div>
                  <p className="mt-1.5 text-sm font-bold text-foreground">
                    {data.business.is_verified
                      ? 'Verified Business'
                      : data.verification?.workflow_state
                      ? `Request: ${data.verification.workflow_state}`
                      : 'Not Yet Verified'}
                  </p>
                  {data.verification?.review_note && (
                    <p className="mt-1 text-xs text-muted-foreground">{data.verification.review_note}</p>
                  )}
                </div>

                <div className="rounded-xl border border-border bg-background/60 p-3.5">
                  <div className="flex items-center gap-2 text-xs font-semibold text-muted-foreground">
                    <Package className="size-4 text-blue-600" /> Qualifying Products
                  </div>
                  <p className="mt-1.5 text-sm font-bold text-foreground">
                    {data.business.qualifying_products_count} / 6 qualifying
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">
                    {data.business.published_listings_count} published • {data.business.draft_listings_count} draft
                  </p>
                </div>

                <div className="rounded-xl border border-border bg-background/60 p-3.5">
                  <div className="flex items-center gap-2 text-xs font-semibold text-muted-foreground">
                    <CreditCard className="size-4 text-violet-600" /> Subscription Plan
                  </div>
                  <p className="mt-1.5 text-sm font-bold text-foreground">
                    {data.subscription?.plan_name || 'Starter / Free Plan'}
                  </p>
                  <p className="mt-1 text-xs text-muted-foreground">
                    {data.subscription
                      ? data.subscription.is_default
                        ? 'Default Free Plan'
                        : `${data.subscription.status} • ${formatMarketerMoney(
                            data.subscription.amount_monthly,
                            data.subscription.currency_code
                          )}/mo`
                      : 'No paid subscription yet'}
                  </p>
                </div>
              </div>

              {data.business.slug && (
                <div className="flex items-center justify-between rounded-xl border border-border bg-muted/40 px-4 py-2.5 text-xs">
                  <span className="flex items-center gap-2 font-medium text-muted-foreground">
                    <Store className="size-4 text-primary" /> Public Storefront: /{data.business.slug}
                  </span>
                  <a
                    href={`/${data.business.slug}`}
                    target="_blank"
                    rel="noreferrer"
                    className="inline-flex items-center gap-1 font-semibold text-primary hover:underline"
                  >
                    Open Showroom <ExternalLink className="size-3" />
                  </a>
                </div>
              )}

              {/* 3 Milestone Progress Breakdown */}
              <section>
                <h3 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                  Onboarding Milestone Tracker
                </h3>
                <div className="mt-2.5 space-y-2">
                  {data.milestones.map((ms) => {
                    const done = ms.status === 'verified' || ms.status === 'awaiting_verification';
                    return (
                      <div
                        key={ms.id}
                        className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-border bg-background/40 px-4 py-3 text-sm"
                      >
                        <div className="flex items-center gap-2.5">
                          {done ? (
                            <CheckCircle2 className="size-4 text-emerald-600" />
                          ) : (
                            <Clock className="size-4 text-amber-500" />
                          )}
                          <div>
                            <p className="font-semibold text-foreground">
                              {MILESTONE_LABELS[ms.milestone_type]}
                            </p>
                            <p className="text-xs text-muted-foreground">
                              Progress: {ms.progress_count}/{ms.threshold_count}
                              {ms.review_note ? ` • ${ms.review_note}` : ''}
                            </p>
                          </div>
                        </div>
                        <span
                          className={`rounded-full px-2.5 py-0.5 text-[11px] font-bold uppercase ${
                            ms.status === 'verified'
                              ? 'bg-emerald-100 text-emerald-800'
                              : ms.status === 'awaiting_verification'
                              ? 'bg-indigo-50 text-indigo-700'
                              : ms.status === 'rejected' || ms.status === 'reversed'
                              ? 'bg-rose-50 text-rose-700'
                              : 'bg-slate-100 text-slate-700'
                          }`}
                        >
                          {ms.status.replace(/_/g, ' ')}
                        </span>
                      </div>
                    );
                  })}
                </div>
              </section>

              {/* Cash Earnings Generated by This Business */}
              <section>
                <h3 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                  Cash Earnings Generated
                </h3>
                {data.earnings.length === 0 ? (
                  <p className="mt-2 rounded-xl border border-dashed border-border p-4 text-xs text-muted-foreground">
                    No earnings recorded yet for this business. Earnings appear when qualifying milestones match an active compensation rule.
                  </p>
                ) : (
                  <div className="mt-2 space-y-2">
                    {data.earnings.map((e) => {
                      const meta = EARNING_STATUS_META[e.status] || {
                        label: e.status,
                        tone: 'bg-slate-100 text-slate-700',
                      };
                      return (
                        <div
                          key={e.id}
                          className="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-border bg-background/40 px-4 py-2.5 text-sm"
                        >
                          <div>
                            <p className="font-semibold text-foreground">
                              {MILESTONE_LABELS[e.milestone_type]} —{' '}
                              <span className="font-bold text-primary">
                                {formatMarketerMoney(e.amount, e.currency_code)}
                              </span>
                            </p>
                            <p className="text-xs text-muted-foreground">
                              Recorded {new Date(e.created_at).toLocaleDateString()}
                              {e.rejection_reason ? ` • ${e.rejection_reason}` : ''}
                            </p>
                          </div>
                          <span className={`rounded-full px-2.5 py-0.5 text-[11px] font-bold ${meta.tone}`}>
                            {meta.label}
                          </span>
                        </div>
                      );
                    })}
                  </div>
                )}
              </section>

              {/* CRM Notes & Communication */}
              <section>
                <h3 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                  Follow-up Notes
                </h3>
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    if (!noteInput.trim()) return;
                    addNoteMut.mutate();
                  }}
                  className="mt-2 flex gap-2"
                >
                  <Input
                    value={noteInput}
                    onChange={(e) => setNoteInput(e.target.value)}
                    placeholder="Add onboarding follow-up note or action step…"
                  />
                  <Button
                    type="submit"
                    size="sm"
                    disabled={addNoteMut.isPending || !noteInput.trim()}
                    className="gap-1.5"
                  >
                    <MessageSquarePlus className="size-4" /> Save Note
                  </Button>
                </form>

                <div className="mt-3 space-y-2">
                  {data.notes.length === 0 ? (
                    <p className="text-xs text-muted-foreground">No shared notes yet.</p>
                  ) : (
                    data.notes.map((n) => (
                      <div
                        key={n.id}
                        className="rounded-xl border border-border bg-muted/30 px-3.5 py-2.5 text-xs"
                      >
                        <div className="flex items-center justify-between font-semibold text-muted-foreground">
                          <span>
                            {n.author_name || n.author_role} ({n.author_role})
                          </span>
                          <span>{new Date(n.created_at).toLocaleString()}</span>
                        </div>
                        <p className="mt-1 text-sm text-foreground">{n.note}</p>
                      </div>
                    ))
                  )}
                </div>
              </section>

              {/* Timeline */}
              {data.timeline.length > 0 && (
                <section>
                  <h3 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                    Lifecycle Timeline
                  </h3>
                  <div className="mt-2 space-y-1.5 border-l-2 border-border pl-3.5 text-xs">
                    {data.timeline.map((ev, idx) => (
                      <div key={idx} className="py-1">
                        <span className="font-semibold text-foreground">{ev.summary}</span>
                        <span className="ml-2 text-muted-foreground">
                          • {new Date(ev.occurred_at).toLocaleString()}
                        </span>
                      </div>
                    ))}
                  </div>
                </section>
              )}
            </>
          )}
        </div>
      </div>
    </div>
  );
}
