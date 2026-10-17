import { createFileRoute, Link } from '@tanstack/react-router';
import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { AdminHeader, Stat } from '@/components/AdminUI';
import { fmtDate } from '@/lib/admin';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/')({
  head: () => pageHead('Command Center overview', 'Open Markets administration overview.', { noindex: true }),
  component: Overview,
});

export function useOverview(days = 14) {
  return useQuery({ queryKey: ['admin-overview', days], queryFn: async () => { const r = await supabase.rpc('admin_overview', { p_days: days }); if (r.error) throw r.error; return r.data as any; } });
}

function Overview() {
  const { data: o } = useOverview();
  const { data: recent = [] } = useQuery({ queryKey: ['admin-recent'], queryFn: async () => (await supabase.from('audit_log').select('id,action,entity_type,created_at,details').order('created_at', { ascending: false }).limit(10)).data ?? [] });
  const l = o?.listings ?? {}; const s = o?.services ?? {};
  return (
    <main>
      <AdminHeader title="Overview" description="Live marketplace counts from the database. All administrative actions are authorized server-side." />
      <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
        <Stat label="Registered accounts" value={o?.accounts} />
        <Stat label="Product sellers" value={o?.product_sellers} />
        <Stat label="Service providers" value={o?.service_providers} />
        <Stat label="Pending verifications" value={o?.pending_verifications} />
        <Stat label="Published products" value={o ? l.published ?? 0 : undefined} />
        <Stat label="Draft products" value={o ? l.draft ?? 0 : undefined} />
        <Stat label="Suspended / rejected" value={o ? (l.archived ?? 0) + (l.rejected ?? 0) + (s.archived ?? 0) + (s.rejected ?? 0) : undefined} />
        <Stat label="Published services" value={o ? s.published ?? 0 : undefined} />
      </div>
      <section className="mt-8">
        <div className="mb-3 flex items-center justify-between"><h2 className="font-display text-lg font-extrabold">Recent activity</h2><Link to="/admin/audit" className="text-sm font-semibold text-primary">View all</Link></div>
        <ul className="divide-y rounded-xl border bg-card text-sm">
          {recent.map(r => <li key={r.id} className="flex justify-between gap-3 px-4 py-2"><span className="font-semibold">{r.action}</span><span className="text-xs text-muted-foreground">{fmtDate(r.created_at)}</span></li>)}
          {!recent.length && <li className="px-4 py-6 text-center text-muted-foreground">No activity recorded yet.</li>}
        </ul>
      </section>
    </main>
  );
}
