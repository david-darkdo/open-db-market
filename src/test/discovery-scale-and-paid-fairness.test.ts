import { describe, expect, it, vi } from "vitest";

vi.hoisted(() => {
  if (typeof (globalThis as any).ByteLengthQueuingStrategy === "undefined") {
    (globalThis as any).ByteLengthQueuingStrategy = class {
      highWaterMark: number;
      constructor(init: { highWaterMark?: number } = {}) {
        this.highWaterMark = init.highWaterMark ?? 16384;
      }
      size(chunk: ArrayBufferView) {
        return chunk?.byteLength ?? 1;
      }
    };
  }
});

import { computeCandidateDiscoveryScore } from "@/lib/discovery/ranking";
import { allocateThreeSectionDiscoveryPool } from "@/lib/discovery/three-section";
import {
  buildPublicHtmlCacheKeyUrl,
  computePublicHtmlGeoBucket,
  isCacheablePublicHtmlRequest,
  quantizeCoordForCache,
} from "@/lib/edge-cache.server";
import { trackSearchResultClick } from "@/lib/telemetry";

const rpcMock = vi.fn().mockResolvedValue({ data: { billed: true }, error: null });

vi.mock("@/integrations/supabase/client", () => ({
  supabase: {
    rpc: (...args: any[]) => rpcMock(...args),
  },
}));

vi.mock("@/lib/telemetry.functions", () => ({
  recordMarketplaceEventFn: vi.fn().mockResolvedValue({ ok: true }),
}));

