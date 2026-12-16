import { describe, expect, it } from 'vitest';
import { applicableAttributes, attributeError, attributeValueColumns, fetchAllPages, validFamily } from '@/lib/catalogue';
const attr = { id: 'a', category_id: 'tiles', subcategory_id: null, family_id: null, is_active: true, is_required: true, data_type: 'number', options: null, min_value: 1, max_value: 120, sort_order: 1 };
describe('catalogue relationships', () => {
  it('selects category attributes and matching subcategory only', () => {
    expect(applicableAttributes([attr, { ...attr, id: 'b', subcategory_id: 'floor', sort_order: 2 }, { ...attr, id: 'c', subcategory_id: 'wall', sort_order: 3 }], 'tiles', 'floor').map(a => a.id)).toEqual(['a', 'b']);
  });
  it('uses family specifications instead of inherited generic specifications when a family schema exists', () => {
    const generic = [
      { ...attr, id: 'generic-condition', category_id: 'phones', sort_order: 1 },
      { ...attr, id: 'generic-colour', category_id: 'phones', sort_order: 2 },
      { ...attr, id: 'generic-warranty', category_id: 'phones', sort_order: 3 },
      { ...attr, id: 'generic-box', category_id: 'phones', sort_order: 4 },
    ];
    const familySpecs = Array.from({ length: 6 }, (_, i) => ({
      ...attr,
      id: `family-${i + 1}`,
      category_id: 'phones',
      family_id: 'family-a',
      subcategory_id: 'budget-smartphones',
      sort_order: (i + 1) * 10,
    }));
    const otherFamilySpecs = Array.from({ length: 6 }, (_, i) => ({
      ...attr,
      id: `other-family-${i + 1}`,
      category_id: 'phones',
      family_id: 'family-b',
      subcategory_id: 'flagship-smartphones',
      sort_order: (i + 1) * 10,
    }));
    const resolved = applicableAttributes([...generic, ...otherFamilySpecs, ...familySpecs.slice().reverse()], 'phones', 'budget-smartphones', 'family-a');
    expect(resolved.map(a => a.id)).toEqual(familySpecs.map(a => a.id));
    expect(resolved).toHaveLength(6);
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
  it('strictly caps applicable attributes to at most 6 per the Six-Specification Rule', () => {
    const eightFamilySpecs = Array.from({ length: 8 }, (_, i) => ({
      ...attr,
      id: `family-attr-${i + 1}`,
      family_id: 'fam-1',
      sort_order: i + 1,
    }));
    const resolved = applicableAttributes(eightFamilySpecs, 'tiles', 'floor', 'fam-1');
    expect(resolved).toHaveLength(6);
    expect(resolved.map(a => a.id)).toEqual(['family-attr-1', 'family-attr-2', 'family-attr-3', 'family-attr-4', 'family-attr-5', 'family-attr-6']);

    const eightCategorySpecs = Array.from({ length: 8 }, (_, i) => ({
      ...attr,
      id: `cat-attr-${i + 1}`,
      category_id: 'tiles',
      subcategory_id: null,
      family_id: null,
      sort_order: i + 1,
    }));
    const resolvedCat = applicableAttributes(eightCategorySpecs, 'tiles', 'floor', '');
    expect(resolvedCat).toHaveLength(6);
    expect(resolvedCat.map(a => a.id)).toEqual(['cat-attr-1', 'cat-attr-2', 'cat-attr-3', 'cat-attr-4', 'cat-attr-5', 'cat-attr-6']);
  });
});
