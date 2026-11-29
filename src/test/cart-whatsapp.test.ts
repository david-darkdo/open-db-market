import { describe, expect, it } from 'vitest';
import { existsSync, readFileSync } from 'node:fs';
import { whatsappLink, formatMoney, priceLabel } from '@/lib/format';
import { mapCartItemRow } from '@/lib/cart.functions';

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

describe('cart row mapping, brand assets, and PWA manifest', () => {
  it('extracts primary image path, seller identity, and Dei-Dei location from cart item rows', () => {
    const mapped = mapCartItemRow({
      id: 'item-1',
      quantity: 3,
      listing_id: 'listing-1',
      listing: {
        id: 'listing-1',
        slug: 'floor-tiles-a88317',
        title: 'Floor tiles',
        amount: 9000,
        currency_code: 'NGN',
        price_unit: 'carton',
        is_starting_price: false,
        status: 'published',
        city: 'Dei-Dei',
        state: 'Federal Capital Territory (FCT)',
        seller_id: 'seller-1',
        listing_media: [
          { role: 'installation', media: { storage_path: 'seller-1/cloudinary/openmarkets/seller-1/inst' } },
          { role: 'primary', media: { storage_path: 'seller-1/cloudinary/openmarkets/seller-1/prim' } },
        ],
        seller: {
          id: 'seller-1',
          whatsapp_e164: '+2347081593438',
          is_verified: true,
          storefronts: [
            {
              display_name: 'DE ENREACH CONCEPT',
              slug: 'de-enreach-concept',
              city: 'Dei-Dei',
              state: 'Federal Capital Territory (FCT)',
            },
          ],
        },
      },
    });
    expect(mapped.primary_path).toBe('seller-1/cloudinary/openmarkets/seller-1/prim');
    expect(mapped.seller_name).toBe('DE ENREACH CONCEPT');
    expect(mapped.city).toBe('Dei-Dei');
    expect(mapped.quantity).toBe(3);
  });

  it('ships complete OpenMarket brand icons, manifest, and service worker without a global footer', () => {
    for (const f of [
      'public/logo.png',
      'public/favicon.ico',
      'public/favicon-16x16.png',
      'public/favicon-32x32.png',
      'public/apple-touch-icon.png',
      'public/icon-192.png',
      'public/icon-512.png',
      'public/icon-maskable-512.png',
      'public/manifest.webmanifest',
      'public/sw.js',
    ]) {
      expect(existsSync(f)).toBe(true);
    }
    const manifest = JSON.parse(readFileSync('public/manifest.webmanifest', 'utf8'));
    expect(manifest.name).toContain('Zitro Market');
    expect(manifest.short_name).toBe('Zitro Market');
    expect(manifest.display).toBe('standalone');
    expect(manifest.icons.length).toBeGreaterThanOrEqual(3);
    expect(manifest.icons.some((icon: { src: string }) => icon.src === '/icon-192.png')).toBe(true);
    expect(manifest.icons.some((icon: { src: string }) => icon.src === '/icon-512.png')).toBe(true);
    expect(manifest.icons.some((icon: { src: string }) => icon.src.includes('notification-icon'))).toBe(false);

    const serviceWorker = readFileSync('public/sw.js', 'utf8');
    expect(serviceWorker).not.toContain("icon: '/icon-192.png'");
    expect(serviceWorker).not.toContain('badge:');
    expect(serviceWorker).toContain("color: '#f97316'");

    const rootSrc = readFileSync('src/routes/__root.tsx', 'utf8');
    expect(rootSrc).not.toContain('<footer');
  });
});
