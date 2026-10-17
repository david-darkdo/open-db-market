export type CatalogueAttribute = { id: string; category_id: string; subcategory_id: string | null; is_active: boolean; is_required: boolean; data_type: string; options: string[] | null; min_value: number | null; max_value: number | null };
export function applicableAttributes<T extends CatalogueAttribute>(rows: T[], category: string, subcategory: string) {
  return rows.filter(a => a.is_active && a.category_id === category && (!a.subcategory_id || a.subcategory_id === subcategory));
}
export function validFamily(f: { category_id: string; subcategory_id: string | null; is_active: boolean }, category: string, subcategory: string) {
  return f.is_active && f.category_id === category && (!f.subcategory_id || f.subcategory_id === subcategory);
}
export function attributeError(a: CatalogueAttribute, value: string): string | null {
  if (!value) return null; // Drafts may be incomplete; publication guards require values.
  if (a.data_type === 'number') {
    const n = Number(value);
    if (!Number.isFinite(n) || (a.min_value !== null && n < a.min_value) || (a.max_value !== null && n > a.max_value)) return 'Value is outside the permitted range.';
  }
  if (a.data_type === 'select' && !a.options?.includes(value)) return 'Choose a listed option.';
  if (a.data_type === 'boolean' && value !== 'true' && value !== 'false') return 'Choose Yes or No.';
  return null;
}