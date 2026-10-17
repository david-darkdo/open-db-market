import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { AdminHeader, adminSelect } from '@/components/AdminUI';
import { ENTITLEMENT_KEYS, FEATURE_FLAGS } from '@/lib/admin';
import { parseDbError } from '@/lib/db-errors';
import { formatMoney } from '@/lib/format';
import { slugify } from '@/lib/seller';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/plans')({
  head: () => pageHead('Subscription plans', 'Create plans and their enforced limits.', { noindex: true }),
  component: PlansPage,
});

type Draft = { id?: string; code: string; name: string; description: string; amount: string; currency: string; active: boolean; isDefault: boolean; benefits: string; limits: Record<string, string>; features: Record<string, boolean> };
const empty: Draft = { code: '', name: '', description: '', amount: '0', currency: 'NGN', active: true, isDefault: false, benefits: '', limits: {}, features: {} };

function PlansPage() {
  const qc = useQueryClient();
  const { data: plans = [] } = useQuery({ queryKey: ['admin-plans'], queryFn: async () => { const r = await supabase.from('plans').select('*, plan_entitlements(key,int_value)').order('sort_order'); if (r.error) throw r.error; return r.data; } });
  const { data: currencies = [] } = useQuery({ queryKey: ['currencies'], queryFn: async () => (await supabase.from('currencies').select('code,name').order('code')).data ?? [] });
  const [d, setD] = useState<Draft | null>(null); const [busy, setBusy] = useState(false); const [err, setErr] = useState(''); const [msg, setMsg] = useState('');
  const edit = (p: any) => setD({ id: p.id, code: p.code, name: p.name, description: p.description ?? '', amount: String(p.amount_monthly ?? 0), currency: p.currency_code, active: p.is_active, isDefault: p.is_default, benefits: (p.benefits ?? []).join('\n'), limits: Object.fromEntries((p.plan_entitlements ?? []).map((e: any) => [e.key, String(e.int_value)])), features: p.features ?? {} });
  const save = async () => {
    if (!d) return; setBusy(true); setErr(''); setMsg('');
    try {
      const row = { code: d.code || slugify(d.name).replace(/-/g, '_'), name: d.name, description: d.description || null, amount_monthly: Number(d.amount), currency_code: d.currency, is_active: d.active, is_default: d.isDefault, benefits: d.benefits.split('\n').map(s => s.trim()).filter(Boolean), features: d.features };
      const r = d.id ? await supabase.from('plans').update(row).eq('id', d.id).select('id').single() : await supabase.from('plans').insert({ ...row, sort_order: plans.length + 1 }).select('id').single();
      if (r.error) throw r.error;
      const ents = ENTITLEMENT_KEYS.filter(k => d.limits[k.key] !== undefined && d.limits[k.key] !== '').map(k => ({ plan_id: r.data.id, key: k.key, int_value: Math.max(0, Math.trunc(Number(d.limits[k.key]))) }));
      if (ents.length) { const e = await supabase.from('plan_entitlements').upsert(ents, { onConflict: 'plan_id,key' }); if (e.error) throw e.error; }
      setMsg('Plan saved — limits are enforced immediately.'); setD({ ...d, id: r.data.id }); void qc.invalidateQueries({ queryKey: ['admin-plans'] });
    } catch (x) { setErr(parseDbError(x).message); } finally { setBusy(false); }
  };
  return (
    <main>
      <AdminHeader title="Subscription Plans" description="Define plan limits and features. The database enforces saved limits when sellers publish or add media. No payment processing yet." />
      <div className="mb-4 flex gap-2"><Button onClick={() => { setD({ ...empty }); setMsg(''); setErr(''); }}>New plan</Button></div>
      <div className="grid gap-3 sm:grid-cols-2">
        {plans.map(p => (
          <button type="button" key={p.id} onClick={() => edit(p)} className="rounded-xl border bg-card p-4 text-left hover:border-primary">
            <p className="font-bold">{p.name} {p.is_default && <span className="text-xs text-primary">· default</span>} {!p.is_active && <span className="text-xs text-muted-foreground">· inactive</span>}</p>
            <p className="text-sm text-primary">{formatMoney(p.amount_monthly ?? 0, p.currency_code)} / month</p>
            <p className="mt-1 text-xs text-muted-foreground">{(p.plan_entitlements ?? []).map((e: any) => `${ENTITLEMENT_KEYS.find(k => k.key === e.key)?.label ?? e.key}: ${e.int_value}`).join(' · ')}</p>
          </button>
        ))}
      </div>
      {d && (
        <div className="mt-6 grid gap-6 lg:grid-cols-[1fr_280px]">
          <form className="space-y-4 rounded-xl border bg-card p-5" onSubmit={e => { e.preventDefault(); void save(); }}>
            <h2 className="font-bold">{d.id ? `Edit ${d.name}` : 'Create plan'}</h2>
            <div className="grid gap-3 sm:grid-cols-2">
              <div><Label htmlFor="plan-name">Name</Label><Input id="plan-name" required value={d.name} onChange={e => setD({ ...d, name: e.target.value })} /></div>
              <div><Label htmlFor="plan-code">Code</Label><Input id="plan-code" value={d.code} disabled={!!d.id} placeholder="auto from name" onChange={e => setD({ ...d, code: e.target.value })} /></div>
              <div className="sm:col-span-2"><Label htmlFor="plan-desc">Description</Label><Input id="plan-desc" value={d.description} onChange={e => setD({ ...d, description: e.target.value })} /></div>
              <div><Label htmlFor="plan-amount">Monthly amount</Label><Input id="plan-amount" type="number" min={0} step="any" value={d.amount} onChange={e => setD({ ...d, amount: e.target.value })} /></div>
              <div><Label htmlFor="plan-currency">Currency</Label><select id="plan-currency" className={`${adminSelect} w-full`} value={d.currency} onChange={e => setD({ ...d, currency: e.target.value })}>{currencies.map(c => <option key={c.code} value={c.code}>{c.code}</option>)}</select></div>
            </div>
            <fieldset><legend className="mb-2 text-sm font-bold">Limits</legend><div className="grid gap-3 sm:grid-cols-2">
              {ENTITLEMENT_KEYS.map(k => <div key={k.key}><Label htmlFor={`lim-${k.key}`}>{k.label}{!k.enforced && <span className="text-xs text-muted-foreground"> (stored)</span>}</Label><Input id={`lim-${k.key}`} type="number" min={0} step={1} value={d.limits[k.key] ?? ''} onChange={e => setD({ ...d, limits: { ...d.limits, [k.key]: e.target.value } })} /></div>)}
            </div></fieldset>
            <fieldset><legend className="mb-2 text-sm font-bold">Features</legend>{FEATURE_FLAGS.map(f => <label key={f.key} className="flex items-center gap-2 text-sm"><input type="checkbox" checked={!!d.features[f.key]} onChange={e => setD({ ...d, features: { ...d.features, [f.key]: e.target.checked } })} />{f.label}</label>)}</fieldset>
            <div><Label htmlFor="plan-benefits">Benefits (one per line)</Label><textarea id="plan-benefits" className="min-h-20 w-full rounded-md border bg-card p-3 text-sm" value={d.benefits} onChange={e => setD({ ...d, benefits: e.target.value })} /></div>
            <label className="flex items-center gap-2 text-sm"><input type="checkbox" checked={d.active} onChange={e => setD({ ...d, active: e.target.checked })} />Active</label>
            <Button type="submit" disabled={busy}>{busy ? 'Saving…' : 'Save plan'}</Button>
            {err && <p role="alert" className="text-sm text-destructive">{err}</p>}
            {msg && <p role="status" className="text-sm text-primary">{msg}</p>}
          </form>
          <aside aria-label="Plan preview" className="h-fit rounded-xl border-2 border-primary bg-card p-5">
            <p className="text-xs font-semibold uppercase text-muted-foreground">Preview</p>
            <h3 className="mt-1 font-display text-xl font-extrabold">{d.name || 'Plan name'}</h3>
            <p className="text-lg font-bold text-primary">{formatMoney(Number(d.amount) || 0, d.currency)} <span className="text-xs text-muted-foreground">/ month</span></p>
            <p className="mt-2 text-sm text-muted-foreground">{d.description}</p>
            <ul className="mt-3 space-y-1 text-sm">
              {ENTITLEMENT_KEYS.filter(k => d.limits[k.key]).map(k => <li key={k.key}>✓ {d.limits[k.key]} · {k.label}</li>)}
              {FEATURE_FLAGS.filter(f => d.features[f.key]).map(f => <li key={f.key}>✓ {f.label}</li>)}
              {d.benefits.split('\n').filter(Boolean).map((b, i) => <li key={i}>✓ {b}</li>)}
            </ul>
          </aside>
        </div>
      )}
    </main>
  );
}
