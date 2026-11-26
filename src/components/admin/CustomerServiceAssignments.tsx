import { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertCircle,
  AlertTriangle,
  BadgeAlert,
  BadgeCheck,
  Building2,
  Calendar,
  Check,
  CheckCircle2,
  Clock,
  CreditCard,
  ExternalLink,
  Eye,
  FileCheck,
  FileText,
  Filter,
  HeadphonesIcon,
  HelpCircle,
  History,
  Layers,
  MapPin,
  MessageCircle,
  Phone,
  RefreshCw,
  Search,
  Shield,
  ShieldAlert,
  Sparkles,
  User,
  UserCheck,
  Users,
  X,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { useLocationReference, useRegionCities } from '@/components/LocationSelector';
import { parseDbError } from '@/lib/db-errors';
import {
  CS_ESCALATION_CATEGORIES,
  CS_FEEDBACK_CATEGORIES,
  CS_STATUS_META,
  csRpc,
  fetchAdminCsDirectory,
  fetchAdminCsOverview,
  fetchAdminEscalations,
  fetchAdminFeedback,
  fetchAdminRepDossier,
  logAdminQcReview,
  resolveAdminEscalation,
  type CsEscalationCategory,
  type CsWorkflowStatus,
  cleanCsName,
} from '@/lib/customer-service';

type FounderCsTab = 'overview' | 'representatives' | 'businesses' | 'escalations' | 'qc' | 'intelligence';

interface AssignmentRow {
  agent_user_id: string;
  display_name: string | null;
  email: string | null;
  is_enabled: boolean;
  country_codes: string[];
  region_ids: string[];
  city_ids: string[];
  region_names: string[];
  city_names: string[];
  note: string | null;
  updated_at: string;
  created_at: string;
  contacts_total: number;
  contacts_30d: number;
  inspections_count: number;
  showrooms_completed: number;
  conversions_count: number;
  open_escalations: number;
  overdue_follow_ups: number;
  last_activity_at: string | null;
}

interface AccountHit {
  user_id: string;
  email: string | null;
  display_name: string | null;
}

async function searchAccounts(q: string): Promise<AccountHit[]> {
  const v2 = await csRpc('admin_list_accounts_v2', { p_q: q, p_search: q, p_role: 'all', p_limit: 8, p_offset: 0 });
  if (!v2.error) return v2.data ?? [];
  const v1 = await csRpc('admin_list_accounts', { p_q: q, p_limit: 8, p_offset: 0 });
  if (v1.error) throw v1.error;
  return v1.data ?? [];
}

export function CustomerServiceAssignments() {
  const qc = useQueryClient();
  const loc = useLocationReference();
  const [activeTab, setActiveTab] = useState<FounderCsTab>('overview');

  // Overview Date Filter
  const [dateRange, setDateRange] = useState<'all' | '7d' | '30d' | '90d'>('all');
  const sinceDate = useMemo(() => {
    if (dateRange === '7d') return new Date(Date.now() - 7 * 86400000).toISOString();
    if (dateRange === '30d') return new Date(Date.now() - 30 * 86400000).toISOString();
    if (dateRange === '90d') return new Date(Date.now() - 90 * 86400000).toISOString();
    return null;
  }, [dateRange]);

  const overviewQuery = useQuery({
    queryKey: ['admin-cs-overview', sinceDate],
    queryFn: () => fetchAdminCsOverview(sinceDate),
  });

  // Reps List
  const repsList = useQuery({
    queryKey: ['admin-cs-assignments'],
    queryFn: async () => {
      const { data, error } = await csRpc('admin_list_customer_service_assignments');
      if (error) throw error;
      return (data ?? []) as AssignmentRow[];
    },
  });

  // Selected Rep for Dossier
  const [selectedRepId, setSelectedRepId] = useState<string | null>(null);

  // Assignment Form State
  const [q, setQ] = useState('');
  const [user, setUser] = useState<AccountHit | null>(null);
  const [countries, setCountries] = useState<string[]>([]);
  const [regions, setRegions] = useState<string[]>([]);
  const [cities, setCities] = useState<{ id: string; name: string }[]>([]);
  const [cityRegion, setCityRegion] = useState('');
  const [internalNote, setInternalNote] = useState('');
  const [csDisplayName, setCsDisplayName] = useState('');
  const csNameClean = cleanCsName(csDisplayName);
  const regionCities = useRegionCities(cityRegion);

  const hits = useQuery({
    queryKey: ['admin-cs-user-search', q],
    enabled: q.trim().length >= 2 && !user,
    queryFn: () => searchAccounts(q.trim()),
  });

  const regionOptions = useMemo(
    () => (loc.data?.regions ?? []).filter((r) => countries.includes(r.country_code)),
    [loc.data, countries]
  );
  const regionName = (id: string) => loc.data?.regions.find((r) => r.id === id)?.name ?? id;

  const resetForm = () => {
    setUser(null);
    setQ('');
    setCountries([]);
    setRegions([]);
    setCities([]);
    setCityRegion('');
    setInternalNote('');
    setCsDisplayName('');
  };

  const identities = useQuery({
    queryKey: ['admin-cs-identities'],
    queryFn: async () => {
      const { data, error } = await csRpc('admin_list_customer_service_identities');
      if (error) throw error;
      return new Map(((data ?? []) as { agent_user_id: string; customer_service_display_name: string | null }[])
        .map((r) => [r.agent_user_id, r.customer_service_display_name]));
    },
  });

  const refreshAll = () => {
    void qc.invalidateQueries({ queryKey: ['admin-cs-identities'] });
    void qc.invalidateQueries({ queryKey: ['admin-cs-assignments'] });
    void qc.invalidateQueries({ queryKey: ['admin-cs-overview'] });
  };

  const assignMutation = useMutation({
    mutationFn: async () => {
      if (!csNameClean) throw new Error('Customer Service Display Name is required.');
      const { error } = await csRpc('admin_save_customer_service_representative', {
        p_user: user!.user_id,
        p_display_name: csNameClean,
        p_country_codes: countries,
        p_region_ids: regions,
        p_city_ids: cities.map((c) => c.id),
        p_note: internalNote || null,
      });
      if (error) throw error;
    },
    onSuccess: () => {
      toast.success('Customer Service representative coverage saved');
      resetForm();
      refreshAll();
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  const revokeMutation = useMutation({
    mutationFn: async (id: string) => {
      const { error } = await csRpc('admin_revoke_customer_service_assignment', {
        p_user: id,
        p_reason: 'Revoked by founder in Command Center',
      });
      if (error) throw error;
    },
    onSuccess: () => {
      toast.success('Representative access revoked');
      refreshAll();
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  const editRep = (a: AssignmentRow) => {
    setUser({ user_id: a.agent_user_id, email: a.email, display_name: a.display_name });
    setCountries(a.country_codes);
    setRegions(a.region_ids);
    setCities(a.city_ids.map((id, i) => ({ id, name: a.city_names[i] ?? id })));
    setInternalNote(a.note ?? '');
    setCsDisplayName(identities.data?.get(a.agent_user_id) ?? '');
    setActiveTab('representatives');
    setTimeout(() => {
      document.getElementById('cs-assign-form')?.scrollIntoView({ behavior: 'smooth', block: 'start' });
    }, 50);
  };

  const openAssignForm = () => {
    resetForm();
    setActiveTab('representatives');
    setTimeout(() => {
      const formEl = document.getElementById('cs-assign-form');
      formEl?.scrollIntoView({ behavior: 'smooth', block: 'start' });
      const searchInput = document.getElementById('cs-user-search-input');
      searchInput?.focus();
    }, 50);
  };

  const isExistingRep = useMemo(
    () => !!user && (repsList.data ?? []).some((r) => r.agent_user_id === user.user_id),
    [user, repsList.data]
  );

  const countryLabel = (code: string) => {
    const c = (loc.data?.countries ?? []).find((x) => x.code === code);
    return c ? `${c.name} (${c.code})` : code;
  };

  const m = overviewQuery.data;

  return (
    <div className="space-y-6">
      {/* Founder Command Sub-navigation & Prominent Assign Action */}
      <div className="flex flex-wrap items-center justify-between gap-3 border-b pb-3">
        <div className="flex items-center gap-2 overflow-x-auto">
          <button
            type="button"
            onClick={() => setActiveTab('overview')}
            className={`flex items-center gap-1.5 rounded-lg px-3.5 py-1.5 text-xs font-bold transition whitespace-nowrap ${
              activeTab === 'overview'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
            }`}
          >
            <Layers className="size-3.5" />
            <span>Department Overview</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('representatives')}
            className={`flex items-center gap-1.5 rounded-lg px-3.5 py-1.5 text-xs font-bold transition whitespace-nowrap ${
              activeTab === 'representatives'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
            }`}
          >
            <HeadphonesIcon className="size-3.5" />
            <span>Representatives ({repsList.data?.length ?? 0})</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('businesses')}
            className={`flex items-center gap-1.5 rounded-lg px-3.5 py-1.5 text-xs font-bold transition whitespace-nowrap ${
              activeTab === 'businesses'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
            }`}
          >
            <Building2 className="size-3.5" />
            <span>Business Oversight</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('escalations')}
            className={`flex items-center gap-1.5 rounded-lg px-3.5 py-1.5 text-xs font-bold transition whitespace-nowrap ${
              activeTab === 'escalations'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
            }`}
          >
            <ShieldAlert className="size-3.5" />
            <span>Escalations</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('qc')}
            className={`flex items-center gap-1.5 rounded-lg px-3.5 py-1.5 text-xs font-bold transition whitespace-nowrap ${
              activeTab === 'qc'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
            }`}
          >
            <FileCheck className="size-3.5" />
            <span>Quality Control</span>
          </button>

          <button
            type="button"
            onClick={() => setActiveTab('intelligence')}
            className={`flex items-center gap-1.5 rounded-lg px-3.5 py-1.5 text-xs font-bold transition whitespace-nowrap ${
              activeTab === 'intelligence'
                ? 'bg-primary text-primary-foreground shadow-xs'
                : 'bg-secondary/60 text-muted-foreground hover:bg-secondary hover:text-foreground'
            }`}
          >
            <HelpCircle className="size-3.5" />
            <span>Customer Intelligence</span>
          </button>
        </div>

        <Button
          type="button"
          size="sm"
          onClick={openAssignForm}
          className="text-xs font-bold shadow-xs shrink-0"
        >
          + Assign Customer Service Representative
        </Button>
      </div>

      {/* SECTION 1: DEPARTMENT OVERVIEW */}
      {activeTab === 'overview' && (
        <section className="space-y-5">
          {overviewQuery.error && (
            <div role="alert" className="flex items-center justify-between rounded-xl border border-destructive/30 bg-destructive/10 px-4 py-3 text-xs text-destructive">
              <span>Failed to load department overview: {parseDbError(overviewQuery.error).message}</span>
              <Button size="sm" variant="outline" onClick={() => void overviewQuery.refetch()} className="h-7 text-xs">
                Retry
              </Button>
            </div>
          )}
          <div className="flex items-center justify-between gap-3 flex-wrap">
            <div>
              <h3 className="text-base font-bold text-foreground">Department-Wide Performance & Pipeline</h3>
              <p className="text-xs text-muted-foreground">
                Live metrics aggregated directly from official database records across all representative scopes.
              </p>
            </div>

            <div className="flex items-center gap-1 bg-secondary/60 p-1 rounded-lg">
              {(
                [
                  { id: 'all', label: 'All Time' },
                  { id: '30d', label: 'Last 30 Days' },
                  { id: '7d', label: 'Last 7 Days' },
                ] as const
              ).map((f) => (
                <button
                  key={f.id}
                  type="button"
                  onClick={() => setDateRange(f.id)}
                  className={`rounded-md px-2.5 py-1 text-xs font-bold transition ${
                    dateRange === f.id ? 'bg-background text-foreground shadow-xs' : 'text-muted-foreground'
                  }`}
                >
                  {f.label}
                </button>
              ))}
            </div>
          </div>

          {m && (
            <div className="grid grid-cols-2 sm:grid-cols-4 lg:grid-cols-5 gap-3">
              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-muted-foreground font-medium block">Active Reps</span>
                <span className="text-2xl font-black text-foreground mt-1 block">{m.active_representatives}</span>
                <span className="text-[11px] text-muted-foreground">{m.total_representatives} total assigned</span>
              </div>

              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-muted-foreground font-medium block">Total Businesses</span>
                <span className="text-2xl font-black text-foreground mt-1 block">{m.total_businesses_pipeline}</span>
                <span className="text-[11px] text-muted-foreground">{m.new_registrations} new registrations</span>
              </div>

              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-amber-600 dark:text-amber-400 font-semibold block flex items-center gap-1">
                  <Clock className="size-3.5" /> Awaiting Review
                </span>
                <span className="text-2xl font-black text-foreground mt-1 block">{m.awaiting_review}</span>
                <span className="text-[11px] text-muted-foreground">Uninspected showrooms</span>
              </div>

              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-destructive font-semibold block flex items-center gap-1">
                  <AlertTriangle className="size-3.5" /> Incomplete
                </span>
                <span className="text-2xl font-black text-destructive mt-1 block">{m.incomplete_showrooms}</span>
                <span className="text-[11px] text-muted-foreground">Has deficiencies / &lt;3 products</span>
              </div>

              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-emerald-600 dark:text-emerald-400 font-semibold block flex items-center gap-1">
                  <CheckCircle2 className="size-3.5" /> Completed Showrooms
                </span>
                <span className="text-2xl font-black text-emerald-600 dark:text-emerald-400 mt-1 block">{m.completed_showrooms}</span>
                <span className="text-[11px] text-muted-foreground">Passed 3-product rule</span>
              </div>

              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-blue-600 dark:text-blue-400 font-semibold block flex items-center gap-1">
                  <MessageCircle className="size-3.5" /> Contacted
                </span>
                <span className="text-2xl font-black text-foreground mt-1 block">{m.businesses_contacted}</span>
                <span className="text-[11px] text-muted-foreground">{m.awaiting_response} awaiting response</span>
              </div>

              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-primary font-semibold block flex items-center gap-1">
                  <CreditCard className="size-3.5" /> Sub. Interested
                </span>
                <span className="text-2xl font-black text-primary mt-1 block">{m.interested_businesses}</span>
                <span className="text-[11px] text-muted-foreground">{m.awaiting_payment} awaiting payment</span>
              </div>

              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-emerald-600 dark:text-emerald-400 font-semibold block flex items-center gap-1">
                  <BadgeCheck className="size-3.5" /> Verified Paid
                </span>
                <span className="text-2xl font-black text-emerald-600 dark:text-emerald-400 mt-1 block">{m.verified_paid_subscribers}</span>
                <span className="text-[11px] text-muted-foreground">Confirmed paid subscribers</span>
              </div>

              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-purple-600 dark:text-purple-400 font-semibold block flex items-center gap-1">
                  <Calendar className="size-3.5" /> Follow-ups Due
                </span>
                <span className="text-2xl font-black text-foreground mt-1 block">{m.follow_ups_due}</span>
                <span className="text-[11px] text-destructive font-semibold">{m.overdue_follow_ups} overdue</span>
              </div>

              <div className="rounded-xl border bg-card p-4">
                <span className="text-xs text-destructive font-semibold block flex items-center gap-1">
                  <ShieldAlert className="size-3.5" /> Open Escalations
                </span>
                <span className="text-2xl font-black text-destructive mt-1 block">{m.open_escalations}</span>
                <span className="text-[11px] text-muted-foreground">{m.resolved_escalations} resolved</span>
              </div>
            </div>
          )}

          {/* Performance Rate Indicators */}
          {m && Number(m.total_businesses_pipeline) > 0 && (
            <div className="rounded-xl border bg-card p-4 space-y-3">
              <h4 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Department Operational Efficiency Rates</h4>
              <div className="grid grid-cols-1 sm:grid-cols-4 gap-4 text-xs">
                <div>
                  <span className="text-muted-foreground">Showroom Completion Rate</span>
                  <p className="text-lg font-black text-foreground mt-0.5">
                    {Math.round((Number(m.completed_showrooms) / Number(m.total_businesses_pipeline)) * 100)}%
                  </p>
                </div>
                <div>
                  <span className="text-muted-foreground">Contact Coverage Rate</span>
                  <p className="text-lg font-black text-foreground mt-0.5">
                    {Math.round((Number(m.businesses_contacted) / Number(m.total_businesses_pipeline)) * 100)}%
                  </p>
                </div>
                <div>
                  <span className="text-muted-foreground">Subscription Interest Rate</span>
                  <p className="text-lg font-black text-foreground mt-0.5">
                    {Math.round((Number(m.interested_businesses) / Number(m.total_businesses_pipeline)) * 100)}%
                  </p>
                </div>
                <div>
                  <span className="text-muted-foreground">Verified Paid Conversion Rate</span>
                  <p className="text-lg font-black text-foreground mt-0.5">
                    {Math.round((Number(m.verified_paid_subscribers) / Number(m.total_businesses_pipeline)) * 100)}%
                  </p>
                </div>
              </div>
            </div>
          )}
        </section>
      )}

      {/* SECTION 2: REPRESENTATIVE MANAGEMENT */}
      {activeTab === 'representatives' && (
        <div className="space-y-6">
          {/* Assignment / Edit Form */}
          <section id="cs-assign-form" className="space-y-4 rounded-xl border bg-card p-5 shadow-xs">
            <div className="flex items-center justify-between gap-2 flex-wrap">
              <div>
                <h2 className="flex items-center gap-2 text-sm font-bold text-foreground">
                  <HeadphonesIcon className="size-4 text-primary" />
                  <span>Appoint New Customer Service Representative</span>
                </h2>
                <p className="text-xs text-muted-foreground mt-0.5">
                  Search any existing registered account, assign country/region/city coverage, and activate representative access.
                </p>
              </div>
              {isExistingRep && (
                <span className="rounded-full bg-primary/10 px-2.5 py-0.5 text-[11px] font-bold text-primary">
                  Editing Existing Representative
                </span>
              )}
            </div>

            {user ? (
              <div className="flex items-center justify-between rounded-lg border bg-secondary/70 px-3.5 py-2.5 text-sm">
                <div>
                  <span className="text-[11px] font-bold uppercase tracking-wider text-primary block">Selected Account</span>
                  <span className="font-bold text-foreground">{user.display_name || user.email}</span>
                  <span className="text-xs text-muted-foreground ml-2">{user.email}</span>
                </div>
                <button
                  type="button"
                  aria-label="Clear user"
                  onClick={resetForm}
                  className="flex items-center gap-1 rounded-md px-2 py-1 text-xs font-semibold text-muted-foreground hover:bg-background hover:text-foreground"
                >
                  <X className="size-3.5" />
                  <span>Change</span>
                </button>
              </div>
            ) : (
              <div className="relative">
                <Search className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
                <Input
                  id="cs-user-search-input"
                  aria-label="Find registered user"
                  placeholder="Search registered user by email or name..."
                  value={q}
                  onChange={(e) => setQ(e.target.value)}
                  className="pl-9 h-9 text-xs"
                />
                {q.trim().length >= 2 && (
                  <div className="absolute z-20 mt-1 w-full rounded-lg border bg-popover shadow-lg max-h-56 overflow-y-auto">
                    {hits.isLoading && (
                      <p className="px-3.5 py-3 text-xs text-muted-foreground">Searching registered accounts…</p>
                    )}
                    {hits.error && (
                      <p role="alert" className="px-3.5 py-3 text-xs text-destructive">
                        Account search failed: {parseDbError(hits.error).message}
                      </p>
                    )}
                    {!hits.isLoading && !hits.error && (hits.data ?? []).length === 0 && (
                      <p className="px-3.5 py-3 text-xs text-muted-foreground">
                        No registered accounts found matching "{q.trim()}".
                      </p>
                    )}
                    {(hits.data ?? []).length > 0 && (
                      <ul className="divide-y">
                        {hits.data!.map((h) => (
                          <li key={h.user_id}>
                            <button
                              type="button"
                              onClick={() => {
                                setUser(h);
                                setQ('');
                              }}
                              className="w-full px-3.5 py-2.5 text-left text-xs hover:bg-secondary flex items-center justify-between gap-2"
                            >
                              <span className="font-semibold text-foreground">{h.display_name || '—'}</span>
                              <span className="text-muted-foreground">{h.email}</span>
                            </button>
                          </li>
                        ))}
                      </ul>
                    )}
                  </div>
                )}
              </div>
            )}

            {/* Geographical Jurisdiction Selectors */}
            <div className="grid gap-3 sm:grid-cols-3 pt-1">
              <label className="space-y-1 text-xs font-semibold text-foreground">
                Countries (Required)
                <select
                  multiple
                  aria-label="Countries"
                  value={countries}
                  onChange={(e) => {
                    const next = Array.from(e.target.selectedOptions, (o) => o.value);
                    setCountries(next);
                    setRegions((r) => r.filter((id) => next.includes(loc.data?.regions.find((x) => x.id === id)?.country_code ?? '')));
                    setCities([]);
                    setCityRegion('');
                  }}
                  className="h-32 w-full rounded-md border bg-background p-1 text-xs font-normal"
                >
                  {(loc.data?.countries ?? []).map((c) => (
                    <option key={c.code} value={c.code}>
                      {c.name} ({c.code})
                    </option>
                  ))}
                </select>
              </label>

              <label className="space-y-1 text-xs font-semibold text-foreground">
                Regions / States (Optional)
                <select
                  multiple
                  aria-label="Regions / States"
                  value={regions}
                  onChange={(e) => setRegions(Array.from(e.target.selectedOptions, (o) => o.value))}
                  className="h-32 w-full rounded-md border bg-background p-1 text-xs font-normal"
                >
                  {regionOptions.map((r) => (
                    <option key={r.id} value={r.id}>
                      {r.name} ({r.country_code})
                    </option>
                  ))}
                </select>
              </label>

              <div className="space-y-1 text-xs font-semibold text-foreground">
                <span>Specific Cities (Optional)</span>
                <select
                  aria-label="Region for city"
                  value={cityRegion}
                  onChange={(e) => setCityRegion(e.target.value)}
                  className="w-full rounded-md border bg-background p-1.5 text-xs font-normal"
                >
                  <option value="">Pick a region to select cities…</option>
                  {regionOptions.map((r) => (
                    <option key={r.id} value={r.id}>
                      {r.name}
                    </option>
                  ))}
                </select>

                <select
                  aria-label="Add city"
                  value=""
                  onChange={(e) => {
                    const c = regionCities.data?.find((x) => x.id === e.target.value);
                    if (c && !cities.some((x) => x.id === c.id)) setCities([...cities, { id: c.id, name: c.name }]);
                  }}
                  disabled={!cityRegion}
                  className="w-full rounded-md border bg-background p-1.5 text-xs font-normal"
                >
                  <option value="">Add city…</option>
                  {(regionCities.data ?? []).map((c) => (
                    <option key={c.id} value={c.id}>
                      {c.name}
                    </option>
                  ))}
                </select>

                <div className="flex flex-wrap gap-1 max-h-16 overflow-y-auto">
                  {cities.map((c) => (
                    <button
                      key={c.id}
                      type="button"
                      onClick={() => setCities(cities.filter((x) => x.id !== c.id))}
                      className="rounded-full bg-secondary px-2 py-0.5 text-[11px] font-normal hover:bg-destructive hover:text-white"
                    >
                      {c.name} ×
                    </button>
                  ))}
                </div>
              </div>
            </div>

            {/* Explicit Coverage Explanation Banner */}
            <div className="rounded-lg border bg-secondary/40 p-3 text-xs space-y-1">
              <div className="flex items-center gap-1.5 font-bold text-foreground">
                <MapPin className="size-3.5 text-primary" />
                <span>Assigned Geographic Coverage Summary</span>
              </div>
              {countries.length === 0 ? (
                <p className="text-muted-foreground">
                  Select at least one country above to define this representative's operational territory.
                </p>
              ) : (
                <div className="space-y-0.5 text-muted-foreground">
                  <p>
                    <strong className="text-foreground">Country Coverage:</strong>{' '}
                    {countries.map(countryLabel).join(', ')}
                  </p>
                  <p>
                    <strong className="text-foreground">Region / State Scope:</strong>{' '}
                    {regions.length > 0
                      ? regions.map(regionName).join(', ')
                      : cities.length === 0
                      ? `Full-Country Coverage — all states/regions and cities in ${countries.map(countryLabel).join(', ')}`
                      : 'Restricted to selected cities below'}
                  </p>
                  {cities.length > 0 && (
                    <p>
                      <strong className="text-foreground">City Scope:</strong>{' '}
                      {cities.map((c) => c.name).join(', ')}
                    </p>
                  )}
                </div>
              )}
            </div>

            <div>
              <label htmlFor="cs-display-name" className="text-xs font-semibold text-foreground block mb-1">
                Customer Service Display Name <span className="text-destructive">*</span>
              </label>
              <Input
                id="cs-display-name"
                value={csDisplayName}
                onChange={(e) => setCsDisplayName(e.target.value)}
                placeholder="Enter representative's name"
                maxLength={80}
                required
                aria-invalid={!!user && !csNameClean}
                className="text-xs"
              />
              <p className="mt-1 text-[11px] text-muted-foreground">
                This is the name customers see when this representative introduces themselves on WhatsApp.
              </p>
            </div>

            <div>
              <label className="text-xs font-semibold text-foreground block mb-1">Internal Founder Note</label>
              <Input
                value={internalNote}
                onChange={(e) => setInternalNote(e.target.value)}
                placeholder="Optional management instructions or role designation..."
                className="text-xs"
              />
            </div>

            <div className="flex items-center justify-between pt-2">
              <p className="text-[11px] text-muted-foreground">
                {countries.length === 0
                  ? 'Select a user and at least one country to enable assignment.'
                  : regions.length === 0 && cities.length === 0
                  ? `Full-country coverage active for ${countries.join(', ')}.`
                  : `Narrowed jurisdiction: ${[...regions.map(regionName), ...cities.map((c) => c.name)].join(', ')}.`}
              </p>

              <Button
                size="sm"
                disabled={!user || !csNameClean || countries.length === 0 || assignMutation.isPending}
                onClick={() => assignMutation.mutate()}
                className="text-xs font-bold"
              >
                {assignMutation.isPending
                  ? 'Saving Coverage…'
                  : isExistingRep
                  ? 'Save Representative Assignment'
                  : 'Assign Representative'}
              </Button>
            </div>
          </section>

          {/* Representatives List with Deep Operational Counters */}
          <section className="rounded-xl border bg-card shadow-xs">
            <h2 className="border-b px-4 py-3 text-sm font-bold text-foreground">
              Active & Appointed Representatives
            </h2>
            {repsList.error && (
              <div role="alert" className="flex items-center justify-between px-4 py-3 text-xs text-destructive bg-destructive/10">
                <span>{parseDbError(repsList.error).message}</span>
                <Button size="sm" variant="outline" onClick={() => void repsList.refetch()} className="h-7 text-xs">
                  Retry
                </Button>
              </div>
            )}

            <ul className="divide-y">
              {(repsList.data ?? []).map((a) => (
                <li key={a.agent_user_id} className="p-4 space-y-3 hover:bg-secondary/15 transition">
                  <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
                    <div>
                      <div className="flex items-center gap-2 flex-wrap">
                        <span className="font-bold text-sm text-foreground">{a.display_name || a.email}</span>
                        <span
                          className={`rounded-full px-2 py-0.5 text-[10px] font-extrabold uppercase ${
                            a.is_enabled ? 'bg-emerald-500/15 text-emerald-600' : 'bg-secondary text-muted-foreground'
                          }`}
                        >
                          {a.is_enabled ? 'Active' : 'Revoked'}
                        </span>
                        <span className="text-[11px] text-muted-foreground">
                          Assigned: {a.created_at ? new Date(a.created_at).toLocaleDateString() : '—'}
                        </span>
                      </div>
                      <p className="text-xs text-muted-foreground mt-0.5">
                        {a.email} · Countries: <strong className="text-foreground">{a.country_codes.join(', ')}</strong> · Scope:{' '}
                        {[...a.region_names, ...a.city_names].length
                          ? [...a.region_names, ...a.city_names].join(', ')
                          : 'Full-country coverage (All regions & cities)'}
                        {a.note ? ` · "${a.note}"` : ''}
                      </p>
                    </div>

                    <div className="flex items-center gap-1.5 shrink-0">
                      <Button size="sm" variant="outline" onClick={() => setSelectedRepId(a.agent_user_id)} className="h-7 text-xs font-semibold">
                        <Eye className="size-3 mr-1" /> Inspect Dossier
                      </Button>
                      <Button size="sm" variant="outline" onClick={() => editRep(a)} className="h-7 text-xs">
                        {a.is_enabled ? 'Edit Coverage' : 'Re-enable'}
                      </Button>
                      {a.is_enabled && (
                        <Button
                          size="sm"
                          variant="ghost"
                          disabled={revokeMutation.isPending}
                          onClick={() => revokeMutation.mutate(a.agent_user_id)}
                          className="h-7 text-xs text-destructive hover:bg-destructive/10"
                        >
                          Revoke
                        </Button>
                      )}
                    </div>
                  </div>

                  {/* Representative Performance Counters */}
                  <div className="grid grid-cols-2 sm:grid-cols-6 gap-2 text-xs bg-secondary/30 p-2.5 rounded-lg">
                    <div>
                      <span className="text-[10px] text-muted-foreground block">Inspections</span>
                      <span className="font-bold text-foreground">{a.inspections_count}</span>
                    </div>
                    <div>
                      <span className="text-[10px] text-muted-foreground block">Showrooms Done</span>
                      <span className="font-bold text-emerald-600">{a.showrooms_completed}</span>
                    </div>
                    <div>
                      <span className="text-[10px] text-muted-foreground block">Contacts (Total / 30d)</span>
                      <span className="font-bold text-foreground">{a.contacts_total} ({a.contacts_30d})</span>
                    </div>
                    <div>
                      <span className="text-[10px] text-muted-foreground block">Paid Conversions</span>
                      <span className="font-bold text-blue-600">{a.conversions_count}</span>
                    </div>
                    <div>
                      <span className="text-[10px] text-muted-foreground block">Open Escalations</span>
                      <span className={`font-bold ${a.open_escalations > 0 ? 'text-destructive' : 'text-foreground'}`}>
                        {a.open_escalations}
                      </span>
                    </div>
                    <div>
                      <span className="text-[10px] text-muted-foreground block">Overdue Follow-ups</span>
                      <span className={`font-bold ${a.overdue_follow_ups > 0 ? 'text-destructive' : 'text-foreground'}`}>
                        {a.overdue_follow_ups}
                      </span>
                    </div>
                  </div>
                </li>
              ))}

              {!repsList.isLoading && (repsList.data ?? []).length === 0 && (
                <li className="px-4 py-12 text-center text-xs text-muted-foreground">
                  No Customer Service representatives assigned yet.
                </li>
              )}
            </ul>
          </section>
        </div>
      )}

      {/* SECTION 3: DEPARTMENT BUSINESS OVERSIGHT */}
      {activeTab === 'businesses' && <FounderBusinessOversight reps={repsList.data ?? []} />}

      {/* SECTION 4: ESCALATIONS COMMAND CENTER */}
      {activeTab === 'escalations' && <FounderEscalationsCenter reps={repsList.data ?? []} />}

      {/* SECTION 5: QUALITY CONTROL AUDITS */}
      {activeTab === 'qc' && <FounderQualityControl reps={repsList.data ?? []} />}

      {/* SECTION 6: CUSTOMER INTELLIGENCE & FEEDBACK */}
      {activeTab === 'intelligence' && <FounderCustomerIntelligence reps={repsList.data ?? []} />}

      {/* REPRESENTATIVE DOSSIER MODAL */}
      {selectedRepId && (
        <RepresentativeDossierModal agentId={selectedRepId} onClose={() => setSelectedRepId(null)} />
      )}
    </div>
  );
}

// ------------------------------------------------------------------------
// FOUNDER MODAL: REPRESENTATIVE DOSSIER
// ------------------------------------------------------------------------

function RepresentativeDossierModal({ agentId, onClose }: { agentId: string; onClose: () => void }) {
  const dossierQuery = useQuery({
    queryKey: ['admin-cs-rep-dossier', agentId],
    queryFn: () => fetchAdminRepDossier(agentId),
  });

  const d = dossierQuery.data;

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 overflow-y-auto">
      <div className="relative w-full max-w-3xl rounded-2xl border bg-card p-6 shadow-xl space-y-5 my-8 max-h-[90vh] overflow-y-auto">
        <div className="flex items-start justify-between border-b pb-3">
          <div>
            <h3 className="text-lg font-bold flex items-center gap-2">
              <HeadphonesIcon className="size-5 text-primary" />
              <span>Representative Operational Dossier</span>
            </h3>
            <p className="text-xs text-muted-foreground mt-0.5">
              Inspecting representative without account impersonation.
            </p>
          </div>
          <button type="button" onClick={onClose} className="rounded-lg p-1 text-muted-foreground hover:bg-secondary">
            <X className="size-5" />
          </button>
        </div>

        {dossierQuery.isLoading && <p className="text-xs text-muted-foreground py-6 text-center">Loading dossier…</p>}
        {dossierQuery.error && (
          <div role="alert" className="flex items-center justify-between rounded-xl border border-destructive/30 bg-destructive/10 px-4 py-3 text-xs text-destructive">
            <span>Failed to load dossier: {parseDbError(dossierQuery.error).message}</span>
            <Button size="sm" variant="outline" onClick={() => void dossierQuery.refetch()} className="h-7 text-xs">
              Retry
            </Button>
          </div>
        )}

        {d && (
          <div className="space-y-4">
            {/* Metadata Card */}
            <div className="p-4 rounded-xl border bg-secondary/30 space-y-2">
              <div className="flex items-center justify-between">
                <div>
                  <span className="text-sm font-bold text-foreground">{d.display_name || d.email}</span>
                  <span className="text-xs text-muted-foreground ml-2">{d.email}</span>
                </div>
                <span
                  className={`rounded-full px-2.5 py-0.5 text-xs font-bold ${
                    d.is_enabled ? 'bg-emerald-500/15 text-emerald-600' : 'bg-secondary text-muted-foreground'
                  }`}
                >
                  {d.is_enabled ? 'Active Agent' : 'Revoked'}
                </span>
              </div>
              <p className="text-xs text-muted-foreground">
                Coverage: {d.country_codes?.join(', ')} · {[...d.region_names, ...d.city_names].join(', ') || 'Nationwide'}
              </p>
            </div>

            {/* Performance KPIs Grid */}
            <div className="grid grid-cols-2 sm:grid-cols-4 gap-2.5 text-xs">
              <div className="p-3 rounded-xl border bg-card">
                <span className="text-[10px] text-muted-foreground block">Total Contacts</span>
                <span className="text-lg font-black text-foreground">{d.metrics?.total_contacts}</span>
                <span className="text-[10px] text-muted-foreground">{d.metrics?.reached_contacts} reached</span>
              </div>
              <div className="p-3 rounded-xl border bg-card">
                <span className="text-[10px] text-muted-foreground block">Inspections Done</span>
                <span className="text-lg font-black text-foreground">{d.metrics?.inspections_count}</span>
                <span className="text-[10px] text-emerald-600 font-semibold">{d.metrics?.showrooms_completed} completed</span>
              </div>
              <div className="p-3 rounded-xl border bg-card">
                <span className="text-[10px] text-muted-foreground block">Pending Follow-ups</span>
                <span className="text-lg font-black text-purple-600">{d.metrics?.pending_follow_ups}</span>
                <span className="text-[10px] text-destructive font-semibold">{d.metrics?.overdue_follow_ups} overdue</span>
              </div>
              <div className="p-3 rounded-xl border bg-card">
                <span className="text-[10px] text-muted-foreground block">Open Escalations</span>
                <span className="text-lg font-black text-destructive">{d.metrics?.open_escalations}</span>
              </div>
            </div>

            {/* Recent Inspections History */}
            <div className="space-y-2">
              <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Recent Showroom Inspections</p>
              <ul className="divide-y rounded-xl border text-xs max-h-36 overflow-y-auto">
                {(d.recent_inspections ?? []).map((insp: any) => (
                  <li key={insp.id} className="p-2.5 flex items-center justify-between hover:bg-secondary/20">
                    <div>
                      <span className="font-semibold text-foreground">{insp.business_name || 'Business'}</span> ·{' '}
                      <span className={insp.outcome === 'complete' ? 'text-emerald-600 font-bold' : 'text-amber-600'}>
                        {insp.outcome}
                      </span>
                    </div>
                    <span className="text-muted-foreground">{new Date(insp.created_at).toLocaleDateString()}</span>
                  </li>
                ))}
                {(d.recent_inspections ?? []).length === 0 && <li className="p-4 text-center text-muted-foreground">No inspections yet.</li>}
              </ul>
            </div>

            {/* Recent Interaction History */}
            <div className="space-y-2">
              <p className="text-xs font-bold uppercase tracking-wider text-muted-foreground">Recent Contact Activity</p>
              <ul className="divide-y rounded-xl border text-xs max-h-36 overflow-y-auto">
                {(d.recent_contacts ?? []).map((c: any) => (
                  <li key={c.id} className="p-2.5 flex items-center justify-between hover:bg-secondary/20">
                    <div>
                      <span className="font-semibold text-foreground">{c.target_name || 'Owner'}</span> · {c.channel.replace('_', ' ')} ·{' '}
                      <span className="font-bold">{c.outcome}</span>
                    </div>
                    <span className="text-muted-foreground">{new Date(c.created_at).toLocaleDateString()}</span>
                  </li>
                ))}
                {(d.recent_contacts ?? []).length === 0 && <li className="p-4 text-center text-muted-foreground">No contacts yet.</li>}
              </ul>
            </div>
          </div>
        )}

        <div className="flex items-center justify-end border-t pt-4">
          <Button type="button" variant="outline" size="sm" onClick={onClose} className="text-xs">
            Close Dossier
          </Button>
        </div>
      </div>
    </div>
  );
}

// ------------------------------------------------------------------------
// FOUNDER TAB 3: BUSINESS OVERSIGHT DIRECTORY
// ------------------------------------------------------------------------

function FounderBusinessOversight({ reps }: { reps: AssignmentRow[] }) {
  const [selectedAgent, setSelectedAgent] = useState('');
  const [directoryMode, setDirectoryMode] = useState('');
  const [status, setStatus] = useState('');
  const [q, setQ] = useState('');
  const [page, setPage] = useState(0);

  const listQuery = useQuery({
    queryKey: ['admin-cs-directory', selectedAgent, directoryMode, status, q, page],
    queryFn: () =>
      fetchAdminCsDirectory({
        agentId: selectedAgent || null,
        directory: directoryMode || null,
        status: status || null,
        q: q.trim() || null,
        limit: 20,
        offset: page * 20,
      }),
  });

  const items = listQuery.data ?? [];
  const total = Number(items[0]?.total_count ?? 0);

  return (
    <div className="space-y-4">
      {/* Filters Bar */}
      <div className="grid grid-cols-1 sm:grid-cols-4 gap-2 text-xs">
        <Input
          placeholder="Search name, showroom, email..."
          value={q}
          onChange={(e) => {
            setQ(e.target.value);
            setPage(0);
          }}
          className="h-8 text-xs"
        />

        <select
          value={selectedAgent}
          onChange={(e) => {
            setSelectedAgent(e.target.value);
            setPage(0);
          }}
          className="h-8 rounded-md border bg-background px-2 text-xs"
        >
          <option value="">All Representatives</option>
          {reps.map((r) => (
            <option key={r.agent_user_id} value={r.agent_user_id}>
              {r.display_name || r.email}
            </option>
          ))}
        </select>

        <select
          value={directoryMode}
          onChange={(e) => {
            setDirectoryMode(e.target.value);
            setPage(0);
          }}
          className="h-8 rounded-md border bg-background px-2 text-xs"
        >
          <option value="">All Types</option>
          <option value="product_merchant">Product Merchants</option>
          <option value="service_provider">Service Providers</option>
          <option value="customer">Customers Only</option>
        </select>

        <select
          value={status}
          onChange={(e) => {
            setStatus(e.target.value);
            setPage(0);
          }}
          className="h-8 rounded-md border bg-background px-2 text-xs"
        >
          <option value="">All Workflow Statuses</option>
          {Object.entries(CS_STATUS_META).map(([key, meta]) => (
            <option key={key} value={key}>
              {meta.label}
            </option>
          ))}
        </select>
      </div>

      {listQuery.isLoading && <p className="text-xs text-muted-foreground py-6 text-center">Loading businesses…</p>}
      {listQuery.error && (
        <div role="alert" className="flex items-center justify-between rounded-xl border border-destructive/30 bg-destructive/10 px-4 py-3 text-xs text-destructive">
          <span>Failed to load business directory: {parseDbError(listQuery.error).message}</span>
          <Button size="sm" variant="outline" onClick={() => void listQuery.refetch()} className="h-7 text-xs">
            Retry
          </Button>
        </div>
      )}

      <ul className="divide-y rounded-2xl border bg-card shadow-xs">
        {items.map((b) => (
          <li key={b.user_id} className="p-4 space-y-2 hover:bg-secondary/15 transition text-xs">
            <div className="flex items-center justify-between gap-3">
              <div>
                <span className="font-bold text-sm text-foreground">{b.store_name || b.display_name}</span>
                <span className="rounded-full px-2 py-0.5 text-[10px] font-bold ml-2 bg-secondary text-foreground">
                  {CS_STATUS_META[b.cs_status as CsWorkflowStatus]?.label || b.cs_status}
                </span>
                {b.is_paid_active && (
                  <span className="rounded-full px-2 py-0.5 text-[10px] font-bold ml-1 bg-emerald-500/15 text-emerald-600">
                    {b.active_plan_name || 'Paid Subscriber'}
                  </span>
                )}
                {b.marketer_name && (
                  <span className="rounded-full px-2 py-0.5 text-[10px] font-medium ml-1 bg-blue-500/10 text-blue-600">
                    Marketer: {b.marketer_name}
                  </span>
                )}
                <p className="text-muted-foreground mt-0.5">
                  {b.city_name ? `${b.city_name}, ` : ''}{b.country_code} · {b.phone || 'No phone'} · {b.email || 'No email'}
                </p>
              </div>

              <div className="text-right">
                <span className="text-muted-foreground block text-[11px]">
                  Assigned Agent: <span className="font-semibold text-foreground">{b.assigned_agent_name || 'Unassigned'}</span>
                </span>
                {(b.directory === 'product' || b.directory === 'product_merchant') && (
                  <span className={`text-[11px] font-bold ${b.has_three_products ? 'text-emerald-600' : 'text-amber-600'}`}>
                    {b.qualifying_count}/3 Products
                  </span>
                )}
              </div>
            </div>
          </li>
        ))}
        {!listQuery.isLoading && items.length === 0 && (
          <li className="p-8 text-center text-xs text-muted-foreground">No accounts match the selected criteria.</li>
        )}
      </ul>

      {total > 20 && (
        <div className="flex items-center justify-between text-xs text-muted-foreground pt-1">
          <Button size="sm" variant="outline" disabled={page === 0} onClick={() => setPage(page - 1)}>
            Previous
          </Button>
          <span>Page {page + 1} of {Math.ceil(total / 20)}</span>
          <Button size="sm" variant="outline" disabled={(page + 1) * 20 >= total} onClick={() => setPage(page + 1)}>
            Next
          </Button>
        </div>
      )}
    </div>
  );
}

// ------------------------------------------------------------------------
// FOUNDER TAB 4: ESCALATIONS CENTER
// ------------------------------------------------------------------------

function FounderEscalationsCenter({ reps }: { reps: AssignmentRow[] }) {
  const qc = useQueryClient();
  const [selectedStatus, setSelectedStatus] = useState<string>('open');
  const [selectedCategory, setSelectedCategory] = useState<string>('');

  const [activeEscId, setActiveEscId] = useState<string | null>(null);
  const [resolutionStatus, setResolutionStatus] = useState('resolved');
  const [assigneeId, setAssigneeId] = useState('');
  const [resolutionNotes, setResolutionNotes] = useState('');

  const listQuery = useQuery({
    queryKey: ['admin-cs-escalations', selectedStatus, selectedCategory],
    queryFn: () =>
      fetchAdminEscalations({
        status: selectedStatus || null,
        category: selectedCategory || null,
      }),
  });

  const resolveMutation = useMutation({
    mutationFn: async () => {
      if (!activeEscId) return;
      await resolveAdminEscalation({
        escalationId: activeEscId,
        status: resolutionStatus,
        assignedTo: assigneeId || null,
        resolutionNotes,
      });
    },
    onSuccess: () => {
      toast.success('Escalation updated');
      setActiveEscId(null);
      setResolutionNotes('');
      void qc.invalidateQueries({ queryKey: ['admin-cs-escalations'] });
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  const items = listQuery.data ?? [];

  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between gap-3 flex-wrap">
        <div className="flex items-center gap-2">
          <select
            value={selectedStatus}
            onChange={(e) => setSelectedStatus(e.target.value)}
            className="h-8 rounded-md border bg-background px-3 text-xs font-semibold"
          >
            <option value="">All Statuses</option>
            <option value="open">Open</option>
            <option value="under_review">Under Review</option>
            <option value="assigned">Assigned</option>
            <option value="awaiting_info">Awaiting Info</option>
            <option value="resolved">Resolved</option>
            <option value="closed">Closed</option>
          </select>

          <select
            value={selectedCategory}
            onChange={(e) => setSelectedCategory(e.target.value)}
            className="h-8 rounded-md border bg-background px-3 text-xs"
          >
            <option value="">All Categories</option>
            {CS_ESCALATION_CATEGORIES.map((c) => (
              <option key={c.id} value={c.id}>
                {c.label}
              </option>
            ))}
          </select>
        </div>
      </div>

      {listQuery.error && (
        <div role="alert" className="flex items-center justify-between rounded-xl border border-destructive/30 bg-destructive/10 px-4 py-3 text-xs text-destructive">
          <span>Failed to load escalations: {parseDbError(listQuery.error).message}</span>
          <Button size="sm" variant="outline" onClick={() => void listQuery.refetch()} className="h-7 text-xs">
            Retry
          </Button>
        </div>
      )}

      <ul className="divide-y rounded-2xl border bg-card shadow-xs">
        {items.map((esc) => (
          <li key={esc.id} className="p-4 space-y-2.5 text-xs hover:bg-secondary/15 transition">
            <div className="flex items-center justify-between gap-3">
              <div>
                <span className="font-mono font-bold text-primary mr-2">{esc.case_number}</span>
                <span className="font-bold text-sm text-foreground">{esc.title}</span>
                <span className="rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ml-2 bg-destructive/15 text-destructive">
                  {esc.priority}
                </span>
                <span className="rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ml-1 bg-secondary text-foreground">
                  {esc.status}
                </span>
                <p className="text-muted-foreground mt-0.5">
                  Reported by: <span className="font-semibold text-foreground">{esc.agent_name || 'Agent'}</span> · Account: {esc.target_name || 'Platform issue'} · Created {new Date(esc.created_at).toLocaleDateString()}
                </p>
              </div>

              <Button size="sm" variant="outline" onClick={() => setActiveEscId(esc.id)} className="h-7 text-xs">
                Manage / Resolve
              </Button>
            </div>

            <p className="p-2.5 rounded-lg bg-secondary/30 text-muted-foreground leading-relaxed">
              {esc.description}
            </p>

            {esc.transaction_reference && (
              <p className="text-[11px] text-muted-foreground">
                <span className="font-semibold text-foreground">Transaction Ref: </span>
                {esc.transaction_reference}
              </p>
            )}

            {esc.resolution_notes && (
              <div className="p-2.5 rounded-lg border bg-emerald-500/5 text-emerald-800 dark:text-emerald-300">
                <span className="font-bold">Resolution Notes: </span>
                {esc.resolution_notes}
              </div>
            )}

            {activeEscId === esc.id && (
              <div className="p-3.5 rounded-xl border bg-background space-y-3 mt-2">
                <h4 className="font-bold text-foreground">Resolve or Reassign Escalation</h4>
                <div className="grid grid-cols-2 gap-3">
                  <div>
                    <label className="text-[11px] font-semibold text-foreground block mb-1">Status</label>
                    <select
                      value={resolutionStatus}
                      onChange={(e) => setResolutionStatus(e.target.value)}
                      className="w-full rounded-md border bg-background px-2.5 py-1.5 text-xs font-semibold"
                    >
                      <option value="under_review">Under Review</option>
                      <option value="assigned">Assigned</option>
                      <option value="awaiting_info">Awaiting Information</option>
                      <option value="resolved">Resolved</option>
                      <option value="closed">Closed</option>
                    </select>
                  </div>

                  <div>
                    <label className="text-[11px] font-semibold text-foreground block mb-1">Assign Responsible Person</label>
                    <select
                      value={assigneeId}
                      onChange={(e) => setAssigneeId(e.target.value)}
                      className="w-full rounded-md border bg-background px-2.5 py-1.5 text-xs"
                    >
                      <option value="">Unassigned</option>
                      {reps.map((r) => (
                        <option key={r.agent_user_id} value={r.agent_user_id}>
                          {r.display_name || r.email}
                        </option>
                      ))}
                    </select>
                  </div>
                </div>

                <div>
                  <label className="text-[11px] font-semibold text-foreground block mb-1">Resolution / Action Notes</label>
                  <textarea
                    value={resolutionNotes}
                    onChange={(e) => setResolutionNotes(e.target.value)}
                    rows={2}
                    placeholder="Document management resolution or technical steps taken..."
                    className="w-full rounded-md border bg-background p-2 text-xs"
                  />
                </div>

                <div className="flex items-center justify-end gap-2 pt-1">
                  <Button size="sm" variant="ghost" onClick={() => setActiveEscId(null)} className="h-7 text-xs">
                    Cancel
                  </Button>
                  <Button
                    size="sm"
                    disabled={resolveMutation.isPending}
                    onClick={() => resolveMutation.mutate()}
                    className="h-7 text-xs font-semibold"
                  >
                    Save Escalation Update
                  </Button>
                </div>
              </div>
            )}
          </li>
        ))}

        {!listQuery.isLoading && items.length === 0 && (
          <li className="p-8 text-center text-xs text-muted-foreground">No escalations matching filter.</li>
        )}
      </ul>
    </div>
  );
}

// ------------------------------------------------------------------------
// FOUNDER TAB 5: QUALITY CONTROL AUDITS
// ------------------------------------------------------------------------

function FounderQualityControl({ reps }: { reps: AssignmentRow[] }) {
  const [targetUser, setTargetUser] = useState<AccountHit | null>(null);
  const [userQuery, setUserQuery] = useState('');
  const [agentId, setAgentId] = useState('');
  const [rating, setRating] = useState(5);
  const [isGenuine, setIsGenuine] = useState(true);
  const [isContactCorrect, setIsContactCorrect] = useState(true);
  const [isShowroomInspected, setIsShowroomInspected] = useState(true);
  const [isThreeProduct, setIsThreeProduct] = useState(true);
  const [isPlanAccurate, setIsPlanAccurate] = useState(true);
  const [isSubStatusCorrect, setIsSubStatusCorrect] = useState(true);
  const [notes, setNotes] = useState('Showroom inspected according to operating standards.');
  const [correctiveAction, setCorrectiveAction] = useState('');

  const hits = useQuery({
    queryKey: ['admin-qc-user-search', userQuery],
    enabled: userQuery.trim().length >= 2 && !targetUser,
    queryFn: () => searchAccounts(userQuery.trim()),
  });

  const qcMutation = useMutation({
    mutationFn: async () => {
      if (!targetUser || !agentId) throw new Error('Target business and responsible agent are required.');
      await logAdminQcReview({
        target: targetUser.user_id,
        agent: agentId,
        rating,
        isGenuine,
        isContactCorrect,
        isShowroomInspected,
        isThreeProduct,
        isPlanAccurate,
        isSubStatusCorrect,
        notes,
        correctiveAction,
      });
    },
    onSuccess: () => {
      toast.success('Quality control audit saved');
      setTargetUser(null);
      setNotes('');
      setCorrectiveAction('');
    },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  return (
    <div className="space-y-4">
      <section className="p-5 rounded-xl border bg-card shadow-xs space-y-4">
        <div>
          <h3 className="text-sm font-bold text-foreground flex items-center gap-2">
            <FileCheck className="size-4 text-primary" />
            <span>Management Quality Control & Compliance Audit</span>
          </h3>
          <p className="text-xs text-muted-foreground mt-0.5">
            Audit representative accuracy, genuine showroom inspection, three-product compliance, and subscription explanations.
          </p>
        </div>

        {targetUser ? (
          <div className="flex items-center justify-between rounded-lg bg-secondary px-3 py-2 text-xs font-semibold">
            <span>{targetUser.display_name || targetUser.email} ({targetUser.email})</span>
            <button type="button" onClick={() => setTargetUser(null)} className="text-muted-foreground">
              <X className="size-3.5" />
            </button>
          </div>
        ) : (
          <div className="relative">
            <Input
              placeholder="Search business to audit by name or email..."
              value={userQuery}
              onChange={(e) => setUserQuery(e.target.value)}
              className="h-8 text-xs"
            />
            {(hits.data ?? []).length > 0 && (
              <ul className="absolute z-10 mt-1 w-full rounded-lg border bg-popover shadow-md divide-y text-xs">
                {hits.data!.map((h) => (
                  <li key={h.user_id}>
                    <button
                      type="button"
                      onClick={() => {
                        setTargetUser(h);
                        setUserQuery('');
                      }}
                      className="w-full px-3 py-2 text-left hover:bg-secondary flex justify-between"
                    >
                      <span className="font-semibold">{h.display_name || '—'}</span>
                      <span className="text-muted-foreground">{h.email}</span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </div>
        )}

        <div className="grid grid-cols-2 gap-3 text-xs">
          <div>
            <label className="font-semibold block mb-1">Responsible Customer Service Agent</label>
            <select
              value={agentId}
              onChange={(e) => setAgentId(e.target.value)}
              className="w-full rounded-md border bg-background px-2.5 py-1.5 text-xs font-medium"
            >
              <option value="">Select Agent…</option>
              {reps.map((r) => (
                <option key={r.agent_user_id} value={r.agent_user_id}>
                  {r.display_name || r.email}
                </option>
              ))}
            </select>
          </div>

          <div>
            <label className="font-semibold block mb-1">Quality Score (1 to 5 Stars)</label>
            <select
              value={rating}
              onChange={(e) => setRating(Number(e.target.value))}
              className="w-full rounded-md border bg-background px-2.5 py-1.5 text-xs font-bold"
            >
              <option value={5}>5 Stars - Outstanding compliance</option>
              <option value={4}>4 Stars - Minor non-critical gaps</option>
              <option value={3}>3 Stars - Satisfactory</option>
              <option value={2}>2 Stars - Deficiencies overlooked</option>
              <option value={1}>1 Star - Serious inaccuracy / failure</option>
            </select>
          </div>
        </div>

        {/* Verification Checkboxes */}
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2 text-xs pt-1">
          <label className="flex items-center gap-2 p-2 rounded-lg border cursor-pointer hover:bg-secondary/20">
            <input type="checkbox" checked={isGenuine} onChange={(e) => setIsGenuine(e.target.checked)} />
            <span>Business appears genuine</span>
          </label>

          <label className="flex items-center gap-2 p-2 rounded-lg border cursor-pointer hover:bg-secondary/20">
            <input type="checkbox" checked={isContactCorrect} onChange={(e) => setIsContactCorrect(e.target.checked)} />
            <span>Correct owner/representative was contacted</span>
          </label>

          <label className="flex items-center gap-2 p-2 rounded-lg border cursor-pointer hover:bg-secondary/20">
            <input type="checkbox" checked={isShowroomInspected} onChange={(e) => setIsShowroomInspected(e.target.checked)} />
            <span>Showroom was actually inspected</span>
          </label>

          <label className="flex items-center gap-2 p-2 rounded-lg border cursor-pointer hover:bg-secondary/20">
            <input type="checkbox" checked={isThreeProduct} onChange={(e) => setIsThreeProduct(e.target.checked)} />
            <span>Three-product rule accurately verified</span>
          </label>

          <label className="flex items-center gap-2 p-2 rounded-lg border cursor-pointer hover:bg-secondary/20">
            <input type="checkbox" checked={isPlanAccurate} onChange={(e) => setIsPlanAccurate(e.target.checked)} />
            <span>Accurate subscription plan information provided</span>
          </label>

          <label className="flex items-center gap-2 p-2 rounded-lg border cursor-pointer hover:bg-secondary/20">
            <input type="checkbox" checked={isSubStatusCorrect} onChange={(e) => setIsSubStatusCorrect(e.target.checked)} />
            <span>Subscription & payment status is verified</span>
          </label>
        </div>

        <div className="space-y-2 text-xs">
          <div>
            <label className="font-semibold block mb-1">Founder Review Findings</label>
            <Input value={notes} onChange={(e) => setNotes(e.target.value)} className="text-xs" />
          </div>

          <div>
            <label className="font-semibold block mb-1">Corrective Action Required (If any)</label>
            <Input
              value={correctiveAction}
              onChange={(e) => setCorrectiveAction(e.target.value)}
              placeholder="e.g. Follow up to upload 3rd product or re-explain plan limits"
              className="text-xs"
            />
          </div>
        </div>

        <div className="flex justify-end pt-2">
          <Button
            size="sm"
            disabled={!targetUser || !agentId || qcMutation.isPending}
            onClick={() => qcMutation.mutate()}
            className="text-xs font-semibold"
          >
            {qcMutation.isPending ? 'Logging Audit…' : 'Record Management QC Audit'}
          </Button>
        </div>
      </section>
    </div>
  );
}

// ------------------------------------------------------------------------
// FOUNDER TAB 6: CUSTOMER INTELLIGENCE & FEEDBACK REPOSITORY
// ------------------------------------------------------------------------

function FounderCustomerIntelligence({ reps }: { reps: AssignmentRow[] }) {
  const [selectedCategory, setSelectedCategory] = useState<string>('');
  const [selectedAgent, setSelectedAgent] = useState<string>('');

  const feedbackQuery = useQuery({
    queryKey: ['admin-cs-feedback', selectedCategory, selectedAgent],
    queryFn: () =>
      fetchAdminFeedback({
        category: selectedCategory || null,
        agentId: selectedAgent || null,
      }),
  });

  const items = feedbackQuery.data ?? [];

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-3 flex-wrap text-xs">
        <select
          value={selectedCategory}
          onChange={(e) => setSelectedCategory(e.target.value)}
          className="h-8 rounded-md border bg-background px-3 text-xs font-semibold"
        >
          <option value="">All Feedback Categories</option>
          {CS_FEEDBACK_CATEGORIES.map((c) => (
            <option key={c.id} value={c.id}>
              {c.label}
            </option>
          ))}
        </select>

        <select
          value={selectedAgent}
          onChange={(e) => setSelectedAgent(e.target.value)}
          className="h-8 rounded-md border bg-background px-3 text-xs"
        >
          <option value="">All Representatives</option>
          {reps.map((r) => (
            <option key={r.agent_user_id} value={r.agent_user_id}>
              {r.display_name || r.email}
            </option>
          ))}
        </select>
      </div>

      {feedbackQuery.error && (
        <div role="alert" className="flex items-center justify-between rounded-xl border border-destructive/30 bg-destructive/10 px-4 py-3 text-xs text-destructive">
          <span>Failed to load customer feedback: {parseDbError(feedbackQuery.error).message}</span>
          <Button size="sm" variant="outline" onClick={() => void feedbackQuery.refetch()} className="h-7 text-xs">
            Retry
          </Button>
        </div>
      )}

      <ul className="divide-y rounded-2xl border bg-card shadow-xs">
        {items.map((fb) => (
          <li key={fb.id} className="p-4 space-y-1.5 text-xs hover:bg-secondary/15 transition">
            <div className="flex items-center justify-between">
              <div>
                <span className="font-bold text-foreground">{fb.target_name || 'Customer'}</span>
                <span className="rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ml-2 bg-secondary text-foreground">
                  {fb.category.replace('_', ' ')}
                </span>
              </div>
              <span className="text-muted-foreground text-[11px]">{new Date(fb.created_at).toLocaleDateString()}</span>
            </div>

            <p className="p-2.5 rounded-lg bg-secondary/30 text-foreground leading-relaxed">
              "{fb.feedback_text}"
            </p>

            {fb.plan_objection_details && (
              <p className="text-[11px] text-muted-foreground">
                <span className="font-semibold text-foreground">Plan Objection: </span>
                {fb.plan_objection_details}
              </p>
            )}

            <p className="text-[10px] text-muted-foreground">
              Logged by Representative: <span className="font-semibold">{fb.agent_name || 'Agent'}</span>
            </p>
          </li>
        ))}

        {!feedbackQuery.isLoading && items.length === 0 && (
          <li className="p-8 text-center text-xs text-muted-foreground">No customer feedback recorded under this filter.</li>
        )}
      </ul>
    </div>
  );
}
