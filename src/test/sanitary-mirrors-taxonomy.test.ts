import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  applicableAttributes,
  attributeError,
  attributeValueColumns,
  validFamily,
  type CatalogueAttribute,
} from '@/lib/catalogue';

const CAT_SANITARY = '70db7f5e-f0eb-4599-a790-135c63ea69b5';
const SUB_TOILETS = '73cf7ccb-e405-47cd-ad9a-8347683d810e';
const SUB_SINKS = '7589dcdd-7eea-4869-8af9-9e90d5813104';
const SUB_MIRRORS = 'sub-bathroom-vanity-mirrors';
const FAM_SEATS = 'fam-toilet-seats-bidet-seats';
const FAM_SMART_SINK = 'c0a19c3f-8edc-4455-8cb3-6680f64c44b7';
const FAM_MIRRORS = 'fam-bathroom-led-vanity-mirrors';

const BASE_FALLBACK: CatalogueAttribute[] = [
  { id: 'cat-brand', category_id: CAT_SANITARY, subcategory_id: null, family_id: null, is_active: true, is_required: true, data_type: 'text', options: null, min_value: null, max_value: null, sort_order: 0 },
  { id: 'cat-flush', category_id: CAT_SANITARY, subcategory_id: SUB_TOILETS, family_id: null, is_active: true, is_required: false, data_type: 'select', options: ['Dual Flush (3L/6L)'], min_value: null, max_value: null, sort_order: 2 },
];

const PILOT_FAMILY_SCHEMA: CatalogueAttribute[] = [
  ...BASE_FALLBACK,
  // Toilet Seats & Smart Bidet Seats (6 specs)
  { id: 'seat_type', category_id: CAT_SANITARY, subcategory_id: SUB_TOILETS, family_id: FAM_SEATS, is_active: true, is_required: true, data_type: 'select', options: ['Standard Soft-Close Seat', 'Electric Smart Bidet Seat'], min_value: null, max_value: null, sort_order: 1 },
  { id: 'seat_material', category_id: CAT_SANITARY, subcategory_id: SUB_TOILETS, family_id: FAM_SEATS, is_active: true, is_required: true, data_type: 'select', options: ['UF (Urea-Formaldehyde)', 'Duroplast'], min_value: null, max_value: null, sort_order: 2 },
  { id: 'seat_shape_fit', category_id: CAT_SANITARY, subcategory_id: SUB_TOILETS, family_id: FAM_SEATS, is_active: true, is_required: false, data_type: 'select', options: ['Universal U-Shape', 'D-Shape'], min_value: null, max_value: null, sort_order: 3 },
  { id: 'seat_smart_features', category_id: CAT_SANITARY, subcategory_id: SUB_TOILETS, family_id: FAM_SEATS, is_active: true, is_required: false, data_type: 'multiselect', options: ['Soft-Close Lid & Hinges', 'Heated Seat', 'Warm Water Bidet Wash'], min_value: null, max_value: null, sort_order: 4 },
  { id: 'seat_width_cm', category_id: CAT_SANITARY, subcategory_id: SUB_TOILETS, family_id: FAM_SEATS, is_active: true, is_required: false, data_type: 'measurement', options: null, min_value: 25, max_value: 60, sort_order: 5 },
  { id: 'seat_length_cm', category_id: CAT_SANITARY, subcategory_id: SUB_TOILETS, family_id: FAM_SEATS, is_active: true, is_required: false, data_type: 'measurement', options: null, min_value: 30, max_value: 70, sort_order: 6 },
  // Smart Sink (6 specs)
  { id: 'smsink_installation', category_id: CAT_SANITARY, subcategory_id: SUB_SINKS, family_id: FAM_SMART_SINK, is_active: true, is_required: true, data_type: 'select', options: ['Top-Mount / Drop-In', 'Under-Mount'], min_value: null, max_value: null, sort_order: 1 },
  { id: 'smsink_material', category_id: CAT_SANITARY, subcategory_id: SUB_SINKS, family_id: FAM_SMART_SINK, is_active: true, is_required: true, data_type: 'select', options: ['SUS 304 Stainless Steel', 'Nano-Coated HoneyComb Steel'], min_value: null, max_value: null, sort_order: 2 },
  { id: 'smsink_length_cm', category_id: CAT_SANITARY, subcategory_id: SUB_SINKS, family_id: FAM_SMART_SINK, is_active: true, is_required: false, data_type: 'measurement', options: null, min_value: 50, max_value: 150, sort_order: 4 },
  { id: 'smsink_smart_features', category_id: CAT_SANITARY, subcategory_id: SUB_SINKS, family_id: FAM_SMART_SINK, is_active: true, is_required: false, data_type: 'multiselect', options: ['Waterfall Pull-Out Spray', 'LED Digital Temperature Display'], min_value: null, max_value: null, sort_order: 6 },
  // Bathroom & LED Vanity Mirrors (6 specs)
  { id: 'mirror_type', category_id: CAT_SANITARY, subcategory_id: SUB_MIRRORS, family_id: FAM_MIRRORS, is_active: true, is_required: true, data_type: 'select', options: ['LED Touch Smart Mirror', 'Framed Wall Vanity Mirror'], min_value: null, max_value: null, sort_order: 1 },
  { id: 'mirror_shape', category_id: CAT_SANITARY, subcategory_id: SUB_MIRRORS, family_id: FAM_MIRRORS, is_active: true, is_required: true, data_type: 'select', options: ['Rectangular', 'Round / Circular'], min_value: null, max_value: null, sort_order: 2 },
  { id: 'mirror_features', category_id: CAT_SANITARY, subcategory_id: SUB_MIRRORS, family_id: FAM_MIRRORS, is_active: true, is_required: false, data_type: 'multiselect', options: ['Front-Lit LED', 'Built-In Anti-Fog Defogger'], min_value: null, max_value: null, sort_order: 3 },
  { id: 'mirror_width_cm', category_id: CAT_SANITARY, subcategory_id: SUB_MIRRORS, family_id: FAM_MIRRORS, is_active: true, is_required: false, data_type: 'measurement', options: null, min_value: 20, max_value: 250, sort_order: 5 },
  { id: 'mirror_height_cm', category_id: CAT_SANITARY, subcategory_id: SUB_MIRRORS, family_id: FAM_MIRRORS, is_active: true, is_required: false, data_type: 'measurement', options: null, min_value: 20, max_value: 250, sort_order: 6 },
];

