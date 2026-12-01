import { createServerFn } from "@tanstack/react-start";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";

export interface CommandCenterTelemetryPayload {
  time_window_days: number;
  overview: {
    total_listings: number;
    published_listings: number;
    draft_listings: number;
    total_services: number;
    published_services: number;
    draft_services: number;
    total_storefronts: number;
    active_storefronts?: number;
    total_sellers?: number;
    active_sellers: number;
    product_sellers?: number;
    service_providers?: number;
    verified_sellers: number;
    catalogue_families: number;
    active_subscriptions?: number;
    pending_receipts?: number;
    pending_verifications?: number;
    open_support_cases?: number;
    callback_requests_pending?: number;
  };
  commercial_operations?: {
    active_subscriptions: number;
    expiring_soon_subscriptions: number;
    expired_subscriptions?: number;
    pending_payment_submissions?: number;
    active_product_subscriptions: number;
    active_service_subscriptions: number;
    subscriptions_by_plan: Array<{
      plan_code: string;
      plan_name: string;
      target_mode: string | null;
      active_count: number;
    }>;
    pending_verifications: number;
    approved_verifications?: number;
    rejected_verifications?: number;
    open_support_cases: number;
    new_support_cases: number;
    in_progress_support_cases?: number;
    callback_support_cases: number;
    completed_callbacks?: number;
    whatsapp_escalated_cases?: number;
    resolved_support_cases: number;
    published_faqs: number;
    published_guides: number;
  };
  search: {
    total_searches: number;
    zero_result_searches: number;
    zero_result_rate_pct: number;
    avg_duration_ms: number;
    avg_results_count?: number;
    unique_queries: number;
  };
  top_queries: Array<{
    query_raw: string;
    query_normalized: string;
    query_count: number;
    avg_results: number;
  }>;
  zero_result_queries: Array<{
    query_raw: string;
    query_normalized: string;
    query_count: number;
    last_seen: string;
  }>;
  daily_search_trend?: Array<{
    day: string;
    searches: number;
    zero_results: number;
  }>;
  events: {
    product_views: number;
    product_card_clicks?: number;
    product_search_clicks?: number;
    service_views: number;
    service_card_clicks?: number;
    service_search_clicks?: number;
    showroom_views: number;
    showroom_unique_sessions?: number;
    search_clicks: number;
    card_clicks: number;
    whatsapp_inquiries: number;
    cart_inquiries: number;
    total_events: number;
  };
  seo_outbox: Record<string, number>;
}

export interface SellerAnalyticsPayload {
  seller_id: string;
  store_name: string;
  store_slug: string;
  mode: string;
  status: string;
  is_verified: boolean;
  store_created_at: string | null;
  period_mode: "current_month" | "previous_month" | "rolling_days" | string;
  period_key?: "current_month" | "previous_month" | "rolling_days" | string;
  period_label: string;
  is_partial_period?: boolean;
  period_start: string;
  period_end: string;
  time_window_days: number;
  metrics: {
    product_views: number;
    product_card_clicks: number;
    product_search_clicks: number;
    product_whatsapp_inquiries: number;
    service_views: number;
    service_card_clicks: number;
    service_search_clicks: number;
    service_whatsapp_inquiries: number;
    showroom_views: number;
    showroom_unique_sessions: number;
    prev_month_showroom_views?: number;
    prev_month_unique_sessions?: number;
    showroom_whatsapp_inquiries: number;
    cart_inquiries: number;
    total_views: number;
    total_card_clicks: number;
    total_search_clicks: number;
    total_whatsapp_inquiries: number;
    total_engagement_events: number;
  };
  previous_month_summary?: {
    period_label: string;
    period_start: string;
    period_end: string;
    showroom_views: number;
    showroom_unique_sessions: number;
    product_card_clicks: number;
    product_views: number;
    service_card_clicks: number;
    service_views: number;
    total_card_clicks: number;
    total_views: number;
    total_whatsapp_inquiries: number;
    cart_inquiries: number;
  } | null;
  subscription?: {
    plan_id: string;
    plan_code: string;
    plan_name: string;
    target_mode: string;
    status: string;
    starts_at: string;
    expires_at: string;
    entitlements: Record<string, number>;
  } | null;
  product_metrics_by_id: Record<
    string,
    {
      views: number;
      card_clicks: number;
      search_clicks: number;
      whatsapp_inquiries: number;
    }
  >;
  top_products: Array<{
    id: string;
    title: string;
    slug: string;
    status?: string;
    views: number;
    card_clicks: number;
    search_clicks: number;
    whatsapp_inquiries: number;
  }>;
  top_services: Array<{
    id: string;
    title: string;
    slug: string;
    status?: string;
    views: number;
    card_clicks: number;
    search_clicks: number;
    whatsapp_inquiries: number;
  }>;
  daily_trend: Array<{
    day: string;
    views: number;
    showroom_visits?: number;
    showroom_views?: number;
    card_clicks: number;
    search_clicks: number;
    inquiries: number;
  }>;
}

/**
 * Administrative Command Center telemetry aggregation.
 * Strictly gated by ADMIN_REQUIRED in database function.
 */
export const getCommandCenterTelemetryFn = createServerFn({ method: "GET" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i?: { days?: number }) => i ?? {})
  .handler(async ({ context, data }): Promise<CommandCenterTelemetryPayload> => {
    const { data: res, error } = await (context.supabase as any).rpc("get_command_center_telemetry", {
      p_days: data?.days ?? 30,
    });
    if (error) {
      throw new Error(error.message);
    }
    return res as CommandCenterTelemetryPayload;
  });

/**
 * Seller-scoped performance analytics aggregation.
 * Strictly gated by owns_seller() OR is_admin() in database function.
 */
export const getSellerAnalyticsFn = createServerFn({ method: "GET" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { sellerId: string; days?: number; period?: string; start?: string; end?: string }) => i)
  .handler(async ({ context, data }): Promise<SellerAnalyticsPayload> => {
    const legacyPeriod = data?.period === "current_month" || data?.period === "previous_month";
    const { data: res, error } = legacyPeriod
      ? await (context.supabase as any).rpc("get_seller_analytics", { p_seller_id: data.sellerId, p_days: data?.days ?? 30, p_period: data.period })
      : await (context.supabase as any).rpc("get_seller_analytics_range", { p_seller_id: data.sellerId, p_period: data?.period ?? "last_30_days", p_start: data?.start ?? null, p_end: data?.end ?? new Date().toISOString() });
    if (error) {
      throw new Error(error.message);
    }
    return res as SellerAnalyticsPayload;
  });
