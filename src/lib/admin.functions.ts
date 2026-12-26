import { createServerFn } from "@tanstack/react-start";
import { requireSupabaseAuth } from "@/integrations/supabase/auth-middleware";

export interface AdminAccountV2Item {
  user_id: string;
  email: string | null;
  full_name: string | null;
  display_name: string | null;
  phone_e164: string | null;
  phone?: string | null;
  is_admin: boolean;
  is_marketer?: boolean;
  role: 'product_seller' | 'service_provider' | 'marketer' | 'buyer' | 'admin';
  seller_id: string | null;
  seller_status: string | null;
  seller_mode: 'product' | 'service' | null;
  is_verified: boolean;
  storefront_slug: string | null;
  storefront_name: string | null;
  store_name?: string | null;
  store_slug?: string | null;
  storefront_city: string | null;
  storefront_state: string | null;
  active_subscription_id: string | null;
  plan_name: string | null;
  expires_at: string | null;
  subscription_expires_at?: string | null;
  subscription_status?: string | null;
  cancel_at_period_end: boolean;
  cancelled_at: string | null;
  created_at: string;
  total_count: number;
}

export interface AdminAccountDetailDossier {
  account: {
    id: string;
    email: string | null;
    full_name: string | null;
    phone_e164: string | null;
    is_admin: boolean;
    created_at: string;
    city: string | null;
    state: string | null;
    country_code: string | null;
  };
  seller: {
    id: string;
    mode: 'product' | 'service';
    status: string;
    is_verified: boolean;
    niche_id: string | null;
    niche_name: string | null;
    niche_slug: string | null;
    whatsapp_e164: string | null;
    plan_id?: string | null;
    keep_showroom_active?: boolean;
    keep_showroom_active_until?: string | null;
    keep_showroom_active_plan_id?: string | null;
    keep_showroom_active_plan_name?: string | null;
    keep_showroom_active_standard_price?: number | null;
    keep_showroom_active_standard_duration_days?: number | null;
    keep_showroom_active_reason?: string | null;
    keep_showroom_active_updated_at?: string | null;
  } | null;
  storefront: {
    id: string;
    slug: string;
    display_name: string;
    tagline: string | null;
    bio: string | null;
    city: string | null;
    state: string | null;
    country_code: string | null;
    avatar_path: string | null;
    cover_path: string | null;
  } | null;
  active_subscription: {
    id: string;
    plan_id: string;
    plan_name: string;
    status: string;
    starts_at: string;
    expires_at: string | null;
    cancel_at_period_end: boolean;
    cancelled_at: string | null;
  } | null;
  past_subscriptions: Array<{
    id: string;
    plan_name: string;
    status: string;
    starts_at: string;
    expires_at: string | null;
    cancelled_at: string | null;
  }>;
  pending_payments: Array<{
    id: string;
    amount: number;
    currency_code: string;
    status: string;
    created_at: string;
  }>;
  entitlements: Record<string, number | boolean>;
  refresh_policy: {
    effective_interval_hours: number;
    source_tier: 'admin_override' | 'plan_entitlement' | 'platform_default';
    override_hours: number | null;
    manual_enabled: boolean;
    last_updated_at: string | null;
    reason: string | null;
  } | null;
  listings_summary: {
    total: number;
    published: number;
    draft: number;
    suspended: number;
    mismatched_niche_count: number;
    missing_location_count: number;
  };
  listings: Array<{
    id: string;
    title: string;
    slug: string;
    status: string;
    category_id: string | null;
    category_name: string | null;
    category_slug: string | null;
    subcategory_id: string | null;
    subcategory_name: string | null;
    subcategory_slug: string | null;
    niche_id: string | null;
    is_niche_mismatch: boolean;
    city: string | null;
    state: string | null;
    country_code: string | null;
    published_at: string | null;
    last_discovery_refresh_at: string | null;
  }>;
  audit_trail: Array<{
    id: string;
    action: string;
    actor_id: string | null;
    actor_email: string | null;
    reason: string | null;
    created_at: string;
    metadata: any;
  }>;
}

