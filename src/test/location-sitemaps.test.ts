import { describe, expect, it } from "vitest";
import {
  SITEMAP_SHARD_SIZE,
  buildSitemapIndexEntriesFromInventory,
  buildUrlsetXml,
  parseSitemapPartitionName,
  sitemapCanonicalUrl,
  type EligibleSitemapInventory,
} from "@/lib/sitemap.server";

function baseInventory(locationCount = 0): EligibleSitemapInventory {
  return {
    staticEntries: [{ loc: sitemapCanonicalUrl("/"), lastmod: "2026-12-04T00:00:00.000Z" }],
    categoryEntries: [{ loc: sitemapCanonicalUrl("/c/doors"), lastmod: "2026-12-04T00:00:00.000Z" }],
    productEntries: [{ loc: sitemapCanonicalUrl("/p/door-1"), lastmod: "2026-12-04T00:00:00.000Z" }],
    showroomEntries: [{ loc: sitemapCanonicalUrl("/s/showroom-1"), lastmod: "2026-12-04T00:00:00.000Z" }],
    serviceEntries: [{ loc: sitemapCanonicalUrl("/service/svc-1"), lastmod: "2026-12-04T00:00:00.000Z" }],
    locationEntries: Array.from({ length: locationCount }, (_, i) => ({
      loc: sitemapCanonicalUrl(`/l/nigeria/abuja/cat-${i}`),
      lastmod: "2026-12-04T00:00:00.000Z",
      changefreq: "daily" as const,
      priority: "0.7",
    })),
    diagnostics: {
      totalPublishedProducts: 1,
      eligibleProducts: 1,
      excludedProductsInactiveSellerOrEntitlement: 0,
      totalPublishedServices: 1,
      eligibleServices: 1,
      excludedServicesInactiveSellerOrEntitlement: 0,
      totalStorefronts: 1,
      eligibleShowrooms: 1,
      totalActiveCategories: 1,
      eligibleCategories: 1,
      totalActiveSubcategories: 0,
      eligibleSubcategories: 0,
      eligibleLocationPages: locationCount,
      productsMissingDescription: 0,
      servicesMissingDescription: 0,
      showroomsMissingBio: 0,
    },
  };
}

describe("Stage 4 — Location Sitemaps Partition & Isolation", () => {
  it("parses locations-N.xml while preserving existing partitions and rejecting invalid names", () => {
    expect(parseSitemapPartitionName("static.xml")).toEqual({ kind: "static" });
    expect(parseSitemapPartitionName("categories.xml")).toEqual({ kind: "categories" });
    expect(parseSitemapPartitionName("products-1.xml")).toEqual({ kind: "products", shard: 1 });
    expect(parseSitemapPartitionName("locations-1.xml")).toEqual({ kind: "locations", shard: 1 });
    expect(parseSitemapPartitionName("locations-3.xml")).toEqual({ kind: "locations", shard: 3 });
    expect(parseSitemapPartitionName("locations-0.xml")).toBeNull();
    expect(parseSitemapPartitionName("locations.xml")).toBeNull();
  });

  it("preserves exact 5 baseline sitemap index entries when locationEntries is empty (flag off)", () => {
    const entries = buildSitemapIndexEntriesFromInventory(baseInventory(0));
    const locs = entries.map((e) => e.loc);
    expect(locs).toEqual([
      "https://zitromarket.com/sitemaps/static.xml",
      "https://zitromarket.com/sitemaps/categories.xml",
      "https://zitromarket.com/sitemaps/products-1.xml",
      "https://zitromarket.com/sitemaps/showrooms-1.xml",
      "https://zitromarket.com/sitemaps/services-1.xml",
    ]);
  });

  it("emits locations-1.xml and shards cleanly above SITEMAP_SHARD_SIZE with zero /p/ URLs", () => {
    const inv = baseInventory(SITEMAP_SHARD_SIZE + 5);
    const entries = buildSitemapIndexEntriesFromInventory(inv);
    const locs = entries.map((e) => e.loc);
    expect(locs).toContain("https://zitromarket.com/sitemaps/locations-1.xml");
    expect(locs).toContain("https://zitromarket.com/sitemaps/locations-2.xml");
    expect(locs).not.toContain("https://zitromarket.com/sitemaps/locations-3.xml");

    const xml = buildUrlsetXml((inv.locationEntries ?? []).slice(0, 5));
    expect(xml).toContain("https://zitromarket.com/l/nigeria/abuja/cat-0");
    expect(xml).not.toContain("/p/");
  });
});
