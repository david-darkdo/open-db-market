export const ATTR_TYPES = ['text', 'number', 'decimal', 'boolean', 'select', 'multiselect', 'measurement', 'date'] as const;
export type AttrType = (typeof ATTR_TYPES)[number];
export const ATTR_TYPE_LABELS: Record<AttrType, string> = { text: 'Text', number: 'Whole number', decimal: 'Decimal', boolean: 'Yes / No', select: 'Single selection', multiselect: 'Multiple selection', measurement: 'Measurement (number + unit)', date: 'Date' };
export type CatalogueAttribute = {
  id: string;
  key?: string;
  label?: string;
  category_id: string;
  subcategory_id: string | null;
  family_id?: string | null;
  is_active: boolean;
  is_required: boolean;
  data_type: string;
  options: string[] | null;
  min_value: number | null;
  max_value: number | null;
  sort_order?: number;
};

export const SUPABASE_PAGE_SIZE = 1000;

/**
 * Paginates a Supabase PostgREST query in chunks of 1,000 rows so large tables
 * like `attribute_definitions` (3,650+ rows) and `catalogue_families` (820+ rows)
 * are never silently truncated by PostgREST's default 1,000-row limit.
 */
export async function fetchAllPages<T>(
  buildPage: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: unknown }>,
  pageSize = SUPABASE_PAGE_SIZE,
): Promise<T[]> {
  const all: T[] = [];
  let from = 0;
  while (true) {
    const { data, error } = await buildPage(from, from + pageSize - 1);
    if (error) throw error;
    const batch = data ?? [];
    all.push(...batch);
    if (batch.length < pageSize) break;
    from += pageSize;
  }
  return all;
}

function sortCatalogueAttributes<T extends CatalogueAttribute>(rows: T[]): T[] {
  return [...rows].sort((a, b) => {
    const orderDiff = (a.sort_order ?? 0) - (b.sort_order ?? 0);
    if (orderDiff !== 0) return orderDiff;
    return 0;
  });
}

/**
 * Resolve the effective specification schema for a selected product.
 *
 * Shared category/subcategory specifications remain applicable to every product
 * in that branch. Family-specific definitions extend that shared schema and
 * override a shared definition only when they intentionally use the same key.
 * No arbitrary field limit is applied: truncating the schema here silently hides
 * valid catalogue data from sellers and can prevent complete product filtering.
 */
export function applicableAttributes<T extends CatalogueAttribute>(rows: T[], category: string, subcategory: string, family = ''): T[] {
  const active = rows.filter(a => a.is_active);
  const shared = active.filter(
    a => !a.family_id &&
      a.category_id === category &&
      (!a.subcategory_id || a.subcategory_id === subcategory),
  );
  const specific = family
    ? active.filter(a =>
        a.family_id === family &&
        (!category || !a.category_id || a.category_id === category) &&
        (!a.subcategory_id || a.subcategory_id === subcategory),
      )
    : [];

  // Keep stable attribute IDs for persistence. A family definition with the
  // same semantic key takes precedence over the shared definition.
  const byKey = new Map<string, T>();
  const unkeyed = new Map<string, T>();
  for (const attribute of shared) {
    if (attribute.key) byKey.set(attribute.key, attribute);
    else unkeyed.set(attribute.id, attribute);
  }
  for (const attribute of specific) {
    if (attribute.key) byKey.set(attribute.key, attribute);
    else unkeyed.set(attribute.id, attribute);
  }

  return sortCatalogueAttributes([...byKey.values(), ...unkeyed.values()]);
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