export interface AdminDiscoveryOversightData {
  category_distribution: Array<{
    category_id: string;
    category_name: string;
    niche_name: string;
    niche_mode: string;
    product_count: number;
    service_count: number;
    total_active: number;
  }>;
  location_distribution: Array<{
    country_code: string;
    country_name: string;
    listing_count: number;
    service_count: number;
    storefront_count: number;
  }>;
  missing_locations: Array<{
    id: string;
    title: string;
    kind: 'product' | 'service';
    seller_name: string;
    missing_fields: string[];
  }>;
  taxonomy_mismatches: Array<{
    listing_id: string;
    listing_title: string;
    seller_name: string;
    seller_niche_name: string;
    category_niche_name: string;
  }>;
  refresh_monitoring: {
    total_schedules: number;
    active_schedules: number;
    paused_schedules: number;
    refreshes_last_24h: number;
    refreshes_last_7d: number;
  };
  subscription_summary: {
    total_active: number;
    scheduled_cancellations: number;
    expired_last_30d: number;
  };
  active_localities_count?: number;
  subcity_distribution?: Array<{
    country_code: string;
    state: string | null;
    city: string;
    locality: string | null;
    locality_id: string | null;
    listing_count: number;
    pinned_count: number;
    storefront_count: number;
  }>;
}

export const adminListAccountsV2Fn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator(
    (i: {
      role?: 'all' | 'product' | 'service' | 'marketer' | 'buyer' | 'admin';
      limit?: number;
      offset?: number;
      search?: string;
      q?: string;
    }) => i
  )
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const term = (data.search || data.q || "").trim();
    const { data: rows, error } = await (sb as any).rpc("admin_list_accounts_v2", {
      p_role: data.role || "all",
      p_limit: Math.min(100, Math.max(1, data.limit || 50)),
      p_offset: Math.max(0, data.offset || 0),
      p_q: term,
      p_search: term || null,
    });

    if (error) {
      console.error("admin_list_accounts_v2 error:", error);
      throw new Error(error.message);
    }

    return (rows || []) as AdminAccountV2Item[];
  });

export const adminGetAccountDetailFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { accountId: string }) => i)
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: dossier, error } = await (sb as any).rpc("admin_get_account_detail", {
      p_user_id: data.accountId,
      p_account_id: data.accountId,
    });

    if (error) {
      console.error("admin_get_account_detail error:", error);
      throw new Error(error.message);
    }

    return dossier as AdminAccountDetailDossier;
  });

export const adminUpdateAccountProfileFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator(
    (i: {
      accountId: string;
      fullName?: string | null;
      phoneE164?: string | null;
      city?: string | null;
      state?: string | null;
      countryCode?: string | null;
      storefrontName?: string | null;
      storefrontTagline?: string | null;
      storefrontBio?: string | null;
      isVerified?: boolean | null;
    }) => i
  )
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: res, error } = await (sb as any).rpc("admin_update_account_profile", {
      p_user_id: data.accountId,
      p_account_id: data.accountId,
      p_display_name: data.fullName ?? null,
      p_phone: data.phoneE164 ?? null,
      p_country_code: data.countryCode ?? null,
      p_city: data.city ?? null,
      p_state: data.state ?? null,
      p_store_display_name: data.storefrontName ?? null,
      p_store_tagline: data.storefrontTagline ?? null,
      p_store_bio: data.storefrontBio ?? null,
      p_is_verified: data.isVerified !== undefined ? data.isVerified : null,
      p_reason: "Admin profile update",
    });

    if (error) {
      console.error("admin_update_account_profile error:", error);
      throw new Error(error.message);
    }

    return res;
  });

export const adminSetSellerNicheFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { sellerId: string; nicheId: string }) => i)
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: res, error } = await (sb as any).rpc("admin_set_seller_niche", {
      p_seller_id: data.sellerId,
      p_niche_id: data.nicheId,
    });

    if (error) {
      console.error("admin_set_seller_niche error:", error);
      throw new Error(error.message);
    }

    return res;
  });

export const adminUpdateListingTaxonomyFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator(
    (i: {
      listingId: string;
      categoryId: string;
      subcategoryId?: string | null;
      reason?: string;
    }) => i
  )
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: res, error } = await (sb as any).rpc("admin_update_listing_taxonomy", {
      p_listing_id: data.listingId,
      p_category_id: data.categoryId,
      p_subcategory_id: data.subcategoryId || null,
      p_reason: data.reason || "Admin taxonomy correction",
    });

    if (error) {
      console.error("admin_update_listing_taxonomy error:", error);
      throw new Error(error.message);
    }

    return res;
  });

export const adminCancelSellerSubscriptionFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator(
    (i: {
      sellerId: string;
      subscriptionId?: string | null;
      mode: 'immediate' | 'period_end';
      reason?: string;
    }) => i
  )
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: res, error } = await (sb as any).rpc("admin_cancel_seller_subscription", {
      p_seller_id: data.sellerId,
      p_subscription_id: data.subscriptionId || null,
      p_mode: data.mode,
      p_reason: data.reason || "Admin subscription cancellation",
    });

    if (error) {
      console.error("admin_cancel_seller_subscription error:", error);
      throw new Error(error.message);
    }

    return res;
  });

export const adminSetSellerRefreshPolicyFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator(
    (i: {
      sellerId: string;
      overrideHours?: number | null;
      manualEnabled?: boolean | null;
      reason?: string;
    }) => i
  )
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: res, error } = await (sb as any).rpc("admin_set_seller_refresh_policy", {
      p_seller_id: data.sellerId,
      p_override_hours: data.overrideHours !== undefined ? data.overrideHours : null,
      p_manual_refresh_enabled: data.manualEnabled !== undefined ? data.manualEnabled : null,
      p_manual_enabled: data.manualEnabled !== undefined ? data.manualEnabled : null,
      p_reason: data.reason || "Admin discovery refresh policy update",
    });

    if (error) {
      console.error("admin_set_seller_refresh_policy error:", error);
      throw new Error(error.message);
    }

    return res;
  });

export const adminTriggerSellerRefreshFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator((i: { sellerId: string; reason?: string }) => i)
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: res, error } = await (sb as any).rpc("admin_trigger_seller_refresh", {
      p_seller_id: data.sellerId,
      p_reason: data.reason || "Admin manual listing refresh trigger",
    });

    if (error) {
      console.error("admin_trigger_seller_refresh error:", error);
      throw new Error(error.message);
    }

    return res;
  });

export const adminGetDiscoveryOversightFn = createServerFn({ method: "GET" })
  .middleware([requireSupabaseAuth])
  .handler(async ({ context }) => {
    const sb = context.supabase;
    const { data: oversight, error } = await (sb as any).rpc("admin_get_discovery_oversight");

    if (error) {
      console.error("admin_get_discovery_oversight error:", error);
      throw new Error(error.message);
    }

    return oversight as AdminDiscoveryOversightData;
  });

export const adminSetKeepShowroomActiveFn = createServerFn({ method: "POST" })
  .middleware([requireSupabaseAuth])
  .inputValidator(
    (i: {
      sellerId: string;
      enabled: boolean;
      planId?: string | null;
      until?: string | null;
      standardPrice?: number | null;
      standardDurationDays?: number | null;
      reason: string;
    }) => i
  )
  .handler(async ({ context, data }) => {
    const sb = context.supabase;
    const { data: res, error } = await (sb as any).rpc("admin_set_keep_showroom_active", {
      p_seller_id: data.sellerId,
      p_enabled: data.enabled,
      p_plan_id: data.planId ?? null,
      p_until: data.until ?? null,
      p_standard_price: data.standardPrice ?? null,
      p_standard_duration_days: data.standardDurationDays ?? null,
      p_reason: data.reason,
    });

    if (error) {
      console.error("admin_set_keep_showroom_active error:", error);
      throw new Error(error.message);
    }

    return res;
  });