describe('Global Sanitary Ware & Mirrors Taxonomy + Edit Round-Trip (0109)', () => {
  it('defines global non-location taxonomy and redirect precedence in migration 0109', () => {
    const m109 = fs.readFileSync(
      path.resolve('drizzle/migrations/0109_global_sanitary_mirrors_taxonomy_and_redirect_precedence.sql'),
      'utf8'
    );
    expect(m109).toContain("'Bathroom & Vanity Mirrors'");
    expect(m109).toContain("'Toilet Seats & Smart Bidet Seats'");
    expect(m109).toContain("'Bathroom & LED Vanity Mirrors'");
    expect(m109).toContain('CREATE OR REPLACE FUNCTION public.resolve_public_url_lifecycle');
    expect(m109).toContain('Superseded draft / archived / rejected rows must NOT shadow explicit replacement redirects');
    expect(m109).not.toMatch(/\b(Abuja|Lagos|Dei-Dei|Nigeria)\b/i);
  });

  it('validates parent-child family hierarchy and prevents irrelevant category leakage', () => {
    const seatFamily = { category_id: CAT_SANITARY, subcategory_id: SUB_TOILETS, is_active: true };
    expect(validFamily(seatFamily, CAT_SANITARY, SUB_TOILETS)).toBe(true);
    expect(validFamily(seatFamily, CAT_SANITARY, SUB_MIRRORS)).toBe(false);

    const smartSinkAttrs = applicableAttributes(PILOT_FAMILY_SCHEMA, CAT_SANITARY, SUB_SINKS, FAM_SMART_SINK);
    expect(smartSinkAttrs.some(a => a.id === 'cat-flush')).toBe(false);
    expect(smartSinkAttrs.map(a => a.id)).toEqual(['cat-brand', 'smsink_installation', 'smsink_material', 'smsink_length_cm', 'smsink_smart_features']);

    const mirrorAttrs = applicableAttributes(PILOT_FAMILY_SCHEMA, CAT_SANITARY, SUB_MIRRORS, FAM_MIRRORS);
    expect(mirrorAttrs.some(a => a.id === 'cat-flush')).toBe(false);
    expect(mirrorAttrs.map(a => a.id)).toEqual(['cat-brand', 'mirror_type', 'mirror_shape', 'mirror_features', 'mirror_width_cm', 'mirror_height_cm']);
  });

  it('validates decimal mirror height/width measurements within permitted bounds', () => {
    const mirrorAttrs = applicableAttributes(PILOT_FAMILY_SCHEMA, CAT_SANITARY, SUB_MIRRORS, FAM_MIRRORS);
    const widthAttr = mirrorAttrs.find(a => a.id === 'mirror_width_cm')!;
    const heightAttr = mirrorAttrs.find(a => a.id === 'mirror_height_cm')!;
    expect(attributeError(widthAttr, '60.5')).toBeNull();
    expect(attributeError(heightAttr, '80.5')).toBeNull();
    expect(attributeError(widthAttr, '19.5')).toBe('Value is outside the permitted range.');
    expect(attributeValueColumns(heightAttr, '80.5')).toEqual({ value_text: null, value_number: 80.5, value_bool: null });
  });

  it('accepts decimal measurements, saves multiselect cleanly, and preserves required fields across edit hydration', () => {
    const seatAttrs = applicableAttributes(PILOT_FAMILY_SCHEMA, CAT_SANITARY, SUB_TOILETS, FAM_SEATS);
    const widthAttr = seatAttrs.find(a => a.id === 'seat_width_cm')!;
    const lengthAttr = seatAttrs.find(a => a.id === 'seat_length_cm')!;
    const multiAttr = seatAttrs.find(a => a.id === 'seat_smart_features')!;

    expect(attributeError(widthAttr, '36.5')).toBeNull();
    expect(attributeError(lengthAttr, '46.8')).toBeNull();
    expect(attributeValueColumns(widthAttr, '36.5')).toEqual({ value_text: null, value_number: 36.5, value_bool: null });

    const savedRows = [
      { attribute_id: 'cat-brand', value_text: 'TOTO', value_number: null, value_bool: null },
      { attribute_id: 'seat_type', value_text: 'Electric Smart Bidet Seat', value_number: null, value_bool: null },
      { attribute_id: 'seat_material', value_text: 'Duroplast', value_number: null, value_bool: null },
      { attribute_id: 'seat_smart_features', value_text: 'Soft-Close Lid & Hinges|Heated Seat', value_number: null, value_bool: null },
      { attribute_id: 'seat_width_cm', value_text: null, value_number: 36.5, value_bool: null },
      { attribute_id: 'seat_length_cm', value_text: null, value_number: 46.8, value_bool: null },
    ];

    // Mirror ListingWizard hydration contract
    const allowedIds = new Set(seatAttrs.map(a => a.id));
    const rehydratedValues = Object.fromEntries(
      savedRows
        .filter(s => allowedIds.has(s.attribute_id))
        .map(s => [s.attribute_id, String(s.value_text ?? s.value_number ?? s.value_bool ?? '').split('|').join(', ')]),
    );

    // Every required attribute remains populated and error-free on reopen/edit
    for (const a of seatAttrs.filter(x => x.is_required)) {
      expect(rehydratedValues[a.id]).toBeTruthy();
      expect(attributeError(a, rehydratedValues[a.id] ?? '')).toBeNull();
    }
    expect(rehydratedValues['seat_width_cm']).toBe('36.5');
    expect(attributeError(multiAttr, rehydratedValues['seat_smart_features'] ?? '')).toBeNull();
    expect(attributeValueColumns(multiAttr, rehydratedValues['seat_smart_features'] ?? '')).toEqual({
      value_text: 'Soft-Close Lid & Hinges|Heated Seat',
      value_number: null,
      value_bool: null,
    });
  });

  it('defines global taps, bath hardware, and built-in kitchen taxonomy without location lock-in in migration 0111', () => {
    const m111 = fs.readFileSync(
      path.resolve('drizzle/migrations/0111_global_taps_bath_accessories_and_builtin_kitchen.sql'),
      'utf8'
    );
    expect(m111).toContain("'Basin Mixers & Concealed Taps'");
    expect(m111).toContain("'Bathtub Fillers & Bath Mixers'");
    expect(m111).toContain("'Kitchen Faucets & Sink Dispensers'");
    expect(m111).toContain("'Bidet Sprayers & Shattaf Valves'");
    expect(m111).toContain("'Towel Rails, Paper Holders & Bath Hardware'");
    expect(m111).toContain("'Built-In Kitchen Appliances & Cabinet Hardware'");
    expect(m111).toContain("'built-in-gas-electric-cooktops'");
    expect(m111).toContain("'built-in-ovens-microwaves'");
    expect(m111).toContain("'chimney-under-cabinet-range-hoods'");
    expect(m111).toContain("'pull-out-baskets-cabinet-hardware'");
    expect(m111).not.toMatch(/\b(Abuja|Lagos|Dei-Dei|Nigeria)\b/i);
  });
});
