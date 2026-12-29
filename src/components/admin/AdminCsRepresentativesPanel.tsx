import { useEffect, useState } from 'react';
import { useMutation, useQuery } from '@tanstack/react-query';
import {
  AlertTriangle,
  Award,
  Ban,
  CheckCircle2,
  Eye,
  Globe2,
  MapPin,
  Search,
  UserPlus,
  Users,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import {
  fetchAdminCsAssignments,
  fetchAdminCsRepDossier,
  fetchCsGeoOptions,
  friendlyCsError,
  logAdminCsQcReviewV2,
  previewAdminCsTerritoryConflicts,
  revokeAdminCsAssignment,
  saveAdminCsRepresentativeV2,
  searchAdminUsersForCs,
  type AdminCsAssignmentRow,
  type AssignmentRole,
} from '@/lib/customer-service';

interface Props {
  onMutated: () => void;
}

export function AdminCsRepresentativesPanel({ onMutated }: Props) {
  const [userSearch, setUserSearch] = useState('');
  const [debouncedSearch, setDebouncedSearch] = useState('');
  const [selectedUser, setSelectedUser] = useState<{
    user_id: string;
    display_name: string | null;
    email: string | null;
  } | null>(null);
  const [csDisplayName, setCsDisplayName] = useState('');
  const [assignmentRole, setAssignmentRole] = useState<AssignmentRole>('operational');
  const [countryCode, setCountryCode] = useState('NG');
  const [selectedRegionIds, setSelectedRegionIds] = useState<string[]>([]);
  const [selectedCityIds, setSelectedCityIds] = useState<string[]>([]);
  const [selectedLocalityIds, setSelectedLocalityIds] = useState<string[]>([]);
  const [note, setNote] = useState('');

  const [dossierAgentId, setDossierAgentId] = useState<string | null>(null);
  const [qcTargetId, setQcTargetId] = useState('');
  const [qcRating, setQcRating] = useState(5);
  const [qcGenuine, setQcGenuine] = useState(true);
  const [qcContact, setQcContact] = useState(true);
  const [qcSetup, setQcSetup] = useState(true);
  const [qcStage, setQcStage] = useState(true);
  const [qcCoinInfo, setQcCoinInfo] = useState(true);
  const [qcNotes, setQcNotes] = useState('');
  const [qcAction, setQcAction] = useState('');

  useEffect(() => {
    const t = setTimeout(() => setDebouncedSearch(userSearch.trim()), 250);
    return () => clearTimeout(t);
  }, [userSearch]);

  const { data: assignments = [], isLoading: repsLoading, refetch: refetchReps } = useQuery({
    queryKey: ['admin-cs-assignments'],
    queryFn: fetchAdminCsAssignments,
  });

  const { data: searchResults = [] } = useQuery({
    queryKey: ['admin-cs-user-search', debouncedSearch],
    enabled: debouncedSearch.length >= 2,
    queryFn: () => searchAdminUsersForCs(debouncedSearch),
  });

  const { data: geoOptions } = useQuery({
    queryKey: ['cs-geo-options', countryCode],
    queryFn: () => fetchCsGeoOptions(countryCode, null, null),
  });

  const { data: conflicts = [] } = useQuery({
    queryKey: [
      'admin-cs-territory-conflicts',
      selectedUser?.user_id ?? 'new',
      assignmentRole,
      countryCode,
      selectedRegionIds,
      selectedCityIds,
      selectedLocalityIds,
    ],
    enabled: assignmentRole === 'operational' && Boolean(countryCode),
    queryFn: () =>
      previewAdminCsTerritoryConflicts({
        userId: selectedUser?.user_id ?? null,
        assignmentRole,
        countryCodes: [countryCode],
        regionIds: selectedRegionIds,
        cityIds: selectedCityIds,
        localityIds: selectedLocalityIds,
      }),
  });

  const { data: dossier, refetch: refetchDossier } = useQuery({
    queryKey: ['admin-cs-rep-dossier', dossierAgentId],
    enabled: Boolean(dossierAgentId),
    queryFn: () => fetchAdminCsRepDossier(dossierAgentId!),
  });

  const saveMutation = useMutation({
    mutationFn: () => {
      if (!selectedUser?.user_id) throw new Error('Select a registered user first.');
      return saveAdminCsRepresentativeV2({
        userId: selectedUser.user_id,
        csDisplayName,
        assignmentRole,
        countryCodes: [countryCode],
        regionIds: assignmentRole === 'national_oversight' ? [] : selectedRegionIds,
        cityIds: assignmentRole === 'national_oversight' ? [] : selectedCityIds,
        localityIds: assignmentRole === 'national_oversight' ? [] : selectedLocalityIds,
        note: note || null,
      });
    },
    onSuccess: () => {
      toast.success('Representative & territory assignment saved cleanly.');
      refetchReps();
      onMutated();
      setSelectedUser(null);
      setCsDisplayName('');
      setSelectedRegionIds([]);
      setSelectedCityIds([]);
      setSelectedLocalityIds([]);
      setNote('');
      setUserSearch('');
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const revokeMutation = useMutation({
    mutationFn: ({ userId, reason }: { userId: string; reason?: string }) =>
      revokeAdminCsAssignment(userId, reason),
    onSuccess: () => {
      toast.success('Representative access revoked.');
      refetchReps();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const qcMutation = useMutation({
    mutationFn: () =>
      logAdminCsQcReviewV2({
        targetUserId: qcTargetId,
        agentUserId: dossierAgentId,
        rating: qcRating,
        isGenuine: qcGenuine,
        isContactCorrect: qcContact,
        isSetupVerified: qcSetup,
        isStageAccurate: qcStage,
        isCoinInfoAccurate: qcCoinInfo,
        notes: qcNotes,
        correctiveAction: qcAction || null,
      }),
    onSuccess: () => {
      toast.success('QC audit review recorded.');
      setQcNotes('');
      setQcAction('');
      setQcTargetId('');
      refetchDossier();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const toggleId = (list: string[], id: string, setter: (v: string[]) => void) => {
    setter(list.includes(id) ? list.filter((x) => x !== id) : [...list, id]);
  };

  const loadForEdit = (rep: AdminCsAssignmentRow) => {
    setSelectedUser({
      user_id: rep.agent_user_id,
      display_name: rep.display_name,
      email: rep.email,
    });
    setCsDisplayName(rep.cs_display_name || rep.display_name || '');
    setAssignmentRole(rep.assignment_role);
    setCountryCode(rep.country_codes?.[0] || 'NG');
    setSelectedRegionIds(rep.region_ids ?? []);
    setSelectedCityIds(rep.city_ids ?? []);
    setSelectedLocalityIds(rep.locality_ids ?? []);
    setNote(rep.note || '');
  };

  const filteredCities = (geoOptions?.cities ?? []).filter(
    (c) => selectedRegionIds.length === 0 || selectedRegionIds.includes(c.region_id),
  );
  const filteredLocalities = (geoOptions?.localities ?? []).filter(
    (l) => selectedCityIds.length === 0 || selectedCityIds.includes(l.city_id),
  );

  return (
    <div className="space-y-6">
      {/* ASSIGN / UPDATE FORM (SINGLE DIRECT LEVEL — ZERO HIDDEN NESTED TABS) */}
      <section className="rounded-2xl border border-border bg-card p-4">
        <div className="mb-3 flex flex-wrap items-center justify-between gap-2">
          <div>
            <h3 className="flex items-center gap-2 text-sm font-extrabold text-foreground">
              <UserPlus className="size-4 text-primary" />
              <span>Assign or Update Representative &amp; Territory</span>
            </h3>
            <p className="text-xs text-muted-foreground">
              Configure official CS Display Name, Operational vs National Oversight role, and exclusive geographic scope.
            </p>
          </div>
          {selectedUser && (
            <Button
              size="sm"
              variant="ghost"
              onClick={() => {
                setSelectedUser(null);
                setCsDisplayName('');
                setSelectedRegionIds([]);
                setSelectedCityIds([]);
                setSelectedLocalityIds([]);
              }}
            >
              Clear Selection
            </Button>
          )}
        </div>

        <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
          {/* Step 1: Select User + CS Display Name + Role */}
          <div className="space-y-3">
            <div>
              <label className="mb-1 block text-xs font-bold text-foreground">
                1. Find Registered User
              </label>
              <div className="relative">
                <Search className="pointer-events-none absolute left-3 top-1/2 size-3.5 -translate-y-1/2 text-muted-foreground" />
                <Input
                  placeholder="Search name, email or phone…"
                  value={userSearch}
                  onChange={(e) => setUserSearch(e.target.value)}
                  className="pl-8 text-xs"
                />
              </div>

              {searchResults.length > 0 && (
                <div className="mt-1.5 max-h-48 overflow-y-auto rounded-xl border border-border bg-background p-1">
                  {searchResults.map((u) => (
                    <button
                      key={u.user_id}
                      type="button"
                      onClick={() => {
                        setSelectedUser({
                          user_id: u.user_id,
                          display_name: u.display_name,
                          email: u.email,
                        });
                        if (!csDisplayName) {
                          setCsDisplayName((u.display_name || '').trim().split(/\s+/)[0] || '');
                        }
                        setUserSearch('');
                      }}
                      className="flex w-full items-center justify-between rounded-lg px-2.5 py-2 text-left text-xs hover:bg-secondary"
                    >
                      <div>
                        <p className="font-semibold text-foreground">{u.display_name || 'Unnamed User'}</p>
                        <p className="text-[11px] text-muted-foreground">
                          {u.email || u.phone || u.user_id}
                        </p>
                      </div>
                      <span className="text-[10px] font-bold text-primary">Select</span>
                    </button>
                  ))}
                </div>
              )}

              {selectedUser && (
                <div className="mt-2 flex items-center justify-between rounded-xl border border-emerald-500/35 bg-emerald-500/10 px-3 py-2 text-xs">
                  <div>
                    <p className="font-bold text-foreground">{selectedUser.display_name || 'Selected User'}</p>
                    <p className="text-[11px] text-muted-foreground">{selectedUser.email}</p>
                  </div>
                  <CheckCircle2 className="size-4 text-emerald-400" />
                </div>
              )}
            </div>

            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
              <div>
                <label className="mb-1 block text-xs font-bold text-foreground">
                  2. CS Display Name (Required)
                </label>
                <Input
                  placeholder="e.g. Lois, Chinedu, Sarah"
                  value={csDisplayName}
                  onChange={(e) => setCsDisplayName(e.target.value)}
                  className="text-xs"
                />
                <p className="mt-1 text-[10px] text-muted-foreground">
                  Shown inside WhatsApp intro messages and customer timeline logs.
                </p>
              </div>

              <div>
                <label className="mb-1 block text-xs font-bold text-foreground">
                  3. Assignment Role
                </label>
                <select
                  value={assignmentRole}
                  onChange={(e) => setAssignmentRole(e.target.value as AssignmentRole)}
                  className="h-9 w-full rounded-md border border-input bg-background px-2.5 text-xs"
                >
                  <option value="operational">Operational Territory Owner</option>
                  <option value="national_oversight">National Oversight (No Conflict)</option>
                </select>
                <p className="mt-1 text-[10px] text-muted-foreground">
                  Operational territories are mutually exclusive; National Oversight oversees country-wide.
                </p>
              </div>
            </div>

            <div>
              <label className="mb-1 block text-xs font-bold text-foreground">Internal Note</label>
              <Input
                placeholder="Optional note (e.g. Abuja & North Central Hub)"
                value={note}
                onChange={(e) => setNote(e.target.value)}
                className="text-xs"
              />
            </div>
          </div>

          {/* Step 2: Geographic Territory Boundaries */}
          <div className="space-y-3">
            <div>
              <label className="mb-1 block text-xs font-bold text-foreground">4. Country</label>
              <select
                value={countryCode}
                onChange={(e) => {
                  setCountryCode(e.target.value);
                  setSelectedRegionIds([]);
                  setSelectedCityIds([]);
                  setSelectedLocalityIds([]);
                }}
                className="h-9 w-full rounded-md border border-input bg-background px-2.5 text-xs"
              >
                {(geoOptions?.countries ?? [{ code: 'NG', name: 'Nigeria' }]).map((c) => (
                  <option key={c.code} value={c.code}>
                    {c.name} ({c.code})
                  </option>
                ))}
              </select>
            </div>

            {assignmentRole === 'national_oversight' ? (
              <div className="rounded-xl border border-sky-500/35 bg-sky-500/10 p-3 text-xs text-sky-200">
                <Globe2 className="mb-1 inline size-4 text-sky-400" />{' '}
                <strong>National Oversight Mode:</strong> Sees every merchant, escalation, and support case across{' '}
                <strong>{countryCode}</strong> without blocking operational reps from owning local states, cities, or Abuja areas.
              </div>
            ) : (
              <div className="space-y-2.5 rounded-xl border border-border/80 bg-secondary/35 p-3 text-xs">
                <div>
                  <p className="mb-1 text-[11px] font-bold text-muted-foreground">
                    States / Regions (leave empty for whole country if no narrower rep exists)
                  </p>
                  <div className="flex max-h-28 flex-wrap gap-1.5 overflow-y-auto">
                    {(geoOptions?.regions ?? []).map((r) => {
                      const active = selectedRegionIds.includes(r.id);
                      return (
                        <button
                          key={r.id}
                          type="button"
                          onClick={() => toggleId(selectedRegionIds, r.id, setSelectedRegionIds)}
                          className={`rounded-full border px-2.5 py-0.5 text-[11px] font-semibold transition ${
                            active
                              ? 'border-primary bg-primary text-primary-foreground'
                              : 'border-border bg-card text-muted-foreground hover:text-foreground'
                          }`}
                        >
                          {r.name}
                        </button>
                      );
                    })}
                  </div>
                </div>

                {filteredCities.length > 0 && (
                  <div>
                    <p className="mb-1 text-[11px] font-bold text-muted-foreground">
                      Cities (optional narrowing within selected States)
                    </p>
                    <div className="flex max-h-24 flex-wrap gap-1.5 overflow-y-auto">
                      {filteredCities.map((c) => {
                        const active = selectedCityIds.includes(c.id);
                        return (
                          <button
                            key={c.id}
                            type="button"
                            onClick={() => toggleId(selectedCityIds, c.id, setSelectedCityIds)}
                            className={`rounded-full border px-2 py-0.5 text-[11px] ${
                              active
                                ? 'border-emerald-500 bg-emerald-500/20 font-bold text-emerald-300'
                                : 'border-border bg-card text-muted-foreground'
                            }`}
                          >
                            {c.name}
                          </button>
                        );
                      })}
                    </div>
                  </div>
                )}

                {filteredLocalities.length > 0 && (
                  <div>
                    <p className="mb-1 text-[11px] font-bold text-muted-foreground">
                      Localities / Neighbourhoods (e.g. Abuja Wuse, Dei-Dei, Gwarinpa)
                    </p>
                    <div className="flex max-h-24 flex-wrap gap-1.5 overflow-y-auto">
                      {filteredLocalities.map((loc) => {
                        const active = selectedLocalityIds.includes(loc.id);
                        return (
                          <button
                            key={loc.id}
                            type="button"
                            onClick={() => toggleId(selectedLocalityIds, loc.id, setSelectedLocalityIds)}
                            className={`rounded-full border px-2 py-0.5 text-[11px] ${
                              active
                                ? 'border-amber-500 bg-amber-500/20 font-bold text-amber-300'
                                : 'border-border bg-card text-muted-foreground'
                            }`}
                          >
                            {loc.name} ({loc.city_name})
                          </button>
                        );
                      })}
                    </div>
                  </div>
                )}
              </div>
            )}

            {/* Territory Overlap Conflict Preview */}
            {conflicts.length > 0 && (
              <div className="rounded-xl border border-rose-500/40 bg-rose-500/10 p-3 text-xs text-rose-200">
                <p className="flex items-center gap-1.5 font-bold text-rose-300">
                  <AlertTriangle className="size-4" /> Territory Overlap Conflict Detected
                </p>
                <ul className="mt-1 space-y-1 text-[11px]">
                  {conflicts.map((cf) => (
                    <li key={cf.conflict_agent_id}>
                      Overlaps <strong>{cf.conflict_cs_name || cf.conflict_display_name}</strong> ({cf.conflict_summary})
                    </li>
                  ))}
                </ul>
              </div>
            )}

            <div className="flex justify-end">
              <Button
                disabled={
                  !selectedUser?.user_id ||
                  !csDisplayName.trim() ||
                  conflicts.length > 0 ||
                  saveMutation.isPending
                }
                onClick={() => saveMutation.mutate()}
              >
                {saveMutation.isPending ? 'Saving Representative…' : 'Save Representative Assignment'}
              </Button>
            </div>
          </div>
        </div>
      </section>

      {/* REPRESENTATIVES ROSTER */}
      <section className="space-y-3">
        <div className="flex items-center justify-between">
          <h3 className="flex items-center gap-2 text-sm font-extrabold text-foreground">
            <Users className="size-4 text-primary" />
            <span>Representatives &amp; Territories ({assignments.length})</span>
          </h3>
        </div>

        {repsLoading ? (
          <div className="rounded-2xl border bg-card p-6 text-xs text-muted-foreground">
            Loading representatives…
          </div>
        ) : (
          <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
            {assignments.map((rep) => (
              <div key={rep.agent_user_id} className="rounded-2xl border border-border bg-card p-4 text-xs">
                <div className="flex items-start justify-between gap-2">
                  <div>
                    <div className="flex flex-wrap items-center gap-1.5">
                      <span className="text-sm font-extrabold text-foreground">
                        {rep.cs_display_name || rep.display_name || 'Unnamed'}
                      </span>
                      {rep.cs_display_name && rep.display_name && (
                        <span className="text-muted-foreground">({rep.display_name})</span>
                      )}
                      <span
                        className={`rounded-full px-2 py-0.5 text-[10px] font-bold ${
                          rep.is_enabled
                            ? rep.assignment_role === 'national_oversight'
                              ? 'bg-sky-500/15 text-sky-300'
                              : 'bg-emerald-500/15 text-emerald-300'
                            : 'bg-zinc-500/20 text-zinc-400'
                        }`}
                      >
                        {!rep.is_enabled
                          ? 'Revoked'
                          : rep.assignment_role === 'national_oversight'
                            ? 'National Oversight'
                            : 'Operational'}
                      </span>
                    </div>
                    <p className="mt-0.5 text-[11px] text-muted-foreground">{rep.email}</p>
                  </div>

                  <div className="flex gap-1">
                    <Button size="sm" variant="outline" onClick={() => setDossierAgentId(rep.agent_user_id)}>
                      <Eye className="size-3" /> Dossier
                    </Button>
                    <Button size="sm" variant="outline" onClick={() => loadForEdit(rep)}>
                      Edit
                    </Button>
                    {rep.is_enabled && (
                      <Button
                        size="sm"
                        variant="ghost"
                        className="text-rose-400 hover:text-rose-300"
                        onClick={() => revokeMutation.mutate({ userId: rep.agent_user_id, reason: 'Revoked from Command Center' })}
                      >
                        <Ban className="size-3" />
                      </Button>
                    )}
                  </div>
                </div>

                {/* Territory badges */}
                <div className="mt-2.5 flex flex-wrap items-center gap-1 text-[11px]">
                  <MapPin className="size-3 text-primary" />
                  <span className="rounded bg-secondary px-1.5 py-0.5 font-semibold">
                    {rep.country_codes.join(', ')}
                  </span>
                  {rep.assignment_role === 'national_oversight' ? (
                    <span className="rounded bg-sky-500/10 px-1.5 py-0.5 text-sky-300">
                      All Regions &amp; Cities
                    </span>
                  ) : (
                    <>
                      {rep.region_names.map((rn) => (
                        <span key={rn} className="rounded bg-secondary px-1.5 py-0.5">
                          {rn}
                        </span>
                      ))}
                      {rep.city_names.map((cn) => (
                        <span key={cn} className="rounded bg-emerald-500/10 px-1.5 py-0.5 text-emerald-300">
                          {cn}
                        </span>
                      ))}
                      {rep.locality_names.map((ln) => (
                        <span key={ln} className="rounded bg-amber-500/10 px-1.5 py-0.5 text-amber-300">
                          {ln}
                        </span>
                      ))}
                    </>
                  )}
                </div>

                {/* Live Performance Row */}
                <div className="mt-3 grid grid-cols-4 gap-2 rounded-xl bg-secondary/45 p-2 text-center">
                  <div>
                    <p className="text-[10px] text-muted-foreground">Assigned</p>
                    <p className="font-bold text-foreground">{rep.assigned_businesses_count}</p>
                  </div>
                  <div>
                    <p className="text-[10px] text-muted-foreground">Overdue</p>
                    <p className="font-bold text-red-400">{rep.overdue_attention_count}</p>
                  </div>
                  <div>
                    <p className="text-[10px] text-muted-foreground">Contacts 30d</p>
                    <p className="font-bold text-foreground">{rep.contacts_30d}</p>
                  </div>
                  <div>
                    <p className="text-[10px] text-muted-foreground">Promo Active</p>
                    <p className="font-bold text-emerald-400">{rep.conversions_count}</p>
                  </div>
                </div>
              </div>
            ))}
          </div>
        )}
      </section>

      {/* REP DOSSIER & MODERN QUALITY CONTROL REVIEW MODAL */}
      {dossierAgentId && dossier && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4">
          <div className="max-h-[90vh] w-full max-w-2xl overflow-y-auto rounded-2xl border border-border bg-card p-5 text-xs shadow-2xl">
            <div className="flex items-center justify-between border-b border-border pb-3">
              <div>
                <h3 className="text-base font-extrabold text-foreground">
                  Representative Dossier: {dossier.display_name}
                </h3>
                <p className="text-muted-foreground">{dossier.email}</p>
              </div>
              <Button size="sm" variant="ghost" onClick={() => setDossierAgentId(null)}>
                Close
              </Button>
            </div>

            <div className="mt-4 grid grid-cols-2 gap-2.5 sm:grid-cols-4">
              <div className="rounded-xl bg-secondary/50 p-2.5">
                <p className="text-[10px] text-muted-foreground">Total Contacts</p>
                <p className="text-lg font-extrabold">{dossier.metrics?.total_contacts ?? 0}</p>
              </div>
              <div className="rounded-xl bg-secondary/50 p-2.5">
                <p className="text-[10px] text-muted-foreground">Connected</p>
                <p className="text-lg font-extrabold">{dossier.metrics?.reached_contacts ?? 0}</p>
              </div>
              <div className="rounded-xl bg-secondary/50 p-2.5">
                <p className="text-[10px] text-muted-foreground">Pending Follow-ups</p>
                <p className="text-lg font-extrabold">{dossier.metrics?.pending_follow_ups ?? 0}</p>
              </div>
              <div className="rounded-xl bg-secondary/50 p-2.5">
                <p className="text-[10px] text-muted-foreground">Open Escalations</p>
                <p className="text-lg font-extrabold">{dossier.metrics?.open_escalations ?? 0}</p>
              </div>
            </div>

            {/* Quality Control Review (Coin Economy & Lifecycle aligned — no legacy 3-product lock) */}
            <div className="mt-4 space-y-2.5 rounded-xl border border-border bg-secondary/35 p-3.5">
              <p className="flex items-center gap-1.5 font-bold text-foreground">
                <Award className="size-4 text-primary" /> Record Admin Quality Control (QC) Audit
              </p>
              <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
                <select
                  value={qcTargetId}
                  onChange={(e) => setQcTargetId(e.target.value)}
                  className="h-9 rounded-md border border-input bg-background px-2 text-xs"
                >
                  <option value="">Select recent contacted business…</option>
                  {(dossier.recent_contacts ?? []).map((c: any) => (
                    <option key={c.id} value={c.target_user_id}>
                      {c.target_name || c.target_user_id} ({new Date(c.created_at).toLocaleDateString()})
                    </option>
                  ))}
                </select>
                <select
                  value={qcRating}
                  onChange={(e) => setQcRating(Number(e.target.value))}
                  className="h-9 rounded-md border border-input bg-background px-2 text-xs"
                >
                  {[5, 4, 3, 2, 1].map((n) => (
                    <option key={n} value={n}>
                      Rating: {n} / 5
                    </option>
                  ))}
                </select>
              </div>

              <div className="flex flex-wrap gap-3 text-[11px]">
                <label className="flex items-center gap-1">
                  <input type="checkbox" checked={qcGenuine} onChange={(e) => setQcGenuine(e.target.checked)} />
                  Genuine Business
                </label>
                <label className="flex items-center gap-1">
                  <input type="checkbox" checked={qcContact} onChange={(e) => setQcContact(e.target.checked)} />
                  Correct Contact Log
                </label>
                <label className="flex items-center gap-1">
                  <input type="checkbox" checked={qcSetup} onChange={(e) => setQcSetup(e.target.checked)} />
                  Setup Verified
                </label>
                <label className="flex items-center gap-1">
                  <input type="checkbox" checked={qcStage} onChange={(e) => setQcStage(e.target.checked)} />
                  Guidance Matches Stage
                </label>
                <label className="flex items-center gap-1">
                  <input type="checkbox" checked={qcCoinInfo} onChange={(e) => setQcCoinInfo(e.target.checked)} />
                  Accurate Zitro Coin Guidance
                </label>
              </div>

              <Textarea
                rows={2}
                placeholder="QC review observations & coaching feedback…"
                value={qcNotes}
                onChange={(e) => setQcNotes(e.target.value)}
                className="text-xs"
              />
              <Input
                placeholder="Optional corrective action required…"
                value={qcAction}
                onChange={(e) => setQcAction(e.target.value)}
                className="text-xs"
              />
              <div className="flex justify-end">
                <Button
                  size="sm"
                  disabled={!qcTargetId || !qcNotes.trim() || qcMutation.isPending}
                  onClick={() => qcMutation.mutate()}
                >
                  Save QC Audit
                </Button>
              </div>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
