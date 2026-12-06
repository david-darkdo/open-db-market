import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";

describe("Zitro Market Recovery & Global SEO Integration Gates", () => {
  it("preserves Upload label in BottomNav and removes Create label", () => {
    const header = readFileSync("src/components/SiteHeader.tsx", "utf8");
    expect(header).toContain('aria-label="Upload"');
    expect(header).toContain(">Upload</span>");
    expect(header).not.toContain('aria-label="Create"');
    expect(header).not.toContain(">Create</span>");
  });

  it("removes standalone DiscoveryLocationBar from homepage while preserving near-me local-first feed for products and services", () => {
    const home = readFileSync("src/routes/index.tsx", "utf8");
    expect(home).not.toContain("DiscoveryLocationBar");
    expect(home).toContain("useDiscoveryLocation");
    expect(home).toContain("viewer_country_code: viewerCountry");
    expect(home).toContain("viewer_city: viewerCity");
    // Both product and service feeds pass viewer geo
    const viewerCityMatches = home.match(/viewer_city:\s*viewerCity/g) ?? [];
    expect(viewerCityMatches.length).toBeGreaterThanOrEqual(2);
  });

  it("places full location controls (Detected, Near Me GPS, Worldwide, Country, State, City) and Product + Service categories inside Search FilterPanel without NG_STATES fallback", () => {
    const search = readFileSync("src/routes/search.tsx", "utf8");
    expect(search).not.toContain("NG_STATES");
    expect(search).not.toContain("DiscoveryLocationBar");
    expect(search).toContain("Detected");
    expect(search).toContain("Near Me");
    expect(search).toContain("Worldwide");
    expect(search).toContain("All Countries (Worldwide)");
    expect(search).toContain("Product Categories");
    expect(search).toContain("Service Categories");
    expect(search).toContain("Search Scope");
    expect(search).toContain("Price Range");
    expect(search).toContain("resetToDetected");
    expect(search).toContain("requestOptInGps");
    expect(search).toContain("setWorldwide");
  });

  it("preserves canonical geo_list_countries/geo_list_regions and unified search location resolution", () => {
    const sf = readFileSync("src/lib/search.functions.ts", "utf8");
    expect(sf).toContain('"geo_list_countries"');
    expect(sf).toContain('"geo_list_regions"');
    expect(sf).toContain('"search_location_feed_nearby_v3"');
    expect(sf).toContain('"resolve_search_location_context_v1"');
    expect(sf).not.toContain('"list_countries_v2"');
    expect(sf).not.toContain('"list_regions_v2"');
  });

  it("preserves exact 4-level Product breadcrumb without Product Family, keeps ShareListingButton, and enables automatic geo Product SEO", () => {
    const pSlug = readFileSync("src/routes/p.$slug.tsx", "utf8");
    expect(pSlug).toContain("ShareListingButton");
    expect(pSlug).toContain("formatProductSeo");
    expect(pSlug).toContain("data.contextualLanding");
    const breadcrumbNav = pSlug.slice(
      pSlug.indexOf('aria-label="Breadcrumb"'),
      pSlug.indexOf("</nav>", pSlug.indexOf('aria-label="Breadcrumb"')),
    );
    expect(breadcrumbNav).toContain("Home");
    expect(breadcrumbNav).toContain("{cat.name}");
    expect(breadcrumbNav).toContain("{sub.name}");
    expect(breadcrumbNav).toContain("{l.title}");
    expect(breadcrumbNav).not.toContain("catalogue_family");
    expect(breadcrumbNav).not.toContain("family");
  });

  it("preserves one-click Publish and immediate redirect to seller showroom", () => {
    const wizard = readFileSync("src/components/ListingWizard.tsx", "utf8");
    expect(wizard).toContain("await navigate({ to: '/s/$slug', params: { slug: storeSlug }, replace: true })");
  });

  it("preserves owner-only lifetime storefront visitor and product performance analytics", () => {
    const showroom = readFileSync("src/routes/s.$slug.tsx", "utf8");
    const control = readFileSync("src/components/ShowroomVisitorsControl.tsx", "utf8");
    const analytics = readFileSync("src/lib/analytics.functions.ts", "utf8");
    expect(showroom).toContain("useSellerAnalytics(seller.id, 'lifetime', isOwner)");
    expect(showroom).toContain("const canEditProfile = isOwner;");
    expect(control).toContain("useSellerAnalytics(sellerId, 'lifetime', isOwner)");
    expect(analytics).toContain('"get_seller_analytics_range"');
  });

  it("reconciles Map v2 clustering and satellite mode with distance-aware GPS auto-center", () => {
    const map = readFileSync("src/components/map/MarketplaceMap.tsx", "utf8");
    expect(map).toContain("zitro-clusters");
    expect(map).toContain("Noto Sans Bold");
    expect(map).toContain("onUserLocation");
    expect(map).toContain("navigator.permissions");
    expect(map).toContain("distance_km");
    expect(map).toContain("ESRI_SATELLITE_HYBRID");
  });

  it("keeps ServiceCard WhatsApp URL hydration-safe across SSR and client without nested anchors", () => {
    const svcCard = readFileSync("src/components/ServiceCard.tsx", "utf8");
    expect(svcCard).toContain("SITE_ORIGIN");
    expect(svcCard).not.toContain("window.location.origin");
    expect(svcCard).not.toContain('typeof window === "undefined"');
    // Ensure WhatsApp <a> is never nested inside a <Link>
    const waAnchorIdx = svcCard.indexOf("href={waUrl}");
    const linkEndBeforeWa = svcCard.lastIndexOf("</Link>", waAnchorIdx);
    const linkStartBeforeWa = svcCard.lastIndexOf("<Link", waAnchorIdx);
    expect(linkEndBeforeWa).toBeGreaterThan(linkStartBeforeWa);
  });
});
