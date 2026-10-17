import { describe, expect, it } from 'vitest';
import { publicMediaUrl } from '@/lib/format';
import { locationNames } from '@/components/LocationSelector';

describe('seller experience', () => {
  it('requests thumbnail-sized delivery for cards and avatars', () => {
    expect(publicMediaUrl('cloudinary/a/b', 'thumb')).toBe('/media/cloudinary/a/b?size=thumb');
    expect(publicMediaUrl(null, 'card')).toBeNull();
  });
  it('derives city and region names from structured location ids', () => {
    const ref = { countries: [], regions: [{ id: 'r1', name: 'Lagos', country_code: 'NG' }], cities: [{ id: 'c1', name: 'Ikeja', region_id: 'r1' }] };
    expect(locationNames(ref as never, { country: 'NG', region: 'r1', city: 'c1' })).toEqual({ city: 'Ikeja', region: 'Lagos' });
  });
});
