import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { BarChart3, Info, RefreshCw } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { AdminHeader, Stat, adminSelect } from '@/components/AdminUI';
import { Button } from '@/components/ui/button';
import { getCommandCenterTelemetryFn } from '@/lib/analytics.functions';
import { fmtDate } from '@/lib/admin';
import { pageHead } from '@/lib/seo';
import { WhatsAppEngagementSection } from '@/components/admin/WhatsAppEngagementSection';

export const Route = createFileRoute('/admin/analytics')({
  head: () =>
    pageHead('Marketplace analytics & engagement', 'Marketplace supply, demand, search, and buyer engagement telemetry.', {
      noindex: true,
    }),
  component: Analytics,
});

function LabeledDailyChart({
  title,
  unitLabel,
  rows,
  field,
  secondaryField,
  secondaryLabel,
}: {
  title: string;
  unitLabel: string;
  rows: any[];
  field: string;
  secondaryField?: string;
  secondaryLabel?: string;
}) {
  if (!rows || rows.length === 0) {
    return (
      <div className="rounded-xl border bg-card p-4">
        <h3 className="text-sm font-bold">{title}</h3>
        <p className="py-10 text-center text-xs text-muted-foreground">
          No daily time-series data recorded for this window yet.
        </p>
      </div>
    );
  }

  const total = rows.reduce((sum, r) => sum + (Number(r[field]) || 0), 0);
  const peak = Math.max(0, ...rows.map((r) => Number(r[field]) || 0));
  const maxScale = Math.max(1, peak);
  const firstDay = rows[0]?.day ?? '';
  const lastDay = rows[rows.length - 1]?.day ?? '';
  const midDay = rows[Math.floor(rows.length / 2)]?.day ?? '';

  return (
    <section className="rounded-xl border bg-card p-4 space-y-3 shadow-2xs">
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div>
          <h3 className="font-display text-sm font-bold text-foreground">{title}</h3>
          <p className="text-[11px] text-muted-foreground">
            Total: <strong className="text-foreground">{total}</strong> {unitLabel} · Daily Peak:{' '}
            <strong className="text-foreground">{peak}</strong> {unitLabel}
          </p>
        </div>
        <div className="flex items-center gap-3 text-[11px] text-muted-foreground">
          <span className="inline-flex items-center gap-1">
            <span className="inline-block size-2.5 rounded-xs bg-primary" />
            <span>{unitLabel}</span>
          </span>
          {secondaryField && secondaryLabel && (
            <span className="inline-flex items-center gap-1">
              <span className="inline-block size-2.5 rounded-xs bg-amber-500" />
              <span>{secondaryLabel}</span>
            </span>
          )}
        </div>
      </div>

      {/* Bar Area with Y-axis reference */}
      <div className="relative pt-2">
        <div
          className="flex h-36 items-end gap-1 border-b border-l px-1 pb-1"
          role="img"
          aria-label={`${title} (${firstDay} to ${lastDay})`}
        >
          {rows.map((r) => {
            const val = Number(r[field]) || 0;
            const secVal = secondaryField ? Number(r[secondaryField]) || 0 : 0;
            const pct = val > 0 ? Math.max(6, (val / maxScale) * 100) : 2;
            const secPct = secVal > 0 ? Math.max(4, (secVal / maxScale) * 100) : 0;
            return (
              <div
                key={r.day}
                title={`${r.day}: ${val} ${unitLabel}${secondaryField ? ` (${secVal} ${secondaryLabel})` : ''}`}
                className="group relative flex h-full flex-1 items-end justify-center gap-0.5"
              >
                <div
                  className={`w-full rounded-t transition-opacity group-hover:opacity-85 ${
                    val > 0 ? 'bg-primary' : 'bg-muted'
                  }`}
                  style={{ height: `${pct}%` }}
                />
                {secondaryField && secVal > 0 && (
                  <div
                    className="w-1.5 rounded-t bg-amber-500"
                    style={{ height: `${secPct}%` }}
                  />
                )}
              </div>
            );
          })}
        </div>

        {/* X-axis Date Labels */}
        <div className="mt-1.5 flex items-center justify-between font-mono text-[10px] text-muted-foreground">
          <span>{firstDay}</span>
          {midDay && midDay !== firstDay && midDay !== lastDay && <span>{midDay}</span>}
          <span>{lastDay}</span>
        </div>
      </div>
    </section>
  );
}

