import { useMemo, useState } from 'react';
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query';
import { HeadphonesIcon, Search, X } from 'lucide-react';
import { toast } from 'sonner';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { useLocationReference, useRegionCities } from '@/components/LocationSelector';
import { parseDbError } from '@/lib/db-errors';
import { csRpc } from '@/lib/customer-service';

interface AssignmentRow {
  agent_user_id: string; display_name: string | null; email: string | null; is_enabled: boolean;
  country_codes: string[]; region_ids: string[]; city_ids: string[]; region_names: string[]; city_names: string[];
  note: string | null; updated_at: string; contacts_30d: number;
}
interface AccountHit { user_id: string; email: string | null; display_name: string | null }

async function searchAccounts(q: string): Promise<AccountHit[]> {
  const v2 = await csRpc('admin_list_accounts_v2', { p_q: q, p_role: 'all', p_limit: 8, p_offset: 0 });
  if (!v2.error) return v2.data ?? [];
  const v1 = await csRpc('admin_list_accounts', { p_q: q, p_limit: 8, p_offset: 0 });
  if (v1.error) throw v1.error;
  return v1.data ?? [];
}

export function CustomerServiceAssignments() {
  const qc = useQueryClient();
  const loc = useLocationReference();
  const list = useQuery({
    queryKey: ['admin-cs-assignments'],
    queryFn: async () => {
      const { data, error } = await csRpc('admin_list_customer_service_assignments');
      if (error) throw error;
      return (data ?? []) as AssignmentRow[];
    },
  });

  const [q, setQ] = useState('');
  const [user, setUser] = useState<AccountHit | null>(null);
  const [countries, setCountries] = useState<string[]>([]);
  const [regions, setRegions] = useState<string[]>([]);
  const [cities, setCities] = useState<{ id: string; name: string }[]>([]);
  const [cityRegion, setCityRegion] = useState('');
  const regionCities = useRegionCities(cityRegion);

  const hits = useQuery({ queryKey: ['admin-cs-user-search', q], enabled: q.trim().length >= 2 && !user, queryFn: () => searchAccounts(q.trim()) });
  const regionOptions = useMemo(() => (loc.data?.regions ?? []).filter((r) => countries.includes(r.country_code)), [loc.data, countries]);
  const regionName = (id: string) => loc.data?.regions.find((r) => r.id === id)?.name ?? id;

  const reset = () => { setUser(null); setQ(''); setCountries([]); setRegions([]); setCities([]); setCityRegion(''); };
  const refresh = () => void qc.invalidateQueries({ queryKey: ['admin-cs-assignments'] });

  const assign = useMutation({
    mutationFn: async () => {
      const { error } = await csRpc('admin_set_customer_service_assignment', {
        p_user: user!.user_id, p_country_codes: countries, p_region_ids: regions, p_city_ids: cities.map((c) => c.id),
      });
      if (error) throw error;
    },
    onSuccess: () => { toast.success('Customer Service access saved'); reset(); refresh(); },
    onError: (e) => toast.error(parseDbError(e).message),
  });
  const revoke = useMutation({
    mutationFn: async (id: string) => {
      const { error } = await csRpc('admin_revoke_customer_service_assignment', { p_user: id, p_reason: 'Revoked by admin' });
      if (error) throw error;
    },
    onSuccess: () => { toast.success('Access revoked'); refresh(); },
    onError: (e) => toast.error(parseDbError(e).message),
  });

  const edit = (a: AssignmentRow) => {
    setUser({ user_id: a.agent_user_id, email: a.email, display_name: a.display_name });
    setCountries(a.country_codes); setRegions(a.region_ids);
    setCities(a.city_ids.map((id, i) => ({ id, name: a.city_names[i] ?? id })));
  };

  return (
    <div className="space-y-4">
      <section className="space-y-3 rounded-xl border bg-card p-4">
        <h2 className="flex items-center gap-2 text-sm font-bold"><HeadphonesIcon className="size-4 text-primary" />Assign Customer Service agent</h2>
        {user ? (
          <div className="flex items-center justify-between rounded-lg bg-secondary px-3 py-2 text-sm">
            <span>{user.display_name || user.email} <span className="text-xs text-muted-foreground">{user.email}</span></span>
            <button type="button" aria-label="Clear user" onClick={reset}><X className="size-4" /></button>
          </div>
        ) : (
          <div className="relative">
            <Search className="absolute left-3 top-1/2 size-4 -translate-y-1/2 text-muted-foreground" />
            <Input aria-label="Find user" placeholder="Search registered user by email or name" value={q} onChange={(e) => setQ(e.target.value)} className="pl-9" />
            {(hits.data ?? []).length > 0 && (
              <ul className="absolute z-10 mt-1 w-full rounded-lg border bg-popover shadow">
                {hits.data!.map((h) => (
                  <li key={h.user_id}>
                    <button type="button" onClick={() => setUser(h)} className="w-full px-3 py-2 text-left text-sm hover:bg-secondary">
                      {h.display_name || '—'} <span className="text-xs text-muted-foreground">{h.email}</span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </div>
        )}

        <div className="grid gap-3 sm:grid-cols-3">
          <label className="space-y-1 text-xs font-semibold">Countries (required)
            <select multiple value={countries} onChange={(e) => {
              const next = Array.from(e.target.selectedOptions, (o) => o.value);
              setCountries(next);
              setRegions((r) => r.filter((id) => next.includes(loc.data?.regions.find((x) => x.id === id)?.country_code ?? '')));
              setCities([]); setCityRegion('');
            }} className="h-32 w-full rounded-md border bg-background p-1 text-sm font-normal">
              {(loc.data?.countries ?? []).map((c) => <option key={c.code} value={c.code}>{c.name}</option>)}
            </select>
          </label>
          <label className="space-y-1 text-xs font-semibold">Regions / states (optional)
            <select multiple value={regions} onChange={(e) => setRegions(Array.from(e.target.selectedOptions, (o) => o.value))}
              className="h-32 w-full rounded-md border bg-background p-1 text-sm font-normal">
              {regionOptions.map((r) => <option key={r.id} value={r.id}>{r.name} ({r.country_code})</option>)}
            </select>
          </label>
          <div className="space-y-1 text-xs font-semibold">Cities (optional)
            <select aria-label="Region for city" value={cityRegion} onChange={(e) => setCityRegion(e.target.value)} className="w-full rounded-md border bg-background p-1.5 text-sm font-normal">
              <option value="">Pick a region…</option>
              {regionOptions.map((r) => <option key={r.id} value={r.id}>{r.name}</option>)}
            </select>
            <select aria-label="Add city" value="" onChange={(e) => {
              const c = regionCities.data?.find((x) => x.id === e.target.value);
              if (c && !cities.some((x) => x.id === c.id)) setCities([...cities, { id: c.id, name: c.name }]);
            }} disabled={!cityRegion} className="w-full rounded-md border bg-background p-1.5 text-sm font-normal">
              <option value="">Add city…</option>
              {(regionCities.data ?? []).map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
            <div className="flex flex-wrap gap-1">
              {cities.map((c) => (
                <button key={c.id} type="button" onClick={() => setCities(cities.filter((x) => x.id !== c.id))} className="rounded-full bg-secondary px-2 py-0.5 text-[11px] font-normal">{c.name} ×</button>
              ))}
            </div>
          </div>
        </div>
        <p className="text-[11px] text-muted-foreground">
          {countries.length === 0 ? 'Choose at least one country.' : regions.length === 0 && cities.length === 0
            ? `Coverage: all of ${countries.join(', ')}.`
            : `Coverage: ${[...regions.map(regionName), ...cities.map((c) => c.name)].join(', ')}.`}
        </p>
        <Button size="sm" disabled={!user || countries.length === 0 || assign.isPending} onClick={() => assign.mutate()}>Save access</Button>
      </section>

      <section className="rounded-xl border bg-card">
        <h2 className="border-b px-4 py-3 text-sm font-bold">Customer Service agents</h2>
        {list.error && <p role="alert" className="px-4 py-3 text-sm text-destructive">{parseDbError(list.error).message}</p>}
        <ul className="divide-y">
          {(list.data ?? []).map((a) => (
            <li key={a.agent_user_id} className="flex flex-wrap items-center gap-3 px-4 py-3 text-sm">
              <div className="min-w-0 flex-1">
                <p className="font-semibold">{a.display_name || a.email} <span className={`ml-1 rounded-full px-2 py-0.5 text-[10px] font-bold uppercase ${a.is_enabled ? 'bg-success/10 text-success' : 'bg-secondary text-muted-foreground'}`}>{a.is_enabled ? 'Active' : 'Revoked'}</span></p>
                <p className="text-xs text-muted-foreground">{a.email} · {a.country_codes.join(', ')}{[...a.region_names, ...a.city_names].length ? ` · ${[...a.region_names, ...a.city_names].join(', ')}` : ' · whole country'} · {a.contacts_30d} contacts (30 days)</p>
              </div>
              <Button size="sm" variant="outline" onClick={() => edit(a)}>{a.is_enabled ? 'Edit' : 'Re-enable'}</Button>
              {a.is_enabled && <Button size="sm" variant="ghost" disabled={revoke.isPending} onClick={() => revoke.mutate(a.agent_user_id)}>Revoke</Button>}
            </li>
          ))}
          {!list.isLoading && (list.data ?? []).length === 0 && <li className="px-4 py-8 text-center text-sm text-muted-foreground">No agents assigned yet.</li>}
        </ul>
      </section>
    </div>
  );
}
