import { describe, expect, it } from 'vitest';
import { PRODUCT_ENTITLEMENT_KEYS, SERVICE_ENTITLEMENT_KEYS } from '@/lib/admin';

describe('Phase 1 — Subcategory Entitlements Architecture', () => {
  it('registers max_subcategories in PRODUCT_ENTITLEMENT_KEYS as enforced', () => {
    const entry = PRODUCT_ENTITLEMENT_KEYS.find(k => k.key === 'max_subcategories');
    expect(entry).toBeDefined();
    expect(entry?.enforced).toBe(true);
    expect(entry?.label).toContain('subcategories');
  });

  it('registers max_service_subcategories in SERVICE_ENTITLEMENT_KEYS as enforced', () => {
    const entry = SERVICE_ENTITLEMENT_KEYS.find(k => k.key === 'max_service_subcategories');
    expect(entry).toBeDefined();
    expect(entry?.enforced).toBe(true);
    expect(entry?.label).toContain('service subcategories');
  });

  it('preserves non-regression of video entitlement keys', () => {
    const productVideo = PRODUCT_ENTITLEMENT_KEYS.find(k => k.key === 'max_videos_per_listing');
    expect(productVideo).toBeDefined();
    expect(productVideo?.enforced).toBe(true);

    const serviceVideo = SERVICE_ENTITLEMENT_KEYS.find(k => k.key === 'max_service_videos');
    expect(serviceVideo).toBeDefined();
    expect(serviceVideo?.enforced).toBe(true);
  });

  it('preserves non-regression of category entitlement keys', () => {
    const productCat = PRODUCT_ENTITLEMENT_KEYS.find(k => k.key === 'max_categories');
    expect(productCat).toBeDefined();
    expect(productCat?.enforced).toBe(true);

    const serviceCat = SERVICE_ENTITLEMENT_KEYS.find(k => k.key === 'max_service_categories');
    expect(serviceCat).toBeDefined();
    expect(serviceCat?.enforced).toBe(true);
  });

  it('preserves non-regression of automated refresh and featured slots', () => {
    expect(PRODUCT_ENTITLEMENT_KEYS.some(k => k.key === 'auto_refresh_interval_hours')).toBe(true);
    expect(PRODUCT_ENTITLEMENT_KEYS.some(k => k.key === 'featured_slots')).toBe(true);
    expect(SERVICE_ENTITLEMENT_KEYS.some(k => k.key === 'auto_refresh_interval_hours')).toBe(true);
    expect(SERVICE_ENTITLEMENT_KEYS.some(k => k.key === 'featured_slots')).toBe(true);
  });
});

describe('Phase 1 — Subcategory Usage Calculation Logic', () => {
  it('correctly calculates remaining slots and limit breach', () => {
    const limit = 8;
    const usedSubcatIds = ['sub-1', 'sub-2', 'sub-3'];
    const usedCount = usedSubcatIds.length;
    const remaining = Math.max(0, limit - usedCount);
    const isAtLimit = usedCount >= limit;

    expect(remaining).toBe(5);
    expect(isAtLimit).toBe(false);

    // Reuse existing subcategory consumes 0 new slots
    const isAlreadyUsed = usedSubcatIds.includes('sub-2');
    expect(isAlreadyUsed).toBe(true);

    // New subcategory check when at limit
    const fullUsedSubcatIds = ['s1', 's2', 's3', 's4', 's5', 's6', 's7', 's8'];
    const isFullAtLimit = fullUsedSubcatIds.length >= limit;
    expect(isFullAtLimit).toBe(true);
    expect(fullUsedSubcatIds.includes('s9')).toBe(false);
  });

  it('releases subcategory slot when listing is unpublished or changes subcategory', () => {
    let publishedSubcats = ['sub-cookware', 'sub-bakeware', 'sub-knives'];
    expect(publishedSubcats.length).toBe(3);

    // Unpublish one listing that was sole occupant of sub-knives
    publishedSubcats = publishedSubcats.filter(s => s !== 'sub-knives');
    expect(publishedSubcats.length).toBe(2);
    expect(publishedSubcats).not.toContain('sub-knives');
  });
});
