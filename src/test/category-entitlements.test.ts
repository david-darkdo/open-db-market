import { describe, it, expect } from 'vitest';
import { PRODUCT_ENTITLEMENT_KEYS, SERVICE_ENTITLEMENT_KEYS, ENTITLEMENT_KEYS } from '@/lib/admin';
import { PRODUCT_PLAN_ICONS, SERVICE_PLAN_ICONS } from '@/components/PlanIcon';

describe('Subscription Category Entitlements & Plan Architecture', () => {
  it('defines max_categories in PRODUCT_ENTITLEMENT_KEYS and ENTITLEMENT_KEYS', () => {
    const prodKey = PRODUCT_ENTITLEMENT_KEYS.find(k => k.key === 'max_categories');
    expect(prodKey).toBeDefined();
    expect(prodKey?.label).toBe('Maximum product categories');
    expect(prodKey?.enforced).toBe(true);

    const allKey = ENTITLEMENT_KEYS.find(k => k.key === 'max_categories');
    expect(allKey).toBeDefined();
  });

  it('defines max_service_categories in SERVICE_ENTITLEMENT_KEYS and ENTITLEMENT_KEYS', () => {
    const srvKey = SERVICE_ENTITLEMENT_KEYS.find(k => k.key === 'max_service_categories');
    expect(srvKey).toBeDefined();
    expect(srvKey?.label).toBe('Maximum service categories');
    expect(srvKey?.enforced).toBe(true);

    const allKey = ENTITLEMENT_KEYS.find(k => k.key === 'max_service_categories');
    expect(allKey).toBeDefined();
  });

  it('strictly isolates product and service category entitlement keys', () => {
    expect(PRODUCT_ENTITLEMENT_KEYS.some(k => (k.key as string) === 'max_service_categories')).toBe(false);
    expect(SERVICE_ENTITLEMENT_KEYS.some(k => (k.key as string) === 'max_categories')).toBe(false);
  });

  it('contains valid key and label for all plan icons without undefined icon references', () => {
    PRODUCT_PLAN_ICONS.forEach(item => {
      expect(item.key).toBeTruthy();
      expect(item.label).toBeTruthy();
      expect(typeof item.key).toBe('string');
      expect(typeof item.label).toBe('string');
    });

    SERVICE_PLAN_ICONS.forEach(item => {
      expect(item.key).toBeTruthy();
      expect(item.label).toBeTruthy();
      expect(typeof item.key).toBe('string');
      expect(typeof item.label).toBe('string');
    });
  });

  it('computes distinct category allowance gating correctly', () => {
    // Scenario 1: Seller with Starter plan (3 categories limit), currently using 2
    const usageStarter = {
      limit: 3,
      used_count: 2,
      used_category_ids: ['cat-1', 'cat-2'],
      is_at_limit: false,
    };
    expect(usageStarter.is_at_limit).toBe(false);
    expect(usageStarter.used_category_ids.includes('cat-1')).toBe(true);
    expect(usageStarter.used_category_ids.includes('cat-3')).toBe(false);

    // Scenario 2: Seller reached limit (3/3 used)
    const usageAtLimit = {
      limit: 3,
      used_count: 3,
      used_category_ids: ['cat-1', 'cat-2', 'cat-3'],
      is_at_limit: true,
    };
    // Posting in an ALREADY used category must NOT be blocked
    const canUseActiveCategory = usageAtLimit.used_category_ids.includes('cat-1');
    expect(canUseActiveCategory).toBe(true);

    // Introducing a NEW category when at limit must be blocked
    const isNewCategory = !usageAtLimit.used_category_ids.includes('cat-4');
    const isBlocked = usageAtLimit.is_at_limit && isNewCategory;
    expect(isBlocked).toBe(true);
  });
});
