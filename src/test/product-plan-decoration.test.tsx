import { renderToStaticMarkup } from 'react-dom/server';
import { describe, expect, it, vi } from 'vitest';

vi.mock('@tanstack/react-router', () => ({
  Link: ({ children }: { children: React.ReactNode }) => <a>{children}</a>,
}));
vi.mock('@/lib/cart', () => ({
  useCartMembership: () => ({ inCart: false, pending: false, addOrIncrement: vi.fn() }),
}));
vi.mock('@/lib/format', () => ({
  priceLabel: () => '100 USD', publicMediaUrl: () => null,
}));
vi.mock('@/lib/telemetry', () => ({ trackCardClick: vi.fn() }));

import { ListingCard, type CardListing } from '@/components/ListingCard';

const product: CardListing = {
  id: 'product', slug: 'product', title: 'Product', amount: 100, currency_code: 'USD',
  seller_name: 'Seller', seller_slug: 'seller',
};

describe('Product cards never inherit subscription decorations', () => {
  it.each(['crown', 'gem', 'boxes', null])('ignores cached seller plan icon %s', (icon) => {
    const html = renderToStaticMarkup(<ListingCard l={{
      ...product, seller_plan_name: 'Crown', seller_plan_icon_key: icon,
    }} />);
    expect(html).not.toContain('Crown');
    expect(html).not.toContain('Seller plan');
    expect(html).not.toContain('active');
    expect(html).not.toContain('metallic-ring');
    expect(html).toContain('Product');
    expect(html).toContain('Seller');
  });

  it('keeps an explicit non-subscription badge such as the sample inventory label', () => {
    const html = renderToStaticMarkup(<ListingCard l={{
      ...product, badge: 'Demo', seller_plan_name: 'Crown', seller_plan_icon_key: 'crown',
    }} />);
    expect(html).toContain('Demo');
    expect(html).not.toContain('Crown');
  });
});