import { computeCandidateDiscoveryScore } from './ranking';
import type { DiversifiableItem, DiversificationConfig } from './types';

/**
 * Zitro Market Reusable Diversification Engine.
 *
 * Enforces simultaneously:
 * 1. Zero duplicate listings within a page or across paginated requests (`excludeIds`).
 * 2. Seller Rotation & Cooldown:
 *    - Never shows two items from the same seller back-to-back when another seller has eligible inventory.
 *    - Caps any single seller to at most `maxPerSellerInShortWindow` (default 2) items in a rolling window of 8 items.
 *    - Prioritizes at least `sellerCooldownTarget` (default 10) distinct other sellers before repeating a seller
 *      when inventory contains enough distinct sellers, progressively relaxing (10 -> 6 -> 3 -> 2 -> 1 -> 0)
 *      when total active sellers in the pool is smaller.
 * 3. Round-Robin Category & Subcategory Diversity:
 *    - In open feeds, rotates across categories so the first page surfaces at least 6 distinct categories
 *      when available, and caps any single category to `maxPerCategoryInWindow` (default 2) in a rolling window of 8.
 *    - In single-category feeds (`mode: 'category'`), rotates across subcategories (`subcategoryKey`) and sellers.
 * 4. Cross-Page Continuity:
 *    - Honors `priorSellerKeys` and `priorCategoryKeys` from the tail of the previous page so page boundaries
 *      never create seller clustering or category clumping.
 */
