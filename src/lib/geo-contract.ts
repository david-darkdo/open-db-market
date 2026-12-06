/**
 * Shared Canonical Location-Resolution Contract (Section 13.1).
 * Used consistently across product SEO, /l/ location landing pages,
 * homepage discovery, search, and global map surfaces.
 */

export type GeoEntityType = "worldwide" | "country" | "region" | "city" | "locality";

export type GeoPrecision =
  | "exact_entity"
  | "exact_storefront"
  | "approximate_locality"
  | "approximate_city"
  | "approximate_region"
  | "approximate_country"
  | "approximate_ip"
  | "gps_precise"
  | "worldwide";

export type DiscoveryLocationSource =
  | "manual"
  | "url"
  | "account"
  | "gps"
  | "edge"
  | "worldwide";

export type CanonicalLocation = {
  entity_type: GeoEntityType;
  entity_id: string | null;
  country_code: string | null;
  country_name: string | null;
  country_slug: string | null;
  region_id: string | null;
  region_name: string | null;
  region_slug: string | null;
  city_id: string | null;
  city_name: string | null;
  city_slug: string | null;
  metro_city_id: string | null;
  metro_city_name: string | null;
  metro_city_slug: string | null;
  locality_id: string | null;
  locality_name: string | null;
  locality_slug: string | null;
  display_label: string;
  latitude: number | null;
  longitude: number | null;
  precision: GeoPrecision;
  aliases: string[];
};

export const WORLDWIDE_LOCATION: CanonicalLocation = {
  entity_type: "worldwide",
  entity_id: null,
  country_code: null,
  country_name: null,
  country_slug: null,
  region_id: null,
  region_name: null,
  region_slug: null,
  city_id: null,
  city_name: null,
  city_slug: null,
  metro_city_id: null,
  metro_city_name: null,
  metro_city_slug: null,
  locality_id: null,
  locality_name: null,
  locality_slug: null,
  display_label: "Worldwide",
  latitude: null,
  longitude: null,
  precision: "worldwide",
  aliases: [],
};

export function normalizeCanonicalLocationRow(row: Record<string, unknown> | null | undefined): CanonicalLocation | null {
  if (!row || typeof row !== "object") return null;
  const entityType = String(row["entity_type"] ?? "").toLowerCase() as GeoEntityType;
  if (!["country", "region", "city", "locality"].includes(entityType)) return null;

  const latRaw = row["latitude"];
  const lngRaw = row["longitude"];
  const lat = latRaw !== null && latRaw !== undefined && Number.isFinite(Number(latRaw)) ? Number(latRaw) : null;
  const lng = lngRaw !== null && lngRaw !== undefined && Number.isFinite(Number(lngRaw)) ? Number(lngRaw) : null;

  return {
    entity_type: entityType,
    entity_id: row["entity_id"] ? String(row["entity_id"]) : null,
    country_code: row["country_code"] ? String(row["country_code"]).toUpperCase() : null,
    country_name: row["country_name"] ? String(row["country_name"]) : null,
    country_slug: row["country_slug"] ? String(row["country_slug"]) : null,
    region_id: row["region_id"] ? String(row["region_id"]) : null,
    region_name: row["region_name"] ? String(row["region_name"]) : null,
    region_slug: row["region_slug"] ? String(row["region_slug"]) : null,
    city_id: row["city_id"] ? String(row["city_id"]) : null,
    city_name: row["city_name"] ? String(row["city_name"]) : null,
    city_slug: row["city_slug"] ? String(row["city_slug"]) : null,
    metro_city_id: row["metro_city_id"] ? String(row["metro_city_id"]) : null,
    metro_city_name: row["metro_city_name"] ? String(row["metro_city_name"]) : null,
    metro_city_slug: row["metro_city_slug"] ? String(row["metro_city_slug"]) : null,
    locality_id: row["locality_id"] ? String(row["locality_id"]) : null,
    locality_name: row["locality_name"] ? String(row["locality_name"]) : null,
    locality_slug: row["locality_slug"] ? String(row["locality_slug"]) : null,
    display_label: String(row["display_label"] ?? row["city_name"] ?? row["region_name"] ?? row["country_name"] ?? "Worldwide"),
    latitude: lat,
    longitude: lng,
    precision: (row["location_precision"]
      ? String(row["location_precision"])
      : row["precision"]
        ? String(row["precision"])
        : "approximate_city") as GeoPrecision,
    aliases: Array.isArray(row["aliases"]) ? row["aliases"].map(String) : [],
  };
}

/**
 * Format an honest, canonical location label for cards, popups and detail headers.
 * Never defaults to "Nigeria" when location fields are absent.
 */
export function formatCanonicalPlaceLabel(parts: {
  locality?: string | null;
  city?: string | null;
  metro?: string | null;
  region?: string | null;
  country?: string | null;
  countryCode?: string | null;
}): string {
  const seen = new Set<string>();
  const ordered: string[] = [];

  const pushUnique = (val: string | null | undefined) => {
    const clean = (val ?? "").trim();
    if (!clean) return;
    const key = clean.toLowerCase();
    if (seen.has(key)) return;
    seen.add(key);
    ordered.push(clean);
  };

  pushUnique(parts.locality);
  pushUnique(parts.city);
  if (parts.metro) {
    pushUnique(parts.metro);
  } else if (!parts.city && parts.region) {
    pushUnique(parts.region);
  }
  if (ordered.length < 2) {
    pushUnique(parts.region);
  }
  if (!parts.metro || ordered.length < 2) {
    pushUnique(parts.country || parts.countryCode);
  }

  return ordered.slice(0, 3).join(", ");
}

/**
 * Slugify text identically to SQL public.geo_slugify for client/server alignment.
 */
export function geoSlugify(text: string): string {
  return text
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "");
}
