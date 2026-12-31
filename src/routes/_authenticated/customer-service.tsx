import { useEffect, useRef, useState } from 'react';
import { createFileRoute, Link } from '@tanstack/react-router';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { z } from 'zod';
import {
  BookOpen,
  CalendarClock,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Headset,
  LayoutDashboard,
  Lock,
  RefreshCw,
  Search,
  ShieldAlert,
  ShieldCheck,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { pageHead } from '@/lib/seo';
import {
  fetchCsStageDirectory,
  fetchCsWorkspaceSummary,
  friendlyCsError,
  type AttentionState,
  type LifecycleStageKey,
  type SubjectKind,
} from '@/lib/customer-service';
import { CsCustomerCard } from '@/components/customer-service/CsCustomerCard';
import { CsCustomerProfileDrawer } from '@/components/customer-service/CsCustomerProfileDrawer';
import {
  CustomerSupportMoreView,
  EscalationsMoreView,
  FollowUpsMoreView,
  MyOverviewMoreView,
  SettingsAndGuideMoreView,
} from '@/components/customer-service/CsMoreViews';

const csSearchSchema = z.object({
  focus: z.string().optional().catch(undefined),
  stage: z.string().optional().catch(undefined),
  view: z.string().optional().catch(undefined),
});

export const Route = createFileRoute('/_authenticated/customer-service')({
  validateSearch: csSearchSchema,
  head: () =>
    pageHead('Customer Service Workspace', 'Customer Lifecycle, Development & Support Workspace', {
      noindex: true,
    }),
  component: CustomerServiceWorkspacePage,
});

type MoreViewKey = 'support' | 'follow_ups' | 'escalations' | 'overview' | 'guide';

const MORE_ITEMS: Array<{ key: MoreViewKey; label: string; icon: any }> = [
  { key: 'support', label: 'Customer Support & Relationship', icon: Headset },
  { key: 'follow_ups', label: 'Follow-ups', icon: CalendarClock },
  { key: 'escalations', label: 'Escalations', icon: ShieldAlert },
  { key: 'overview', label: 'My Overview', icon: LayoutDashboard },
  { key: 'guide', label: 'Settings & Guide', icon: BookOpen },
];

const PAGE_SIZE = 24;

function CustomerServiceWorkspacePage() {
  const search = Route.useSearch();
  const qc = useQueryClient();

  const [activeStage, setActiveStage] = useState<LifecycleStageKey>('business_setup');
  const [activeMore, setActiveMore] = useState<MoreViewKey | null>(null);

  const [stageGroup, setStageGroup] = useState<string>('');
  const [attentionFilter, setAttentionFilter] = useState<AttentionState | ''>('');
  const [unreadOnly, setUnreadOnly] = useState(false);
  const [protectedOnly, setProtectedOnly] = useState(false);
  const [subjectKind, setSubjectKind] = useState<SubjectKind | ''>('');
  const [queryText, setQueryText] = useState('');
  const [debouncedQuery, setDebouncedQuery] = useState('');
  const [pageOffset, setPageOffset] = useState(0);

  const [focusedUserId, setFocusedUserId] = useState<string | null>(search.focus ?? null);
  const moreRef = useRef<HTMLDetailsElement | null>(null);

  useEffect(() => {
    if (search.focus) setFocusedUserId(search.focus);
  }, [search.focus]);

  useEffect(() => {
    if (search.view && MORE_ITEMS.some((m) => m.key === search.view)) {
      setActiveMore(search.view as MoreViewKey);
    } else if (search.stage) {
      setActiveStage(search.stage as LifecycleStageKey);
      setActiveMore(null);
    }
  }, [search.view, search.stage]);

  useEffect(() => {
    const t = setTimeout(() => {
      setDebouncedQuery(queryText.trim());
      setPageOffset(0);
    }, 220);
    return () => clearTimeout(t);
  }, [queryText]);

  // Native disclosure state keeps the More control responsive without a React
  // state race. Close it when the user clicks anywhere outside the disclosure.
  useEffect(() => {
    const onDocClick = (e: MouseEvent) => {
      if (moreRef.current && !moreRef.current.contains(e.target as Node)) {
        moreRef.current.open = false;
      }
    };
    document.addEventListener('mousedown', onDocClick);
    return () => document.removeEventListener('mousedown', onDocClick);
  }, []);

  const {
    data: summary,
    isLoading: summaryLoading,
    error: summaryError,
    refetch: refetchSummary,
  } = useQuery({
    queryKey: ['cs-workspace-summary'],
    queryFn: fetchCsWorkspaceSummary,
  });

  // Sync default activeStage if config customized visible stages
  useEffect(() => {
    if (!summary?.stages?.length) return;
    if (!summary.stages.some((s) => s.key === activeStage)) {
      setActiveStage(summary.stages[0].key);
    }
  }, [summary?.stages, activeStage]);

  const currentStageMeta = summary?.stages.find((s) => s.key === activeStage);

  const {
    data: directoryData,
    isFetching: dirFetching,
    refetch: refetchDirectory,
  } = useQuery({
    queryKey: [
      'cs-stage-directory',
      activeStage,
      stageGroup,
      attentionFilter,
      unreadOnly,
      protectedOnly,
      subjectKind,
      debouncedQuery,
      pageOffset,
    ],
    enabled: Boolean(summary?.identity.is_agent) && activeMore === null,
    queryFn: () =>
      fetchCsStageDirectory({
        stage: protectedOnly ? null : activeStage,
        group: protectedOnly ? null : stageGroup || null,
        subject_kind: subjectKind || null,
        attention: attentionFilter || null,
        unread_only: unreadOnly,
        protected_only: protectedOnly,
        q: debouncedQuery || null,
        limit: PAGE_SIZE,
        offset: pageOffset,
      }),
  });

  const refreshWorkspace = () => {
    qc.invalidateQueries({ queryKey: ['cs-workspace-summary'] });
    qc.invalidateQueries({ queryKey: ['cs-stage-directory'] });
    refetchSummary();
    refetchDirectory();
  };

  if (summaryLoading) {
    return (
      <main className="mx-auto max-w-6xl px-4 py-8 text-xs text-muted-foreground">
        Loading Customer Service workspace…
      </main>
    );
  }

  if (summaryError || !summary?.identity.is_agent) {
    return (
      <main className="mx-auto max-w-md px-5 py-16 text-center">
        <ShieldCheck className="mx-auto size-11 text-muted-foreground" />
        <h1 className="mt-4 text-xl font-bold text-foreground">Customer Service Access Required</h1>
        <p className="mt-2 text-xs text-muted-foreground">
          {summaryError
            ? friendlyCsError(summaryError)
            : 'An active representative assignment with a Customer Service Display Name is required.'}
        </p>
        <div className="mt-5 flex justify-center gap-2">
          <Button asChild size="sm" variant="outline">
            <Link to="/">Back to Marketplace</Link>
          </Button>
          <Button asChild size="sm">
            <Link to="/admin/customer-service">Admin Command Center</Link>
          </Button>
        </div>
      </main>
    );
  }

  const totalCount = directoryData?.total_count ?? 0;
  const items = directoryData?.items ?? [];
  const totalPages = Math.max(Math.ceil(totalCount / PAGE_SIZE), 1);
  const currentPage = Math.floor(pageOffset / PAGE_SIZE) + 1;

  const moreAlertCount =
    (summary.counters.open_support_cases ?? 0) +
    (summary.counters.follow_ups_overdue ?? 0) +
    (summary.counters.open_escalations ?? 0);

  return (
    <div className="mx-auto max-w-7xl px-3 pb-28 pt-2.5 sm:px-5">
      {/* PRIMARY STAGE NAVIGATION BAR — Directly below SiteHeader, zero banner/KPI box noise above */}
      <nav
        aria-label="Customer Lifecycle Stages"
        className="sticky top-[56px] z-30 -mx-3 border-b border-border/80 bg-background/95 px-3 py-2.5 backdrop-blur-sm sm:mx-0 sm:rounded-2xl sm:border sm:px-3"
      >
        <div className="flex items-center gap-1.5">
          <div className="flex min-w-0 flex-1 items-center gap-1.5 overflow-x-auto no-scrollbar">
          {summary.stages.map((st) => {
            const selected = activeMore === null && activeStage === st.key;
            return (
              <button
                key={st.key}
                type="button"
                onClick={() => {
                  setActiveMore(null);
                  setProtectedOnly(false);
                  setActiveStage(st.key);
                  setStageGroup('');
                  setPageOffset(0);
                }}
                className={`inline-flex shrink-0 items-center gap-1.5 rounded-full border px-3.5 py-1.5 text-xs font-bold whitespace-nowrap transition ${
                  selected && !protectedOnly
                    ? 'border-primary bg-primary text-primary-foreground shadow-xs'
                    : 'border-border/80 bg-card text-foreground/85 hover:border-primary/40 hover:bg-secondary'
                }`}
              >
                <span>{st.display_label}</span>
                <span
                  className={`rounded-full px-1.5 py-0.5 text-[10px] font-extrabold ${
                    selected
                      ? 'bg-primary-foreground/20 text-primary-foreground'
                      : 'bg-secondary text-muted-foreground'
                  }`}
                >
                  {st.total_count}
                </span>
                {st.overdue_count > 0 && (
                  <span
                    title={`${st.overdue_count} overdue`}
                    className={`size-2 rounded-full ${
                      selected ? 'bg-amber-200' : 'bg-red-500'
                    }`}
                  />
                )}
              </button>
            );
          })}

          </div>

          {/* Native disclosure keeps More operable on touch and desktop; kept outside the stage scroller. */}
          <details
            ref={moreRef}
            className="group relative z-50 shrink-0"
          >
            <summary
              aria-label="More customer service sections"
              className={`inline-flex cursor-pointer list-none items-center gap-1.5 rounded-full border px-3.5 py-1.5 text-xs font-bold whitespace-nowrap transition [&::-webkit-details-marker]:hidden ${
                activeMore !== null
                  ? 'border-primary bg-primary text-primary-foreground shadow-xs'
                  : 'border-border/80 bg-card text-foreground/85 hover:border-primary/40 hover:bg-secondary'
              }`}
            >
              <span>
                {activeMore
                  ? MORE_ITEMS.find((m) => m.key === activeMore)?.label.split('&')[0].trim()
                  : 'More'}
              </span>
              {moreAlertCount > 0 && (
                <span
                  className={`rounded-full px-1.5 py-0.5 text-[10px] font-extrabold ${
                    activeMore !== null
                      ? 'bg-primary-foreground/20 text-primary-foreground'
                      : 'bg-rose-500/20 text-rose-400'
                  }`}
                >
                  {moreAlertCount}
                </span>
              )}
              <ChevronDown className="size-3.5 transition group-open:rotate-180" />
            </summary>

            <div className="absolute right-0 top-full z-[60] mt-2 w-[min(18rem,calc(100vw-1.5rem))] rounded-2xl border border-border bg-card p-1.5 shadow-xl">
              {MORE_ITEMS.map((item) => {
                const Icon = item.icon;
                const countBadge =
                  item.key === 'support'
                    ? summary.counters.open_support_cases
                    : item.key === 'follow_ups'
                      ? summary.counters.follow_ups_overdue + summary.counters.follow_ups_due_today
                      : item.key === 'escalations'
                        ? summary.counters.open_escalations
                        : 0;
                return (
                  <button
                    key={item.key}
                    type="button"
                    onClick={() => {
                      setActiveMore(item.key);
                      if (moreRef.current) moreRef.current.open = false;
                    }}
                    className={`flex w-full items-center justify-between gap-2 rounded-xl px-3 py-2.5 text-left text-xs font-semibold transition ${
                      activeMore === item.key
                        ? 'bg-primary text-primary-foreground'
                        : 'text-foreground hover:bg-secondary'
                    }`}
                  >
                    <span className="flex items-center gap-2">
                      <Icon className="size-4 shrink-0" />
                      <span>{item.label}</span>
                    </span>
                    {countBadge > 0 && (
                      <span className="rounded-full bg-rose-500/20 px-2 py-0.5 text-[10px] font-bold text-rose-300">
                        {countBadge}
                      </span>
                    )}
                  </button>
                );
              })}
            </div>
          </details>
        </div>
      </nav>

      {/* ACTIVE STAGE QUEUE OR SELECTED "MORE" PAGE */}
      <main className="mt-4">
        {activeMore === 'support' ? (
          <CustomerSupportMoreView
            summary={summary}
            onSelectCustomer={(uid) => setFocusedUserId(uid)}
            onRefreshSummary={refreshWorkspace}
          />
        ) : activeMore === 'follow_ups' ? (
          <FollowUpsMoreView
            onSelectCustomer={(uid) => setFocusedUserId(uid)}
            onRefreshSummary={refreshWorkspace}
          />
        ) : activeMore === 'escalations' ? (
          <EscalationsMoreView onSelectCustomer={(uid) => setFocusedUserId(uid)} />
        ) : activeMore === 'overview' ? (
          <MyOverviewMoreView summary={summary} />
        ) : activeMore === 'guide' ? (
          <SettingsAndGuideMoreView summary={summary} />
        ) : (
          <div className="space-y-3.5">
            {/* Dynamic Backend Stage Groups (hidden only when viewing global Do Not Touch cross-stage filter) */}
            {currentStageMeta && !protectedOnly && (
              <div className="flex flex-wrap items-center gap-1.5">
                <button
                  type="button"
                  onClick={() => {
                    setStageGroup('');
                    setPageOffset(0);
                  }}
                  className={`rounded-full border px-3 py-1 text-xs font-semibold transition ${
                    stageGroup === ''
                      ? 'border-foreground bg-foreground text-background'
                      : 'border-border bg-card text-muted-foreground hover:text-foreground'
                  }`}
                >
                  All ({currentStageMeta.total_count})
                </button>

                {currentStageMeta.groups.map((grp) => (
                  <button
                    key={grp.group_key}
                    type="button"
                    onClick={() => {
                      setStageGroup(grp.group_key);
                      setPageOffset(0);
                    }}
                    className={`rounded-full border px-3 py-1 text-xs font-semibold transition ${
                      stageGroup === grp.group_key
                        ? 'border-primary bg-primary/15 text-primary'
                        : 'border-border bg-card text-muted-foreground hover:text-foreground'
                    }`}
                  >
                    {grp.display_label} ({grp.count})
                  </button>
                ))}
              </div>
            )}

            {protectedOnly && (
              <div className="flex flex-wrap items-center justify-between gap-2 rounded-2xl border border-rose-500/35 bg-rose-500/10 px-3.5 py-2.5 text-xs">
                <div className="flex items-center gap-2">
                  <Lock className="size-3.5 shrink-0 text-rose-400" />
                  <span className="font-bold text-rose-300">
                    Global Do Not Touch Filter (All Stages)
                  </span>
                  <span className="text-muted-foreground">
                    — Accounts retain their real lifecycle stage; outreach is locked unless Founder grants Contact Authorisation.
                  </span>
                </div>
                <button
                  type="button"
                  onClick={() => {
                    setProtectedOnly(false);
                    setPageOffset(0);
                  }}
                  className="font-bold text-foreground underline"
                >
                  Back to Stage Queue
                </button>
              </div>
            )}

            {/* Search, Type & Attention Filters */}
            <div className="flex flex-wrap items-center gap-2">
              <div className="relative min-w-[200px] flex-1">
                <Search className="pointer-events-none absolute left-3 top-1/2 size-3.5 -translate-y-1/2 text-muted-foreground" />
                <Input
                  placeholder="Search business, owner, phone, city or locality…"
                  value={queryText}
                  onChange={(e) => setQueryText(e.target.value)}
                  className="h-9 rounded-full pl-8 text-xs"
                />
              </div>

              <select
                value={attentionFilter}
                onChange={(e) => {
                  setAttentionFilter(e.target.value as AttentionState | '');
                  setPageOffset(0);
                }}
                className="h-9 rounded-full border border-input bg-card px-3 text-xs"
              >
                <option value="">All Attention States</option>
                <option value="escalated">Escalated First</option>
                <option value="overdue">Overdue Only</option>
                <option value="due_soon">Due Soon (Warning)</option>
                <option value="on_track">On Track</option>
                <option value="do_not_touch">Do Not Touch (Founder)</option>
                <option value="completed">Protected</option>
                <option value="opted_out">Opted Out</option>
              </select>

              <select
                value={subjectKind}
                onChange={(e) => {
                  setSubjectKind(e.target.value as SubjectKind | '');
                  setPageOffset(0);
                }}
                className="h-9 rounded-full border border-input bg-card px-3 text-xs"
              >
                <option value="">Merchants &amp; Services</option>
                <option value="product_merchant">Product Merchants</option>
                <option value="service_provider">Service Providers</option>
              </select>

              {((summary.counters.do_not_touch_total ?? 0) > 0 || protectedOnly) && (
                <button
                  type="button"
                  onClick={() => {
                    setProtectedOnly((v) => !v);
                    setPageOffset(0);
                  }}
                  className={`inline-flex h-9 items-center gap-1.5 rounded-full border px-3 text-xs font-semibold transition ${
                    protectedOnly
                      ? 'border-rose-500 bg-rose-500/20 text-rose-200'
                      : 'border-border bg-card text-muted-foreground hover:text-foreground'
                  }`}
                >
                  <Lock className="size-3" />
                  <span>Do Not Touch ({summary.counters.do_not_touch_total ?? 0})</span>
                </button>
              )}

              <button
                type="button"
                onClick={() => {
                  setUnreadOnly((v) => !v);
                  setPageOffset(0);
                }}
                className={`h-9 rounded-full border px-3 text-xs font-semibold transition ${
                  unreadOnly
                    ? 'border-primary bg-primary text-primary-foreground'
                    : 'border-border bg-card text-muted-foreground hover:text-foreground'
                }`}
              >
                Unread ({currentStageMeta?.unread_count ?? 0})
              </button>

              <Button
                size="icon"
                variant="outline"
                onClick={refreshWorkspace}
                title="Refresh queue"
                className="rounded-full"
              >
                <RefreshCw className={`size-3.5 ${dirFetching ? 'animate-spin' : ''}`} />
              </Button>
            </div>

            {/* Customer Cards Grid */}
            {items.length === 0 ? (
              <div className="rounded-2xl border border-border bg-card p-8 text-center">
                <p className="text-sm font-bold text-foreground">No accounts match these filters</p>
                <p className="mt-1 text-xs text-muted-foreground">
                  Accounts move between stages automatically as sellers update setup, upload listings, fund Zitro Coins, or respond.
                </p>
              </div>
            ) : (
              <div className="grid grid-cols-1 gap-3 md:grid-cols-2 lg:grid-cols-3">
                {items.map((item) => (
                  <CsCustomerCard
                    key={item.user_id}
                    item={item}
                    csDisplayName={summary.identity.cs_display_name}
                    onSelect={(uid) => setFocusedUserId(uid)}
                    onLaunchLogged={refreshWorkspace}
                  />
                ))}
              </div>
            )}

            {/* Pagination */}
            {totalCount > PAGE_SIZE && (
              <div className="flex items-center justify-between pt-2 text-xs text-muted-foreground">
                <span>
                  Showing {pageOffset + 1}–{Math.min(pageOffset + PAGE_SIZE, totalCount)} of {totalCount}
                </span>
                <div className="flex items-center gap-1.5">
                  <Button
                    size="sm"
                    variant="outline"
                    disabled={pageOffset === 0}
                    onClick={() => setPageOffset((p) => Math.max(0, p - PAGE_SIZE))}
                  >
                    <ChevronLeft className="size-3.5" /> Prev
                  </Button>
                  <span className="px-2 font-semibold text-foreground">
                    Page {currentPage} / {totalPages}
                  </span>
                  <Button
                    size="sm"
                    variant="outline"
                    disabled={pageOffset + PAGE_SIZE >= totalCount}
                    onClick={() => setPageOffset((p) => p + PAGE_SIZE)}
                  >
                    Next <ChevronRight className="size-3.5" />
                  </Button>
                </div>
              </div>
            )}
          </div>
        )}
      </main>

      {/* FULL 6-PART SLIDE-OVER / MOBILE FULLSCREEN CUSTOMER DOSSIER */}
      <CsCustomerProfileDrawer
        targetUserId={focusedUserId}
        csDisplayName={summary.identity.cs_display_name}
        onClose={() => setFocusedUserId(null)}
        onMutated={refreshWorkspace}
      />
    </div>
  );
}
