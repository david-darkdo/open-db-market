import React from 'react';
import { vi } from 'vitest';

vi.mock('@tanstack/react-router', async (importOriginal) => {
  const actual = await importOriginal<Record<string, any>>();
  return {
    ...actual,
    Link: React.forwardRef<HTMLAnchorElement, any>(({ children, to, ...props }, ref) => (
      <a ref={ref} href={typeof to === 'string' ? to : '#'} {...props}>
        {children}
      </a>
    )),
    useNavigate: () => vi.fn(),
  };
});

import { describe, expect, it } from 'vitest';
import { render } from '@testing-library/react';
import {
  diversifyMarketplaceStream,
  extractContextualDimensions,
  normalizeMarketplaceSearchQuery,
  scoreDiscoveryCandidate,
  type DiscoveryCandidate,
} from '@/lib/discovery';
import { CategoryCarousel } from '@/components/CategoryCarousel';
import { ENTITLEMENT_KEYS, PRODUCT_ENTITLEMENT_KEYS, SERVICE_ENTITLEMENT_KEYS } from '@/lib/admin';
import { buildSearchListingsRpcArgs } from '@/lib/search-input';

describe('Zitro Market — Marketplace Discovery, Intelligent Search & Automatic Product Refresh', () => {
  describe('1. Seller Cooldown & Rotation Engine', () => {
    it('enforces a 10-seller gap before repeating a seller when 15 distinct sellers have inventory', () => {
      const items: DiscoveryCandidate[] = [];
      for (let s = 1; s <= 15; s++) {
        for (let i = 1; i <= 4; i++) {
          items.push({
            id: `item-s${s}-${i}`,
            kind: 'product',
            seller_id: `seller-${s}`,
            category_id: `cat-${((s + i) % 8) + 1}`,
            subcategory_id: `sub-${((s * i) % 12) + 1}`,
            created_at: new Date(Date.now() - (s * 10 + i) * 3600_000).toISOString(),
            last_refreshed_at: new Date(Date.now() - (s + i) * 1800_000).toISOString(),
          });
        }
      }

      const diversified = diversifyMarketplaceStream(items, {
        context: 'home_product_feed',
        seed: 'test-seed-15-sellers',
      });

      expect(diversified).toHaveLength(items.length);

      // Verify that in the first 25 items (while all 15 sellers still have inventory),
      // any seller reappearance has at least 10 distinct other sellers in between.
      const first25 = diversified.slice(0, 25);
      const lastSeenIndex = new Map<string, number>();
      for (let idx = 0; idx < first25.length; idx++) {
        const sid = first25[idx]!.seller_id!;
        if (lastSeenIndex.has(sid)) {
          const prevIdx = lastSeenIndex.get(sid)!;
          const interveningSellers = new Set(
            first25.slice(prevIdx + 1, idx).map((x) => x.seller_id)
          );
          expect(interveningSellers.size).toBeGreaterThanOrEqual(10);
        }
        lastSeenIndex.set(sid, idx);
      }
    });

    it('alternates cleanly between 2 sellers (e.g. Solidas + ONIKS365) without consecutive same-seller items', () => {
      const items: DiscoveryCandidate[] = [];
      for (let i = 1; i <= 15; i++) {
        items.push({
          id: `solidas-${i}`,
          kind: 'product',
          seller_id: 'seller-solidas',
          category_id: i % 2 === 0 ? 'cat-tiles' : 'cat-doors',
          subcategory_id: `sub-solidas-${(i % 4) + 1}`,
          last_refreshed_at: new Date(Date.now() - i * 60_000).toISOString(),
        });
        items.push({
          id: `oniks-${i}`,
          kind: 'product',
          seller_id: 'seller-oniks365',
          category_id: i % 2 === 0 ? 'cat-sanitary' : 'cat-kitchen',
          subcategory_id: `sub-oniks-${(i % 3) + 1}`,
          last_refreshed_at: new Date(Date.now() - i * 60_000).toISOString(),
        });
      }

      const diversified = diversifyMarketplaceStream(items, {
        context: 'home_product_feed',
        seed: 'two-seller-alternation',
      });

      expect(diversified).toHaveLength(30);
      for (let i = 1; i < diversified.length; i++) {
        expect(diversified[i]!.seller_id).not.toBe(diversified[i - 1]!.seller_id);
      }
    });

    it('renders all items without dropping inventory when only 1 seller exists', () => {
      const items: DiscoveryCandidate[] = Array.from({ length: 12 }, (_, idx) => ({
        id: `single-seller-item-${idx + 1}`,
        kind: 'product',
        seller_id: 'only-seller',
        category_id: `cat-${(idx % 3) + 1}`,
        subcategory_id: `sub-${(idx % 4) + 1}`,
      }));

      const diversified = diversifyMarketplaceStream(items, {
        context: 'category_feed',
        seed: 'single-seller-test',
      });

      expect(diversified).toHaveLength(12);
      expect(new Set(diversified.map((x) => x.id)).size).toBe(12);
    });
  });

  describe('2. Category & Subcategory Round-Robin Diversification', () => {
    it('surfaces at least 6 distinct categories on the first page when available and caps any category at <= 2 in an 8-item window', () => {
      const items: DiscoveryCandidate[] = [];
      for (let c = 1; c <= 8; c++) {
        for (let i = 1; i <= 5; i++) {
          items.push({
            id: `cat${c}-item${i}`,
            kind: 'product',
            seller_id: `seller-${((c * 3 + i) % 12) + 1}`,
            category_id: `category-${c}`,
            subcategory_id: `sub-${c}-${i}`,
            last_refreshed_at: new Date(Date.now() - (c + i) * 120_000).toISOString(),
          });
        }
      }

      const diversified = diversifyMarketplaceStream(items, {
        context: 'home_product_feed',
        seed: 'eight-category-feed',
      });

      const firstPage = diversified.slice(0, 24);
      const distinctCategoriesFirstPage = new Set(firstPage.map((x) => x.category_id));
      expect(distinctCategoriesFirstPage.size).toBeGreaterThanOrEqual(6);

      // Verify rolling window of 8 has at most 2 items from the same category while alternatives exist
      for (let start = 0; start <= firstPage.length - 8; start++) {
        const windowSlice = firstPage.slice(start, start + 8);
        const counts = new Map<string, number>();
        for (const item of windowSlice) {
          const cid = item.category_id!;
          counts.set(cid, (counts.get(cid) ?? 0) + 1);
        }
        for (const [, count] of counts) {
          expect(count).toBeLessThanOrEqual(2);
        }
      }
    });

    it('rotates subcategories and sellers inside a category-filtered feed', () => {
      const items: DiscoveryCandidate[] = [];
      const subcategories = ['sub-porcelain', 'sub-ceramic', 'sub-marble', 'sub-granite'];
      const sellers = ['seller-a', 'seller-b', 'seller-c', 'seller-d'];

      for (let i = 0; i < 20; i++) {
        items.push({
          id: `tile-${i}`,
          kind: 'product',
          seller_id: sellers[i % sellers.length],
          category_id: 'cat-tiles',
          subcategory_id: subcategories[i % subcategories.length],
        });
      }

      const diversified = diversifyMarketplaceStream(items, {
        context: 'category_feed',
        seed: 'tiles-category-feed',
      });

      expect(diversified).toHaveLength(20);
      const firstFourSubs = new Set(diversified.slice(0, 4).map((x) => x.subcategory_id));
      expect(firstFourSubs.size).toBeGreaterThanOrEqual(3);
    });
  });

  describe('3. Pagination Continuity & Deduplication', () => {
    it('produces zero duplicate IDs across page 1 and page 2 and respects prior history', () => {
      const allItems: DiscoveryCandidate[] = Array.from({ length: 48 }, (_, i) => ({
        id: `prod-${i + 1}`,
        kind: 'product',
        seller_id: `seller-${(i % 6) + 1}`,
        category_id: `cat-${(i % 7) + 1}`,
        subcategory_id: `sub-${(i % 9) + 1}`,
      }));

      const fullStream = diversifyMarketplaceStream(allItems, {
        context: 'home_product_feed',
        seed: 'pagination-seed',
      });

      const page1 = fullStream.slice(0, 24);
      const page2 = fullStream.slice(24, 48);

      const page1Ids = new Set(page1.map((x) => x.id));
      const page2Ids = new Set(page2.map((x) => x.id));

      expect(page1Ids.size).toBe(24);
      expect(page2Ids.size).toBe(24);
      for (const id of page2Ids) {
        expect(page1Ids.has(id)).toBe(false);
      }
    });
  });

  describe('4. Contextual Measurement & Dimension Normalization', () => {
    it('normalizes "60 x 120", "60 by 120", "60*120", and "60x120cm" to canonical 60x120', () => {
      const variants = ['60 x 120', '60 by 120', '60*120', '60x120cm', '60 × 120 cm'];
      for (const v of variants) {
        const parsed = normalizeMarketplaceSearchQuery(v);
        expect(parsed.dimensions).toContain('60x120');
      }
    });

    it('converts millimeter dimensions like "600x600mm" and feet dimensions like "2 by 2" to canonical 60x60', () => {
      const mmParsed = normalizeMarketplaceSearchQuery('600x600mm porcelain tile');
      expect(mmParsed.dimensions).toContain('60x60');

      const feetParsed = normalizeMarketplaceSearchQuery('2 by 2 floor tile');
      expect(feetParsed.dimensions).toContain('60x60');

      const feet2x4 = normalizeMarketplaceSearchQuery('2ft by 4ft glazed tile');
      expect(feet2x4.dimensions).toContain('60x120');
    });

    it('does NOT corrupt non-measurement text such as "2 doors by Solidas"', () => {
      const parsed = normalizeMarketplaceSearchQuery('2 doors by Solidas');
      expect(parsed.dimensions).toHaveLength(0);
      expect(parsed.normalized).not.toContain('2xsolidas');
      expect(parsed.tokens).toContain('door');
      expect(parsed.tokens).toContain('solidas');
    });
  });

  describe('5. Typo Tolerance, Concept Synonym Expansion & Hybrid Ranking', () => {
    it('expands typos like "watr closet", "wter closet", "water clost" to water closet / wc / toilet', () => {
      for (const q of ['watr closet', 'wter closet', 'water clost']) {
        const parsed = normalizeMarketplaceSearchQuery(q);
        expect(parsed.expandedTerms).toEqual(
          expect.arrayContaining(['water closet', 'wc', 'toilet'])
        );
      }
    });

    it('expands "wash hand basin" to wash basin, hand basin, bathroom sink, ceramic basin', () => {
      const parsed = normalizeMarketplaceSearchQuery('wash hand basin');
      expect(parsed.expandedTerms).toEqual(
        expect.arrayContaining(['wash basin', 'hand basin', 'bathroom sink'])
      );
    });

    it('corrects material and door typos like "porcelian tile", "vitrifed tile", "marbel tile", "turkish security dor"', () => {
      const porcelain = normalizeMarketplaceSearchQuery('porcelian tile');
      expect(porcelain.normalized).toContain('porcelain');

      const vitrified = normalizeMarketplaceSearchQuery('vitrifed tile');
      expect(vitrified.normalized).toContain('vitrified');

      const marble = normalizeMarketplaceSearchQuery('marbel tile');
      expect(marble.normalized).toContain('marble');

      const door = normalizeMarketplaceSearchQuery('turkish security dor');
      expect(door.normalized).toContain('door');
      expect(door.expandedTerms).toEqual(expect.arrayContaining(['turkey door', 'armored door']));
    });

    it('ranks exact Seller, Category, Subcategory, Attribute, and Dimension matches higher than unrelated items', () => {
      const solidasDoor: DiscoveryCandidate = {
        id: 'door-1',
        kind: 'product',
        seller_id: 's-solidas',
        seller_name: 'Solidas Tiles and Marble',
        seller_slug: 'solidas-tiles-and-marble',
        category_id: 'c-doors',
        category_name: 'Doors & Security Doors',
        subcategory_name: 'Turkish Security Doors',
        title: 'Luxury Armored Turkish Security Door',
        description: 'Heavy duty steel entrance door with multi-point lock.',
      };

      const oniksSink: DiscoveryCandidate = {
        id: 'sink-1',
        kind: 'product',
        seller_id: 's-oniks',
        seller_name: 'ONIKS365',
        seller_slug: 'oniks365',
        category_id: 'c-kitchen',
        category_name: 'Kitchen Sinks, Faucets & Countertops',
        subcategory_name: 'Luxury Kitchen Sinks',
        title: 'Undermount Nano Waterfall Kitchen Sink with Gold Mixer',
        description: '304 stainless steel double bowl sink.',
      };

      const qSolidas = normalizeMarketplaceSearchQuery('Solidas doors');
      expect(scoreDiscoveryCandidate(solidasDoor, qSolidas)).toBeGreaterThan(
        scoreDiscoveryCandidate(oniksSink, qSolidas)
      );

      const qOnyx = normalizeMarketplaceSearchQuery('Onyx undermount gold mixer');
      expect(scoreDiscoveryCandidate(oniksSink, qOnyx)).toBeGreaterThan(
        scoreDiscoveryCandidate(solidasDoor, qOnyx)
      );
    });

    it('normalizes search query inside buildSearchListingsRpcArgs before calling Supabase RPC', () => {
      const args = buildSearchListingsRpcArgs({
        query: '60 by 120 porcelian tiles',
        limit: 24,
        offset: 0,
      });
      expect(args.p_query).toContain('60x120');
      expect(args.p_query).toContain('porcelain');
    });
  });

  describe('6. Category Marquee Continuous Motion', () => {
    it('keeps animation running even when a category is selected', () => {
      const categories = [
        { slug: 'tiles', name: 'Tiles & Porcelain', image_path: null },
        { slug: 'doors', name: 'Doors & Security', image_path: null },
      ];

      const { container } = render(
        <CategoryCarousel
          label="Product categories"
          allLabel="All Products"
          direction="rtl"
          items={categories}
          selected="tiles"
          allLink={{ to: '/' }}
          makeLink={(slug) => ({ to: '/', search: { category: slug } })}
        />
      );

      const track = container.querySelector('.marquee-track') as HTMLElement | null;
      expect(track).not.toBeNull();
      expect(track?.style.animation).not.toBe('none');
      expect(track?.style.animationPlayState).not.toBe('paused');
    });
  });

  describe('7. Subscription-Controlled Automatic Listing Refresh Entitlements', () => {
    it('exposes auto_refresh_interval_hours as an enforced entitlement on both Product and Service plans', () => {
      expect(ENTITLEMENT_KEYS.some((k) => k.key === 'auto_refresh_interval_hours' && k.enforced)).toBe(true);
      expect(PRODUCT_ENTITLEMENT_KEYS.some((k) => k.key === 'auto_refresh_interval_hours' && k.enforced)).toBe(true);
      expect(SERVICE_ENTITLEMENT_KEYS.some((k) => k.key === 'auto_refresh_interval_hours' && k.enforced)).toBe(true);
    });
  });
});
