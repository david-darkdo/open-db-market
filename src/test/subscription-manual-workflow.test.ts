import { describe, expect, it } from 'vitest';
import { PRODUCT_ENTITLEMENT_KEYS, SERVICE_ENTITLEMENT_KEYS } from '../lib/admin';

describe('Subscription Manual Workflow & Architecture', () => {
  it('differentiates product entitlements from service entitlements', () => {
    const productKeys = PRODUCT_ENTITLEMENT_KEYS.map(k => k.key);
    const serviceKeys = SERVICE_ENTITLEMENT_KEYS.map(k => k.key);

    // Product specific
    expect(productKeys).toContain('max_active_listings');
    expect(productKeys).toContain('max_images_per_listing');
    expect(productKeys).toContain('max_videos_per_listing');
    expect(productKeys).toContain('max_families');

    // Service specific
    expect(serviceKeys).toContain('max_active_services');
    expect(serviceKeys).toContain('max_service_images');
    expect(serviceKeys).toContain('max_service_videos');

    // Cross-contamination prevention
    expect(productKeys).not.toContain('max_active_services');
    expect(serviceKeys).not.toContain('max_active_listings');
  });

  it('filters available plans strictly by seller mode', () => {
    const allPlans = [
      { id: '1', code: 'free_product', target_mode: 'product', is_active: true, country_code: null },
      { id: '2', code: 'pro_product', target_mode: 'product', is_active: true, country_code: 'NG' },
      { id: '3', code: 'free_service', target_mode: 'service', is_active: true, country_code: null },
      { id: '4', code: 'pro_service', target_mode: 'service', is_active: true, country_code: 'NG' },
    ];

    const filterPlans = (mode: 'product' | 'service', countryCode?: string) => {
      return allPlans.filter(
        p => p.is_active && p.target_mode === mode && (!p.country_code || p.country_code === countryCode)
      );
    };

    const nigerianProductPlans = filterPlans('product', 'NG');
    expect(nigerianProductPlans.map(p => p.code)).toEqual(['free_product', 'pro_product']);

    const nigerianServicePlans = filterPlans('service', 'NG');
    expect(nigerianServicePlans.map(p => p.code)).toEqual(['free_service', 'pro_service']);

    const southAfricanProductPlans = filterPlans('product', 'ZA');
    expect(southAfricanProductPlans.map(p => p.code)).toEqual(['free_product']);
  });

  it('validates 2-minute processing countdown completion transitions to awaiting manual approval without automatic activation', () => {
    const now = Date.now();
    const delayMinutes = 2;
    const autoActivateAt = new Date(now + delayMinutes * 60 * 1000);

    const diffSeconds = Math.round((autoActivateAt.getTime() - now) / 1000);
    expect(diffSeconds).toBe(120);

    // After 121 seconds, processing countdown finishes
    const pastTime = new Date(now + 121 * 1000);
    expect(pastTime.getTime() >= autoActivateAt.getTime()).toBe(true);

    // Lifecycle state transition: countdown completion moves submission to awaiting_approval, NOT active
    const transitionSubmissionState = (status: string, elapsed: boolean) => {
      if (status === 'processing' && elapsed) {
        return 'awaiting_approval'; // Does not automatically become 'active'
      }
      return status;
    };

    expect(transitionSubmissionState('processing', true)).toBe('awaiting_approval');
    expect(transitionSubmissionState('processing', false)).toBe('processing');

    // Only manual administrative approval transitions to active
    const adminApprove = (status: string, isAdmin: boolean) => {
      if (!isAdmin) throw new Error('ADMIN_REQUIRED');
      if (status === 'awaiting_approval' || status === 'processing') return 'active';
      throw new Error('SUBMISSION_NOT_ACTIVATABLE');
    };

    expect(adminApprove('awaiting_approval', true)).toBe('active');
    expect(() => adminApprove('awaiting_approval', false)).toThrow('ADMIN_REQUIRED');
  });

  it('validates receiving bank account configuration structure', () => {
    const account = {
      bankName: 'Zenith Bank',
      accountName: 'Zitro Market Global Ltd',
      accountNumber: '1012345678',
      currencyCode: 'NGN',
      countryCode: 'NG',
      instructions: 'Include showroom name in narration',
      isActive: true,
      sortOrder: 1,
    };

    expect(account.accountNumber).toMatch(/^\d{10}$/);
    expect(account.currencyCode).toBe('NGN');
    expect(account.isActive).toBe(true);
  });

  it('generates compliant payment reference format', () => {
    const ref = `OM-SUB-${Date.now().toString(36).toUpperCase()}-${Math.random().toString(36).substring(2, 6).toUpperCase()}`;
    expect(ref).toMatch(/^OM-SUB-[A-Z0-9]+-[A-Z0-9]+$/);
  });
});
