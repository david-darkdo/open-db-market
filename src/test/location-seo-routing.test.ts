import { describe, expect, it } from "vitest";
import { existsSync, readFileSync } from "node:fs";
import {
  buildLocationLandingCopy,
  buildLocationLandingHead,
  type LocationLandingData,
} from "@/lib/location-seo.functions";

function makeSampleLanding(overrides: Partial<LocationLandingData> = {}): LocationLandingData {
  return {
    found: true,
    status: 200,
    page_level: "location_subcategory",
    canonical_path: "/l/nigeria/abuja/doors/security-doors",
    country: {
      code: "NG",
      name: "Nigeria",
      slug: "nigeria",
      currency_code: "NGN",
      is_discovery_enabled: true,
    },
    location: {
      entity_type: "city",
      entity_id: "b3b79611-9b8d-44d6-a037-b76bc97acee5",
      name: "Abuja",
      slug: "abuja",
      latitude: 9.05785,
      longitude: 7.49508,
      region_name: "Federal Capital Territory (FCT)",
      region_slug: "federal-capital-territory",
      metro_city_name: null,
      metro_city_slug: null,
    },
    category: { id: "cat-1", name: "Doors", slug: "doors" },
    subcategory: { id: "sub-1", name: "Security Doors", slug: "security-doors" },
    eligibility: {
      is_indexable: true,
      ineligible_reason: null,
      eligible_count: 30,
      distinct_sellers: 4,
      min_amount: 85000,
      max_amount: 650000,
      currency_code: "NGN",
      threshold_min_listings: 3,
      threshold_min_sellers: 1,
    },
    pagination: { page: 1, limit: 24, total: 30, has_more: true },
    listings: [
      {
        id: "l-1",
        slug: "turkish-security-door-1",
        title: "Turkish Security Door",
        amount: 85000,
        currency_code: "NGN",
        price_unit: null,
        is_starting_price: false,
        city: "Dei-Dei",
        metro_city_name: "Abuja",
        state: "Federal Capital Territory (FCT)",
        country_code: "NG",
        seller_id: "sel-1",
        seller_name: "DE ENREACH CONCEPT",
        seller_slug: "de-enreach-concept",
        seller_verified: true,
        primary_path: "seller-1/door.jpg",
      },
    ],
    showrooms: [],
    related_subcategories: [],
    related_locations: [],
    parent_links: [
      { label: "Doors in Nigeria", path: "/l/nigeria/doors" },
      { label: "All Security Doors on Zitro Market", path: "/c/doors/security-doors" },
    ],
    ...overrides,
  };
}

describe("Stage 3 — Automatic /l/ Location SEO Landing Pages", () => {
  it("registers dedicated /l/ route files without colliding with existing /c/, /p/, /s/, /service/ routes", () => {
    expect(existsSync("src/routes/l.$country.$category.tsx")).toBe(true);
    expect(existsSync("src/routes/l.$country.$location.$category.index.tsx")).toBe(true);
    expect(existsSync("src/routes/l.$country.$location.$category.$sub.tsx")).toBe(true);
    // Preserve existing public routes completely untouched
    expect(existsSync("src/routes/c.$category.index.tsx")).toBe(true);
    expect(existsSync("src/routes/c.$category.$sub.tsx")).toBe(true);
    expect(existsSync("src/routes/p.$slug.tsx")).toBe(true);
    expect(existsSync("src/routes/s.$slug.tsx")).toBe(true);
    expect(existsSync("src/routes/service.$slug.tsx")).toBe(true);
    expect(existsSync("src/routes/services.tsx")).toBe(true);

    const routeTree = readFileSync("src/routeTree.gen.ts", "utf8");
    expect(routeTree).toContain("/l/$country/$category");
    expect(routeTree).toContain("/l/$country/$location/$category");
    expect(routeTree).toContain("/l/$country/$location/$category/$sub");
  });

  it("renders index, follow + self-referencing canonical + CollectionPage/ItemList/Breadcrumb JSON-LD when eligible", () => {
    const data = makeSampleLanding();
    const copy = buildLocationLandingCopy(data);
    expect(copy.h1).toBe("Security Doors in Abuja");
    expect(copy.seoTitle).toBe("Security Doors in Abuja – Prices from ₦85,000 | Zitro Market");
    expect(copy.priceRangeText).toBe("₦85,000 – ₦650,000");

    const head = buildLocationLandingHead(data);
    const robots = head.meta.find((m) => m.name === "robots")?.content;
    expect(robots).toBe("index, follow, max-image-preview:large");
    const canonical = head.links.find((l) => l.rel === "canonical")?.href;
    expect(canonical).toBe("https://zitromarket.com/l/nigeria/abuja/doors/security-doors");

    const schemas = head.scripts.map((s) => JSON.parse(s.children));
    expect(schemas.some((s) => s["@type"] === "BreadcrumbList")).toBe(true);
    const collection = schemas.find((s) => s["@type"] === "CollectionPage");
    expect(collection).toBeDefined();
    expect(collection?.mainEntity?.["@type"]).toBe("ItemList");
  });

  it("renders noindex, follow and omits canonical when page is below threshold", () => {
    const thin = makeSampleLanding({
      page_level: "location_category",
      canonical_path: "/l/united-kingdom/london/doors",
      country: {
        code: "GB",
        name: "United Kingdom",
        slug: "united-kingdom",
        currency_code: "GBP",
        is_discovery_enabled: true,
      },
      location: {
        entity_type: "city",
        entity_id: "a96bbdcf-1098-41b9-a19d-6cb653526bb6",
        name: "London",
        slug: "london",
        latitude: 51.5074,
        longitude: -0.1278,
        region_name: "England",
        region_slug: "england",
        metro_city_name: null,
        metro_city_slug: null,
      },
      subcategory: null,
      eligibility: {
        is_indexable: false,
        ineligible_reason: "below_listing_threshold",
        eligible_count: 1,
        distinct_sellers: 1,
        min_amount: 1250,
        max_amount: 1250,
        currency_code: "GBP",
        threshold_min_listings: 3,
        threshold_min_sellers: 1,
      },
    });

    const head = buildLocationLandingHead(thin);
    const robots = head.meta.find((m) => m.name === "robots")?.content;
    expect(robots).toBe("noindex, follow");
    expect(head.links.find((l) => l.rel === "canonical")).toBeUndefined();
    const schemas = head.scripts.map((s) => JSON.parse(s.children));
    expect(schemas.some((s) => s["@type"] === "CollectionPage")).toBe(false);
  });

  it("formats UK GBP and country-category pages cleanly", () => {
    const uk = makeSampleLanding({
      page_level: "country_category",
      canonical_path: "/l/united-kingdom/doors",
      country: {
        code: "GB",
        name: "United Kingdom",
        slug: "united-kingdom",
        currency_code: "GBP",
        is_discovery_enabled: true,
      },
      location: null,
      subcategory: null,
      eligibility: {
        is_indexable: true,
        ineligible_reason: null,
        eligible_count: 12,
        distinct_sellers: 3,
        min_amount: 450,
        max_amount: 2100,
        currency_code: "GBP",
        threshold_min_listings: 3,
        threshold_min_sellers: 1,
      },
    });

    const copy = buildLocationLandingCopy(uk);
    expect(copy.h1).toBe("Doors in United Kingdom");
    expect(copy.seoTitle).toBe("Doors in United Kingdom – Prices from £450 | Zitro Market");
    expect(copy.priceRangeText).toBe("£450 – £2,100");
  });
});
