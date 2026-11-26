import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { keepPreviousData, useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  AlertTriangle,
  BadgeAlert,
  BadgeCheck,
  Calendar,
  Check,
  CheckCircle2,
  Clock,
  CreditCard,
  ExternalLink,
  FileCheck,
  FileText,
  Filter,
  Flame,
  HeadphonesIcon,
  HelpCircle,
  History,
  Layers,
  MapPin,
  MessageCircle,
  Phone,
  RefreshCw,
  Search,
  Send,
  Shield,
  ShieldAlert,
  Sparkles,
  User,
  UserCheck,
  Users,
  X,
  Zap,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { pageHead } from '@/lib/seo';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import {
  CS_DIRECTORIES,
  CS_ESCALATION_CATEGORIES,
  CS_FEEDBACK_CATEGORIES,
  CS_OUTCOMES,
  CS_STATUS_META,
  CS_TEMPLATES,
  CS_AGENT_INTRO_KEY,
  buildCsWhatsAppMessage,
  useMyCustomerServiceIdentity,
  completeness,
  completeFollowUp,
  fetchContactHistory,
  fetchCsOverviewMetrics,
  fetchDirectory,
  fetchInspectionHistory,
  fetchMyEscalations,
  fetchMyFollowUps,
  inspectionChecklist,
  logContact,
  raiseEscalation,
  recordFeedback,
  fetchFeedbackHistory,
  recordInspection,
  regionLabel,
  scheduleFollowUp,
  telUrl,
  updateCsStatus,
  useMyCustomerServiceAccess,
  whatsappChatUrl,
  type CsChannel,
  type CsDirectory,
  type CsDirectoryRow,
  type CsEscalationCategory,
  type CsEscalationItem,
  type CsFeedbackCategory,
  type CsFollowUpItem,
  type CsInspectionItem,
  type CsOutcome,
  type CsWorkflowStatus,
} from '@/lib/customer-service';

export const Route = createFileRoute('/_authenticated/customer-service')({
  head: () => pageHead('Customer Service Workspace', 'Dedicated Customer Service representative operations and business care.', { noindex: true }),
  component: CustomerServicePage,
});

const PAGE_SIZE = 25;
type WorkspaceTab = 'overview' | 'queue' | 'follow_ups' | 'escalations';

function CustomerServicePage() {
  const qc = useQueryClient();
  const access = useMyCustomerServiceAccess();
  const [activeTab, setActiveTab] = useState<WorkspaceTab>('queue');

  // Directory filter state
  const [dir, setDir] = useState<CsDirectory>('product_merchant');
  const [q, setQ] = useState('');
  const [statusFilter, setStatusFilter] = useState<string>('');
  const [page, setPage] = useState(0);

  // Active business detail modal/drawer
  const [selectedRow, setSelectedRow] = useState<CsDirectoryRow | null>(null);
  const [activeActionModal, setActiveActionModal] = useState<
    'inspect' | 'contact' | 'followup' | 'subscription' | 'escalate' | 'feedback' | null
  >(null);

  // Follow-ups filter state
  const [followUpFilter, setFollowUpFilter] = useState<'all' | 'due_today' | 'overdue' | 'upcoming'>('all');

  // Overview metrics query
  const metrics = useQuery({
    queryKey: ['cs-overview-metrics'],
    enabled: !!access.data?.is_agent,
    queryFn: fetchCsOverviewMetrics,
    refetchInterval: 60_000,
  });

  // Directory list query
  const list = useQuery({
    queryKey: ['cs-directory', dir, q, statusFilter, page],
    enabled: !!access.data?.is_agent && activeTab === 'queue',
    placeholderData: keepPreviousData,
    queryFn: () => fetchDirectory(dir, q.trim(), statusFilter || null, PAGE_SIZE, page * PAGE_SIZE),
  });

  // Follow ups query
  const followUps = useQuery({
    queryKey: ['cs-my-follow-ups', followUpFilter],
    enabled: !!access.data?.is_agent && activeTab === 'follow_ups',
    queryFn: () => fetchMyFollowUps(followUpFilter),
  });

  // Escalations query
  const escalations = useQuery({
    queryKey: ['cs-my-escalations'],
    enabled: !!access.data?.is_agent && activeTab === 'escalations',
    queryFn: fetchMyEscalations,
  });

  if (access.isLoading) {
    return (
      <main className="mx-auto max-w-5xl p-6 text-sm text-muted-foreground flex items-center justify-center min-h-[50vh]">
        <RefreshCw className="size-5 animate-spin mr-2" /> Initializing Customer Service Workspace…
      </main>
    );
  }

  if (!access.data?.is_agent) {
    return (
      <main className="mx-auto max-w-2xl p-8 text-center mt-12 bg-card rounded-2xl border shadow-xs">
        <HeadphonesIcon className="mx-auto size-12 text-muted-foreground" />
        <h1 className="mt-4 text-xl font-bold">Customer Service Access Required</h1>
        <p className="mt-2 text-sm text-muted-foreground leading-relaxed">
          Your account is not currently assigned an active Customer Service role with designated geographical coverage.
        </p>
        <div className="mt-6 p-4 rounded-xl bg-secondary/50 text-xs text-muted-foreground">
          If you are an appointed Customer Service representative, please request the founder or platform administrator to grant your operational coverage in the Founder Command Center.
        </div>
      </main>
    );
  }

  const rows = list.data ?? [];
  const total = rows[0]?.total_count ?? 0;
  const scopeText = [
    access.data.country_codes.join(', '),
    ...access.data.region_names,
    ...access.data.city_names,
  ].filter(Boolean).join(' · ');

  const handleOpenAction = (row: CsDirectoryRow, modal: 'inspect' | 'contact' | 'followup' | 'subscription' | 'escalate' | 'feedback') => {
    setSelectedRow(row);
    setActiveActionModal(modal);
  };

  const handleCloseModal = () => {
    setActiveActionModal(null);
  };

  const m = metrics.data;

  return (
    <main className="mx-auto max-w-5xl space-y-6 p-4 pb-20">
      {/* Top Header */}
      <header className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 border-b pb-4">
        <div>
          <h1 className="flex items-center gap-2.5 text-2xl font-black tracking-tight">
            <HeadphonesIcon className="size-6 text-primary" />
            <span>Customer Service Workspace</span>
          </h1>
          <p className="mt-1 flex flex-wrap items-center gap-1.5 text-xs text-muted-foreground">
            <MapPin className="size-3.5 text-primary" />
            <span className="font-semibold text-foreground">Operational Coverage:</span>
            <span>{scopeText || 'Unrestricted / All Regions'}</span>
          </p>
        </div>

        <div className="flex items-center gap-2">
          <Button
            size="sm"
            variant="outline"
            onClick={() => {
              void qc.invalidateQueries({ queryKey: ['cs-overview-metrics'] });
              void qc.invalidateQueries({ queryKey: ['cs-directory'] });
              void qc.invalidateQueries({ queryKey: ['cs-my-follow-ups'] });
              void qc.invalidateQueries({ queryKey: ['cs-my-escalations'] });
              toast.success('Workspace updated');
            }}
            className="text-xs h-8"
          >
            <RefreshCw className="size-3.5 mr-1" /> Refresh Work
          </Button>
        </div>
      </header>

      {/* Primary KPI Strip */}
      {m && (
        <section aria-label="Department Overview Strip" className="grid grid-cols-2 sm:grid-cols-4 lg:grid-cols-6 gap-2.5">
          <div className="rounded-xl border bg-card p-3 shadow-xs">
            <span className="text-[11px] font-medium text-muted-foreground block">Assigned Scope</span>
            <span className="text-xl font-black text-foreground mt-0.5 block">{m.total_assigned_scope}</span>
            <span className="text-[10px] text-muted-foreground">Accounts in jurisdiction</span>
          </div>

          <div className="rounded-xl border bg-card p-3 shadow-xs">
            <span className="text-[11px] font-medium text-amber-600 dark:text-amber-400 block flex items-center gap-1">
              <Clock className="size-3" /> Awaiting Review
            </span>
            <span className="text-xl font-black text-foreground mt-0.5 block">{m.awaiting_review}</span>
            <span className="text-[10px] text-muted-foreground">Needs first inspection</span>
          </div>

          <div className="rounded-xl border bg-card p-3 shadow-xs">
            <span className="text-[11px] font-medium text-red-600 dark:text-red-400 block flex items-center gap-1">
              <AlertTriangle className="size-3" /> Incomplete
            </span>
            <span className="text-xl font-black text-destructive mt-0.5 block">{m.incomplete_showrooms}</span>
            <span className="text-[10px] text-muted-foreground">Has deficiencies / &lt;3 products</span>
          </div>

          <div className="rounded-xl border bg-card p-3 shadow-xs">
            <span className="text-[11px] font-medium text-emerald-600 dark:text-emerald-400 block flex items-center gap-1">
              <CheckCircle2 className="size-3" /> Showrooms Done
            </span>
            <span className="text-xl font-black text-emerald-600 dark:text-emerald-400 mt-0.5 block">{m.showrooms_completed}</span>
            <span className="text-[10px] text-muted-foreground">Passed 3-product rule</span>
          </div>

          <div className="rounded-xl border bg-card p-3 shadow-xs">
            <span className="text-[11px] font-medium text-blue-600 dark:text-blue-400 block flex items-center gap-1">
              <CreditCard className="size-3" /> Sub. Interested
            </span>
            <span className="text-xl font-black text-blue-600 dark:text-blue-400 mt-0.5 block">{m.subscription_interested}</span>
            <span className="text-[10px] text-muted-foreground">{m.awaiting_payment} awaiting payment</span>
          </div>

          <div className="rounded-xl border bg-card p-3 shadow-xs">
            <span className="text-[11px] font-medium text-purple-600 dark:text-purple-400 block flex items-center gap-1">
              <Calendar className="size-3" /> Due Today
            </span>
            <span className="text-xl font-black text-purple-600 dark:text-purple-400 mt-0.5 block">{m.follow_ups_due_today}</span>
            <span className="text-[10px] text-destructive font-semibold">{m.overdue_follow_ups} overdue</span>
          </div>
        </section>
      )}

      {/* Primary Workspace Navigation Tabs */}
      <div className="flex items-center gap-2 border-b pb-2 overflow-x-auto">
        <button
          type="button"
          onClick={() => setActiveTab('queue')}
          className={`flex items-center gap-2 rounded-lg px-4 py-2 text-xs font-bold transition whitespace-nowrap ${
            activeTab === 'queue'
              ? 'bg-primary text-primary-foreground shadow-xs'
              : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
          }`}
        >
          <Users className="size-4" />
          <span>Business Queue ({total})</span>
        </button>

        <button
          type="button"
          onClick={() => setActiveTab('follow_ups')}
          className={`flex items-center gap-2 rounded-lg px-4 py-2 text-xs font-bold transition whitespace-nowrap ${
            activeTab === 'follow_ups'
              ? 'bg-primary text-primary-foreground shadow-xs'
              : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
          }`}
        >
          <Calendar className="size-4" />
          <span>Follow-ups Queue</span>
          {m && m.follow_ups_due_today > 0 && (
            <span className="rounded-full bg-destructive text-destructive-foreground px-1.5 py-0.2 text-[10px]">
              {m.follow_ups_due_today}
            </span>
          )}
        </button>

        <button
          type="button"
          onClick={() => setActiveTab('escalations')}
          className={`flex items-center gap-2 rounded-lg px-4 py-2 text-xs font-bold transition whitespace-nowrap ${
            activeTab === 'escalations'
              ? 'bg-primary text-primary-foreground shadow-xs'
              : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
          }`}
        >
          <ShieldAlert className="size-4" />
          <span>Escalations</span>
          {m && m.open_escalations > 0 && (
            <span className="rounded-full bg-amber-500 text-white px-1.5 py-0.2 text-[10px]">
              {m.open_escalations}
            </span>
          )}
        </button>
      </div>

      {/* Tab 1: Business Queue */}
      {activeTab === 'queue' && (
        <section className="space-y-4">
          {/* Controls Strip: Directory Switcher, Search, Status Filter */}
          <div className="flex flex-col sm:flex-row items-stretch sm:items-center justify-between gap-3">
            <div role="tablist" className="grid grid-cols-3 gap-1 rounded-xl bg-secondary p-1 max-w-md">
              {CS_DIRECTORIES.map((d) => (
                <button
                  key={d.id}
                  role="tab"
                  aria-selected={dir === d.id}
                  type="button"
                  onClick={() => {
                    setDir(d.id);
                    setPage(0);
                  }}
                  className={`rounded-lg px-3 py-1.5 text-xs font-bold transition text-center ${
                    dir === d.id ? 'bg-background text-foreground shadow-xs' : 'text-muted-foreground hover:text-foreground'
                  }`}
                >
                  {d.label}
                </button>
              ))}
            </div>

            <div className="flex flex-wrap items-center gap-2 flex-1 sm:justify-end">
              <div className="relative min-w-[200px] flex-1 sm:max-w-xs">
                <Search className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
                <Input
                  aria-label="Search directory"
                  placeholder="Search business, owner, phone, city..."
                  value={q}
                  onChange={(e) => {
                    setQ(e.target.value);
                    setPage(0);
                  }}
                  className="pl-9 h-9 text-xs"
                />
              </div>

              <select
                aria-label="Filter by Customer Service status"
                value={statusFilter}
                onChange={(e) => {
                  setStatusFilter(e.target.value);
                  setPage(0);
                }}
                className="h-9 rounded-md border bg-background px-3 text-xs font-medium"
              >
                <option value="">All Statuses ({total})</option>
                {Object.entries(CS_STATUS_META).map(([statusKey, meta]) => (
                  <option key={statusKey} value={statusKey}>
                    {meta.label}
                  </option>
                ))}
              </select>
            </div>
          </div>

          {list.error && <p role="alert" className="text-sm text-destructive">{parseDbError(list.error).message}</p>}
          {list.isLoading && <p className="text-sm text-muted-foreground py-4 text-center">Loading assigned accounts…</p>}

          {/* Directory Rows */}
          <ul className="divide-y rounded-2xl border bg-card shadow-xs">
            {rows.map((r) => (
              <BusinessQueueCard
                key={r.user_id}
                row={r}
                onAction={(action) => handleOpenAction(r, action)}
              />
            ))}

            {!list.isLoading && rows.length === 0 && !list.error && (
              <li className="px-6 py-12 text-center text-sm text-muted-foreground">
                <Users className="mx-auto size-8 text-muted-foreground/50 mb-2" />
                <p className="font-semibold text-foreground">No accounts match the current filter in your coverage area.</p>
                <p className="text-xs text-muted-foreground mt-1">Try broadening your search term or selecting "All Statuses".</p>
              </li>
            )}
          </ul>

          {total > PAGE_SIZE && (
            <div className="flex items-center justify-between text-xs text-muted-foreground pt-2">
              <Button size="sm" variant="outline" disabled={page === 0} onClick={() => setPage(page - 1)}>
                Previous
              </Button>
              <span>
                Page {page + 1} of {Math.ceil(total / PAGE_SIZE)} ({total} accounts)
              </span>
              <Button size="sm" variant="outline" disabled={(page + 1) * PAGE_SIZE >= total} onClick={() => setPage(page + 1)}>
                Next
              </Button>
            </div>
          )}
        </section>
      )}

      {/* Tab 2: Follow-ups Queue */}
      {activeTab === 'follow_ups' && (
        <section className="space-y-4">
          <div className="flex items-center justify-between gap-3 flex-wrap">
            <h2 className="text-base font-bold flex items-center gap-2">
              <Calendar className="size-4 text-primary" />
              <span>Scheduled Follow-ups</span>
            </h2>

            <div className="flex items-center gap-1.5">
              {(
                [
                  { id: 'all', label: 'All' },
                  { id: 'due_today', label: 'Due Today' },
                  { id: 'overdue', label: 'Overdue' },
                  { id: 'upcoming', label: 'Upcoming' },
                ] as const
              ).map((f) => (
                <button
                  key={f.id}
                  type="button"
                  onClick={() => setFollowUpFilter(f.id)}
                  className={`rounded-full px-3 py-1 text-xs font-bold transition ${
                    followUpFilter === f.id
                      ? 'bg-primary text-primary-foreground'
                      : 'bg-secondary text-muted-foreground hover:text-foreground'
                  }`}
                >
                  {f.label}
                </button>
              ))}
            </div>
          </div>

          <FollowUpsList items={followUps.data ?? []} isLoading={followUps.isLoading} onRefresh={() => void followUps.refetch()} />
        </section>
      )}

      {/* Tab 3: Escalations Tracker */}
      {activeTab === 'escalations' && (
        <section className="space-y-4">
          <div className="flex items-center justify-between gap-3 flex-wrap">
            <h2 className="text-base font-bold flex items-center gap-2">
              <ShieldAlert className="size-4 text-destructive" />
              <span>My Raised Escalation Cases</span>
            </h2>

            <Button
              size="sm"
              onClick={() => {
                setSelectedRow(null);
                setActiveActionModal('escalate');
              }}
              className="text-xs h-8"
            >
              Raise New Escalation
            </Button>
          </div>

          <EscalationsList items={escalations.data ?? []} isLoading={escalations.isLoading} />
        </section>
      )}

      {/* MODALS */}
      {selectedRow && activeActionModal === 'inspect' && (
        <ShowroomInspectionModal
          row={selectedRow}
          onClose={handleCloseModal}
          onInspectionSaved={() => {
            void qc.invalidateQueries({ queryKey: ['cs-directory'] });
            void qc.invalidateQueries({ queryKey: ['cs-overview-metrics'] });
            handleCloseModal();
          }}
        />
      )}

      {selectedRow && activeActionModal === 'contact' && (
        <ContactInteractionModal
          row={selectedRow}
          onClose={handleCloseModal}
          onContactLogged={() => {
            void qc.invalidateQueries({ queryKey: ['cs-directory'] });
            void qc.invalidateQueries({ queryKey: ['cs-overview-metrics'] });
            handleCloseModal();
          }}
        />
      )}

      {selectedRow && activeActionModal === 'followup' && (
        <ScheduleFollowUpModal
          row={selectedRow}
          onClose={handleCloseModal}
          onScheduled={() => {
            void qc.invalidateQueries({ queryKey: ['cs-directory'] });
            void qc.invalidateQueries({ queryKey: ['cs-my-follow-ups'] });
            void qc.invalidateQueries({ queryKey: ['cs-overview-metrics'] });
            handleCloseModal();
          }}
        />
      )}

      {selectedRow && activeActionModal === 'subscription' && (
        <SubscriptionEducationModal
          row={selectedRow}
          onClose={handleCloseModal}
          onStatusUpdated={() => {
            void qc.invalidateQueries({ queryKey: ['cs-directory'] });
            void qc.invalidateQueries({ queryKey: ['cs-overview-metrics'] });
            handleCloseModal();
          }}
        />
      )}

      {activeActionModal === 'escalate' && (
        <RaiseEscalationModal
          initialTargetId={selectedRow?.user_id}
          initialBusinessName={selectedRow?.store_name || selectedRow?.display_name}
          onClose={handleCloseModal}
          onEscalationRaised={() => {
            void qc.invalidateQueries({ queryKey: ['cs-my-escalations'] });
            void qc.invalidateQueries({ queryKey: ['cs-overview-metrics'] });
            handleCloseModal();
          }}
        />
      )}

      {selectedRow && activeActionModal === 'feedback' && (
        <CustomerFeedbackModal
          row={selectedRow}
          onClose={handleCloseModal}
          onFeedbackSaved={() => {
            void qc.invalidateQueries({ queryKey: ['cs-feedback-history', selectedRow.user_id] });
          }}
        />
      )}
    </main>
  );
}

// ------------------------------------------------------------------------
// SUB-COMPONENTS
// ------------------------------------------------------------------------

function BusinessQueueCard({
  row,
  onAction,
}: {
  row: CsDirectoryRow;
  onAction: (action: 'inspect' | 'contact' | 'followup' | 'subscription' | 'escalate' | 'feedback') => void;
}) {
  const checks = inspectionChecklist(row);
  const score = completeness(checks);
  const name = row.store_name || row.display_name || row.email || 'Unnamed account';
  const statusMeta = CS_STATUS_META[row.cs_status] ?? { label: row.cs_status, variant: 'outline' };

  return (
    <li className="p-4 hover:bg-secondary/20 transition space-y-3">
      {/* Top Line: Name, Badges, Completeness */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
        <div className="min-w-0">
          <div className="flex items-center gap-2 flex-wrap">
            <span className="font-bold text-sm text-foreground truncate">{name}</span>

            {/* Primary workflow state */}
            <span className="rounded-full px-2.5 py-0.5 text-[10px] font-extrabold uppercase bg-secondary text-foreground border">
              {statusMeta.label}
            </span>
            {/* Contact activity remains distinct from the primary workflow state. */}
            {row.last_contact_at && (
              <span className="rounded-full border border-sky-500/20 bg-sky-500/10 px-2 py-0.5 text-[10px] font-bold text-sky-700 dark:text-sky-300">
                {row.last_outcome === 'no_answer' || row.last_outcome === 'wrong_number' || row.last_outcome === 'attempted' ? 'CONTACT ATTEMPTED' : 'CONTACTED'}
              </span>
            )}

            {/* Verified subscription tier and actual plan */}
            <span className={`rounded-full px-2 py-0.5 text-[10px] font-bold border flex items-center gap-1 ${row.is_paid_active ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400 border-emerald-500/20' : 'bg-secondary text-muted-foreground border-border'}`}>
              {row.is_paid_active ? <BadgeCheck className="size-3" /> : <CreditCard className="size-3" />}
              {row.is_paid_active ? 'PAID' : 'FREE'} · {row.display_plan_name || row.active_plan_name || 'Plan unavailable'}
            </span>

            {/* Marketer attribution badge */}
            {row.marketer_name && (
              <span className="rounded-full px-2 py-0.5 text-[10px] font-medium bg-blue-500/10 text-blue-600 dark:text-blue-400 border border-blue-500/20">
                Marketer: {row.marketer_name}
              </span>
            )}

            {/* Three product rule indicator */}
            {row.directory === 'product_merchant' && (
              <span
                className={`rounded-full px-2 py-0.5 text-[10px] font-bold border ${
                  row.has_three_products
                    ? 'bg-emerald-500/10 text-emerald-600 border-emerald-500/20'
                    : 'bg-amber-500/10 text-amber-600 border-amber-500/20'
                }`}
              >
                {row.qualifying_count}/3 Products
              </span>
            )}
          </div>

          <p className="text-xs text-muted-foreground mt-0.5">
            {regionLabel(row)} {row.phone ? ` · ${row.phone}` : ''} {row.email ? ` · ${row.email}` : ''}
          </p>
        </div>

        {/* Completeness Score */}
        <div className="flex items-center gap-2 sm:text-right shrink-0">
          <div>
            <span className="text-xs font-bold text-foreground">{score}%</span>
            <div className="h-1.5 w-16 rounded-full bg-secondary overflow-hidden mt-0.5">
              <div
                className={`h-full ${
                  score >= 80 ? 'bg-emerald-500' : score >= 50 ? 'bg-amber-500' : 'bg-red-500'
                }`}
                style={{ width: `${score}%` }}
              />
            </div>
          </div>
        </div>
      </div>

      {/* Meta context line */}
      <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-[11px] text-muted-foreground pt-1 border-t border-border/40">
        <span>Joined: {new Date(row.joined_at).toLocaleDateString()}</span>
        {row.last_contact_at && (
          <span>
            Last Contact: {new Date(row.last_contact_at).toLocaleDateString()} ({row.last_channel?.replace('_', ' ')} ·{' '}
            {row.last_outcome})
          </span>
        )}
        {row.next_follow_up_at && (
          <span className="text-purple-600 dark:text-purple-400 font-semibold flex items-center gap-1">
            <Calendar className="size-3" /> FOLLOW-UP SCHEDULED · {new Date(row.next_follow_up_at).toLocaleDateString()}
          </span>
        )}
        {row.last_inspection_outcome && (
          <span>
            Inspection: <span className="font-semibold">{row.last_inspection_outcome}</span>
          </span>
        )}
        {row.open_escalations_count > 0 && (
          <span className="text-destructive font-bold flex items-center gap-1">
            <AlertCircle className="size-3" /> {row.open_escalations_count} Open Escalation(s)
          </span>
        )}
      </div>

      {/* Action Buttons Toolbar */}
      <div className="flex flex-wrap items-center gap-1.5 pt-1">
        {row.store_slug && (
          <Link
            to="/s/$slug"
            params={{ slug: row.store_slug }}
            target="_blank"
            className="inline-flex items-center gap-1 rounded-md border bg-secondary/40 px-2.5 py-1 text-xs font-semibold text-foreground hover:bg-secondary"
          >
            Showroom <ExternalLink className="size-3" />
          </Link>
        )}

        <Button size="sm" variant="outline" onClick={() => onAction('inspect')} className="h-7 text-xs font-semibold">
          <FileCheck className="size-3 mr-1 text-primary" /> Inspect Showroom
        </Button>

        <Button size="sm" variant="outline" onClick={() => onAction('contact')} className="h-7 text-xs font-semibold">
          <MessageCircle className="size-3 mr-1 text-emerald-600" /> Contact Business
        </Button>

        <Button size="sm" variant="outline" onClick={() => onAction('followup')} className="h-7 text-xs font-semibold">
          <Calendar className="size-3 mr-1 text-purple-600" /> Schedule Follow-up
        </Button>

        <Button size="sm" variant="outline" onClick={() => onAction('subscription')} className="h-7 text-xs font-semibold">
          <CreditCard className="size-3 mr-1 text-blue-600" /> Plans & Education
        </Button>

        <Button size="sm" variant="outline" onClick={() => onAction('feedback')} className="h-7 text-xs font-semibold">
          <HelpCircle className="size-3 mr-1 text-amber-600" /> Record Feedback
        </Button>

        <Button size="sm" variant="ghost" onClick={() => onAction('escalate')} className="h-7 text-xs font-semibold text-destructive hover:bg-destructive/10">
          <ShieldAlert className="size-3 mr-1" /> Escalate
        </Button>
      </div>
    </li>
  );
}

// ------------------------------------------------------------------------
// MODAL 1: SHOWROOM INSPECTION (Enforces 3-Product Rule)
// ------------------------------------------------------------------------

function ShowroomInspectionModal({
  row,
  onClose,
  onInspectionSaved,
}: {
  row: CsDirectoryRow;
  onClose: () => void;
  onInspectionSaved: () => void;
}) {
  const isMerchant = row.directory === 'product_merchant';
  const checks = inspectionChecklist(row);
  const [notes, setNotes] = useState('');
  const [selectedDeficiencies, setSelectedDeficiencies] = useState<string[]>([]);

  const history = useQuery({
    queryKey: ['cs-inspections-history', row.user_id],
    queryFn: () => fetchInspectionHistory(row.user_id),
  });

  const availableDeficiencies = isMerchant
    ? [
        'Less than 3 genuine published listings',
        'Missing showroom bio or description',
        'Missing profile photo / logo',
        'Missing cover banner image',
        'Unusable phone or WhatsApp number',
        'Missing or unverified location',
        'Vague product names or missing descriptions',
        'Missing product images or prices',
        'Incorrect product categories',
      ]
    : [
        'No active published service listings',
        'Missing service description',
        'Missing profile photo',
        'Unusable phone number',
        'Incomplete business profile',
      ];

  const saveMutation = useMutation({
    mutationFn: async () => {
      const checklistResults: Record<string, boolean> = {};
      checks.forEach((c) => {
        checklistResults[c.label] = c.ok;
      });

      await recordInspection({
        target: row.user_id,
        checklistResults,
        deficiencies: selectedDeficiencies,
        notes,
      });
    },
    onSuccess: () => {
      toast.success('Showroom inspection recorded successfully');
      onInspectionSaved();
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  const toggleDeficiency = (item: string) => {
    setSelectedDeficiencies((prev) =>
      prev.includes(item) ? prev.filter((d) => d !== item) : [...prev, item]
    );
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 overflow-y-auto">
      <div className="relative w-full max-w-2xl rounded-2xl border bg-card p-6 shadow-xl space-y-5 my-8 max-h-[90vh] overflow-y-auto">
        <div className="flex items-start justify-between border-b pb-3">
          <div>
            <h3 className="text-lg font-bold flex items-center gap-2">
              <FileCheck className="size-5 text-primary" />
              <span>Showroom Inspection & Quality Review</span>
            </h3>
            <p className="text-xs text-muted-foreground mt-0.5">
              Auditing: <span className="font-semibold text-foreground">{row.store_name || row.display_name}</span> ({row.directory.replace('_', ' ')})
            </p>
            <div className="mt-3 flex flex-wrap gap-2 text-[11px]">
              <span className="rounded-md border bg-secondary/40 px-2 py-1">Owner: <strong>{row.display_name || 'Not recorded'}</strong></span>
              <span className="rounded-md border bg-secondary/40 px-2 py-1">Business: <strong>{row.store_name || 'Not recorded'}</strong></span>
              <span className="rounded-md border bg-secondary/40 px-2 py-1">Type: <strong>{row.directory.replace('_', ' ')}</strong></span>
              {row.directory !== 'customer' && <span className="rounded-md border bg-secondary/40 px-2 py-1">Niche: <strong>{row.niche_name || 'Not assigned'}</strong></span>}
              {row.directory !== 'customer' && <span className="rounded-md border bg-secondary/40 px-2 py-1">{row.is_paid_active ? 'PAID' : 'FREE'} · <strong>{row.display_plan_name || 'Plan unavailable'}</strong></span>}
            </div>
          </div>
          <button type="button" onClick={onClose} className="rounded-lg p-1 text-muted-foreground hover:bg-secondary">
            <X className="size-5" />
          </button>
        </div>

        {/* Strict 3-Product Rule Alert for Product Merchants */}
        {isMerchant && (
          <div
            className={`p-3.5 rounded-xl border text-xs flex items-start gap-2.5 ${
              row.has_three_products
                ? 'bg-emerald-500/10 border-emerald-500/30 text-emerald-800 dark:text-emerald-300'
                : 'bg-amber-500/10 border-amber-500/30 text-amber-800 dark:text-amber-300'
            }`}
          >
            {row.has_three_products ? (
              <BadgeCheck className="size-5 shrink-0 text-emerald-600" />
            ) : (
              <AlertTriangle className="size-5 shrink-0 text-amber-600" />
            )}
            <div>
              <p className="font-bold">
                {row.has_three_products
                  ? 'Three-Product Rule Satisfied'
                  : 'Three-Product Rule Not Yet Met'}
              </p>
              <p className="mt-0.5 leading-relaxed">
                {row.has_three_products
                  ? `This seller has ${row.qualifying_count} genuine qualifying product listings with valid titles and media, fulfilling the free showroom completion criteria.`
                  : `Free product showrooms require a minimum of 3 genuine published product listings. This seller currently has ${row.qualifying_count} qualifying listing(s).`}
              </p>
            </div>
          </div>
        )}

        {/* Verification Checklist */}
        <div className="space-y-2">
          <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Standard Inspection Criteria</p>
          <ul className="grid grid-cols-1 sm:grid-cols-2 gap-2">
            {checks.map((c) => (
              <li
                key={c.label}
                className={`flex items-center gap-2 p-2 rounded-lg border text-xs font-medium ${
                  c.ok ? 'bg-emerald-500/5 border-emerald-500/20' : 'bg-red-500/5 border-red-500/20'
                }`}
              >
                {c.ok ? <Check className="size-4 text-emerald-600 shrink-0" /> : <X className="size-4 text-destructive shrink-0" />}
                <span className={c.ok ? 'text-foreground' : 'text-destructive font-semibold'}>{c.label}</span>
              </li>
            ))}
          </ul>
        </div>

        {/* Deficiencies Selector */}
        <div className="space-y-2">
          <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Identified Deficiencies to Guide Owner</p>
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-1.5">
            {availableDeficiencies.map((d) => (
              <label
                key={d}
                className={`flex items-center gap-2 p-2 rounded-lg border text-xs cursor-pointer transition ${
                  selectedDeficiencies.includes(d)
                    ? 'bg-destructive/10 border-destructive text-destructive font-semibold'
                    : 'bg-background hover:bg-secondary/40 text-muted-foreground'
                }`}
              >
                <input
                  type="checkbox"
                  checked={selectedDeficiencies.includes(d)}
                  onChange={() => toggleDeficiency(d)}
                  className="rounded border-border"
                />
                <span>{d}</span>
              </label>
            ))}
          </div>
        </div>

        {/* Inspector Notes */}
        <div className="space-y-1.5">
          <label className="text-xs font-bold text-foreground">Operational Notes</label>
          <Input
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            placeholder="Record specific onboarding feedback or observations..."
            className="text-xs"
          />
        </div>

        {/* Historical Inspections */}
        {(history.data ?? []).length > 0 && (
          <div className="space-y-2 pt-2 border-t">
            <p className="text-xs font-bold text-muted-foreground flex items-center gap-1.5">
              <History className="size-3.5" /> Previous Inspection History
            </p>
            <ul className="space-y-1.5 max-h-32 overflow-y-auto text-xs">
              {(history.data ?? []).map((h) => (
                <li key={h.id} className="p-2 rounded-lg bg-secondary/40 border flex items-center justify-between text-muted-foreground">
                  <div>
                    <span className="font-semibold text-foreground">{new Date(h.created_at).toLocaleDateString()}</span> · {h.agent_name || 'Inspector'} ·{' '}
                    <span className={h.outcome === 'complete' ? 'text-emerald-600 font-bold' : 'text-amber-600'}>
                      {h.outcome}
                    </span>
                    {h.deficiencies.length > 0 && <span className="ml-1 text-[11px]">({h.deficiencies.join(', ')})</span>}
                  </div>
                  <span className="font-bold text-foreground">{h.completion_percentage}%</span>
                </li>
              ))}
            </ul>
          </div>
        )}

        <div className="flex items-center justify-end gap-2 border-t pt-4">
          <Button type="button" variant="outline" size="sm" onClick={onClose} className="text-xs">
            Cancel
          </Button>
          <Button
            type="button"
            size="sm"
            disabled={saveMutation.isPending}
            onClick={() => saveMutation.mutate()}
            className="text-xs font-semibold"
          >
            {saveMutation.isPending ? 'Saving Record…' : 'Record Inspection Outcome'}
          </Button>
        </div>
      </div>
    </div>
  );
}

// ------------------------------------------------------------------------
// MODAL 2: CONTACT & INTERACTION
// ------------------------------------------------------------------------

function ContactInteractionModal({
  row,
  onClose,
  onContactLogged,
}: {
  row: CsDirectoryRow;
  onClose: () => void;
  onContactLogged: () => void;
}) {
  const [templateKey, setTemplateKey] = useState(CS_AGENT_INTRO_KEY);
  const [channel, setChannel] = useState<CsChannel>('whatsapp_chat');
  const [outcome, setOutcome] = useState<CsOutcome>('reached');
  const [note, setNote] = useState('');
  const [customerResponse, setCustomerResponse] = useState('');
  const [questions, setQuestions] = useState('');
  const [subInterest, setSubInterest] = useState('');
  const [nextFollowUp, setNextFollowUp] = useState('');

  const name = row.display_name || row.store_name || 'Valued Partner';
  const identity = useMyCustomerServiceIdentity();
  const agentName = identity.data?.display_name ?? null;
  const generatedText = identity.isError || identity.isPending ? null : buildCsWhatsAppMessage(row.display_name, agentName, templateKey);
  const identityError = identity.isError
    ? 'We could not look up your Customer Service identity, so WhatsApp is disabled. Refresh and try again, or ask an admin to check your configuration.'
    : !identity.isPending && !generatedText
    ? 'Your Customer Service Display Name has not been set. Ask an admin to add it in Command Center before contacting customers on WhatsApp.'
    : null;
  const waUrl = generatedText ? whatsappChatUrl(row.phone, generatedText) : null;
  const callUrl = telUrl(row.phone);

  const contactHistory = useQuery({
    queryKey: ['cs-contact-history', row.user_id],
    queryFn: () => fetchContactHistory(row.user_id),
  });

  const saveMutation = useMutation({
    mutationFn: async () => {
      await logContact({
        target: row.user_id,
        channel,
        outcome,
        template: templateKey,
        note,
        customerResponse,
        questions,
        subscriptionInterest: subInterest,
        nextFollowUp: nextFollowUp ? new Date(nextFollowUp).toISOString() : null,
      });
    },
    onSuccess: () => {
      toast.success('Contact interaction recorded');
      onContactLogged();
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 overflow-y-auto">
      <div className="relative w-full max-w-2xl rounded-2xl border bg-card p-6 shadow-xl space-y-4 my-8 max-h-[90vh] overflow-y-auto">
        <div className="flex items-start justify-between border-b pb-3">
          <div>
            <h3 className="text-lg font-bold flex items-center gap-2">
              <MessageCircle className="size-5 text-emerald-600" />
              <span>Contact Business Owner</span>
            </h3>
            <p className="text-xs text-muted-foreground mt-0.5">
              Recipient: <span className="font-semibold text-foreground">{name}</span> ({row.phone || 'No phone recorded'})
            </p>
          </div>
          <button type="button" onClick={onClose} className="rounded-lg p-1 text-muted-foreground hover:bg-secondary">
            <X className="size-5" />
          </button>
        </div>

        {/* Message Template Picker & Direct Launch */}
        <div className="p-4 rounded-xl border bg-secondary/30 space-y-3">
          <label className="text-xs font-bold text-foreground block">Select Communication Template</label>
          <select
            value={templateKey}
            onChange={(e) => setTemplateKey(e.target.value)}
            className="w-full rounded-md border bg-background px-3 py-2 text-xs font-medium"
          >
            <option value={CS_AGENT_INTRO_KEY}>Representative introduction</option>
            {CS_TEMPLATES.map((t) => (
              <option key={t.key} value={t.key}>
                {t.label}
              </option>
            ))}
          </select>

          {identityError ? (
            <p role="alert" className="p-3 rounded-lg border border-destructive/40 bg-destructive/10 text-xs text-destructive">
              {identityError}
            </p>
          ) : (
            <p className="p-3 rounded-lg bg-background border text-xs text-muted-foreground leading-relaxed whitespace-pre-line">
              {identity.isPending ? 'Loading your representative name…' : generatedText}
            </p>
          )}

          <div className="grid grid-cols-2 gap-2 pt-1">
            <Button asChild={!!waUrl} disabled={!waUrl} size="sm" className="bg-emerald-600 hover:bg-emerald-700 text-white text-xs">
              {waUrl ? (
                <a href={waUrl} target="_blank" rel="noopener noreferrer">
                  <MessageCircle className="size-4 mr-1.5" /> Open in WhatsApp
                </a>
              ) : (
                <span>{identityError ? 'Name not configured' : 'No International WhatsApp'}</span>
              )}
            </Button>

            <Button asChild={!!callUrl} disabled={!callUrl} size="sm" variant="outline" className="text-xs">
              {callUrl ? (
                <a href={callUrl}>
                  <Phone className="size-4 mr-1.5" /> Dial Call
                </a>
              ) : (
                <span>No Usable Number</span>
              )}
            </Button>
          </div>
        </div>

        {/* Interaction Outcome Log Form */}
        <div className="space-y-3 pt-2">
          <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Log Interaction Outcome</p>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label className="text-xs font-semibold text-foreground block mb-1">Channel Used</label>
              <select
                value={channel}
                onChange={(e) => setChannel(e.target.value as CsChannel)}
                className="w-full rounded-md border bg-background px-3 py-1.5 text-xs"
              >
                <option value="whatsapp_chat">WhatsApp Chat</option>
                <option value="whatsapp_call">WhatsApp Call</option>
                <option value="phone_call">Phone Call</option>
                <option value="email">Email</option>
                <option value="other">Other Channel</option>
              </select>
            </div>

            <div>
              <label className="text-xs font-semibold text-foreground block mb-1">Contact Result</label>
              <select
                value={outcome}
                onChange={(e) => setOutcome(e.target.value as CsOutcome)}
                className="w-full rounded-md border bg-background px-3 py-1.5 text-xs font-semibold"
              >
                {CS_OUTCOMES.map((o) => (
                  <option key={o.id} value={o.id}>
                    {o.label}
                  </option>
                ))}
              </select>
            </div>
          </div>

          <div className="space-y-2">
            <Input
              value={customerResponse}
              onChange={(e) => setCustomerResponse(e.target.value)}
              placeholder="Customer response / feedback given..."
              className="text-xs"
            />
            <Input
              value={questions}
              onChange={(e) => setQuestions(e.target.value)}
              placeholder="Questions or objections raised by owner..."
              className="text-xs"
            />
            <Input
              value={subInterest}
              onChange={(e) => setSubInterest(e.target.value)}
              placeholder="Subscription interest expressed (plan name or details)..."
              className="text-xs"
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label className="text-xs font-semibold text-foreground block mb-1">Next Follow-up Date (Optional)</label>
              <Input
                type="datetime-local"
                value={nextFollowUp}
                onChange={(e) => setNextFollowUp(e.target.value)}
                className="text-xs"
              />
            </div>
            <div>
              <label className="text-xs font-semibold text-foreground block mb-1">Internal Note</label>
              <Input
                value={note}
                onChange={(e) => setNote(e.target.value)}
                maxLength={1000}
                placeholder="Brief internal note..."
                className="text-xs"
              />
            </div>
          </div>
        </div>

        {/* History Strip */}
        {(contactHistory.data ?? []).length > 0 && (
          <div className="pt-2 border-t space-y-1.5">
            <p className="text-xs font-bold text-muted-foreground flex items-center gap-1.5">
              <History className="size-3.5" /> Chronological Interaction History
            </p>
            <ul className="space-y-1.5 max-h-28 overflow-y-auto text-xs">
              {(contactHistory.data ?? []).map((h) => (
                <li key={h.id} className="p-2 rounded-lg bg-secondary/30 border text-muted-foreground">
                  <span className="font-semibold text-foreground">{new Date(h.created_at).toLocaleString()}</span> ·{' '}
                  <span className="font-bold">{h.outcome}</span> via {h.channel.replace('_', ' ')}
                  {h.customer_response ? ` · "${h.customer_response}"` : ''}
                </li>
              ))}
            </ul>
          </div>
        )}

        <div className="flex items-center justify-end gap-2 border-t pt-4">
          <Button type="button" variant="outline" size="sm" onClick={onClose} className="text-xs">
            Cancel
          </Button>
          <Button
            type="button"
            size="sm"
            disabled={saveMutation.isPending}
            onClick={() => saveMutation.mutate()}
            className="text-xs font-semibold"
          >
            {saveMutation.isPending ? 'Logging Interaction…' : 'Save Interaction Log'}
          </Button>
        </div>
      </div>
    </div>
  );
}

// ------------------------------------------------------------------------
// MODAL 3: SCHEDULE FOLLOW-UP
// ------------------------------------------------------------------------

function ScheduleFollowUpModal({
  row,
  onClose,
  onScheduled,
}: {
  row: CsDirectoryRow;
  onClose: () => void;
  onScheduled: () => void;
}) {
  const [scheduledAt, setScheduledAt] = useState('');
  const [reason, setReason] = useState('Inspect updated showroom and guide on 3 published products');
  const [preferredTime, setPreferredTime] = useState('Morning (10:00 AM - 12:00 PM)');
  const [stage, setStage] = useState('second_contact');

  const saveMutation = useMutation({
    mutationFn: async () => {
      if (!scheduledAt) throw new Error('Please select a scheduled date and time.');
      await scheduleFollowUp({
        target: row.user_id,
        scheduledAt: new Date(scheduledAt).toISOString(),
        reason,
        preferredTime,
        stage,
      });
    },
    onSuccess: () => {
      toast.success('Follow-up scheduled');
      onScheduled();
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 overflow-y-auto">
      <div className="relative w-full max-w-lg rounded-2xl border bg-card p-6 shadow-xl space-y-4">
        <div className="flex items-start justify-between border-b pb-3">
          <div>
            <h3 className="text-lg font-bold flex items-center gap-2">
              <Calendar className="size-5 text-purple-600" />
              <span>Schedule Follow-up</span>
            </h3>
            <p className="text-xs text-muted-foreground mt-0.5">
              For: <span className="font-semibold text-foreground">{row.store_name || row.display_name}</span>
            </p>
          </div>
          <button type="button" onClick={onClose} className="rounded-lg p-1 text-muted-foreground hover:bg-secondary">
            <X className="size-5" />
          </button>
        </div>

        <div className="space-y-3">
          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Due Date & Time (Required)</label>
            <Input
              type="datetime-local"
              value={scheduledAt}
              onChange={(e) => setScheduledAt(e.target.value)}
              className="text-xs"
            />
          </div>

          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Operational Stage</label>
            <select
              value={stage}
              onChange={(e) => setStage(e.target.value)}
              className="w-full rounded-md border bg-background px-3 py-1.5 text-xs"
            >
              <option value="first_contact">1st Contact: Introduction & Inspection</option>
              <option value="missing_info">2nd Contact: Missing Details & Incomplete Showroom</option>
              <option value="subscription_clarification">3rd Contact: Subscription Clarification</option>
              <option value="customer_requested">Customer Requested Follow-up</option>
              <option value="other">Other Operational Follow-up</option>
            </select>
          </div>

          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Preferred Time of Day</label>
            <Input
              value={preferredTime}
              onChange={(e) => setPreferredTime(e.target.value)}
              placeholder="e.g. Morning, 2:00 PM, After 5:00 PM"
              className="text-xs"
            />
          </div>

          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Follow-up Objective & Reason</label>
            <Input
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              placeholder="What needs to be achieved during this follow-up..."
              className="text-xs"
            />
          </div>
        </div>

        <div className="flex items-center justify-end gap-2 border-t pt-4">
          <Button type="button" variant="outline" size="sm" onClick={onClose} className="text-xs">
            Cancel
          </Button>
          <Button
            type="button"
            size="sm"
            disabled={saveMutation.isPending || !scheduledAt}
            onClick={() => saveMutation.mutate()}
            className="text-xs font-semibold"
          >
            {saveMutation.isPending ? 'Scheduling…' : 'Schedule Follow-up'}
          </Button>
        </div>
      </div>
    </div>
  );
}

// ------------------------------------------------------------------------
// MODAL 4: SUBSCRIPTION EDUCATION & TRACKING (With Financial Guard)
// ------------------------------------------------------------------------

function SubscriptionEducationModal({
  row,
  onClose,
  onStatusUpdated,
}: {
  row: CsDirectoryRow;
  onClose: () => void;
  onStatusUpdated: () => void;
}) {
  const [selectedPlanName, setSelectedPlanName] = useState(row.active_plan_name || 'Pro Merchant');
  const [intentStatus, setIntentStatus] = useState<CsWorkflowStatus>(
    row.cs_status === 'paid_and_active' ? 'paid_and_active' : row.cs_status === 'awaiting_payment' ? 'subscription_interested' : 'subscription_interested'
  );
  const [notes, setNotes] = useState('');

  const plans = [
    { name: 'Starter Merchant', price: 0, limits: 'Free tier · 3 product listings required' },
    { name: 'Pro Merchant', price: 13500, limits: 'Higher product listings, priority discovery, verified badge' },
    { name: 'Gold Merchant', price: 20500, limits: 'Expanded limits, enhanced catalogue placement' },
    { name: 'Diamond Merchant', price: 110000, limits: 'Enterprise merchant capabilities, dedicated promotion' },
    { name: 'Sovereign Imperial Merchant', price: 201000, limits: 'Maximum platform placement & unlimited features' },
  ];

  const updateMutation = useMutation({
    mutationFn: async () => {
      await updateCsStatus({
        target: row.user_id,
        status: intentStatus,
        interestedPlanName: selectedPlanName,
        notes,
      });
    },
    onSuccess: () => {
      toast.success('Subscription position recorded');
      onStatusUpdated();
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 overflow-y-auto">
      <div className="relative w-full max-w-2xl rounded-2xl border bg-card p-6 shadow-xl space-y-4 my-8 max-h-[90vh] overflow-y-auto">
        <div className="flex items-start justify-between border-b pb-3">
          <div>
            <h3 className="text-lg font-bold flex items-center gap-2">
              <CreditCard className="size-5 text-blue-600" />
              <span>Subscription Education & Conversion Tracking</span>
            </h3>
            <p className="text-xs text-muted-foreground mt-0.5">
              Account: <span className="font-semibold text-foreground">{row.store_name || row.display_name}</span>
            </p>
          </div>
          <button type="button" onClick={onClose} className="rounded-lg p-1 text-muted-foreground hover:bg-secondary">
            <X className="size-5" />
          </button>
        </div>

        {/* Financial Guard Banner */}
        <div className="p-3 rounded-xl border bg-blue-500/10 border-blue-500/20 text-xs text-blue-900 dark:text-blue-200 leading-relaxed">
          <p className="font-bold flex items-center gap-1.5 text-blue-700 dark:text-blue-300">
            <Shield className="size-4 shrink-0" /> Financial Separation of Duties
          </p>
          Customer Service representatives may explain approved plans and record customer interest or intention to pay. Representatives cannot manually confirm payments or activate paid subscriptions. Paid activation is verified exclusively through the platform's trusted payment records.
        </div>

        {/* Current Verified Subscription Status */}
        <div className="p-3.5 rounded-xl border bg-secondary/30 flex items-center justify-between">
          <div>
            <span className="text-[11px] font-medium text-muted-foreground block">Verified Platform Subscription</span>
            <span className="text-sm font-bold text-foreground">
              {row.is_paid_active ? row.active_plan_name : 'Free Starter Tier'}
            </span>
          </div>
          <span
            className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${
              row.is_paid_active ? 'bg-emerald-500/15 text-emerald-600' : 'bg-secondary text-muted-foreground'
            }`}
          >
            {row.is_paid_active ? 'Paid & Verified' : 'Free Account'}
          </span>
        </div>

        {/* Approved Plans Table */}
        <div className="space-y-2">
          <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Approved Merchant Plans</p>
          <div className="divide-y rounded-xl border bg-background text-xs">
            {plans.map((p) => (
              <div key={p.name} className="p-3 flex items-center justify-between gap-3">
                <div>
                  <span className="font-bold text-foreground">{p.name}</span>
                  <p className="text-[11px] text-muted-foreground">{p.limits}</p>
                </div>
                <div className="text-right shrink-0">
                  <span className="font-bold text-primary">{p.price === 0 ? 'Free' : formatMoney(p.price, 'NGN')}</span>
                  <span className="text-[10px] text-muted-foreground block">/month</span>
                </div>
              </div>
            ))}
          </div>
        </div>

        {/* Record Genuine Interest Form */}
        <div className="space-y-3 pt-2">
          <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Record Customer Interest / Intent</p>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label className="text-xs font-semibold text-foreground block mb-1">Interested Plan</label>
              <select
                value={selectedPlanName}
                onChange={(e) => setSelectedPlanName(e.target.value)}
                className="w-full rounded-md border bg-background px-3 py-1.5 text-xs"
              >
                {plans.map((p) => (
                  <option key={p.name} value={p.name}>
                    {p.name} ({p.price === 0 ? 'Free' : `${formatMoney(p.price, 'NGN')}/mo`})
                  </option>
                ))}
              </select>
            </div>

            <div>
              <label className="text-xs font-semibold text-foreground block mb-1">Customer Service Status</label>
              <select
                value={intentStatus}
                onChange={(e) => setIntentStatus(e.target.value as CsWorkflowStatus)}
                className="w-full rounded-md border bg-background px-3 py-1.5 text-xs font-semibold"
              >
                <option value="subscription_interested">Subscription Interested</option>
                <option value="not_interested">Not Interested in Paid Tier</option>
                <option value="do_not_contact">Do Not Contact (Promotional opt-out)</option>
              </select>
            </div>
          </div>

          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Customer Objections / Questions</label>
            <Input
              value={notes}
              onChange={(e) => setNotes(e.target.value)}
              placeholder="e.g. Requested clarification on payment methods or wants to test free tier first..."
              className="text-xs"
            />
          </div>
        </div>

        <div className="flex items-center justify-end gap-2 border-t pt-4">
          <Button type="button" variant="outline" size="sm" onClick={onClose} className="text-xs">
            Cancel
          </Button>
          <Button
            type="button"
            size="sm"
            disabled={updateMutation.isPending}
            onClick={() => updateMutation.mutate()}
            className="text-xs font-semibold"
          >
            {updateMutation.isPending ? 'Updating…' : 'Save Subscription Position'}
          </Button>
        </div>
      </div>
    </div>
  );
}

// ------------------------------------------------------------------------
// MODAL 5: RAISE ESCALATION
// ------------------------------------------------------------------------

function RaiseEscalationModal({
  initialTargetId,
  initialBusinessName,
  onClose,
  onEscalationRaised,
}: {
  initialTargetId?: string | null;
  initialBusinessName?: string | null;
  onClose: () => void;
  onEscalationRaised: () => void;
}) {
  const [category, setCategory] = useState<CsEscalationCategory>('technical_issue');
  const [priority, setPriority] = useState<'low' | 'medium' | 'high' | 'critical'>('medium');
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [transactionRef, setTransactionRef] = useState('');

  const raiseMutation = useMutation({
    mutationFn: async () => {
      if (!title.trim() || !description.trim()) {
        throw new Error('Title and description are required.');
      }
      return await raiseEscalation({
        target: initialTargetId ?? null,
        category,
        priority,
        title,
        description,
        transactionRef,
      });
    },
    onSuccess: (caseNum) => {
      toast.success(`Escalation raised: ${caseNum}`);
      onEscalationRaised();
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 overflow-y-auto">
      <div className="relative w-full max-w-lg rounded-2xl border bg-card p-6 shadow-xl space-y-4">
        <div className="flex items-start justify-between border-b pb-3">
          <div>
            <h3 className="text-lg font-bold flex items-center gap-2">
              <ShieldAlert className="size-5 text-destructive" />
              <span>Raise Support Escalation</span>
            </h3>
            {initialBusinessName && (
              <p className="text-xs text-muted-foreground mt-0.5">
                Related to: <span className="font-semibold text-foreground">{initialBusinessName}</span>
              </p>
            )}
          </div>
          <button type="button" onClick={onClose} className="rounded-lg p-1 text-muted-foreground hover:bg-secondary">
            <X className="size-5" />
          </button>
        </div>

        <div className="space-y-3">
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className="text-xs font-semibold text-foreground block mb-1">Category</label>
              <select
                value={category}
                onChange={(e) => setCategory(e.target.value as CsEscalationCategory)}
                className="w-full rounded-md border bg-background px-3 py-1.5 text-xs"
              >
                {CS_ESCALATION_CATEGORIES.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.label}
                  </option>
                ))}
              </select>
            </div>

            <div>
              <label className="text-xs font-semibold text-foreground block mb-1">Severity / Priority</label>
              <select
                value={priority}
                onChange={(e) => setPriority(e.target.value as any)}
                className="w-full rounded-md border bg-background px-3 py-1.5 text-xs font-bold"
              >
                <option value="low">Low</option>
                <option value="medium">Medium</option>
                <option value="high">High</option>
                <option value="critical">Critical</option>
              </select>
            </div>
          </div>

          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Issue Summary / Title</label>
            <Input
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              placeholder="e.g. Products uploaded are not rendering in public showroom"
              className="text-xs"
            />
          </div>

          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Detailed Description & Steps to Reproduce</label>
            <textarea
              value={description}
              onChange={(e) => setDescription(e.target.value)}
              rows={3}
              placeholder="Explain the problem in detail with exact symptoms..."
              className="w-full rounded-md border bg-background p-2.5 text-xs"
            />
          </div>

          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Transaction Reference (If Payment Issue)</label>
            <Input
              value={transactionRef}
              onChange={(e) => setTransactionRef(e.target.value)}
              placeholder="e.g. pay_ref_xxx or bank deposit reference"
              className="text-xs"
            />
          </div>
        </div>

        <div className="flex items-center justify-end gap-2 border-t pt-4">
          <Button type="button" variant="outline" size="sm" onClick={onClose} className="text-xs">
            Cancel
          </Button>
          <Button
            type="button"
            size="sm"
            disabled={raiseMutation.isPending || !title.trim()}
            onClick={() => raiseMutation.mutate()}
            className="text-xs font-semibold bg-destructive text-destructive-foreground hover:bg-destructive/90"
          >
            {raiseMutation.isPending ? 'Submitting Case…' : 'Submit Escalation to Management'}
          </Button>
        </div>
      </div>
    </div>
  );
}

// ------------------------------------------------------------------------
// MODAL 6: CUSTOMER INTELLIGENCE & FEEDBACK
// ------------------------------------------------------------------------

function CustomerFeedbackModal({
  row,
  onClose,
  onFeedbackSaved,
}: {
  row: CsDirectoryRow;
  onClose: () => void;
  onFeedbackSaved: () => void;
}) {
  const [category, setCategory] = useState<CsFeedbackCategory>('hesitation_reason');
  const [feedback, setFeedback] = useState('');
  const [planObjections, setPlanObjections] = useState('');
  const history = useQuery({
    queryKey: ['cs-feedback-history', row.user_id],
    queryFn: () => fetchFeedbackHistory(row.user_id),
  });

  const saveMutation = useMutation({
    mutationFn: async () => {
      if (!feedback.trim()) throw new Error('Feedback text is required.');
      await recordFeedback({
        target: row.user_id,
        category,
        feedback,
        planObjections,
      });
    },
    onSuccess: () => {
      toast.success('Customer intelligence saved');
      void history.refetch();
      onFeedbackSaved();
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 overflow-y-auto">
      <div className="relative w-full max-w-lg rounded-2xl border bg-card p-6 shadow-xl space-y-4">
        <div className="flex items-start justify-between border-b pb-3">
          <div>
            <h3 className="text-lg font-bold flex items-center gap-2">
              <HelpCircle className="size-5 text-amber-600" />
              <span>Capture Customer Intelligence</span>
            </h3>
            <p className="text-xs text-muted-foreground mt-0.5">
              From: <span className="font-semibold text-foreground">{row.store_name || row.display_name}</span>
            </p>
          </div>
          <button type="button" onClick={onClose} className="rounded-lg p-1 text-muted-foreground hover:bg-secondary">
            <X className="size-5" />
          </button>
        </div>

        <div className="space-y-3">
          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Feedback Category</label>
            <select
              value={category}
              onChange={(e) => setCategory(e.target.value as CsFeedbackCategory)}
              className="w-full rounded-md border bg-background px-3 py-1.5 text-xs"
            >
              {CS_FEEDBACK_CATEGORIES.map((c) => (
                <option key={c.id} value={c.id}>
                  {c.label}
                </option>
              ))}
            </select>
          </div>

          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">What did the customer say?</label>
            <textarea
              value={feedback}
              onChange={(e) => setFeedback(e.target.value)}
              rows={3}
              placeholder="Record the exact friction or perspective shared by the business owner..."
              className="w-full rounded-md border bg-background p-2.5 text-xs"
            />
          </div>

          <div>
            <label className="text-xs font-semibold text-foreground block mb-1">Plan / Pricing Objections (If applicable)</label>
            <Input
              value={planObjections}
              onChange={(e) => setPlanObjections(e.target.value)}
              placeholder="Specific pricing or feature hesitation..."
              className="text-xs"
            />
          </div>
        </div>

        <section className="space-y-2 border-t pt-3">
          <div className="flex items-center justify-between">
            <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Customer Intelligence History</p>
            <span className="text-[10px] text-muted-foreground">{history.data?.length ?? 0} entries</span>
          </div>
          <div className="max-h-56 space-y-2 overflow-y-auto pr-1">
            {history.isLoading ? <p className="text-xs text-muted-foreground">Loading history…</p> :
             history.error ? <p role="alert" className="text-xs text-destructive">Unable to load intelligence history.</p> :
             (history.data ?? []).length === 0 ? <p className="text-xs text-muted-foreground">No intelligence recorded yet.</p> :
             (history.data ?? []).map((entry) => (
               <article key={entry.id} className="rounded-lg border bg-secondary/30 p-3 space-y-1.5">
                 <div className="flex flex-wrap items-center justify-between gap-2">
                   <span className="text-[11px] font-bold text-foreground">{entry.category.replaceAll('_', ' ')}</span>
                   <time className="text-[10px] text-muted-foreground">{new Date(entry.created_at).toLocaleString()}</time>
                 </div>
                 <p className="text-xs leading-relaxed">{entry.feedback_text}</p>
                 {entry.plan_objection_details && <p className="text-xs text-muted-foreground"><strong>Plan objection:</strong> {entry.plan_objection_details}</p>}
                 <p className="text-[10px] text-muted-foreground">Recorded by {entry.agent_name || 'Representative'}</p>
               </article>
             ))}
          </div>
        </section>
        <div className="flex items-center justify-end gap-2 border-t pt-4">
          <Button type="button" variant="outline" size="sm" onClick={onClose} className="text-xs">
            Cancel
          </Button>
          <Button
            type="button"
            size="sm"
            disabled={saveMutation.isPending || !feedback.trim()}
            onClick={() => saveMutation.mutate()}
            className="text-xs font-semibold"
          >
            {saveMutation.isPending ? 'Saving…' : 'Save Customer Intelligence'}
          </Button>
        </div>
      </div>
    </div>
  );
}

// ------------------------------------------------------------------------
// FOLLOW-UPS LIST VIEW
// ------------------------------------------------------------------------

function FollowUpsList({
  items,
  isLoading,
  onRefresh,
}: {
  items: CsFollowUpItem[];
  isLoading: boolean;
  onRefresh: () => void;
}) {
  const [completingId, setCompletingId] = useState<string | null>(null);
  const [completeNotes, setCompleteNotes] = useState('');
  const [completeOutcome, setCompleteOutcome] = useState('Reached and answered questions');

  const completeMutation = useMutation({
    mutationFn: async (id: string) => {
      await completeFollowUp({
        followUpId: id,
        outcome: completeOutcome,
        notes: completeNotes,
      });
    },
    onSuccess: () => {
      toast.success('Follow-up marked completed');
      setCompletingId(null);
      setCompleteNotes('');
      onRefresh();
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  if (isLoading) return <p className="text-xs text-muted-foreground py-6 text-center">Loading follow-ups…</p>;
  if (items.length === 0) {
    return (
      <div className="rounded-xl border bg-card p-10 text-center text-xs text-muted-foreground">
        <Calendar className="mx-auto size-8 text-muted-foreground/40 mb-2" />
        <p className="font-semibold text-foreground">No follow-ups match this queue.</p>
        <p className="text-muted-foreground mt-0.5">Use the Business Queue to schedule new follow-ups with owners.</p>
      </div>
    );
  }

  return (
    <ul className="divide-y rounded-2xl border bg-card shadow-xs">
      {items.map((item) => (
        <li key={item.id} className="p-4 space-y-2 hover:bg-secondary/15 transition">
          <div className="flex items-center justify-between gap-3">
            <div>
              <span className="font-bold text-sm text-foreground">{item.target_store || item.target_name}</span>
              <p className="text-xs text-muted-foreground">
                {item.target_location} {item.target_phone ? ` · ${item.target_phone}` : ''}
              </p>
            </div>
            <div className="text-right">
              <span
                className={`text-xs font-bold px-2.5 py-0.5 rounded-full ${
                  item.is_overdue
                    ? 'bg-destructive/15 text-destructive'
                    : item.is_due_today
                    ? 'bg-purple-500/15 text-purple-600'
                    : 'bg-secondary text-muted-foreground'
                }`}
              >
                {item.is_overdue ? 'Overdue' : item.is_due_today ? 'Due Today' : 'Upcoming'}
              </span>
              <span className="text-[11px] text-muted-foreground block mt-0.5">
                {new Date(item.scheduled_at).toLocaleDateString()} {item.preferred_time ? `(${item.preferred_time})` : ''}
              </span>
            </div>
          </div>

          <div className="p-2.5 rounded-lg bg-secondary/30 text-xs">
            <span className="font-semibold text-foreground">Reason: </span>
            <span className="text-muted-foreground">{item.reason}</span>
          </div>

          {completingId === item.id ? (
            <div className="p-3 rounded-lg border bg-background space-y-2 text-xs">
              <p className="font-bold text-foreground">Complete Follow-up Outcome</p>
              <Input
                value={completeOutcome}
                onChange={(e) => setCompleteOutcome(e.target.value)}
                placeholder="What was the result of this follow-up..."
                className="text-xs"
              />
              <Input
                value={completeNotes}
                onChange={(e) => setCompleteNotes(e.target.value)}
                placeholder="Additional notes..."
                className="text-xs"
              />
              <div className="flex items-center justify-end gap-2 pt-1">
                <Button size="sm" variant="ghost" onClick={() => setCompletingId(null)} className="h-7 text-xs">
                  Cancel
                </Button>
                <Button
                  size="sm"
                  disabled={completeMutation.isPending}
                  onClick={() => completeMutation.mutate(item.id)}
                  className="h-7 text-xs font-semibold"
                >
                  Mark Completed
                </Button>
              </div>
            </div>
          ) : (
            <div className="flex items-center justify-end gap-2 pt-1">
              <Button size="sm" variant="outline" onClick={() => setCompletingId(item.id)} className="h-7 text-xs font-semibold">
                <Check className="size-3 mr-1 text-emerald-600" /> Complete Follow-up
              </Button>
            </div>
          )}
        </li>
      ))}
    </ul>
  );
}

// ------------------------------------------------------------------------
// ESCALATIONS LIST VIEW
// ------------------------------------------------------------------------

function EscalationsList({
  items,
  isLoading,
}: {
  items: CsEscalationItem[];
  isLoading: boolean;
}) {
  if (isLoading) return <p className="text-xs text-muted-foreground py-6 text-center">Loading escalations…</p>;
  if (items.length === 0) {
    return (
      <div className="rounded-xl border bg-card p-10 text-center text-xs text-muted-foreground">
        <ShieldAlert className="mx-auto size-8 text-muted-foreground/40 mb-2" />
        <p className="font-semibold text-foreground">No active escalations recorded.</p>
        <p className="text-muted-foreground mt-0.5">Use the "Raise New Escalation" button if any critical merchant issue requires management resolution.</p>
      </div>
    );
  }

  return (
    <ul className="divide-y rounded-2xl border bg-card shadow-xs">
      {items.map((esc) => (
        <li key={esc.id} className="p-4 space-y-2 hover:bg-secondary/15 transition">
          <div className="flex items-center justify-between gap-3">
            <div>
              <div className="flex items-center gap-2">
                <span className="font-mono text-xs font-black text-primary">{esc.case_number}</span>
                <span className="font-bold text-sm text-foreground">{esc.title}</span>
                <span className="rounded-full px-2 py-0.5 text-[10px] font-bold uppercase bg-destructive/15 text-destructive">
                  {esc.priority}
                </span>
              </div>
              <p className="text-xs text-muted-foreground mt-0.5">
                {esc.category.replace('_', ' ')} · Created {new Date(esc.created_at).toLocaleDateString()}
                {esc.target_name ? ` · Account: ${esc.target_name}` : ''}
              </p>
            </div>
            <div>
              <span
                className={`text-xs font-bold px-2.5 py-0.5 rounded-full ${
                  esc.status === 'resolved' || esc.status === 'closed'
                    ? 'bg-emerald-500/15 text-emerald-600'
                    : 'bg-amber-500/15 text-amber-600'
                }`}
              >
                {esc.status.replace('_', ' ')}
              </span>
            </div>
          </div>

          <p className="text-xs text-muted-foreground leading-relaxed p-2.5 rounded-lg bg-secondary/30">
            {esc.description}
          </p>

          {esc.resolution_notes && (
            <div className="p-2.5 rounded-lg border bg-emerald-500/5 text-xs text-emerald-800 dark:text-emerald-300">
              <span className="font-bold">Management Resolution: </span>
              <span>{esc.resolution_notes}</span>
              {esc.resolved_at && (
                <span className="block text-[10px] text-muted-foreground mt-1">
                  Resolved on: {new Date(esc.resolved_at).toLocaleString()}
                </span>
              )}
            </div>
          )}
        </li>
      ))}
    </ul>
  );
}
