import { useState } from 'react';
import { Link } from '@tanstack/react-router';
import { useQuery } from '@tanstack/react-query';
import {
  BarChart3,
  Calendar,
  Eye,
  Lock,
  MessageCircle,
  MousePointerClick,
  TrendingUp,
  Users,
} from 'lucide-react';
import { Button } from '@/components/ui/button';
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetHeader,
  SheetTitle,
  SheetTrigger,
} from '@/components/ui/sheet';
import { getSellerAnalyticsFn, type SellerAnalyticsPayload } from '@/lib/analytics.functions';

export function useSellerAnalytics(
  sellerId: string | undefined,
  period: 'current_month' | 'previous_month' | 'rolling_days' = 'current_month',
  enabled = true
) {
  return useQuery({
    queryKey: ['seller-analytics', sellerId, period],
    enabled: Boolean(sellerId) && enabled,
    queryFn: () =>
      getSellerAnalyticsFn({
        data: {
          sellerId: sellerId!,
          period,
          days: 30,
        },
      }),
    staleTime: 30_000,
  });
}

/**
 * Owner-only Showroom Visitors Control & Monthly Analytics Sheet.
 * Replaces the retired public follower counter.
 * Strictly hidden from public visitors and competing sellers.
 */
export function ShowroomVisitorsControl({
  sellerId,
  isOwner,
}: {
  sellerId: string;
  isOwner: boolean;
}) {
  const [period, setPeriod] = useState<'current_month' | 'previous_month'>('current_month');
  const currentMonthQuery = useSellerAnalytics(sellerId, 'current_month', isOwner);
  const previousMonthQuery = useSellerAnalytics(
    sellerId,
    'previous_month',
    isOwner && period === 'previous_month'
  );

  if (!isOwner) return null;

  const activeData: SellerAnalyticsPayload | undefined =
    period === 'current_month' ? currentMonthQuery.data : previousMonthQuery.data;

  const currentMonthVisits = currentMonthQuery.data?.metrics.showroom_views ?? 0;
  const showroomVisits = activeData?.metrics.showroom_views ?? 0;
  const uniqueSessions = activeData?.metrics.showroom_unique_sessions ?? 0;
  const showroomInquiries = activeData?.metrics.showroom_whatsapp_inquiries ?? 0;
  const totalCardClicks = activeData?.metrics.total_card_clicks ?? 0;
  const totalDetailViews =
    (activeData?.metrics.product_views ?? 0) + (activeData?.metrics.service_views ?? 0);
  const totalInquiries =
    (activeData?.metrics.total_whatsapp_inquiries ?? 0) + (activeData?.metrics.cart_inquiries ?? 0);

  return (
    <div className="mt-4 flex flex-wrap items-center gap-3">
      <Sheet>
        <SheetTrigger asChild>
          <Button
            type="button"
            variant="secondary"
            size="sm"
            className="gap-2 rounded-full border border-primary/20 bg-primary/10 px-3.5 font-semibold text-primary hover:bg-primary/15"
          >
            <span>Visitors</span>
            <Users className="size-4" />
            <span className="font-display font-extrabold">{currentMonthVisits}</span>
          </Button>
        </SheetTrigger>
        <SheetContent side="right" className="w-full overflow-y-auto sm:max-w-md">
          <SheetHeader className="text-left">
            <SheetTitle className="flex items-center gap-2 font-display text-lg font-extrabold">
              <Users className="size-5 text-primary" />
              <span>Showroom Visitors &amp; Performance</span>
            </SheetTitle>
            <SheetDescription className="text-xs">
              Private monthly showroom traffic and buyer engagement summary. Resets automatically at the start of each calendar month.
            </SheetDescription>
          </SheetHeader>

          <div className="mt-5 space-y-5">
            {/* Calendar Month Switcher */}
            <div className="flex items-center justify-between gap-2 rounded-xl border bg-muted/40 p-1">
              <button
                type="button"
                onClick={() => setPeriod('current_month')}
                className={`flex-1 rounded-lg px-3 py-1.5 text-xs font-semibold transition ${
                  period === 'current_month'
                    ? 'bg-card text-foreground shadow-xs'
                    : 'text-muted-foreground hover:text-foreground'
                }`}
              >
                Current Month
              </button>
              <button
                type="button"
                onClick={() => setPeriod('previous_month')}
                className={`flex-1 rounded-lg px-3 py-1.5 text-xs font-semibold transition ${
                  period === 'previous_month'
                    ? 'bg-card text-foreground shadow-xs'
                    : 'text-muted-foreground hover:text-foreground'
                }`}
              >
                Previous Month
              </button>
            </div>

            {/* Active Period Label */}
            <div className="flex items-center justify-between rounded-lg border bg-card px-3 py-2 text-xs">
              <span className="flex items-center gap-1.5 font-medium text-muted-foreground">
                <Calendar className="size-3.5 text-primary" />
                <span>Reporting Period</span>
              </span>
              <span className="font-bold text-foreground">
                {activeData?.period_label ?? (period === 'current_month' ? 'Current Month' : 'Previous Month')}
              </span>
            </div>

            {/* Primary Visitor Metrics */}
            <div className="grid grid-cols-2 gap-3">
              <div className="rounded-xl border bg-card p-3.5 shadow-2xs">
                <div className="flex items-center gap-1.5 text-xs font-medium text-muted-foreground">
                  <Eye className="size-3.5 text-primary" />
                  <span>Showroom Visits</span>
                </div>
                <p className="mt-1.5 font-display text-2xl font-extrabold text-foreground">
                  {showroomVisits}
                </p>
                <p className="mt-0.5 text-[11px] text-muted-foreground">
                  Non-owner showroom views
                </p>
              </div>

              <div className="rounded-xl border bg-card p-3.5 shadow-2xs">
                <div className="flex items-center gap-1.5 text-xs font-medium text-muted-foreground">
                  <Users className="size-3.5 text-primary" />
                  <span>Visitor Sessions</span>
                </div>
                <p className="mt-1.5 font-display text-2xl font-extrabold text-foreground">
                  {uniqueSessions}
                </p>
                <p className="mt-0.5 text-[11px] text-muted-foreground">
                  Distinct browsing sessions
                </p>
              </div>
            </div>

            {/* Secondary Business Engagement Summary */}
            <div className="rounded-xl border bg-card p-4 space-y-3">
              <h3 className="text-xs font-bold uppercase tracking-wider text-muted-foreground">
                Monthly Catalog &amp; Inquiry Activity
              </h3>
              <div className="grid grid-cols-3 gap-2 text-center">
                <div className="rounded-lg bg-muted/40 p-2.5">
                  <div className="flex items-center justify-center gap-1 text-[11px] text-muted-foreground">
                    <MousePointerClick className="size-3 text-primary" />
                    <span>Card Clicks</span>
                  </div>
                  <p className="mt-1 font-display text-lg font-extrabold">{totalCardClicks}</p>
                </div>
                <div className="rounded-lg bg-muted/40 p-2.5">
                  <div className="flex items-center justify-center gap-1 text-[11px] text-muted-foreground">
                    <Eye className="size-3 text-primary" />
                    <span>Item Views</span>
                  </div>
                  <p className="mt-1 font-display text-lg font-extrabold">{totalDetailViews}</p>
                </div>
                <div className="rounded-lg bg-muted/40 p-2.5">
                  <div className="flex items-center justify-center gap-1 text-[11px] text-muted-foreground">
                    <MessageCircle className="size-3 text-emerald-600" />
                    <span>Inquiries</span>
                  </div>
                  <p className="mt-1 font-display text-lg font-extrabold">{totalInquiries}</p>
                </div>
              </div>
              <div className="flex items-center justify-between border-t pt-2.5 text-xs text-muted-foreground">
                <span>Direct Showroom WhatsApp Clicks</span>
                <span className="font-bold text-foreground">{showroomInquiries}</span>
              </div>
            </div>

            {/* Recent Daily Activity */}
            {activeData?.daily_trend && activeData.daily_trend.length > 0 && (
              <div className="rounded-xl border bg-card p-4 space-y-2.5">
                <h3 className="flex items-center gap-1.5 text-xs font-bold uppercase tracking-wider text-muted-foreground">
                  <TrendingUp className="size-3.5 text-primary" />
                  <span>Daily Activity Breakdown</span>
                </h3>
                <div className="max-h-48 overflow-y-auto divide-y text-xs">
                  {activeData.daily_trend
                    .slice()
                    .reverse()
                    .filter(
                      (d) =>
                        d.views > 0 ||
                        (d.showroom_visits ?? d.showroom_views ?? 0) > 0 ||
                        d.card_clicks > 0 ||
                        d.inquiries > 0
                    )
                    .slice(0, 10)
                    .map((d) => (
                      <div key={d.day} className="flex items-center justify-between py-2">
                        <span className="font-medium text-muted-foreground">{d.day}</span>
                        <div className="flex items-center gap-3">
                          <span>{d.showroom_visits ?? d.showroom_views ?? 0} visits</span>
                          <span>{d.card_clicks} clicks</span>
                          <span className="font-semibold text-emerald-600">{d.inquiries} inquiries</span>
                        </div>
                      </div>
                    ))}
                  {activeData.daily_trend.every(
                    (d) =>
                      d.views === 0 &&
                      (d.showroom_visits ?? d.showroom_views ?? 0) === 0 &&
                      d.card_clicks === 0 &&
                      d.inquiries === 0
                  ) && (
                    <p className="py-4 text-center text-muted-foreground">
                      No recorded visitor events yet for this period.
                    </p>
                  )}
                </div>
              </div>
            )}

            {/* Privacy Assurance */}
            <div className="flex items-start gap-2 rounded-lg border bg-muted/30 p-3 text-[11px] text-muted-foreground">
              <Lock className="mt-0.5 size-3.5 shrink-0 text-primary" />
              <span>
                Only you can see this visitor count and performance breakdown. Your own visits while signed in are automatically excluded.
              </span>
            </div>

            <Button asChild className="w-full gap-2">
              <Link to="/sell" search={{ tab: 'analytics' } as any}>
                <BarChart3 className="size-4" />
                <span>Open Full Business Performance</span>
              </Link>
            </Button>
          </div>
        </SheetContent>
      </Sheet>
      <span className="text-xs text-muted-foreground">
        Current month visitors (private to you)
      </span>
    </div>
  );
}
