import { useState } from 'react';
import { Link } from '@tanstack/react-router';
import {
  BarChart3,
  Calendar,
  CreditCard,
  Eye,
  Info,
  Lock,
  MessageCircle,
  MousePointerClick,
  Search,
  ShoppingCart,
  Store,
  TrendingUp,
  Users,
} from 'lucide-react';
import { useSellerAnalytics } from '@/components/ShowroomVisitorsControl';
import { Button } from '@/components/ui/button';

export function SellerAnalyticsDashboard({
  sellerId,
  mode,
  storeSlug,
}: {
  sellerId: string;
  mode: 'product' | 'service' | string;
  storeSlug?: string | null;
}) {
  const [period, setPeriod] = useState<'current_month' | 'previous_month' | 'rolling_days'>('current_month');
  const { data, isLoading, error } = useSellerAnalytics(sellerId, period, true);

  const m = data?.metrics;
  const prev = data?.previous_month_summary;
  const sub = data?.subscription;
  const isProductMode = mode !== 'service';

  return (
    <section aria-label="Business Performance Analytics" className="space-y-6">
      {/* Header + Period Selector */}
      <div className="flex flex-col gap-3 rounded-2xl border bg-card p-5 shadow-2xs sm:flex-row sm:items-center sm:justify-between">
        <div>
          <div className="flex items-center gap-2">
            <BarChart3 className="size-5 text-primary" />
            <h2 className="font-display text-xl font-extrabold">Business Performance</h2>
          </div>
          <div className="mt-1 flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
            <span className="inline-flex items-center gap-1.5">
              <Calendar className="size-3.5 text-primary" />
              <span>
                Reporting Period: <strong className="text-foreground">{data?.period_label ?? 'Current Month'}</strong>
              </span>
            </span>
            {data?.period_start && data?.period_end && (
              <span>
                ({data.period_start} to {data.period_end})
              </span>
            )}
            <span
              className={`rounded-full px-2 py-0.5 text-[11px] font-semibold ${
                period === 'current_month'
                  ? 'bg-primary/10 text-primary'
                  : 'bg-secondary text-muted-foreground'
              }`}
            >
              {period === 'current_month'
                ? 'Month-to-date (In progress)'
                : period === 'previous_month'
                  ? 'Completed Full Calendar Month'
                  : 'Rolling 30-Day Window'}
            </span>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-1.5 rounded-xl border bg-muted/40 p-1">
          <button
            type="button"
            onClick={() => setPeriod('current_month')}
            className={`rounded-lg px-3 py-1.5 text-xs font-semibold transition ${
              period === 'current_month'
                ? 'bg-card text-foreground shadow-xs'
                : 'text-muted-foreground hover:text-foreground'
            }`}
          >
            Current Month (MTD)
          </button>
          <button
            type="button"
            onClick={() => setPeriod('previous_month')}
            className={`rounded-lg px-3 py-1.5 text-xs font-semibold transition ${
              period === 'previous_month'
                ? 'bg-card text-foreground shadow-xs'
                : 'text-muted-foreground hover:text-foreground'
            }`}
          >
            Previous Month
          </button>
          <button
            type="button"
            onClick={() => setPeriod('rolling_days')}
            className={`rounded-lg px-3 py-1.5 text-xs font-semibold transition ${
              period === 'rolling_days'
                ? 'bg-card text-foreground shadow-xs'
                : 'text-muted-foreground hover:text-foreground'
            }`}
          >
            Last 30 Days
          </button>
        </div>
      </div>

      {isLoading && (
        <div className="grid gap-3 sm:grid-cols-2 md:grid-cols-4">
          {Array.from({ length: 4 }).map((_, i) => (
            <div key={i} className="h-28 animate-pulse rounded-xl border bg-card" />
          ))}
        </div>
      )}

      {error && (
        <p role="alert" className="rounded-xl border border-destructive/30 bg-destructive/10 p-4 text-sm text-destructive">
          Could not load business performance metrics: {(error as Error).message}
        </p>
      )}

      {data && m && (
        <>
          {/* Primary KPI Grid */}
          <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
            <div className="rounded-xl border bg-card p-4 shadow-2xs">
              <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
                <span>Showroom Visitors</span>
                <Users className="size-4 text-primary" />
              </div>
              <p className="mt-2 font-display text-3xl font-extrabold">{m.showroom_views}</p>
              <p className="mt-1 text-xs text-muted-foreground">
                {m.showroom_unique_sessions} distinct visitor session{m.showroom_unique_sessions === 1 ? '' : 's'}
              </p>
            </div>

            <div className="rounded-xl border bg-card p-4 shadow-2xs">
              <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
                <span>{isProductMode ? 'Product Clicks' : 'Service Clicks'}</span>
                <MousePointerClick className="size-4 text-primary" />
              </div>
              <p className="mt-2 font-display text-3xl font-extrabold">
                {isProductMode ? m.product_card_clicks : m.service_card_clicks}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">
                Includes {isProductMode ? m.product_search_clicks : m.service_search_clicks} search result click{(isProductMode ? m.product_search_clicks : m.service_search_clicks) === 1 ? '' : 's'}
              </p>
            </div>

            <div className="rounded-xl border bg-card p-4 shadow-2xs">
              <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
                <span>{isProductMode ? 'Product Views' : 'Service Views'}</span>
                <Eye className="size-4 text-primary" />
              </div>
              <p className="mt-2 font-display text-3xl font-extrabold">
                {isProductMode ? m.product_views : m.service_views}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">
                Full detail page opens (non-owner)
              </p>
            </div>

            <div className="rounded-xl border bg-card p-4 shadow-2xs">
              <div className="flex items-center justify-between text-xs font-semibold text-muted-foreground">
                <span>{isProductMode ? 'Product & Showroom Inquiries' : 'Service & Profile Inquiries'}</span>
                <MessageCircle className="size-4 text-emerald-600" />
              </div>
              <p className="mt-2 font-display text-3xl font-extrabold text-emerald-600">
                {m.total_whatsapp_inquiries}
              </p>
              <p className="mt-1 text-xs text-muted-foreground">
                {m.product_whatsapp_inquiries + m.service_whatsapp_inquiries} item · {m.showroom_whatsapp_inquiries} showroom · {m.cart_inquiries} cart
              </p>
            </div>
          </div>

          {/* Transparent Period Comparison: Month-to-Date vs Full Previous Calendar Month */}
          {prev && (
            <div className="rounded-xl border bg-card p-4 shadow-2xs">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div>
                  <h3 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                    Monthly Comparison Context
                  </h3>
                  <p className="mt-0.5 text-xs text-muted-foreground">
                    {period === 'current_month'
                      ? `Comparing current month-to-date (${data.period_label}, in progress) against the full previous calendar month (${prev.period_label}).`
                      : `Completed calendar month (${prev.period_label}) baseline summary.`}
                  </p>
                </div>
                <span className="rounded-full border bg-secondary/60 px-2.5 py-0.5 text-[11px] font-medium text-muted-foreground">
                  {prev.period_label}: {prev.period_start} – {prev.period_end} (Full month)
                </span>
              </div>
              <div className="mt-3 grid grid-cols-2 gap-3 border-t pt-3 text-xs sm:grid-cols-4">
                <div>
                  <span className="text-muted-foreground">Prev. Month Visitors:</span>{' '}
                  <strong className="font-display text-sm">{prev.showroom_views}</strong>{' '}
                  <span className="text-[11px] text-muted-foreground">({prev.showroom_unique_sessions} sessions)</span>
                </div>
                <div>
                  <span className="text-muted-foreground">Prev. Month Clicks:</span>{' '}
                  <strong className="font-display text-sm">
                    {isProductMode ? prev.product_card_clicks : prev.service_card_clicks}
                  </strong>
                </div>
                <div>
                  <span className="text-muted-foreground">Prev. Month Views:</span>{' '}
                  <strong className="font-display text-sm">
                    {isProductMode ? prev.product_views : prev.service_views}
                  </strong>
                </div>
                <div>
                  <span className="text-muted-foreground">Prev. Month Inquiries:</span>{' '}
                  <strong className="font-display text-sm text-emerald-600">
                    {prev.total_whatsapp_inquiries}
                  </strong>
                </div>
              </div>
            </div>
          )}

          {/* Detailed Channel Breakdown */}
          <div className="grid gap-4 md:grid-cols-3">
            <div className="rounded-xl border bg-card p-4">
              <div className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-muted-foreground">
                <Search className="size-3.5 text-primary" />
                <span>Search Discovery</span>
              </div>
              <p className="mt-2 font-display text-xl font-extrabold">{m.total_search_clicks}</p>
              <p className="mt-0.5 text-xs text-muted-foreground">
                Times buyers selected your business or items directly from search results.
              </p>
            </div>

            <div className="rounded-xl border bg-card p-4">
              <div className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-muted-foreground">
                <Store className="size-3.5 text-primary" />
                <span>Direct Showroom Inquiries</span>
              </div>
              <p className="mt-2 font-display text-xl font-extrabold">{m.showroom_whatsapp_inquiries}</p>
              <p className="mt-0.5 text-xs text-muted-foreground">
                Buyers who clicked "Message on WhatsApp" on your showroom header.
              </p>
            </div>

            <div className="rounded-xl border bg-card p-4">
              <div className="flex items-center gap-2 text-xs font-bold uppercase tracking-wider text-muted-foreground">
                <ShoppingCart className="size-3.5 text-primary" />
                <span>Cart Checkout Inquiries</span>
              </div>
              <p className="mt-2 font-display text-xl font-extrabold">{m.cart_inquiries}</p>
              <p className="mt-0.5 text-xs text-muted-foreground">
                Multi-item WhatsApp checkout orders initiated from buyer carts.
              </p>
            </div>
          </div>

          {/* Subscription Plan & Entitlements vs Actual Marketplace Performance */}
          <div className="rounded-xl border bg-card p-5 shadow-2xs">
            <div className="flex flex-wrap items-start justify-between gap-3">
              <div>
                <div className="flex items-center gap-2">
                  <CreditCard className="size-4 text-primary" />
                  <h3 className="font-display text-base font-bold">
                    Subscription Plan &amp; Entitlements vs Marketplace Performance
                  </h3>
                </div>
                <p className="mt-1 text-xs text-muted-foreground">
                  Your subscription plan determines your publication capacity and active showroom visibility. Actual views, clicks, and WhatsApp inquiries reflect organic buyer interest in your catalogue.
                </p>
              </div>
              <Button asChild variant="outline" size="sm">
                <Link to="/subscription">Manage Subscription</Link>
              </Button>
            </div>

            <div className="mt-4 grid gap-3 sm:grid-cols-3">
              <div className="rounded-lg border bg-muted/25 p-3 text-xs">
                <span className="font-semibold text-muted-foreground">Active Subscription Plan</span>
                <p className="mt-1 font-display text-base font-extrabold text-foreground">
                  {sub ? sub.plan_name : 'No active subscription'}
                </p>
                <p className="mt-0.5 text-[11px] text-muted-foreground">
                  {sub
                    ? `Active until ${new Date(sub.expires_at).toLocaleDateString()}`
                    : 'Activate a plan to publish listings in public feeds and search.'}
                </p>
              </div>

              <div className="rounded-lg border bg-muted/25 p-3 text-xs">
                <span className="font-semibold text-muted-foreground">Plan Publication Entitlements</span>
                <p className="mt-1 font-display text-base font-extrabold text-foreground">
                  {sub?.entitlements
                    ? isProductMode
                      ? `${sub.entitlements.max_published_listings ?? '—'} Published Products`
                      : `${sub.entitlements.max_published_services ?? '—'} Published Services`
                    : '—'}
                </p>
                <p className="mt-0.5 text-[11px] text-muted-foreground">
                  {sub?.entitlements
                    ? isProductMode
                      ? `Up to ${sub.entitlements.max_photos_per_listing ?? 8} photos per product`
                      : `Up to ${sub.entitlements.max_media_per_service ?? 8} media items per service`
                    : 'Enforced automatically by database triggers'}
                </p>
              </div>

              <div className="rounded-lg border bg-muted/25 p-3 text-xs">
                <span className="font-semibold text-muted-foreground">Observed Engagement ({data.period_label})</span>
                <p className="mt-1 font-display text-base font-extrabold text-foreground">
                  {m.total_views} views · {m.total_card_clicks} clicks · {m.total_whatsapp_inquiries} inquiries
                </p>
                <p className="mt-0.5 text-[11px] text-muted-foreground">
                  Driven by accurate titles, clear photos, competitive pricing, and location relevance.
                </p>
              </div>
            </div>
          </div>

          {/* Top Products / Services Performance Table */}
          {isProductMode ? (
            <div className="rounded-xl border bg-card p-5 shadow-2xs">
              <div className="mb-4 flex items-center justify-between gap-2">
                <div>
                  <h3 className="font-display text-base font-bold">Product Performance Breakdown</h3>
                  <p className="text-xs text-muted-foreground">
                    Product clicks (feed/search/category/showroom selections) and product detail views are tracked separately.
                  </p>
                </div>
                {storeSlug && (
                  <Button asChild variant="outline" size="sm">
                    <Link to="/s/$slug" params={{ slug: storeSlug }}>
                      View Showroom
                    </Link>
                  </Button>
                )}
              </div>

              {data.top_products.length > 0 ? (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-sm">
                    <thead>
                      <tr className="border-b text-xs uppercase tracking-wider text-muted-foreground">
                        <th className="pb-2.5 pr-4">Product</th>
                        <th className="pb-2.5 px-2">Status</th>
                        <th className="pb-2.5 px-2 text-right">Product Clicks</th>
                        <th className="pb-2.5 px-2 text-right">Product Views</th>
                        <th className="pb-2.5 px-2 text-right">Search Clicks</th>
                        <th className="pb-2.5 pl-2 text-right">Product Inquiries</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {data.top_products.map((p) => (
                        <tr key={p.id} className="hover:bg-muted/30">
                          <td className="py-3 pr-4 font-semibold">
                            <Link to="/p/$slug" params={{ slug: p.slug }} className="hover:text-primary hover:underline">
                              {p.title}
                            </Link>
                          </td>
                          <td className="py-3 px-2">
                            <span className="rounded-full bg-secondary px-2 py-0.5 text-[10px] font-semibold uppercase">
                              {p.status ?? 'published'}
                            </span>
                          </td>
                          <td className="py-3 px-2 text-right font-display font-bold">{p.card_clicks}</td>
                          <td className="py-3 px-2 text-right font-display font-bold">{p.views}</td>
                          <td className="py-3 px-2 text-right text-muted-foreground">{p.search_clicks}</td>
                          <td className="py-3 pl-2 text-right font-display font-bold text-emerald-600">
                            {p.whatsapp_inquiries}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ) : (
                <p className="py-8 text-center text-sm text-muted-foreground">
                  No products found in your catalogue yet.
                </p>
              )}
            </div>
          ) : (
            <div className="rounded-xl border bg-card p-5 shadow-2xs">
              <div className="mb-4 flex items-center justify-between gap-2">
                <div>
                  <h3 className="font-display text-base font-bold">Service Performance Breakdown</h3>
                  <p className="text-xs text-muted-foreground">
                    Service clicks, service detail views, and WhatsApp inquiries across your portfolio.
                  </p>
                </div>
                {storeSlug && (
                  <Button asChild variant="outline" size="sm">
                    <Link to="/s/$slug" params={{ slug: storeSlug }}>
                      View Profile
                    </Link>
                  </Button>
                )}
              </div>

              {data.top_services.length > 0 ? (
                <div className="overflow-x-auto">
                  <table className="w-full text-left text-sm">
                    <thead>
                      <tr className="border-b text-xs uppercase tracking-wider text-muted-foreground">
                        <th className="pb-2.5 pr-4">Service</th>
                        <th className="pb-2.5 px-2">Status</th>
                        <th className="pb-2.5 px-2 text-right">Service Clicks</th>
                        <th className="pb-2.5 px-2 text-right">Service Views</th>
                        <th className="pb-2.5 px-2 text-right">Search Clicks</th>
                        <th className="pb-2.5 pl-2 text-right">Service Inquiries</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y">
                      {data.top_services.map((s) => (
                        <tr key={s.id} className="hover:bg-muted/30">
                          <td className="py-3 pr-4 font-semibold">
                            <Link to="/service/$slug" params={{ slug: s.slug }} className="hover:text-primary hover:underline">
                              {s.title}
                            </Link>
                          </td>
                          <td className="py-3 px-2">
                            <span className="rounded-full bg-secondary px-2 py-0.5 text-[10px] font-semibold uppercase">
                              {s.status ?? 'published'}
                            </span>
                          </td>
                          <td className="py-3 px-2 text-right font-display font-bold">{s.card_clicks}</td>
                          <td className="py-3 px-2 text-right font-display font-bold">{s.views}</td>
                          <td className="py-3 px-2 text-right text-muted-foreground">{s.search_clicks}</td>
                          <td className="py-3 pl-2 text-right font-display font-bold text-emerald-600">
                            {s.whatsapp_inquiries}
                          </td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ) : (
                <p className="py-8 text-center text-sm text-muted-foreground">
                  No services found in your portfolio yet.
                </p>
              )}
            </div>
          )}

          {/* Daily Trend Table */}
          {data.daily_trend.length > 0 && (
            <div className="rounded-xl border bg-card p-5 shadow-2xs">
              <h3 className="mb-3 flex items-center gap-2 font-display text-base font-bold">
                <TrendingUp className="size-4 text-primary" />
                <span>Daily Engagement Log ({data.period_label})</span>
              </h3>
              <div className="max-h-64 overflow-y-auto">
                <table className="w-full text-left text-xs">
                  <thead>
                    <tr className="border-b text-muted-foreground">
                      <th className="pb-2">Date</th>
                      <th className="pb-2 text-right">Showroom Visits</th>
                      <th className="pb-2 text-right">Card Clicks</th>
                      <th className="pb-2 text-right">Total Views</th>
                      <th className="pb-2 text-right">Inquiries</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y">
                    {data.daily_trend
                      .slice()
                      .reverse()
                      .map((d) => (
                        <tr key={d.day} className="hover:bg-muted/20">
                          <td className="py-2 font-medium">{d.day}</td>
                          <td className="py-2 text-right">{d.showroom_visits ?? d.showroom_views ?? 0}</td>
                          <td className="py-2 text-right">{d.card_clicks}</td>
                          <td className="py-2 text-right">{d.views}</td>
                          <td className="py-2 text-right font-semibold text-emerald-600">{d.inquiries}</td>
                        </tr>
                      ))}
                  </tbody>
                </table>
              </div>
            </div>
          )}

          {/* Official Metric Definitions Card */}
          <div className="rounded-xl border bg-muted/20 p-4 text-xs space-y-2">
            <div className="flex items-center gap-1.5 font-bold text-foreground">
              <Info className="size-4 text-primary" />
              <span>Metric Definitions &amp; Counting Rules</span>
            </div>
            <div className="grid gap-2 text-muted-foreground sm:grid-cols-2">
              <p>
                <strong className="text-foreground">Showroom Visitors:</strong> Non-owner visits to your public showroom page (`/s/slug`), plus distinct anonymous browsing sessions.
              </p>
              <p>
                <strong className="text-foreground">Product / Service Clicks:</strong> Buyer clicks on your item cards across the home feed, search results, category feeds, and showroom grid.
              </p>
              <p>
                <strong className="text-foreground">Product / Service Views:</strong> Non-owner opens of your full item detail pages (`/p/slug` or `/service/slug`).
              </p>
              <p>
                <strong className="text-foreground">Product &amp; Showroom Inquiries:</strong> Buyer clicks on "Enquire on WhatsApp", "Message on WhatsApp", or seller-grouped cart checkout buttons.
              </p>
            </div>
          </div>

          <div className="flex items-center gap-2 rounded-xl border bg-muted/30 p-3.5 text-xs text-muted-foreground">
            <Lock className="size-4 shrink-0 text-primary" />
            <span>
              Your business performance analytics are strictly private to your account. Competing sellers and public visitors can never see your visitor or click numbers.
            </span>
          </div>
        </>
      )}
    </section>
  );
}