describe("Discovery Scale, Fairness, Edge Geo Buckets & Search PPC Billing", () => {
  it("prevents high visibilityMultiplier or promoted status from overriding strong relevance matches", () => {
    const exactMatchFree = computeCandidateDiscoveryScore(
      {
        id: "exact-marble",
        sellerKey: "seller-exact",
        categoryKey: "tiles-slabs",
        subcategoryKey: "marble",
        baseScore: 95,
        qualityScore: 8,
        visibilityMultiplier: 0.45,
        isPromoted: false,
      },
      { seed: "fairness", isSearchQuery: true }
    );

    const weakMatchPromoted = computeCandidateDiscoveryScore(
      {
        id: "weak-door",
        sellerKey: "seller-door",
        categoryKey: "doors-entryways",
        subcategoryKey: "security-doors",
        baseScore: 2,
        qualityScore: 8,
        visibilityMultiplier: 12.0,
        isPromoted: true,
      },
      { seed: "fairness", isSearchQuery: true }
    );

    expect(exactMatchFree).toBeGreaterThan(weakMatchPromoted);
  });

  it("caps paid visibility multiplier and promotion lift uniformly inside three-section discovery pools", () => {
    const highBaseNearby = {
      id: "nearby-standard",
      kind: "product" as const,
      sellerKey: "s1",
      categoryKey: "doors",
      baseScore: 80,
      locationTier: 1,
      distanceKm: 4,
      qualityScore: 9,
      visibilityMultiplier: 1.0,
      isPromoted: false,
    };
    const distantMaxBoost = {
      id: "distant-boosted",
      kind: "product" as const,
      sellerKey: "s2",
      categoryKey: "doors",
      baseScore: 10,
      locationTier: 5,
      distanceKm: 520,
      qualityScore: 6,
      visibilityMultiplier: 10.0,
      isPromoted: true,
    };
    const res = allocateThreeSectionDiscoveryPool(
      [distantMaxBoost, highBaseNearby],
      (x) => x,
      { seed: "pool-cap" }
    );
    expect(res.stream[0]?.id).toBe("nearby-standard");
  });

  it("isolates sub-city locality buckets while keeping city buckets backwards-compatible", () => {
    const cityOnlyReq = new Request("https://zitromarket.com/", {
      headers: {
        cookie:
          "zm_disc_loc=" +
          encodeURIComponent(
            JSON.stringify({
              location: {
                entity_type: "city",
                country_code: "NG",
                region_slug: "fct",
                city_slug: "abuja",
              },
              source: "manual",
            })
          ),
      },
    });
    expect(computePublicHtmlGeoBucket(cityOnlyReq, new URL(cityOnlyReq.url))).toBe("m:ng:fct:abuja");

    const localityReq = new Request("https://zitromarket.com/", {
      headers: {
        cookie:
          "zm_disc_loc=" +
          encodeURIComponent(
            JSON.stringify({
              location: {
                entity_type: "locality",
                country_code: "NG",
                region_slug: "fct",
                city_slug: "abuja",
                locality_slug: "wuse-2",
              },
              source: "manual",
            })
          ),
      },
    });
    expect(computePublicHtmlGeoBucket(localityReq, new URL(localityReq.url))).toBe("m:ng:fct:abuja:wuse-2");
    expect(buildPublicHtmlCacheKeyUrl(localityReq, new URL(localityReq.url))).toBe(
      "https://edge-cache.zitromarket.internal/v1/html/m%3Ang%3Afct%3Aabuja%3Awuse-2/"
    );

    const authReq = new Request("https://zitromarket.com/", {
      headers: { cookie: "sb-rfpctudoprcavdgovqyf-auth-token=secret" },
    });
    expect(isCacheablePublicHtmlRequest(authReq, new URL(authReq.url))).toBe(false);
  });

  it("triggers record_qualifying_promotion_click when clicking search results", async () => {
    rpcMock.mockClear();
    trackSearchResultClick({
      searchEventId: "evt-1",
      entityId: "11111111-1111-1111-1111-111111111111",
      sellerId: "22222222-2222-2222-2222-222222222222",
      entityType: "product",
      rankPosition: 1,
      sourceComponent: "search_products_tab",
    });

    await new Promise((r) => setTimeout(r, 20));
    expect(rpcMock).toHaveBeenCalledWith(
      "record_qualifying_promotion_click",
      expect.objectContaining({
        p_listing_id: "11111111-1111-1111-1111-111111111111",
        p_click_kind: "search_click",
        p_is_bot: false,
        p_service_id: null,
      })
    );
  });

  it("quantizes neighborhood coordinates to deterministic 0.02-deg (~2.2km) geo buckets without colliding districts", () => {
    expect(quantizeCoordForCache(9.0747, 0.02)).toBe(9.08);
    expect(quantizeCoordForCache(7.476, 0.02)).toBe(7.48);

    const kubwaCellReq = new Request("https://zitromarket.com/", {
      headers: {
        cookie:
          "zm_disc_loc=" +
          encodeURIComponent(
            JSON.stringify({
              location: {
                entity_type: "city",
                country_code: "NG",
                region_slug: "fct",
                city_slug: "abuja",
                latitude: 9.1538,
                longitude: 7.322,
              },
              source: "gps",
            })
          ),
      },
    });
    const deiDeiCellReq = new Request("https://zitromarket.com/", {
      headers: {
        cookie:
          "zm_disc_loc=" +
          encodeURIComponent(
            JSON.stringify({
              location: {
                entity_type: "city",
                country_code: "NG",
                region_slug: "fct",
                city_slug: "abuja",
                latitude: 9.1136,
                longitude: 7.2589,
              },
              source: "gps",
            })
          ),
      },
    });

    const kubwaBucket = computePublicHtmlGeoBucket(kubwaCellReq, new URL(kubwaCellReq.url));
    const deiDeiBucket = computePublicHtmlGeoBucket(deiDeiCellReq, new URL(deiDeiCellReq.url));
    expect(kubwaBucket).toBe("m:ng:fct:abuja:g9.16_7.32");
    expect(deiDeiBucket).toBe("m:ng:fct:abuja:g9.12_7.26");
    expect(kubwaBucket).not.toBe(deiDeiBucket);
  });
});
