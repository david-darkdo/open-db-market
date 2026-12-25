import { describe, expect, it } from 'vitest';
import { applicableAttributes, attributeError, attributeValueColumns, fetchAllPages, validFamily } from '@/lib/catalogue';
const attr = { id: 'a', category_id: 'tiles', subcategory_id: null, family_id: null, is_active: true, is_required: true, data_type: 'number', options: null, min_value: 1, max_value: 120, sort_order: 1 };
describe('catalogue relationships', () => {
  it('selects category attributes and matching subcategory only', () => {
    expect(applicableAttributes([attr, { ...attr, id: 'b', subcategory_id: 'floor', sort_order: 2 }, { ...attr, id: 'c', subcategory_id: 'wall', sort_order: 3 }], 'tiles', 'floor').map(a => a.id)).toEqual(['a', 'b']);
  });
  it('merges shared category/subcategory specifications with family specifications instead of hiding shared attributes', () => {
    const shared = [
      { ...attr, id: 'generic-condition', key: 'condition', category_id: 'phones', sort_order: 1 },
      { ...attr, id: 'generic-colour', key: 'colour', category_id: 'phones', sort_order: 2 },
      { ...attr, id: 'generic-warranty', key: 'warranty', category_id: 'phones', sort_order: 3 },
      { ...attr, id: 'generic-box', key: 'box_contents', category_id: 'phones', sort_order: 4 },
    ];
    const familySpecs = Array.from({ length: 6 }, (_, i) => ({
      ...attr,
      id: `family-${i + 1}`,
      key: `family_spec_${i + 1}`,
      category_id: 'phones',
      family_id: 'family-a',
      subcategory_id: 'budget-smartphones',
      sort_order: (i + 1) * 10,
    }));
    const otherFamilySpecs = Array.from({ length: 6 }, (_, i) => ({
      ...attr,
      id: `other-family-${i + 1}`,
      key: `other_spec_${i + 1}`,
      category_id: 'phones',
      family_id: 'family-b',
      subcategory_id: 'flagship-smartphones',
      sort_order: (i + 1) * 10,
    }));
    const resolved = applicableAttributes([...shared, ...otherFamilySpecs, ...familySpecs.slice().reverse()], 'phones', 'budget-smartphones', 'family-a');
    expect(resolved.map(a => a.id)).toEqual([
      ...shared.map(a => a.id),
      ...familySpecs.map(a => a.id),
    ]);
    expect(resolved).toHaveLength(10);
  });
  it('allows family definitions to override only matching shared attribute keys while preserving unrelated shared attributes', () => {
    const sharedMaterial = { ...attr, id: 'shared-material', key: 'material', category_id: 'doors', sort_order: 1 };
    const sharedWidth = { ...attr, id: 'shared-width', key: 'width_cm', category_id: 'doors', sort_order: 2 };
    const famMaterial = { ...attr, id: 'fam-material', key: 'material', category_id: 'doors', subcategory_id: 'security-doors', family_id: 'turkish-doors', sort_order: 1 };
    const famSteelGauge = { ...attr, id: 'fam-gauge', key: 'steel_gauge', category_id: 'doors', subcategory_id: 'security-doors', family_id: 'turkish-doors', sort_order: 3 };
    const resolved = applicableAttributes([sharedMaterial, sharedWidth, famMaterial, famSteelGauge], 'doors', 'security-doors', 'turkish-doors');
    expect(resolved.map(a => a.id)).toEqual(['fam-material', 'shared-width', 'fam-gauge']);
  });
  it('preserves unkeyed attributes alongside keyed attributes when merging schemas', () => {
    const unkeyedShared = { ...attr, id: 'unkeyed-shared', category_id: 'tiles', sort_order: 1 };
    const unkeyedFam = { ...attr, id: 'unkeyed-fam', category_id: 'tiles', family_id: 'fam-1', sort_order: 2 };
    expect(applicableAttributes([unkeyedShared, unkeyedFam], 'tiles', 'floor', 'fam-1').map(a => a.id)).toEqual([
      'unkeyed-shared',
      'unkeyed-fam',
    ]);
  });
  it('falls back to category attributes if the selected family has no dedicated schema yet', () => {
    expect(applicableAttributes([attr], 'tiles', 'floor', 'family-a').map(a => a.id)).toEqual(['a']);
  });
  it('resolves family attributes by family_id even if their duplicated subcategory reference is stale', () => {
    const familyAttr = { ...attr, id: 'family-1', subcategory_id: 'old-subcategory', family_id: 'family-a' };
    expect(applicableAttributes([familyAttr], 'tiles', 'roofing', 'family-a').map(a => a.id)).toEqual(['family-1']);
    expect(applicableAttributes([familyAttr], 'tiles', 'roofing', 'family-b')).toEqual([]);
    expect(applicableAttributes([familyAttr], 'tiles', 'roofing', '')).toEqual([]);
  });
  it('paginates multi-page PostgREST queries without 1000-row truncation', async () => {
    const total = 2450;
    const rows = Array.from({ length: total }, (_, i) => ({ id: `attr-${i + 1}` }));
    const fetched = await fetchAllPages(async (from, to) => ({
      data: rows.slice(from, to + 1),
      error: null,
    }), 1000);
    expect(fetched).toHaveLength(total);
    expect(fetched[0]?.id).toBe('attr-1');
    expect(fetched[total - 1]?.id).toBe(`attr-${total}`);
  });
  it('excludes inactive attributes', () => { expect(applicableAttributes([{ ...attr, is_active: false }], 'tiles', '')).toEqual([]); });
  it('requires family category and subcategory to match', () => { expect(validFamily({ category_id: 'tiles', subcategory_id: 'floor', is_active: true }, 'tiles', 'wall')).toBe(false); expect(validFamily({ category_id: 'tiles', subcategory_id: 'floor', is_active: true }, 'tiles', 'floor')).toBe(true); });
  it('rejects out of range numeric values', () => { expect(attributeError(attr, '121')).toBe('Value is outside the permitted range.'); expect(attributeError(attr, '120')).toBeNull(); });

  it('stores metre measurements as decimal numeric values', () => {
    const measurement = { ...attr, id: 'width', data_type: 'measurement', unit: 'm' };
    expect(attributeValueColumns(measurement, '1.2')).toEqual({
      value_text: null,
      value_number: 1.2,
      value_bool: null,
    });
  });
  it('rejects arbitrary select options', () => { expect(attributeError({ ...attr, data_type: 'select', options: ['White', 'Black'] }, 'Green')).toBe('Choose a listed option.'); });
  it('allows incomplete drafts without bypassing typed validation', () => { expect(attributeError(attr, '')).toBeNull(); expect(attributeError(attr, 'not a number')).not.toBeNull(); });
  it('returns all applicable attributes without silent six-field truncation', () => {
    const eightFamilySpecs = Array.from({ length: 8 }, (_, i) => ({
      ...attr,
      id: `family-attr-${i + 1}`,
      key: `fam_key_${i + 1}`,
      family_id: 'fam-1',
      sort_order: i + 1,
    }));
    const resolved = applicableAttributes(eightFamilySpecs, 'tiles', 'floor', 'fam-1');
    expect(resolved).toHaveLength(8);
    expect(resolved.map(a => a.id)).toEqual(eightFamilySpecs.map(a => a.id));

    const eightCategorySpecs = Array.from({ length: 8 }, (_, i) => ({
      ...attr,
      id: `cat-attr-${i + 1}`,
      key: `cat_key_${i + 1}`,
      category_id: 'tiles',
      subcategory_id: null,
      family_id: null,
      sort_order: i + 1,
    }));
    const resolvedCat = applicableAttributes(eightCategorySpecs, 'tiles', 'floor', '');
    expect(resolvedCat).toHaveLength(8);
    expect(resolvedCat.map(a => a.id)).toEqual(eightCategorySpecs.map(a => a.id));
  });
});
