import { createServerFn } from "@tanstack/react-start";

async function db() {
  const { publicDb } = await import("./public-db.server");
  return publicDb();
}

export interface RecordMarketplaceEventInput {
  eventType: "view" | "search_click" | "card_click" | "whatsapp_inquiry" | "telephone_inquiry";
  entityType: "product" | "service" | "showroom" | "cart";
  entityId?: string | null;
  sellerId?: string | null;
  searchEventId?: string | null;
  rankPosition?: number | null;
  sourceComponent?: string | null;
  referrerSource?: string | null;
  sessionId: string;
  metadata?: Record<string, unknown> | null;
}

export const recordMarketplaceEventFn = createServerFn({ method: "POST" })
  .inputValidator((i: RecordMarketplaceEventInput) => i)
  .handler(async ({ data }: { data: RecordMarketplaceEventInput }) => {
    try {
      const sb = await db();
      const session = (data.sessionId || "").trim().slice(0, 128);
      if (session.length < 8) {
        return { ok: false, error: "Invalid session" };
      }

      const args = {
        p_event_type: data.eventType,
        p_entity_type: data.entityType,
        p_entity_id: data.entityId || null,
        p_seller_id: data.sellerId || null,
        p_search_event_id: data.searchEventId || null,
        p_rank_position: data.rankPosition ?? null,
        p_source_component: data.sourceComponent || null,
        p_referrer_source: data.referrerSource || null,
        p_session_id: session,
        p_metadata: data.metadata || {},
      };

      const { data: res, error } = await (sb as any).rpc("record_marketplace_event", args);
      if (error) {
        console.error("[recordMarketplaceEventFn] RPC error:", error);
        return { ok: false, error: error.message };
      }

      return {
        ok: true,
        recorded: res?.recorded ?? true,
        deduplicated: res?.deduplicated ?? false,
        id: res?.id,
      };
    } catch (err: any) {
      console.error("[recordMarketplaceEventFn] Exception:", err);
      return { ok: false, error: err?.message };
    }
  });
