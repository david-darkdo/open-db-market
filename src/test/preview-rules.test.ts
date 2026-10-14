import { describe, it, expect } from 'vitest';
import { searchRpcArgs } from '@/lib/search-input';
import { parseDbError } from '@/lib/db-errors';
import { filterDemo } from '@/lib/demo';
describe('Preview repair regressions', () => {
  it('omits empty RPC filters so SQL DEFAULT NULL applies', () => {
    expect(searchRpcArgs({ q: ' ', category: '' })).toEqual({ p_kind: 'product', p_limit: 24, p_offset: 0 });
  });
  it('preserves a concrete zero price and populated filters', () => {
    expect(searchRpcArgs({ q: ' tiles ', min: 0, max: 100, page: 2 })).toEqual({ q: 'tiles', p_min: 0, p_max: 100, p_kind: 'product', p_limit: 24, p_offset: 24 });
  });
  it('handles an empty database error without throwing', () => {
    expect(parseDbError(new Error('')).message).toBe('');
  });
  it('filters demo products by real user input', () => {
    expect(filterDemo('tiles', '').map(x => x.slug)).toEqual(['marble-porcelain']);
    expect(filterDemo('not-a-product', '')).toEqual([]);
  });
});