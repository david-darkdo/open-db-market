export const ATTR_TYPES = ['text', 'number', 'decimal', 'boolean', 'select', 'multiselect', 'measurement', 'date'] as const;
export type AttrType = (typeof ATTR_TYPES)[number];
export const ATTR_TYPE_LABELS: Record<AttrType, string> = { text: 'Text', number: 'Whole number', decimal: 'Decimal', boolean: 'Yes / No', select: 'Single selection', multiselect: 'Multiple selection', measurement: 'Measurement (number + unit)', date: 'Date' };
export type CatalogueAttribute = { id: string; category_id: string; subcategory_id: string | null; family_id?: string | null; is_active: boolean; is_required: boolean; data_type: string; options: string[] | null; min_value: number | null; max_value: number | null };
/** Family-linked specifications resolve by their canonical family_id. Category/subcategory-only attributes remain inherited. */
export function applicableAttributes<T extends CatalogueAttribute>(rows: T[], category: string, subcategory: string, family = '') {
  return rows.filter(a => {
    if (!a.is_active) return false;
    // A family assignment is the most specific relationship and is authoritative.
    // Do not let duplicated category/subcategory metadata hide a correctly linked family spec.
    if (a.family_id) return Boolean(family) && a.family_id === family;
    if (a.category_id !== category) return false;
    return !a.subcategory_id || a.subcategory_id === subcategory;
  });
}
export function validFamily(f: { category_id: string; subcategory_id: string | null; is_active: boolean }, category: string, subcategory: string) {
  return f.is_active && f.category_id === category && (!f.subcategory_id || f.subcategory_id === subcategory);
}
const numeric = (t: string) => t === 'number' || t === 'decimal' || t === 'measurement';
export const splitMulti = (v: string) => v.split(/[|,]/).map(s => s.trim()).filter(Boolean);
export function attributeError(a: CatalogueAttribute, value: string): string | null {
  if (!value) return null;
  if (numeric(a.data_type)) { const n = Number(value); if (!Number.isFinite(n)) return 'Enter a number.'; if (a.data_type === 'number' && !Number.isInteger(n)) return 'Enter a whole number.'; if ((a.min_value !== null && n < a.min_value) || (a.max_value !== null && n > a.max_value)) return 'Value is outside the permitted range.'; }
  if (a.data_type === 'select' && !a.options?.includes(value)) return 'Choose a listed option.';
  if (a.data_type === 'multiselect' && (!splitMulti(value).length || splitMulti(value).some(v => !a.options?.includes(v)))) return 'Choose listed options only.';
  if (a.data_type === 'boolean' && value !== 'true' && value !== 'false') return 'Choose Yes or No.';
  if (a.data_type === 'date' && (!/^\d{4}-\d{2}-\d{2}$/.test(value) || Number.isNaN(Date.parse(value)))) return 'Enter a valid date.';
  return null;
}
export function attributeValueColumns(a: CatalogueAttribute, value: string) {
  return { value_text: a.data_type === 'multiselect' ? splitMulti(value).join('|') : numeric(a.data_type) || a.data_type === 'boolean' ? null : value, value_number: numeric(a.data_type) ? Number(value) : null, value_bool: a.data_type === 'boolean' ? value === 'true' : null };
}
