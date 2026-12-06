import { supabase } from "@/integrations/supabase/client";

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

/** Browser-side RPC preserves the visitor's Supabase JWT so auth.uid() is recorded accurately. */
export async function recordMarketplaceEventFn({ data }: { data: RecordMarketplaceEventInput }) {
  const session = (data.sessionId || "").trim().slice(0, 128);
  if (session.length < 8) return { ok: false, error: "Invalid session" };
  try {
    const { data: result, error } = await (supabase as any).rpc("record_marketplace_event", {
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
    });
    if (error) return { ok: false, error: error.message };
    return { ok: true, recorded: result?.recorded ?? true, deduplicated: result?.deduplicated ?? false, id: result?.id };
  } catch (error) {
    return { ok: false, error: error instanceof Error ? error.message : "Telemetry unavailable" };
  }
}
