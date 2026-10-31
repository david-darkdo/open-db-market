import { describe, expect, it } from 'vitest';
import { applicableAttributes, attributeError, attributeValueColumns } from '@/lib/catalogue';
import { ADMIN_NAV, ENTITLEMENT_KEYS } from '@/lib/admin';

const base = { id: 'a', category_id: 'c', subcategory_id: null, family_id: null, is_active: true, is_required: false, options: ['Matt', 'Gloss'], min_value: 1, max_value: 10 };

describe('dynamic attributes', () => {
  it('family-scoped attributes take precedence for that family and fall back to category attributes otherwise', () => {
    const rows = [{ ...base, id: 'all', data_type: 'text' }, { ...base, id: 'fam', family_id: 'floor', data_type: 'text' }];
    expect(applicableAttributes(rows, 'c', '', 'floor').map(a => a.id)).toEqual(['fam']);
    expect(applicableAttributes(rows, 'c', '', 'wall').map(a => a.id)).toEqual(['all']);
  });
  it('whole numbers reject decimals; decimals accept them', () => {
    expect(attributeError({ ...base, data_type: 'number' }, '2.5')).not.toBeNull();
    expect(attributeError({ ...base, data_type: 'decimal' }, '2.5')).toBeNull();
  });
  it('measurement respects min/max', () => {
    expect(attributeError({ ...base, data_type: 'measurement' }, '11')).not.toBeNull();
  });
  it('multiselect accepts only listed options and stores pipe-separated', () => {
    const a = { ...base, data_type: 'multiselect' };
    expect(attributeError(a, 'Matt, Gloss')).toBeNull();
    expect(attributeError(a, 'Matt, Satin')).not.toBeNull();
    expect(attributeValueColumns(a, 'Matt, Gloss').value_text).toBe('Matt|Gloss');
  });
  it('date requires YYYY-MM-DD', () => {
    expect(attributeError({ ...base, data_type: 'date' }, '17/10/2026')).not.toBeNull();
    expect(attributeError({ ...base, data_type: 'date' }, '2026-10-17')).toBeNull();
  });
});

describe('command center', () => {
  it('has all required sections including payment and receiving accounts management', () => {
    expect(ADMIN_NAV.length).toBeGreaterThanOrEqual(11);
    const paths = ADMIN_NAV.map(n => n.to);
    expect(paths).toContain('/admin');
    expect(paths).toContain('/admin/plans');
    expect(paths).toContain('/admin/payments');
    expect(paths).toContain('/admin/bank-accounts');
    expect(paths).toContain('/admin/settings');
  });
  it('defines enforced product and service limits', () => {
    const enforced = ENTITLEMENT_KEYS.filter(k => k.enforced).map(k => k.key);
    expect(enforced).toEqual(expect.arrayContaining(['max_active_listings', 'max_videos_per_listing', 'max_active_services', 'max_service_videos']));
  });
});
