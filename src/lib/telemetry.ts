import { recordMarketplaceEventFn } from "@/lib/telemetry.functions";

const SESSION_STORAGE_KEY = "zitro_session_id";
const VIEW_CACHE_KEY = "zitro_view_cache";
const VIEW_DEDUPE_WINDOW_MS = 30 * 60 * 1000; // 30 minutes
const CLICK_DEBOUNCE_MS = 3000; // 3 seconds

// In-memory fallback if sessionStorage is inaccessible
let memorySessionId: string | null = null;
const memoryViewCache = new Map<string, number>();
const lastClickTimestamps = new Map<string, number>();

/**
 * Retrieve or generate a persistent anonymous session ID.
 * Stored in sessionStorage so it persists across page navigations in a session
 * but does not track visitors indefinitely across months.
 */
export function getSessionId(): string {
  if (typeof window === "undefined") {
    return "ssr_session_placeholder";
  }

  try {
    const existing = window.sessionStorage.getItem(SESSION_STORAGE_KEY);
    if (existing && existing.length >= 8 && existing.length <= 128) {
      return existing;
    }

    const newId = `zs_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 10)}`;
    window.sessionStorage.setItem(SESSION_STORAGE_KEY, newId);
    return newId;
  } catch {
    if (!memorySessionId) {
      memorySessionId = `zm_${Date.now().toString(36)}_${Math.random().toString(36).slice(2, 10)}`;
    }
    return memorySessionId;
  }
}

export const getTelemetrySessionId = getSessionId;

/**
 * Safe determination of referring context without leaking full private URLs.
 */
export function getReferrerSource(): string {
  if (typeof window === "undefined") return "direct";
  try {
    const ref = document.referrer;
    if (!ref) return "direct";
    const refUrl = new URL(ref);
    if (refUrl.origin !== window.location.origin) {
      return refUrl.hostname.slice(0, 50);
    }
    if (refUrl.pathname.startsWith("/search")) return "search";
    if (refUrl.pathname.startsWith("/c/")) return "category";
    if (refUrl.pathname.startsWith("/services")) return "services";
    if (refUrl.pathname === "/") return "feed";
    return refUrl.pathname.slice(0, 50);
  } catch {
    return "unknown";
  }
}

/**
 * Check if an entity view was already tracked in this session within the deduplication window.
 */
function isViewDeduplicated(entityType: string, entityId: string): boolean {
  const key = `${entityType}:${entityId}`;
  const now = Date.now();

  // Check memory cache
  const lastTime = memoryViewCache.get(key);
  if (lastTime && now - lastTime < VIEW_DEDUPE_WINDOW_MS) {
    return true;
  }

  // Check sessionStorage cache
  try {
    if (typeof window !== "undefined") {
      const stored = window.sessionStorage.getItem(VIEW_CACHE_KEY);
      if (stored) {
        const cache = JSON.parse(stored);
        if (cache[key] && now - cache[key] < VIEW_DEDUPE_WINDOW_MS) {
          memoryViewCache.set(key, cache[key]);
          return true;
        }
      }
    }
  } catch {
    // Ignore storage parse issues
  }

  return false;
}

/**
 * Record a successful client-side view in the deduplication cache.
 */
function markViewRecorded(entityType: string, entityId: string): void {
  const key = `${entityType}:${entityId}`;
  const now = Date.now();
  memoryViewCache.set(key, now);

  try {
    if (typeof window !== "undefined") {
      let cache: Record<string, number> = {};
      const stored = window.sessionStorage.getItem(VIEW_CACHE_KEY);
      if (stored) cache = JSON.parse(stored);
      cache[key] = now;
      window.sessionStorage.setItem(VIEW_CACHE_KEY, JSON.stringify(cache));
    }
  } catch {
    // Ignore storage write issues
  }
}

/**
 * Non-blocking dispatch of a marketplace telemetry event.
 * Never throws, never interrupts navigation or buyer flow.
 */
