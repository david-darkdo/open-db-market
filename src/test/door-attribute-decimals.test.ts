import fs from 'node:fs';
import path from 'node:path';
import { describe, expect, it } from 'vitest';
import { attributeError, attributeValueColumns, type CatalogueAttribute } from '@/lib/catalogue';
import { formatNumericSpecUnit } from '@/lib/public.functions';

const widthAttr: CatalogueAttribute = {
  id: '6d31ff35-e210-40b1-bab4-4fb149757952',
  key: 'width_cm',
  label: 'Width',
  category_id: '54b20531-ec59-4dfd-a329-d42e690ae717',
  subcategory_id: null,
  is_active: true,
  is_required: true,
  data_type: 'measurement',
  options: null,
  min_value: null,
  max_value: null,
};

describe('Door decimal meter dimensions & 7 core material options', () => {
  it('accepts decimal meter values like 1.2 and 2.4 for door width/height measurements', () => {
    expect(attributeError(widthAttr, '1.2')).toBeNull();
    expect(attributeError(widthAttr, '2.4')).toBeNull();
    expect(attributeValueColumns(widthAttr, '1.2')).toEqual({
      value_text: null,
      value_number: 1.2,
      value_bool: null,
    });
  });

  it('formats meter decimals and legacy cm integers without breaking existing door displays', () => {
    expect(formatNumericSpecUnit('width_cm', 'm', 1.2)).toBe('1.2 m');
    expect(formatNumericSpecUnit('height_cm', 'm', 2.4)).toBe('2.4 m');
    expect(formatNumericSpecUnit('width_cm', 'm', 120)).toBe('120 cm');
    expect(formatNumericSpecUnit('height_cm', 'm', 210)).toBe('210 cm');
  });

  it('migration 0098 adds Glass and Stainless Steel / Aluminium core options and widens door width/height cleanly', () => {
    const sql = fs.readFileSync(
      path.resolve(process.cwd(), 'drizzle/migrations/0098_door_core_options_and_decimal_dimensions.sql'),
      'utf8'
    );
    expect(sql).toContain("ARRAY['Glass']::text[]");
    expect(sql).toContain("ARRAY['Stainless Steel / Aluminium']::text[]");
    expect(sql).toContain("data_type = 'measurement'");
    expect(sql).toContain("unit = 'm'");
  });
});
