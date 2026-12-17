import { createServerFn } from "@tanstack/react-start";
import { setResponseHeader } from "@tanstack/react-start/server";
import { formatMoney } from "./format";
import { buildSeoHead, SITE_NAME, SITE_ORIGIN } from "./seo";
import { buildBreadcrumbJsonLd, buildCollectionPageJsonLd } from "./structured-data";

export type LocationLandingListing = {
  id: string;
  slug: string;
  title: string;
  amount: number | null;
  currency_code: string;
  price_unit?: string | null;
  is_starting_price?: boolean | null;
  city: string | null;
  metro_city_name?: string | null;
  state: string | null;
  country_code?: string | null;
  seller_id: string;
  seller_name: string | null;
  seller_slug: string | null;
  seller_verified: boolean;
  primary_path: string | null;
  seller_avatar_path?: string | null;
  published_at?: string | null;
};

export type LocationLandingShowroom = {
  slug: string;
  display_name: string;
  is_verified: boolean;
  avatar_path: string | null;
  item_count: number;
  city: string | null;
};

export type LocationLandingLink = {
  path: string;
  name?: string;
  label?: string;
  slug?: string;
  count?: number;
};

export type LocationLandingData = {
  found: true;
  status: 200;
  page_level: "country_category" | "location_category" | "location_subcategory";
  canonical_path: string;
  country: {
    code: string;
    name: string;
    slug: string;
    currency_code: string;
    is_discovery_enabled: boolean;
  };
  location: {
    entity_type: "city" | "region";
    entity_id: string;
    name: string;
    slug: string;
    latitude: number | null;
    longitude: number | null;
    region_name: string | null;
    region_slug: string | null;
    metro_city_name: string | null;
    metro_city_slug: string | null;
  } | null;
  category: { id: string; name: string; slug: string };
  subcategory: { id: string; name: string; slug: string } | null;
  eligibility: {
    is_indexable: boolean;
    ineligible_reason: string | null;
    eligible_count: number;
    distinct_sellers: number;
    min_amount: number | null;
    max_amount: number | null;
    currency_code: string | null;
    threshold_min_listings: number;
    threshold_min_sellers: number;
  };
  pagination: {
    page: number;
    limit: number;
    total: number;
    has_more: boolean;
  };
  listings: LocationLandingListing[];
  showrooms: LocationLandingShowroom[];
  related_subcategories: LocationLandingLink[];
  related_locations: LocationLandingLink[];
  parent_links: LocationLandingLink[];
};

export type LocationLandingRequest = {
  countrySlug: string;
  locationSlug?: string | null;
  categorySlug: string;
  subSlug?: string | null;
  page?: number;
  limit?: number;
};

export function buildLocationLandingCopy(data: LocationLandingData): {
  h1: string;
  seoTitle: string;
  description: string;
  intro: string;
  priceRangeText: string | null;
} {
  const locSlug = data.location?.slug?.toLowerCase() ?? "";
  const subjectName = data.subcategory?.name ?? data.category.name;
  const placeName = data.location ? data.location.name : data.country.name;
  const fullPlace = data.location
    ? data.location.metro_city_name &&
      data.location.metro_city_name.toLowerCase() !== data.location.name.toLowerCase()
      ? `${data.location.name}, ${data.location.metro_city_name}`
      : `${data.location.name}, ${data.country.name}`
    : data.country.name;

  const { eligible_count, distinct_sellers, min_amount, max_amount, currency_code } = data.eligibility;

  let priceRangeText: string | null = null;
  if (min_amount !== null && max_amount !== null && currency_code) {
    const minStr = formatMoney(min_amount, currency_code);
    const maxStr = formatMoney(max_amount, currency_code);
    if (minStr !== "Price on request" && maxStr !== "Price on request") {
      priceRangeText = minStr === maxStr ? minStr : `${minStr} – ${maxStr}`;
    }
  }

  const h1 =
    locSlug === "dei-dei"
      ? `${subjectName} in Dei-Dei Building Materials Market, Abuja`
      : `${subjectName} in ${placeName}`;

  const seoTitle =
    eligible_count > 0 && priceRangeText
      ? locSlug === "dei-dei"
        ? `${subjectName} at Dei-Dei Market, Abuja – From ${formatMoney(min_amount, currency_code)} | ${SITE_NAME}`
        : `${subjectName} in ${placeName} – Prices from ${formatMoney(min_amount, currency_code)} | ${SITE_NAME}`
      : `${h1} | ${SITE_NAME}`;

  const introParts: string[] = [];
  if (eligible_count > 0) {
    if (locSlug === "dei-dei") {
      introParts.push(
        `Source ${subjectName.toLowerCase()} directly from ${distinct_sellers} active showroom${distinct_sellers === 1 ? "" : "s"} in the Dei-Dei International Building Materials Market hub (${eligible_count} live listing${eligible_count === 1 ? "" : "s"}).`,
      );
    } else if (locSlug === "abuja") {
      introParts.push(
        `Compare ${eligible_count} verified ${subjectName.toLowerCase()} listing${eligible_count === 1 ? "" : "s"} from ${distinct_sellers} active showroom${distinct_sellers === 1 ? "" : "s"} delivering across Abuja FCT — including Wuse, Garki, Lugbe, Kubwa, and Dei-Dei.`,
      );
    } else {
      introParts.push(
        `Browse ${eligible_count} published ${subjectName.toLowerCase()} listing${eligible_count === 1 ? "" : "s"} in ${fullPlace} from ${distinct_sellers} active seller${distinct_sellers === 1 ? "" : "s"} on ${SITE_NAME}.`,
      );
    }
    if (priceRangeText) {
      introParts.push(`Listed prices currently range from ${priceRangeText}.`);
    }
    if (
      locSlug !== "dei-dei" &&
      data.location?.metro_city_name &&
      data.location.metro_city_name.toLowerCase() !== data.location.name.toLowerCase()
    ) {
      introParts.push(`Part of the wider ${data.location.metro_city_name} metropolitan area.`);
    }
  } else {
    introParts.push(
      `Explore ${subjectName.toLowerCase()} around ${fullPlace}, or expand to nearby cities and ${data.country.name} to view active sellers on ${SITE_NAME}.`,
    );
  }

  const intro = introParts.join(" ");
  const description =
    eligible_count > 0
      ? locSlug === "dei-dei"
        ? `${intro} Compare bulk supply terms, wholesale rates, and Dei-Dei showroom contacts.`
        : `${intro} Compare specifications, showroom profiles and enquire directly.`
      : intro;

  return { h1, seoTitle, description, intro, priceRangeText };
}

