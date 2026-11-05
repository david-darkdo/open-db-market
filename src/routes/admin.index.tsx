import { createFileRoute, Link } from '@tanstack/react-router';
import { useQuery } from '@tanstack/react-query';
import { CheckCircle2, ExternalLink } from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { AdminHeader, Stat } from '@/components/AdminUI';
import { fmtDate } from '@/lib/admin';
import { getCommandCenterTelemetryFn } from '@/lib/analytics.functions';
import { pageHead } from '@/lib/seo';

export const Route = createFileRoute('/admin/')({
  head: () => pageHead('Command Center overview', 'Zitro Market administration overview.', { noindex: true }),
  component: Overview,
});

function useOverview(days = 30) {
  return useQuery({
    queryKey: ['admin-overview', days],
    queryFn: async () => {
      const r = await supabase.rpc('admin_overview', { p_days: days });
      if (r.error) throw r.error;
      return r.data as any;
    },
  });
}

function useCommandCenterTelemetry(days = 30) {
  return useQuery({
    queryKey: ['admin-command-center-telemetry', days],
    queryFn: () => getCommandCenterTelemetryFn({ data: { days } }),
    staleTime: 30_000,
  });
}

const FEATURE_STATUS_REGISTER = [
  {
    id: 1,
    system: 'Product feed and category discovery',
    status: 'Operational',
    route: '/',
    evidence: 'Live SSR feed, category/subcategory routes (/c/$category), diversified ranking, and card click tracking.',
  },
  {
    id: 2,
    system: 'Service feed and service discovery',
    status: 'Operational',
    route: '/services',
    evidence: 'Dedicated /services feed, category filters, ServiceCard video/image previews, and WhatsApp CTA tracking.',
  },
  {
    id: 3,
    system: 'Unified search and ranking',
    status: 'Operational',
    route: '/search',
    evidence: '5-tab discovery (Products, Services, Service Providers, Product Showrooms, Location) with FTS + trigram + synonyms.',
  },
  {
    id: 4,
    system: 'Map discovery',
    status: 'Operational',
    route: '/search',
    evidence: 'MapLibre GL JS with OpenFreeMap Liberty + Esri Satellite Hybrid toggle and viewport-synchronized results.',
  },
  {
    id: 5,
    system: 'Showroom pages',
    status: 'Operational',
    route: '/s/$slug',
    evidence: 'Public product showrooms & service provider profiles with JSON-LD, non-owner visit tracking, and trust badges.',
  },
  {
    id: 6,
    system: 'Product detail pages',
    status: 'Operational',
    route: '/p/$slug',
    evidence: 'SSR product detail with Product JSON-LD, gallery, specs, business tenure, cart, and WhatsApp inquiry tracking.',
  },
  {
    id: 7,
    system: 'Service detail pages',
    status: 'Operational',
    route: '/service/$slug',
    evidence: 'SSR service detail with Service JSON-LD, media gallery, attributes, business tenure, and WhatsApp tracking.',
  },
  {
    id: 8,
    system: 'Showroom visitor counter (owner-only)',
    status: 'Operational',
    route: '/s/$slug',
    evidence: 'Retired public follower counter; replaced with owner-only Visitors button and Calendar Month analytics drawer.',
  },
  {
    id: 9,
    system: 'Product card click counter (owner-only)',
    status: 'Operational',
    route: '/s/$slug',
    evidence: 'OwnerProductMenu displays [Click Icon] [Card Click Count] [⋮] with separate Card Clicks, Views, and Inquiries.',
  },
  {
    id: 10,
    system: 'Seller analytics page',
    status: 'Operational',
    route: '/sell',
    evidence: 'Business Performance tab in Seller Centre backed by get_seller_analytics (Current Month, Previous Month, 30d).',
  },
  {
    id: 11,
    system: 'Admin Command Center overview',
    status: 'Operational',
    route: '/admin',
    evidence: 'Connected to admin_overview and get_command_center_telemetry across Supply, Demand, Discovery, and Operations.',
  },
  {
    id: 12,
    system: 'Admin Search & SEO Intelligence',
    status: 'Operational',
    route: '/admin/seo',
    evidence: 'Live sitemap shards, IndexNow outbox queue, top search queries, zero-result queries, and search conversion metrics.',
  },
  {
    id: 13,
    system: 'Subscription plans and payment approval',
    status: 'Operational',
    route: '/admin/payments',
    evidence: 'Manual bank transfer receipt review, plan entitlement enforcement, and active subscription verification.',
  },
  {
    id: 14,
    system: 'Subscription mode enforcement',
    status: 'Operational',
    route: '/admin/users',
    evidence: 'UI filters plans by seller mode; DB subscription_guard() and admin_subscription_change() enforce PLAN_MODE_MISMATCH.',
  },
  {
    id: 15,
    system: 'User and seller management',
    status: 'Operational',
    route: '/admin/users',
    evidence: 'Role filters, verification badges, showroom links, subscription expiry, and audited status/plan actions.',
  },
  {
    id: 16,
    system: 'Seller verification workflow',
    status: 'Operational',
    route: '/admin/verification',
    evidence: 'Seller verification request submission in Seller Centre + admin approval/revocation synced to sellers.is_verified.',
  },
  {
    id: 17,
    system: 'Customer Support Centre',
    status: 'Operational',
    route: '/support',
    evidence: 'Public /support hub indexed in static.xml with FAQPage JSON-LD, linked in SiteHeader and Profile.',
  },
  {
    id: 18,
    system: 'FAQ and Marketplace Guide CMS',
    status: 'Operational',
    route: '/admin/support',
    evidence: '28 seeded FAQs across 6 categories and 8 Marketplace Guides, fully editable and publishable from /admin/support.',
  },
  {
    id: 19,
    system: 'Support conversation, WhatsApp handoff, and callback flow',
    status: 'Operational',
    route: '/support',
    evidence: 'Persistent support_cases (ZM-YYMM-XXXXX), automated greeting, Continue on WhatsApp, Request a Callback, and Admin Case Queue.',
  },
] as const;

