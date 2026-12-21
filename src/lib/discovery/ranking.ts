import type { DiscoveryCandidate, DiversifiableItem, NormalizedSearchQuery } from './types';
import { normalizeMarketplaceSearchQuery } from './query-normalizer';

/**
 * Deterministic string hash in [0, 1) using FNV-1a 32-bit algorithm.
 * Ensures reproducible session-seeded exploration across pages without arbitrary random jumps.
 */
export function deterministicUnitHash(seed: string, itemId: string): number {
  const input = `${seed}::${itemId}`;
  let hash = 2166136261;
  for (let i = 0; i < input.length; i++) {
    hash ^= input.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  return (hash >>> 0) / 4294967296;
}

/**
 * Compute bounded freshness boost from `last_discovery_refresh_at` or `published_at`.
 * Smoothly decays over 12-hour half-lives so newly published or refreshed products
 * receive a fair visibility lift without permanently dominating the feed.
 */
export function computeFreshnessScore(timestampIso: string | null | undefined, nowMs: number = Date.now()): number {
  if (!timestampIso) return 1.0;
  const parsed = Date.parse(timestampIso);
  if (Number.isNaN(parsed)) return 1.0;
  const ageHours = Math.max(0, (nowMs - parsed) / (1000 * 60 * 60));
  // 12-hour half-life curve in range [0.5, 4.5]
  return 0.5 + 4.0 / (1.0 + ageHours / 12.0);
}

/**
 * Compute composite candidate score before round-robin diversification.
 */
export function computeCandidateDiscoveryScore(
  item: DiversifiableItem,
  options: {
    seed?: string;
    isSearchQuery?: boolean;
    nowMs?: number;
  } = {}
): number {
  const seed = options.seed || 'zitro-default-seed';
  const nowMs = options.nowMs ?? Date.now();
  const baseScore = typeof item.baseScore === 'number' && !Number.isNaN(item.baseScore) ? item.baseScore : 1.0;
  const qualityBonus = Math.min(10, Math.max(0, item.qualityScore ?? 6)) * 0.35;
  const freshnessBonus = computeFreshnessScore(item.freshnessTimestamp ?? item.publishedAt, nowMs);
  const verifiedBonus = item.isVerifiedSeller ? 0.6 : 0;
  const explorationJitter = deterministicUnitHash(seed, item.id) * (options.isSearchQuery ? 0.85 : 2.2);
  const visMult = typeof item.visibilityMultiplier === 'number' && Number.isFinite(item.visibilityMultiplier)
    ? Math.max(0.05, Math.min(8.0, item.visibilityMultiplier))
    : 1.0;
  const promotedBonus = item.isPromoted ? 25.0 : 0;

  if (options.isSearchQuery) {
    // In search mode, relevance (baseScore) leads, while freshness + quality + deterministic exploration break ties
    return (baseScore + qualityBonus * 0.5 + freshnessBonus * 0.6 + verifiedBonus + explorationJitter) * visMult + promotedBonus;
  }

  // In feed/browse mode, freshness + quality + deterministic session exploration create a lively, balanced feed
  return (baseScore * 0.6 + qualityBonus + freshnessBonus * 1.35 + verifiedBonus + explorationJitter) * visMult + promotedBonus;
}

/**
 * Score a candidate's relevance against a search query across Seller, Category, Subcategory,
 * Title, Description, and Dimensions.
 */
export function scoreDiscoveryCandidate(
  candidate: DiscoveryCandidate,
  query: NormalizedSearchQuery | string
): number {
  const normQuery = typeof query === 'string' ? normalizeMarketplaceSearchQuery(query) : query;
  if (!normQuery) return 0;

  const targetTokens = new Set([
    ...normQuery.tokens,
    ...normQuery.expandedTerms.map((t) => t.toLowerCase()),
    ...normQuery.dimensions,
  ]);

  let score = 0;

  // 1. Exact or partial match in seller name / slug
  const sName = (candidate.seller_name || '').toLowerCase();
  const sSlug = (candidate.seller_slug || '').toLowerCase();
  for (const token of targetTokens) {
    if (sName.includes(token) || sSlug.includes(token)) {
      score += 100;
    }
  }

  // 2. Exact or partial match in category / subcategory
  const cName = (candidate.category_name || '').toLowerCase();
  const subName = (candidate.subcategory_name || '').toLowerCase();
  for (const token of targetTokens) {
    if (cName.includes(token)) score += 50;
    if (subName.includes(token)) score += 60;
  }

  // 3. Match in title
  const title = (candidate.title || '').toLowerCase();
  for (const token of targetTokens) {
    if (title.includes(token)) score += 30;
  }

  // 4. Match in description
  const desc = (candidate.description || '').toLowerCase();
  for (const token of targetTokens) {
    if (desc.includes(token)) score += 10;
  }

  // 5. Match in dimensions
  for (const dim of normQuery.dimensions) {
    if (title.includes(dim) || desc.includes(dim)) {
      score += 40;
    }
  }

  return score;
}
