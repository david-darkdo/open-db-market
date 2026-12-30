import { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import {
  Ban,
  History,
  KeyRound,
  Lock,
  Search,
  ShieldAlert,
  Unlock,
} from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import {
  INTERACTION_CHANNEL_OPTIONS,
  LIFECYCLE_STAGE_META,
  fetchAdminCsDoNotTouchLedger,
  fetchAllAdminAccountsForCs,
  friendlyCsError,
  grantAdminCsContactAuthorisation,
  revokeAdminCsContactAuthorisation,
  searchAdminUsersForCs,
  setAdminCsProtection,
  type AdminCsAssignmentRow,
  type AdminCsUserOption,
  type InteractionChannel,
} from '@/lib/customer-service';

interface Props {
  activeReps: AdminCsAssignmentRow[];
  onMutated: () => void;
}

export function AdminCsDoNotTouchPanel({ activeReps, onMutated }: Props) {
  const qc = useQueryClient();
  const [accountSearch, setAccountSearch] = useState('');
  const [selectedUserId, setSelectedUserId] = useState('');
  const [selectedLabel, setSelectedLabel] = useState('');
  const [markReason, setMarkReason] = useState('');

  // Contact Authorisation grant state
  const [authTargetId, setAuthTargetId] = useState('');
  const [authRepId, setAuthRepId] = useState('');
  const [authReason, setAuthReason] = useState('');
  const [authSingleUse, setAuthSingleUse] = useState(true);
  const [authExpiryHours, setAuthExpiryHours] = useState(24);
  const [authChannels, setAuthChannels] = useState<InteractionChannel[]>([
    'whatsapp_chat',
    'phone_call',
  ]);

  const { data: ledger, isLoading, refetch } = useQuery({
    queryKey: ['admin-cs-do-not-touch-ledger'],
    queryFn: fetchAdminCsDoNotTouchLedger,
  });

  const { data: allAccounts = [], isLoading: accountsListLoading } = useQuery({
    queryKey: ['admin-cs-all-accounts'],
    queryFn: fetchAllAdminAccountsForCs,
    staleTime: 60_000,
  });

  const { data: searchMatches = [] } = useQuery({
    queryKey: ['admin-cs-dnt-search', accountSearch],
    enabled: accountSearch.trim().length >= 2,
    queryFn: () => searchAdminUsersForCs(accountSearch),
  });

  const toggleProtectionMutation = useMutation({
    mutationFn: ({
      userId,
      isProtected,
      reason,
    }: {
      userId: string;
      isProtected: boolean;
      reason: string;
    }) => setAdminCsProtection(userId, isProtected, reason),
    onSuccess: async (_data, vars) => {
      toast.success(
        vars.isProtected
          ? 'Account marked Do Not Touch. Outreach is now strictly restricted.'
          : 'Do Not Touch restriction removed & account re-evaluated cleanly.',
      );
      if (vars.isProtected) {
        setAccountSearch('');
        setSelectedUserId('');
        setSelectedLabel('');
        setMarkReason('');
      } else if (authTargetId === vars.userId) {
        setAuthTargetId('');
      }
      await qc.invalidateQueries({ queryKey: ['admin-cs-do-not-touch-ledger'] });
      await refetch();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const grantAuthMutation = useMutation({
    mutationFn: () =>
      grantAdminCsContactAuthorisation({
        targetUserId: authTargetId,
        agentUserId: authRepId,
        reason: authReason,
        channels: authChannels,
        isSingleUse: authSingleUse,
        expiresInHours: authExpiryHours,
      }),
    onSuccess: () => {
      toast.success('Contact Authorisation granted cleanly without weakening Do Not Touch.');
      setAuthReason('');
      refetch();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const revokeAuthMutation = useMutation({
    mutationFn: (id: string) => revokeAdminCsContactAuthorisation(id, 'Revoked by Founder'),
    onSuccess: () => {
      toast.success('Contact Authorisation revoked.');
      refetch();
      onMutated();
    },
    onError: (err) => toast.error(friendlyCsError(err)),
  });

  const toggleChannel = (ch: InteractionChannel) => {
    setAuthChannels((prev) =>
      prev.includes(ch) ? prev.filter((item) => item !== ch) : [...prev, ch],
    );
  };

  const accounts = ledger?.accounts ?? [];
  const optedOut = ledger?.opted_out_accounts ?? [];
  const authorisations = ledger?.authorisations ?? [];
  const auditLogs = ledger?.audit_logs ?? [];

  const restrictedUserIds = useMemo(
    () => new Set(accounts.map((acc) => acc.user_id)),
    [accounts],
  );

  const dropdownAccounts = useMemo(() => {
    const q = accountSearch.trim().toLowerCase();
    const base = allAccounts.filter((acc) => !restrictedUserIds.has(acc.user_id));
    if (!q) return base;
    const localMatches = base.filter((acc) =>
      [acc.store_name, acc.display_name, acc.email, acc.phone, acc.city_name, acc.country_code]
        .filter(Boolean)
        .some((val) => String(val).toLowerCase().includes(q)),
    );
    const merged = [...localMatches];
    const seen = new Set(merged.map((m) => m.user_id));
    for (const remote of searchMatches) {
      if (!restrictedUserIds.has(remote.user_id) && !seen.has(remote.user_id)) {
        seen.add(remote.user_id);
        merged.push(remote);
      }
    }
    return merged;
  }, [allAccounts, searchMatches, accountSearch, restrictedUserIds]);

  const formatAccountOptionLabel = (acc: AdminCsUserOption) => {
    const primary = acc.store_name || acc.display_name || acc.email || acc.user_id;
    const secondary = [acc.store_name && acc.display_name !== acc.store_name ? acc.display_name : null, acc.email || acc.phone, acc.city_name || acc.country_code]
      .filter(Boolean)
      .join(' • ');
    return secondary ? `${primary} — ${secondary}` : primary;
  };

  return (
    <div className="space-y-6 text-xs">
      {/* Header Explanation */}
      <div className="rounded-2xl border border-rose-500/35 bg-rose-500/10 p-4">
        <div className="flex items-start gap-3">
          <Lock className="mt-0.5 size-5 shrink-0 text-rose-400" />
          <div>
            <h2 className="text-sm font-extrabold text-foreground">
              Founder-Only Do Not Touch Governance &amp; Contact Authorisations
            </h2>
            <p className="mt-1 text-xs text-muted-foreground">
              Marking an account Do Not Touch prevents representatives from launching WhatsApp/calls or logging customer outreach. Accounts retain their true lifecycle progress (Growth &amp; Retention accounts group cleanly into <strong>Do Not Touch</strong>). Granting a scoped single-use or time-window Contact Authorisation allows one specific representative to contact an account without removing Do Not Touch. Customer Opt-Outs remain separate below.
            </p>
          </div>
        </div>
      </div>

      {/* Section 1 + Section 2 Grid: Mark Do Not Touch & Grant Contact Authorisation */}
      <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
        {/* Mark Do Not Touch Form */}
        <section className="space-y-3 rounded-2xl border border-border bg-card p-4">
          <h3 className="flex items-center gap-1.5 text-sm font-extrabold text-foreground">
            <Ban className="size-4 text-rose-400" />
            1. Restrict Account (Mark Do Not Touch)
          </h3>

          <div className="space-y-2">
            <div>
              <label className="mb-1 block text-[11px] font-semibold text-muted-foreground">
                Search Registered Account (by business, owner, phone or email)
              </label>
              <div className="relative">
                <Search className="pointer-events-none absolute left-3 top-1/2 size-3.5 -translate-y-1/2 text-muted-foreground" />
                <Input
                  placeholder="Search business, owner name, phone or email…"
                  value={accountSearch}
                  onChange={(e) => {
                    setAccountSearch(e.target.value);
                    setSelectedUserId('');
                    setSelectedLabel('');
                  }}
                  className="h-9 pl-8 text-xs"
                />
              </div>
            </div>

            <div>
              <label className="mb-1 block text-[11px] font-semibold text-muted-foreground">
                Select Platform Account ({dropdownAccounts.length} available)
              </label>
              <select
                aria-label="Select platform account to mark Do Not Touch"
                value={selectedUserId}
                onChange={(e) => {
                  const id = e.target.value;
                  setSelectedUserId(id);
                  const found =
                    dropdownAccounts.find((a) => a.user_id === id) ??
                    allAccounts.find((a) => a.user_id === id);
                  setSelectedLabel(
                    found
                      ? found.store_name || found.display_name || found.email || found.user_id
                      : '',
                  );
                }}
                className="h-9 w-full rounded-md border border-input bg-background px-2.5 text-xs"
              >
                <option value="">
                  {accountsListLoading
                    ? 'Loading registered platform accounts…'
                    : dropdownAccounts.length === 0
                      ? 'No matching unrestricted accounts found'
                      : 'Select any registered account…'}
                </option>
                {dropdownAccounts.map((acc) => (
                  <option key={acc.user_id} value={acc.user_id}>
                    {formatAccountOptionLabel(acc)}
                  </option>
                ))}
              </select>
            </div>
          </div>

          {accountSearch.trim().length >= 2 && dropdownAccounts.length > 0 && !selectedUserId && (
            <div className="max-h-40 space-y-1 overflow-y-auto rounded-xl border border-border bg-secondary/35 p-2">
              {dropdownAccounts.slice(0, 8).map((c) => (
                <button
                  key={c.user_id}
                  type="button"
                  onClick={() => {
                    setSelectedUserId(c.user_id);
                    setSelectedLabel(c.store_name || c.display_name || c.email || c.user_id);
                  }}
                  className="flex w-full items-center justify-between rounded-lg bg-card px-2.5 py-2 text-left hover:bg-secondary"
                >
                  <div>
                    <p className="font-bold text-foreground">
                      {c.store_name || c.display_name || c.email}
                    </p>
                    <p className="text-[11px] text-muted-foreground">
                      {c.email || c.phone || '—'} • {c.city_name || c.country_code || '—'}
                    </p>
                  </div>
                  <span className="text-[11px] font-semibold text-primary">Select</span>
                </button>
              ))}
            </div>
          )}

          {selectedUserId && (
            <div className="flex items-center justify-between rounded-xl border border-primary/40 bg-primary/10 px-3 py-2">
              <span className="font-bold text-foreground">Selected: {selectedLabel}</span>
              <button
                type="button"
                onClick={() => {
                  setSelectedUserId('');
                  setSelectedLabel('');
                }}
                className="text-[11px] font-bold text-primary underline"
              >
                Change
              </button>
            </div>
          )}

          <div>
            <label className="mb-1 block text-[11px] font-bold uppercase text-muted-foreground">
              Mandatory Founder Restriction Reason
            </label>
            <Textarea
              rows={2}
              placeholder="e.g. Direct founder-managed strategic account — do not call unless authorised"
              value={markReason}
              onChange={(e) => setMarkReason(e.target.value)}
              className="text-xs"
            />
          </div>

          <Button
            size="sm"
            disabled={!selectedUserId || !markReason.trim() || toggleProtectionMutation.isPending}
            onClick={() =>
              toggleProtectionMutation.mutate({
                userId: selectedUserId,
                isProtected: true,
                reason: markReason.trim(),
              })
            }
            className="rounded-full bg-rose-600 text-white hover:bg-rose-700"
          >
            <Lock className="size-3.5" />
            {toggleProtectionMutation.isPending ? 'Saving…' : 'Mark Do Not Touch'}
          </Button>
        </section>

        {/* Grant Scoped Contact Authorisation */}
        <section className="space-y-3 rounded-2xl border border-border bg-card p-4">
          <h3 className="flex items-center gap-1.5 text-sm font-extrabold text-foreground">
            <KeyRound className="size-4 text-emerald-400" />
            2. Grant Contact Authorisation Exception
          </h3>

          <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
            <div>
              <label className="mb-1 block text-[11px] font-semibold text-muted-foreground">
                Do Not Touch Account
              </label>
              <select
                aria-label="Select restricted account for contact authorisation"
                value={authTargetId}
                onChange={(e) => setAuthTargetId(e.target.value)}
                className="h-9 w-full rounded-md border border-input bg-background px-2.5 text-xs"
              >
                <option value="">
                  {accounts.length === 0
                    ? 'Mark an account Do Not Touch first…'
                    : 'Select restricted account…'}
                </option>
                {accounts.map((acc) => (
                  <option key={acc.user_id} value={acc.user_id}>
                    {acc.store_name || acc.display_name || acc.email} ({acc.lifecycle_stage_label})
                  </option>
                ))}
              </select>
            </div>

            <div>
              <label className="mb-1 block text-[11px] font-semibold text-muted-foreground">
                Authorised Representative
              </label>
              <select
                value={authRepId}
                onChange={(e) => setAuthRepId(e.target.value)}
                className="h-9 w-full rounded-md border border-input bg-background px-2.5 text-xs"
              >
                <option value="">Select representative…</option>
                {activeReps.map((rep) => (
                  <option key={rep.agent_user_id} value={rep.agent_user_id}>
                    {rep.cs_display_name || rep.display_name} (
                    {rep.assignment_role === 'national_oversight' ? 'Oversight' : 'Operational'})
                  </option>
                ))}
              </select>
            </div>
          </div>

          <div>
            <label className="mb-1 block text-[11px] font-semibold text-muted-foreground">
              Permitted Outreach Channels
            </label>
            <div className="flex flex-wrap gap-1.5">
              {INTERACTION_CHANNEL_OPTIONS.map((opt) => {
                const checked = authChannels.includes(opt.value);
                return (
                  <button
                    key={opt.value}
                    type="button"
                    onClick={() => toggleChannel(opt.value)}
                    className={`rounded-full border px-2.5 py-1 text-[11px] font-semibold ${
                      checked
                        ? 'border-emerald-500/50 bg-emerald-500/15 text-emerald-300'
                        : 'border-border bg-secondary/40 text-muted-foreground'
                    }`}
                  >
                    {opt.label}
                  </button>
                );
              })}
            </div>
          </div>

          <div className="grid grid-cols-1 gap-2 sm:grid-cols-2">
            <div>
              <label className="mb-1 block text-[11px] font-semibold text-muted-foreground">
                Scope Type
              </label>
              <select
                value={authSingleUse ? 'single' : 'window'}
                onChange={(e) => setAuthSingleUse(e.target.value === 'single')}
                className="h-9 w-full rounded-md border border-input bg-background px-2.5 text-xs"
              >
                <option value="single">Single-use outreach (1 interaction)</option>
                <option value="window">Time-window exception</option>
              </select>
            </div>

            <div>
              <label className="mb-1 block text-[11px] font-semibold text-muted-foreground">
                Expiry Window
              </label>
              <select
                value={authExpiryHours}
                onChange={(e) => setAuthExpiryHours(Number(e.target.value))}
                className="h-9 w-full rounded-md border border-input bg-background px-2.5 text-xs"
              >
                <option value={2}>2 hours</option>
                <option value={6}>6 hours</option>
                <option value={24}>24 hours</option>
                <option value={72}>3 days (72h)</option>
                <option value={168}>7 days</option>
              </select>
            </div>
          </div>

          <div>
            <label className="mb-1 block text-[11px] font-semibold text-muted-foreground">
              Authorisation Purpose
            </label>
            <Input
              placeholder="e.g. Verify bank proof discrepancy and record confirmation"
              value={authReason}
              onChange={(e) => setAuthReason(e.target.value)}
              className="h-9 text-xs"
            />
          </div>

          <Button
            size="sm"
            disabled={
              !authTargetId ||
              !authRepId ||
              !authReason.trim() ||
              authChannels.length === 0 ||
              grantAuthMutation.isPending
            }
            onClick={() => grantAuthMutation.mutate()}
            className="rounded-full"
          >
            <KeyRound className="size-3.5" />
            {grantAuthMutation.isPending ? 'Granting…' : 'Grant Contact Authorisation'}
          </Button>
        </section>
      </div>

      {/* Section 3: Restricted Accounts Ledger */}
      <section className="rounded-2xl border border-border bg-card p-4">
        <div className="mb-3 flex items-center justify-between">
          <h3 className="text-sm font-extrabold text-foreground">
            Restricted Do Not Touch Accounts ({accounts.length})
          </h3>
          {isLoading && <span className="text-muted-foreground">Refreshing…</span>}
        </div>

        {accounts.length === 0 ? (
          <p className="text-muted-foreground">No accounts are currently marked Do Not Touch.</p>
        ) : (
          <div className="grid grid-cols-1 gap-3 md:grid-cols-2">
            {accounts.map((acc) => {
              const stageMeta =
                LIFECYCLE_STAGE_META[acc.lifecycle_stage] ?? LIFECYCLE_STAGE_META.business_setup;
              return (
                <div
                  key={acc.user_id}
                  className="rounded-xl border border-rose-500/30 bg-secondary/35 p-3"
                >
                  <div className="flex items-start justify-between gap-2">
                    <div className="min-w-0">
                      <p className="truncate font-bold text-foreground">
                        {acc.store_name || acc.display_name || acc.email}
                      </p>
                      <div className="mt-1 flex flex-wrap items-center gap-1.5">
                        <span className={`rounded-full border px-2 py-0.5 text-[10px] font-bold ${stageMeta.badgeClass}`}>
                          {acc.lifecycle_stage_label} • {acc.stage_group_label}
                        </span>
                        {acc.active_authorisations_count > 0 && (
                          <span className="rounded-full border border-emerald-500/40 bg-emerald-500/15 px-2 py-0.5 text-[10px] font-bold text-emerald-300">
                            {acc.active_authorisations_count} active auth
                          </span>
                        )}
                      </div>
                    </div>

                    <div className="flex shrink-0 gap-1.5">
                      <Button
                        size="sm"
                        variant="outline"
                        onClick={() => setAuthTargetId(acc.user_id)}
                      >
                        Authorise Rep
                      </Button>
                      <Button
                        size="sm"
                        variant="ghost"
                        disabled={toggleProtectionMutation.isPending}
                        onClick={() =>
                          toggleProtectionMutation.mutate({
                            userId: acc.user_id,
                            isProtected: false,
                            reason: 'Removed by Founder in Do Not Touch Ledger',
                          })
                        }
                      >
                        <Unlock className="size-3.5" /> Remove
                      </Button>
                    </div>
                  </div>
                  <p className="mt-2 font-medium text-foreground">{acc.protected_reason}</p>
                  <p className="mt-1 text-[11px] text-muted-foreground">
                    Marked by {acc.protected_by_name || 'Founder'}
                    {acc.protected_at ? ` • ${new Date(acc.protected_at).toLocaleString()}` : ''}
                  </p>
                </div>
              );
            })}
          </div>
        )}
      </section>

      {/* Section 4 + 5: Contact Authorisations + Immutable Audit Log */}
      <div className="grid grid-cols-1 gap-4 lg:grid-cols-2">
        <section className="rounded-2xl border border-border bg-card p-4">
          <h3 className="mb-3 flex items-center gap-1.5 text-sm font-extrabold text-foreground">
            <ShieldAlert className="size-4 text-primary" />
            Contact Authorisation Grants ({authorisations.length})
          </h3>
          {authorisations.length === 0 ? (
            <p className="text-muted-foreground">No contact authorisations recorded yet.</p>
          ) : (
            <div className="max-h-80 space-y-2 overflow-y-auto">
              {authorisations.map((auth) => (
                <div
                  key={auth.id}
                  className="rounded-xl border border-border/70 bg-secondary/35 p-2.5"
                >
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <p className="font-bold text-foreground">
                        {auth.target_label} → {auth.agent_name || 'Rep'}
                      </p>
                      <p className="text-[11px] text-muted-foreground">
                        {auth.is_single_use ? 'Single-use' : 'Time-window'} • Channels:{' '}
                        {auth.allowed_channels.map((c) => c.replace('_', ' ')).join(', ')}
                      </p>
                    </div>
                    <div className="flex items-center gap-1.5">
                      <span className="rounded-full bg-secondary px-2 py-0.5 text-[10px] font-bold uppercase text-foreground">
                        {auth.status}
                      </span>
                      {(auth.status === 'active' || auth.status === 'launched') && (
                        <Button
                          size="sm"
                          variant="outline"
                          disabled={revokeAuthMutation.isPending}
                          onClick={() => revokeAuthMutation.mutate(auth.id)}
                        >
                          Revoke
                        </Button>
                      )}
                    </div>
                  </div>
                  <p className="mt-1 text-foreground">{auth.reason}</p>
                  <p className="mt-0.5 text-[10px] text-muted-foreground">
                    Expires {new Date(auth.expires_at).toLocaleString()}
                    {auth.used_at ? ` • Used ${new Date(auth.used_at).toLocaleString()}` : ''}
                    {auth.revoked_at ? ` • Revoked ${new Date(auth.revoked_at).toLocaleString()}` : ''}
                  </p>
                </div>
              ))}
            </div>
          )}
        </section>

        <section className="rounded-2xl border border-border bg-card p-4">
          <h3 className="mb-3 flex items-center gap-1.5 text-sm font-extrabold text-foreground">
            <History className="size-4 text-muted-foreground" />
            Immutable Do Not Touch Audit Trail ({auditLogs.length})
          </h3>
          {auditLogs.length === 0 ? (
            <p className="text-muted-foreground">No restriction audit events recorded yet.</p>
          ) : (
            <div className="max-h-80 space-y-2 overflow-y-auto">
              {auditLogs.map((log) => (
                <div
                  key={log.id}
                  className="rounded-xl border border-border/70 bg-secondary/35 p-2.5"
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="font-bold text-foreground">
                      {log.target_label} • {log.action_type.replace(/_/g, ' ')}
                    </span>
                    <span className="text-[10px] text-muted-foreground">
                      {new Date(log.created_at).toLocaleString()}
                    </span>
                  </div>
                  <p className="mt-0.5 text-[11px] text-muted-foreground">
                    Actor: {log.actor_name}
                    {log.agent_name ? ` • Rep: ${log.agent_name}` : ''}
                  </p>
                  {log.reason && <p className="mt-1 text-foreground">{log.reason}</p>}
                </div>
              ))}
            </div>
          )}
        </section>
      </div>

      {/* Distinct Customer Opt-Outs Read-Only Section */}
      {optedOut.length > 0 && (
        <section className="rounded-2xl border border-border bg-card p-4">
          <h3 className="mb-2 text-xs font-extrabold uppercase tracking-wider text-muted-foreground">
            Customer Opted-Out Accounts ({optedOut.length}) — Independent from Do Not Touch
          </h3>
          <div className="flex flex-wrap gap-2">
            {optedOut.map((o) => (
              <span
                key={o.user_id}
                className="rounded-full border border-border bg-secondary/40 px-3 py-1 text-[11px] text-muted-foreground"
              >
                {o.store_name || o.user_id} ({o.lifecycle_stage})
              </span>
            ))}
          </div>
        </section>
      )}
    </div>
  );
}
