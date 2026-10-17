import { createFileRoute } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { AdminHeader, Stat, adminSelect } from '@/components/AdminUI';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/analytics')({
  head: () => pageHead('Marketplace analytics', 'Marketplace distribution and activity.', { noindex: true }),
  component: Analytics,
});

function Bars({ rows, field }: { rows: any[]; field: string }) {
  const max = Math.max(1, ...rows.map(r => r[field]));
  return <div className="flex h-32 items-end gap-1" role="img" aria-label={`${field} per day`}>{rows.map(r => <div key={r.day} title={`${r.day}: ${r[field]}`} className="flex-1 rounded-t bg-primary" style={{ height: `${Math.max(2, (r[field] / max) * 100)}%` }} />)}</div>;
}

function Analytics() {
  const [days, setDays] = useState(14);
  const { data: o } = useQuery({ queryKey: ['admin-overview', days], queryFn: async () => { const r = await supabase.rpc('admin_overview', { p_days: days }); if (r.error) throw r.error; return r.data as any; } });
  const daily = (o?.daily ?? []) as any[]; const byCat = (o?.by_category ?? []) as any[];
  const total = byCat.reduce((s, c) => s + c.count, 0) || 1;
  const l = o?.listings ?? {}; const s = o?.services ?? {};
  return (
    <main>
      <AdminHeader title="Marketplace Analytics" description="Aggregated in the database; only summary figures reach the browser." />
      <select aria-label="Period" className={`${adminSelect} mb-4`} value={days} onChange={e => setDays(Number(e.target.value))}><option value={7}>Last 7 days</option><option value={14}>Last 14 days</option><option value={30}>Last 30 days</option><option value={90}>Last 90 days</option></select>
      <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        <Stat label="New accounts (7 days)" value={o?.accounts_new_7d} />
        <Stat label="Suspended sellers" value={o?.suspended_sellers} />
        <Stat label="Products (all states)" value={o ? Object.values(l).reduce((a: number, b: any) => a + b, 0) as number : undefined} />
        <Stat label="Services (all states)" value={o ? Object.values(s).reduce((a: number, b: any) => a + b, 0) as number : undefined} />
      </div>
      <div className="mt-6 grid gap-4 md:grid-cols-2">
        <section className="rounded-xl border bg-card p-4"><h2 className="mb-3 text-sm font-bold">New registrations · {daily.reduce((a, r) => a + r.registrations, 0)}</h2><Bars rows={daily} field="registrations" /></section>
        <section className="rounded-xl border bg-card p-4"><h2 className="mb-3 text-sm font-bold">Publications · {daily.reduce((a, r) => a + r.publications, 0)}</h2><Bars rows={daily} field="publications" /></section>
      </div>
      <section className="mt-6 rounded-xl border bg-card p-4">
        <h2 className="mb-3 text-sm font-bold">Published distribution by category</h2>
        <ul className="space-y-2 text-sm">{byCat.map(c => <li key={c.name + c.mode}><div className="flex justify-between"><span>{c.name} <span className="text-xs text-muted-foreground">({c.mode})</span></span><span>{c.count}</span></div><div className="h-2 rounded bg-secondary"><div className="h-2 rounded bg-primary" style={{ width: `${(c.count / total) * 100}%` }} /></div></li>)}</ul>
        {!byCat.length && <p className="text-sm text-muted-foreground">No published listings yet.</p>}
      </section>
    </main>
  );
}
