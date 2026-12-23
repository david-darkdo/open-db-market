import fs from 'fs';
import path from 'path';
import { describe, expect, it } from 'vitest';
import { parseDbError } from '@/lib/db-errors';
import { computeCandidateDiscoveryScore, allocateThreeSectionDiscoveryPool } from '@/lib/discovery';

function readRepoFile(relPath: string): string {
  return fs.readFileSync(path.resolve(process.cwd(), relPath), 'utf8');
}

describe('Final Economy Activation & Entitlement Integration', () => {
  it('maps category/subcategory enrichment and promotion errors without obsolete upgrade prompts', () => {
    const legacy = parseDbError({ message: 'PLAN_LIMIT: Custom visibility state' });
    expect(legacy.message.toLowerCase()).not.toContain('unpublish a listing or upgrade');

    const catErr = parseDbError({ message: 'ENRICHMENT_CATEGORY_THRESHOLD: Publish at least 6 qualifying products in "Doors"' });
    expect(catErr.message).toContain('6 qualifying products');
    expect(catErr.fields.category).toBeTruthy();

    const subErr = parseDbError({ message: 'ENRICHMENT_SUBCATEGORY_THRESHOLD: Publish at least 3 qualifying items per active subcategory' });
    expect(subErr.message).toContain('3 qualifying items');
    expect(subErr.fields.subcategory).toBeTruthy();

    const budgetErr = parseDbError({ message: 'BUDGET_TOO_LOW: Budget must cover at least 1 click' });
    expect(budgetErr.message).toContain('at least 1 click');

    const readonlyErr = parseDbError({ message: 'FREE_ENTITLEMENT_READONLY: Dimmed free-plan products cannot be edited' });
    expect(readonlyErr.message).toContain('cannot be edited');
  });

  it('orders promoted > paid > protected > 0.10x free discovery items in ranking & 3-section allocator', () => {
    const now = '2026-12-21T02:00:00Z';
    const baseItem = {
      sellerKey: 's1',
      categoryKey: 'doors',
      baseScore: 10,
      qualityScore: 8,
      freshnessTimestamp: now,
      publishedAt: now,
      isVerifiedSeller: true,
    };

    const freeScore = computeCandidateDiscoveryScore({ ...baseItem, id: 'free-1', visibilityMultiplier: 0.1, isPromoted: false }, { seed: 's' });
    const protectedScore = computeCandidateDiscoveryScore({ ...baseItem, id: 'prot-1', visibilityMultiplier: 0.5, isPromoted: false }, { seed: 's' });
    const paidScore = computeCandidateDiscoveryScore({ ...baseItem, id: 'paid-1', visibilityMultiplier: 1.0, isPromoted: false }, { seed: 's' });
    const promotedScore = computeCandidateDiscoveryScore({ ...baseItem, id: 'promo-1', visibilityMultiplier: 2.0, isPromoted: true }, { seed: 's' });

    expect(promotedScore).toBeGreaterThan(paidScore);
    expect(paidScore).toBeGreaterThan(protectedScore);
    expect(protectedScore).toBeGreaterThan(freeScore);

    const alloc = allocateThreeSectionDiscoveryPool(
      [
        { id: 'free-1', seller: 's1', cat: 'doors', mult: 0.1, promoted: false },
        { id: 'paid-1', seller: 's2', cat: 'doors', mult: 1.0, promoted: false },
        { id: 'promo-1', seller: 's3', cat: 'doors', mult: 2.5, promoted: true },
      ],
      (x) => ({
        id: x.id,
        sellerKey: x.seller,
        categoryKey: x.cat,
        visibilityMultiplier: x.mult,
        isPromoted: x.promoted,
        locationTier: 1,
        publishedAt: now,
      })
    );

    expect(alloc.sections.top.map((i) => i.id)).toContain('promo-1');
  });

  it('keeps Campaign Studio and Coin safeguards while allowing owner edits to sleeping inventory', () => {
    const walletSrc = readRepoFile('src/routes/wallet.tsx');
    expect(walletSrc).not.toContain('selected-tier-banner');
    expect(walletSrc).not.toContain('All 20 promotion steps');
    expect(walletSrc).not.toContain('promo-listing-select');
    expect(walletSrc).not.toContain('promo-budget-coins');
    expect(walletSrc).toContain('text-emerald-500');
    expect(walletSrc).toContain('bg-emerald-600');
    expect(walletSrc).toContain('saveAndActivateAccountPromotion');

    const showroomSrc = readRepoFile('src/routes/s.$slug.tsx');
    expect(showroomSrc).toContain('opacity-45');
    expect(showroomSrc).not.toContain('grayscale');
    expect(showroomSrc).not.toContain('OwnerDimmedProducts');

    const productSellerSrc = readRepoFile('src/components/ProductSeller.tsx');
    expect(productSellerSrc).toContain('Edit / review');
    expect(productSellerSrc).not.toContain('Edit locked');

    const svcStudioSrc = readRepoFile('src/components/ServiceStudio.tsx');
    expect(svcStudioSrc).toContain('Edit / Manage Media');
    expect(svcStudioSrc).not.toContain('Edit locked');

    const svcCardSrc = readRepoFile('src/components/ServiceCard.tsx');
    expect(svcCardSrc).toContain('PlanIcon');
    expect(svcCardSrc).toContain('seller_plan_icon_key');

    const webhookSrc = readRepoFile('src/routes/api.webhooks.coin-settlement.ts');
    expect(webhookSrc).toContain('confirm_coin_settlement_webhook');
    expect(webhookSrc).toContain('503');

    const adminCoinsSrc = readRepoFile('src/routes/admin.coins.tsx');
    expect(adminCoinsSrc).toContain('Coin Purchase Automatic Approval');
    expect(adminCoinsSrc).toContain('Mark Bank Verified');
    expect(adminCoinsSrc).toContain('Marketplace Entitlement Transition');

    const publicFnSrc = readRepoFile('src/lib/public.functions.ts');
    expect(publicFnSrc).toContain('.is("quota_paused_at", null)');

    const wizSrc = readRepoFile('src/components/ListingWizard.tsx');
    expect(wizSrc).not.toContain('Plan Limit Reached');
    expect(wizSrc).not.toContain('Catalogue Enrichment:');
  });
});