export function trackMarketplaceEvent(input: {
  eventType: "view" | "search_click" | "card_click" | "whatsapp_inquiry" | "telephone_inquiry";
  entityType: "product" | "service" | "showroom" | "cart";
  entityId?: string | null;
  sellerId?: string | null;
  searchEventId?: string | null;
  rankPosition?: number | null;
  sourceComponent?: string | null;
  referrerSource?: string | null;
  metadata?: Record<string, unknown>;
}): void {
  try {
    const sessionId = getSessionId();
    void recordMarketplaceEventFn({
      data: {
        eventType: input.eventType,
        entityType: input.entityType,
        entityId: input.entityId,
        sellerId: input.sellerId,
        searchEventId: input.searchEventId,
        rankPosition: input.rankPosition,
        sourceComponent: input.sourceComponent,
        referrerSource: input.referrerSource,
        sessionId,
        metadata: input.metadata,
      },
    }).catch((err: unknown) => {
      if (process.env.NODE_ENV === "development") console.warn("[telemetry] Event dispatch skipped:", err);
    });
  } catch (e) {
    if (process.env.NODE_ENV === "development") {
      console.warn("[telemetry] Exception caught:", e);
    }
  }
}

/**
 * Track page view for products, services, and showrooms.
 * Deduplicated client-side and server-side against page reloads.
 */
export function trackPageView(input: {
  entityType: "product" | "service" | "showroom";
  entityId: string;
  sellerId?: string | null;
  referrerSource?: string | null;
}): void {
  if (!input.entityId) return;

  if (isViewDeduplicated(input.entityType, input.entityId)) {
    return;
  }

  markViewRecorded(input.entityType, input.entityId);

  trackMarketplaceEvent({
    eventType: "view",
    entityType: input.entityType,
    entityId: input.entityId,
    sellerId: input.sellerId,
    sourceComponent: `${input.entityType}_detail`,
    referrerSource: input.referrerSource || getReferrerSource(),
  });
}

/**
 * Track search result click-through with rank position and originating search event.
 */
export function trackSearchResultClick(input: {
  searchEventId?: string | null;
  entityId: string;
  sellerId?: string | null;
  entityType: "product" | "service" | "showroom";
  rankPosition: number;
  sourceComponent?: string | null;
}): void {
  if (!input.entityId) return;

  const debounceKey = `click:${input.entityType}:${input.entityId}`;
  const now = Date.now();
  const lastTime = lastClickTimestamps.get(debounceKey);
  if (lastTime && now - lastTime < CLICK_DEBOUNCE_MS) {
    return;
  }
  lastClickTimestamps.set(debounceKey, now);

  trackMarketplaceEvent({
    eventType: "search_click",
    entityType: input.entityType,
    entityId: input.entityId,
    sellerId: input.sellerId,
    searchEventId: input.searchEventId,
    rankPosition: Math.max(1, input.rankPosition),
    sourceComponent: input.sourceComponent || "search_result_card",
    referrerSource: "search",
  });

  if ((input.entityType === "product" || input.entityType === "service") && input.entityId) {
    void triggerPromotionClickBilling(input.entityType, input.entityId, "search_click");
  }
}

/**
 * Track product, service, or showroom card selection across non-search discovery surfaces
 * (feed, category listings, showroom grids, related/recommended carousels).
 */
export function trackCardClick(input: {
  entityType: "product" | "service" | "showroom";
  entityId?: string | null;
  sellerId?: string | null;
  sourceComponent?: string | null;
}): void {
  if (!input.entityId) return;

  const debounceKey = `click:${input.entityType}:${input.entityId}`;
  const now = Date.now();
  const lastTime = lastClickTimestamps.get(debounceKey);
  if (lastTime && now - lastTime < CLICK_DEBOUNCE_MS) {
    return;
  }
  lastClickTimestamps.set(debounceKey, now);

  trackMarketplaceEvent({
    eventType: "card_click",
    entityType: input.entityType,
    entityId: input.entityId,
    sellerId: input.sellerId,
    sourceComponent: input.sourceComponent || getReferrerSource(),
    referrerSource: getReferrerSource(),
  });

  if ((input.entityType === "product" || input.entityType === "service") && input.entityId) {
    void triggerPromotionClickBilling(input.entityType, input.entityId, "card_click");
  }
}

const promoBilledCache = new Map<string, number>();