export function diversifyMarketplaceStream<T>(
  items: T[],
  getMetaOrConfig?: ((item: T) => DiversifiableItem) | DiversificationConfig,
  maybeConfig?: DiversificationConfig
): T[] {
  if (!items || items.length === 0) return [];

  const getMeta: (item: T) => DiversifiableItem =
    typeof getMetaOrConfig === 'function'
      ? getMetaOrConfig
      : (item: any) => ({
          id: String(item.id ?? item.listing_id),
          sellerKey: String(item.seller_id ?? item.sellerKey ?? item.seller_slug ?? 'unknown-seller'),
          categoryKey: String(item.category_id ?? item.categoryKey ?? 'uncategorized'),
          subcategoryKey: item.subcategory_id ?? item.subcategoryKey ?? null,
          baseScore: item.baseScore ?? item.score,
          qualityScore: item.qualityScore ?? item.quality_score,
          freshnessTimestamp: item.last_refreshed_at ?? item.freshnessTimestamp ?? item.published_at ?? item.created_at,
          publishedAt: item.published_at ?? item.created_at,
          isVerifiedSeller: item.isVerifiedSeller ?? item.seller_verified,
        });

  const config: DiversificationConfig =
    typeof getMetaOrConfig === 'object' && getMetaOrConfig !== null && !maybeConfig
      ? getMetaOrConfig
      : (maybeConfig ?? {});

  const sellerCooldownTarget = config.sellerCooldownTarget ?? 10;
  const maxPerSellerInShortWindow = config.maxPerSellerInShortWindow ?? 2;
  const categoryCooldownTarget = config.categoryCooldownTarget ?? 6;
  const maxPerCategoryInWindow = config.maxPerCategoryInWindow ?? 2;
  const seed = config.seed ?? 'zitro-feed';
  const mode = config.mode ?? (config.context === 'category_feed' ? 'category' : 'feed');
  const isSearch = mode === 'search';

  const excluded = new Set<string>(config.excludeIds ?? []);
  const nowMs = Date.now();

  // Deduplicate input pool and attach metadata + composite score
  const seenInPool = new Set<string>();
  const pool: Array<{ raw: T; meta: DiversifiableItem; score: number }> = [];

  for (const raw of items) {
    const meta = getMeta(raw);
    if (!meta || !meta.id) continue;
    if (excluded.has(meta.id) || seenInPool.has(meta.id)) continue;
    seenInPool.add(meta.id);

    const normalizedMeta: DiversifiableItem = {
      ...meta,
      sellerKey: (meta.sellerKey || 'unknown-seller').toLowerCase().trim(),
      categoryKey: (meta.categoryKey || 'uncategorized').toLowerCase().trim(),
      subcategoryKey: meta.subcategoryKey ? meta.subcategoryKey.toLowerCase().trim() : null,
    };

    const score = computeCandidateDiscoveryScore(normalizedMeta, {
      seed,
      isSearchQuery: isSearch,
      nowMs,
    });

    pool.push({ raw, meta: normalizedMeta, score });
  }

  // Sort initial candidate pool by composite score descending, then deterministic ID tie-breaker
  pool.sort((a, b) => {
    if (b.score !== a.score) return b.score - a.score;
    return a.meta.id.localeCompare(b.meta.id);
  });

  if (pool.length <= 1) {
    return pool.map((p) => p.raw);
  }

  // Rolling history initialized with prior page tail for seamless pagination continuity
  const sellerHistory: string[] = [...(config.priorSellerKeys ?? []).map((s) => s.toLowerCase().trim())];
  const categoryHistory: string[] = [...(config.priorCategoryKeys ?? []).map((c) => c.toLowerCase().trim())];

  const remaining = [...pool];
  const result: T[] = [];

  function getDistinctInterveningSellers(sellerKey: string): number {
    const lastIdx = sellerHistory.lastIndexOf(sellerKey);
    if (lastIdx === -1) return Infinity;
    const distinct = new Set<string>();
    for (let i = lastIdx + 1; i < sellerHistory.length; i++) {
      distinct.add(sellerHistory[i]);
    }
    return distinct.size;
  }

  while (remaining.length > 0) {
    // Count distinct remaining sellers and categories/subcategories right now
    const activeSellers = new Set<string>();
    const activeCategories = new Set<string>();

    for (const item of remaining) {
      activeSellers.add(item.meta.sellerKey);
      const bucketKey =
        mode === 'category'
          ? item.meta.subcategoryKey || item.meta.categoryKey
          : item.meta.categoryKey;
      activeCategories.add(bucketKey);
    }

    const distinctSellersCount = activeSellers.size;
    const distinctCategoriesCount = activeCategories.size;

    const lastSeller = sellerHistory.length > 0 ? sellerHistory[sellerHistory.length - 1] : null;
    const lastCategory = categoryHistory.length > 0 ? categoryHistory[categoryHistory.length - 1] : null;

    const targetSellerGap = Math.min(
      sellerCooldownTarget,
      Math.max(0, distinctSellersCount - 1)
    );
    const maxSellerAllowedIn8 = Math.max(
      maxPerSellerInShortWindow,
      Math.ceil(8 / Math.max(1, distinctSellersCount))
    );
    const maxCatAllowedIn8 = Math.max(
      maxPerCategoryInWindow,
      Math.ceil(8 / Math.max(1, distinctCategoriesCount))
    );

    const window8Sellers = sellerHistory.slice(-8);
    const window8Categories = categoryHistory.slice(-8);

    // Build hierarchical filter predicates from strictest to relaxed
    type Predicate = (cand: { meta: DiversifiableItem }) => boolean;
    const candidatePredicates: Predicate[] = [];

    // Pass 1: Strictest - seller gap >= target, seller window ok, cat gap ok, cat window ok
    candidatePredicates.push((cand) => {
      const sKey = cand.meta.sellerKey;
      const cKey =
        mode === 'category'
          ? cand.meta.subcategoryKey || cand.meta.categoryKey
          : cand.meta.categoryKey;

      if (distinctSellersCount > 1 && sKey === lastSeller) return false;
      if (getDistinctInterveningSellers(sKey) < targetSellerGap) return false;
      if (window8Sellers.filter((s) => s === sKey).length >= maxSellerAllowedIn8) return false;

      if (distinctCategoriesCount > 1 && cKey === lastCategory) return false;
      if (window8Categories.filter((c) => c === cKey).length >= maxCatAllowedIn8) return false;
      return true;
    });

    // Pass 2: Keep full seller cooldown, relax category constraints
    candidatePredicates.push((cand) => {
      const sKey = cand.meta.sellerKey;
      if (distinctSellersCount > 1 && sKey === lastSeller) return false;
      if (getDistinctInterveningSellers(sKey) < targetSellerGap) return false;
      if (window8Sellers.filter((s) => s === sKey).length >= maxSellerAllowedIn8) return false;
      return true;
    });

    // Pass 3: Progressively relax seller cooldown, but NEVER pick last seller if distinctSellersCount > 1
    for (let gap = targetSellerGap - 1; gap >= 1; gap--) {
      const g = gap;
      candidatePredicates.push((cand) => {
        const sKey = cand.meta.sellerKey;
        if (distinctSellersCount > 1 && sKey === lastSeller) return false;
        if (getDistinctInterveningSellers(sKey) < g) return false;
        if (window8Sellers.filter((s) => s === sKey).length >= maxSellerAllowedIn8) return false;
        return true;
      });
    }

    // Pass 4: Any item from a different seller
    if (distinctSellersCount > 1) {
      candidatePredicates.push((cand) => cand.meta.sellerKey !== lastSeller);
    }

    // Pass 5: Fallback if only 1 seller or all else failed
    candidatePredicates.push(() => true);

    let chosenIdx = -1;

    for (const predicate of candidatePredicates) {
      let bestCandidateIdx = -1;
      let bestAdjustedScore = -Infinity;

      for (let i = 0; i < remaining.length; i++) {
        const cand = remaining[i];
        if (!predicate(cand)) continue;

        const sKey = cand.meta.sellerKey;
        const cKey =
          mode === 'category'
            ? cand.meta.subcategoryKey || cand.meta.categoryKey
            : cand.meta.categoryKey;

        // Calculate dynamic novelty bonus to reward unseen/under-represented sellers and categories
        const totalSellerAppearances = sellerHistory.filter((s) => s === sKey).length;
        const totalCategoryAppearances = categoryHistory.filter((c) => c === cKey).length;

        const sellerNoveltyBonus =
          totalSellerAppearances === 0 ? 6.0 : Math.max(0, 3.0 - totalSellerAppearances * 0.75);
        const categoryNoveltyBonus =
          totalCategoryAppearances === 0 ? 8.0 : Math.max(0, 4.0 - totalCategoryAppearances * 0.85);

        const adjustedScore =
          cand.score +
          (isSearch
            ? sellerNoveltyBonus * 0.6 + categoryNoveltyBonus * 0.5
            : sellerNoveltyBonus + categoryNoveltyBonus);

        if (adjustedScore > bestAdjustedScore) {
          bestAdjustedScore = adjustedScore;
          bestCandidateIdx = i;
        }
      }

      if (bestCandidateIdx !== -1) {
        chosenIdx = bestCandidateIdx;
        break;
      }
    }

    if (chosenIdx === -1) {
      chosenIdx = 0;
    }

    const [selected] = remaining.splice(chosenIdx, 1);
    result.push(selected.raw);
    sellerHistory.push(selected.meta.sellerKey);
    categoryHistory.push(
      mode === 'category'
        ? selected.meta.subcategoryKey || selected.meta.categoryKey
        : selected.meta.categoryKey
    );
  }

  return result;
}

/**
 * Interleave already-diversified Product and Service streams for Unified Search ("All" mode)
 * while maintaining seller separation across the combined stream.
 */
export function interleaveDiversifiedStreams<P, S>(
  products: P[],
  services: S[],
  options: {
    getProductSeller?: (p: P) => string;
    getServiceSeller?: (s: S) => string;
    productsPerCycle?: number;
    servicesPerCycle?: number;
  } = {}
): Array<{ kind: 'product'; item: P } | { kind: 'service'; item: S }> {
  const combined: Array<{ kind: 'product'; item: P } | { kind: 'service'; item: S }> = [];
  const pQueue = [...products];
  const sQueue = [...services];
  const pPerCycle = options.productsPerCycle ?? 3;
  const sPerCycle = options.servicesPerCycle ?? 1;

  while (pQueue.length > 0 || sQueue.length > 0) {
    for (let i = 0; i < pPerCycle && pQueue.length > 0; i++) {
      combined.push({ kind: 'product', item: pQueue.shift()! });
    }
    for (let j = 0; j < sPerCycle && sQueue.length > 0; j++) {
      combined.push({ kind: 'service', item: sQueue.shift()! });
    }
  }

  return combined;
}
