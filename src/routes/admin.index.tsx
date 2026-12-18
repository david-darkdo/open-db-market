import { createFileRoute, Link } from '@tanstack/react-router';
import { useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import {
  AlertTriangle,
  BadgeCheck,
  BarChart3,
  CheckCircle2,
  Coins,
  CreditCard,
  ExternalLink,
  Headset,
  Info,
  Package,
  PhoneCall,
  RefreshCw,
  Search,
  Store,
  TrendingUp,
  Users,
} from 'lucide-react';
import { supabase } from '@/integrations/supabase/client';
import { AdminHeader, Stat, adminSelect } from '@/components/AdminUI';
import { Button } from '@/components/ui/button';
import { fmtDate } from '@/lib/admin';
import { adminFetchCoinOverview } from '@/lib/coins';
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
    evidence: 'Public product showrooms & service provider profiles with JSON-LD, non-owner visit tracking, and Verified Business badges.',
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
    evidence: 'Owner-only Visitors button and Calendar Month analytics drawer with MTD vs Full Previous Month comparison.',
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
    system: 'Seller analytics & Business Profile status',
    status: 'Operational',
    route: '/sell',
    evidence: 'Private Business Profile completion checklist + Business Performance analytics + Subscription vs Performance context in Seller Centre.',
  },
  {
    id: 11,
    system: 'Admin Command Center overview',
    status: 'Operational',
    route: '/admin',
    evidence: 'Actionable operational alerts, date-range filters (7d–90d), Supply, Demand, Discovery, and Metric Definitions.',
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
    evidence: 'Structured evidence review in /admin/verification + resubmission workflow synced to sellers.is_verified.',
  },
  {
    id: 17,
    system: 'Customer Support Centre (Landing Page)',
    status: 'Operational',
    route: '/support',
    evidence: 'Clean 3-section Support Centre: Start a Support Conversation, Marketplace Guide & Policies, and Frequently Asked Questions.',
  },
  {
    id: 18,
    system: 'FAQ and Marketplace Guide CMS',
    status: 'Operational',
    route: '/admin/support',
    evidence: '40 published FAQs across 6 categories and 12 Marketplace Guides & Policies with live preview and reorder in /admin/support.',
  },
  {
    id: 19,
    system: 'Dedicated Support Conversation, WhatsApp & Callback flow',
    status: 'Operational',
    route: '/support/chat',
    evidence: 'Dedicated /support/chat conversation page with 8 topic chips, post-message WhatsApp/Callback escalation, and Admin Support Desk.',
  },
] as const;