async function triggerPromotionClickBilling(
  entityType: "product" | "service",
  entityId: string,
  clickKind: string
): Promise<void> {
  if (typeof window === "undefined") return;
  try {
    if (typeof navigator !== "undefined" && /bot|crawler|spider|headless|lighthouse/i.test(navigator.userAgent)) {
      return;
    }
    const sessionId = getSessionId();
    const cacheKey = `${sessionId}:${entityType}:${entityId}`;
    const last = promoBilledCache.get(cacheKey);
    if (last && Date.now() - last < VIEW_DEDUPE_WINDOW_MS) {
      return;
    }
    promoBilledCache.set(cacheKey, Date.now());
    const bucket = Math.floor(Date.now() / VIEW_DEDUPE_WINDOW_MS);
    const idempotencyKey = `clk_${sessionId}_${entityType}_${entityId}_${bucket}`;
    const { supabase } = await import("@/integrations/supabase/client");
    await (supabase as any).rpc("record_qualifying_promotion_click", {
      p_listing_id: entityType === "product" ? entityId : null,
      p_session_id: sessionId,
      p_click_kind: clickKind,
      p_idempotency_key: idempotencyKey,
      p_is_bot: false,
      p_service_id: entityType === "service" ? entityId : null,
    });
  } catch {
    // Non-blocking promotional telemetry
  }
}

/**
 * Track WhatsApp commercial inquiry intent across cards, detail pages, and checkout.
 * Debounced to prevent duplicate events on accidental double clicks.
 */
export function trackWhatsAppInquiry(input: {
  entityType: "product" | "service" | "showroom" | "cart";
  entityId?: string | null;
  sellerId?: string | null;
  sourceComponent: string;
  destinationNumber?: string | null;
  metadata?: Record<string, unknown>;
}): string | null {
  const debounceKey = `${input.entityType}:${input.entityId || input.sellerId || "cart"}`;
  const now = Date.now();
  const lastTime = lastClickTimestamps.get(debounceKey);

  if (lastTime && now - lastTime < CLICK_DEBOUNCE_MS) {
    return null;
  }
  lastClickTimestamps.set(debounceKey, now);

  const eventTime = new Date();
  const date = eventTime.toISOString().slice(0, 10).replace(/-/g, "");
  const random = typeof crypto !== "undefined" && "randomUUID" in crypto
    ? crypto.randomUUID().replace(/-/g, "").slice(0, 8).toUpperCase()
    : Math.random().toString(36).slice(2, 10).toUpperCase();
  const inquiryRef = `ZITRO-WA-${date}-${random}`;
  const deviceType = typeof window === "undefined" ? "unknown"
    : /ipad|tablet/i.test(navigator.userAgent) ? "tablet"
    : /mobile|android|iphone/i.test(navigator.userAgent) ? "mobile" : "desktop";
  const campaignId = typeof window !== "undefined"
    ? new URLSearchParams(window.location.search).get("utm_campaign") : null;

  trackMarketplaceEvent({
    eventType: "whatsapp_inquiry",
    entityType: input.entityType,
    entityId: input.entityId,
    sellerId: input.sellerId,
    sourceComponent: input.sourceComponent,
    referrerSource: getReferrerSource(),
    metadata: {
      ...(input.metadata ?? {}),
      event_classification: "whatsapp_clicked",
      inquiry_ref: inquiryRef,
      destination_number: input.destinationNumber ?? null,
      device_type: deviceType,
      page_url: typeof window !== "undefined" ? window.location.pathname.slice(0, 300) : null,
      campaign_id: campaignId,
    },
  });
  if ((input.entityType === "product" || input.entityType === "service") && input.entityId) {
    void triggerPromotionClickBilling(input.entityType, input.entityId, "whatsapp_inquiry");
  }
  return inquiryRef;
}

/**
 * Track telephone click intent where tel: links are provided.
 */
export function trackTelephoneInquiry(input: {
  entityType: "product" | "service" | "showroom";
  entityId?: string | null;
  sellerId?: string | null;
  sourceComponent: string;
  destinationNumber?: string | null;
}): void {
  trackMarketplaceEvent({
    eventType: "telephone_inquiry",
    entityType: input.entityType,
    entityId: input.entityId,
    sellerId: input.sellerId,
    sourceComponent: input.sourceComponent,
    referrerSource: getReferrerSource(),
    metadata: { destination_number: input.destinationNumber ?? null },
  });
  if ((input.entityType === "product" || input.entityType === "service") && input.entityId) {
    void triggerPromotionClickBilling(input.entityType, input.entityId, "telephone_inquiry");
  }
}
