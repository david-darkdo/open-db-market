export interface DiversifiableItem {
  id: string;
  sellerKey: string;
  categoryKey: string;
  subcategoryKey?: string | null;
  baseScore?: number;
  qualityScore?: number;
  freshnessTimestamp?: string | null;
  publishedAt?: string | null;
  isVerifiedSeller?: boolean;
  locationTier?: number | null;
  distanceKm?: number | null;
  planWeight?: number | null;
  visibilityMultiplier?: number | null;
  isPromoted?: boolean | null;
  visibilityTier?: string | null;
}

export interface DiscoveryCandidate {
  id: string;
  kind?: 'product' | 'service';
  seller_id?: string | null;
  seller_name?: string | null;
  seller_slug?: string | null;
  category_id?: string | null;
  category_name?: string | null;
  subcategory_id?: string | null;
  subcategory_name?: string | null;
  title?: string | null;
  description?: string | null;
  created_at?: string | null;
  last_refreshed_at?: string | null;
  baseScore?: number | null;
  qualityScore?: number | null;
  isVerifiedSeller?: boolean | null;
  location_tier?: number | null;
  distance_km?: number | null;
}

export interface DiversificationConfig {
  /** Target distinct other sellers before repeating a seller when inventory permits (default: 10) */
  sellerCooldownTarget?: number;
  /** Maximum items from the same seller within a short rolling window of 8 items when other sellers exist (default: 2) */
  maxPerSellerInShortWindow?: number;
  /** Target distinct categories before repeating a category when inventory permits (default: 6) */
  categoryCooldownTarget?: number;
  /** Maximum items from the same category within a rolling window of 8 items when other categories exist (default: 2) */
  maxPerCategoryInWindow?: number;
  /** Deterministic session/request seed so pagination is stable while feeds stay fresh */
  seed?: string;
  /** Seller keys from the tail of the previous page for cross-page continuity */
  priorSellerKeys?: string[];
  /** Category keys from the tail of the previous page for cross-page continuity */
  priorCategoryKeys?: string[];
  /** Item IDs already emitted on previous pages to guarantee zero duplicates */
  excludeIds?: Iterable<string>;
  /** Whether to preserve strong search relevance ordering more strictly than open-feed round-robin */
  mode?: 'feed' | 'category' | 'search' | 'recommendations';
  /** Feed context (e.g. 'home_product_feed', 'category_feed') */
  context?: string;
}

export interface DiscoveryCursorPayload {
  page: number;
  seed: string;
  tailSellers: string[];
  tailCategories: string[];
  seenIds: string[];
}

export interface ParsedSearchLocationHint {
  matchedText: string;
  countryCode?: string;
  countryName?: string;
  stateName?: string;
  cityName?: string;
}

export interface NormalizedSearchQuery {
  raw: string;
  normalized: string;
  cleanedQuery: string;
  tokens: string[];
  dimensions: string[];
  canonicalDimension: string | null;
  expandedTerms: string[];
  expandedQuery: string;
  inferredLocation: string | null;
  parsedLocationHint: ParsedSearchLocationHint | null;
  inferredEntityTab: 'products' | 'services' | 'providers' | 'showrooms' | null;
  hasMeasurement: boolean;
}

export interface CategorySectionQuota {
  categoryKey: string;
  total: number;
  topCount: number;
  middleCount: number;
  extendedCount: number;
}

export interface ThreeSectionAllocationResult<T> {
  stream: T[];
  sections: {
    top: T[];
    middle: T[];
    extended: T[];
  };
  quotas: CategorySectionQuota[];
}
