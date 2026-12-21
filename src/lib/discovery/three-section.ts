import { diversifyMarketplaceStream } from './diversify';
import { computeFreshnessScore, deterministicUnitHash } from './ranking';
import type {
  CategorySectionQuota,
  DiversifiableItem,
  ThreeSectionAllocationResult,
} from './types';

function hashCategoryOrdinal(key: string): number {
  let h = 2166136261;
  for (let i = 0; i < key.length; i++) {
    h ^= key.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return (h >>> 0) % 10;
}

/**
 * Compute deterministic 30% / 30% / 40% section counts (top, middle, extended)
 * for any single category cohort of size N >= 1 without duplicating or losing items.
 */
export function computeCategorySectionQuotas(
  total: number,
  categoryKey: string,
  smallCategorySlotIndex = 0
): {
  total: number;
  top: number;
  middle: number;
  extended: number;
  topCount: number;
  middleCount: number;
  extendedCount: number;
} {
  if (total <= 0)
    return {
      total: 0,
      top: 0,
      middle: 0,
      extended: 0,
      topCount: 0,
      middleCount: 0,
      extendedCount: 0,
    };

  let top = Math.floor(total * 0.3);
  let middle = Math.floor(total * 0.3);
  let extended = Math.floor(total * 0.4);
  let remainder = total - (top + middle + extended);

  if (remainder > 0) {
    // For tiny cohorts (1-2 items), deterministically rotate singletons across the 30/30/40
    // band buckets (slots 0..2 -> Top, 3..5 -> Middle, 6..9 -> Extended) so small
    // categories participate equitably without clustering only at the bottom or top.
    if (total === 1) {
      const band = (hashCategoryOrdinal(categoryKey) + smallCategorySlotIndex) % 10;
      if (band < 3) top += 1;
      else if (band < 6) middle += 1;
      else extended += 1;
      remainder = 0;
    } else {
      const fracs = [
        { bucket: 'extended' as const, frac: total * 0.4 - extended },
        { bucket: 'top' as const, frac: total * 0.3 - top },
        { bucket: 'middle' as const, frac: total * 0.3 - middle },
      ].sort((a, b) => b.frac - a.frac);

      for (let i = 0; i < remainder; i++) {
        const target = fracs[i % fracs.length]!.bucket;
        if (target === 'top') top += 1;
        else if (target === 'middle') middle += 1;
        else extended += 1;
      }
    }
  }

  return {
    total,
    top,
    middle,
    extended,
    topCount: top,
    middleCount: middle,
    extendedCount: extended,
  };
}

/**
 * Zitro Market Three-Section (30% / 30% / 40%) Category Distribution Engine.
 *
 * Divides every category's eligible inventory proportionally:
 *   - Section 1 (Top Discovery):      30% of each category's cohort
 *   - Section 2 (Middle Discovery):   30% of each category's cohort
 *   - Section 3 (Extended Discovery): 40% of each category's cohort
 *
 * Inside each section, categories and sellers are interleaved via `diversifyMarketplaceStream`
 * with seller cooldown and category diversity constraints, carrying trailing seller/category
 * histories cleanly across section boundaries so zero items repeat or cluster.
 */
export function allocateThreeSectionDiscoveryPool<T>(
  items: T[],
  getMeta: (item: T) => DiversifiableItem,
  options: {
    seed?: string;
    isSingleCategory?: boolean;
    sellerCooldownTarget?: number;
    categoryCooldownTarget?: number;
    maxPerSellerInShortWindow?: number;
    maxPerCategoryInWindow?: number;
    excludeIds?: Iterable<string>;
  } = {}
): ThreeSectionAllocationResult<T> {
  if (!items || items.length === 0) {
    return { stream: [], sections: { top: [], middle: [], extended: [] }, quotas: [] };
  }

  const seed = options.seed || 'zitro-30-30-40';
  const excluded = new Set<string>(options.excludeIds ?? []);
  const seen = new Set<string>();
  const nowMs = Date.now();

  type ScoredEntry = {
    raw: T;
    meta: DiversifiableItem;
    cohortKey: string;
    rankScore: number;
  };

  const buckets = new Map<string, ScoredEntry[]>();

  for (const raw of items) {
    const meta = getMeta(raw);
    if (!meta || !meta.id || excluded.has(meta.id) || seen.has(meta.id)) continue;
    seen.add(meta.id);

    const catKey = (meta.categoryKey || 'uncategorized').toLowerCase().trim();
    const subKey = meta.subcategoryKey ? meta.subcategoryKey.toLowerCase().trim() : null;
    const cohortKey = options.isSingleCategory ? subKey || catKey : catKey;

    const locTier = meta.locationTier ?? 6;
    const locTierBonus = (7 - Math.min(6, Math.max(1, locTier))) * 18.0;
    const distBonus =
      meta.distanceKm !== null && meta.distanceKm !== undefined && Number.isFinite(meta.distanceKm)
        ? 10.0 / (1.0 + Math.max(0, meta.distanceKm) / 25.0)
        : 0;
    const qualityBonus = Math.min(10, Math.max(0, meta.qualityScore ?? 6)) * 0.45;
    const freshnessBonus = computeFreshnessScore(meta.freshnessTimestamp ?? meta.publishedAt, nowMs);
    const verifiedBonus = meta.isVerifiedSeller ? 0.8 : 0;
    const boundedPlanBonus = Math.min(2.0, Math.max(0, meta.planWeight ?? 0));
    const jitter = deterministicUnitHash(seed, meta.id) * 1.8;
    const visMult = typeof meta.visibilityMultiplier === 'number' && Number.isFinite(meta.visibilityMultiplier)
      ? Math.max(0.05, Math.min(8.0, meta.visibilityMultiplier))
      : 1.0;
    const promotedBoost = meta.isPromoted ? 25.0 : 0;

    const rawScore =
      locTierBonus +
      distBonus +
      (meta.baseScore ?? 1) * 0.5 +
      qualityBonus +
      freshnessBonus * 1.3 +
      verifiedBonus +
      boundedPlanBonus +
      jitter;

    const rankScore = rawScore * visMult + promotedBoost;

    const arr = buckets.get(cohortKey) ?? [];
    arr.push({
      raw,
      meta: {
        ...meta,
        categoryKey: catKey,
        subcategoryKey: subKey,
        baseScore: rankScore,
      },
      cohortKey,
      rankScore,
    });
    buckets.set(cohortKey, arr);
  }

  const topPool: ScoredEntry[] = [];
  const middlePool: ScoredEntry[] = [];
  const extendedPool: ScoredEntry[] = [];
  const quotas: CategorySectionQuota[] = [];

  let smallCatIdx = 0;
  const sortedKeys = Array.from(buckets.keys()).sort();

  for (const key of sortedKeys) {
    const cohort = buckets.get(key)!;
    cohort.sort((a, b) => {
      if (b.rankScore !== a.rankScore) return b.rankScore - a.rankScore;
      return a.meta.id.localeCompare(b.meta.id);
    });

    const isSingleton = cohort.length === 1;
    const q = computeCategorySectionQuotas(cohort.length, key, isSingleton ? smallCatIdx++ : 0);

    quotas.push({
      categoryKey: key,
      total: cohort.length,
      topCount: q.top,
      middleCount: q.middle,
      extendedCount: q.extended,
    });

    const slice1 = cohort.slice(0, q.top);
    const slice2 = cohort.slice(q.top, q.top + q.middle);
    const slice3 = cohort.slice(q.top + q.middle);

    topPool.push(...slice1);
    middlePool.push(...slice2);
    extendedPool.push(...slice3);
  }

  const diversifyConfig = {
    mode: options.isSingleCategory ? ('category' as const) : ('feed' as const),
    sellerCooldownTarget: options.sellerCooldownTarget ?? 10,
    maxPerSellerInShortWindow: options.maxPerSellerInShortWindow ?? 2,
    categoryCooldownTarget: options.categoryCooldownTarget ?? 6,
    maxPerCategoryInWindow: options.maxPerCategoryInWindow ?? 2,
  };

  const toMeta = (entry: ScoredEntry): DiversifiableItem => entry.meta;

  const topEntries = diversifyMarketplaceStream(topPool, toMeta, {
    ...diversifyConfig,
    seed: `${seed}:sec1`,
  });

  const tail1Sellers = topEntries.slice(-12).map((e) => e.meta.sellerKey);
  const tail1Cats = topEntries.slice(-8).map((e) => e.cohortKey);

  const middleEntries = diversifyMarketplaceStream(middlePool, toMeta, {
    ...diversifyConfig,
    seed: `${seed}:sec2`,
    priorSellerKeys: tail1Sellers,
    priorCategoryKeys: tail1Cats,
  });

  const combined12 = [...topEntries, ...middleEntries];
  const tail2Sellers = combined12.slice(-12).map((e) => e.meta.sellerKey);
  const tail2Cats = combined12.slice(-8).map((e) => e.cohortKey);

  const extendedEntries = diversifyMarketplaceStream(extendedPool, toMeta, {
    ...diversifyConfig,
    seed: `${seed}:sec3`,
    priorSellerKeys: tail2Sellers,
    priorCategoryKeys: tail2Cats,
  });

  const top = topEntries.map((e) => e.raw);
  const middle = middleEntries.map((e) => e.raw);
  const extended = extendedEntries.map((e) => e.raw);

  return {
    stream: [...top, ...middle, ...extended],
    sections: { top, middle, extended },
    quotas,
  };
}