function Analytics() {
  const qc = useQueryClient();
  const [days, setDays] = useState(30);
  const [refreshing, setRefreshing] = useState(false);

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

  const handleRefresh = async () => {
    setRefreshing(true);
    await Promise.all([
      qc.invalidateQueries({ queryKey: ['admin-overview', days] }),
      qc.invalidateQueries({ queryKey: ['admin-command-center-telemetry', days] }),
    ]);
    setRefreshing(false);
  };

  const daily = (o?.daily ?? []) as any[];
  const searchTrend = (t?.daily_search_trend ?? []) as any[];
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
          description="Database-aggregated supply velocity, search demand, card selections, detail page views, and WhatsApp conversion telemetry."
        />
        <div className="flex flex-wrap items-center gap-2">
          <select
            aria-label="Period"
            className={adminSelect + ' h-9 text-xs font-semibold'}
            value={days}
            onChange={(e) => setDays(Number(e.target.value))}
          >
            <option value={7}>Last 7 days</option>
            <option value={14}>Last 14 days</option>
            <option value={30}>Last 30 days</option>
            <option value={90}>Last 90 days</option>
          </select>

          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={() => void handleRefresh()}
            disabled={refreshing}
            className="gap-1.5 text-xs"
          >
            <RefreshCw className={`size-3.5 ${refreshing ? 'animate-spin' : ''}`} />
            <span>Refresh</span>
          </Button>
        </div>
      </div>

      {/* Buyer Engagement & Conversion Funnel */}
      <section aria-label="Engagement and Conversion Telemetry">
        <h2 className="mb-3 flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-muted-foreground">
          <BarChart3 className="size-4 text-primary" />
          <span>Buyer Discovery &amp; Conversion Funnel (Last {days} Days)</span>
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

      {/* Labeled Daily Time-Series Charts */}
      <div className="grid gap-4 md:grid-cols-3">
        <LabeledDailyChart
          title="Daily Search Queries"
          unitLabel="searches"
          rows={searchTrend}
          field="searches"
          secondaryField="zero_results"
          secondaryLabel="zero-result"
        />
        <LabeledDailyChart
          title="Daily New Account Registrations"
          unitLabel="registrations"
          rows={daily}
          field="registrations"
        />
        <LabeledDailyChart
          title="Daily Listing Publications"
          unitLabel="publications"
          rows={daily}
          field="publications"
        />
      </div>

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

      {/* Category Distribution */}
      <section className="rounded-xl border bg-card p-4">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="text-sm font-bold">Published Inventory Distribution by Category</h2>
          <span className="text-xs text-muted-foreground">
            Total published items across categories: <strong>{byCat.reduce((s, c) => s + c.count, 0)}</strong>
          </span>
        </div>
        <ul className="space-y-2 text-sm">
          {byCat.map((c) => (
            <li key={c.name + c.mode}>
              <div className="flex justify-between text-xs">
                <span className="font-medium">
                  {c.name} <span className="text-muted-foreground">({c.mode})</span>
                </span>
                <span className="font-mono font-semibold">
                  {c.count} ({Math.round((c.count / total) * 100)}%)
                </span>
              </div>
              <div className="mt-1 h-2 rounded bg-secondary">
                <div className="h-2 rounded bg-primary" style={{ width: `${(c.count / total) * 100}%` }} />
              </div>
            </li>
          ))}
        </ul>
        {!byCat.length && <p className="text-sm text-muted-foreground">No published listings yet.</p>}
      </section>

      <WhatsAppEngagementSection />

      {/* Metric Reference Card */}
      <section className="rounded-xl border bg-muted/20 p-4 text-xs space-y-1.5 text-muted-foreground">
        <div className="flex items-center gap-1.5 font-bold text-foreground">
          <Info className="size-4 text-primary" />
          <span>Analytics Telemetry Reference</span>
        </div>
        <p>
          <strong>Card Clicks vs Detail Views:</strong> Card clicks measure buyer selections on listing cards across feed, search, category, and showroom grids (`card_click` + `search_click`). Detail views measure full product (`/p/$slug`) or service (`/service/$slug`) page loads by non-owners (`view`).
        </p>
        <p>
          <strong>WhatsApp Conversions:</strong> Direct WhatsApp inquiries count clicks on item or showroom WhatsApp buttons; Cart WhatsApp checkouts count seller-grouped order checkouts initiated from `/cart`.
        </p>
      </section>
    </main>
  );
}