export function buildLocationLandingHead(data: LocationLandingData) {
  const copy = buildLocationLandingCopy(data);
  const isIndexable = data.eligibility.is_indexable;

  const crumbItems: Array<{ name: string; path: string }> = [
    { name: "Home", path: "/" },
    { name: `${data.category.name} in ${data.country.name}`, path: `/l/${data.country.slug}/${data.category.slug}` },
  ];
  if (data.location) {
    crumbItems.push({
      name: `${data.category.name} in ${data.location.name}`,
      path: `/l/${data.country.slug}/${data.location.slug}/${data.category.slug}`,
    });
  }
  if (data.location && data.subcategory) {
    crumbItems.push({
      name: `${data.subcategory.name} in ${data.location.name}`,
      path: data.canonical_path,
    });
  }

  const jsonLd: Array<Record<string, unknown>> = [];
  const breadcrumbs = buildBreadcrumbJsonLd(crumbItems);
  if (breadcrumbs) jsonLd.push(breadcrumbs);

  if (isIndexable) {
    const collectionJsonLd = buildCollectionPageJsonLd({
      name: copy.h1,
      description: copy.description,
      path: data.canonical_path,
      page: data.pagination.page,
      items: data.listings.map((item) => ({
        name: item.title,
        url: `/p/${item.slug}`,
      })),
    });
    collectionJsonLd["about"] = {
      "@type": "Thing",
      name: data.subcategory?.name ?? data.category.name,
    };
    collectionJsonLd["spatialCoverage"] = {
      "@type": "Place",
      name: data.location ? `${data.location.name}, ${data.country.name}` : data.country.name,
    };
    jsonLd.push(collectionJsonLd);
  }

  return buildSeoHead({
    title: copy.seoTitle,
    rawTitle: true,
    description: copy.description,
    path: isIndexable ? data.canonical_path : undefined,
    page: isIndexable ? data.pagination.page : undefined,
    noindex: !isIndexable,
    follow: true,
    jsonLd,
  });
}

export const getLocationLandingFn = createServerFn({ method: "GET" })
  .inputValidator((i: LocationLandingRequest) => i)
  .handler(async ({ data }): Promise<LocationLandingData | null> => {
    const { isGeoFlagEnabled } = await import("./feature-flags.server");
    const enabled = await isGeoFlagEnabled("ff_geo_location_seo_pages");
    if (!enabled) {
      return null;
    }

    const { publicDb } = await import("./public-db.server");
    const sb = publicDb();
    const { data: payload, error } = await (sb as any).rpc("get_location_category_landing_v1", {
      p_country_slug: data.countrySlug,
      p_location_slug: data.locationSlug ?? null,
      p_category_slug: data.categorySlug,
      p_sub_slug: data.subSlug ?? null,
      p_page: Math.max(1, Math.floor(data.page ?? 1)),
      p_limit: Math.max(1, Math.min(48, Math.floor(data.limit ?? 24))),
    });

    if (error) {
      console.error("[location-seo] get_location_category_landing_v1 error:", error.message);
      throw new Error(error.message);
    }

    if (!payload || payload.found !== true) {
      return null;
    }

    const result = payload as LocationLandingData;

    // Emit explicit HTTP headers for crawlers & deterministic public edge cache isolation
    try {
      if (!result.eligibility.is_indexable) {
        setResponseHeader("X-Robots-Tag", "noindex, follow");
        setResponseHeader("Cache-Control", "public, max-age=60, s-maxage=120");
      } else {
        setResponseHeader("X-Robots-Tag", "index, follow, max-image-preview:large");
        setResponseHeader("Cache-Control", "public, max-age=120, s-maxage=300, stale-while-revalidate=600");
      }
    } catch {
      // Safe fallback when invoked outside an active HTTP response context (e.g. unit tests)
    }

    return result;
  });
