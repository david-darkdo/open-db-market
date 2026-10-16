import { describe, expect, it } from 'vitest';
import { validateImage, MAX_IMAGE_BYTES, ROLE_LIMITS } from '@/lib/seller';
import { normalizeNgPhone, whatsappLink } from '@/lib/format';
describe('product seller rules', () => {
  it('rejects video product uploads', () => { expect(validateImage({type:'video/mp4',size:100})).toBe('Use a JPG, PNG or WebP photo.'); });
  it('accepts 10 MB images and rejects larger images', () => { expect(MAX_IMAGE_BYTES).toBe(10485760); expect(validateImage({type:'image/jpeg',size:10485760})).toBeNull(); expect(validateImage({type:'image/jpeg',size:10485761})).toBe('Photo must be 10 MB or smaller.'); });
  it('uses one primary and eight photos per supplementary role', () => { expect(ROLE_LIMITS).toEqual({primary:1,gallery:8,installation:8}); });
  it('normalizes local seller phone numbers', () => { expect(normalizeNgPhone('08012345678')).toBe('+2348012345678'); });
  it('contacts the supplied seller rather than a central number', () => { expect(whatsappLink('+2348012345678','Seller',[])).toMatch(/^https:\/\/wa.me\/2348012345678\?/); });
});