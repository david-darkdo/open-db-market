import { describe, expect, it } from 'vitest';
import { normalizeInternationalPhone, priceLabel } from '@/lib/format';

describe('canonical money and international contact', () => {
  it('preserves the existing NGN 25000 amount without conversion', () => {
    expect(priceLabel({ amount: 25000, currency_code: 'NGN' })).toBe('₦25,000');
  });
  it('uses the listing currency, not the initial market currency', () => {
    expect(priceLabel({ amount: 200.25, currency_code: 'CNY', price_unit: 'set' })).toBe('¥200.25 / set');
  });
  it('accepts explicit Chinese calling codes without changing them', () => {
    expect(normalizeInternationalPhone('+86 138 0013 8000')).toBe('+8613800138000');
  });
  it('does not infer Nigeria for a local phone number', () => {
    expect(normalizeInternationalPhone('08012345678')).toBeNull();
  });
  it('requires the international plus prefix', () => {
    expect(normalizeInternationalPhone('8613800138000')).toBeNull();
  });
});