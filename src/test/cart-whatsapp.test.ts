import { describe, expect, it } from 'vitest';
import { whatsappLink, formatMoney, priceLabel } from '@/lib/format';

describe('seller-grouped WhatsApp checkout', () => {
  it('targets the seller-owned number only, never a central one', () => {
    const url = whatsappLink('+2348012345678', 'Luxe Interiors', [{ title: 'Sofa', quantity: 2, url: 'https://x/p/sofa', price: '₦890,000' }]);
    expect(url.startsWith('https://wa.me/2348012345678?text=')).toBe(true);
    const msg = decodeURIComponent(url.split('?text=')[1]!);
    expect(msg).toContain('Luxe Interiors');
    expect(msg).toContain('Sofa × 2');
    expect(msg).toContain('₦890,000');
  });

  it('keeps each seller group independent (no shared numbers across groups)', () => {
    const a = whatsappLink('+2348011111111', 'Seller A', [{ title: 'A item', quantity: 1, url: 'u' }]);
    const b = whatsappLink('+8613911111111', 'Seller B', [{ title: 'B item', quantity: 3, url: 'u' }]);
    expect(a).toContain('wa.me/2348011111111');
    expect(b).toContain('wa.me/8613911111111');
    expect(decodeURIComponent(a)).not.toContain('B item');
    expect(decodeURIComponent(b)).not.toContain('A item');
  });
});

describe('canonical money display', () => {
  it('formats by ISO currency, never assuming one currency', () => {
    expect(formatMoney(890000, 'NGN')).toBe('₦890,000');
    expect(formatMoney(1200, 'USD')).toBe('$1,200');
    expect(formatMoney(500, 'CNY')).toBe('¥500');
    expect(formatMoney(null, 'NGN')).toBe('Price on request');
  });

  it('respects starting-price and unit labels', () => {
    expect(priceLabel({ amount: 28, currency_code: 'USD', price_unit: 'm²', is_starting_price: false })).toBe('$28 / m²');
    expect(priceLabel({ amount: 100, currency_code: 'NGN', price_unit: null, is_starting_price: true })).toBe('From ₦100');
  });
});
