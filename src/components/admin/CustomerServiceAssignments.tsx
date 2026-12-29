import { useState } from 'react';
import { Link } from '@tanstack/react-router';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  BarChart3,
  ExternalLink,
  Headset,
  Lock,
  ShieldAlert,
  Sliders,
  UserCheck,
  Users,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import {
  LIFECYCLE_STAGE_META,
  fetchAdminCsAssignments,
  fetchAdminCsEscalations,
  fetchAdminCsIntelligenceReport,
  fetchAdminCsOverview,
  fetchCsSupportCases,
  friendlyCsError,
  reassignAdminCsCustomer,
  resolveAdminCsEscalation,
  searchAdminUsersForCs,
  setAdminCsProtection,
  updateCsSupportCase,
} from '@/lib/customer-service';
import { AdminCsRepresentativesPanel } from './AdminCsRepresentativesPanel';
import { AdminCsLifecycleConfigPanel } from './AdminCsLifecycleConfigPanel';

type CommandCenterTab =
  | 'overview'
  | 'representatives'
  | 'intelligence'
  | 'escalations'
  | 'configuration';

export function CustomerServiceAssignments() {
  const qc = useQueryClient();
  const [tab, setTab] = useState<CommandCenterTab>('overview');
  const [daysWindow, setDaysWindow] = useState(30);
  const [escStatusFilter, setEscStatusFilter] = useState('');
  const [resolutionNotes, setResolutionNotes] = useState<Record<string, string>>({});
  const [reassignTargetMap, setReassignTargetMap] = useState<Record<string, string>>({});
  const [protectQuery, setProtectQuery] = useState('');
  const [protectReason, setProtectReason] = useState('');

  const { data: overview, refetch: refetchOverview } = useQuery({
    queryKey: ['admin-cs-overview'],
    queryFn: () => fetchAdminCsOverview(null),
  });

  const { data: assignments = [] } = useQuery({
    queryKey: ['admin-cs-assignments'],
    queryFn: fetchAdminCsAssignments,
  });

  const { data: intel, refetch: refetchIntel } = useQuery({
    queryKey: ['admin-cs-intelligence', daysWindow],
    enabled: tab === 'intelligence' || tab === 'overview',
    queryFn: () => fetchAdminCsIntelligenceReport(daysWindow),
  });

  const { data: escalations = [], refetch: refetchEscalations } = useQuery({
    queryKey: ['admin-cs-escalations', escStatusFilter],
    enabled: tab === 'escalations' || tab === 'overview',
    queryFn: () => fetchAdminCsEscalations(escStatusFilter || null, null, null),
  });

  const { data: supportCases = [], refetch: refetchSupport } = useQuery({
    queryKey: ['admin-cs-support-cases'],
    enabled: tab === 'escalations' || tab === 'overview',
    queryFn: () => fetchCsSupportCases(null),
  });

  const { data: protectCandidates = [] } = useQuery({
    queryKey: ['admin-cs-protect-search', protectQuery],
    enabled: tab === 'intelligence' && protectQuery.trim().length >= 2,
    queryFn: () => searchAdminUsersForCs(protectQuery),
  });

  const refreshAll = () => {
    qc.invalidateQueries({ queryKey: ['admin-cs-overview'] });
    qc.invalidateQueries({ queryKey: ['admin-cs-assignments'] });
    qc.invalidateQueries({ queryKey: ['admin-cs-intelligence'] });
    qc.invalidateQueries({ queryKey: ['admin-cs-escalations'] });
    refetchOverview();
    refetchIntel();
    refetchEscalations();
    refetchSupport();
  };

  const resolveEscMutation = useMutation({
    mutationFn: ({ id, status }: { id: string; status: string }) =>
      resolveAdminCsEscalation(id, status, null, resolutionNotes[id] ?? null),
    onSuccess: () => {
      toast.success('Escalation updated & customer lifecycle re-evaluated cleanly.');
      refreshAll();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const reassignMutation = useMutation({
    mutationFn: ({ targetId, agentId }: { targetId: string; agentId: string | null }) =>
      reassignAdminCsCustomer(targetId, agentId, 'Command Center assignment'),
    onSuccess: () => {
      toast.success('Customer reassigned.');
      refreshAll();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const protectionMutation = useMutation({
    mutationFn: ({ userId, isProtected }: { userId: string; isProtected: boolean }) =>
      setAdminCsProtection(userId, isProtected, protectReason || 'Command Center protection toggle'),
    onSuccess: () => {
      toast.success('Customer protection status updated.');
      setProtectQuery('');
      setProtectReason('');
      refreshAll();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const supportMutation = useMutation({
    mutationFn: ({ id, status }: { id: string; status: string }) =>
      updateCsSupportCase(id, status),
    onSuccess: () => {
      toast.success('Support ticket updated.');
      refreshAll();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const activeReps = assignments.filter((a) => a.is_enabled);
  const ops = overview?.operations;
  const att = overview?.attention;

  return (
    <div className="space-y-6">
      {/* Header Action Row */}
      <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-border bg-card p-4">
        <div>
          <h1 className="flex items-center gap-2 text-lg font-extrabold text-foreground">
            <Headset className="size-5 text-primary" />
            <span>Customer Lifecycle &amp; CS Command Center</span>
          </h1>
          <p className="text-xs text-muted-foreground">
            Manage exclusive territories, National Oversight, automated 6-stage rules, attention SLAs, and management intelligence.
          </p>
        </div>

        <Button asChild size="sm" variant="outline" className="rounded-full">
          <Link to="/customer-service">
            Open Live CS Workspace <ExternalLink className="size-3.5" />
          </Link>
        </Button>
      </div>

      {/* Single-Level Pill Tabs */}
      <div className="flex flex-wrap items-center gap-2">
        {(
          [
            ['overview', 'Overview Funnel', BarChart3],
            ['representatives', 'Representatives & Territories', Users],
            ['intelligence', 'Intelligence & Unassigned', UserCheck],
            ['escalations', 'Escalations & Support', ShieldAlert],
            ['configuration', 'Lifecycle Rules & Guide', Sliders],
          ] as const
        ).map(([key, label, Icon]) => {
          const active = tab === key;
          return (
            <button
              key={key}
              type="button"
              onClick={() => setTab(key)}
              className={`inline-flex items-center gap-1.5 rounded-full border px-3.5 py-1.5 text-xs font-bold transition ${
                active
                  ? 'border-primary bg-primary text-primary-foreground shadow-xs'
                  : 'border-border bg-card text-muted-foreground hover:text-foreground'
              }`}
            >
              <Icon className="size-3.5" />
              <span>{label}</span>
              {key === 'escalations' && ((ops?.open_escalations ?? 0) + (ops?.open_support_cases ?? 0)) > 0 && (
                <span className="rounded-full bg-rose-500/20 px-1.5 py-0.5 text-[10px] text-rose-300">
                  {(ops?.open_escalations ?? 0) + (ops?.open_support_cases ?? 0)}
                </span>
              )}
              {key === 'intelligence' && (ops?.unassigned_sellers ?? 0) > 0 && (
                <span className="rounded-full bg-amber-500/20 px-1.5 py-0.5 text-[10px] text-amber-300">
                  {ops?.unassigned_sellers}
                </span>
              )}
            </button>
          );
        })}
      </div>

      {/* TAB 1: OVERVIEW */}
      {tab === 'overview' && overview && (
        <div className="space-y-5">
          {/* 6-Stage Funnel Cards */}
          <section>
            <p className="mb-2.5 text-xs font-bold uppercase tracking-wider text-muted-foreground">
              Live 6-Stage Merchant &amp; Service Funnel ({ops?.total_sellers ?? 0} businesses)
            </p>
            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 lg:grid-cols-3">
              {overview.stages.map((st) => {
                const meta = LIFECYCLE_STAGE_META[st.key] ?? LIFECYCLE_STAGE_META.business_setup;
                return (
                  <div key={st.key} className="rounded-2xl border border-border bg-card p-3.5">
                    <div className="flex items-center justify-between gap-2">
                      <span className={`rounded-full border px-2.5 py-0.5 text-[11px] font-bold ${meta.badgeClass}`}>
                        {st.sort_order}. {st.display_label}
                      </span>
                      <span className="text-xl font-extrabold text-foreground">{st.count}</span>
                    </div>
                    <p className="mt-2 text-[11px] text-muted-foreground">
                      <span className="font-semibold text-red-400">{st.overdue} overdue</span> •{' '}
                      <span className="font-semibold text-amber-300">{st.due_soon} due soon</span>
                    </p>
                  </div>
                );
              })}
            </div>
          </section>

          {/* Attention & Operations Metrics */}
          <section className="grid grid-cols-2 gap-3 sm:grid-cols-4">
            {[
              ['Overdue Attention', att?.overdue ?? 0, 'text-red-400'],
              ['Due Soon (Day 5)', att?.due_soon ?? 0, 'text-amber-300'],
              ['On Track', att?.on_track ?? 0, 'text-emerald-400'],
              ['Escalated / Support', att?.escalated ?? 0, 'text-rose-400'],
              ['Active Reps', ops?.active_representatives ?? 0, 'text-foreground'],
              ['Unassigned Sellers', ops?.unassigned_sellers ?? 0, 'text-amber-300'],
              ['Interactions (7d)', ops?.interactions_7d ?? 0, 'text-primary'],
              ['Config Version', `v${ops?.config_version ?? 1}`, 'text-foreground'],
            ].map(([lbl, val, cls]) => (
              <div key={String(lbl)} className="rounded-2xl border border-border bg-card p-3.5">
                <p className="text-[11px] font-semibold text-muted-foreground">{String(lbl)}</p>
                <p className={`mt-1 text-xl font-extrabold ${String(cls)}`}>{String(val)}</p>
              </div>
            ))}
          </section>
        </div>
      )}

      {/* TAB 2: REPRESENTATIVES & TERRITORIES */}
      {tab === 'representatives' && <AdminCsRepresentativesPanel onMutated={refreshAll} />}

      {/* TAB 3: INTELLIGENCE, UNASSIGNED QUEUE & PROTECTION */}
      {tab === 'intelligence' && intel && (
        <div className="space-y-6">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <h2 className="text-sm font-extrabold text-foreground">
              3-Tier CS &amp; Customer Lifecycle Intelligence
            </h2>
            <select
              value={daysWindow}
              onChange={(e) => setDaysWindow(Number(e.target.value))}
              className="h-9 rounded-full border border-input bg-card px-3 text-xs"
            >
              <option value={7}>Last 7 Days</option>
              <option value={30}>Last 30 Days</option>
              <option value={90}>Last 90 Days</option>
            </select>
          </div>

          {/* Tier 1: Representative Performance */}
          <section className="rounded-2xl border border-border bg-card p-4 text-xs">
            <h3 className="mb-3 font-extrabold text-foreground">1. Representative Performance &amp; Outcomes</h3>
            <div className="overflow-x-auto">
              <table className="w-full min-w-[600px] text-left">
                <thead className="border-b border-border text-[11px] text-muted-foreground">
                  <tr>
                    <th className="py-2 pr-3">Rep</th>
                    <th className="py-2 pr-3">Role</th>
                    <th className="py-2 pr-3">Assigned</th>
                    <th className="py-2 pr-3">Overdue</th>
                    <th className="py-2 pr-3">Interactions</th>
                    <th className="py-2 pr-3">Connected</th>
                    <th className="py-2 pr-3">Feedback</th>
                    <th className="py-2">Promo Active</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-border/60">
                  {intel.rep_performance.map((r) => (
                    <tr key={r.agent_user_id}>
                      <td className="py-2 pr-3 font-bold text-foreground">{r.cs_display_name}</td>
                      <td className="py-2 pr-3 text-muted-foreground">
                        {r.assignment_role === 'national_oversight' ? 'Oversight' : 'Operational'}
                      </td>
                      <td className="py-2 pr-3">{r.assigned_businesses}</td>
                      <td className="py-2 pr-3 font-semibold text-red-400">{r.overdue_items}</td>
                      <td className="py-2 pr-3">{r.interactions_period}</td>
                      <td className="py-2 pr-3">{r.reached_period}</td>
                      <td className="py-2 pr-3">{r.feedback_period}</td>
                      <td className="py-2 font-bold text-emerald-400">{r.promo_active_sellers}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </section>

          {/* Tier 2 & 3: Department Bottlenecks + Platform Feedback & Top Blockers */}
          <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <section className="rounded-2xl border border-border bg-card p-4 text-xs">
              <h3 className="mb-3 font-extrabold text-foreground">2. Stage Bottlenecks &amp; Dwell Time</h3>
              <div className="space-y-2">
                {intel.stage_bottlenecks.map((b) => (
                  <div key={b.stage} className="flex items-center justify-between rounded-xl bg-secondary/40 px-3 py-2">
                    <div>
                      <p className="font-bold text-foreground">{b.stage_label}</p>
                      <p className="text-[11px] text-muted-foreground">
                        Top group: {b.top_group?.replace(/_/g, ' ') || '—'} • Avg dwell {b.avg_days_in_stage}d
                      </p>
                    </div>
                    <div className="text-right">
                      <p className="font-extrabold text-foreground">{b.total}</p>
                      <p className="text-[10px] text-red-400">{b.overdue_count} overdue</p>
                    </div>
                  </div>
                ))}
              </div>
            </section>

            <section className="rounded-2xl border border-border bg-card p-4 text-xs">
              <h3 className="mb-3 font-extrabold text-foreground">3. Recurring Blockers &amp; Customer Feedback</h3>
              <div className="space-y-2">
                {intel.top_blockers.map((tb) => (
                  <div key={tb.blocker} className="flex items-center justify-between rounded-lg bg-secondary/40 px-2.5 py-1.5">
                    <span className="truncate text-foreground">{tb.blocker}</span>
                    <span className="ml-2 font-bold text-amber-300">{tb.affected_sellers}</span>
                  </div>
                ))}
                {intel.feedback_patterns.length > 0 && (
                  <div className="pt-2">
                    <p className="mb-1 text-[11px] font-bold text-muted-foreground">Feedback Themes</p>
                    <div className="flex flex-wrap gap-1.5">
                      {intel.feedback_patterns.map((fp) => (
                        <span key={fp.category} className="rounded-full bg-secondary px-2.5 py-0.5 text-[11px]">
                          {fp.category.replace(/_/g, ' ')}: <strong>{fp.count}</strong>
                        </span>
                      ))}
                    </div>
                  </div>
                )}
              </div>
            </section>
          </div>

          {/* UNASSIGNED SELLERS QUEUE + CUSTOMER PROTECTION CONTROL */}
          <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
            <section className="rounded-2xl border border-border bg-card p-4 text-xs">
              <h3 className="mb-2 flex items-center gap-1.5 font-extrabold text-foreground">
                <AlertTriangle className="size-4 text-amber-400" />
                Unassigned Business Queue ({intel.unassigned_sellers.length})
              </h3>
              {intel.unassigned_sellers.length === 0 ? (
                <p className="text-muted-foreground">Every merchant/service seller is covered cleanly by an active representative.</p>
              ) : (
                <div className="space-y-2">
                  {intel.unassigned_sellers.map((u) => (
                    <div key={u.user_id} className="flex flex-wrap items-center justify-between gap-2 rounded-xl bg-secondary/40 p-2.5">
                      <div>
                        <p className="font-bold text-foreground">{u.store_name || u.user_id}</p>
                        <p className="text-[11px] text-muted-foreground">
                          {u.location_label || 'No geo'} • {u.lifecycle_stage}
                        </p>
                      </div>
                      <div className="flex items-center gap-1.5">
                        <select
                          value={reassignTargetMap[u.user_id] ?? ''}
                          onChange={(e) =>
                            setReassignTargetMap((p) => ({ ...p, [u.user_id]: e.target.value }))
                          }
                          className="h-8 rounded-md border border-input bg-background px-2 text-[11px]"
                        >
                          <option value="">Assign rep…</option>
                          {activeReps.map((r) => (
                            <option key={r.agent_user_id} value={r.agent_user_id}>
                              {r.cs_display_name || r.display_name}
                            </option>
                          ))}
                        </select>
                        <Button
                          size="sm"
                          disabled={!reassignTargetMap[u.user_id] || reassignMutation.isPending}
                          onClick={() =>
                            reassignMutation.mutate({
                              targetId: u.user_id,
                              agentId: reassignTargetMap[u.user_id],
                            })
                          }
                        >
                          Assign
                        </Button>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </section>

            {/* Customer Protection & Opt-Out Control */}
            <section className="rounded-2xl border border-border bg-card p-4 text-xs">
              <h3 className="mb-2 flex items-center gap-1.5 font-extrabold text-foreground">
                <Lock className="size-4 text-amber-400" />
                Protected Accounts &amp; Opt-Outs ({intel.protected_and_opted_out.length})
              </h3>
              <div className="mb-3 space-y-2 rounded-xl bg-secondary/35 p-2.5">
                <Input
                  placeholder="Find seller/account to protect or unprotect…"
                  value={protectQuery}
                  onChange={(e) => setProtectQuery(e.target.value)}
                  className="h-8 text-xs"
                />
                <Input
                  placeholder="Protection reason (e.g. VIP founder-managed partner)"
                  value={protectReason}
                  onChange={(e) => setProtectReason(e.target.value)}
                  className="h-8 text-xs"
                />
                {protectCandidates.length > 0 && (
                  <div className="space-y-1">
                    {protectCandidates.slice(0, 4).map((c) => (
                      <div key={c.user_id} className="flex items-center justify-between rounded bg-card px-2 py-1.5">
                        <span>{c.store_name || c.display_name || c.email}</span>
                        <Button
                          size="sm"
                          variant="outline"
                          onClick={() => protectionMutation.mutate({ userId: c.user_id, isProtected: true })}
                        >
                          Mark Protected
                        </Button>
                      </div>
                    ))}
                  </div>
                )}
              </div>

              <div className="space-y-1.5">
                {intel.protected_and_opted_out.map((p) => (
                  <div key={p.user_id} className="flex items-center justify-between rounded-lg bg-secondary/40 px-2.5 py-1.5">
                    <div>
                      <span className="font-semibold text-foreground">{p.store_name || p.user_id}</span>
                      <span className="ml-2 text-[10px] text-muted-foreground">
                        {p.customer_opted_out ? 'Opted Out' : 'Protected'}
                        {p.protected_reason ? ` • ${p.protected_reason}` : ''}
                      </span>
                    </div>
                    {p.is_protected && (
                      <Button
                        size="sm"
                        variant="ghost"
                        onClick={() => protectionMutation.mutate({ userId: p.user_id, isProtected: false })}
                      >
                        Unprotect
                      </Button>
                    )}
                  </div>
                ))}
              </div>
            </section>
          </div>
        </div>
      )}

      {/* TAB 4: ESCALATIONS & SUPPORT CASES */}
      {tab === 'escalations' && (
        <div className="space-y-6 text-xs">
          <section className="space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 className="text-sm font-extrabold text-foreground">
                CS Escalations ({escalations.length})
              </h2>
              <select
                value={escStatusFilter}
                onChange={(e) => setEscStatusFilter(e.target.value)}
                className="h-9 rounded-full border border-input bg-card px-3 text-xs"
              >
                <option value="">All Statuses</option>
                <option value="open">Open</option>
                <option value="under_review">Under Review</option>
                <option value="assigned">Assigned</option>
                <option value="resolved">Resolved</option>
                <option value="closed">Closed</option>
              </select>
            </div>

            {escalations.length === 0 ? (
              <div className="rounded-2xl border bg-card p-5 text-muted-foreground">No escalations match filter.</div>
            ) : (
              <div className="grid grid-cols-1 gap-3 lg:grid-cols-2">
                {escalations.map((esc) => (
                  <div key={esc.id} className="rounded-2xl border border-border bg-card p-3.5">
                    <div className="flex items-start justify-between gap-2">
                      <div>
                        <p className="font-bold text-foreground">
                          {esc.case_number} • {esc.title}
                        </p>
                        <p className="text-[11px] text-muted-foreground">
                          Target: {esc.target_name || esc.target_email || '—'} • Raised by {esc.agent_name} •{' '}
                          {esc.priority.toUpperCase()}
                        </p>
                      </div>
                      <span className="rounded-full bg-rose-500/15 px-2 py-0.5 text-[10px] font-bold text-rose-300">
                        {esc.status}
                      </span>
                    </div>
                    <p className="mt-2 text-foreground">{esc.description}</p>
                    <Textarea
                      rows={2}
                      placeholder="Admin resolution notes…"
                      value={resolutionNotes[esc.id] ?? ''}
                      onChange={(e) =>
                        setResolutionNotes((p) => ({ ...p, [esc.id]: e.target.value }))
                      }
                      className="mt-2 text-xs"
                    />
                    <div className="mt-2 flex flex-wrap gap-1.5">
                      <Button
                        size="sm"
                        variant="outline"
                        disabled={resolveEscMutation.isPending}
                        onClick={() => resolveEscMutation.mutate({ id: esc.id, status: 'under_review' })}
                      >
                        Under Review
                      </Button>
                      <Button
                        size="sm"
                        disabled={resolveEscMutation.isPending}
                        onClick={() => resolveEscMutation.mutate({ id: esc.id, status: 'resolved' })}
                      >
                        Resolve &amp; Re-evaluate Stage
                      </Button>
                    </div>
                  </div>
                ))}
              </div>
            )}
          </section>

          <section className="space-y-3">
            <h2 className="text-sm font-extrabold text-foreground">
              Inbound Support Cases ({supportCases.length})
            </h2>
            <div className="grid grid-cols-1 gap-3 lg:grid-cols-2">
              {supportCases.map((sc) => (
                <div key={sc.id} className="rounded-2xl border border-border bg-card p-3.5">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <p className="font-bold text-foreground">
                        {sc.reference_code} • {sc.subject || sc.category}
                      </p>
                      <p className="text-[11px] text-muted-foreground">
                        {sc.contact_name || sc.store_name || 'Guest'} • {sc.contact_phone || sc.contact_email}
                      </p>
                    </div>
                    <span className="rounded-full bg-secondary px-2 py-0.5 text-[10px] font-bold">
                      {sc.status}
                    </span>
                  </div>
                  <p className="mt-2 text-muted-foreground">{sc.initial_message}</p>
                  {!['resolved', 'closed'].includes(sc.status) && (
                    <div className="mt-2 flex gap-1.5">
                      <Button
                        size="sm"
                        variant="outline"
                        onClick={() => supportMutation.mutate({ id: sc.id, status: 'in_progress' })}
                      >
                        In Progress
                      </Button>
                      <Button
                        size="sm"
                        onClick={() => supportMutation.mutate({ id: sc.id, status: 'resolved' })}
                      >
                        Resolve
                      </Button>
                    </div>
                  )}
                </div>
              ))}
            </div>
          </section>
        </div>
      )}

      {/* TAB 5: LIFECYCLE RULES, ATTENTION SLAs & GUIDE */}
      {tab === 'configuration' && <AdminCsLifecycleConfigPanel onMutated={refreshAll} />}
    </div>
  );
}
