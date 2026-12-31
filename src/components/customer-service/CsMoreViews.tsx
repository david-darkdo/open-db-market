import { useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  BookOpen,
  CalendarClock,
  CheckCircle2,
  ChevronDown,
  Headset,
  MapPin,
  Search,
  ShieldAlert,
  UserCheck,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import {
  completeCsFollowUp,
  fetchCsGuides,
  fetchCsMyEscalations,
  fetchCsMyFollowUps,
  fetchCsStageDirectory,
  fetchCsSupportCases,
  friendlyCsError,
  updateCsSupportCase,
  type CsWorkspaceSummary,
} from '@/lib/customer-service';
import { CsCustomerCard } from './CsCustomerCard';

interface CommonViewProps {
  summary: CsWorkspaceSummary;
  onSelectCustomer: (userId: string) => void;
  onRefreshSummary: () => void;
}

export function CustomerSupportMoreView({
  summary,
  onSelectCustomer,
  onRefreshSummary,
}: CommonViewProps) {
  const qc = useQueryClient();
  const [groupFilter, setGroupFilter] = useState<string>('');
  const [caseStatusFilter, setCaseStatusFilter] = useState<string>('');
  const [replyDrafts, setReplyDrafts] = useState<Record<string, string>>({});

  const { data: supportCases = [], isLoading: casesLoading } = useQuery({
    queryKey: ['cs-support-cases', caseStatusFilter],
    queryFn: () => fetchCsSupportCases(caseStatusFilter || null),
  });

  const { data: accountsRes, isLoading: accLoading } = useQuery({
    queryKey: ['cs-support-accounts', groupFilter],
    queryFn: () =>
      fetchCsStageDirectory({
        support_view: true,
        group: groupFilter || null,
        limit: 40,
      }),
  });

  const updateCaseMutation = useMutation({
    mutationFn: ({ id, status, note }: { id: string; status: string; note?: string }) =>
      updateCsSupportCase(id, status, note),
    onSuccess: (_data, vars) => {
      toast.success('Support ticket updated cleanly.');
      setReplyDrafts((prev) => ({ ...prev, [vars.id]: '' }));
      qc.invalidateQueries({ queryKey: ['cs-support-cases'] });
      qc.invalidateQueries({ queryKey: ['cs-support-accounts'] });
      onRefreshSummary();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h2 className="text-base font-extrabold text-foreground">Customer Support &amp; Relationship</h2>
          <p className="text-xs text-muted-foreground">
            Inbound help tickets, non-seller customer inquiries, escalations, and opt-outs.
          </p>
        </div>

        <select
          value={caseStatusFilter}
          onChange={(e) => setCaseStatusFilter(e.target.value)}
          className="h-9 rounded-full border border-input bg-card px-3 text-xs"
        >
          <option value="">All Support Tickets</option>
          <option value="new">New</option>
          <option value="open">Open</option>
          <option value="in_progress">In Progress</option>
          <option value="awaiting_customer">Awaiting Customer</option>
          <option value="escalated">Escalated</option>
          <option value="resolved">Resolved</option>
        </select>
      </div>

      {/* Inbound Support Tickets */}
      <section className="space-y-2.5">
        <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
          Inbound Support Cases ({supportCases.length})
        </p>

        {casesLoading ? (
          <div className="rounded-2xl border bg-card p-4 text-xs text-muted-foreground">
            Loading support tickets…
          </div>
        ) : supportCases.length === 0 ? (
          <div className="rounded-2xl border bg-card p-4 text-xs text-muted-foreground">
            No support cases match this filter.
          </div>
        ) : (
          <div className="grid grid-cols-1 gap-3 lg:grid-cols-2">
            {supportCases.map((sc) => (
              <div key={sc.id} className="rounded-2xl border border-border bg-card p-3.5 text-xs">
                <div className="flex items-start justify-between gap-2">
                  <div>
                    <p className="font-bold text-foreground">
                      {sc.reference_code} • {sc.subject || sc.category}
                    </p>
                    <p className="text-[11px] text-muted-foreground">
                      {sc.contact_name || sc.store_name || 'Guest'} • {sc.contact_phone || sc.contact_email || 'No contact'} •{' '}
                      {new Date(sc.created_at).toLocaleString()}
                    </p>
                  </div>
                  <span className="rounded-full bg-rose-500/15 px-2 py-0.5 text-[10px] font-bold text-rose-300">
                    {sc.status}
                  </span>
                </div>

                <p className="mt-2 rounded-xl bg-secondary/45 p-2.5 text-foreground">{sc.initial_message}</p>

                <div className="mt-2.5 space-y-2">
                  <Textarea
                    rows={2}
                    placeholder="Optional reply or resolution note to customer…"
                    value={replyDrafts[sc.id] ?? ''}
                    onChange={(e) => setReplyDrafts((p) => ({ ...p, [sc.id]: e.target.value }))}
                    className="text-xs"
                  />
                  <div className="flex flex-wrap items-center justify-between gap-2">
                    {sc.user_id && (
                      <Button size="sm" variant="outline" onClick={() => onSelectCustomer(sc.user_id!)}>
                        Open Customer Profile
                      </Button>
                    )}
                    <div className="flex flex-wrap gap-1.5">
                      <Button
                        size="sm"
                        variant="outline"
                        disabled={updateCaseMutation.isPending}
                        onClick={() =>
                          updateCaseMutation.mutate({
                            id: sc.id,
                            status: 'in_progress',
                            note: replyDrafts[sc.id],
                          })
                        }
                      >
                        In Progress
                      </Button>
                      <Button
                        size="sm"
                        disabled={updateCaseMutation.isPending}
                        onClick={() =>
                          updateCaseMutation.mutate({
                            id: sc.id,
                            status: 'resolved',
                            note: replyDrafts[sc.id],
                          })
                        }
                      >
                        Mark Resolved
                      </Button>
                    </div>
                  </div>
                </div>
              </div>
            ))}
          </div>
        )}
      </section>

      {/* Non-seller Customer & Special Relationships Directory */}
      <section className="space-y-3">
        <div className="flex flex-wrap items-center gap-1.5">
          <button
            type="button"
            onClick={() => setGroupFilter('')}
            className={`rounded-full border px-3 py-1 text-xs font-semibold ${
              groupFilter === ''
                ? 'border-primary bg-primary text-primary-foreground'
                : 'border-border bg-card text-muted-foreground'
            }`}
          >
            All Relationship Accounts
          </button>
          {summary.support_groups.map((grp) => (
            <button
              key={grp.group_key}
              type="button"
              onClick={() => setGroupFilter(grp.group_key)}
              className={`rounded-full border px-3 py-1 text-xs font-semibold ${
                groupFilter === grp.group_key
                  ? 'border-primary bg-primary text-primary-foreground'
                  : 'border-border bg-card text-muted-foreground hover:text-foreground'
              }`}
            >
              {grp.display_label} ({grp.count})
            </button>
          ))}
        </div>

        {accLoading ? (
          <div className="rounded-2xl border bg-card p-4 text-xs text-muted-foreground">
            Loading accounts…
          </div>
        ) : (
          <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
            {(accountsRes?.items ?? []).map((item) => (
              <CsCustomerCard
                key={item.user_id}
                item={item}
                csDisplayName={summary.identity.cs_display_name}
                onSelect={onSelectCustomer}
                onLaunchLogged={onRefreshSummary}
              />
            ))}
          </div>
        )}
      </section>
    </div>
  );
}

export function FollowUpsMoreView({ onSelectCustomer, onRefreshSummary }: Omit<CommonViewProps, 'summary'>) {
  const qc = useQueryClient();
  const [filter, setFilter] = useState<'all' | 'due_today' | 'overdue' | 'upcoming'>('all');

  const { data: items = [], isLoading } = useQuery({
    queryKey: ['cs-my-followups', filter],
    queryFn: () => fetchCsMyFollowUps(filter),
  });

  const completeMutation = useMutation({
    mutationFn: (id: string) => completeCsFollowUp(id, 'reached'),
    onSuccess: () => {
      toast.success('Follow-up completed cleanly.');
      qc.invalidateQueries({ queryKey: ['cs-my-followups'] });
      onRefreshSummary();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h2 className="text-base font-extrabold text-foreground">Scheduled Follow-ups</h2>
          <p className="text-xs text-muted-foreground">
            Callbacks and reminders linked directly to customer profiles.
          </p>
        </div>

        <div className="flex flex-wrap gap-1.5">
          {(
            [
              ['all', 'All'],
              ['overdue', 'Overdue'],
              ['due_today', 'Due Today'],
              ['upcoming', 'Upcoming'],
            ] as const
          ).map(([val, lbl]) => (
            <button
              key={val}
              type="button"
              onClick={() => setFilter(val)}
              className={`rounded-full border px-3 py-1 text-xs font-semibold ${
                filter === val
                  ? 'border-primary bg-primary text-primary-foreground'
                  : 'border-border bg-card text-muted-foreground'
              }`}
            >
              {lbl}
            </button>
          ))}
        </div>
      </div>

      {isLoading ? (
        <div className="rounded-2xl border bg-card p-5 text-xs text-muted-foreground">Loading follow-ups…</div>
      ) : items.length === 0 ? (
        <div className="rounded-2xl border bg-card p-5 text-xs text-muted-foreground">No follow-ups in this view.</div>
      ) : (
        <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
          {items.map((fu) => (
            <div key={fu.id} className="rounded-2xl border border-border bg-card p-3.5 text-xs">
              <div className="flex items-start justify-between gap-2">
                <div>
                  <p className="font-bold text-foreground">{fu.target_store || fu.target_name || 'Customer'}</p>
                  <p className="text-[11px] text-muted-foreground">
                    {fu.target_location || 'Location pending'} • {fu.target_phone || 'No phone'}
                  </p>
                </div>
                <span
                  className={`rounded-full px-2 py-0.5 text-[10px] font-bold ${
                    fu.is_overdue
                      ? 'bg-red-500/15 text-red-400'
                      : fu.is_due_today
                        ? 'bg-amber-500/15 text-amber-300'
                        : 'bg-secondary text-muted-foreground'
                  }`}
                >
                  {fu.status === 'completed'
                    ? 'Completed'
                    : fu.is_overdue
                      ? 'Overdue'
                      : fu.is_due_today
                        ? 'Due Today'
                        : fu.status}
                </span>
              </div>

              <p className="mt-2 font-medium text-foreground">{fu.reason}</p>
              <p className="mt-1 flex items-center gap-1 text-[11px] text-muted-foreground">
                <CalendarClock className="size-3.5 text-primary" />
                {new Date(fu.scheduled_at).toLocaleString()}
              </p>

              <div className="mt-3 flex flex-wrap gap-2">
                <Button size="sm" variant="outline" onClick={() => onSelectCustomer(fu.target_user_id)}>
                  Open Profile
                </Button>
                {fu.status === 'pending' && (
                  <Button
                    size="sm"
                    disabled={completeMutation.isPending}
                    onClick={() => completeMutation.mutate(fu.id)}
                  >
                    <CheckCircle2 className="size-3.5" /> Mark Complete
                  </Button>
                )}
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

export function EscalationsMoreView({ onSelectCustomer }: { onSelectCustomer: (id: string) => void }) {
  const { data: items = [], isLoading } = useQuery({
    queryKey: ['cs-my-escalations'],
    queryFn: fetchCsMyEscalations,
  });

  return (
    <div className="space-y-4">
      <div>
        <h2 className="text-base font-extrabold text-foreground">Escalations</h2>
        <p className="text-xs text-muted-foreground">
          Track escalated Coin settlement, showroom display, or policy cases handled with Command Center admins.
        </p>
      </div>

      {isLoading ? (
        <div className="rounded-2xl border bg-card p-5 text-xs text-muted-foreground">Loading escalations…</div>
      ) : items.length === 0 ? (
        <div className="rounded-2xl border bg-card p-5 text-xs text-muted-foreground">
          No escalations logged yet. You can raise an escalation directly from any customer profile.
        </div>
      ) : (
        <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
          {items.map((esc) => (
            <div key={esc.id} className="rounded-2xl border border-border bg-card p-3.5 text-xs">
              <div className="flex items-start justify-between gap-2">
                <div>
                  <p className="font-bold text-foreground">
                    <ShieldAlert className="mr-1 inline size-3.5 text-rose-400" />
                    {esc.case_number} • {esc.title}
                  </p>
                  <p className="text-[11px] text-muted-foreground">
                    {esc.target_name || 'Customer'} • {esc.priority.toUpperCase()} • {esc.category.replace('_', ' ')}
                  </p>
                </div>
                <span className="rounded-full bg-rose-500/15 px-2 py-0.5 text-[10px] font-bold text-rose-300">
                  {esc.status}
                </span>
              </div>

              <p className="mt-2 text-foreground">{esc.description}</p>
              {esc.resolution_notes && (
                <p className="mt-2 rounded-lg bg-emerald-500/10 p-2 text-[11px] text-emerald-300">
                  Resolution: {esc.resolution_notes}
                </p>
              )}

              {esc.target_user_id && (
                <div className="mt-3">
                  <Button size="sm" variant="outline" onClick={() => onSelectCustomer(esc.target_user_id!)}>
                    Open Customer Profile
                  </Button>
                </div>
              )}
            </div>
          ))}
        </div>
      )}
    </div>
  );
}

export function MyOverviewMoreView({ summary }: { summary: CsWorkspaceSummary }) {
  const { identity, overview, counters, stages } = summary;
  return (
    <div className="space-y-5">
      <div>
        <h2 className="text-base font-extrabold text-foreground">My Overview &amp; Territory</h2>
        <p className="text-xs text-muted-foreground">
          Personal activity summary and active territory scope for{' '}
          <span className="font-semibold text-foreground">{identity.cs_display_name || 'Representative'}</span>.
        </p>
      </div>

      {/* Territory Card */}
      <section className="rounded-2xl border border-border bg-card p-4 text-xs">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2 font-bold text-foreground">
            <MapPin className="size-4 text-primary" />
            <span>Territory Ownership &amp; Role</span>
          </div>
          <span className="rounded-full border border-primary/40 bg-primary/15 px-2.5 py-0.5 text-[11px] font-bold text-primary">
            {identity.assignment_role === 'national_oversight'
              ? 'National Oversight'
              : 'Operational Territory Owner'}
          </span>
        </div>

        <div className="mt-3 grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-4">
          <div className="rounded-xl bg-secondary/50 p-2.5">
            <p className="text-[10px] font-bold uppercase text-muted-foreground">Countries</p>
            <p className="mt-0.5 font-semibold text-foreground">
              {identity.country_codes.join(', ') || 'None'}
            </p>
          </div>
          <div className="rounded-xl bg-secondary/50 p-2.5">
            <p className="text-[10px] font-bold uppercase text-muted-foreground">States / Regions</p>
            <p className="mt-0.5 font-semibold text-foreground">
              {identity.assignment_role === 'national_oversight'
                ? 'All National States'
                : identity.region_names.length > 0
                  ? identity.region_names.join(', ')
                  : 'All in Country'}
            </p>
          </div>
          <div className="rounded-xl bg-secondary/50 p-2.5">
            <p className="text-[10px] font-bold uppercase text-muted-foreground">Cities</p>
            <p className="mt-0.5 font-semibold text-foreground">
              {identity.city_names.length > 0 ? identity.city_names.join(', ') : 'All Cities in Scope'}
            </p>
          </div>
          <div className="rounded-xl bg-secondary/50 p-2.5">
            <p className="text-[10px] font-bold uppercase text-muted-foreground">Localities / Areas</p>
            <p className="mt-0.5 font-semibold text-foreground">
              {(identity.locality_names?.length ?? 0) > 0
                ? identity.locality_names!.join(', ')
                : 'All Localities'}
            </p>
          </div>
        </div>
      </section>

      {/* Personal Activity Metrics */}
      <section className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        {[
          ['Businesses in Scope', overview.in_scope_businesses, UserCheck],
          ['Interactions (7d / 30d)', `${overview.interactions_7d} / ${overview.interactions_30d}`, Headset],
          ['Connected (30d)', overview.reached_30d, CheckCircle2],
          ['Overdue Attention', counters.overdue_total, AlertTriangle],
          ['Due Soon (Warning)', counters.due_soon_total, CalendarClock],
          ['Unread Alerts', counters.unread_total, ShieldAlert],
          ['Feedback Logged (30d)', overview.feedback_30d, BookOpen],
          ['Completed Follow-ups', overview.completed_follow_ups_30d, CheckCircle2],
        ].map(([label, val, Icon]) => {
          const MetricIcon = Icon as any;
          return (
            <div key={String(label)} className="rounded-2xl border border-border bg-card p-3.5">
              <div className="flex items-center justify-between text-muted-foreground">
                <span className="text-[11px] font-semibold">{String(label)}</span>
                <MetricIcon className="size-4 text-primary" />
              </div>
              <p className="mt-1.5 text-xl font-extrabold text-foreground">{String(val)}</p>
            </div>
          );
        })}
      </section>

      {/* Stage Health Breakdown */}
      <section className="rounded-2xl border border-border bg-card p-4">
        <p className="mb-3 text-xs font-bold uppercase tracking-wider text-muted-foreground">
          In-Scope Lifecycle Stage Distribution
        </p>
        <div className="grid grid-cols-1 gap-2 sm:grid-cols-2 lg:grid-cols-3">
          {stages.map((st) => (
            <div key={st.key} className="rounded-xl border border-border/70 bg-secondary/40 p-3 text-xs">
              <div className="flex items-center justify-between font-bold text-foreground">
                <span>{st.display_label}</span>
                <span>{st.total_count}</span>
              </div>
              <p className="mt-1 text-[11px] text-muted-foreground">
                {st.overdue_count} overdue • {st.due_soon_count} due soon • {st.unread_count} unread
              </p>
            </div>
          ))}
        </div>
      </section>
    </div>
  );
}

function renderGuideContent(content: string) {
  const renderInline = (text: string) =>
    text.split(/(\*\*.*?\*\*)/g).map((part, index) =>
      part.startsWith('**') && part.endsWith('**') ? (
        <strong key={index} className="font-bold text-foreground">{part.slice(2, -2)}</strong>
      ) : (
        part
      ),
    );

  return content.split(/\n{2,}/).map((block, index) => {
    const lines = block.split('\n').filter(Boolean);
    const isBulleted = lines.every((line) => /^-\s/.test(line));
    const isNumbered = lines.every((line) => /^\d+\.\s/.test(line));

    if (isBulleted) {
      return (
        <ul key={index} className="ml-4 list-disc space-y-1.5 marker:text-primary">
          {lines.map((line, lineIndex) => (
            <li key={lineIndex} className="pl-1">{renderInline(line.replace(/^-\s/, ''))}</li>
          ))}
        </ul>
      );
    }

    if (isNumbered) {
      return (
        <ol key={index} className="ml-4 list-decimal space-y-1.5 marker:font-bold marker:text-primary">
          {lines.map((line, lineIndex) => (
            <li key={lineIndex} className="pl-1">{renderInline(line.replace(/^\d+\.\s/, ''))}</li>
          ))}
        </ol>
      );
    }

    return (
      <p key={index} className="leading-6">
        {renderInline(lines.join(' '))}
      </p>
    );
  });
}

export function SettingsAndGuideMoreView({ summary }: { summary: CsWorkspaceSummary }) {
  const [search, setSearch] = useState('');
  const [categoryFilter, setCategoryFilter] = useState('');

  const { data: guides = [], isLoading, error } = useQuery({
    queryKey: ['cs-internal-guides'],
    queryFn: fetchCsGuides,
  });

  const filtered = guides.filter((g) => {
    if (categoryFilter && g.category !== categoryFilter) return false;
    if (!search.trim()) return true;
    const q = search.toLowerCase();
    return (
      g.title.toLowerCase().includes(q) ||
      g.summary.toLowerCase().includes(q) ||
      g.content_md.toLowerCase().includes(q)
    );
  });

  return (
    <div className="space-y-5">
      <header className="rounded-2xl border border-border bg-gradient-to-br from-primary/10 via-card to-card p-4 sm:p-5">
        <div className="flex items-start gap-3">
          <div className="rounded-xl border border-primary/20 bg-primary/10 p-2.5 text-primary">
            <BookOpen className="size-5" />
          </div>
          <div className="min-w-0 flex-1">
            <div className="flex flex-wrap items-center gap-2">
              <h2 className="text-base font-extrabold text-foreground">Customer Service Guide</h2>
              <span className="rounded-full border border-primary/25 bg-primary/10 px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide text-primary">
                Representative handbook
              </span>
            </div>
            <p className="mt-1 max-w-3xl text-xs leading-5 text-muted-foreground">
              A practical guide to your customer queues, lifecycle stages, daily tasks and operating rules. Start with the lifecycle, then use the topic filters whenever you need help.
            </p>
          </div>
        </div>
      </header>

      <section className="rounded-2xl border border-border bg-card p-3.5 text-xs">
        <div className="flex items-center gap-2 font-bold text-foreground">
          <CheckCircle2 className="size-4 text-primary" />
          Current workspace timing
        </div>
        <div className="mt-2 flex flex-wrap gap-2 text-[11px]">
          <span className="rounded-full bg-secondary px-2.5 py-1">
            Attention interval: <strong>{summary.settings_attention.default_interval_days} days</strong>
          </span>
          <span className="rounded-full bg-amber-500/15 px-2.5 py-1 text-amber-300">
            Due-soon warning: <strong>Day {summary.settings_attention.due_soon_day}</strong>
          </span>
          <span className="rounded-full bg-red-500/15 px-2.5 py-1 text-red-400">
            Overdue: <strong>Day {summary.settings_attention.overdue_day}</strong>
          </span>
          <span className="rounded-full bg-secondary px-2.5 py-1">
            Stage movement: <strong>Automatic</strong>
          </span>
        </div>
      </section>

      <div className="flex flex-wrap items-center gap-2">
        <div className="relative min-w-[200px] flex-1">
          <Search className="pointer-events-none absolute left-3 top-1/2 size-3.5 -translate-y-1/2 text-muted-foreground" />
          <Input
            placeholder="Search the guide…"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            className="h-10 rounded-full pl-8 text-xs"
          />
        </div>
        <select
          value={categoryFilter}
          onChange={(e) => setCategoryFilter(e.target.value)}
          className="h-10 rounded-full border border-input bg-card px-3 text-xs"
          aria-label="Filter guide topics"
        >
          <option value="">All Topics</option>
          <option value="lifecycle">6-Stage Lifecycle</option>
          <option value="statuses">Statuses &amp; Contact Restrictions</option>
          <option value="coin_economy">Listings, Wallet &amp; Zitro Coins</option>
          <option value="communication">Profiles, Interactions &amp; Daily Workflow</option>
          <option value="territory">Territory &amp; Oversight</option>
          <option value="escalation">Support &amp; Escalations</option>
        </select>
      </div>

      {isLoading ? (
        <div className="rounded-2xl border bg-card p-6 text-xs text-muted-foreground">Loading the representative guide…</div>
      ) : error ? (
        <div className="rounded-2xl border border-rose-500/30 bg-rose-500/10 p-4 text-xs text-rose-300">
          The guide could not be loaded. Refresh the workspace and try again.
        </div>
      ) : filtered.length === 0 ? (
        <div className="rounded-2xl border bg-card p-6 text-center text-xs text-muted-foreground">
          No guide articles match your search. Try another keyword or choose All Topics.
        </div>
      ) : (
        <article className="space-y-3">
          <div className="flex items-center justify-between gap-2 px-1">
            <p className="text-[11px] font-bold uppercase tracking-wider text-muted-foreground">Guide articles</p>
            <span className="text-[11px] text-muted-foreground">{filtered.length} {filtered.length === 1 ? 'article' : 'articles'}</span>
          </div>
          {filtered.map((g, index) => (
            <details
              key={g.id}
              open={index === 0 && !search && !categoryFilter}
              className="group overflow-hidden rounded-2xl border border-border bg-card"
            >
              <summary className="flex cursor-pointer list-none items-start gap-3 p-3.5 transition hover:bg-secondary/35 [&::-webkit-details-marker]:hidden sm:p-4">
                <span className="mt-0.5 flex size-7 shrink-0 items-center justify-center rounded-lg bg-primary/10 text-xs font-extrabold text-primary">
                  {index + 1}
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block text-sm font-bold text-foreground">{g.title}</span>
                  {g.summary && <span className="mt-1 block text-xs leading-5 text-muted-foreground">{g.summary}</span>}
                  <span className="mt-2 inline-flex rounded-full bg-secondary px-2 py-0.5 text-[10px] font-bold uppercase tracking-wide text-muted-foreground">
                    {g.category.replace('_', ' ')}
                  </span>
                </span>
                <ChevronDown className="mt-1 size-4 shrink-0 text-muted-foreground transition group-open:rotate-180" />
              </summary>
              <div className="space-y-3 border-t border-border bg-background/40 px-4 py-4 text-xs text-muted-foreground sm:px-5 sm:py-5">
                {renderGuideContent(g.content_md)}
              </div>
            </details>
          ))}
        </article>
      )}
    </div>
  );
}