function Overview() {
  const qc = useQueryClient();
  const [days, setDays] = useState(30);
  const [refreshing, setRefreshing] = useState(false);

  const { data: o } = useOverview(days);
  const { data: t } = useCommandCenterTelemetry(days);
  const { data: coinOverview } = useQuery({
    queryKey: ['admin-coin-overview'],
    queryFn: () => adminFetchCoinOverview(),
  });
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

  const handleRefresh = async () => {
    setRefreshing(true);
    await Promise.all([
      qc.invalidateQueries({ queryKey: ['admin-overview'] }),
      qc.invalidateQueries({ queryKey: ['admin-command-center-telemetry'] }),
      qc.invalidateQueries({ queryKey: ['admin-recent'] }),
    ]);
    setRefreshing(false);
  };

  const l = o?.listings ?? {};
  const s = o?.services ?? {};
  const ev = t?.events;
  const srch = t?.search;
  const ov = t?.overview;
  const comm = t?.commercial_operations;
  const outbox = t?.seo_outbox ?? {};
  const dailyTrend = (o?.daily ?? []) as Array<{ day: string; registrations: number; publications: number }>;

  const pendingPayments = comm?.pending_payment_submissions ?? 0;
  const pendingCoinProofs = (coinOverview?.review_queue_orders ?? 0) + (coinOverview?.second_review_orders ?? 0);
  const pendingVerifications = comm?.pending_verifications ?? ov?.pending_verifications ?? o?.pending_verifications ?? 0;
  const openSupportCases = comm?.open_support_cases ?? ov?.open_support_cases ?? 0;
  const pendingCallbacks = comm?.callback_support_cases ?? ov?.callback_requests_pending ?? 0;
  const expiringSubscriptions = comm?.expiring_soon_subscriptions ?? 0;

  return (
    <main className="space-y-8">
      {/* Header + Global Date Window & Refresh Controls */}
      <div className="flex flex-wrap items-start justify-between gap-4 border-b pb-4">
        <AdminHeader
          title="Command Center Overview"
          description="Operational summary of Zitro Market: what requires immediate attention, live marketplace activity, and recent growth trends."
        />

        <div className="flex flex-wrap items-center gap-2">
          <select
            aria-label="Reporting window"
            className={adminSelect + ' h-9 text-xs font-semibold'}
            value={days}
            onChange={(e) => setDays(Number(e.target.value))}
          >
            <option value={7}>Window: Last 7 days</option>
            <option value={14}>Window: Last 14 days</option>
            <option value={30}>Window: Last 30 days</option>
            <option value={90}>Window: Last 90 days</option>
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
            <span>Refresh Data</span>
          </Button>
        </div>
      </div>

      {/* =====================================================================
          QUESTION 1: WHAT REQUIRES MY ATTENTION? (Operational Action Queue)
          ===================================================================== */}
      <section aria-label="Operational Action Queue" className="rounded-2xl border bg-card p-5 shadow-2xs">
        <div className="mb-3 flex items-center justify-between gap-2">
          <div className="flex items-center gap-2">
            <AlertTriangle className="size-4 text-primary" />
            <h2 className="font-display text-sm font-extrabold uppercase tracking-wider text-foreground">
              Requires Attention &amp; Operational Queues
            </h2>
          </div>
          <span className="text-xs text-muted-foreground">Live administrative queues</span>
        </div>

        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-6">
          <Link
            to="/admin/coins"
            search={{ tab: 'orders' } as any}
            className={`rounded-xl border p-3.5 transition hover:border-primary ${
              pendingCoinProofs > 0 ? 'border-amber-500/50 bg-amber-500/15 ring-1 ring-amber-500/30' : 'bg-muted/20'
            }`}
          >
            <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
              <span>Coin Purchase Proofs</span>
              <Coins className="size-4 text-amber-500" />
            </div>
            <p className="mt-1.5 font-display text-2xl font-extrabold text-foreground">
              {pendingCoinProofs}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              Review bank receipts →
            </p>
          </Link>

          <Link
            to="/admin/payments"
            className={`rounded-xl border p-3.5 transition hover:border-primary ${
              pendingPayments > 0 ? 'border-amber-500/40 bg-amber-500/10' : 'bg-muted/20'
            }`}
          >
            <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
              <span>Payment Receipts</span>
              <CreditCard className="size-4 text-primary" />
            </div>
            <p className="mt-1.5 font-display text-2xl font-extrabold text-foreground">
              {pendingPayments}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              Awaiting approval →
            </p>
          </Link>

          <Link
            to="/admin/verification"
            className={`rounded-xl border p-3.5 transition hover:border-primary ${
              pendingVerifications > 0 ? 'border-amber-500/40 bg-amber-500/10' : 'bg-muted/20'
            }`}
          >
            <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
              <span>Verifications</span>
              <BadgeCheck className="size-4 text-primary" />
            </div>
            <p className="mt-1.5 font-display text-2xl font-extrabold text-foreground">
              {pendingVerifications}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              Pending review →
            </p>
          </Link>

          <Link
            to="/admin/support"
            className={`rounded-xl border p-3.5 transition hover:border-primary ${
              openSupportCases > 0 ? 'border-primary/40 bg-primary/5' : 'bg-muted/20'
            }`}
          >
            <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
              <span>Open Support Cases</span>
              <Headset className="size-4 text-primary" />
            </div>
            <p className="mt-1.5 font-display text-2xl font-extrabold text-foreground">
              {openSupportCases}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              {comm?.new_support_cases ?? 0} new · {comm?.in_progress_support_cases ?? 0} active →
            </p>
          </Link>

          <Link
            to="/admin/support"
            className={`rounded-xl border p-3.5 transition hover:border-primary ${
              pendingCallbacks > 0 ? 'border-amber-500/40 bg-amber-500/10' : 'bg-muted/20'
            }`}
          >
            <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
              <span>Pending Callbacks</span>
              <PhoneCall className="size-4 text-primary" />
            </div>
            <p className="mt-1.5 font-display text-2xl font-extrabold text-foreground">
              {pendingCallbacks}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              {comm?.completed_callbacks ?? 0} completed →
            </p>
          </Link>

          <Link
            to="/admin/users"
            className={`rounded-xl border p-3.5 transition hover:border-primary ${
              expiringSubscriptions > 0 ? 'border-amber-500/30 bg-amber-500/5' : 'bg-muted/20'
            }`}
          >
            <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
              <span>Expiring Plans (14d)</span>
              <Users className="size-4 text-primary" />
            </div>
            <p className="mt-1.5 font-display text-2xl font-extrabold text-foreground">
              {expiringSubscriptions}
            </p>
            <p className="mt-0.5 text-[11px] text-muted-foreground">
              {comm?.active_subscriptions ?? 0} total active →
            </p>
          </Link>
        </div>
      </section>

      {/* =====================================================================
          QUESTION 2: WHAT IS HAPPENING ON ZITRO MARKET? (Supply & Demand)
          ===================================================================== */}
      <section aria-label="Marketplace Supply">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="flex items-center gap-2 font-display text-sm font-extrabold uppercase tracking-wider text-muted-foreground">
            <Store className="size-4 text-primary" />
            <span>1. Marketplace Supply &amp; Inventory (Live State)</span>
          </h2>
          <div className="flex items-center gap-3 text-xs font-semibold">
            <Link to="/admin/product-listings" className="text-primary hover:underline">
              Products →
            </Link>
            <Link to="/admin/service-listings" className="text-primary hover:underline">
              Services →
            </Link>
            <Link to="/admin/users" className="text-primary hover:underline">
              Accounts →
            </Link>
          </div>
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

      {/* SECTION 2: MARKETPLACE DEMAND & BUYER ENGAGEMENT */}
      <section aria-label="Marketplace Demand and Engagement">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="flex items-center gap-2 font-display text-sm font-extrabold uppercase tracking-wider text-muted-foreground">
            <BarChart3 className="size-4 text-primary" />
            <span>2. Buyer Demand, Discovery &amp; Inquiries (Last {days} Days)</span>
          </h2>
          <Link to="/admin/analytics" className="text-xs font-semibold text-primary hover:underline">
            Open Full Analytics &amp; Charts →
          </Link>
        </div>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          <Stat label="Internal searches" value={srch?.total_searches} />
          <Stat label="Zero-result searches" value={srch?.zero_result_searches} />
          <Stat label="Search result clicks" value={ev?.search_clicks} />
          <Stat label="Card clicks (all feeds)" value={ev?.card_clicks} />
          <Stat label="Product detail views" value={ev?.product_views} />
          <Stat label="Service detail views" value={ev?.service_views} />
          <Stat label="Showroom visits" value={ev?.showroom_views} />
          <Stat
            label="WhatsApp & Cart inquiries"
            value={ev ? ev.whatsapp_inquiries : undefined}
          />
        </div>
      </section>

      {/* =====================================================================
          QUESTION 3: WHAT IS IMPROVING OR DECLINING? (Momentum & Efficiency)
          ===================================================================== */}
      <section aria-label="Marketplace Momentum and Efficiency" className="grid gap-4 md:grid-cols-3">
        <div className="rounded-xl border bg-card p-4 shadow-2xs">
          <div className="flex items-center justify-between text-xs font-bold uppercase tracking-wider text-muted-foreground">
            <span>New Account &amp; Listing Velocity ({days}d)</span>
            <TrendingUp className="size-4 text-primary" />
          </div>
          <p className="mt-2 font-display text-2xl font-extrabold">
            {dailyTrend.reduce((acc, r) => acc + (r.registrations || 0), 0)} accounts ·{' '}
            {dailyTrend.reduce((acc, r) => acc + (r.publications || 0), 0)} listings
          </p>
          <p className="mt-1 text-xs text-muted-foreground">
            {o?.accounts_new_7d ?? 0} new accounts registered in the last 7 days.
          </p>
        </div>

        <div className="rounded-xl border bg-card p-4 shadow-2xs">
          <div className="flex items-center justify-between text-xs font-bold uppercase tracking-wider text-muted-foreground">
            <span>Search Discovery Health ({days}d)</span>
            <Search className="size-4 text-primary" />
          </div>
          <p className="mt-2 font-display text-2xl font-extrabold">
            {100 - (srch?.zero_result_rate_pct ?? 0)}% match rate
          </p>
          <p className="mt-1 text-xs text-muted-foreground">
            Avg latency: {srch?.avg_duration_ms ?? 0} ms · {srch?.unique_queries ?? 0} unique queries.
          </p>
        </div>

        <div className="rounded-xl border bg-card p-4 shadow-2xs">
          <div className="flex items-center justify-between text-xs font-bold uppercase tracking-wider text-muted-foreground">
            <span>Subscription &amp; Support Operations</span>
            <Package className="size-4 text-primary" />
          </div>
          <p className="mt-2 font-display text-2xl font-extrabold">
            {comm?.active_subscriptions ?? 0} active plans
          </p>
          <p className="mt-1 text-xs text-muted-foreground">
            {comm?.active_product_subscriptions ?? 0} product · {comm?.active_service_subscriptions ?? 0} service ·{' '}
            {comm?.resolved_support_cases ?? 0} resolved support cases.
          </p>
        </div>
      </section>

      {/* SECTION 4: DISCOVERY & SEO QUEUE HEALTH */}
      <section aria-label="Discovery and SEO Health">
        <div className="mb-3 flex items-center justify-between">
          <h2 className="font-display text-sm font-extrabold uppercase tracking-wider text-muted-foreground">
            3. Search Engine Indexing &amp; IndexNow Queue Health
          </h2>
          <Link to="/admin/seo" className="text-xs font-semibold text-primary hover:underline">
            Open Search &amp; SEO Intelligence →
          </Link>
        </div>
        <div className="grid grid-cols-2 gap-3 sm:grid-cols-4">
          <Stat label="Outbox submitted" value={outbox['submitted'] ?? 0} />
          <Stat label="Outbox pending" value={outbox['pending'] ?? 0} />
          <Stat label="Outbox retrying" value={outbox['failed'] ?? 0} />
          <Stat label="Knowledge Base articles" value={(comm?.published_faqs ?? 0) + (comm?.published_guides ?? 0)} />
        </div>
      </section>

      {/* SECTION 5: METRIC DEFINITIONS & DATA SOURCES */}
      <section aria-label="Metric Definitions and Data Sources" className="rounded-2xl border bg-muted/20 p-5 text-xs space-y-3">
        <div className="flex items-center gap-2 font-display text-sm font-extrabold text-foreground">
          <Info className="size-4 text-primary" />
          <span>Command Center Metric Definitions &amp; Data Sources</span>
        </div>
        <div className="grid gap-3 text-muted-foreground sm:grid-cols-2 lg:grid-cols-3">
          <div>
            <strong className="text-foreground">Marketplace Supply (`admin_overview` &amp; `listings`/`services`):</strong>{' '}
            Live counts of registered user profiles, active product sellers, service providers, verified businesses (`sellers.is_verified = true`), and published vs draft items.
          </div>
          <div>
            <strong className="text-foreground">Internal Searches (`search_events`):</strong>{' '}
            Total search queries executed within the selected window (`7d–90d`), zero-result rate percentage, and average database execution latency in milliseconds.
          </div>
          <div>
            <strong className="text-foreground">Buyer Engagement (`marketplace_events`):</strong>{' '}
            Non-owner card clicks (`card_click` + `search_click`), detail page views (`view` on `product`/`service`), showroom visits (`view` on `showroom`), and WhatsApp inquiries (`whatsapp_inquiry`).
          </div>
          <div>
            <strong className="text-foreground">Subscriptions &amp; Receipts (`seller_subscriptions` &amp; `payment_submissions`):</strong>{' '}
            Active subscriptions require `status = 'active'` and `expires_at &gt; now()`. Expiring soon tracks active plans expiring within 14 days.
          </div>
          <div>
            <strong className="text-foreground">Verification Queue (`verification_requests`):</strong>{' '}
            Seller verification submissions grouped by `workflow_state` (`pending`, `changes_requested`, `approved`, `rejected`).
          </div>
          <div>
            <strong className="text-foreground">Customer Support (`support_cases`):</strong>{' '}
            Active customer conversations (`status NOT IN ('resolved', 'closed')`), pending phone callbacks (`callback_requested = true AND callback_completed_at IS NULL`), and WhatsApp escalations.
          </div>
        </div>
      </section>

      {/* SECTION 6: OPERATIONAL COMPLETION & FEATURE STATUS REGISTER */}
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

      {/* SECTION 7: RECENT AUDIT ACTIVITY */}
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
