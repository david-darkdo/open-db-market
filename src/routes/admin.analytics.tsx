import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { AdminHeader, Stat, adminSelect } from '@/components/AdminUI';
import { getCommandCenterTelemetryFn } from '@/lib/analytics.functions';
import { fmtDate } from '@/lib/admin';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/analytics')({
  head: () =>
    pageHead('Marketplace analytics & engagement', 'Marketplace supply, demand, search, and buyer engagement telemetry.', {
      noindex: true,
    }),
  component: Analytics,
});

function Bars({ rows, field }: { rows: any[]; field: string }) {
  const max = Math.max(1, ...rows.map((r) => r[field]));
  return (
    <div className="flex h-32 items-end gap-1" role="img" aria-label={`${field} per day`}>
      {rows.map((r) => (
        <div
          key={r.day}
          title={`${r.day}: ${r[field]}`}
          className="flex-1 rounded-t bg-primary"
          style={{ height: `${Math.max(2, (r[field] / max) * 100)}%` }}
        />
      ))}
    </div>
  );
}

function Analytics() {
  const [days, setDays] = useState(30);
  const { data: o } = useQuery({
    queryKey: ['admin-overview', days],
    queryFn: async () => {
      const r = await supabase.rpc('admin_overview', { p_days: days });
      if (r.error) throw r.error;
      return r.data as any;
    },
  });

  const { data: t } = useQuery({
    queryKey: ['admin-command-center-telemetry', days],
    queryFn: () => getCommandCenterTelemetryFn({ data: { days } }),
    staleTime: 30_000,
  });

  const daily = (o?.daily ?? []) as any[];
  const byCat = (o?.by_category ?? []) as any[];
  const total = byCat.reduce((s, c) => s + c.count, 0) || 1;
  const l = o?.listings ?? {};
  const s = o?.services ?? {};
  const ev = t?.events;
  const srch = t?.search;

  return (
    <main className="space-y-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <AdminHeader
          title="Marketplace Analytics & Buyer Engagement"
          description="Live database-aggregated supply, search demand, card selections, page views, and WhatsApp conversion telemetry."
        />
        <select
          aria-label="Period"
          className={adminSelect}
          value={days}
          onChange={(e) => setDays(Number(e.target.value))}
        >
          <option value={7}>Last 7 days</option>
          <option value={14}>Last 14 days</option>
          <option value={30}>Last 30 days</option>
          <option value={90}>Last 90 days</option>
        </select>
      </div>

      {/* Buyer Engagement & Conversion Funnel */}
      <section aria-label="Engagement and Conversion Telemetry">
        <h2 className="mb-3 text-xs font-bold uppercase tracking-wider text-muted-foreground">
          Buyer Discovery &amp; Conversion Funnel (Last {days} Days)
        </h2>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          <Stat label="Internal searches" value={srch?.total_searches} />
          <Stat label="Search result clicks" value={ev?.search_clicks} />
          <Stat label="Card clicks (all surfaces)" value={ev?.card_clicks} />
          <Stat label="Product detail views" value={ev?.product_views} />
          <Stat label="Service detail views" value={ev?.service_views} />
          <Stat label="Showroom visits" value={ev?.showroom_views} />
          <Stat label="Direct WhatsApp inquiries" value={ev?.whatsapp_inquiries} />
          <Stat label="Cart WhatsApp checkouts" value={ev?.cart_inquiries} />
        </div>
      </section>

      {/* Supply & Account Metrics */}
      <section aria-label="Supply and Account Metrics">
        <h2 className="mb-3 text-xs font-bold uppercase tracking-wider text-muted-foreground">
          Supply &amp; Account Growth
        </h2>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          <Stat label="New accounts (7 days)" value={o?.accounts_new_7d} />
          <Stat label="Suspended sellers" value={o?.suspended_sellers} />
          <Stat
            label="Products (all states)"
            value={o ? (Object.values(l).reduce((a: number, b: any) => a + b, 0) as number) : undefined}
          />
          <Stat
            label="Services (all states)"
            value={o ? (Object.values(s).reduce((a: number, b: any) => a + b, 0) as number) : undefined}
          />
        </div>
      </section>

      {/* Top Queries & Zero-Result Queries */}
      <div className="grid gap-4 md:grid-cols-2">
        <section className="rounded-xl border bg-card p-4">
          <div className="mb-3 flex items-center justify-between">
            <h2 className="text-sm font-bold">Top Search Queries ({days}d)</h2>
            <Link to="/admin/seo" className="text-xs font-semibold text-primary hover:underline">
              SEO Intelligence →
            </Link>
          </div>
          {t?.top_queries && t.top_queries.length > 0 ? (
            <table className="w-full text-left text-xs">
              <thead>
                <tr className="border-b text-muted-foreground">
                  <th className="pb-2">Query</th>
                  <th className="pb-2 text-right">Searches</th>
                  <th className="pb-2 text-right">Avg Results</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {t.top_queries.slice(0, 10).map((q) => (
                  <tr key={q.query_normalized}>
                    <td className="py-2 font-semibold">{q.query_raw}</td>
                    <td className="py-2 text-right font-mono">{q.query_count}</td>
                    <td className="py-2 text-right font-mono text-muted-foreground">{q.avg_results}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          ) : (
            <p className="py-6 text-center text-xs text-muted-foreground">No search queries recorded in this window.</p>
          )}
        </section>

        <section className="rounded-xl border bg-card p-4">
          <div className="mb-3 flex items-center justify-between">
            <h2 className="text-sm font-bold">Zero-Result Queries ({days}d)</h2>
            <span className="text-xs text-muted-foreground">
              Zero-result rate: <strong>{srch?.zero_result_rate_pct ?? 0}%</strong>
            </span>
          </div>
          {t?.zero_result_queries && t.zero_result_queries.length > 0 ? (
            <table className="w-full text-left text-xs">
              <thead>
                <tr className="border-b text-muted-foreground">
                  <th className="pb-2">Query</th>
                  <th className="pb-2 text-right">Count</th>
                  <th className="pb-2 text-right">Last Seen</th>
                </tr>
              </thead>
              <tbody className="divide-y">
                {t.zero_result_queries.slice(0, 10).map((q) => (
                  <tr key={q.query_normalized}>
                    <td className="py-2 font-semibold text-amber-700">{q.query_raw}</td>
                    <td className="py-2 text-right font-mono">{q.query_count}</td>
                    <td className="py-2 text-right text-muted-foreground">{fmtDate(q.last_seen)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          ) : (
            <p className="py-6 text-center text-xs text-muted-foreground">No zero-result queries in this window.</p>
          )}
        </section>
      </div>

      <div className="grid gap-4 md:grid-cols-2">
        <section className="rounded-xl border bg-card p-4">
          <h2 className="mb-3 text-sm font-bold">
            New registrations · {daily.reduce((a, r) => a + r.registrations, 0)}
          </h2>
          <Bars rows={daily} field="registrations" />
        </section>
        <section className="rounded-xl border bg-card p-4">
          <h2 className="mb-3 text-sm font-bold">
            Publications · {daily.reduce((a, r) => a + r.publications, 0)}
          </h2>
          <Bars rows={daily} field="publications" />
        </section>
      </div>

      <section className="rounded-xl border bg-card p-4">
        <h2 className="mb-3 text-sm font-bold">Published distribution by category</h2>
        <ul className="space-y-2 text-sm">
          {byCat.map((c) => (
            <li key={c.name + c.mode}>
              <div className="flex justify-between">
                <span>
                  {c.name} <span className="text-xs text-muted-foreground">({c.mode})</span>
                </span>
                <span>{c.count}</span>
              </div>
              <div className="h-2 rounded bg-secondary">
                <div className="h-2 rounded bg-primary" style={{ width: `${(c.count / total) * 100}%` }} />
              </div>
            </li>
          ))}
        </ul>
        {!byCat.length && <p className="text-sm text-muted-foreground">No published listings yet.</p>}
      </section>
    </main>
  );
}