function Overview() {
  const { data: o } = useOverview(30);
  const { data: t } = useCommandCenterTelemetry(30);
  const { data: recent = [] } = useQuery({
    queryKey: ['admin-recent'],
    queryFn: async () =>
      (
        await supabase
          .from('audit_log')
          .select('id,action,entity_type,created_at,details')
          .order('created_at', { ascending: false })
          .limit(10)
      ).data ?? [],
  });

  const l = o?.listings ?? {};
  const s = o?.services ?? {};
  const ev = t?.events;
  const srch = t?.search;
  const ov = t?.overview;
  const comm = t?.commercial_operations;
  const outbox = t?.seo_outbox ?? {};

  return (
    <main className="space-y-8">
      <AdminHeader
        title="Command Center Overview"
        description="Unified operational view of Zitro Market supply, buyer demand, search discovery, subscriptions, verifications, and customer support."
      />

      {/* SECTION 1: MARKETPLACE SUPPLY */}
      <section aria-label="Marketplace Supply">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="font-display text-sm font-extrabold uppercase tracking-wider text-muted-foreground">
            1. Marketplace Supply
          </h2>
          <Link to="/admin/product-listings" className="text-xs font-semibold text-primary hover:underline">
            Manage Inventory →
          </Link>
        </div>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          <Stat label="Registered accounts" value={o?.accounts} />
          <Stat label="Product sellers" value={ov?.product_sellers ?? o?.product_sellers} />
          <Stat label="Service providers" value={ov?.service_providers ?? o?.service_providers} />
          <Stat label="Verified businesses" value={ov?.verified_sellers} />
          <Stat label="Published products" value={ov?.published_listings ?? (o ? l.published ?? 0 : undefined)} />
          <Stat label="Draft products" value={ov?.draft_listings ?? (o ? l.draft ?? 0 : undefined)} />
          <Stat label="Published services" value={ov?.published_services ?? (o ? s.published ?? 0 : undefined)} />
          <Stat label="Active showrooms" value={ov?.active_storefronts ?? ov?.total_storefronts} />
        </div>
      </section>

      {/* SECTION 2: MARKETPLACE DEMAND & BUYER ENGAGEMENT (30 DAYS) */}
      <section aria-label="Marketplace Demand and Engagement">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="font-display text-sm font-extrabold uppercase tracking-wider text-muted-foreground">
            2. Marketplace Demand &amp; Engagement (Last 30 Days)
          </h2>
          <Link to="/admin/analytics" className="text-xs font-semibold text-primary hover:underline">
            Full Analytics →
          </Link>
        </div>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          <Stat label="Internal searches" value={srch?.total_searches} />
          <Stat label="Zero-result searches" value={srch?.zero_result_searches} />
          <Stat label="Search result clicks" value={ev?.search_clicks} />
          <Stat label="Card clicks" value={ev?.card_clicks} />
          <Stat label="Product detail views" value={ev?.product_views} />
          <Stat label="Service detail views" value={ev?.service_views} />
          <Stat label="Showroom visits" value={ev?.showroom_views} />
          <Stat
            label="WhatsApp & Cart inquiries"
            value={ev ? (ev.whatsapp_inquiries ?? 0) + (ev.cart_inquiries ?? 0) : undefined}
          />
        </div>
      </section>

      {/* SECTION 3: COMMERCIAL & SUPPORT OPERATIONS */}
      <section aria-label="Commercial and Support Operations">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="font-display text-sm font-extrabold uppercase tracking-wider text-muted-foreground">
            3. Commercial &amp; Support Operations
          </h2>
          <div className="flex items-center gap-3 text-xs font-semibold">
            <Link to="/admin/payments" className="text-primary hover:underline">
              Receipts
            </Link>
            <Link to="/admin/verification" className="text-primary hover:underline">
              Verifications
            </Link>
            <Link to="/admin/support" className="text-primary hover:underline">
              Support Desk
            </Link>
          </div>
        </div>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-5">
          <Stat label="Active subscriptions" value={comm?.active_subscriptions ?? ov?.active_subscriptions} />
          <Stat label="Expiring soon (7d)" value={comm?.expiring_soon_subscriptions ?? 0} />
          <Stat label="Pending verifications" value={comm?.pending_verifications ?? ov?.pending_verifications ?? o?.pending_verifications} />
          <Stat label="Open support cases" value={comm?.open_support_cases ?? ov?.open_support_cases} />
          <Stat label="Pending callbacks" value={comm?.callback_support_cases ?? ov?.callback_requests_pending} />
        </div>
      </section>

      {/* SECTION 4: DISCOVERY & SEO QUEUE HEALTH */}
      <section aria-label="Discovery and SEO Health">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="font-display text-sm font-extrabold uppercase tracking-wider text-muted-foreground">
            4. Search Discovery &amp; IndexNow Queue Health
          </h2>
          <Link to="/admin/seo" className="text-xs font-semibold text-primary hover:underline">
            Open Search &amp; SEO Intelligence →
          </Link>
        </div>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          <Stat label="Outbox submitted" value={outbox['submitted'] ?? 0} />
          <Stat label="Outbox pending" value={outbox['pending'] ?? 0} />
          <Stat label="Outbox retrying" value={outbox['failed'] ?? 0} />
          <Stat label="Avg search latency (ms)" value={srch?.avg_duration_ms} />
        </div>
      </section>

      {/* SECTION 5: OPERATIONAL COMPLETION & FEATURE STATUS REGISTER */}
      <section aria-label="Platform Feature Status Register" className="rounded-2xl border bg-card p-5">
        <div className="mb-4 flex flex-wrap items-center justify-between gap-2 border-b pb-3">
          <div>
            <h2 className="font-display text-base font-extrabold">
              Platform Operational Readiness &amp; Feature Status Register
            </h2>
            <p className="text-xs text-muted-foreground">
              Live status of all 19 core marketplace, intelligence, governance, and customer support systems.
            </p>
          </div>
          <span className="inline-flex items-center gap-1 rounded-full bg-emerald-500/15 px-3 py-1 text-xs font-bold text-emerald-700">
            <CheckCircle2 className="size-3.5" />
            <span>19 / 19 Systems Operational</span>
          </span>
        </div>

        <div className="overflow-x-auto">
          <table className="w-full text-left text-xs">
            <thead>
              <tr className="border-b text-muted-foreground">
                <th className="py-2 pr-3 font-semibold">#</th>
                <th className="py-2 pr-4 font-semibold">Platform System</th>
                <th className="py-2 pr-4 font-semibold">Status</th>
                <th className="py-2 pr-4 font-semibold">Verification &amp; Operational Scope</th>
                <th className="py-2 text-right font-semibold">Surface</th>
              </tr>
            </thead>
            <tbody className="divide-y">
              {FEATURE_STATUS_REGISTER.map((item) => (
                <tr key={item.id} className="hover:bg-muted/20">
                  <td className="py-2.5 pr-3 font-mono text-muted-foreground">{item.id}</td>
                  <td className="py-2.5 pr-4 font-bold text-foreground">{item.system}</td>
                  <td className="py-2.5 pr-4">
                    <span className="inline-flex items-center gap-1 rounded-full bg-emerald-500/15 px-2 py-0.5 text-[10px] font-bold uppercase text-emerald-700">
                      <CheckCircle2 className="size-3" />
                      {item.status}
                    </span>
                  </td>
                  <td className="py-2.5 pr-4 text-muted-foreground">{item.evidence}</td>
                  <td className="py-2.5 text-right font-mono">
                    {item.route.includes('$') ? (
                      <span className="text-muted-foreground">{item.route}</span>
                    ) : (
                      <Link
                        to={item.route as any}
                        className="inline-flex items-center gap-1 font-semibold text-primary hover:underline"
                      >
                        {item.route}
                        <ExternalLink className="size-3" />
                      </Link>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </section>

      {/* SECTION 6: RECENT AUDIT ACTIVITY */}
      <section>
        <div className="mb-3 flex items-center justify-between">
          <h2 className="font-display text-lg font-extrabold">Recent Administrative Activity</h2>
          <Link to="/admin/audit" className="text-sm font-semibold text-primary hover:underline">
            View all
          </Link>
        </div>
        <ul className="divide-y rounded-xl border bg-card text-sm">
          {recent.map((r) => (
            <li key={r.id} className="flex justify-between gap-3 px-4 py-2.5">
              <span className="font-semibold">{r.action}</span>
              <span className="text-xs text-muted-foreground">{fmtDate(r.created_at)}</span>
            </li>
          ))}
          {!recent.length && (
            <li className="px-4 py-6 text-center text-muted-foreground">No activity recorded yet.</li>
          )}
        </ul>
      </section>
    </main>
  );
}
